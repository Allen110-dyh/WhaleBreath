package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"golang.org/x/sys/windows"
)

func loadIcon() uintptr {
	png, _ := content.ReadFile("desktop/art/logo.png")
	if len(png) == 0 {
		return 0
	}
	return call("CreateIconFromResourceEx", ptr(&png[0]), u(len(png)), 1, 0x30000, 64, 64, 0)
}
func foreground() (uintptr, string) {
	h := call("GetForegroundWindow")
	if h == 0 || h == popup || h == mainWindow {
		return h, "鲸鲸有条"
	}
	var pid uint32
	call("GetWindowThreadProcessId", h, ptr(&pid))
	proc, err := windows.OpenProcess(windows.PROCESS_QUERY_LIMITED_INFORMATION, false, pid)
	if err != nil {
		return h, "其他"
	}
	defer windows.CloseHandle(proc)
	buf := make([]uint16, 4096)
	size := uint32(len(buf))
	if windows.QueryFullProcessImageName(proc, 0, &buf[0], &size) != nil {
		return h, "其他"
	}
	return h, strings.TrimSuffix(filepath.Base(windows.UTF16ToString(buf)), ".exe")
}
func category(app string) string {
	if x := prefs.Rules[app]; x != "" {
		return x
	}
	app = strings.ToLower(app)
	for _, r := range []struct{ words, kind string }{
		{"zoom meetings teams meeting webex dingtalk wemeet", "会议"},
		{"potplayer vlc netflix bilibili steam spotify cloudmusic games mpv music", "娱乐"},
		{"zotero acrobat pdf reader kindle calibre", "阅读"},
		{"wechat qq telegram slack weixin", "沟通"},
		{"winword excel powerpnt vscode code notion typora overleaf python codex claude chatgpt cursor matlab comsol origin obsidian studio idea pycharm tex", "科研"},
	} {
		for _, s := range strings.Fields(r.words) {
			if strings.Contains(app, s) {
				return r.kind
			}
		}
	}
	return "其他"
}

var lastCare = map[string]time.Time{}
var lastBatch time.Time
var lastReminder time.Time
var careNames = map[string]string{"water": "喝水", "eye": "远眺", "move": "起身活动", "stretch": "伸展肩颈", "face": "护肤", "smile": "微笑", "posture": "调整坐姿", "breath": "深呼吸"}

