package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

const dateLayout = "2006-01-02"
const stampLayout = "2006-01-02 15:04"

type Entry struct {
	ID                int
	Kind, Title, When string
	Daily, Done       bool
	Last              string
}
type Stats struct{ Breaks, Water, Skips, Minutes int }
type State struct {
	DisableYarn                   bool
	NextID, Work, Rest            int
	Entries                       []Entry
	Days                          map[string]Stats
	Voice                         bool
	Provider, Model, ProtectedKey string
}

func defaults() State { return State{Work: 50, Rest: 5, Days: map[string]Stats{}} }
func load(path string) (State, error) {
	s := defaults()
	b, e := os.ReadFile(path)
	if errors.Is(e, os.ErrNotExist) {
		return s, nil
	}
	if e != nil {
		return s, e
	}
	if e = json.Unmarshal(b, &s); e != nil || s.Work < 5 || s.Work > 120 || s.Rest < 1 || s.Rest > 10 || s.Days == nil {
		return s, errors.New("数据格式错误，原文件已保留")
	}
	return s, nil
}
func save(path string, s State) error {
	b, e := json.MarshalIndent(s, "", "  ")
	if e != nil {
		return e
	}
	f, e := os.CreateTemp(filepath.Dir(path), ".pending-*")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	_, e = f.Write(b)
	if e == nil {
		e = f.Sync()
	}
	err := f.Close()
	if e != nil {
		return e
	}
	if err != nil {
		return err
	}
	return os.Rename(f.Name(), path)
}
func (s *State) add(kind, title, when string, daily bool, now time.Time) error {
	title = strings.TrimSpace(title)
	when = strings.TrimSpace(when)
	if title == "" || len([]rune(title)) > 300 {
		return errors.New("请填写 1 到 300 个字的内容")
	}
	layout := stampLayout
	switch kind {
	case "待办":
		if daily {
			layout = "15:04"
		} else if len(when) == 5 {
			t, err := time.ParseInLocation("15:04", when, now.Location())
			if err != nil {
				return errors.New("请输入有效时间，例如 14:30")
			}
			d := time.Date(now.Year(), now.Month(), now.Day(), t.Hour(), t.Minute(), 0, 0, now.Location())
			if d.Before(now.Truncate(time.Minute)) {
				d = d.AddDate(0, 0, 1)
			}
			when = d.Format(stampLayout)
		} else if len(when) == 10 {
			when += " 09:00"
		}
	case "倒数日", "目标":
		layout = dateLayout
		daily = false
	default:
		return errors.New("不支持的类型")
	}
	if when != "" || daily || kind == "倒数日" {
		t, err := time.ParseInLocation(layout, when, now.Location())
		if err != nil {
			return fmt.Errorf("日期或时间格式应为 %s", layout)
		}
		when = t.Format(layout)
	}
	s.NextID++
	s.Entries = append(s.Entries, Entry{ID: s.NextID, Kind: kind, Title: title, When: when, Daily: daily})
	return nil
}
func (e Entry) closed(today string) bool { return e.Done && (!e.Daily || e.Last == today) }
func (e Entry) key(today string) string {
	if e.When == "" {
		return "9999-99-99"
	}
	if e.Daily {
		return today + " " + e.When
	}
	return e.When
}
func (s State) list(view string, now time.Time) []Entry {
	day := now.Format(dateLayout)
	var rows []Entry
	for _, r := range s.Entries {
		if view == "今日" {
			if r.Kind != "倒数日" && (r.closed(day) || (r.When != "" && r.key(day) > day+" 23:59")) {
				continue
			}
		} else if r.Kind != view {
			continue
		}
		rows = append(rows, r)
	}
	sort.SliceStable(rows, func(i, j int) bool {
		a, b := rows[i], rows[j]
		if a.closed(day) != b.closed(day) {
			return !a.closed(day)
		}
		return a.key(day) < b.key(day)
	})
	return rows
}
func (e Entry) label(now time.Time) string {
	today := now.Format(dateLayout)
	stamp := e.When
	if stamp == "" {
		stamp = "未排期"
	}
	if e.Daily {
		stamp = "每天 " + stamp
	}
	if e.Kind == "倒数日" {
		a, _ := time.Parse(dateLayout, today)
		b, _ := time.Parse(dateLayout, stamp)
		d := int(b.Sub(a).Hours() / 24)
		if d == 0 {
			stamp += " · 今天"
		} else if d < 0 {
			stamp += fmt.Sprintf(" · 已过 %d 天", -d)
		} else {
			stamp += fmt.Sprintf(" · 还有 %d 天", d)
		}
	}
	if e.closed(today) {
		stamp = "已完成  " + stamp
	} else if e.Kind == "待办" && e.When != "" && e.key(today) < now.Format(stampLayout) {
		stamp = "已过时  " + stamp
	}
	return fmt.Sprintf("  %s    %s    %s", e.Kind, stamp, e.Title)
}
func (s *State) due(now time.Time) []string {
	day := now.Format(dateLayout)
	var a []string
	for i := range s.Entries {
		e := &s.Entries[i]
		if e.Kind != "待办" || e.When == "" || e.closed(day) || e.Last == day || (!e.Daily && e.Last != "") {
			continue
		}
		when := e.key(day)
		if strings.HasPrefix(when, day) && when <= now.Format(stampLayout) {
			a = append(a, e.Title)
			e.Last = day
			e.Done = false
		}
	}
	return a
}
func quiet(now time.Time) bool { return quietWith(now,Settings{}) }

