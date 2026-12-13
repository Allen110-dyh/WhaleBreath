package main

import (
	"bufio"
	"encoding/json"
	"os/exec"
	"strings"
)

var bargeProcess *exec.Cmd

const bargeScript = `
Add-Type -AssemblyName System.Speech
$engine=New-Object System.Speech.Recognition.SpeechRecognitionEngine([Globalization.CultureInfo]::GetCultureInfo('zh-CN'))
$words=New-Object System.Speech.Recognition.Choices
$words.Add([string[]]@('暂停播报','继续播报','停止播报','下一条','上一条'))
$builder=New-Object System.Speech.Recognition.GrammarBuilder
$builder.Culture=[Globalization.CultureInfo]::GetCultureInfo('zh-CN');$builder.Append($words)
$engine.LoadGrammar((New-Object System.Speech.Recognition.Grammar($builder)))
$engine.SetInputToDefaultAudioDevice()
Register-ObjectEvent $engine SpeechRecognized -SourceIdentifier WBControl|Out-Null
$engine.RecognizeAsync([System.Speech.Recognition.RecognizeMode]::Multiple)
while($true){
 $event=Wait-Event -SourceIdentifier WBControl -Timeout 1
 if($event){
  if($event.SourceEventArgs.Result.Confidence -ge .8){@{command=$event.SourceEventArgs.Result.Text}|ConvertTo-Json -Compress}
  Remove-Event -EventIdentifier $event.EventIdentifier
 }
}
`

func stopBarge() {
	if bargeProcess != nil {
		_ = bargeProcess.Process.Kill()
		bargeProcess = nil
	}
}
func startBarge(generation int, spoken string) {
	stopBarge()
	script := bargeScript
	if prefs.Language == "en" {
		script = strings.ReplaceAll(script, "zh-CN", "en-US")
		for a, b := range map[string]string{"暂停播报": "pause speech", "继续播报": "resume speech", "停止播报": "stop speech", "下一条": "next item", "上一条": "previous item"} {
			script = strings.ReplaceAll(script, a, b)
		}
	}
	cmd := ps(script)
	output, e := cmd.StdoutPipe()
	if e != nil {
		return
	}
	if cmd.Start() != nil {
		return
	}
	bargeProcess = cmd
	go func() {
		scan := bufio.NewScanner(output)
		for scan.Scan() {
			var msg struct{ Command string }
			if json.Unmarshal(scan.Bytes(), &msg) != nil || msg.Command == "" || strings.Contains(spoken, msg.Command) {
				continue
			}
			command := msg.Command
			dispatch(func() {
				if generation != speechIndex || bargeProcess != cmd || !playing() {
					return
				}
				target := map[string]string{"暂停播报": "暂停", "继续播报": "继续", "停止播报": "停止", "下一条": "下一条", "上一条": "上一条", "pause speech": "暂停", "resume speech": "继续", "stop speech": "停止", "next item": "下一条", "previous item": "上一条"}[strings.ToLower(command)]
				if target != "" {
					voiceControl(target)
				}
			})
		}
		_ = cmd.Wait()
	}()
}
