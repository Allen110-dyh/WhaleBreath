package main

import (
	"image"
	"math"
	"syscall"
	"time"
	"unsafe"
)

type dib struct {
	size               uint32
	width, height      int32
	planes, bits       uint16
	compression, bytes uint32
	x, y               int32
	used, important    uint32
}
type overlayPlane struct {
	window, dc, bmp, old uintptr
	w, h                 int
	pixels               []byte
}

type displayScene struct {
	planes [3]overlayPlane
	x, y   int
	toys   int
}

var animation struct {
	screens []*displayScene
	preview time.Time
	playing bool
}

type monitorInfo struct {
	Size         uint32
	Bounds, Work [4]int32
	Flags        uint32
}

var monitorRects [][4]int32
var monitorVisitor = syscall.NewCallback(func(monitor, dc, rect, context uintptr) uintptr {
	info := monitorInfo{Size: 40}
	if call("GetMonitorInfoW", monitor, ptr(&info)) != 0 && info.Bounds[2] > info.Bounds[0] && info.Bounds[3] > info.Bounds[1] {
		monitorRects = append(monitorRects, info.Bounds)
	}
	return 1
})

func displays() [][4]int32 {
	monitorRects = nil
	call("EnumDisplayMonitors", 0, 0, monitorVisitor, 0)
	if len(monitorRects) == 0 {
		return [][4]int32{{0, 0, int32(call("GetSystemMetrics", 0)), int32(call("GetSystemMetrics", 1))}}
	}
	return monitorRects
}

