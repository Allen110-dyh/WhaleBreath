package main

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
	"time"
)

func example() time.Time { return time.Date(2030, 5, 1, 12, 0, 0, 0, time.UTC) }
func TestSchedule(t *testing.T) {
	s := defaults()
	now := example()
	if s.add("待办", "练习", "09:10", false, now) != nil || s.Entries[0].When != "2030-05-02 09:10" {
		t.Fatal(s)
	}
	if s.add("待办", "记录进度", "12:00", true, now) != nil {
		t.Fatal()
	}
	if len(s.due(now)) != 1 || len(s.due(now)) != 0 {
		t.Fatal("duplicate")
	}
	s.Entries[1].Done = true
	if len(s.list("今日", now)) != 0 {
		t.Fatal("done")
	}
	next := now.AddDate(0, 0, 1)
	if len(s.due(next)) != 2 || len(s.list("今日", next)) != 2 {
		t.Fatal("repeat")
	}
}
func TestCountdownAndGoals(t *testing.T) {
	s := defaults()
	now := example()
	if s.add("倒数日", "假期", "2030-02-29", false, now) == nil {
		t.Fatal()
	}
	s.add("目标", "复核", "2030-05-02", false, now)
	s.add("目标", "准备", "2030-05-01", false, now)
	s.add("倒数日", "假期", "2030-05-02", false, now)
	if s.list("目标", now)[0].Title != "准备" || len(s.list("今日", now)) != 2 {
		t.Fatal()
	}
	if s.Entries[2].label(now) != "  倒数日    2030-05-02 · 还有 1 天    假期" {
		t.Fatal()
	}
}
func TestBreak(t *testing.T) {
	s := defaults()
	now := example()
	r := Rhythm{Last: now}
	for i := 1; i <= 3000; i++ {
		now = now.Add(time.Second)
		r.tick(now, 0, &s)
	}
	if !r.Prompt || s.Days["2030-05-01"].Minutes != 50 {
		t.Fatal()
	}
	r.later(now)
	if r.tick(now.Add(time.Second), 1, &s) != "" {
		t.Fatal()
	}
	r.rest(now, 5)
	if r.tick(now.Add(5*time.Minute), 0, &s) != "休息完成" || s.Days["2030-05-01"].Breaks != 1 {
		t.Fatal()
	}
	r.Active = 100
	r.tick(now.Add(6*time.Minute), 400, &s)
	if r.Active != 0 {
		t.Fatal()
	}
}
func TestQuiet(t *testing.T) {
	for i := 0; i < 24; i++ {
		if quiet(time.Date(2030, 1, 1, i, 59, 59, 0, time.UTC)) != (i < 9) {
			t.Fatal(i)
		}
	}
}
func TestAIAtomic(t *testing.T) {
	s := defaults()
	r := Reply{Items: []Suggestion{{Kind: "目标", Title: "阅读"}, {Kind: "意外操作", Title: "无效"}}}
	if r.apply(&s, example()) == nil || len(s.Entries) != 0 {
		t.Fatal()
	}
	r.Items = r.Items[:1]
	if r.apply(&s, example()) != nil || len(s.Entries) != 1 {
		t.Fatal()
	}
}
func TestStore(t *testing.T) {
	path := filepath.Join(t.TempDir(), "data.json")
	s, e := load(path)
	if e != nil {
		t.Fatal(e)
	}
	s.add("待办", "记录", "", false, example())
	if save(path, s) != nil || save(path, s) != nil {
		t.Fatal()
	}
	a, e := load(path)
	if e != nil || !reflect.DeepEqual(s, a) {
		t.Fatal()
	}
	os.WriteFile(path, []byte("{"), 0600)
	if _, err := load(path); err == nil {
		t.Fatal()
	}
}
