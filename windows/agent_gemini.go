package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

func geminiSchema(schema any) any {
	switch v := schema.(type) {
	case map[string]any:
		result := map[string]any{}
		for k, value := range v {
			if k == "additionalProperties" || k == "strict" {
				continue
			}
			if k == "type" {
				if list, ok := value.([]any); ok {
					for _, t := range list {
						if t == "null" {
							result["nullable"] = true
						} else {
							result["type"] = t
						}
					}
					continue
				}
			}
			if k == "enum" {
				if list, ok := value.([]any); ok {
					var choices []any
					for _, x := range list {
						if x != nil {
							choices = append(choices, x)
						}
					}
					result[k] = choices
					continue
				}
			}
			result[k] = geminiSchema(value)
		}
		return result
	case []any:
		result := make([]any, len(v))
		for i, x := range v {
			result[i] = geminiSchema(x)
		}
		return result
	default:
		return schema
	}
}
func geminiAgent(ctx context.Context, x Args, key string) (any, error) {
	base, _, e := resolveEndpoint(x.Provider, x.Endpoint, x.Protocol)
	if e != nil {
		return nil, e
	}
	if !usableModelID(x.Model) {
		return nil, errors.New("请从目录选择 Gemini 模型")
	}
	var contents []map[string]any
	names := map[string]string{}
	for _, m := range x.Input {
		if m["type"] == "gemini_content" {
			if rows, ok := m["calls"].([]any); ok {
				for _, r := range rows {
					if c, ok := r.(map[string]any); ok {
						id, _ := c["id"].(string)
						name, _ := c["name"].(string)
						names[id] = name
					}
				}
			}
			if content, ok := m["content"].(map[string]any); ok {
				contents = append(contents, content)
			}
		} else if m["type"] == "function_call_output" {
			id, _ := m["call_id"].(string)
			raw, _ := m["output"].(string)
			var value any
			if json.Unmarshal([]byte(raw), &value) != nil {
				value = map[string]any{"result": raw}
			}
			contents = append(contents, map[string]any{"role": "user", "parts": []any{map[string]any{"functionResponse": map[string]any{"name": names[id], "response": value}}}})
		} else if role, ok := m["role"].(string); ok {
			if role == "assistant" {
				role = "model"
			}
			text, _ := m["content"].(string)
			if text != "" {
				contents = append(contents, map[string]any{"role": role, "parts": []any{map[string]string{"text": text}}})
			}
		}
	}
	body := map[string]any{"contents": contents, "systemInstruction": map[string]any{"parts": []any{map[string]string{"text": x.Instructions}}}}
	var functions []map[string]any
	for _, tool := range x.Tools {
		if tool["type"] == "function" {
			functions = append(functions, map[string]any{"name": tool["name"], "description": tool["description"], "parameters": geminiSchema(tool["parameters"])})
		}
	}
	if len(functions) > 0 {
		body["tools"] = []any{map[string]any{"functionDeclarations": functions}}
	}
	raw, _ := json.Marshal(body)
	b, e := do(ctx, modelURL(base, "models/"+strings.TrimPrefix(x.Model, "models/")+":generateContent", x.Options), raw, modelHeaders(x, "gemini", key), strings.HasPrefix(base, "http://"), 8<<20)
	if e != nil {
		return nil, e
	}
	var response struct {
		Candidates []struct {
			Content      map[string]any
			FinishReason string
		}
	}
	if json.Unmarshal(b, &response) != nil || len(response.Candidates) == 0 {
		return nil, errors.New("Gemini 没有返回可读取的结果")
	}
	content := response.Candidates[0].Content
	out := AgentReply{}
	var calls []map[string]string
	parts, _ := content["parts"].([]any)
	for i, raw := range parts {
		part, ok := raw.(map[string]any)
		if !ok {
			continue
		}
		if part["thought"] != true {
			if s, ok := part["text"].(string); ok {
				out.Reply += s
			}
		}
		if call, ok := part["functionCall"].(map[string]any); ok {
			name, _ := call["name"].(string)
			values, _ := call["args"].(map[string]any)
			id := fmt.Sprintf("g_%d_%d", time.Now().UnixNano(), i)
			out.Calls = append(out.Calls, AgentCall{Name: name, Arguments: values, ID: id})
			calls = append(calls, map[string]string{"id": id, "name": name})
		}
	}
	out.Outputs = []map[string]any{{"type": "gemini_content", "content": content, "calls": calls}}
	if out.Reply == "" && len(out.Calls) == 0 {
		return nil, errors.New("Gemini 未返回操作或完整答复")
	}
	return out, nil
}
func geminiText(ctx context.Context, x Args, key string) (any, error) {
	if len(x.History) < 2 {
		return nil, errors.New("请提供对话内容")
	}
	x.Instructions = x.History[0]["content"]
	for _, m := range x.History[1:] {
		x.Input = append(x.Input, map[string]any{"role": m["role"], "content": m["content"]})
	}
	value, e := geminiAgent(ctx, x, key)
	if e != nil {
		return nil, e
	}
	return value.(AgentReply).Reply, nil
}
