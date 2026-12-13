package main

import (
	"testing"
	"time"
)

func TestCatSprites(t *testing.T) {
	if !loadArt() {
		t.Fatal("missing cat")
	}
	seen := map[int]bool{}
	for i, v := range order {
		seen[v] = true
		a := fall(i, 1920, 1080)
		if a.index < 0 || a.index >= 8 || a.x < 0 || a.x >= 1920 || a.y < 0 || a.y >= 1080 {
			t.Fatal(a)
		}
	}
	if len(seen) != 54 {
		t.Fatal("duplicate toy cells")
	}
	for i := 0; i < 96; i++ {
		b := make([]byte, 240*200*4)
		paintToy(b, 240, 200, i, 0, 0, 240, 200, i%2 == 0)
		visible := 0
		for j := 3; j < len(b); j += 4 {
			if b[j] > 0 {
				visible++
			}
		}
		if visible < 1000 {
			t.Fatal(i)
		}
		paintToy(b, 240, 200, i, -120, -40, 240, 200, false)
	}
}
func TestFirstPromptRetained(t *testing.T) {
	now := example()
	s := defaults()
	r := Rhythm{Last: now, Active: s.Work * 60}
	r.tick(now, 0, &s)
	if r.yarnAge(now) != 0 {
		t.Fatal()
	}
	r.later(now)
	if r.yarnAge(now) != -1 {
		t.Fatal("snooze")
	}
	for i := 1; i <= 300; i++ {
		r.tick(now.Add(time.Duration(i)*time.Second), 0, &s)
	}
	if r.yarnAge(now.Add(5*time.Minute)) != 300 {
		t.Fatal("deadline extended")
	}
	r.rest(now, 5)
	if r.yarnAge(now) != -1 {
		t.Fatal("rest")
	}
}

func TestGradualPile(t *testing.T) {
	for _, check := range []struct {
		age   float64
		count int
	}{{0, 0}, {6, 0}, {59.99, 0}, {60, 0}, {61, 1}, {120, 27}, {180, 54}, {599, 54}} {
		if n := pileCount(check.age); n != check.count {
			t.Fatal(check.age, n)
		}
	}
	now := example()
	r := Rhythm{Prompt: true, FirstPrompt: now, Snooze: now.Add(5 * time.Minute)}
	resumed := now.Add(5*time.Minute + 6*time.Second)
	if r.visualAge(resumed) != 6 || r.yarnAge(resumed) != 306 || pileCount(r.visualAge(resumed)) != 0 {
		t.Fatal("snooze")
	}
}

func TestContact(t *testing.T) {
	seen := map[int]bool{}
	for i := 0; i < 2400; i++ {
		c := chaseAt(float64(i)/120, 1080, 780)
		if c.sprite < 8 || c.sprite >= 96 || c.ball < 0 || c.ball >= 6 {
			t.Fatal(c)
		}
		seen[c.sprite] = true
	}
	if len(seen) != 88 {
		t.Fatal("missing poses", len(seen))
	}
	hit := (5.5 + (1.8+0.42*0.84)/2) * (0.365 + 0.124*0.84)
	a := chaseAt(hit-0.02, 1080, 780)
	b := chaseAt(hit, 1080, 780)
	c := chaseAt(hit+0.02, 1080, 780)
	if a.ballX != b.ballX || c.ballX <= b.ballX || c.ballY >= b.ballY || a.x != c.x {
		t.Fatal("ball moved before contact")
	}
}
