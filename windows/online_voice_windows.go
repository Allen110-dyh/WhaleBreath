package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

var onlineVoiceMu sync.Mutex
var onlineVoicePython = map[string]string{}

func edgePython(ctx context.Context, root string) (string, error) {
	onlineVoiceMu.Lock()
	defer onlineVoiceMu.Unlock()
	if ready := onlineVoicePython[root]; ready != "" {
		return ready, nil
	}
	folder := filepath.Join(root, "OnlineVoice")
	if e := os.MkdirAll(folder, 0700); e != nil {
		return "", e
	}
	for name, source := range map[string]string{"PrepareOnlineVoice.ps1": "desktop/PrepareOnlineVoice.ps1", "OnlineVoice.json": "desktop/OnlineVoice.json", "Synthesize.py": "desktop/Synthesize.py"} {
		b, e := content.ReadFile(source)
		if e != nil {
			return "", e
		}
		if e = atomicWrite(filepath.Join(folder, name), b); e != nil {
			return "", e
		}
	}
	prepared, _ := content.ReadFile("desktop/PrepareOnlineVoice.ps1")
	script := "& {" + string(prepared) + "} -Runtime $env:WB_RUNTIME -Manifest $env:WB_MANIFEST"
	base := ps(script)
	preparation, done := context.WithTimeout(context.WithoutCancel(ctx), 4*time.Minute)
	defer done()
	command := exec.CommandContext(preparation, base.Path, base.Args[1:]...)
	command.SysProcAttr = base.SysProcAttr
	command.Env = append(os.Environ(), "WB_PREPARE="+filepath.Join(folder, "PrepareOnlineVoice.ps1"), "WB_RUNTIME="+root, "WB_MANIFEST="+filepath.Join(folder, "OnlineVoice.json"))
	out, e := command.Output()
	if e != nil {
		if failure, ok := e.(*exec.ExitError); ok {
			return "", fmt.Errorf("在线语音环境准备失败：%.1600s", strings.TrimSpace(string(failure.Stderr)))
		}
		return "", fmt.Errorf("在线语音环境准备失败：%v", e)
	}
	file := strings.TrimSpace(strings.TrimPrefix(string(out), "\ufeff"))
	if info, e := os.Stat(file); e != nil || info.IsDir() {
		return "", errors.New("在线语音组件准备未完成")
	}
	onlineVoicePython[root] = file
	if e := ctx.Err(); e != nil {
		return "", e
	}
	return file, nil
}
