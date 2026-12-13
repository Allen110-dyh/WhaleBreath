package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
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
	ps := filepath.Join(os.Getenv("SystemRoot"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
	script := `$ErrorActionPreference='Stop'
$dir=[Environment]::GetFolderPath('Programs')
$ws=New-Object -ComObject WScript.Shell
$d=Join-Path $dir '鲸井有条.lnk'
$s=$ws.CreateShortcut($d)
if ((Test-Path -LiteralPath $d) -and $s.TargetPath -ne $env:WHALE_EXE) { throw 'Shortcut name in use' }
$s.TargetPath=$env:WHALE_EXE
$s.Description='鲸井有条 WhaleFlow'
$s.Save()
$old=Join-Path $dir 'WhaleBreath.lnk'
if ((Test-Path -LiteralPath $old) -and $ws.CreateShortcut($old).TargetPath -eq $env:WHALE_EXE) { Remove-Item -LiteralPath $old }`
	cmd := exec.Command(ps, "-NoProfile", "-NonInteractive", "-Command", script)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	cmd.Env = append(os.Environ(), "WHALE_EXE="+dest)
	if cmd.Run() != nil {
		alert("已安装，无法创建开始菜单快捷方式。程序在 " + dest)
	}
	if err = exec.Command(dest).Start(); err != nil {
		alert(fmt.Sprintf("请打开 %s", dest))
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
