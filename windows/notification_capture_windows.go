package main

import (
	"fmt"
	"image"
	"image/png"
	"os"
	"path/filepath"
	"unsafe"
)

func captureNoticeTest() {
	if !testMode {
		return
	}
	folder := os.Getenv("WHALE_UI_OUTPUT")
	if folder == "" {
		return
	}
	var r [4]int32
	call("GetWindowRect", popup, ptr(&r))
	w, h := int(r[2]-r[0]), int(r[3]-r[1])
	if w <= 0 || h <= 0 || w*h > 4000000 {
		return
	}
	src := call("GetDC", 0)
	defer call("ReleaseDC", 0, src)
	dc, _, _ := gdi.NewProc("CreateCompatibleDC").Call(src)
	defer gdi.NewProc("DeleteDC").Call(dc)
	var pixels *byte
	meta := dib{size: 40, width: int32(w), height: -int32(h), planes: 1, bits: 32}
	bitmap, _, _ := gdi.NewProc("CreateDIBSection").Call(dc, ptr(&meta), 0, ptr(&pixels), 0, 0)
	if bitmap == 0 || pixels == nil {
		return
	}
	old, _, _ := gdi.NewProc("SelectObject").Call(dc, bitmap)
	defer func() { gdi.NewProc("SelectObject").Call(dc, old); gdi.NewProc("DeleteObject").Call(bitmap) }()
	ok, _, _ := gdi.NewProc("BitBlt").Call(dc, 0, 0, u(w), u(h), src, u(int(r[0])), u(int(r[1])), 0x40cc0020)
	if ok == 0 {
		return
	}
	bgra := unsafe.Slice(pixels, w*h*4)
	out := image.NewRGBA(image.Rect(0, 0, w, h))
	for i := 0; i < len(bgra); i += 4 {
		out.Pix[i] = bgra[i+2]
		out.Pix[i+1] = bgra[i+1]
		out.Pix[i+2] = bgra[i]
		out.Pix[i+3] = 255
	}
	if os.MkdirAll(folder, 0700) != nil {
		return
	}
	f, e := os.Create(filepath.Join(folder, fmt.Sprintf("notification-native-%d.png", scale)))
	if e != nil {
		return
	}
	_ = png.Encode(f, out)
	_ = f.Close()
}
