package main

import (
	"bytes"
	"fmt"
	"image"
	"image/draw"
	"image/png"
	"math"
	"sync"
	"sync/atomic"
	"time"
)

var pet overlayPlane
var coat, petRow, petX, petY int
var petStarted, playUntil time.Time
var petSheet *image.RGBA
var sheetRow int
var petTools uintptr
var petRate int
var pressed, dragging bool
var origin point
var oldX, oldY int
var sea [3]*image.RGBA
var petRaster MotionRaster
var petBefore []byte
var petBlendAt time.Time
var petLoading = -1
var petGeneration atomic.Uint64
var petDecode sync.Mutex

func requestPetSheet(row int) {
	if petLoading == row {
		return
	}
	petLoading = row
	token := petGeneration.Add(1)
	chosen, window := coat, pet.window
	go func() {
		petDecode.Lock()
		if token != petGeneration.Load() {
			petDecode.Unlock()
			return
		}
		img := resource(fmt.Sprintf("pet%d_%d", chosen, row))
		petDecode.Unlock()
		dispatch(func() {
			if token != petGeneration.Load() || pet.window != window || coat != chosen {
				return
			}
			petLoading = -1
			if img == nil {
				return
			}
			petBefore = append(petBefore[:0], pet.pixels...)
			petBlendAt = time.Now()
			petSheet = img
			sheetRow = row
			petStarted = time.Now()
			petRaster.reset()
			petFrame()
		})
	}()
}

