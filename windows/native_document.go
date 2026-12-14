package main

import (
	"bytes"
	"embed"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// Themes remain native local resources. NavigateToString is limited to 2 MB.
// Keeping images outside the document also avoids base64 copies at every launch.
//
//go:embed desktop/*.html desktop/*.css desktop/*.js desktop/*.json desktop/*.ps1 desktop/*.py desktop/art/* desktop/fonts/*
var content embed.FS

const assetHost = "assets.whaleflow.invalid"
const assetOrigin = "https://" + assetHost

func desktopAssetNames() []string {
	entries, _ := content.ReadDir("desktop/art")
	var result []string
	for _, f := range entries {
		n := f.Name()
		if strings.HasSuffix(n, ".png") && (n == "logo.png" || n == "faces.png" || n == "whale.png" ||
			strings.HasPrefix(n, "theme") || strings.HasPrefix(n, "scene") || strings.HasPrefix(n, "avatar")) {
			result = append(result, n)
		}
	}
	return result
}

func prepareDesktopAssets(root string) (string, error) {
	folder := filepath.Join(root, "Runtime", "UI")
	if err := os.MkdirAll(folder, 0700); err != nil {
		return "", err
	}
	files := map[string]string{"language-data.js": "desktop/language-data.js", "InterVariable.woff2": "desktop/fonts/InterVariable.woff2", "NotoSansSC.woff2": "desktop/fonts/NotoSansSC.woff2"}
	for _, name := range desktopAssetNames() {
		files[name] = "desktop/art/" + name
	}
	for name, source := range files {
		expected, err := content.ReadFile(source)
		if err != nil {
			return "", err
		}
		dest := filepath.Join(folder, name)
		actual, err := os.ReadFile(dest)
		if err == nil && bytes.Equal(actual, expected) {
			continue
		}
		if err = atomicWrite(dest, expected); err != nil {
			return "", fmt.Errorf("%s: %w", name, err)
		}
	}
	return folder, nil
}

func desktopDocument(nonce string) string {
	b, _ := content.ReadFile("desktop/shell.html")
	r := string(b)
	for _, name := range []string{"ui.css", "design.css", "visual.js", "language.js", "contract.js", "rules.js", "goals.js", "core.js", "learning.js", "brief.js", "butler-day.js", "tools.js", "automation.js", "assistant.js", "ui.js", "flow.js", "experience.js", "experience-ui.js"} {
		x, err := content.ReadFile("desktop/" + name)
		if err != nil {
			panic(err)
		}
		r = strings.ReplaceAll(r, "{{"+name+"}}", string(x))
	}
	catalog, _ := content.ReadFile("desktop/language.json")
	r = strings.ReplaceAll(r, "{{english}}", string(catalog))
	art := map[string]string{}
	for _, n := range desktopAssetNames() {
		art[strings.TrimSuffix(n, ".png")] = assetOrigin + "/" + n
	}
	encoded, _ := json.Marshal(art)
	r = strings.ReplaceAll(r, "{{artwork}}", string(encoded))
	for _, n := range []string{"logo", "faces", "whale"} {
		r = strings.ReplaceAll(r, "{{"+n+"}}", assetOrigin+"/"+n+".png")
	}
	return strings.ReplaceAll(r, "{{nonce}}", nonce)
}
