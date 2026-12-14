package main

import (
	"fmt"
	"github.com/wailsapp/go-webview2/pkg/edge"
	"math"
	"os"
	"strconv"
	"strings"
	"unsafe"
)

var testDPI int

func applyTestDPI() {
	if !testMode {
		return
	}
	for _, arg := range os.Args[2:] {
		if strings.HasPrefix(arg, "--test-dpi=") {
			if n, e := strconv.Atoi(strings.TrimPrefix(arg, "--test-dpi=")); e == nil && n >= 96 && n <= 240 {
				testDPI = n
				scale = n
			}
		}
	}
}
func prepareDPI() {
	if p := user.NewProc("SetProcessDpiAwarenessContext"); p.Find() == nil {
		p.Call(^uintptr(3))
	}
	if p := user.NewProc("GetDpiForSystem"); p.Find() == nil {
		if n, _, _ := p.Call(); n >= 96 && n <= 480 {
			scale = int(n)
		}
	}
}
func configureRaster(v *edge.Chromium, h uintptr) {
	if v == nil {
		return
	}
	v.GetController().PutZoomFactor(1)
	if c := v.GetController().GetICoreWebView2Controller3(); c != nil {
		dpi := scale
		if p := user.NewProc("GetDpiForWindow"); p.Find() == nil {
			if n, _, _ := p.Call(h); n >= 96 && n <= 480 {
				dpi = int(n)
			}
		}
		if testDPI > 0 {
			dpi = testDPI
		}
		c.PutShouldDetectMonitorScaleChanges(testDPI == 0)
		// v1.0.23 passes a pointer here, but the COM setter expects a double by value.
		factor := float64(dpi) / 96
		hr, _, _ := c.Vtbl.PutRasterizationScale.Call(ptr(c), uintptr(math.Float64bits(factor)))
		actual, err := c.GetRasterizationScale()
		if hr != 0 || err != nil || math.Abs(actual-factor) > .001 {
			fail(fmt.Sprintf("WebView2 rasterization: wanted %.2f, actual %.2f, HRESULT %x (%v)", factor, actual, hr, err))
		}
		c.Vtbl.Release.Call(ptr(c))
	}
}
func dpiMessage(h uintptr, m uint32, a, b uintptr) bool {
	if h != mainWindow {
		return false
	}
	if m == 0x24 {
		limits := (*[10]int32)(*(*unsafe.Pointer)(unsafe.Pointer(&b)))
		limits[6] = int32(770 * scale / 96)
		limits[7] = int32(520 * scale / 96)
		return true
	}
	if m == 0x2e0 {
		n := int(a & 0xffff)
		if n < 96 || n > 480 {
			return false
		}
		scale = n
		refreshNativeFonts()
		rect := (*[4]int32)(*(*unsafe.Pointer)(unsafe.Pointer(&b)))
		call("SetWindowPos", h, 0, uintptr(rect[0]), uintptr(rect[1]), uintptr(rect[2]-rect[0]), uintptr(rect[3]-rect[1]), 0x14)
		configureRaster(view, h)
		if view != nil {
			view.Resize()
		}
		return true
	}
	return false
}
