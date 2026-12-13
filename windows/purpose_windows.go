package main

import "strings"

func foregroundKind(app string) string {
	s := strings.ToLower(app)
	for _, rule := range []struct{ words, kind string }{
		{"zotero pdf acrobat skim mendeley kindle", "literature"},
		{"matlab comsol ansys abaqus origin", "simulation"},
		{"winword word typora tex overleaf notion obsidian", "document"},
		{"claude chatgpt codex deepseek lmstudio", "ai"},
		{"code studio pycharm intellij idea sublime xcode", "coding"},
		{"chrome edge firefox brave arc vivaldi", "browser"},
		{"potplayer vlc bilibili netflix mpv music spotify", "video"},
	} {
		for _, word := range strings.Fields(rule.words) {
			if strings.Contains(s, word) {
				return rule.kind
			}
		}
	}
	return "other"
}
