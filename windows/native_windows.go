package main

import (
	"encoding/base64"
	"errors"
	"runtime"
	"syscall"
	"unsafe"
)

var user = syscall.NewLazyDLL("user32.dll")
var kernel = syscall.NewLazyDLL("kernel32.dll")
var crypt = syscall.NewLazyDLL("crypt32.dll")
var shell = syscall.NewLazyDLL("shell32.dll")
var gdi = syscall.NewLazyDLL("gdi32.dll")
var sendProc = user.NewProc("SendMessageW")
var defProc = user.NewProc("DefWindowProcW")
var mainWindow, popup, instance, font, titleFont, icon uintptr
var scale = 96

type point struct{ X, Y int32 }
type msg struct {
	Window  uintptr
	Message uint32
	W, L    uintptr
	Time    uint32
	Where   point
	Private uint32
}
type wc struct {
	Size, Style                         uint32
	Proc                                uintptr
	ClassExtra, WindowExtra             int32
	Instance, Icon, Cursor, Brush, Menu uintptr
	Name                                *uint16
	SmallIcon                           uintptr
}
type notice struct {
	Size                uint32
	Window              uintptr
	ID, Flags, Callback uint32
	Icon                uintptr
	Tip                 [128]uint16
	State, Mask         uint32
	Info                [256]uint16
	Timeout             uint32
	Title               [64]uint16
	InfoFlags           uint32
	Guid                [16]byte
	BalloonIcon         uintptr
}

const trayEvent = 0x8002
const asyncEvent = 0x8003
const hotkeyID = 3901

func ptr[T any](p *T) uintptr { return uintptr(unsafe.Pointer(p)) }
func w(s string) *uint16 {
	p, err := syscall.UTF16PtrFromString(s)
	if err != nil {
		p, _ = syscall.UTF16PtrFromString("")
	}
	return p
}
func u(x int) uintptr  { return uintptr(x) }
func px(x int) uintptr { return uintptr(x * scale / 96) }
func call(name string, args ...uintptr) uintptr {
	ret, _, _ := user.NewProc(name).Call(args...)
	return ret
}
func send(h uintptr, m uint32, a, b uintptr) uintptr {
	ret, _, _ := sendProc.Call(h, uintptr(m), a, b)
	return ret
}
func set(h uintptr, text string) {
	if h == noticeLabel && h != 0 {
		noticeText = text
		if noticeWanted {
			queueNotification()
		}
		return
	}
	v := w(text)
	call("SetWindowTextW", h, ptr(v))
	runtime.KeepAlive(v)
}
func read(h uintptr) string {
	n := call("GetWindowTextLengthW", h) + 1
	b := make([]uint16, n)
	call("GetWindowTextW", h, ptr(&b[0]), n)
	return syscall.UTF16ToString(b)
}
func textMessage(h uintptr, m uint32, text string) uintptr {
	v := w(text)
	r := send(h, m, 0, ptr(v))
	runtime.KeepAlive(v)
	return r
}
func alert(s string) {
	a, b := w(uiText(s)), w(uiText("鲸鲸有条"))
	call("MessageBoxW", mainWindow, ptr(a), ptr(b), 0x40)
	runtime.KeepAlive(a)
	runtime.KeepAlive(b)
}
func show(h uintptr, yes bool) {
	if noticeShow(h, yes) {
		return
	}
	v := 0
	if yes {
		v = 5
	}
	call("ShowWindow", h, u(v))
}
func create(parent uintptr, cls, label string, style, ex uintptr, x, y, width, height, id int) uintptr {
	if parent == popup && parent != 0 {
		style &^= 0x10000000
	}
	if cls == "BUTTON" {
		label = uiText(label)
	}
	c, s := w(cls), w(label)
	h := call("CreateWindowExW", ex, ptr(c), ptr(s), style, px(x), px(y), px(width), px(height), parent, u(id), instance, 0)
	runtime.KeepAlive(c)
	runtime.KeepAlive(s)
	if h == 0 {
		panic("window creation failed")
	}
	if parent != 0 {
		send(h, 0x30, font, 1)
	}
	return h
}
func makeFont(height, weight int) uintptr {
	name := w("Microsoft YaHei UI")
	f, _, _ := gdi.NewProc("CreateFontW").Call(px(-height), 0, 0, 0, u(weight), 0, 0, 0, 1, 0, 0, 5, 0, ptr(name))
	runtime.KeepAlive(name)
	return f
}
func tray(action int) bool {
	n := notice{Window: mainWindow, ID: 1, Flags: 7, Callback: trayEvent, Icon: icon}
	n.Size = uint32(unsafe.Sizeof(n))
	tip, _ := syscall.UTF16FromString(uiText("鲸鲸有条 · 单击打开，右键菜单"))
	copy(n.Tip[:], tip)
	r, _, _ := shell.NewProc("Shell_NotifyIconW").Call(u(action), ptr(&n))
	return r != 0
}
func restore() {
	if view != nil {
		view.Show()
	}
	call("ShowWindow", mainWindow, 9)
	call("SetForegroundWindow", mainWindow)
}
func trayMenu() {
	menu := call("CreatePopupMenu")
	defer call("DestroyMenu", menu)
	for i, s := range []string{"打开小鲸", "现在休息", "记录喝水", "退出小鲸", "一键录音 / 结束", "取消录音", "暂停或继续播报", "停止播报", "临时静音"} {
		v := w(uiText(s))
		call("AppendMenuW", menu, 0, u(900+i), ptr(v))
		runtime.KeepAlive(v)
	}
	var p point
	call("GetCursorPos", ptr(&p))
	call("SetForegroundWindow", mainWindow)
	id := call("TrackPopupMenu", menu, 0x102, uintptr(p.X), uintptr(p.Y), 0, mainWindow, 0)
	if id != 0 {
		action(int(id))
	}
}
func idleSeconds() int {
	input := [2]uint32{8, 0}
	if call("GetLastInputInfo", ptr(&input[0])) == 0 {
		return 0
	}
	ticks, _, _ := kernel.NewProc("GetTickCount").Call()
	return int((uint32(ticks) - input[1]) / 1000)
}

type blob struct {
	Size uint32
	Data *byte
}

func protect(text string, encode bool) (string, error) {
	if text == "" {
		return "", errors.New("未配置密钥")
	}
	b := []byte(text)
	api := "CryptProtectData"
	if !encode {
		decoded, e := base64.StdEncoding.DecodeString(text)
		if e != nil || len(decoded) == 0 {
			return "", errors.New("请重新配置密钥")
		}
		b = decoded
		api = "CryptUnprotectData"
	}
	in := blob{uint32(len(b)), &b[0]}
	var out blob
	result, _, _ := crypt.NewProc(api).Call(ptr(&in), 0, 0, 0, 0, 1, ptr(&out))
	runtime.KeepAlive(in)
	if result == 0 {
		return "", errors.New("Windows 无法访问当前用户的密钥，请重新配置")
	}
	defer kernel.NewProc("LocalFree").Call(ptr(out.Data))
	bytes := unsafe.Slice(out.Data, out.Size)
	defer clear(bytes)
	if encode {
		return base64.StdEncoding.EncodeToString(bytes), nil
	}
	return string(bytes), nil
}

func openLocal(path string) {
	v, op := w(path), w("open")
	shell.NewProc("ShellExecuteW").Call(mainWindow, ptr(op), ptr(v), 0, 0, 1)
	runtime.KeepAlive(v)
	runtime.KeepAlive(op)
}
