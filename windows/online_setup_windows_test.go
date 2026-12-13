package main

import (
	"context"
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"
)

func TestCleanOnlineVoiceSetup(t *testing.T) {
	if os.Getenv("WHALE_TEST_ONLINE_SETUP") != "1" {
		t.Skip("online setup disabled")
	}
	root := t.TempDir()
	ctx, done := context.WithTimeout(context.Background(), 4*time.Minute)
	defer done()
	python, e := edgePython(ctx, root)
	if e != nil {
		t.Fatal(e)
	}
	out, e := exec.CommandContext(ctx, python, "-I", "-c", "import importlib.metadata;print(importlib.metadata.version('edge-tts'))").CombinedOutput()
	if e != nil || strings.TrimSpace(string(out)) != "7.4.2" {
		t.Fatal("online import", string(out), e)
	}
	again, e := edgePython(ctx, root)
	if e != nil || again != python {
		t.Fatal("online runtime reuse", e)
	}
	t.Log("PASS clean online environment and reuse; no account or offline model")
}
