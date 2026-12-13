package main

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"os"
	"strings"
)

const dialogScript = "$ErrorActionPreference='Stop';Add-Type -AssemblyName System.Windows.Forms;"

func fileDialog(id int, kind string) {
	go func() {
		var result any
		var err error
		if kind == "outlook" {
			s := "$o=New-Object -ComObject Outlook.Application;$folder=$o.GetNamespace('MAPI').GetDefaultFolder(9);$start=(Get-Date).Date.AddDays(-14);$end=$start.AddDays(90);$v=@($folder.Items|Where-Object {$_.Start -ge $start -and $_.Start -lt $end}|Select-Object -First 400|ForEach-Object {[pscustomobject]@{title=$_.Subject;origin=$_.EntryID;date=$_.Start.ToString('yyyy-MM-dd');time=$_.Start.ToString('HH:mm');minutes=$_.Duration}});ConvertTo-Json -InputObject $v -Compress"
			b, e := ps(s).Output()
			if e != nil {
				err = errors.New("需要本机经典 Outlook 和可访问的日历")
			} else {
				err = json.Unmarshal(b, &result)
			}
		} else {
			script := "$f=New-Object Windows.Forms.OpenFileDialog;$f.Filter='Data|*.zip;*.xml;*.opml;*.csv;*.gpx;*.ics;*.json';if($f.ShowDialog() -eq 'OK'){$f.FileName}"
			if kind == "folder" {
				script = "$f=New-Object Windows.Forms.FolderBrowserDialog;if($f.ShowDialog() -eq 'OK'){$f.SelectedPath}"
			}
			b, e := ps(dialogScript + script).Output()
			if e != nil {
				err = errors.New("无法打开系统文件选择器")
			} else if path := strings.TrimSpace(string(b)); path != "" {
				result, err = readFile(kind, path)
			}
		}
		dispatch(func() { reply(id, result, err) })
	}()
}
func saveDialog(id int, text, format string) {
	if format != "ics" && format != "json" {
		reply(id, nil, errors.New("不支持该格式"))
		return
	}
	go func() {
		b, e := ps(dialogScript + "$f=New-Object Windows.Forms.SaveFileDialog;$f.Filter='WhaleBreath|*." + format + "';$f.FileName='WhaleBreath." + format + "';if($f.ShowDialog() -eq 'OK'){$f.FileName}").Output()
		if path := strings.TrimSpace(string(b)); e == nil && path != "" {
			e = os.WriteFile(path, []byte(text), 0600)
		} else {
			e = errors.New("未导出")
		}
		dispatch(func() { reply(id, nil, e) })
	}()
}
func clipboard(text string) error {
	if len(text) > 16000 {
		return errors.New("文字过长")
	}
	cmd := ps("Set-Clipboard -Value ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:WB_CLIP)))")
	cmd.Env = append(os.Environ(), "WB_CLIP="+base64.StdEncoding.EncodeToString([]byte(text)))
	return cmd.Start()
}
