package main

import (
	"bufio"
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
	"unicode/utf16"
)

var microphone *exec.Cmd
var recordPath string
var speechCancel context.CancelFunc
var speechIndex int
var speechPath string
var speechChapter, speechCount int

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
$draft=$false;$ending=$false;$lastPartial=''
while($true){
 foreach($event in @(Get-Event)){
   if($event.SourceIdentifier -eq 'WBWords'){$all+=$event.SourceEventArgs.Result.Text;$part='';$last=$clock.ElapsedMilliseconds}
   if($event.SourceIdentifier -eq 'WBPartial'){$part=$event.SourceEventArgs.Result.Text;$last=$clock.ElapsedMilliseconds}
   Remove-Event -EventIdentifier $event.EventIdentifier
 }
 if($part -ne $lastPartial){$lastPartial=$part;@{partial=$all+$part}|ConvertTo-Json -Compress}
 $ms=$clock.ElapsedMilliseconds
 $incomplete=($all+$part) -match '(然后|还有|以及|目标是|包括|首先|其次|我想|那个|就是|嗯|呃)[，,。 ]*$'
 $gap=[double]$env:WB_GAP
 if($incomplete){$gap=[Math]::Max($gap*2,8000)}
 if($ending){break}
 if(($ms -gt 120000) -or ($ms -gt 12000 -and $last -eq 0)){$draft=$true;$ending=$true}
 if((Test-Path -LiteralPath $env:WB_DONE) -or ($env:WB_AUTO -eq '1' -and $last -gt 0 -and ($ms-$last) -gt $gap)){$ending=$true}
 if($ending){if($incomplete){$draft=$true};$engine.RecognizeAsyncStop();Start-Sleep -Milliseconds 450}else{Start-Sleep -Milliseconds 80}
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
	script := listenPS
	if prefs.Language == "en" {
		script = strings.ReplaceAll(script, "zh-CN", "en-US")
	}
	cmd := ps(script)
	auto := "0"
	if kind == "auto" || kind == "diary" {
		auto = "1"
	}
	cmd.Env = append(os.Environ(), "WB_DONE="+recordPath, "WB_AUTO="+auto, fmt.Sprintf("WB_GAP=%.0f", max(1, prefs.PauseSeconds)*1000))
	output, e := cmd.StdoutPipe()
	if e != nil {
		return e
	}
	if e := cmd.Start(); e != nil {
		return errors.New("无法启动语音识别")
	}
	microphone = cmd
	push("recording", "正在听 · 再按一次发送")
	if call("IsWindowVisible", mainWindow) == 0 {
		notify("正在录音 · 再按一次发送，托盘菜单可取消", false)
	}
	go func(path string) {
		var buf []byte
		scanner := bufio.NewScanner(output)
		scanner.Buffer(make([]byte, 4096), 2<<20)
		for scanner.Scan() {
			line := append([]byte(nil), scanner.Bytes()...)
			var event struct{ Partial string }
			if json.Unmarshal(line, &event) == nil && event.Partial != "" {
				words := event.Partial
				dispatch(func() {
					if microphone == cmd {
						push("transcriptPartial", words)
					}
				})
			} else {
				buf = line
			}
		}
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
			if err != nil || json.Unmarshal(buf, &r) != nil {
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
$index=-1;$pause=Test-Path -LiteralPath $env:WB_PAUSE
function QuietNow {
 if(-not $opt.quietEnabled){return $false}
 $clock=Get-Date;$m=$clock.Hour*60+$clock.Minute
 $a=[int]$opt.quietStart;$b=[int]$opt.quietEnd
 if($a -eq $b){return $true}
 if($a -lt $b){return ($m -ge $a -and $m -lt $b)}
 return ($m -ge $a -or $m -lt $b)
}
function Report-Part([int]$i,[int]$count){@{index=$i;count=$count}|ConvertTo-Json -Compress}
if($opt.audio){
 Add-Type -AssemblyName PresentationCore
 function Pump {
  $frame=New-Object Windows.Threading.DispatcherFrame
  $done=[Action]({$frame.Continue=$false}.GetNewClosure())
  [void][Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background,$done)
  [Windows.Threading.Dispatcher]::PushFrame($frame)
  Start-Sleep -Milliseconds 25
 }
 $starts=@($opt.starts);if($starts.Count -eq 0){$starts=@(0)}
 $player=New-Object Windows.Media.MediaPlayer
 $player.Volume=$opt.volume/100.0;$player.Open([uri]$opt.audio)
 $wait=0
 while($wait -lt 250 -and -not $player.NaturalDuration.HasTimeSpan){Pump;$wait++}
 if(-not $player.NaturalDuration.HasTimeSpan){throw '音频无法打开'}
 if(-not $pause){$player.Play()}
 while($true){
  if(QuietNow){break}
  if(Test-Path -LiteralPath $env:WB_SEEK){
   try{$next=[int](Get-Content -LiteralPath $env:WB_SEEK -Raw);Remove-Item -LiteralPath $env:WB_SEEK -ErrorAction SilentlyContinue
    if($next -ge 0 -and $next -lt $starts.Count){$player.Position=[TimeSpan]::FromSeconds([double]$starts[$next]);$index=$next;Report-Part $index $starts.Count}
   }catch{}
  }
  $flag=Test-Path -LiteralPath $env:WB_PAUSE
  if($flag -ne $pause){$pause=$flag;if($pause){$player.Pause()}else{$player.Play()}}
  $part=0;for($j=1;$j -lt $starts.Count;$j++){if($player.Position.TotalSeconds -ge [double]$starts[$j]){$part=$j}}
  if($part -ne $index){$index=$part;Report-Part $index $starts.Count}
  if($player.Position.TotalMilliseconds+5 -ge $player.NaturalDuration.TimeSpan.TotalMilliseconds){break}
  Pump
 }
 $player.Stop();$player.Close()
}else{
 Add-Type -AssemblyName System.Speech
 $s=New-Object System.Speech.Synthesis.SpeechSynthesizer
 $culture=if($opt.language -eq 'en'){'en-US'}else{'zh-CN'}
 $list=@($s.GetInstalledVoices()|Where-Object {$_.Enabled -and $_.VoiceInfo.Culture.Name -eq $culture})
 if($list.Count -eq 0){throw 'The selected language has no installed system voice'}
 $gender=if($opt.male){[System.Speech.Synthesis.VoiceGender]::Male}else{[System.Speech.Synthesis.VoiceGender]::Female}
 $matching=@($list|Where-Object {$_.VoiceInfo.Gender -eq $gender})
 if($matching.Count -eq 0){throw 'No matching system voice. Choose an offline or Edge voice in settings.'}
 $choice=[Math]::Min([int]$opt.voiceIndex,$matching.Count-1)
 $s.SelectVoice($matching[$choice].VoiceInfo.Name);$s.Rate=[Math]::Round(($opt.speed-1)*8);$s.Volume=$opt.volume
 Register-ObjectEvent $s SpeakProgress -SourceIdentifier WBReadProgress | Out-Null
 $chars=@($opt.chars);if($chars.Count -eq 0){$chars=@(0)}
 $offset=0;$prompt=$s.SpeakAsync($opt.text)
 if($pause){$s.Pause()}
 while($true){
  if(QuietNow){break}
  if(Test-Path -LiteralPath $env:WB_SEEK){
   try{$next=[int](Get-Content -LiteralPath $env:WB_SEEK -Raw);Remove-Item -LiteralPath $env:WB_SEEK -ErrorAction SilentlyContinue
    if($next -ge 0 -and $next -lt $chars.Count){
     $s.SpeakAsyncCancelAll();$offset=[int]$chars[$next];$prompt=$s.SpeakAsync($opt.text.Substring($offset));$index=$next;Report-Part $index $chars.Count
    }
   }catch{}
  }
  foreach($event in @(Get-Event -SourceIdentifier WBReadProgress -ErrorAction SilentlyContinue)){
   $position=$offset+$event.SourceEventArgs.CharacterPosition;$part=0
   for($j=1;$j -lt $chars.Count;$j++){if($position -ge [int]$chars[$j]){$part=$j}}
   if($part -ne $index){$index=$part;Report-Part $index $chars.Count}
   Remove-Event -EventIdentifier $event.EventIdentifier
  }
  $flag=Test-Path -LiteralPath $env:WB_PAUSE
  if($flag -ne $pause){$pause=$flag;if($pause){$s.Pause()}else{$s.Resume()}}
  if($prompt.IsCompleted){break}
  Start-Sleep -Milliseconds 35
 }
 $s.SpeakAsyncCancelAll();$s.Dispose()
}

`

func stopSpeech() {
	stopBarge()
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
		push("speechPaused", true)
		os.WriteFile(speechPath, []byte("1"), 0600)
	case "继续":
		push("speechPaused", false)
		os.Remove(speechPath)
	case "下一条", "上一条":
		target := speechChapter + 1
		if s == "上一条" {
			target = speechChapter - 1
		}
		target = max(0, min(max(0, speechCount-1), target))
		_ = atomicWrite(filepath.Join(filepath.Dir(speechPath), "seek"), []byte(fmt.Sprint(target)))
	default:
		stopSpeech()
	}
}
func synthesizeAudio(ctx context.Context, p Settings, folder, text, voice, key string, parts []string, result *string) error {
	if voice == "" || voice == "跟随对话" {
		voice = p.Voice
	}
	n := 0
	for i, s := range []string{"Serena · 轻柔女声", "清亮女声", "Sohee · 舒缓女声", "Uncle Fu · 沉稳男声", "青年男声", "低沉男声"} {
		if voice == s || strings.HasPrefix(voice, []string{"女声一", "女声二", "女声三", "男声一", "男声二", "男声三"}[i]) {
			n = i
		}
	}
	id := []string{"Xiaoxiao", "Xiaoyi", "Xiaohan", "Yunyang", "Yunxi", "Yunjian"}[n]
	locale := "zh-CN"
	if p.Language == "en" {
		id = []string{"Jenny", "Aria", "Michelle", "Guy", "Davis", "Jason"}[n]
		locale = "en-US"
	}
	audio := ""
	if p.Engine == "在线自然语音" || p.Engine == "本机 Qwen" {
		b, e := naturalSpeech(ctx, p, text, n, key)
		if e != nil {
			return e
		}
		audio = filepath.Join(folder, "voice.wav")
		if e = os.WriteFile(audio, b, 0600); e != nil {
			return e
		}
	} else if p.Engine == "Azure" {
		if key == "" || !regexp.MustCompile("^[a-z][a-z0-9]{1,38}$").MatchString(p.Region) {
			return errors.New("请先配置 Azure 区域和密钥")
		}
		var buf bytes.Buffer
		xml.EscapeText(&buf, []byte(text))
		xmlText := fmt.Sprintf("<speak version='1.0' xml:lang='%s'><voice name='%s-%sNeural'><prosody rate='%.2f'>%s</prosody></voice></speak>", locale, locale, id, p.Speed, buf.String())
		b, e := do(ctx, "https://"+p.Region+".tts.speech.microsoft.com/cognitiveservices/v1", []byte(xmlText), map[string]string{"Ocp-Apim-Subscription-Key": key, "Content-Type": "application/ssml+xml", "X-Microsoft-OutputFormat": "riff-24khz-16bit-mono-pcm"}, false, 32<<20)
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
			if n == 2 && p.Language != "en" {
				id = "Xiaoxiao"
				p.Speed *= 0.9
			}
		}
		cmd := exec.CommandContext(ctx, exe, "-I", "-B", filepath.Join(rt, "Synthesize.py"), audio)
		cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
		raw, _ := json.Marshal(map[string]any{"speaker": []int{6, 16, 15, 71, 81, 68}[n], "speed": p.Speed, "voice": locale + "-" + id + "Neural", "text": text, "parts": parts})
		cmd.Stdin = bytes.NewReader(raw)
		if e := cmd.Run(); e != nil {
			return errors.New("语音合成失败，请检查语音包或网络。未替换音色。")
		}
	}
	*result = audio
	return nil
}
func sayAudio(ctx context.Context, p Settings, folder, text, voice, key string, parts []string, generation int) error {
	if len(parts) == 0 {
		parts = []string{text}
	}
	text = strings.Join(parts, "\n")
	audio := ""
	if len(parts) > 1 && (p.Engine == "Azure" || p.Engine == "在线自然语音" || p.Engine == "本机 Qwen") {
		results := make([][]byte, len(parts))
		failures := make([]error, len(parts))
		var wg sync.WaitGroup
		limit := make(chan struct{}, 2)
		for i, line := range parts {
			wg.Add(1)
			go func(i int, line string) {
				defer wg.Done()
				select {
				case limit <- struct{}{}:
				case <-ctx.Done():
					failures[i] = ctx.Err()
					return
				}
				defer func() { <-limit }()
				sub := filepath.Join(folder, fmt.Sprint("part-", i))
				if e := os.MkdirAll(sub, 0700); e != nil {
					failures[i] = e
					return
				}
				file := ""
				if e := synthesizeAudio(ctx, p, sub, line, voice, key, nil, &file); e != nil {
					failures[i] = e
					return
				}
				results[i], failures[i] = os.ReadFile(file)
			}(i, line)
		}
		wg.Wait()
		for _, e := range failures {
			if e != nil {
				return e
			}
		}
		data, starts, e := joinWaves(results)
		if e != nil {
			return e
		}
		audio = filepath.Join(folder, "reading.wav")
		if e = os.WriteFile(audio, data, 0600); e != nil {
			return e
		}
		metadata, _ := json.Marshal(starts)
		if e = os.WriteFile(filepath.Join(folder, "chapters.json"), metadata, 0600); e != nil {
			return e
		}
	} else if e := synthesizeAudio(ctx, p, folder, text, voice, key, parts, &audio); e != nil {
		return e
	}

	starts := []float64{0}
	if b, e := os.ReadFile(filepath.Join(folder, "chapters.json")); e == nil {
		_ = json.Unmarshal(b, &starts)
	}
	if len(starts) == 0 {
		starts = []float64{0}
	}
	chars := []int{0}
	at := 0
	for i, line := range parts {
		if i > 0 {
			chars = append(chars, at)
		}
		at += len(utf16.Encode([]rune(line))) + 1
	}
	cmd := ps(playPS)
	cmd.Env = append(os.Environ(), "WB_PAUSE="+filepath.Join(folder, "pause"), "WB_SEEK="+filepath.Join(folder, "seek"))
	raw, _ := json.Marshal(map[string]any{"audio": audio, "volume": p.Volume, "speed": p.Speed, "text": text, "starts": starts, "chars": chars, "language": p.Language, "quietStart": quietMinute(p.QuietStart, 0), "quietEnd": quietMinute(p.QuietEnd, 540), "quietEnabled": p.QuietEnabled == nil || *p.QuietEnabled, "male": voiceSlot(voice, p.Voice) >= 3, "voiceIndex": voiceSlot(voice, p.Voice) % 3})
	cmd.Stdin = strings.NewReader(base64.StdEncoding.EncodeToString(raw))
	if ctx.Err() != nil {
		return ctx.Err()
	}
	output, e := cmd.StdoutPipe()
	if e != nil {
		return e
	}
	if e := cmd.Start(); e != nil {
		return e
	}
	done := make(chan error, 1)
	go func() {
		scan := bufio.NewScanner(output)
		for scan.Scan() {
			var event struct {
				Index *int
				Count int
			}
			if json.Unmarshal(scan.Bytes(), &event) == nil && event.Index != nil {
				index, count := *event.Index, event.Count
				dispatch(func() {
					if speechIndex == generation {
						speechChapter = index
						speechCount = count
						push("speechProgress", map[string]any{"index": index, "count": count})
					}
				})
			}
		}
		done <- cmd.Wait()
	}()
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
func speak(text, voice string) { speakParts(text, voice, nil, false) }
func speakParts(text, voice string, parts []string, allowInterrupt bool) {
	if silent() || strings.TrimSpace(text) == "" {
		return
	}
	stopSpeech()
	if len(parts) == 0 {
		parts = strings.Split(text, "\n")
	}
	clean := parts[:0]
	for _, line := range parts {
		if strings.TrimSpace(line) != "" {
			clean = append(clean, strings.TrimSpace(line))
		}
	}
	parts = clean
	if len(parts) == 0 || len(parts) > 128 {
		return
	}
	prefsCopy := prefs
	for _, pair := range strings.Split(prefsCopy.Terms, "\n") {
		a, b, ok := strings.Cut(pair, "=")
		if ok && a != "" && len(a) < 64 && len(b) < 100 {
			if prefsCopy.Language == "en" && b != "" && map[string]string{"COMSOL": "康索尔", "LaTeX": "拉泰赫", "Zotero": "佐泰罗"}[a] == b {
				continue
			}
			text = strings.ReplaceAll(text, a, b)
			for i := range parts {
				parts[i] = strings.ReplaceAll(parts[i], a, b)
			}
			if len(text) > 100000 {
				push("feedback", "发音词典展开过长")
				return
			}
		}
	}
	key := ""
	if prefsCopy.Engine == "自动选择自然语音" {
		if k, _ := keyStore.read("Azure", prefsCopy.Region); k != "" {
			prefsCopy.Engine = "Azure"
			key = k
		} else if _, e := os.Stat(filepath.Join(dir, "SpeechRuntime", "kokoro-zh-v1_1", "model.onnx")); e == nil {
			prefsCopy.Engine = "离线普通话"
		} else if _, e := os.Stat(filepath.Join(dir, "SpeechRuntime", "python", "Scripts", "python.exe")); e == nil {
			prefsCopy.Engine = "微软 Edge"
		} else {
			prefsCopy.Engine = "系统语音"
		}
	}
	if prefsCopy.Engine == "在线自然语音" {
		if prefsCopy.SpeechProvider == "azure" {
			prefsCopy.Engine = "Azure"
		} else if prefsCopy.SpeechProvider == "edge" {
			prefsCopy.Engine = "微软 Edge"
		} else {
			key, _ = keyStore.read("Speech:"+prefsCopy.SpeechProvider, prefsCopy.SpeechEndpoint)
		}
	}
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
	deadline := time.Now().Add(15 * time.Minute)
	now := time.Now()
	if boundary, ok := nextQuietBoundary(now, prefsCopy, true); ok && boundary.Before(deadline) {
		deadline = boundary
	}
	ctx, cancel := context.WithDeadline(context.Background(), deadline)
	speechCancel = cancel
	push("speaking", true)
	if allowInterrupt && prefsCopy.BargeIn && prefsCopy.Continuous {
		startBarge(id, text)
	}
	go func() {
		defer os.RemoveAll(folder)
		defer cancel()
		e := sayAudio(ctx, prefsCopy, folder, text, voice, key, parts, id)
		dispatch(func() {
			if id != speechIndex {
				return
			}
			speechCancel = nil
			stopBarge()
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
var musicStarted bool
var soundMu sync.Mutex

func cue(name string) {
	soundMu.Lock()
	defer soundMu.Unlock()
	if name == "stop" {
		if musicStarted {
			call("SendMessageW", mainWindow, 0x319, mainWindow, 47<<16)
			musicStarted = false
		}
		playSound.Call(0, 0, 0)
		playingSound = nil
		return
	}
	if silent() {
		return
	}
	if name == "系统音乐" {
		call("SendMessageW", mainWindow, 0x319, mainWindow, 46<<16)
		musicStarted = true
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
	if prefs.CueVolume != nil {
		volume = *prefs.CueVolume
	}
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

var quietBoundaryTimer *time.Timer

func armNightSilence() {
	if quietBoundaryTimer != nil {
		quietBoundaryTimer.Stop()
		quietBoundaryTimer = nil
	}
	if testMode || mainWindow == 0 {
		return
	}
	next, ok := nextQuietBoundary(time.Now(), prefs, false)
	if !ok {
		return
	}
	quietBoundaryTimer = time.AfterFunc(time.Until(next), func() {
		dispatch(func() {
			if silent() {
				stopSpeech()
				cue("stop")
			}
			armNightSilence()
		})
	})
}
