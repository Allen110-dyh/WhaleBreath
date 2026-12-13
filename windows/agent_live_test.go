package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestDeepSeekLive(t *testing.T) {
	file := os.Getenv("WHALE_TEST_KEY_FILE")
	if file == "" {
		t.Skip("live API disabled")
	}
	key, e := os.ReadFile(file)
	if e != nil {
		t.Fatal("could not read the supplied test credential")
	}
	model := "deepseek-chat"
	result, e := query("models", Args{Provider: "DeepSeek"}, strings.TrimSpace(string(key)))
	if e != nil {
		t.Fatal(e)
	}
	ids := result.([]string)
	if len(ids) == 0 {
		t.Fatal("no conversation models returned")
	}
	model = ids[0]
	for _, id := range ids {
		if strings.Contains(strings.ToLower(id), "chat") || strings.Contains(strings.ToLower(id), "v3") {
			model = id
			break
		}
	}
	t.Log("Testing available model", model)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var x Args
		if r.Method != "POST" || json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<20)).Decode(&x) != nil {
			w.WriteHeader(400)
			return
		}
		x.Provider = "DeepSeek"
		x.Model = model
		value, e := agentTurn(r.Context(), x, strings.TrimSpace(string(key)))
		w.Header().Set("Content-Type", "application/json")
		if e != nil {
			json.NewEncoder(w).Encode(map[string]string{"error": e.Error()})
			return
		}
		json.NewEncoder(w).Encode(value)
	}))
	defer srv.Close()
	script := filepath.Join("..", "tools", "parity", "live.cjs")
	cmd := exec.Command("node", script, srv.URL)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	if e := cmd.Run(); e != nil {
		t.Fatal("live interaction assertions failed")
	}
}
