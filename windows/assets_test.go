package main

import (
	"bytes"
	"fmt"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCompanionAnimationAssets(t *testing.T) {
	for coat := 0; coat < 5; coat++ {
		for action := 0; action < 6; action++ {
			f, e := os.Open(fmt.Sprintf("desktop/art/pet%d_%d.png", coat, action))
			if e != nil {
				t.Fatal(e)
			}
			config, e := png.DecodeConfig(f)
			f.Close()
			if e != nil {
				t.Fatal(e)
			}
			if config.Width != 2112 || config.Height != 1280 {
				t.Fatal("companion frame atlas dimensions")
			}
		}
	}
	for i := 0; i < 6; i++ {
		for _, mode := range []string{"Light", "Dark"} {
			f, e := os.Open(fmt.Sprintf("desktop/art/theme%s%d.png", mode, i))
			if e != nil {
				t.Fatal(e)
			}
			config, e := png.DecodeConfig(f)
			f.Close()
			if e != nil || config.Width != 340 || config.Height != 130 {
				t.Fatal("Mac theme image dimensions")
			}
		}
	}
}

func TestNativeDocumentResourceBudget(t *testing.T) {
	html := desktopDocument("fixture")
	if len(html) > 1500000 || strings.Contains(html, "{{") || strings.Contains(html, "data:image/png;base64,") {
		t.Fatal("WebView2 document must stay below NavigateToString's 2 MB limit")
	}
	root := t.TempDir()
	folder, err := prepareDesktopAssets(root)
	if err != nil {
		t.Fatal(err)
	}
	names := desktopAssetNames()
	if len(names) < 28 {
		t.Fatal("missing themed artwork")
	}
	for _, name := range names {
		expected, _ := content.ReadFile("desktop/art/" + name)
		got, err := os.ReadFile(filepath.Join(folder, name))
		if err != nil || !bytes.Equal(got, expected) {
			t.Fatal("artwork mismatch", name, err)
		}
		if strings.HasPrefix(name, "pet") {
			t.Fatal("animation atlases must not be exposed to the page")
		}
	}
	// Re-opening refreshes corrupt cache while preserving user files outside UI.
	name := names[0]
	if err := os.WriteFile(filepath.Join(folder, name), []byte("bad cache"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := prepareDesktopAssets(root); err != nil {
		t.Fatal(err)
	}
	got, _ := os.ReadFile(filepath.Join(folder, name))
	expected, _ := content.ReadFile("desktop/art/" + name)
	if !bytes.Equal(got, expected) {
		t.Fatal("cache repair")
	}
}

func TestBundledFontCache(t *testing.T) {
	folder, e := prepareDesktopAssets(t.TempDir())
	if e != nil {
		t.Fatal(e)
	}
	for _, name := range []string{"InterVariable.woff2", "NotoSansSC.woff2"} {
		shipped, e := content.ReadFile("desktop/fonts/" + name)
		if e != nil || !bytes.HasPrefix(shipped, []byte("wOF2")) {
			t.Fatal("Missing offline font", name, e)
		}
		cached, e := os.ReadFile(filepath.Join(folder, name))
		if e != nil || !bytes.Equal(shipped, cached) {
			t.Fatal("Font cache mismatch", name, e)
		}
	}
}
