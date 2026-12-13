package main

import (
	"encoding/json"
	"image"
	"math"
	"sync"
)

type MotionSpec struct {
	Frames, Columns, Width, Height int
	Durations                      []float64
	LoopStarts                     []int
}

var motionOnce sync.Once
var motionData MotionSpec

func motionSpec() MotionSpec {
	motionOnce.Do(func() {
		b, e := content.ReadFile("desktop/art/cat-motion.json")
		if e != nil {
			panic(e)
		}
		if json.Unmarshal(b, &motionData) != nil || motionData.Frames < 2 || motionData.Columns < 1 || len(motionData.Durations) != 6 {
			panic("invalid companion motion metadata")
		}
	})
	return motionData
}
func (s MotionSpec) position(row int, age float64) (float64, bool) {
	duration := s.Durations[row]
	if row != 0 && row != 5 && age >= duration {
		return float64(s.Frames - 1), true
	}
	p := math.Max(0, age) * float64(s.Frames) / duration
	if p >= float64(s.Frames) {
		first := 0
		if row < len(s.LoopStarts) {
			first = s.LoopStarts[row]
		}
		p = float64(first) + math.Mod(p-float64(s.Frames), float64(s.Frames-first))
	}
	return p, false
}

type MotionRaster struct {
	sheet               *image.RGBA
	w, h, first, second int
	a, b                []byte
}

func (r *MotionRaster) reset() { *r = MotionRaster{first: -1, second: -1} }
func (r *MotionRaster) sample(sheet *image.RGBA, s MotionSpec, index, w, h int, dst []byte) {
	x0, y0 := index%s.Columns*s.Width, index/s.Columns*s.Height
	for y := 0; y < h; y++ {
		sy := math.Max(0, math.Min(float64(s.Height-1), (float64(y)+.5)*float64(s.Height)/float64(h)-.5))
		iy := int(sy)
		fy := sy - float64(iy)
		ny := min(s.Height-1, iy+1)
		for x := 0; x < w; x++ {
			sx := math.Max(0, math.Min(float64(s.Width-1), (float64(x)+.5)*float64(s.Width)/float64(w)-.5))
			ix := int(sx)
			fx := sx - float64(ix)
			nx := min(s.Width-1, ix+1)
			p := (y*w + x) * 4
			a, b := (y0+iy)*sheet.Stride+(x0+ix)*4, (y0+iy)*sheet.Stride+(x0+nx)*4
			c, d := (y0+ny)*sheet.Stride+(x0+ix)*4, (y0+ny)*sheet.Stride+(x0+nx)*4
			for out, channel := range []int{2, 1, 0, 3} {
				top := float64(sheet.Pix[a+channel])*(1-fx) + float64(sheet.Pix[b+channel])*fx
				bottom := float64(sheet.Pix[c+channel])*(1-fx) + float64(sheet.Pix[d+channel])*fx
				dst[p+out] = uint8(math.Round(top*(1-fy) + bottom*fy))
			}
		}
	}
}
func (r *MotionRaster) draw(dst []byte, w, h int, sheet *image.RGBA, s MotionSpec, position float64, loop bool, row int) {
	first := int(position)
	second := first + 1
	if second >= s.Frames {
		second = first
		if loop {
			second = 0
			if row < len(s.LoopStarts) {
				second = s.LoopStarts[row]
			}
		}
	}
	if r.sheet != sheet || r.w != w || r.h != h {
		r.reset()
		r.sheet = sheet
		r.w = w
		r.h = h
		r.a = make([]byte, w*h*4)
		r.b = make([]byte, w*h*4)
	}
	if r.first != first {
		if r.second == first {
			r.a, r.b = r.b, r.a
			r.first = first
			r.second = -1
		} else {
			r.sample(sheet, s, first, w, h, r.a)
			r.first = first
		}
	}
	if r.second != second {
		r.sample(sheet, s, second, w, h, r.b)
		r.second = second
	}
	blendPixels(dst, r.a, r.b, position-float64(first))
}
func blendPixels(dst, a, b []byte, amount float64) {
	weight := uint32(math.Round(math.Max(0, math.Min(1, amount)) * 65535))
	for i := range dst {
		dst[i] = byte((uint32(a[i])*(65535-weight) + uint32(b[i])*weight + 32767) / 65535)
	}
}
