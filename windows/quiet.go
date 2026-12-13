package main

import (
	"fmt"
	"time"
)

func quietMinute(text string, fallback int) int {
	var h, m int
	if len(text) != 5 || text[2] != ':' {
		return fallback
	}
	if _, e := fmt.Sscanf(text, "%d:%d", &h, &m); e != nil || h < 0 || h > 23 || m < 0 || m > 59 {
		return fallback
	}
	return h*60 + m
}
func quietWith(now time.Time, p Settings) bool {
	if p.QuietEnabled != nil && !*p.QuietEnabled {
		return false
	}
	a, b := quietMinute(p.QuietStart, 0), quietMinute(p.QuietEnd, 540)
	m := now.Hour()*60 + now.Minute()
	if a == b {
		return true
	}
	if a < b {
		return m >= a && m < b
	}
	return m >= a || m < b
}
func nextQuietBoundary(now time.Time, p Settings, startOnly bool) (time.Time, bool) {
	if p.QuietEnabled != nil && !*p.QuietEnabled {
		return time.Time{}, false
	}
	a, b := quietMinute(p.QuietStart, 0), quietMinute(p.QuietEnd, 540)
	if a == b {
		return time.Time{}, false
	}
	contains := func(t time.Time) bool {
		m := t.Hour()*60 + t.Minute()
		if a < b {
			return m >= a && m < b
		}
		return m >= a || m < b
	}
	previous := contains(now)
	candidate := now.Truncate(time.Minute).Add(time.Minute)
	// Walk real minutes so skipped or repeated wall-clock hours remain correct.
	for i := 0; i < 3*24*60; i++ {
		current := contains(candidate)
		if current != previous && (!startOnly || current) {
			return candidate, true
		}
		previous = current
		candidate = candidate.Add(time.Minute)
	}
	return time.Time{}, false
}
