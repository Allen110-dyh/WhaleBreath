package main

import (
	"encoding/base64"
	"os"
	"testing"
)

func TestNativeSpeechScriptsParse(t *testing.T) {
	for _, script := range []string{listenPS, playPS, bargeScript} {
		cmd := ps(`$t=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($env:WB_SCRIPT));$tokens=$null;$errors=$null;[void][Management.Automation.Language.Parser]::ParseInput($t,[ref]$tokens,[ref]$errors);if($errors.Count){$errors|ForEach-Object{$_.Message};exit 3}`)
		cmd.Env = append(os.Environ(), "WB_SCRIPT="+base64.StdEncoding.EncodeToString([]byte(script)))
		if out, e := cmd.CombinedOutput(); e != nil {
			t.Fatalf("PowerShell speech parse: %s", out)
		}
	}
}