func (p *overlayPlane) release() {
	if p.window != 0 {
		call("DestroyWindow", p.window)
	}
	if p.old != 0 {
		gdi.NewProc("SelectObject").Call(p.dc, p.old)
	}
	if p.bmp != 0 {
		gdi.NewProc("DeleteObject").Call(p.bmp)
	}
	if p.dc != 0 {
		gdi.NewProc("DeleteDC").Call(p.dc)
	}
	*p = overlayPlane{}
}
func (p *overlayPlane) init(w, h int) bool {
	if w < 1 || h < 1 || w*h > 18000000 {
		return false
	}
	p.w = w
	p.h = h
	p.dc, _, _ = gdi.NewProc("CreateCompatibleDC").Call(0)
	if p.dc == 0 {
		return false
	}
	var first *byte
	meta := dib{size: 40, width: int32(w), height: -int32(h), planes: 1, bits: 32}
	p.bmp, _, _ = gdi.NewProc("CreateDIBSection").Call(p.dc, ptr(&meta), 0, ptr(&first), 0, 0)
	if p.bmp == 0 || first == nil {
		return false
	}
	p.old, _, _ = gdi.NewProc("SelectObject").Call(p.dc, p.bmp)
	p.pixels = unsafe.Slice(first, w*h*4)
	clear(p.pixels)
	// A transparent non-activating tool window never intercepts desktop clicks.
	p.window = create(0, "STATIC", "", 0x80000000, 0x080800a8, 0, 0, w, h, 0)
	return true
}
func (p *overlayPlane) draw(x, y int) {
	size := point{int32(p.w), int32(p.h)}
	pos := point{int32(x), int32(y)}
	zero := point{}
	alpha := [4]byte{0, 0, 255, 1}
	call("UpdateLayeredWindow", p.window, 0, ptr(&pos), ptr(&size), p.dc, ptr(&zero), 0, ptr(&alpha[0]), 2)
	if call("IsWindowVisible", p.window) == 0 {
		call("ShowWindow", p.window, 4)
	}
}
func stopYarn() {
	animation.preview = time.Time{}
	if animation.playing {
		call("KillTimer", mainWindow, 2)
	}
	animation.playing = false
	for _, scene := range animation.screens {
		for i := range scene.planes {
			scene.planes[i].release()
		}
	}
	animation.screens = nil
	atlas = nil
	sea = [3]*image.RGBA{}
	push("preview", false)

}
func fullscreen() bool {
	h := call("GetForegroundWindow")
	if h!=0&&call("GetWindowLongPtrW",h,u(-16))&0xc00000!=0{return false}
    if h == 0 || h == mainWindow || h == popup || h == call("GetShellWindow") || h == call("GetDesktopWindow") {
		return false
	}
	var rect [4]int32
	return call("GetWindowRect", h, ptr(&rect[0])) != 0 && rect[0] <= 0 && rect[1] <= 0 && int(rect[2]) >= int(call("GetSystemMetrics", 0)) && int(rect[3]) >= int(call("GetSystemMetrics", 1))
}
func updateYarn(now time.Time, idle int) {
	preview := !animation.preview.IsZero()
	if !preview && (data.DisableYarn || idle >= 25 || rhythm.yarnAge(now) < 0 || fullscreen()) {
		if animation.playing || preview {
			stopYarn()
		}
		return
	}
	if !preview && rhythm.yarnAge(now) >= float64(prefs.Grace*60) {
		stopYarn()
		action(901)
		return
	}
	if !preview && rhythm.visualAge(now) < 6 {
		if animation.playing {
			stopYarn()
		}
		return
	}
	if !animation.playing {
		if !setCoat(prefs.Theme) {
			stopYarn()
			return
		}
		for _, rect := range displays() {
			w, h := int(rect[2]-rect[0]), int(rect[3]-rect[1])
			scale := math.Min(float64(w)/1080, float64(h)/780)
			scene := &displayScene{x: int(rect[0]), y: int(rect[1])}
			planes := &scene.planes
			cw, ch, bw, bh := int(240*scale), int(200*scale), int(63*scale), int(63*scale)
			if prefs.Theme == 5 {
				cw = int(442 * scale)
				ch = int(212 * scale)
				bw = cw / 2
				bh = ch / 2
			}
			if !planes[0].init(w, h) || !planes[1].init(cw, ch) || !planes[2].init(bw, bh) {
				for j := range planes {
					planes[j].release()
				}
				continue
			}
			planes[0].draw(scene.x, scene.y)
			animation.screens = append(animation.screens, scene)
		}
		if len(animation.screens) == 0 || call("SetTimer", mainWindow, 2, 16, 0) == 0 {
			stopYarn()
			return
		}
		animation.playing = true
		push("preview", true)
		hidePet()
		for _, scene := range animation.screens {
			for i := 1; i < 3; i++ {
				scene.planes[i].draw(scene.x, scene.y)
			}
		}
		if rhythm.Prompt {
			call("SetWindowPos", popup, ^uintptr(0), 0, 0, 0, 0, 0x13)
		}
	}
	frame(now)
}
func frame(now time.Time) {
	if !animation.playing {
		return
	}
	age := rhythm.visualAge(now)
	t := age - 6
	if !animation.preview.IsZero() {
		t = now.Sub(animation.preview).Seconds()
		age = t * 18
		if t >= 12 {
			stopYarn()
			return
		}
	}
	if t < 0 {
		stopYarn()
		return
	}
	for i, screen := range animation.screens {
		if !prefs.Motion {
			t = 2.6
		}
		if prefs.Theme == 5 {
			screen.ocean(t+float64(i), math.Min(1, age/180))
		} else {
			screen.paint(t+float64(i)*1.2, pileCount(age))
		}
	}
}
func (screen *displayScene) paint(t float64, count int) {
	floor, cat, ball := &screen.planes[0], &screen.planes[1], &screen.planes[2]
	if count > screen.toys {
		for i := screen.toys; i < count; i++ {
			a := fall(i, float64(floor.w), float64(floor.h))
			paintToy(floor.pixels, floor.w, floor.h, a.index, int(a.x-a.size/2), int(a.y-a.size/2), int(a.size), int(a.size), false)
		}
		screen.toys = count
		floor.draw(screen.x, screen.y)
	}
	p := chaseAt(t, float64(floor.w), float64(floor.h))
	clear(cat.pixels)
	paintToy(cat.pixels, cat.w, cat.h, p.sprite, 0, 0, cat.w, cat.h, p.flipped)
	cat.draw(screen.x+int(math.Round(p.x))-cat.w/2, screen.y+int(math.Round(p.y))-cat.h/2)
	clear(ball.pixels)
	paintToy(ball.pixels, ball.w, ball.h, p.ball, 0, 0, ball.w, ball.h, false)
	ball.draw(screen.x+int(math.Round(p.ballX))-ball.w*59/128, screen.y+int(math.Round(p.ballY))-ball.h*55/128)
}