func care(now time.Time, rest bool, idle int) string {
	if prefs.Care == "关闭" || prefs.Care == "" || blocking || prefs.SprintUntil > now.UnixMilli() {
		return ""
	}
	if !rest {
		if prefs.Care == "只在休息" || time.Since(lastBatch) < 20*time.Minute || idle >= prefs.Away*60 || rhythm.Prompt {
			return ""
		}
		if idle < 20 {
			return ""
		}
	}
	tips := []string{}
	order := []string{"eye", "water", "stretch", "move", "posture", "breath", "smile", "face"}
	if contextHint != "" {
		for i, k := range order {
			if k == contextHint {
				order = append([]string{k}, append(order[:i], order[i+1:]...)...)
				break
			}
		}
	}
	for _, s := range order {
		m := prefs.Intervals[s]
		if m < 1 {
			continue
		}
		last := lastCare[s]
		if last.IsZero() {
			last = started
		}
		if now.Sub(last) >= time.Duration(m)*time.Minute || rest && s != "face" && now.Sub(last) >= 15*time.Minute {
			tips = append(tips, careNames[s])
			lastCare[s] = now
			if len(tips) >= 4 {
				break
			}
		}
	}
	if len(tips) == 0 {
		return ""
	}
	lastBatch = now
	return strings.Join(tips, "、") + "。"
}
func tick() {
	now := time.Now()
	tickRestViews(now)
	if silent() {
		if playing() {
			stopSpeech()
		}
		if len(playingSound) > 0 || musicStarted {
			cue("stop")
		}
	}
	if locked {
		return
	}
	if prefs.Armed != nil && !*prefs.Armed {
		rhythm.Last = now
		push("pulse", map[string]any{"mode": "已暂停", "active": rhythm.Active, "protected": true, "activeWindow": false})
		updatePet()
		return
	}
	if prefs.Rest == 0 {
		return
	}
	if prefs.Mode != "自动" && prefs.ModeUntil > 0 && now.UnixMilli() >= prefs.ModeUntil {
		prefs.Mode = "自动"
		prefs.ModeUntil = 0
		push("preferencesChange", map[string]any{"mode": "自动", "modeUntil": 0})
	}
	h, app := foreground()
	if rhythm.Active == 0 && rhythm.Until.IsZero() {
		cycleLimit = prefs.Work
		if contextCycle >= 5 && contextCycle <= prefs.Work {
			cycleLimit = contextCycle
		}
	}
	data.Work = cycleLimit
	if data.Work < 5 {
		data.Work = prefs.Work
	}
	cat := category(app)
	idle := idleSeconds()
	if h != lastKey && lastKey != 0 && h != popup && idle < 5 {
		lastChanges = append(lastChanges, now)
	}
	changed := lastKey != 0 && h != lastKey && idle < 5
	lastKey = h
	for len(lastChanges) > 0 && now.Sub(lastChanges[0]) > 120*time.Second {
		lastChanges = lastChanges[1:]
	}
	switches := 0
	for _, stamp := range lastChanges {
		if now.Sub(stamp) < 45*time.Second {
			switches++
		}
	}
	full := fullscreen()
	var status uint32
	shell.NewProc("SHQueryUserNotificationState").Call(ptr(&status))
	mode := "工作中"
	if cat == "会议" || status == 4 {
		mode = "会议"
	} else if cat == "娱乐" || full && idle > 8 {
		mode = "娱乐"
	} else if idle >= prefs.Away*60 {
		mode = "离席"
	} else if idle >= 90 {
		mode = "静读"
	} else if prefs.Attention && (switches >= prefs.Sensitivity || len(lastChanges) >= prefs.Sensitivity+3) {
		mode = "频繁切换"
	} else if cat == "阅读" {
		mode = "阅读"
	} else if cat == "科研" && now.Sub(started) > 2*time.Minute {
		mode = "专注中"
	}
	if prefs.Mode != "自动" && prefs.Mode != "" && mode != "离席" {
		mode = prefs.Mode
	}
	if prefs.Mode == "自动" && contextApp == app && prefs.Rules[app] == "" {
		if inferred := map[string]string{"work": "专注中", "course": "阅读", "leisure": "娱乐", "meeting": "会议"}[contextLabel]; inferred != "" && mode != "离席" {
			mode = inferred
		}
	}
	blocking = mode == "娱乐" || mode == "会议" || mode == "休息" || recording() || full && prefs.Mode == "自动"
	away := idle >= prefs.Away*60
	if mode == "离席" || mode == "休息" {
		cat = "休息"
		app = "离席"
	}
	if mode == "会议" || mode == "娱乐" || mode == "阅读" {
		cat = mode
	}
	if mode == "工作" {
		cat = "科研"
	}

	if blocking && rhythm.Until.IsZero() {
		rhythm.Last = now
	}
	restBefore := rhythm.Until
	rhythm.IdleFloor = prefs.Away
	rhythm.Grace = prefs.Grace
	rhythm.NoAutoReset = !prefs.AutoReset
	effective := idle
	if prefs.AutoReset && idle >= prefs.Away*60 && (cat == "阅读" || strings.Contains(strings.ToLower(app), "chrome") || strings.Contains(strings.ToLower(app), "edge")) {
		rhythm.IdleFloor = prefs.Away + data.Rest
	}
	if blocking {
		effective = max(60, idle)
	}
	note := rhythm.tick(now, effective, &data)
	if !restBefore.IsZero() && rhythm.Until.IsZero() {
		if reminderID == "" {
			show(popup, false)
		}

		push("event", "complete")
	}
	if note == "休息提醒" {
		lastReminder = now
		notify("请在纸上写下下一步，再起身休息。", true)
	} else if note == "休息完成" && !away && !blocking && !prefs.AutoReturn {
		notify("休息完成，按写下的第一步继续。", false)
	}
	if blocking || away {
		if animation.preview.IsZero() {
			stopYarn()
		}
		if popupBreak {
			show(popup, false)
			popupBreak = false
		}
	} else {
		if rhythm.Prompt && !popupBreak && now.Sub(lastReminder) > 15*time.Second {
			lastReminder = now
			notify("起身休息一下，写下回来后的第一步。", true)
		}
		if rhythm.Prompt && prefs.BreakMode != "普通提醒" && rhythm.yarnAge(now) >= float64(prefs.Grace*60) {
			action(901)
		}
		updateYarn(now, idle)
		if rhythm.Until.IsZero() && !rhythm.Prompt && call("IsWindowVisible", popup) == 0 {
			if s := care(now, false, idle); s != "" {
				notify(s, false)
				if prefs.CareSpeak && !silent() {
					speak(s, "")
				}
			}
		}
	}
	if popupBreak && !rhythm.Prompt {
		show(popup, false)
		popupBreak = false
	}
	if !popupBreak && !recording() && rhythm.Until.IsZero() && now.Sub(alertTime) > 20*time.Second {
		show(popup, false)
	}
	if !rhythm.Until.IsZero() {
		mode = "休息"
		cat = "休息"
		if prefs.KeepVideo && reminderID == "" && (full || category(app) == "娱乐") {
			show(popup, false)
		}
		if reminderID == "" && !blocking && call("IsWindowVisible", popup) != 0 && time.Since(alertTime) > time.Second {
			set(noticeLabel, fmt.Sprintf("休息中 · 还剩 %02d:%02d\n%s", int(time.Until(rhythm.Until).Minutes()), int(time.Until(rhythm.Until).Seconds())%60, restText))
		}
	}
	if !animation.preview.IsZero() && time.Since(animation.preview) > 12*time.Second {
		stopYarn()
	}
	updatePet()
	push("pulse", map[string]any{"idle": idle, "kind": foregroundKind(app), "cycle": data.Work, "prompt": rhythm.Prompt, "app": app, "category": cat, "mode": mode, "active": rhythm.Active, "remaining": max(0, time.Until(rhythm.Until).Seconds()), "activeWindow": !blocking && idle < 60, "changed": changed, "protected": blocking || away || rhythm.Prompt || !rhythm.Until.IsZero()})
	if now.Unix()%30 == 0 {
		b, _ := json.Marshal(struct {
			Stamp  int64
			Active int
		}{now.Unix(), rhythm.Active})
		_ = atomicWrite(filepath.Join(dir, "cycle.json"), b)
	}
}
func recoverCycle() {
	b, e := os.ReadFile(filepath.Join(dir, "cycle.json"))
	if e != nil {
		return
	}
	var saved struct {
		Stamp  int64
		Active int
	}
	if json.Unmarshal(b, &saved) == nil && time.Now().Unix()-saved.Stamp < 120 && saved.Active >= 0 {
		rhythm.Active = saved.Active
	}
}

var restText string
