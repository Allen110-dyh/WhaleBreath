package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestAgentProtocolsPreserveToolsAndContext(t *testing.T) {
	for _, wire := range []string{"responses", "chat", "anthropic", "gemini"} {
		t.Run(wire, func(t *testing.T) {
			count := 0
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				count++
				var body map[string]any
				if json.NewDecoder(r.Body).Decode(&body) != nil {
					t.Error("request was not JSON")
				}
				w.Header().Set("Content-Type", "application/json")
				first := count == 1
				switch wire {
				case "responses":
					if r.Header.Get("Authorization") != "Bearer fixture-token" || r.URL.Path != "/v1/responses" {
						t.Error("Responses path or authentication")
					}
					if first {
						json.NewEncoder(w).Encode(map[string]any{"output": []any{map[string]any{"type": "function_call", "name": "get_app_status", "call_id": "c1", "arguments": "{}"}}})
					} else {
						input := body["input"].([]any)
						last := input[len(input)-1].(map[string]any)
						if last["type"] != "function_call_output" || last["call_id"] != "c1" {
							t.Error("Responses tool context lost")
						}
						json.NewEncoder(w).Encode(map[string]any{"output": []any{map[string]any{"type": "message", "content": []any{map[string]string{"type": "output_text", "text": "状态已核对"}}}}})
					}
				case "chat":
					if r.Header.Get("Authorization") != "Bearer fixture-token" || r.URL.Path != "/v1/chat/completions" {
						t.Error("Chat path or authentication")
					}
					message := map[string]any{"role": "assistant", "content": "状态已核对"}
					if first {
						message["content"] = nil
						message["tool_calls"] = []any{map[string]any{"id": "c1", "type": "function", "function": map[string]string{"name": "get_app_status", "arguments": "{}"}}}
					} else {
						rows := body["messages"].([]any)
						last := rows[len(rows)-1].(map[string]any)
						if last["role"] != "tool" || last["tool_call_id"] != "c1" {
							t.Error("Chat tool context lost")
						}
					}
					json.NewEncoder(w).Encode(map[string]any{"choices": []any{map[string]any{"message": message}}})
				case "anthropic":
					if r.Header.Get("x-api-key") != "fixture-token" || r.Header.Get("anthropic-version") == "" || r.URL.Path != "/v1/messages" {
						t.Error("Anthropic path or authentication")
					}
					parts := []any{map[string]any{"type": "text", "text": "状态已核对"}}
					if first {
						parts = []any{map[string]any{"type": "tool_use", "id": "c1", "name": "get_app_status", "input": map[string]any{}}}
					} else {
						rows := body["messages"].([]any)
						last := rows[len(rows)-1].(map[string]any)
						content := last["content"].([]any)
						if content[0].(map[string]any)["type"] != "tool_result" {
							t.Error("Anthropic tool context lost")
						}
					}
					json.NewEncoder(w).Encode(map[string]any{"content": parts})
				case "gemini":
					if r.Header.Get("x-goog-api-key") != "fixture-token" || r.URL.Path != "/v1/models/fixture-model:generateContent" {
						t.Error("Gemini path or authentication")
					}
					parts := []any{map[string]any{"text": "状态已核对"}}
					if first {
						parts = []any{map[string]any{"thoughtSignature": "fixture-signature", "functionCall": map[string]any{"name": "get_app_status", "args": map[string]any{}}}}
					} else {
						rows := body["contents"].([]any)
						last := rows[len(rows)-1].(map[string]any)
						content := last["parts"].([]any)
						call := content[0].(map[string]any)["functionResponse"].(map[string]any)
						if call["name"] != "get_app_status" {
							t.Error("Gemini function name lost")
						}
						prev := rows[len(rows)-2].(map[string]any)["parts"].([]any)[0].(map[string]any)
						if prev["thoughtSignature"] != "fixture-signature" {
							t.Error("Gemini reasoning signature lost")
						}
					}
					json.NewEncoder(w).Encode(map[string]any{"candidates": []any{map[string]any{"content": map[string]any{"role": "model", "parts": parts}, "finishReason": "STOP"}}})
				}
			}))
			defer server.Close()
			x := Args{Provider: "自定义", Endpoint: server.URL + "/v1", Protocol: wire, Model: "fixture-model", Instructions: "请查询状态", Input: []map[string]any{{"role": "user", "content": "现在什么状态"}}, Tools: []map[string]any{{"type": "function", "name": "get_app_status", "description": "Query state", "parameters": map[string]any{"type": "object", "properties": map[string]any{}, "required": []string{}, "additionalProperties": false}}}}
			first, e := agentTurn(context.Background(), x, "fixture-token")
			if e != nil {
				t.Fatal(e)
			}
			r := first.(AgentReply)
			if len(r.Calls) != 1 || r.Calls[0].Name != "get_app_status" {
				t.Fatalf("missing tool call")
			}
			x.Input = append(x.Input, r.Outputs...)
			x.Input = append(x.Input, map[string]any{"type": "function_call_output", "call_id": r.Calls[0].ID, "output": "{\"mode\":\"工作中\"}"})
			raw, _ := json.Marshal(x)
			json.Unmarshal(raw, &x)
			second, e := agentTurn(context.Background(), x, "fixture-token")
			if e != nil {
				t.Fatal(e)
			}
			if second.(AgentReply).Reply != "状态已核对" || count != 2 {
				t.Fatal("unexpected conversation continuation")
			}
		})
	}
}
func TestCustomEndpointAcceptsFullOperationURLs(t *testing.T) {
	for _, tail := range []string{"/chat/completions", "/responses", "/messages"} {
		base, wire, e := resolveEndpoint("自定义", "https://example.com/v1"+tail, "automatic")
		if e != nil || base != "https://example.com/v1" || wire == "" {
			t.Fatal("full endpoint normalization failed")
		}
	}
	if _, _, e := resolveEndpoint("自定义", "http://10.1.2.3/v1", "chat"); e == nil {
		t.Fatal("non-local HTTP accepted")
	}
}
func TestUnsupportedToolsFallbackIsRemembered(t *testing.T) {
	count := 0
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		count++
		var body map[string]any
		json.NewDecoder(r.Body).Decode(&body)
		if _, ok := body["tools"]; ok {
			w.WriteHeader(400)
			w.Write([]byte(`{"error":{"message":"tools are not supported"}}`))
			return
		}
		json.NewEncoder(w).Encode(map[string]any{"choices": []any{map[string]any{"message": map[string]string{"content": `{"reply":"可以继续","calls":[]}`}}}})
	}))
	defer server.Close()
	x := Args{Provider: "自定义", Endpoint: server.URL + "/v1", Protocol: "chat", Model: "fixture", Input: []map[string]any{{"role": "user", "content": "你好"}}, Tools: []map[string]any{{"type": "function", "name": "get_app_status", "parameters": map[string]any{}}}}
	for i := 0; i < 2; i++ {
		r, e := agentTurn(context.Background(), x, "fixture-token")
		if e != nil {
			t.Fatal(e)
		}
		if !strings.Contains(r.(AgentReply).Reply, "可以继续") {
			t.Fatal("fallback reply")
		}
	}
	if count != 3 {
		t.Fatalf("repeated unsupported capability probe: %d requests", count)
	}
}

