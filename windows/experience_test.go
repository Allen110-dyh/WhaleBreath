package main

import (
	"image"
	"image/color"
	"testing"
	"time"
)

func TestConfiguredQuietHours(t *testing.T) {
	utc := time.UTC
	at := func(h, m int) time.Time { return time.Date(2030, 5, 10, h, m, 0, 0, utc) }
	p := Settings{QuietStart: "22:30", QuietEnd: "07:15"}
	for _, c := range []struct {
		h, m int
		want bool
	}{{22, 29, false}, {22, 30, true}, {23, 59, true}, {0, 0, true}, {7, 14, true}, {7, 15, false}, {9, 0, false}, {20, 0, false}} {
		if got := quietWith(at(c.h, c.m), p); got != c.want {
			t.Fatal(c, got)
		}
	}
	p = Settings{QuietStart: "13:10", QuietEnd: "14:20"}
	if quietWith(at(13, 9), p) || !quietWith(at(13, 10), p) || quietWith(at(14, 20), p) {
		t.Fatal("daytime quiet boundary")
	}
	no := false
	p.QuietEnabled = &no
	if quietWith(at(13, 15), p) {
		t.Fatal("disabled quiet schedule")
	}
	p = Settings{QuietStart: "10:00", QuietEnd: "10:00"}
	if !quietWith(at(9, 0), p) || !quietWith(at(18, 0), p) {
		t.Fatal("all-day quiet")
	}
	if _, ok := nextQuietBoundary(at(9, 0), p, false); ok {
		t.Fatal("all-day schedule must not spin a timer")
	}
}
func TestQuietBoundaryAcrossDaylightSaving(t *testing.T) {
	loc, e := time.LoadLocation("America/New_York")
	if e != nil {
		t.Fatal(e)
	}
	// In 2030 the clock skips from 01:59 to 03:00 on March 10.
	p := Settings{QuietStart: "02:30", QuietEnd: "04:00"}
	now := time.Date(2030, 3, 10, 1, 59, 0, 0, loc)
	boundary, ok := nextQuietBoundary(now, p, true)
	if !ok || boundary.Hour() != 3 || boundary.Minute() != 0 || boundary.Sub(now) != time.Minute {
		t.Fatal("spring-forward boundary", boundary)
	}
	p = Settings{QuietStart: "22:00", QuietEnd: "07:00"}
	boundary, ok = nextQuietBoundary(time.Date(2030, 5, 10, 23, 0, 0, 0, loc), p, false)
	if !ok || boundary.Day() != 11 || boundary.Hour() != 7 {
		t.Fatal("overnight end", boundary)
	}
}
func TestMotionTimingAndInterpolation(t *testing.T) {
	s := motionSpec()
	if s.Frames != 96 || s.Columns != 12 || s.Width != 176 || s.Height != 160 {
		t.Fatal("motion metadata")
	}
	for row, d := range []float64{8.6, 3.35, 5.65, 3.45, 2.5, 8.6} {
		if abs(s.Durations[row]-d) > 1e-8 {
			t.Fatal("actual gesture time", row, s.Durations[row])
		}
	}
	if _, done := s.position(2, 2.3); done {
		t.Fatal("feeding animation must not end at the old accelerated time")
	}
	if _, done := s.position(2, 5.7); !done {
		t.Fatal("feeding ends after settling")
	}
	if pos, _ := s.position(5, 8.6); pos != 32 {
		t.Fatal("sleep loop must not restart from the awake pose", pos)
	}
	sheet := image.NewRGBA(image.Rect(0, 0, 2, 1))
	sheet.SetRGBA(0, 0, color.RGBA{255, 0, 0, 255})
	sheet.SetRGBA(1, 0, color.RGBA{0, 0, 255, 255})
	spec := MotionSpec{Frames: 2, Columns: 2, Width: 1, Height: 1, Durations: []float64{1}, LoopStarts: []int{0}}
	var r MotionRaster
	dst := make([]byte, 4)
	r.draw(dst, 1, 1, sheet, spec, .5, true, 0)
	if dst[0] != 128 || dst[1] != 0 || dst[2] != 127 || dst[3] != 255 {
		t.Fatal("premultiplied frame interpolation", dst)
	}
}
func abs(v float64) float64 {
	if v < 0 {
		return -v
	}
	return v
}
