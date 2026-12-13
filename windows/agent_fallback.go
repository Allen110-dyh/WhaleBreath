package main

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
)

func fallbackAgent(ctx context.Context, x Args, key string) (any, error) {
	schemas, _ := json.Marshal(x.Tools)
	history := []map[string]string{{"role": "system", "content": x.Instructions + "\n仅输出 JSON，需要工具时返回 {\"calls\":[{\"name\":\"工具名\",\"arguments\":{}}]}，结束时返回 {\"reply\":\"简短答复\"}。只使用已注册工具，读取本机结果后再声称成功。工具目录 " + string(schemas)}}
	for _, v := range x.Input {
		if v["type"] == "function_call_output" {
			history = append(history, map[string]string{"role": "user", "content": "本机工具返回：" + stringValue(v["output"])})
			continue
		}
		if role, ok := v["role"].(string); ok && (role == "user" || role == "assistant") {
			content := stringValue(v["content"])
			if content == "" {
				if calls, ok := v["tool_calls"]; ok {
					b, _ := json.Marshal(calls)
					content = string(b)
				}
			}
			if content != "" {
				history = append(history, map[string]string{"role": role, "content": content})
			}
		}
	}
	x.History = history
	raw, e := language(ctx, x, key, false)
	if e != nil {
		return nil, e
	}
	s, ok := raw.(string)
	if !ok {
		return nil, errors.New("未收到文字答复")
	}
	start, stop := strings.Index(s, "{"), strings.LastIndex(s, "}")
	var r AgentReply
	if start >= 0 && stop > start && json.Unmarshal([]byte(s[start:stop+1]), &r) == nil {
		if r.Reply != "" || len(r.Calls) > 0 {
			return r, nil
		}
		return nil, errors.New("模型没有提供可执行的操作")
	}
	return AgentReply{Reply: s}, nil
}
func stringValue(v any) string { s, _ := v.(string); return s }
