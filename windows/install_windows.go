package main

import (
	"fmt"
	"golang.org/x/sys/windows"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"unsafe"
)

// Only the named setup download installs. Renamed builds are portable.
func install() bool {
	src, err := os.Executable()
	if err != nil || !strings.HasPrefix(strings.ToLower(filepath.Base(src)), "whalebreath-setup-") {
		return false
	}
	local := os.Getenv("LOCALAPPDATA")
	if local == "" {
		alert("无法找到本机应用目录")
		return true
	}
	dir := filepath.Join(local, "Programs", "WhaleBreath")
	dest := filepath.Join(dir, "WhaleBreath.exe")
	if err = copyApp(src, dir, dest); err != nil {
		alert("安装失败，请先从托盘退出小鲸再重试。")
		return true
	}
	shortcutErr := installShortcut(dest)
	if err = exec.Command(dest).Start(); err != nil {
		alert(fmt.Sprintf("请打开 %s", dest))
	} else if shortcutErr != nil {
		alert("已启动，无法创建开始菜单快捷方式。程序在 " + dest + " · " + shortcutErr.Error())
	}
	return true
}
func copyApp(src, dir, dest string) error {
	if e := os.MkdirAll(dir, 0700); e != nil {
		return e
	}
	b, e := os.ReadFile(src)
	if e != nil {
		return e
	}
	f, e := os.CreateTemp(dir, "install-*.tmp")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	_, e = f.Write(b)
	err := f.Close()
	if e != nil {
		return e
	}
	if err != nil {
		return err
	}
	return os.Rename(f.Name(), dest)
}

// The installer runs on the locked UI thread. Use wide Windows shell
// interfaces so a Chinese shortcut also works on non-Chinese systems.
type shellLink struct{ table *[21]uintptr }

//go:uintptrescapes
func (obj *shellLink) invoke(slot int, args ...uintptr) error {
	hr, _, _ := syscall.SyscallN(obj.table[slot], append([]uintptr{ptr(obj)}, args...)...)
	if int32(hr) < 0 {
		return fmt.Errorf("Shell %d: 0x%08x", slot, uint32(hr))
	}
	return nil
}
func installShortcut(dest string) error {
	dir, e := windows.KnownFolderPath(windows.FOLDERID_Programs, 0)
	if e != nil {
		return e
	}
	if e = os.MkdirAll(dir, 0700); e != nil {
		return e
	}
	ole := windows.NewLazySystemDLL("ole32.dll")
	h, _, _ := ole.NewProc("CoInitializeEx").Call(0, windows.COINIT_APARTMENTTHREADED)
	if int32(h) < 0 {
		return fmt.Errorf("COM: %x", h)
	}
	defer ole.NewProc("CoUninitialize").Call()
	cls, _ := windows.GUIDFromString("{00021401-0000-0000-C000-000000000046}")
	iid, _ := windows.GUIDFromString("{000214F9-0000-0000-C000-000000000046}")
	persist, _ := windows.GUIDFromString("{0000010b-0000-0000-C000-000000000046}")
	var link, file *shellLink
	hr, _, _ := ole.NewProc("CoCreateInstance").Call(uintptr(unsafe.Pointer(&cls)), 0, 1, uintptr(unsafe.Pointer(&iid)), uintptr(unsafe.Pointer(&link)))
	if int32(hr) < 0 {
		return fmt.Errorf("ShellLink: %x", hr)
	}
	defer link.invoke(2)
	if e = link.invoke(0, ptr(&persist), ptr(&file)); e != nil {
		return e
	}
	defer file.invoke(2)
	path := filepath.Join(dir, "鲸鲸有条.lnk")
	ensureOwned := func(p string) error {
		n := w(p)
		defer runtime.KeepAlive(n)
		if err := file.invoke(5, ptr(n), 0); err != nil {
			return err
		}
		buf := make([]uint16, 32768)
		if err := link.invoke(3, ptr(&buf[0]), uintptr(len(buf)), 0, 4); err != nil {
			return err
		}
		if !strings.EqualFold(windows.UTF16ToString(buf), dest) {
			return fmt.Errorf("同名快捷方式已存在")
		}
		return nil
	}
	if _, err := os.Lstat(path); err == nil {
		if e = ensureOwned(path); e != nil {
			return e
		}
	} else if !os.IsNotExist(err) {
		return err
	} else {
		target, n := w(dest), w(path)
		defer runtime.KeepAlive(target)
		defer runtime.KeepAlive(n)
		if e = link.invoke(20, ptr(target)); e != nil {
			return e
		}
		if e = file.invoke(6, ptr(n), 1); e != nil {
			return e
		}
	}
	for _, name := range []string{"WhaleBreath.lnk", "鲸井有条.lnk", "小鲸换气.lnk"} {
		old := filepath.Join(dir, name)
		if _, err := os.Lstat(old); err == nil && ensureOwned(old) == nil {
			if err := os.Remove(old); err != nil {
				return err
			}
		}
	}
	return nil
}
