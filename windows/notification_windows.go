package main

import (
	"encoding/json"
	"fmt"
	"github.com/wailsapp/go-webview2/pkg/edge"
	"math"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var noticeView *edge.Chromium
var noticeReady, noticeWanted, noticeQueued, noticeDark bool
var noticeText string
var noticeSequence uint64
var noticeControls = map[uintptr]bool{}
var noticeTest func(string, float64, bool)
var noticeHeight float64

func noticeControl(h uintptr) bool {
	return h != 0 && (h == startBtn || h == snoozeBtn || h == skipBtn || h == doneBtn || h == postponeBtn)
}
func noticeShow(h uintptr, yes bool) bool {
	if h != 0 && h == popup {
		if !yes {
			hideNotification()
		} else {
			noticeWanted = true
			queueNotification()
		}
		return true
	}
	if noticeControl(h) {
		noticeControls[h] = yes
		if noticeWanted {
			queueNotification()
		}
		return true
	}
	return false
}
func queueNotification() {
	if noticeQueued {
		return
	}
	noticeQueued = true
	dispatch(func() { noticeQueued = false; syncNotification() })
}
func hideNotification() {
	noticeWanted = false
	noticeReady = false
	call("ShowWindow", popup, 0)
	if noticeView != nil {
		v := noticeView
		noticeView = nil
		v.ShuttingDown()
		if c := v.GetController(); c != nil {
			table := *(*[26]uintptr)(*(*unsafe.Pointer)(unsafe.Pointer(c)))
			syscall.SyscallN(table[24], ptr(c))
			c.Release()
		}
	}
}
func notificationDocument() string {
	b, _ := content.ReadFile("desktop/notice.html")
	css, _ := content.ReadFile("desktop/design.css")
	return strings.ReplaceAll(strings.ReplaceAll(string(b), "{{design.css}}", string(css)), "{{nonce}}", auth)
}
func currentNotice() map[string]any {
	english := prefs.Language == "en"
	title := "小鲸提醒"
	if recording() {
		title = "正在录音"
	} else if popupBreak {
		title = "该起身休息了"
	} else if reminderID != "" {
		title = "到时间了"
	} else if !rhythm.Until.IsZero() {
		title = "休息一下"
	}
	names := map[string]string{"小鲸提醒": "Whale reminder", "正在录音": "Recording", "该起身休息了": "Time for a break", "到时间了": "Reminder", "休息一下": "Take a break", "休息": "Take a break", "稍后 5 分": "In 5 min", "紧急跳过": "Skip once", "完成": "Done", "推迟 10 分钟": "In 10 min", "查看": "View", "结束并发送": "Finish & send"}
	label := func(s string) string {
		if english {
			if v := names[s]; v != "" {
				return v
			}
		}
		return uiText(s)
	}
	actions := []map[string]any{}
	add := func(id int, title, style string) {
		actions = append(actions, map[string]any{"id": id, "title": label(title), "style": style})
	}
	if recording() {
		add(904, "结束并发送", "primary")
	} else if reminderID != "" {
		add(914, "完成", "primary")
		add(915, "推迟 10 分钟", "")
	}
	if popupBreak {
		add(901, "休息", "primary")
		if !rhythm.Delayed {
			add(910, "稍后 5 分", "")
		}
		add(911, "紧急跳过", "minor")
	}
	add(912, "查看", "view")
	colors := []string{"#604732", "#136647", "#6033AB", "#9A2755", "#9C431B", "#08639C"}
	rgb := []string{"96 71 50", "19 102 71", "96 51 171", "154 39 85", "156 67 27", "8 99 156"}
	i := max(0, min(5, prefs.Theme))
	brand := colors[i]
	panel, edgeColor, text, sub := "#f8fbfcf2", "#ffffffb8", "#202124", "#686a70"
	if noticeDark {
		brand = []string{"#f0ce9f", "#95e7c0", "#cebeff", "#ffb1cb", "#ffb18a", "#85dbff"}[i]
		panel = "#202730f5"
		edgeColor = "#ffffff24"
		text = "#f2f2f5"
		sub = "#b5b5bd"
	}
	palette := map[string]string{"brand": brand, "rgb": rgb[i], "text": text, "sub": sub, "notice-panel": panel, "notice-edge": edgeColor, "edge": edgeColor}
	if noticeDark {
		palette["notice-on-accent"] = "#15212a"
	} else {
		palette["notice-on-accent"] = "#ffffff"
	}
	quiet := quietWith(time.Now(), prefs) || prefs.QuietTo > time.Now().UnixMilli() || prefs.SprintUntil > time.Now().UnixMilli()
	return map[string]any{"sequence": noticeSequence, "language": prefs.Language, "dark": noticeDark, "title": label(title), "text": noticeText, "actions": actions, "palette": palette, "quiet": quiet}
}
func syncNotification() {
	if !noticeWanted || locked {
		return
	}
	if noticeView == nil {
		v := edge.NewChromium()
		v.DataPath = filepathJoinRuntime()
		noticeView = v
		noticeReady = false
		v.SetGlobalPermission(edge.CoreWebView2PermissionStateDeny)
		v.SetErrorCallback(func(e error) { fmt.Println("Notification renderer:", e) })
		v.MessageCallback = func(s string, _ *edge.ICoreWebView2, a *edge.ICoreWebView2WebMessageReceivedEventArgs) {
			origin, e := a.GetSource()
			if e != nil || origin != "about:blank" {
				return
			}
			var msg struct {
				Nonce, Action    string
				Sequence         uint64
				Height           float64
				Command          int
				Collapsed, Fonts bool
			}
			if json.Unmarshal([]byte(s), &msg) != nil || msg.Nonce != auth {
				return
			}
			dispatch(func() {
				if noticeView != v || !noticeWanted {
					return
				}
				if testMode {
					fmt.Printf("NOTICE %s height %.0f\n", msg.Action, msg.Height)
				}
				if msg.Action == "ready" {
					noticeReady = true
					queueNotification()
					return
				}
				if msg.Sequence != noticeSequence {
					return
				}
				switch msg.Action {
				case "resize":
					sizeNotification(msg.Height)
				case "close":
					if recording() {
						cancelRecording()
					}
					if popupBreak && !rhythm.Delayed {
						action(910)
					}
					hideNotification()
					if noticeTest != nil {
						noticeTest("closed", 0, true)
					}
				case "drag":
					call("ReleaseCapture")
					call("SendMessageW", popup, 0xa1, 2, 0)
				case "command":
					switch msg.Command {
					case 901, 904, 910, 911, 912, 914, 915:
						action(msg.Command)
					}
				case "painted":
					if noticeTest != nil {
						noticeTest("painted", msg.Height, msg.Collapsed)
					}
				}
			})
		}
		if !v.Embed(popup) {
			noticeView = nil
			return
		}
		if e := mapDesktopAssets(v); e != nil {
			hideNotification()
			return
		}
		configureRaster(v, popup)
		v.SetBackgroundColour(0, 0, 0, 0)
		if s, e := v.GetSettings(); e == nil {
			s.PutAreDevToolsEnabled(false)
			s.PutAreDefaultContextMenusEnabled(false)
			s.PutIsZoomControlEnabled(false)
		}
		v.NavigateToString(notificationDocument())
		v.Resize()
		return
	}
	if noticeReady {
		data, _ := json.Marshal(currentNotice())
		noticeView.Eval("render(" + string(data) + ")")
	}
}
func noticeWorkArea() [4]int32 {
	h := call("GetForegroundWindow")
	monitor := call("MonitorFromWindow", h, 2)
	info := monitorInfo{Size: 40}
	if call("GetMonitorInfoW", monitor, ptr(&info)) != 0 {
		return info.Work
	}
	return [4]int32{0, 0, int32(call("GetSystemMetrics", 0)), int32(call("GetSystemMetrics", 1))}
}
func sizeNotification(height float64) {
	if !noticeWanted || noticeView == nil || !heightValid(height) {
		return
	}
	noticeHeight = height
	dpi := scale
	if p := user.NewProc("GetDpiForWindow"); p.Find() == nil {
		if n, _, _ := p.Call(popup); n >= 96 && n <= 480 {
			dpi = int(n)
		}
	}
	if testDPI > 0 {
		dpi = testDPI
	}
	width := int(math.Round(406 * float64(dpi) / 96))
	h := int(math.Round(height * float64(dpi) / 96))
	area := noticeWorkArea()
	x, y := int(area[2])-width-18*dpi/96, int(area[1])+18*dpi/96
	var bounds [4]int32
	visible := call("IsWindowVisible", popup) != 0
	if visible {
		call("GetWindowRect", popup, ptr(&bounds))
		x, y = int(bounds[0]), int(bounds[1])
	} else if prefs.NoticeX != nil && prefs.NoticeY != nil {
		for _, r := range displays() {
			if *prefs.NoticeX >= int(r[0]) && *prefs.NoticeX+width <= int(r[2]) && *prefs.NoticeY >= int(r[1]) && *prefs.NoticeY+h <= int(r[3]) {
				x, y = *prefs.NoticeX, *prefs.NoticeY
				break
			}
		}
	}
	call("SetWindowPos", popup, ^uintptr(0), u(x), u(y), u(width), u(h), 0x10)
	region, _, _ := gdi.NewProc("CreateRoundRectRgn").Call(0, 0, u(width+1), u(h+1), u(32*dpi/96), u(32*dpi/96))
	if region != 0 {
		if call("SetWindowRgn", popup, region, 1) == 0 {
			gdi.NewProc("DeleteObject").Call(region)
		}
	}
	if !visible {
		call("ShowWindow", popup, 4)
	}
	noticeView.Show()
	noticeView.Resize()
	noticeView.NotifyParentWindowPositionChanged()
	if testMode {
		fmt.Printf("NOTICE host visible %d at %d,%d size %d,%d\n", call("IsWindowVisible", popup), x, y, width, h)
	}
}
func heightValid(h float64) bool { return !math.IsNaN(h) && !math.IsInf(h, 0) && h >= 65 && h <= 360 }
func notificationMessage(h uintptr, m uint32, a, b uintptr) bool {
	if h != popup || h == 0 {
		return false
	}
	if m == 0x2e0 && noticeView != nil {
		configureRaster(noticeView, popup)
		sizeNotification(noticeHeight)
		return true
	}
	if m == 5 && noticeView != nil {
		noticeView.Resize()
	}
	if m == 0x232 {
		var r [4]int32
		call("GetWindowRect", popup, ptr(&r))
		push("noticePlacement", map[string]int{"noticeX": int(r[0]), "noticeY": int(r[1])})
	}
	return false
}

func beginNotificationTest(done func()) {
    // Rest-window teardown can finish activation messages asynchronously.
    // Establish a known foreground fixture before checking notification focus.
    call("SetForegroundWindow",mainWindow)
    time.AfterFunc(150*time.Millisecond,func(){dispatch(func(){beginStableNotificationTest(done)})})
}
func beginStableNotificationTest(done func()) {
	before := call("GetForegroundWindow")
    if before!=mainWindow {fail("Notification test setup: main window did not acquire focus")}
	stage := 0
	fullHeight := 0.0
	noticeTest = func(event string, height float64, collapsed bool) {
		if event == "painted" && stage == 0 {
			if call("IsWindowVisible", popup) == 0 || call("GetForegroundWindow") != before {
                fail(fmt.Sprintf("Notification stole focus or was not visible: %x -> %x (popup %x)",before,call("GetForegroundWindow"),popup))
			}
			fullHeight = height
			stage = 10
			time.AfterFunc(240*time.Millisecond, func() {
				dispatch(func() {
					captureNoticeTest()
					stage = 1
					noticeView.Eval("document.querySelector('[data-action=collapse]').click()")
				})
			})
		} else if event == "painted" && stage == 1 && collapsed {
			if height >= fullHeight {
				fail("Notification collapse did not reduce height")
			}
			stage = 2
			noticeView.Eval("document.querySelector('[data-action=close]').click()")
		} else if event == "closed" && stage == 2 {
			if noticeView != nil || call("IsWindowVisible", popup) != 0 {
				fail("Notification did not close")
			}
			noticeTest = nil
			fmt.Println("PASS themed notification visible, no focus change, collapse, close and renderer release")
			done()
		}
	}
	noticeSequence++
	noticeText = "测试提醒 · 14:00\n先写下下一步，再离开屏幕活动。"
	popupBreak = true
	reminderID = ""
	noticeWanted = true
	syncNotification()
}
