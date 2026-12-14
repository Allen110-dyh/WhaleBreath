package main

import (
	"encoding/json"
	"fmt"
	"math"
)

func refreshNativeFonts() {
	old, oldTitle := font, titleFont
	font = makeFont(12, 500)
	titleFont = makeFont(14, 400)
	for _, h := range []uintptr{startBtn, snoozeBtn, skipBtn, doneBtn, postponeBtn} {
		if h != 0 {
			send(h, 0x30, font, 1)
		}
	}
	if noticeLabel != 0 {
		send(noticeLabel, 0x30, titleFont, 1)
	}
	if old != 0 {
		gdi.NewProc("DeleteObject").Call(old)
	}
	if oldTitle != 0 {
		gdi.NewProc("DeleteObject").Call(oldTitle)
	}
}

func verifyNativeTypography(raw string) {
	var p struct {
		Width, DPR, Body, Control, Sidebar, Heading float64
		Fonts                                       bool
	}
	if json.Unmarshal([]byte(raw), &p) != nil || !p.Fonts || p.Body != 13 || p.Control != 12 || p.Sidebar != 13 || p.Heading != 16 {
		fail("Typography mismatch: " + raw)
		return
	}
	var bounds [4]int32
	call("GetClientRect", mainWindow, ptr(&bounds))
	if math.Abs(float64(bounds[2])-p.Width*p.DPR) > 3 {
		fail(fmt.Sprintf("DPI viewport mismatch: physical %d, CSS %.2f at %.2f", bounds[2], p.Width, p.DPR))
	}
	if testDPI > 0 && math.Abs(p.DPR-float64(testDPI)/96) > .01 {
		fail("Rasterization scale mismatch: " + raw)
	}
	if factor, e := view.GetController().GetZoomFactor(); e != nil || math.Abs(factor-1) > .001 {
		fail("Unexpected browser zoom")
	}
	fmt.Printf("PASS native typography: body 13, control 12, sidebar 13, heading 16; fonts loaded; DPI %d; CSS %.2f; DPR %.2f\n", scale, p.Width, p.DPR)
}