func resource(name string) *image.RGBA {
	b, e := content.ReadFile("desktop/art/" + name + ".png")
	if e != nil {
		return nil
	}
	src, e := png.Decode(bytes.NewReader(b))
	if e != nil {
		return nil
	}
	dst := image.NewRGBA(src.Bounds())
	draw.Draw(dst, src.Bounds(), src, image.Point{}, draw.Src)
	return dst
}
func setCoat(i int) bool {
	if i == 5 {
		for j := range sea {
			sea[j] = resource(fmt.Sprint("ocean", j))
			if sea[j] == nil {
				return false
			}
		}
		return true
	}
	if !loadArt() {
		return false
	}
	if i != 0 {
		src := resource(fmt.Sprint("run", i))
		if src == nil {
			return false
		}
		draw.Draw(atlas, src.Bounds(), src, image.Point{}, draw.Src)
	}
	return true
}
func paintSlice(p *overlayPlane, img *image.RGBA, x0, y0, width, height int, flip bool) {
	if img == nil {
		return
	}
	b := p.pixels
	for y := 0; y < p.h; y++ {
		off := (y0 + y*height/p.h) * img.Stride
		for x := 0; x < p.w; x++ {
			sx := x * width / p.w
			if flip {
				sx = width - 1 - sx
			}
			i := (y*p.w + x) * 4
			j := off + (x0+sx)*4
			b[i], b[i+1], b[i+2], b[i+3] = img.Pix[j+2], img.Pix[j+1], img.Pix[j], img.Pix[j+3]
		}
	}
}
func hidePet() {
	petGeneration.Add(1)
	petLoading = -1
	petRaster.reset()
	petBefore = nil
	if petTools != 0 {
		call("DestroyWindow", petTools)
		petTools = 0
	}
	petRate = 0
	if pet.window != 0 {
		call("KillTimer", mainWindow, 3)
		pet.release()
	}
	petSheet = nil
	pressed = false
	dragging = false
}
func currentPet() int {
	if prefs.Theme == 5 {
		return max(0, min(4, prefs.CatCoat))
	}
	return prefs.Theme
}
func visiblePet() bool {
	return !locked && !blocking && !animation.playing && prefs.Pet != "隐藏" && (prefs.Pet != "仅休息" || !rhythm.Until.IsZero() || time.Now().Before(playUntil))
}
func updatePet() {
	if !visiblePet() || testMode {
		hidePet()
		return
	}
	size := max(60, min(prefs.PetSize, 155)) * scale / 96
	if pet.window != 0 && coat == currentPet() && pet.w == size*176/100 {
		return
	}
	hidePet()
	coat = currentPet()
	petSheet = resource(fmt.Sprintf("pet%d_0", coat))
	if petSheet == nil || !pet.init(size*176/100, size*160/100) {
		hidePet()
		return
	}
	call("DestroyWindow", pet.window)
	pet.window = create(0, "WhaleBreath.Main", "小鲸桌面伙伴", 0x80000000, 0x08080088, 0, 0, pet.w, pet.h, 0)
	petX = int(call("GetSystemMetrics", 0)) - pet.w - 42
	petY = int(call("GetSystemMetrics", 1)) - pet.h - 88
	if prefs.PetX != nil && prefs.PetY != nil {
		for _, r := range displays() {
			x, y := *prefs.PetX, *prefs.PetY
			if x+pet.w/2 >= int(r[0]) && x+pet.w/2 < int(r[2]) && y+pet.h/2 >= int(r[1]) && y+pet.h/2 < int(r[3]) {
				petX = x
				petY = y
				break
			}
		}
	}
	petRaster.reset()
	petStarted = time.Now()
	petRow = 0
	sheetRow = 0
	call("SetTimer", mainWindow, 3, 16, 0)
	petFrame()
}
func petFrame() {
	if pet.window == 0 {
		return
	}
	age := time.Since(petStarted).Seconds()
	updatePetTools()
	row := petRow
	if prefs.Asleep {
		row = 5
	}
	if sheetRow != row {
		requestPetSheet(row)
		return
	}
	rate := 16
	if row == 0 || row == 5 {
		rate = 33
	}
	if !prefs.Motion {
		rate = 250
	}
	if rate != petRate {
		call("SetTimer", mainWindow, 3, uintptr(rate), 0)
		petRate = rate
	}
	spec := motionSpec()
	position, done := spec.position(row, age)
	if done {
		petRow = 0
		requestPetSheet(0)
		return
	}
	if !prefs.Motion {
		position = 0
	}
	petRaster.draw(pet.pixels, pet.w, pet.h, petSheet, spec, position, row == 0 || row == 5, row)
	if len(petBefore) == len(pet.pixels) {
		elapsed := time.Since(petBlendAt).Seconds() / 0.22
		if elapsed < 1 {
			t := elapsed * elapsed * elapsed * (elapsed*(elapsed*6-15) + 10)
			blendPixels(pet.pixels, petBefore, pet.pixels, t)
		} else {
			petBefore = nil
		}
	}
	pet.draw(petX, petY)
}
func petCommand(label string) {
	if prefs.Pet == "隐藏" {
		push("feedback", "请在通用与外观中打开桌面伙伴")
		return
	}
	playUntil = time.Now().Add(7 * time.Second)
	if label == "玩球" {
		animation.preview = time.Now()
		updateYarn(time.Now(), 0)
		hidePet()
		return
	}
	if label == "睡觉" || label == "唤醒" || prefs.Asleep {
		prefs.Asleep = label == "睡觉"
		push("petChange", map[string]any{"asleep": prefs.Asleep})
	}
	updatePet()
	petGeneration.Add(1)
	petLoading = -1
	petRow = map[string]int{"抚摸": 1, "投喂": 2, "击掌": 3, "叫一声": 4, "睡觉": 5}[label]
	petStarted = time.Now()
	if prefs.PetSound && visiblePet() && !silent() {
		if label == "抚摸" {
			cue("purr")
		}
		if label == "叫一声" {
			cue([]string{"ginger", "tabby", "black", "tuxedo", "rust"}[coat])
		}
	}
	petFrame()
}
func petMessage(m uint32) bool {
	var p point
	call("GetCursorPos", ptr(&p))
	switch m {
	case 0x201:
		pressed = true
		dragging = false
		origin = p
		oldX = petX
		oldY = petY
		call("SetCapture", pet.window)
	case 0x200:
		if pressed {
			dx := int(p.X - origin.X)
			dy := int(p.Y - origin.Y)
			if dx*dx+dy*dy > 25 {
				dragging = true
			}
			if dragging {
				petX = oldX + dx
				petY = oldY + dy
				pet.draw(petX, petY)
			}
		}
	case 0x202:
		call("ReleaseCapture")
		pressed = false
		if dragging {
			dragging = false
			push("petChange", map[string]any{"petX": petX, "petY": petY})
		} else if prefs.Asleep {
			petCommand("唤醒")
		} else if int(p.Y)-petY < pet.h/2 {
			petCommand("抚摸")
		} else {
			petCommand("击掌")
		}
	case 0x205:
		m := call("CreatePopupMenu")
		defer call("DestroyMenu", m)
		options := []string{"抚摸", "投喂", "击掌", "叫一声", "玩球", "睡觉", "唤醒", "糯米", "松针", "墨玉", "跳豆", "栗子", "隐藏伙伴"}
		for i, v := range options {
			call("AppendMenuW", m, 0, u(i+1), ptr(w(uiText(v))))
		}
		sel := int(call("TrackPopupMenu", m, 0x102, uintptr(p.X), uintptr(p.Y), 0, pet.window, 0)) - 1
		if sel >= 0 && sel < 7 {
			petCommand(options[sel])
		} else if sel >= 7 && sel <= 11 {
			push("petChange", map[string]any{"theme": sel - 7})
		} else if sel == 12 {
			push("petChange", map[string]any{"pet": "隐藏"})
		}
	default:
		return false
	}
	return true
}
func (s *displayScene) ocean(t, progress float64) {
	floor := &s.planes[0]
	if int(t*7) != s.toys || s.toys == 0 {
		b := floor.pixels
		depth := int((.16 + .84*progress) * float64(floor.h))
		// Same colour at the same depth, with a lightweight sinusoidal crest.
		clear(b)
		for y := max(0, floor.h-depth-15); y < floor.h; y++ {
			h := floor.h - y
			f := float64(h) / float64(depth)
			blue := byte(75 + 85*f)
			green := byte(28 + 90*f)
			alpha := byte(238 - 72*f)
			for x := 0; x < floor.w; x++ {
				if h > depth-16 && h > depth+int(10*math.Sin(t+float64(x)/92)+4*math.Sin(t*2+float64(x)/46)) {
					continue
				}
				i := (y*floor.w + x) * 4
				b[i], b[i+1], b[i+2], b[i+3] = blue, green, 12, alpha
			}
		}
		for i := 0; i < 60; i++ {
			x := int(math.Mod(float64(i*131)+math.Sin(t+float64(i))*8+10, float64(floor.w)))
			y := floor.h - 1 - int(math.Mod(float64(i*67)+t*32, float64(depth)))
			for a := -3; a <= 3; a++ {
				for c := -3; c <= 3; c++ {
					if (a*a+c*c >= 6 && a*a+c*c <= 10) && x+a >= 0 && x+a < floor.w && y+c >= 0 && y+c < floor.h {
						off := ((y+c)*floor.w + x + a) * 4
						copy(b[off:off+4], []byte{235, 219, 154, 244})
					}
				}
			}
		}
		s.toys = int(t * 7)
		floor.draw(s.x, s.y)
	}
	f := (t + 2.4) / 17
	left := int(f)%2 == 1
	u := f - math.Floor(f)
	x := (-.35 + 1.7*(u+.052*math.Sin(u*math.Pi*2))) * float64(floor.w)
	if left {
		x = float64(floor.w) - x
	}
	for i := 1; i <= 2; i++ {
		a := &s.planes[i]
		k := (int(t*13) + 7*i) % 27
		paintSlice(a, sea[k/9], k%3*400, k%9/3*144, 300, 144, left)
		yy := float64(floor.h) * (1 - (.16+.84*progress)*(.65-.27*float64(i-1)) + .05*math.Sin(t*1.72+float64(i)))
		xx := x
		if i == 2 {
			if left {
				xx += float64(a.w)
			} else {
				xx -= float64(a.w)
			}
		}
		a.draw(s.x+int(xx)-a.w/2, s.y+int(yy)-a.h/2)
	}
}

func updatePetTools() {
	if !prefs.ShowPetTools || pet.window == 0 {
		if petTools != 0 {
			call("DestroyWindow", petTools)
			petTools = 0
		}
		return
	}
	if petTools == 0 {
		petTools = create(0, "WhaleBreath.Main", "小猫互动", 0x80000000, 0x08000080, 0, 0, 238, 36, 0)
		for i, label := range []string{"摸摸", "喂鱼", "玩球", "换猫", "隐藏"} {
			create(petTools, "BUTTON", label, child|tab, 0, 3+i*46, 3, 44, 28, 950+i)
		}
	}
	y := petY - 39
	if y < 0 {
		y = petY + pet.h + 3
	}
	call("SetWindowPos", petTools, ^uintptr(0), uintptr(max(0, petX+pet.w/2-119)), uintptr(y), 0, 0, 0x53)
}
