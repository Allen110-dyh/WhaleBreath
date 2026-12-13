package main

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"sync"
)

func agentMessages(input []map[string]any) []map[string]any {
	var rows []map[string]any
	for _, v := range input {
		if v["type"] == "function_call_output" {
			rows = append(rows, map[string]any{"role": "tool", "tool_call_id": v["call_id"], "content": v["output"]})
		} else if v["role"] == "user" || v["role"] == "assistant" || v["role"] == "tool" {
			rows = append(rows, v)
		}
	}
	return rows
}

var noNativeTools sync.Map

func compatibleAgent(ctx context.Context, x Args, key string) (any, error) {
	base, wire, e := resolveEndpoint(x.Provider, x.Endpoint, x.Protocol)
	if e != nil {
		return nil, e
	}
	if key == "" && x.Provider != "Ollama" && x.Provider != "自定义" {
		return nil, errors.New("请先保存该服务的密钥")
	}
	capability := base + "|" + wire + "|" + x.Model
	if _, disabled := noNativeTools.Load(capability); disabled {
		return fallbackAgent(ctx, x, key)
	}
	messages := agentMessages(x.Input)
	headers := modelHeaders(x, wire, key)
	var tools []map[string]any
	for _, tool := range x.Tools {
		if tool["type"] != "function" {
			continue
		}
		tools = append(tools, map[string]any{"type": "function", "function": map[string]any{"name": tool["name"], "description": tool["description"], "parameters": tool["parameters"]}})
	}
	payload := map[string]any{"model": x.Model, "messages": append([]map[string]any{{"role": "system", "content": x.Instructions}}, messages...), "tools": tools, "tool_choice": "auto"}
	address := modelURL(base, "chat/completions", x.Options)
	if wire == "anthropic" {
		address = modelURL(base, "messages", x.Options)
		var anthropicTools []map[string]any
		for _, tool := range x.Tools {
			anthropicTools = append(anthropicTools, map[string]any{"name": tool["name"], "description": tool["description"], "input_schema": tool["parameters"]})
		}
		var rows []map[string]any
		for _, m := range messages {
			role, _ := m["role"].(string)
			var parts []map[string]any
			if role == "tool" {
				role = "user"
				parts = append(parts, map[string]any{"type": "tool_result", "tool_use_id": m["tool_call_id"], "content": m["content"]})
			} else {
				if text, ok := m["content"].(string); ok && text != "" {
					parts = append(parts, map[string]any{"type": "text", "text": text})
				}
				if calls, ok := m["tool_calls"].([]any); ok {
					for _, raw := range calls {
						call, ok := raw.(map[string]any)
						if !ok {
							continue
						}
						f, _ := call["function"].(map[string]any)
						arg, _ := f["arguments"].(string)
						var values map[string]any
						json.Unmarshal([]byte(arg), &values)
						parts = append(parts, map[string]any{"type": "tool_use", "id": call["id"], "name": f["name"], "input": values})
					}
				}
			}
			if len(parts) > 0 {
				rows = append(rows, map[string]any{"role": role, "content": parts})
			}
		}
		payload = map[string]any{"model": x.Model, "system": x.Instructions, "max_tokens": 4096, "tools": anthropicTools, "messages": rows}
	}
	raw, e := json.Marshal(payload)
	if e != nil {
		return nil, e
	}
	data, e := do(ctx, address, raw, headers, strings.HasPrefix(base, "http://"), 8<<20)
	if e != nil {
		if h, ok := e.(*ModelHTTPError); ok && h.UnsupportedTools {
			noNativeTools.Store(capability, true)
			return fallbackAgent(ctx, x, key)
		}
		return nil, e
	}
	var res map[string]any
	if json.Unmarshal(data, &res) != nil {
		return nil, errors.New("模型返回格式无效")
	}
	result := AgentReply{}
	if wire == "anthropic" {
		var calls []map[string]any
		if blocks, ok := res["content"].([]any); ok {
			for _, raw := range blocks {
				v, ok := raw.(map[string]any)
				if !ok {
					continue
				}
				if v["type"] == "text" {
					text, _ := v["text"].(string)
					result.Reply += text
				}
				if v["type"] == "tool_use" {
					name, _ := v["name"].(string)
					id, _ := v["id"].(string)
					args, _ := v["input"].(map[string]any)
					result.Calls = append(result.Calls, AgentCall{Name: name, ID: id, Arguments: args})
					b, _ := json.Marshal(args)
					calls = append(calls, map[string]any{"id": id, "type": "function", "function": map[string]any{"name": name, "arguments": string(b)}})
				}
			}
		}
		result.Outputs = []map[string]any{{"role": "assistant", "content": result.Reply, "tool_calls": calls}}
	} else {
		choices, _ := res["choices"].([]any)
		if len(choices) == 0 {
			return nil, errors.New("模型没有返回完整结果")
		}
		first, _ := choices[0].(map[string]any)
		message, _ := first["message"].(map[string]any)
		if message == nil {
			return nil, errors.New("模型没有返回可读取的消息")
		}
		result.Outputs = []map[string]any{message}
		result.Reply = contentText(message["content"])
		if list, ok := message["tool_calls"].([]any); ok {
			for _, raw := range list {
				call, ok := raw.(map[string]any)
				if !ok {
					continue
				}
				name := ""
				args := ""
				id, _ := call["id"].(string)
				if f, ok := call["function"].(map[string]any); ok {
					name, _ = f["name"].(string)
					args, _ = f["arguments"].(string)
				}
				var values map[string]any
				if f, ok := call["function"].(map[string]any); ok {
					if typed, ok := f["arguments"].(map[string]any); ok {
						raw, _ := json.Marshal(typed)
						args = string(raw)
					}
				}
				if json.Unmarshal([]byte(args), &values) != nil {
					return nil, errors.New("工具参数未完整返回，尚未执行")
				}
				result.Calls = append(result.Calls, AgentCall{Name: name, Arguments: values, ID: id})
			}
		}
	}
	if len(result.Calls) == 0 && strings.TrimSpace(result.Reply) == "" {
		return nil, errors.New("模型未返回操作或答复，请重试")
	}
	return result, nil
}
