package main

import (
	"context"
	"crypto/rand"
	"embed"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"time"
	"unsafe"

	"github.com/wailsapp/go-webview2/pkg/edge"
	"golang.org/x/sys/windows"
)

//go:embed desktop/*.html desktop/*.css desktop/*.js desktop/art/*
var content embed.FS
var view *edge.Chromium
var dir string
var data = defaults()
var rhythm Rhythm
var trayOK, testMode, ready, locked, quitting, blocking bool
var noticeLabel, startBtn, snoozeBtn, skipBtn uintptr
var taskbar uint32
var revision uint64
var lastDoc json.RawMessage
var prefs Settings
var contextCycle, cycleLimit int
var contextHint, contextLabel, contextApp string
var chatJobs = map[int]context.CancelFunc{}
var auth string
var started time.Time
var workQueue = make(chan func(), 128)
var shortcuts = map[string]string{}
var lastActiveApp string
var lastKey uintptr
var lastChanges []time.Time
var recordUntil time.Time
var popupBreak bool
var reminderID, reminderDate string
var doneBtn, postponeBtn uintptr
var alertTime time.Time
var lastKeyMap string
var keyStore Vault
var fatalInit bool

func dispatch(job func()) {
	workQueue <- job
	call("PostMessageW", mainWindow, asyncEvent, 0, 0)
}
func push(event string, value any) {
	if !ready || view == nil || quitting {
		return
	}
	buf, e := json.Marshal([]any{event, value})
	if e == nil {
		view.Eval("window.deliver?.(..." + string(buf) + ")")
	}
}
func reply(id int, value any, e error) {
	m := ""
	if e != nil {
		m = e.Error()
	}
	push("result", map[string]any{"id": id, "value": value, "error": m})
}
func fail(s string) {
	if testMode {
		fmt.Fprintln(os.Stderr, s)
		os.Exit(3)
	}
	alert(s)
}
func desktopDocument() string {
	b, _ := content.ReadFile("desktop/shell.html")
	r := string(b)
	for _, name := range []string{"ui.css", "contract.js", "rules.js", "goals.js", "core.js", "learning.js", "brief.js", "tools.js", "automation.js", "assistant.js", "ui.js", "flow.js", "experience.js", "experience-ui.js"} {
		x, err := content.ReadFile("desktop/" + name)
		if err != nil {
			panic(err)
		}
		r = strings.ReplaceAll(r, "{{"+name+"}}", string(x))
	}
	art := map[string]string{}
	entries, _ := content.ReadDir("desktop/art")
	for _, f := range entries {
		if (strings.HasPrefix(f.Name(), "theme") || strings.HasPrefix(f.Name(), "scene") || strings.HasPrefix(f.Name(), "avatar")) && strings.HasSuffix(f.Name(), ".png") {
			if data, e := content.ReadFile("desktop/art/" + f.Name()); e == nil {
				art[strings.TrimSuffix(f.Name(), ".png")] = "data:image/png;base64," + base64.StdEncoding.EncodeToString(data)
			}
		}
	}
	bytes, _ := json.Marshal(art)
	r = strings.ReplaceAll(r, "{{artwork}}", string(bytes))
	for _, n := range []string{"logo", "faces", "whale"} {
		x, err := content.ReadFile("desktop/art/" + n + ".png")
		if err != nil {
			panic(err)
		}
		r = strings.ReplaceAll(r, "{{"+n+"}}", "data:image/png;base64,"+base64.StdEncoding.EncodeToString(x))
	}
	return strings.ReplaceAll(r, "{{nonce}}", auth)
}
func boot() {
	nonce := make([]byte, 24)
	if _, err := rand.Read(nonce); err != nil {
		panic(err)
	}
	auth = base64.RawURLEncoding.EncodeToString(nonce)
	v := edge.NewChromium()
	v.DataPath = filepath.Join(dir, "Runtime")
	v.SetErrorCallback(func(e error) {
        fmt.Fprintln(os.Stderr,"WebView2 initialization:",e)
		if !ready {
			fatalInit = true
		}
	})
	v.SetGlobalPermission(edge.CoreWebView2PermissionStateDeny)
	v.MessageCallback = func(s string, _ *edge.ICoreWebView2, a *edge.ICoreWebView2WebMessageReceivedEventArgs) {
		if len(s) > 24<<20 {
			return
		}
		origin, err := a.GetSource()
		if err != nil || origin != "about:blank" {
			return
		}
		var m Message
		if json.Unmarshal([]byte(s), &m) == nil && m.Nonce == auth {
			dispatch(func() { route(m) })
		}
	}
	if !v.Embed(mainWindow) || fatalInit {
		fail("无法加载系统 WebView2 运行时。请从微软官网安装 Microsoft Edge WebView2 Runtime 后重试。")
		return
	}
	view = v
	configureRaster(v, mainWindow)
	v.SetBackgroundColour(0, 0, 0, 0)
	if settings, e := v.GetSettings(); e == nil {
		settings.PutAreDevToolsEnabled(false)
		settings.PutAreDefaultContextMenusEnabled(false)
		settings.PutAreHostObjectsAllowed(false)
	}
	v.Resize()
	v.NavigateToString(desktopDocument())
}
func route(m Message) {
	if m.Op == "init" {
		ready = true
		var doc any = lastDoc
		if len(lastDoc) == 0 {
			legacy := data
			legacy.ProtectedKey = ""
			if _, e := os.Stat(filepath.Join(dir, "plan.json")); os.IsNotExist(e) {
				doc = map[string]any{}
			} else {
				doc = legacy
			}
		}
		reply(m.ID, map[string]any{"state": doc, "revision": revision, "testing": testMode, "keys": keyStore.list()}, nil)
		return
	}
	if !ready {
		return
	}
	var x Args
	if m.Op != "save" && json.Unmarshal(m.Arg, &x) != nil {
		reply(m.ID, nil, errors.New("无效参数"))
		return
	}
	var result any
	var err error
	switch m.Op {
	case "save":
		var req Commit
		if json.Unmarshal(m.Arg, &req) != nil || req.Revision != revision {
			err = errors.New("存档版本已变化，请重新打开应用")
			break
		}
		var p Settings
		if p, err = validateWorkspace(req.State); err != nil {
			break
		}
		if err = atomicWrite(filepath.Join(dir, "workspace-v3.json"), req.State); err != nil {
			break
		}
		revision++
		result = revision
		lastDoc = req.State
		applyPrefs(p)
	case "behaviorProfile":
		if x.Work >= 5 && x.Work <= prefs.Work {
			contextCycle = x.Work
		}
		contextHint = x.Text
		contextLabel = x.Kind
		contextApp = x.App
	case "live":
		var p Settings
		if json.Unmarshal(m.Arg, &p) == nil && p.Work > 0 {
			applyPrefs(p)
		}
		result = shortcuts
	case "preview":
		if !animation.preview.IsZero() {
			stopYarn()
		} else if !rhythm.Prompt && rhythm.Until.IsZero() {
			animation.preview = time.Now()
			updateYarn(time.Now(), 0)
		}
	case "notify":
		if !locked && !testMode && !popupBreak {
			notify(x.Text, false)
			if x.Kind != "" {
				reminderID = x.Kind
				reminderDate = x.Query
				show(doneBtn, true)
				show(postponeBtn, true)
			}
		}
	case "appearance":
		var dark int32
		if x.Enabled {
			dark = 1
		}
		syscall.NewLazyDLL("dwmapi.dll").NewProc("DwmSetWindowAttribute").Call(mainWindow, 20, ptr(&dark), 4)
	case "clipboard":
		err = clipboard(x.Text)
	case "rest":
		action(901)
		showRestViews()
	case "skip":
		action(911)
	case "later":
		action(910)
	case "finish":
		closeRestViews()
		if !rhythm.Until.IsZero() {
			rhythm = Rhythm{Last: time.Now()}
			show(popup, false)
			push("event", "finish")
		}
	case "pet":
		petCommand(x.Text)
	case "url":
		if validLink(x.Text) {
			openLink(x.Text)
		}
	case "forget":
		err = keyStore.remove(x.Provider, x.Endpoint)
		result = keyStore.list()
	case "credentials":
		err = keyStore.set(x.Provider, x.Endpoint, x.Key)
		result = keyStore.list()
	case "sound":
		if !silent() || x.Text == "stop" {
			cue(x.Text)
		}
	case "record":
		err = toggleRecording(x.Text)
	case "stopSpeech":
		stopSpeech()
	case "speak":
		if silent() || prefs.Volume <= 0 {
			push("speaking", false)
		} else {
			speakParts(x.Text, x.Voice, x.Parts, x.Kind == "reply")
		}
	case "voiceControl":
		voiceControl(x.Text)
	case "exit":
		action(903)
	case "focusAction":
		path := prefs.OnFocusCommand
		if x.Text == "off" {
			path = prefs.OffFocusCommand
		}
		if path != "" {
			info, e := os.Stat(path)
			ext := strings.ToLower(filepath.Ext(path))
			if e != nil || !info.Mode().IsRegular() || !filepath.IsAbs(path) || strings.HasPrefix(path, "\\\\") || (ext != ".exe" && ext != ".lnk") {
				err = errors.New("请选择存在的本机程序或快捷方式")
			} else {
				openLocal(path)
			}
		}
	case "autostart":
		err = loginItem(x.Enabled)
	case "chooseFolder":
		fileDialog(m.ID, x.Text)
		return
	case "export":
		saveDialog(m.ID, x.Text, x.Query)
		return
	case "test":
		if testMode {
			if x.Text != "PASS" || len(lastDoc) == 0 {
				fail("Window test failed " + x.Text)
			}
			stored, e := os.ReadFile(filepath.Join(dir, "workspace-v3.json"))
			if e != nil || string(stored) != string(lastDoc) {
				fail("storage")
			}
			if keyStore.set("synthetic", "", "demo-key") != nil {
				fail("vault write")
			}
			if loadWorkspace() != nil {
				fail("workspace reopen")
			}
			if value, e := keyStore.read("synthetic", ""); e != nil || value != "demo-key" {
				fail("vault reopen")
			}
			if call("RegisterHotKey", mainWindow, hotkeyID, 0x4006, 'K') != 0 {
				call("UnregisterHotKey", mainWindow, hotkeyID)
				fmt.Println("PASS hotkey register and release")
			}
			if tray(0) {
				tray(2)
				fmt.Println("PASS Shell_NotifyIcon add and remove")
			} else {
				fmt.Println("NO TRAY in service session")
			}
			oldUntil := rhythm.Until
			rhythm.Until = time.Now().Add(2 * time.Minute)
			openRestViews(true)
			if len(restingViews) == 0 {
				fail("rest view was not created")
			}
			for _, r := range restingViews {
				if r.view == nil || call("IsWindowVisible", r.window) == 0 {
					fail("rest view not visible")
				}
			}
			closeRestViews()
			rhythm.Until = oldUntil
			fmt.Println("PASS full-screen rest windows open and close")
			fmt.Println("PASS native UI, persistence, settings, DPAPI, tray resources")
			action(903)
		}
	case "cancelAgent":
		for id, cancel := range chatJobs {
			cancel()
			delete(chatJobs, id)
		}
	case "models", "chat", "agent", "feed", "weather", "watch", "search", "research", "reference", "workouts":
		k := x.Key
		if k == "" && (m.Op == "chat" || m.Op == "models" || m.Op == "agent") {
			k, err = keyStore.read(x.Provider, x.Endpoint)
		}
		if err != nil {
			break
		}
		ctx, cancel := context.WithCancel(context.Background())
		if m.Op == "agent" {
			chatJobs[m.ID] = cancel
		}
		go func() {
			defer cancel()
			val, e := queryContext(ctx, m.Op, x, k)
			dispatch(func() { delete(chatJobs, m.ID); reply(m.ID, val, e) })
		}()
		return
	default:
		err = errors.New("不支持的操作")
	}
	reply(m.ID, result, err)
}
func applyPrefs(p Settings) {
	if prefs.Theme != p.Theme {
		stopYarn()
		hidePet()
	}
	if prefs.PetX != nil && p.PetX == nil {
		hidePet()
	}
	if prefs.Work != p.Work {
		cycleLimit = 0
	}
	prefs = p
	if mainWindow != 0 {
		long := -20
		style := call("GetWindowLongPtrW", mainWindow, u(long))
		next := style
		if p.HideTaskbar {
			next = (style &^ 0x40000) | 0x80
		} else {
			next = (style &^ 0x80) | 0x40000
		}
		if next != style {
			visible := call("IsWindowVisible", mainWindow) != 0
			if visible {
				show(mainWindow, false)
			}
			call("SetWindowLongPtrW", mainWindow, u(long), next)
			if visible {
				call("ShowWindow", mainWindow, 8)
			}
		}
	}
	data.Work = p.Work
	data.Rest = p.Rest
	data.Voice = p.Chime
	data.DisableYarn = p.BreakMode != "主题动画" || p.Pet == "隐藏" && p.Theme != 5 || p.Asleep && p.Theme != 5
	bindKeys()
	if data.DisableYarn && animation.preview.IsZero() {
		stopYarn()
	}
	if !silent() {
		return
	}
	stopSpeech()
	cue("stop")
}
func silent() bool {
	return testMode || locked || quiet(time.Now()) || prefs.QuietTo > time.Now().UnixMilli() || recording()
}
func bindKeys() {
	k := prefs.RecordKey + "/" + prefs.PaletteKey
	if lastKeyMap == k || testMode {
		return
	}
	lastKeyMap = k
	for i := 0; i < 2; i++ {
		call("UnregisterHotKey", mainWindow, u(i+hotkeyID))
	}
	shortcuts = map[string]string{}
	for i, combo := range []string{prefs.PaletteKey, prefs.RecordKey} {
		label := []string{"palette", "mic"}[i]
		if combo == "关闭" {
			shortcuts[label] = combo
			continue
		}
		key, mods := parseKey(combo)
		if key == 0 || call("RegisterHotKey", mainWindow, u(i+hotkeyID), mods|0x4000, key) == 0 {
			shortcuts[label] = "冲突，未启用"
		} else {
			shortcuts[label] = combo
		}
	}
	push("shortcuts", shortcuts)
}
func loginItem(on bool) error {
	if testMode {
		return nil
	}
	root := filepath.Join(os.Getenv("APPDATA"), "Microsoft", "Windows", "Start Menu", "Programs", "Startup", "WhaleBreath.lnk")
	if !on {
		err := os.Remove(root)
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	exe, e := os.Executable()
	if e != nil {
		return e
	}
	cmd := ps("$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:WB_PATH);$s.TargetPath=$env:WB_EXE;$s.Arguments='--background';$s.Save()")
	cmd.Env = append(os.Environ(), "WB_PATH="+root, "WB_EXE="+exe)
	return cmd.Run()
}
func openLink(addr string) {
	v := w(addr)
	op := w("open")
	shell.NewProc("ShellExecuteW").Call(mainWindow, ptr(op), ptr(v), 0, 0, 1)
	runtime.KeepAlive(v)
	runtime.KeepAlive(op)
}
func ps(script string) *exec.Cmd {
	file := filepath.Join(os.Getenv("SystemRoot"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
	cmd := exec.Command(file, "-NoProfile", "-NonInteractive", "-STA", "-Command", "$ErrorActionPreference='Stop';[Console]::OutputEncoding=New-Object System.Text.UTF8Encoding($false);"+script)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	return cmd
}
func notify(text string, forBreak bool) {
	if testMode || locked {
		return
	}
	reminderID = ""
	show(doneBtn, false)
	show(postponeBtn, false)
	popupBreak = forBreak
	alertTime = time.Now()
	set(noticeLabel, text)
	show(startBtn, forBreak)
	show(snoozeBtn, forBreak && !rhythm.Delayed)
	show(skipBtn, forBreak)
	var area [4]int32
	call("SystemParametersInfoW", 48, 0, ptr(&area[0]), 0)
	if call("IsWindowVisible", popup) == 0 {
		call("SetWindowPos", popup, ^uintptr(0), u(max(0, int(area[2])-462)), u(max(0, int(area[3])-225)), 0, 0, 0x51)
	}
	if data.Voice && !silent() {
		cue("soft")
	}
}
func action(id int) {
	now := time.Now()
	switch id {
	case 950:
		petCommand("抚摸")
	case 951:
		petCommand("投喂")
	case 952:
		petCommand("玩球")
	case 953:
		if petTools != 0 {
			var p point
			call("GetCursorPos", ptr(&p))
			petMessage(0x205)
		}
	case 954:
		push("petChange", map[string]any{"pet": "隐藏"})
	case 900:
		restore()
	case 901:
		closeRestViews()
		stopYarn()
		rhythm.rest(now, data.Rest)
		popupBreak = false
		restText = care(now, true, 0)
		if restText == "" {
			restText = "离开桌面，活动一下。"
		}
		_, front := foreground()
		if prefs.KeepVideo && (fullscreen() || category(front) == "娱乐") {
			show(popup, false)
			push("event", "rest")
			return
		}
		notify(restText, false)
		if prefs.CareSpeak && !silent() {
			speak(restText, "")
		}
		if prefs.ForceBreaks || prefs.BreakMode == "自动休息" {
			showRestViews()
		}
		push("event", "rest")
	case 902:
		push("event", "water")
	case 903:
		closeRestViews()
		call("DestroyWindow", mainWindow)
	case 904:
		if err := toggleRecording("manual"); err != nil {
			notify(err.Error(), false)
		}
	case 905:
		cancelRecording()
	case 906:
		if _, err := os.Stat(speechPath); err == nil {
			voiceControl("继续")
		} else {
			voiceControl("暂停")
		}
	case 907:
		stopSpeech()
	case 908:
		push("event", "mute")
	case 910:
		if rhythm.Prompt && !rhythm.Delayed {
			rhythm.later(now)
			stopYarn()
			show(popup, false)
			popupBreak = false
		}
	case 911:
		closeRestViews()
		if rhythm.Prompt {
			stopYarn()
			rhythm = Rhythm{Last: now}
			show(popup, false)
			popupBreak = false
			push("event", "skip")
		}
	case 912:
		restore()
		push("event", "today")
		if !popupBreak {
			show(popup, false)
		}
	case 914, 915:
		if reminderID != "" {
			op := "done"
			if id == 915 {
				op = "later"
			}
			push("noticeAction", map[string]string{"id": reminderID, "date": reminderDate, "op": op})
			reminderID = ""
			show(popup, false)
		}
	case 913:
		show(popup, false)
	}
}
func procedure(h uintptr, m uint32, a, b uintptr) uintptr {
	if dpiMessage(h, m, a, b) {
		return 0
	}
	if h == pet.window && h != 0 && petMessage(m) {
		return 0
	}
	switch m {
	case 0x111:
		if h == popup && a>>16 == 0 {
			action(int(a & 0xffff))
		}
		return 0
	case 5:
		if h == mainWindow && view != nil {
			if a == 1 {
				view.Hide()
			} else {
				view.Show()
				view.Resize()
			}
		}
	case 0x113:
		if h == mainWindow {
			switch a {
			case 2:
				frame(time.Now())
			case 3:
				petFrame()
			case 1:
				if !ready && time.Since(started) > 25*time.Second {
					fail("窗口没有就绪，请重新安装 WebView2 运行时")
					action(903)
					return 0
				}
				if testMode && time.Since(started) > 35*time.Second {
					fail("自检超时")
				}
				if ready && !testMode {
					tick()
				}
			}
		}
		return 0
	case 0x2b1:
		locked = a == 7 || a == 2 || a == 4
		if locked {
			stopYarn()
			stopSpeech()
			hidePet()
			cancelRecording()
			show(popup, false)
		}
	case 0x7e, 0x218:
		stopYarn()
		hidePet()
	case 0x312:
		if locked {
			return 0
		}
		if a == hotkeyID {
			restore()
			push("event", "palette")
		} else if a == hotkeyID+1 {
			if err := toggleRecording("manual"); err != nil {
				notify(err.Error(), false)
			}
		}
		return 0
	case asyncEvent:
		select {
		case job := <-workQueue:
			job()
		default:
		}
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
			if popupBreak && !rhythm.Delayed {
				action(910)
			} else {
				show(h, false)
			}
		} else if trayOK {
			show(h, false)
			if view != nil {
				view.Hide()
			}
		} else {
			call("ShowWindow", h, 6)
		}
		return 0
	case 2:
		if h == mainWindow {
			quitting = true
			stopYarn()
			hidePet()
			stopSpeech()
			cancelRecording()
			if view != nil {
				view.ShuttingDown()
			}
			tray(2)
			for i := 0; i < 2; i++ {
				call("UnregisterHotKey", mainWindow, u(hotkeyID+i))
			}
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
	prepareDPI()
	testMode = len(os.Args) > 1 && os.Args[1] == "--self-test"
	if !testMode && install() {
		return
	}
	cls := w("WhaleBreath.Main")
	if !testMode {
		mx, e := windows.CreateMutex(nil, false, w("Local\\WhaleBreath.Desktop"))
		if e == windows.ERROR_ALREADY_EXISTS {
			if other := call("FindWindowW", ptr(cls), ptr(w("鲸井有条"))); other != 0 {
				call("ShowWindow", other, 9)
				call("SetForegroundWindow", other)
			}
			return
		}
		if e != nil {
			fail("启动失败")
			return
		}
		defer windows.CloseHandle(mx)
	}
	dir = os.Getenv("LOCALAPPDATA")
	if testMode {
		temp, err := os.MkdirTemp("", "whale-test-")
		if err != nil {
			panic(err)
		}
		defer os.RemoveAll(temp)
		dir = temp
		cls = w("WhaleBreath.Test")
	}
	if dir == "" {
		fail("缺少用户目录")
		return
	}
	dir = filepath.Join(dir, "WhaleBreath")
	if os.MkdirAll(dir, 0700) != nil {
		fail("无法创建用户目录")
		return
	}
	if err := loadWorkspace(); err != nil {
		fail("无法读取存档，已停止以保护原文件。" + err.Error())
		return
	}
	instance, _, _ = kernel.NewProc("GetModuleHandleW").Call(0)
	icon = loadIcon()
	if icon == 0 {
		icon = call("LoadIconW", 0, 32512)
	}
	c := wc{Proc: syscall.NewCallback(procedure), Instance: instance, Icon: icon, SmallIcon: icon, Cursor: call("LoadCursorW", 0, 32512), Brush: 16, Name: cls}
	c.Size = uint32(unsafe.Sizeof(c))
	if call("RegisterClassExW", ptr(&c)) == 0 {
		fail("无法注册窗口")
		return
	}
	font = makeFont(16, 400)
	width := min(1090, int(call("GetSystemMetrics", 0))*96/scale-32)
	height := min(740, int(call("GetSystemMetrics", 1))*96/scale-64)
	class := "WhaleBreath.Main"
	if testMode {
		class = "WhaleBreath.Test"
	}
	mainWindow = create(0, class, "鲸井有条", 0x2cf0000, 0, 12, 14, width, height, 0)
	rounded, material := int32(2), int32(2)
	dwm := syscall.NewLazyDLL("dwmapi.dll").NewProc("DwmSetWindowAttribute")
	dwm.Call(mainWindow, 33, ptr(&rounded), 4)
	dwm.Call(mainWindow, 38, ptr(&material), 4)
	popup = create(0, class, "小鲸提醒", 0xcc0000, 0x80, 10, 10, 448, 195, 0)
	noticeLabel = create(popup, "STATIC", "", child, 0, 14, 10, 406, 84, 0)
	startBtn = create(popup, "BUTTON", "休息", child|tab, 0, 12, 101, 80, 34, 901)
	snoozeBtn = create(popup, "BUTTON", "稍后 5 分", child|tab, 0, 99, 101, 99, 34, 910)
	skipBtn = create(popup, "BUTTON", "紧急跳过", child|tab, 0, 204, 101, 99, 34, 911)
	create(popup, "BUTTON", "查看今日", child|tab, 0, 308, 101, 99, 34, 912)
	doneBtn = create(popup, "BUTTON", "完成", child|tab, 0, 12, 101, 96, 34, 914)
	postponeBtn = create(popup, "BUTTON", "推迟 10 分钟", child|tab, 0, 118, 101, 144, 34, 915)
	if testMode {
		smoke()
	}
	boot()
	if view == nil {
		return
	}
	if !testMode {
		taskbar = uint32(call("RegisterWindowMessageW", ptr(w("TaskbarCreated"))))
		trayOK = tray(0)
		syscall.NewLazyDLL("wtsapi32.dll").NewProc("WTSRegisterSessionNotification").Call(mainWindow, 0)
	}
	started = time.Now()
	if !testMode {
		armNightSilence()
	}
	rhythm.Last = started
	recoverCycle()
	if call("SetTimer", mainWindow, 1, 1000, 0) == 0 {
		fail("计时器不可用")
		return
	}
	if testMode || !trayOK || (prefs.StartDashboard == nil || *prefs.StartDashboard) && (len(os.Args) < 2 || os.Args[1] != "--background") {
		show(mainWindow, true)
	}
	var event msg
	for {
		code := int32(call("GetMessageW", ptr(&event), 0, 0, 0))
		if code <= 0 {
			break
		}
		call("TranslateMessage", ptr(&event))
		call("DispatchMessageW", ptr(&event))
	}
}
func smoke() {
	b, e := os.ReadFile(filepath.Join(dir, "plan.json"))
	if e != nil && !os.IsNotExist(e) {
		panic(e)
	}
	exe, e := os.Executable()
	if e != nil {
		panic(e)
	}
	target := filepath.Join(dir, "Programs", "WhaleBreath.exe")
	if e = copyApp(exe, filepath.Dir(target), target); e != nil {
		panic(e)
	}
	if e = copyApp(exe, filepath.Dir(target), target); e != nil {
		panic(e)
	}
	if len(b) > 0 {
		panic("nonisolated workspace")
	}
	fmt.Println("PASS install and upgrade copy in isolation")
	for i := 0; i < 6; i++ {
		if !setCoat(i) {
			panic("missing overlay artwork")
		}
		if i < 5 && resource(fmt.Sprintf("pet%d_0", i)) == nil {
			panic("missing pet artwork")
		}
		stopYarn()
	}
	fmt.Println("PASS decoded all five cats and ocean resources")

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
	var surface overlayPlane
	if !loadArt() || !surface.init(240, 200) {
		panic("yarn DIB")
	}
	surface.release()
}

const child = 0x50000000
const tab = 0x10000
