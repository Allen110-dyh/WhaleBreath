package main

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"sync"
)

type AgentCall struct {
	Name      string         `json:"name"`
	Arguments map[string]any `json:"arguments"`
	ID        string         `json:"id,omitempty"`
}
type AgentReply struct {
	Reply      string              `json:"reply"`
	Calls      []AgentCall         `json:"calls"`
	Outputs    []map[string]any    `json:"outputs,omitempty"`
	References []map[string]string `json:"references,omitempty"`
}

var discoveredProtocols sync.Map

func agentTurn(ctx context.Context, x Args, key string) (any, error) {
	automatic := x.Protocol == "" || x.Protocol == "automatic"
	options, _ := json.Marshal(x.Options)
	token := x.Provider + "|" + x.Endpoint + "|" + x.Model + "|" + string(options)
	if automatic {
		if cached, ok := discoveredProtocols.Load(token); ok {
			x.Protocol = cached.(string)
		}
	}
	value, e := agentRequest(ctx, x, key)
	if h, ok := e.(*ModelHTTPError); ok && automatic && h.SuggestedProtocol != "" && h.SuggestedProtocol != x.Protocol {
		x.Protocol = h.SuggestedProtocol
		value, e = agentRequest(ctx, x, key)
		if e == nil {
			discoveredProtocols.Store(token, x.Protocol)
		}
	}
	if _, bad := e.(*ToolArgumentsError); bad {
		x.Instructions += "\n上一次工具参数不是完整有效的 JSON。请重新生成完整工具调用，所有字符串正确转义。此前尚未执行本次工具。"
		return agentRequest(ctx, x, key)
	}
	return value, e
}
func agentRequest(ctx context.Context, x Args, key string) (any, error) {
	if x.Model == "" || len(x.Input) == 0 || len(x.Tools) > 32 {
		return nil, errors.New("请先选择模型，再描述需要处理的事项")
	}
	base, wire, e := resolveEndpoint(x.Provider, x.Endpoint, x.Protocol)
	if e != nil {
		return nil, e
	}
	if wire == "gemini" {
		return geminiAgent(ctx, x, key)
	}
	if wire != "responses" {
		return compatibleAgent(ctx, x, key)
	}

	if key == "" && x.Provider != "自定义" && x.Provider != "Ollama" {
		return nil, errors.New("请先保存 OpenAI 密钥")
	}
	payload := map[string]any{"model": x.Model, "instructions": x.Instructions, "input": x.Input, "tools": x.Tools, "store": false, "parallel_tool_calls": false}
	raw, _ := json.Marshal(payload)
	b, e := do(ctx, modelURL(base, "responses", x.Options), raw, modelHeaders(x, "responses", key), strings.HasPrefix(base, "http://"), 8<<20)
	if e != nil {
		return nil, e
	}
	var response struct {
		Output []map[string]any
		Status string
	}
	if json.Unmarshal(b, &response) != nil {
		return nil, errors.New("模型返回格式无效")
	}
	r := AgentReply{Outputs: response.Output}
	for _, o := range response.Output {
		if o["type"] == "function_call" {
			name, _ := o["name"].(string)
			args, _ := o["arguments"].(string)
			id, _ := o["call_id"].(string)
			var values map[string]any
			if json.Unmarshal([]byte(args), &values) != nil {
				return nil, errors.New("工具参数无效，未执行")
			}
			r.Calls = append(r.Calls, AgentCall{Name: name, Arguments: values, ID: id})
		}
		if content, ok := o["content"].([]any); ok {
			for _, part := range content {
				item, ok := part.(map[string]any)
				if !ok {
					continue
				}
				if item["type"] == "output_text" {
					if s, ok := item["text"].(string); ok {
						if r.Reply != "" {
							r.Reply += "\n"
						}
						r.Reply += s
					}
				}
			}
		}
	}
	if len(r.Calls) == 0 && r.Reply == "" {
		return nil, errors.New("没有收到完整答复，可以稍后继续")
	}
	return r, nil
}
