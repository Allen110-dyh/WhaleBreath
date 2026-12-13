package main

import (
	"bytes"
	_ "embed"
	"image"
	"image/draw"
	"image/png"
	"math"
	"time"
)

//go:embed yarn.png
var sheet []byte

var atlas *image.RGBA

func loadArt() bool {
	if atlas != nil {
		return true
	}
	src, err := png.Decode(bytes.NewReader(sheet))
	if err != nil || src.Bounds() != image.Rect(0, 0, 1536, 1888) {
		return false
	}
	atlas = image.NewRGBA(src.Bounds())
	draw.Draw(atlas, src.Bounds(), src, image.Point{}, draw.Src)
	return true
}
func cells() [54]int {
	var a [54]int
	for i := range a {
		a[i] = i
	}
	var seed uint64 = 6973
	for i := 53; i > 0; i-- {
		seed = seed*6364136223846793005 + 1
		j := int(seed>>32) % (i + 1)
		a[i], a[j] = a[j], a[i]
	}
	return a
}

var order = cells()

type toy struct {
	index      int
	x, y, size float64
}

func fall(i int, w, h float64) toy {
	slot := order[i]
	cols := min(18, max(3, int(math.Round(math.Sqrt(54*w/h)))))
	rows := int(math.Ceil(54 / float64(cols)))
	row, col := slot/cols, slot%cols
	across := min(cols, 54-row*cols)
	dx, dy := 0.5+0.18*math.Sin(float64(i)*4.6), 0.5+0.17*math.Cos(float64(i)*5.3)
	if col == 0 {
		dx = 0.31
	} else if col == across-1 {
		dx = 0.69
	}
	if row == 0 {
		dy = 0.31
	} else if row == rows-1 {
		dy = 0.69
	}
	x := (float64(col) + dx) * w / float64(across)
	y := (float64(row) + dy) * h / float64(rows)
	d := math.Sqrt(w*h/54) * (1.64 + 0.31*math.Sin(float64(i)*8.1))
	k := (i*5 + i/6) % 6
	if i%9 == 5 {
		k = 6
	} else if i%11 == 9 {
		k = 7
	}
	return toy{k, x, y, d}
}
func paintToy(b []byte, w, h, index int, x, y, width, height int, flip bool) {
	frame := index - 8
	left, top, sw, sh := frame%8*192, frame/8*160, 192, 160
	if index < 8 {
		left, top, sw, sh = index*128, 1760, 128, 128
	}
	for dy := max(y, 0); dy < min(y+height, h); dy++ {
		row := (top + (dy-y)*sh/height) * atlas.Stride
		for dx := max(x, 0); dx < min(x+width, w); dx++ {
			sx := (dx - x) * sw / width
			if flip {
				sx = sw - 1 - sx
			}
			s := atlas.Pix[row+(left+sx)*4:]
			if s[3] == 0 {
				continue
			}
			dst := b[(dy*w+dx)*4:]
			a := 255 - int(s[3])
			dst[0] = s[2] + byte(int(dst[0])*a/255)
			dst[1] = s[1] + byte(int(dst[1])*a/255)
			dst[2] = s[0] + byte(int(dst[2])*a/255)
			dst[3] = s[3] + byte(int(dst[3])*a/255)
		}
	}
}
func (r *Rhythm) yarnAge(now time.Time) float64 {
	if r.FirstPrompt.IsZero() || !r.Prompt {
		return -1
	}
	return now.Sub(r.FirstPrompt).Seconds()
}

// The optional five-minute snooze restarts the visual ramp only.
// The original ten-minute deadline always stays anchored to FirstPrompt.
func (r *Rhythm) visualAge(now time.Time) float64 {
	if r.yarnAge(now) < 0 {
		return -1
	}
	if r.Snooze.After(r.FirstPrompt) {
		return now.Sub(r.Snooze).Seconds()
	}
	return r.yarnAge(now)
}
func pileCount(age float64) int {
	return int(math.Ceil(54 * max(0., min(1., (age-60)/120))))
}

type chaseFrame struct {
	x, y, ballX, ballY float64
	flipped            bool
	sprite, ball       int
}

func smooth(x float64) float64 {
	t := max(0., min(1., x))
	return t * t * t * (10 + t*(6*t-15))
}
func chaseAt(t, w, h float64) chaseFrame {
	unit := math.Min(w/1080, h/780)
	beat := 0.365 + 0.124*0.84
	steps := math.Ceil((w*0.5 + 222*unit) / (184 * unit))
	run, hold := steps+0.5, 1.8+0.42*0.84
	duration := run*2 + hold
	clock := math.Max(0, t) / beat
	pass := int(clock / duration)
	local := clock - float64(pass)*duration - run
	bat := local >= 0 && local < hold
	flip := pass%2 != 0
	dir := 1.
	if flip {
		dir = -1
	}
	r := max(-local, local-hold, 0.)
	d := r - 0.5
	if r < 1 {
		d = r * r * r * (1 - r*0.5)
	}
	if local < 0 {
		d = -d
	}
	f := d - math.Floor(d)
	x := w/2 + dir*184*unit*d
	land := func(n float64) float64 { return h * (0.57 + 0.29*math.Sin((float64(pass)+n*0.32)*1.67)) }
	start := land(math.Floor(d))
	ground := start + (land(math.Floor(d)+1)-start)*smooth((f-0.18)/0.64)
	rise := 25 * smooth((f-0.18)/0.32)
	if f > 0.5 {
		rise = 25 * smooth((0.82-f)/0.32)
	}
	index := 8 + int(math.Round(f*32))%32
	if bat {
		index = 40 + int(math.Round(local/hold*56))%56
		rise = 0
	}
	after := math.Max(0, (local-hold/2)*beat)
	gap := 112 + 56*(1-math.Pow(1-math.Min(1, after/1.04), 3)) + 40*smooth(-d/0.42)
	bounce := 0.
	for _, v := range [][3]float64{{0, 0.44, 40}, {0.44, 0.27, 15}, {0.71, 0.16, 5}} {
		u := (after - v[0]) / v[1]
		if u > 0 && u < 1 {
			bounce = 4 * v[2] * u * (1 - u)
			break
		}
	}
	return chaseFrame{x, ground - unit*(83+rise), x + dir*unit*gap, ground - unit*(22.5+bounce), flip, index, pass % 6}
}