func TestConnectionOptionsAndImportedDirectories(t *testing.T) {
	options := map[string]string{"auth": "api-key", "models": "catalog", "version": "2026-11-01"}
	x := Args{Options: options}
	headers := modelHeaders(x, "chat", "fixture-token")
	if headers["api-key"] != "fixture-token" || headers["Authorization"] != "" {
		t.Fatal("custom authentication was not respected")
	}
	directory, e := modelCatalogURL("https://example.com/v1", options)
	if e != nil || directory != "https://example.com/v1/catalog?api-version=2026-11-01" {
		t.Fatal("custom model catalog URL")
	}
	if _, e = modelCatalogURL("https://example.com/v1", map[string]string{"models": "https://another.example/models"}); e == nil {
		t.Fatal("credential-bearing catalog crossed hosts")
	}
	for _, raw := range []string{`["fixture-a","fixture-b"]`, `{"data":[{"id":"fixture-a"},{"id":"fixture-b"}]}`, `{"models":[{"name":"models/fixture-a"},{"model":"fixture-b"}]}`} {
		models, e := importedModels([]byte(raw))
		if e != nil || len(models) != 2 {
			t.Fatal("imported model directory", e)
		}
	}
	if _, e = importedModels([]byte(`{"api_key":"fixture-token","tasks":[]}`)); e == nil {
		t.Fatal("non-catalog configuration accepted")
	}
	if contentText([]any{map[string]any{"type": "text", "text": "正常"}, map[string]any{"type": "reasoning", "text": "private"}, map[string]any{"type": "output_text", "text": "答复"}}) != "正常答复" {
		t.Fatal("multimodal text conversion")
	}
}

func TestMalformedToolArgumentsRetryWithoutExecuting(t *testing.T){
 count:=0
 server:=httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter,r *http.Request){
  count++;arguments:="{}";if count==1{arguments="{"}
  json.NewEncoder(w).Encode(map[string]any{"choices":[]any{map[string]any{"message":map[string]any{"role":"assistant","content":nil,"tool_calls":[]any{map[string]any{"id":"c","type":"function","function":map[string]string{"name":"get_app_status","arguments":arguments}}}}}}})
 }));defer server.Close()
 x:=Args{Provider:"自定义",Endpoint:server.URL+"/v1",Protocol:"chat",Model:"fixture",Input:[]map[string]any{{"role":"user","content":"查询状态"}},Tools:[]map[string]any{{"type":"function","name":"get_app_status","parameters":map[string]any{}}}}
 value,e:=agentTurn(context.Background(),x,"fixture-token")
 if e!=nil||len(value.(AgentReply).Calls)!=1||count!=2{t.Fatal("invalid arguments were not repaired before dispatch")}
}
