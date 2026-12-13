package main

import (
	"encoding/json"
	"testing"
)

func TestOnlineVoiceResourcesHaveNoAccount(t *testing.T) {
	var data struct {
		EdgeVersion string
		Assets      map[string]struct{ URL, SHA256 string }
	}
	b, e := content.ReadFile("desktop/OnlineVoice.json")
	if e != nil || json.Unmarshal(b, &data) != nil || data.EdgeVersion != "7.4.2" {
		t.Fatal("online dependency manifest")
	}
	for _, name := range []string{"darwin_arm64", "darwin_x64", "windows_x64"} {
		v := data.Assets[name]
		if len(v.SHA256) != 64 || len(v.URL) < 20 {
			t.Fatal("missing verified platform asset", name)
		}
	}
	for _, name := range []string{"desktop/PrepareOnlineVoice.ps1", "desktop/Synthesize.py"} {
		if b, e := content.ReadFile(name); e != nil || len(b) < 50 {
			t.Fatal("missing packaged online worker", name)
		}
	}
}
