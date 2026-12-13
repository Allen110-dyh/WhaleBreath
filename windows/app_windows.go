package main

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var data State
var path string
var rhythm Rhythm
var undo *[]Entry
var noticeLabel, startBtn, snoozeBtn, skipBtn uintptr
var trayOK bool
var taskbar uint32
var suggestion Reply
var modelNames []string
var loadedProvider, loadedKey string

type result struct {
	models        []string
	provider, key string
	reply         Reply
	err           error
}

var answers = make(chan result, 1)

func commit(next State, canUndo bool) bool {
	if e := save(path, next); e != nil {
		alert("未保存，请检查本机磁盘空间和文件权限。")
		return false
	}
	if canUndo {
		prior := append([]Entry(nil), data.Entries...)
		undo = &prior
	}
	data = next
	refresh()
	return true
}
func provider() string {
	if send(ctl[56], 0x147, 0, 0) == 1 {
		return "DeepSeek"
	}
	return "OpenAI"
}
func ask(id int) {
	if busy {
		return
	}
	p := provider()
	key := strings.TrimSpace(read(ctl[57]))
	model := data.Model
	text := strings.TrimSpace(read(ctl[41]))
	if id == 42 {
		if text == "" {
			return
		}
		p = data.Provider
		key = ""
		if model == "" {
			alert("请在设置中选择服务商、读取模型并保存。")
			return
		}
		suggestion = Reply{}
		enable(45, false)
		set(ctl[44], "正在生成，可继续使用其他页面…")
	}
	if key == "" {
		if p != data.Provider || data.ProtectedKey == "" {
			alert("请输入该服务自己的 API 密钥。")
			return
		}
		k, err := protect(data.ProtectedKey, false)
		if err != nil {
			alert(err.Error())
			return
		}
		key = k
	}
	if id == 58 {
		set(ctl[57], "")
		set(ctl[62], "正在读取模型…")
		modelNames = nil
		loadedKey = ""
		send(ctl[59], 0x14b, 0, 0)
	}
	busy = true
	for _, n := range []int{42, 56, 57, 58, 60, 61} {
		enable(n, false)
	}
	h := mainWindow
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
		defer cancel()
		var a result
		if id == 58 {
			a.provider = p
			a.models, a.err = models(ctx, p, key)
			if a.err == nil {
				a.key, a.err = protect(key, true)
			}
		} else {
			a.reply, a.err = plan(ctx, p, model, key, text, time.Now())
		}
		answers <- a
		call("PostMessageW", h, asyncEvent, 0, 0)
	}()
}
func receive() {
	var a result
	select {
	case a = <-answers:
	default:
		return
	}
	busy = false
	for _, n := range []int{42, 56, 57, 58, 60, 61} {
		enable(n, true)
	}
	if a.err != nil {
		if a.provider != "" {
			set(ctl[62], a.err.Error())
		} else {
			set(ctl[44], a.err.Error())
		}
		return
	}
	if a.provider != "" {
		modelNames = a.models
		loadedProvider = a.provider
		loadedKey = a.key
		index := 0
		for i, n := range a.models {
			textMessage(ctl[59], 0x143, n)
			if n == data.Model {
				index = i
			}
		}
		send(ctl[59], 0x14e, u(index), 0)
		set(ctl[62], "选择支持对话的模型，点保存后生效。")
		return
	}
	suggestion = a.reply
	s := strings.ReplaceAll(suggestion.Answer, "\n", "\r\n")
	for _, r := range suggestion.Items {
		when := r.When
		if r.Daily {
			when = "每天 " + when
		}
		s += "\r\n· " + r.Kind + "  " + when + "  " + r.Title
	}
	if len(suggestion.Items) > 0 {
		s += "\r\n以上为预览，尚未写入。"
	}
	set(ctl[44], s)
	enable(45, len(suggestion.Items) > 0)
}
func notify(text string, forBreak bool) {
	set(noticeLabel, text)
	show(startBtn, forBreak)
	show(snoozeBtn, forBreak && !rhythm.Delayed)
	show(skipBtn, forBreak)
	var area [4]int32
	call("SystemParametersInfoW", 48, 0, ptr(&area[0]), 0)
	x := int(area[2]) - int(px(456))
	y := int(area[3]) - int(px(205))
	if x < 0 {
		x = 0
	}
	if y < 0 {
		y = 0
	}
	call("SetWindowPos", popup, ^uintptr(0), u(x), u(y), 0, 0, 0x51)
	if data.Voice && !quiet(time.Now()) {
		call("MessageBeep", 0x40)
	}
}
func tick() {
	now := time.Now()
	day := now.Format(dateLayout)
	before := data.Days[day]
	wasPrompt := rhythm.Prompt
	idle := idleSeconds()
	note := rhythm.tick(now, idle, &data)
	if note != "" && !animation.preview.IsZero() {
		stopYarn()
	}
	updateYarn(now, idle)
	if wasPrompt && !rhythm.Prompt {
		show(popup, false)
	}
	due := data.due(now)
	if before != data.Days[day] || len(due) > 0 {
		if err := save(path, data); err != nil {
			set(ctl[4], "记录暂未保存，请检查磁盘权限。")
			return
		}
		if len(due) > 0 {
			refresh()
		}
	}
	if note == "休息完成" {
		note = "休息结束，按刚才写好的下一步继续。"
	}
	if len(due) > 0 || note != "" {
		if rhythm.Prompt {
			note = "请写下下一步，起身喝水、远眺、活动肩颈。"
		}
		if len(due) > 0 {
			note = "待办到点   " + strings.Join(due, "、") + "\r\n" + note
		}
		notify(note, rhythm.Prompt)
	}
	updateClock(now)
}
func action(id int) {
	if id == 31 || id == 901 || id == 910 || id == 911 {
		stopYarn()
	}
	defer func() { updateClock(time.Now()) }()
	now := time.Now()
	day := now.Format(dateLayout)
	stats := data.Days[day]
	switch id {
	case 10, 11, 12, 13, 14, 15:
		switchTo(id - 10)
	case 16, 903:
		call("DestroyWindow", mainWindow)
	case 21, 22, 23, 28:
		editCommand(id)
	case 24:
		if undo != nil {
			next := data
			next.Entries = *undo
			if commit(next, false) {
				undo = nil
				resetInput()
			}
		}
	case 30, 902:
		stats.Water++
		data.Days[day] = stats
		commit(data, false)
	case 31, 901:
		if now.Before(rhythm.Until) {
			return
		}
		rhythm.rest(now, data.Rest)
		show(popup, false)
	case 32:
		resetInput()
	case 42, 58:
		ask(id)
	case 45:
		next := data
		if e := suggestion.apply(&next, now); e != nil {
			alert(e.Error())
			return
		}
		if commit(next, true) {
			suggestion = Reply{}
			enable(45, false)
			set(ctl[44], "已加入计划，可撤销。")
			switchTo(1)
		}
	case 54:
		a, _ := strconv.Atoi(read(ctl[51]))
		b, _ := strconv.Atoi(read(ctl[52]))
		if a < 5 || a > 120 || b < 1 || b > 10 {
			alert("工作时段为 5–120 分钟，休息时段为 1–10 分钟。")
			return
		}
		next := data
		next.Work = a
		next.Rest = b
		next.Voice = checked(53)
		if commit(next, false) {
			set(ctl[62], "节奏已保存。")
		}
	case 65:
		next := data
		next.DisableYarn = !checked(65)
		if !commit(next, false) {
			mark(65, !data.DisableYarn)
		}
		if data.DisableYarn {
			stopYarn()
		}
	case 66:
		if animation.playing {
			stopYarn()
			return
		}
		if rhythm.Prompt || now.Before(rhythm.Until) {
			return
		}
		animation.preview = now
		set(ctl[66], "结束预览")
		updateYarn(now, 0)
	case 60:
		i := int(int32(send(ctl[59], 0x147, 0, 0)))
		if i < 0 || i >= len(modelNames) || provider() != loadedProvider || loadedKey == "" || read(ctl[57]) != "" {
			alert("请先读取对应服务的模型列表。")
			return
		}
		next := data
		next.Provider = provider()
		next.Model = modelNames[i]
		next.ProtectedKey = loadedKey
		commit(next, false)
	case 61:
		next := data
		next.Provider = ""
		next.Model = ""
		next.ProtectedKey = ""
		if commit(next, false) {
			set(ctl[57], "")
			loadedKey = ""
			modelNames = nil
			send(ctl[59], 0x14b, 0, 0)
			suggestion = Reply{}
			enable(45, false)
			set(ctl[44], "")
		}
	case 900:
		restore()
	case 910:
		if rhythm.Prompt && !rhythm.Delayed {
			rhythm.later(now)
		}
		show(popup, false)
	case 911:
		if rhythm.Prompt {
			stats.Skips++
			data.Days[day] = stats
			rhythm = Rhythm{Last: now}
			commit(data, false)
		}
		show(popup, false)
	case 912:
		restore()
		switchTo(0)
		if !rhythm.Prompt {
			show(popup, false)
		}
	}
}
func procedure(h uintptr, m uint32, a, b uintptr) uintptr {
	switch m {
	case 0x111:
		if a>>16 == 0 {
			action(int(a & 0xffff))
		}
		if a&0xffff == 56 && a>>16 == 1 {
			loadedKey = ""
			modelNames = nil
			set(ctl[57], "")
			send(ctl[59], 0x14b, 0, 0)
		}
		return 0
	case 0x113:
		if h == mainWindow {
			if a == 2 {
				frame(time.Now())
			} else if a == 1 {
				tick()
			}
		}
		return 0
	case 0x7e, 0x218:
		stopYarn()
	case 0x312:
		if a == hotkeyID {
			restore()
			switchTo(0)
			call("SetFocus", ctl[26])
		}
		return 0
	case asyncEvent:
		receive()
		return 0
	case trayEvent:
		if b == 0x202 {
			restore()
		} else if b == 0x205 {
			trayMenu()
		}
		return 0
	case 0x10:
		if !animation.preview.IsZero() {
			stopYarn()
		}
		if h == popup {
			if rhythm.Prompt {
				if !rhythm.Delayed {
					action(910)
				} else {
					action(911)
				}
			} else {
				show(h, false)
			}
		} else if trayOK {
			show(h, false)
		} else {
			call("ShowWindow", h, 6)
		}
		return 0
	case 2:
		if h == mainWindow {
			stopYarn()
			tray(2)
			call("UnregisterHotKey", mainWindow, hotkeyID)
			call("KillTimer", mainWindow, 1)
			call("PostQuitMessage", 0)
		}
		return 0
	}
	if taskbar != 0 && m == taskbar && h == mainWindow {
		trayOK = tray(0)
		if !trayOK {
			restore()
		}
		return 0
	}
	r, _, _ := defProc.Call(h, uintptr(m), a, b)
	return r
}
func main() {
	runtime.LockOSThread()
	testMode := len(os.Args) > 1 && os.Args[1] == "--self-test"
	if !testMode && install() {
		return
	}
	cls := w("WhaleBreath.Main")
	if other := call("FindWindowW", ptr(cls), ptr(w("小鲸换气"))); other != 0 && !testMode {
		call("ShowWindow", other, 9)
		call("SetForegroundWindow", other)
		return
	}
	dir := os.Getenv("LOCALAPPDATA")
	if testMode {
		temp, err := os.MkdirTemp("", "whale-smoke-")
		if err != nil {
			panic(err)
		}
		defer os.RemoveAll(temp)
		dir = temp
	}
	if dir == "" {
		alert("未找到用户数据目录")
		return
	}
	dir = filepath.Join(dir, "WhaleBreath")
	if os.MkdirAll(dir, 0700) != nil {
		alert("无法创建用户目录")
		return
	}
	path = filepath.Join(dir, "plan.json")
	var e error
	data, e = load(path)
	if e != nil {
		alert("无法打开个人数据，已停止，未覆盖文件。")
		return
	}
	instance, _, _ = kernel.NewProc("GetModuleHandleW").Call(0)
	icon = call("LoadIconW", 0, 32512)
	c := wc{Proc: syscall.NewCallback(procedure), Instance: instance, Icon: icon, SmallIcon: icon, Cursor: call("LoadCursorW", 0, 32512), Brush: 16, Name: cls}
	c.Size = uint32(unsafe.Sizeof(c))
	if call("RegisterClassExW", ptr(&c)) == 0 {
		alert("窗口创建失败")
		return
	}
	font = makeFont(16, 400)
	titleFont = makeFont(21, 600)
	mainWindow = create(0, "WhaleBreath.Main", "小鲸换气", 0xca0000, 0, 60, 50, 838, 624, 0)
	popup = create(0, "WhaleBreath.Main", "小鲸提醒", 0xc80000, 0x80, 10, 10, 440, 192, 0)
	noticeLabel = create(popup, "STATIC", "", child, 0, 14, 12, 393, 85, 0)
	startBtn = create(popup, "BUTTON", "休息", child|tab, 0, 12, 101, 80, 34, 901)
	snoozeBtn = create(popup, "BUTTON", "稍后 5 分", child|tab, 0, 99, 101, 99, 34, 910)
	skipBtn = create(popup, "BUTTON", "紧急跳过", child|tab, 0, 204, 101, 99, 34, 911)
	create(popup, "BUTTON", "查看今日", child|tab, 0, 308, 101, 99, 34, 912)
	buildUI()
	if testMode {
		smoke()
		var surface overlayPlane
		if !loadArt() || !surface.init(240, 144) {
			panic("yarn DIB")
		}
		surface.release()
		switchTo(1)
		set(ctl[26], "synthetic test")
		action(28)
		if len(data.Entries) != 1 || len(screen) != 1 {
			panic("add")
		}
		action(24)
		if len(data.Entries) != 0 {
			panic("undo")
		}
		call("DestroyWindow", mainWindow)
		return
	}
	taskbar = uint32(call("RegisterWindowMessageW", ptr(w("TaskbarCreated"))))
	registered = call("RegisterHotKey", mainWindow, hotkeyID, 0x4006, 'K') != 0
	trayOK = tray(0)
	rhythm.Last = time.Now()
	switchTo(0)
	if call("SetTimer", mainWindow, 1, 1000, 0) == 0 {
		alert("定时器不可用")
		return
	}
	show(mainWindow, true)
	var event msg
	for {
		code := int32(call("GetMessageW", ptr(&event), 0, 0, 0))
		if code <= 0 {
			break
		}
		if call("IsDialogMessageW", mainWindow, ptr(&event)) == 0 {
			call("TranslateMessage", ptr(&event))
			call("DispatchMessageW", ptr(&event))
		}
	}
}
func smoke() {
	encrypted, e := protect("synthetic", true)
	if e != nil {
		panic(e)
	}
	cleartext, e := protect(encrypted, false)
	if e != nil || cleartext != "synthetic" {
		panic("DPAPI")
	}
	if unsafe.Sizeof(notice{}) != 976 || unsafe.Sizeof(wc{}) != 80 {
		panic("Win64 layout")
	}
	fmt.Println("PASS")
}
