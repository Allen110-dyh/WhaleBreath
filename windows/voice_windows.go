package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"encoding/xml"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"syscall"
	"time"
)

var microphone *exec.Cmd
var recordPath string
var speechCancel context.CancelFunc
var speechIndex int
var speechPath string

func recording() bool { return microphone != nil }
func playing() bool   { return speechCancel != nil }

const listenPS = `
Add-Type -AssemblyName System.Speech
$engine=New-Object System.Speech.Recognition.SpeechRecognitionEngine([System.Globalization.CultureInfo]::GetCultureInfo('zh-CN'))
$engine.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar))
$engine.SetInputToDefaultAudioDevice()
Register-ObjectEvent $engine SpeechRecognized -SourceIdentifier WBWords | Out-Null
Register-ObjectEvent $engine SpeechHypothesized -SourceIdentifier WBPartial | Out-Null
$engine.RecognizeAsync([System.Speech.Recognition.RecognizeMode]::Multiple)
$all='';$part='';$clock=[Diagnostics.Stopwatch]::StartNew();$last=0
$draft=$false;$ending=$false
while($true){
 foreach($event in @(Get-Event)){
   if($event.SourceIdentifier -eq 'WBWords'){$all+=$event.SourceEventArgs.Result.Text;$part='';$last=$clock.ElapsedMilliseconds}
   if($event.SourceIdentifier -eq 'WBPartial'){$part=$event.SourceEventArgs.Result.Text;$last=$clock.ElapsedMilliseconds}
   Remove-Event -EventIdentifier $event.EventIdentifier
 }
 $ms=$clock.ElapsedMilliseconds
 if($ending){break}
 if(($ms -gt 120000) -or ($ms -gt 12000 -and $last -eq 0)){$draft=$true;$ending=$true}
 if((Test-Path -LiteralPath $env:WB_DONE) -or ($env:WB_AUTO -eq '1' -and $last -gt 0 -and ($ms-$last) -gt [int]$env:WB_GAP)){$ending=$true}
 if($ending){$engine.RecognizeAsyncStop();Start-Sleep -Milliseconds 450}else{Start-Sleep -Milliseconds 80}
}
$engine.Dispose()
@{text=$all+$part;draft=$draft} | ConvertTo-Json -Compress
`

func toggleRecording(kind string) error {
	if kind == "cancel" {
		cancelRecording()
		return nil
	}
	if recording() {
		if kind == "finish" || kind == "manual" || kind == "diary" {
			return os.WriteFile(recordPath, []byte("1"), 0600)
		}
		return nil
	}
	if kind == "finish" || locked || testMode {
		return nil
	}
	stopSpeech()
	recordPath = filepath.Join(dir, fmt.Sprintf("voice-%d.stop", time.Now().UnixNano()))
	cmd := ps(listenPS)
	auto := "0"
	if kind == "auto" || kind == "diary" {
		auto = "1"
	}
	cmd.Env = append(os.Environ(), "WB_DONE="+recordPath, "WB_AUTO="+auto, fmt.Sprintf("WB_GAP=%d", max(1, prefs.PauseSeconds)*1000))
	var buf bytes.Buffer
	cmd.Stdout = &buf
	if e := cmd.Start(); e != nil {
		return errors.New("无法启动语音识别")
	}
	microphone = cmd
	push("recording", "正在听 · 再按一次发送")
	if call("IsWindowVisible", mainWindow) == 0 {
		notify("正在录音 · 再按一次发送，托盘菜单可取消", false)
	}
	go func(path string) {
		err := cmd.Wait()
		os.Remove(path)
		dispatch(func() {
			if microphone != cmd {
				return
			}
			microphone = nil
			push("recording", "")
			if !popupBreak {
				show(popup, false)
			}
			var r struct {
				Text  string
				Draft bool
			}
			if err != nil || json.Unmarshal(buf.Bytes(), &r) != nil {
				push("feedback", "请安装中文语音识别语言包，并允许桌面应用使用麦克风。")
				return
			}
			if strings.TrimSpace(r.Text) == "" {
				push("feedback", "没有听清，请重试。")
				return
			}
			push("transcript", map[string]any{"text": r.Text, "draft": r.Draft, "kind": kind})
		})
	}(recordPath)
	return nil
}
func cancelRecording() {
	if microphone != nil {
		microphone.Process.Kill()
		microphone = nil
		push("recording", "")
		if !popupBreak {
			show(popup, false)
		}
	}
}

