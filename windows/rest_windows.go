package main

import (
	"encoding/json"
	"fmt"
	"github.com/wailsapp/go-webview2/pkg/edge"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

type restView struct {
	window uintptr
	view   *edge.Chromium
}

var restingViews []*restView
var restClass bool

func closeRestViews() {
	views := restingViews
	restingViews = nil
	for _, v := range views {
		if v.view != nil {
			v.view.ShuttingDown()
			if controller := v.view.GetController(); controller != nil {
				table := *(*[26]uintptr)(*(*unsafe.Pointer)(unsafe.Pointer(controller)))
				syscall.SyscallN(table[24], ptr(controller))
				controller.Release()
			}
		}
		call("DestroyWindow", v.window)
	}
	restingViews = nil
}
func showRestViews() { openRestViews(false) }
func openRestViews(testing bool) {
	if locked || testMode && !testing || rhythm.Until.IsZero() {
		return
	}
	if prefs.KeepVideo && (fullscreen() || blocking) {
		return
	}
	closeRestViews()
	class := w("WhaleBreath.Rest")
	if !restClass {
		c := wc{Size: uint32(unsafe.Sizeof(wc{})), Proc: syscall.NewCallback(func(h uintptr, m uint32, a, b uintptr) uintptr {
			if m == 5 {
				for _, v := range restingViews {
					if v.window == h && v.view != nil {
						v.view.Resize()
					}
				}
			}
			if m == 16 {
				action(911)
				closeRestViews()
				return 0
			}
			return call("DefWindowProcW", h, uintptr(m), a, b)
		}), Instance: instance, Cursor: call("LoadCursorW", 0, 32512), Name: class}
		restClass = call("RegisterClassExW", ptr(&c)) != 0
	}
	if !restClass {
		return
	}
	tones := map[string][2]string{"深海": {"#061e33", "#8cd8f3"}, "夜色": {"#13122b", "#cdc0ff"}, "暮雾": {"#352c32", "#efd0b7"}}
	c := tones[prefs.RestBackdrop]
	if c[0] == "" {
		c = tones["深海"]
	}
	bg := assetOrigin + "/sceneDark" + fmt.Sprint(prefs.Theme) + ".png"
	instruction, _ := json.Marshal(uiText(restText))
	html := fmt.Sprintf(`<!doctype html><meta charset=utf-8><style>
 *{box-sizing:border-box}body{margin:0;height:100vh;display:grid;place-items:center;font:17px/1.65 "Segoe UI Variable","Microsoft YaHei UI",sans-serif;color:#f2f7fb;background:%s}
 body:before{content:"";position:fixed;inset:0;background:url("%s") center/cover;opacity:.16}
 main{position:relative;text-align:center;max-width:700px;padding:50px}
 h1{font-size:34px;font-weight:550;margin:10px}p{color:#d2e5ed;margin:14px}.circle{margin:40px auto;width:170px;height:170px;border-radius:50%%;display:grid;place-items:center;background:radial-gradient(circle,#79cecf38,#8be6f315);border:1px solid #b7f6ff42;box-shadow:0 0 90px #5bb5d91c;animation:breathe 9s ease-in-out infinite;color:%s;font-size:24px}
 @keyframes breathe{45%%{transform:scale(1.22)}}button{border:1px solid #ddf5ff32;background:#f0fbff18;color:inherit;border-radius:22px;padding:10px 22px;font:inherit;margin:8px;cursor:pointer}button:hover{background:#f0fbff2e}
 small{color:#a7c0cc}.actions{margin-top:28px}@media(prefers-reduced-motion:reduce){.circle{animation:none}}
 </style><main><small>鲸鲸有条 · 休息一下</small><h1>给自己留一点空隙</h1><p>先写下回来后的第一步，再离开屏幕活动一下。</p><div class=circle id=remaining></div><p id=care></p><div class=actions><button onclick="chrome.webview.postMessage('skip')">紧急跳过并记录</button><button onclick="chrome.webview.postMessage('hide')">保留休息计时</button></div><small>呼吸保持自然，放松肩颈，看看远处。</small></main><script>document.querySelector('#care').textContent=%s;function update(n){document.querySelector('#remaining').textContent=Math.floor(n/60)+':'+String(n%%60).padStart(2,'0')}</script>`, c[0], bg, c[1], instruction)
	for _, bounds := range displays() {
		h := create(0, "WhaleBreath.Rest", "鲸鲸有条 · 休息", 0x90000000, 0x88, 0, 0, 10, 10, 0)
		if h == 0 {
			continue
		}
		call("SetWindowPos", h, ^uintptr(0), uintptr(bounds[0]), uintptr(bounds[1]), uintptr(bounds[2]-bounds[0]), uintptr(bounds[3]-bounds[1]), 0x50)
		v := edge.NewChromium()
		v.SetErrorCallback(func(e error) { fmt.Println("Rest window initialization:", e) })
		v.DataPath = filepathJoinRuntime()
		item := &restView{window: h, view: v}
		restingViews = append(restingViews, item)
		v.SetGlobalPermission(edge.CoreWebView2PermissionStateDeny)
		v.MessageCallback = func(msg string, _ *edge.ICoreWebView2, event *edge.ICoreWebView2WebMessageReceivedEventArgs) {
			src, e := event.GetSource()
			if e != nil || src != "about:blank" {
				return
			}
			dispatch(func() {
				if strings.Trim(msg, "\"") == "skip" {
					action(911)
				}
				closeRestViews()
			})
		}
		if !v.Embed(h) {
			call("DestroyWindow", h)
			item.view = nil
			continue
		}
		if err := mapDesktopAssets(v); err != nil {
			closeRestViews()
			fail("休息画面资源加载失败：" + err.Error())
			return
		}
		configureRaster(v, h)
		v.NavigateToString(uiMarkup(html))
		v.Resize()
	}
	tickRestViews(time.Now())
}
func filepathJoinRuntime() string { return dir + "\\Runtime" }
func tickRestViews(now time.Time) {
	if len(restingViews) == 0 {
		return
	}
	if rhythm.Until.IsZero() || locked {
		closeRestViews()
		return
	}
	remaining := max(0, int(time.Until(rhythm.Until).Seconds()))
	for _, v := range restingViews {
		if v.view != nil {
			v.view.Eval(fmt.Sprintf("update(%d)", remaining))
		}
	}
}