type Rhythm struct {
	Fraction            time.Duration
	IdleFloor, Grace    int
	NoAutoReset         bool
	FirstPrompt         time.Time
	Last, Until, Snooze time.Time
	Active, Seconds     int
	Prompt, Delayed     bool
}

func (r *Rhythm) rest(now time.Time, minutes int) {
	*r = Rhythm{Until: now.Add(time.Duration(minutes) * time.Minute), Last: now}
}
func (r *Rhythm) later(now time.Time) {
	r.Snooze = now.Add(5 * time.Minute)
	if !r.FirstPrompt.IsZero() && r.Grace > 0 {
		limit := r.FirstPrompt.Add(time.Duration(min(10, r.Grace)) * time.Minute)
		if limit.Before(r.Snooze) {
			r.Snooze = limit
		}
	}
	r.Delayed = true
	r.Prompt = false
}
func (r *Rhythm) tick(now time.Time, idle int, s *State) string {
	interval := now.Sub(r.Last)
	if interval > 0 && interval <= 10*time.Second {
		interval += r.Fraction
		r.Fraction = interval % time.Second
	} else {
		r.Fraction = 0
	}
	elapsed := int(interval / time.Second)
	r.Last = now
	if !r.Until.IsZero() {
		if now.Before(r.Until) {
			return ""
		}
		r.Until = time.Time{}
		day := now.Format(dateLayout)
		v := s.Days[day]
		v.Breaks++
		s.Days[day] = v
		return "休息完成"
	}
	if !r.NoAutoReset && (idle >= max(s.Rest, r.IdleFloor)*60 || elapsed >= max(s.Rest, r.IdleFloor)*60) {
		*r = Rhythm{Last: now}
		return ""
	}
	if elapsed > 0 && elapsed <= 10 && idle < 60 {
		r.Active += elapsed
		r.Seconds += elapsed
		if r.Seconds >= 60 {
			day := now.Format(dateLayout)
			v := s.Days[day]
			v.Minutes++
			s.Days[day] = v
			r.Seconds -= 60
		}
	}
	if idle < 60 && r.Active >= s.Work*60 && !r.Prompt && !now.Before(r.Snooze) {
		if r.FirstPrompt.IsZero() {
			r.FirstPrompt = now
		}
		r.Prompt = true
		return "休息提醒"
	}
	return ""
}