const playPS = `
$opt=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([Console]::In.ReadToEnd()))|ConvertFrom-Json
$pause=$false
if($opt.audio){
 Add-Type -AssemblyName PresentationCore
 $player=New-Object Windows.Media.MediaPlayer
 $player.Open([uri]$opt.audio);$player.Volume=$opt.volume/100.0;$player.Play()
 $wait=0
 while($wait -lt 150 -and -not $player.NaturalDuration.HasTimeSpan){Start-Sleep -Milliseconds 50;$wait++}
 if(-not $player.NaturalDuration.HasTimeSpan){throw '音频无法打开'}
 while($player.Position.TotalMilliseconds+30 -lt $player.NaturalDuration.TimeSpan.TotalMilliseconds){
   $flag=Test-Path -LiteralPath $env:WB_PAUSE
   if($flag -ne $pause){$pause=$flag;if($pause){$player.Pause()}else{$player.Play()}}
   Start-Sleep -Milliseconds 90
 }
 $player.Close()
}else{
 Add-Type -AssemblyName System.Speech
 $s=New-Object System.Speech.Synthesis.SpeechSynthesizer
 $list=@($s.GetInstalledVoices()|Where-Object {$_.Enabled -and $_.VoiceInfo.Culture.Name -eq 'zh-CN'})
 if($list.Count -eq 0){throw '中文语音缺失'}
 $s.SelectVoice($list[0].VoiceInfo.Name)
 $s.Rate=[Math]::Round(($opt.speed-1)*8);$s.Volume=$opt.volume
 $prompt=$s.SpeakAsync($opt.text)
 while(-not $prompt.IsCompleted){
   $flag=Test-Path -LiteralPath $env:WB_PAUSE
   if($flag -ne $pause){$pause=$flag;if($pause){$s.Pause()}else{$s.Resume()}}
   Start-Sleep -Milliseconds 90
 }
 $s.Dispose()
}
`

