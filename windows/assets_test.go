package main

import (
	"fmt"
	"image/png"
	"os"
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
			if config.Width != 1408 || config.Height != 1280 {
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