func stopSpeech() {
	if speechCancel != nil {
		speechCancel()
		speechCancel = nil
		speechIndex++
		push("speaking", false)
	}
}
func voiceControl(s string) {
	if !playing() {
		return
	}
	switch s {
	case "暂停":
		os.WriteFile(speechPath, []byte("1"), 0600)
	case "继续":
		os.Remove(speechPath)
	default:
		stopSpeech()
	}
}
func sayAudio(ctx context.Context, p Settings, folder, text, voice, key string) error {
	if voice == "" || voice == "跟随对话" {
		voice = p.Voice
	}
	n := 0
	for i, s := range []string{"女声一", "女声二", "女声三", "男声一", "男声二", "男声三"} {
		if strings.HasPrefix(voice, s) {
			n = i
		}
	}
	id := []string{"Xiaoxiao", "Xiaoyi", "Xiaohan", "Yunyang", "Yunxi", "Yunjian"}[n]
	audio := ""
	if p.Engine == "Azure" {
		if key == "" || !regexp.MustCompile("^[a-z][a-z0-9]{1,38}$").MatchString(p.Region) {
			return errors.New("请先配置 Azure 区域和密钥")
		}
		var buf bytes.Buffer
		xml.EscapeText(&buf, []byte(text))
		xmlText := fmt.Sprintf("<speak version='1.0' xml:lang='zh-CN'><voice name='zh-CN-%sNeural'><prosody rate='%.2f'>%s</prosody></voice></speak>", id, p.Speed, buf.String())
		b, e := do(ctx, "https://"+p.Region+".tts.speech.microsoft.com/cognitiveservices/v1", []byte(xmlText), map[string]string{"Ocp-Apim-Subscription-Key": key, "Content-Type": "application/ssml+xml", "X-Microsoft-OutputFormat": "audio-24khz-48kbitrate-mono-mp3"}, false, 32<<20)
		if e != nil {
			return e
		}
		audio = filepath.Join(folder, "voice.mp3")
		if e = os.WriteFile(audio, b, 0600); e != nil {
			return e
		}
	} else if p.Engine == "离线普通话" || p.Engine == "微软 Edge" {
		rt := filepath.Join(dir, "SpeechRuntime")
		exe := filepath.Join(rt, "python", "Scripts", "python.exe")
		if _, e := os.Stat(exe); e != nil {
			return errors.New("请先运行语音包安装脚本，或改用系统语音")
		}
		audio = filepath.Join(folder, "voice.wav")
		if p.Engine == "微软 Edge" {
			audio = filepath.Join(folder, "voice.mp3")
			if n == 2 {
				id = "Xiaoxiao"
				p.Speed *= 0.9
			}
		}
		cmd := exec.CommandContext(ctx, exe, "-I", "-B", filepath.Join(rt, "Synthesize.py"), audio)
		cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
		raw, _ := json.Marshal(map[string]any{"speaker": []int{6, 16, 15, 71, 81, 68}[n], "speed": p.Speed, "voice": "zh-CN-" + id + "Neural", "text": text})
		cmd.Stdin = bytes.NewReader(raw)
		if e := cmd.Run(); e != nil {
			return errors.New("语音合成失败，请检查语音包或网络。未替换音色。")
		}
	}
	cmd := ps(playPS)
	cmd.Env = append(os.Environ(), "WB_PAUSE="+filepath.Join(folder, "pause"))
	raw, _ := json.Marshal(map[string]any{"audio": audio, "volume": p.Volume, "speed": p.Speed, "text": text})
	cmd.Stdin = strings.NewReader(base64.StdEncoding.EncodeToString(raw))
	if ctx.Err() != nil {
		return ctx.Err()
	}
	if e := cmd.Start(); e != nil {
		return e
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	select {
	case <-ctx.Done():
		cmd.Process.Kill()
		<-done
		return ctx.Err()
	case err := <-done:
		if err != nil {
			return errors.New("请安装中文语音或检查播放设备")
		}
		return nil
	}
}
func speak(text, voice string) {
	if silent() || strings.TrimSpace(text) == "" {
		return
	}
	stopSpeech()
	prefsCopy := prefs
	for _, pair := range strings.Split(prefsCopy.Terms, "\n") {
		a, b, ok := strings.Cut(pair, "=")
		if ok && a != "" && len(a) < 64 && len(b) < 100 {
			text = strings.ReplaceAll(text, a, b)
			if len(text) > 100000 {
				push("feedback", "发音词典展开过长")
				return
			}
		}
	}
	key := ""
	if prefsCopy.Engine == "Azure" {
		key, _ = keyStore.read("Azure", prefsCopy.Region)
	}
	folder, err := os.MkdirTemp("", "Whale-Speech-")
	if err != nil {
		return
	}
	speechPath = filepath.Join(folder, "pause")
	speechIndex++
	id := speechIndex
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Minute)
	speechCancel = cancel
	push("speaking", true)
	go func() {
		defer os.RemoveAll(folder)
		defer cancel()
		e := sayAudio(ctx, prefsCopy, folder, text, voice, key)
		dispatch(func() {
			if id != speechIndex {
				return
			}
			speechCancel = nil
			push("speaking", false)
			if e != nil {
				push("feedback", e.Error())
			} else {
				push("speechEnd", true)
			}
		})
	}()
}

var playSound = syscall.NewLazyDLL("winmm.dll").NewProc("PlaySoundW")
var playingSound []byte
var soundMu sync.Mutex

func cue(name string) {
	soundMu.Lock()
	defer soundMu.Unlock()
	if name == "stop" {
		playSound.Call(0, 0, 0)
		playingSound = nil
		return
	}
	if silent() {
		return
	}
	if name == "系统音乐" {
		call("SendMessageW", mainWindow, 0x319, mainWindow, 14<<16)
		return
	}
	if name == "soft" {
		name = map[string]string{"轻铃": "bowl", "陶瓷": "ceramic", "木音": "wood", "水滴": "water", "竖琴": "harp"}[prefs.Tone]
		if name == "" {
			name = "bowl"
		}
	}
	sound, e := content.ReadFile("desktop/art/" + name + ".wav")
	if e != nil {
		return
	}
	volume := prefs.Volume
	if name == "purr" || name == "ginger" || name == "rust" || name == "tabby" || name == "black" || name == "tuxedo" {
		volume = prefs.CatVolume
	}
	for i := 44; i+1 < len(sound); i += 2 {
		v := int(int16(uint16(sound[i])|uint16(sound[i+1])<<8)) * volume / 100
		sound[i] = byte(v)
		sound[i+1] = byte(v >> 8)
	}
	playSound.Call(0, 0, 0)
	playingSound = sound
	flags := uintptr(7)
	if name == "白噪音" {
		flags |= 8
	}
	playSound.Call(ptr(&playingSound[0]), 0, flags)
}
