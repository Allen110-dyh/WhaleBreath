package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/url"
	"sort"
	"strings"
)

func resolveEndpoint(provider, custom, protocol string) (string, string, error) {
	base, e := endpoint(provider, custom)
	if e != nil {
		return "", "", e
	}
	wire := "chat"
	if provider == "OpenAI" {
		wire = "responses"
	}
	if provider == "Anthropic" {
		wire = "anthropic"
	}
	if provider == "Gemini" {
		wire = "gemini"
		base = "https://generativelanguage.googleapis.com/v1beta"
	}
	for _, v := range []struct{ suffix, wire string }{{"/chat/completions", "chat"}, {"/responses", "responses"}, {"/messages", "anthropic"}, {"/models", ""}} {
		if strings.HasSuffix(strings.TrimRight(base, "/"), v.suffix) {
			base = strings.TrimSuffix(strings.TrimRight(base, "/"), v.suffix)
			if v.wire != "" {
				wire = v.wire
			}
			break
		}
	}
	if protocol != "" && protocol != "automatic" {
		if protocol != "chat" && protocol != "responses" && protocol != "anthropic" && protocol != "gemini" {
			return "", "", errors.New("接口协议无效")
		}
		wire = protocol
	}
	u, e := url.Parse(base)
	if e != nil {
		return "", "", errors.New("接口地址无效")
	}
	if provider == "自定义" && u.Path == "" {
		if wire == "gemini" {
			u.Path = "/v1beta"
		} else {
			u.Path = "/v1"
		}
		base = u.String()
	}
	if provider == "Gemini" && wire == "chat" {
		base = "https://generativelanguage.googleapis.com/v1beta/openai"
	}
	return strings.TrimRight(base, "/"), wire, nil
}
func protocolHeaders(wire, key string) map[string]string {
	h := map[string]string{"Content-Type": "application/json"}
	switch wire {
	case "anthropic":
		h["anthropic-version"] = "2023-06-01"
		if key != "" {
			h["x-api-key"] = key
		}
	case "gemini":
		if key != "" {
			h["x-goog-api-key"] = key
		}
	default:
		if key != "" {
			h["Authorization"] = strings.Join([]string{"Bearer", key}, " ")
		}
	}
	return h
}
func modelList(ctx context.Context, x Args, key string) ([]string, error) {
	base, wire, e := resolveEndpoint(x.Provider, x.Endpoint, x.Protocol)
	if e != nil {
		return nil, e
	}
	catalog, e := modelCatalogURL(base, x.Options)
	if e != nil {
		return nil, e
	}
	endpoint := catalog
	seen := map[string]bool{}
	visited := map[string]bool{}
	for page := 0; page < 10; page++ {
		b, e := do(ctx, endpoint, nil, modelHeaders(x, wire, key), strings.HasPrefix(base, "http://"), 12<<20)
		if e != nil {
			return nil, e
		}
		var result struct {
			Data   []struct{ ID string }
			Models []struct {
				Name                       string
				SupportedGenerationMethods []string
			}
			NextPageToken string
			HasMore       bool   `json:"has_more"`
			LastID        string `json:"last_id"`
		}
		if json.Unmarshal(b, &result) != nil {
			return nil, errors.New("模型目录格式无效")
		}
		for _, m := range result.Data {
			if usableModelID(m.ID) {
				seen[m.ID] = true
			}
		}
		if wire == "gemini" {
			for _, m := range result.Models {
				valid := false
				for _, method := range m.SupportedGenerationMethods {
					valid = valid || method == "generateContent"
				}
				if valid {
					seen[strings.TrimPrefix(m.Name, "models/")] = true
				}
			}
		}
		next := ""
		if result.NextPageToken != "" {
			next = "pageToken=" + url.QueryEscape(result.NextPageToken)
		} else if result.HasMore && result.LastID != "" {
			name := "after"
			if wire == "anthropic" {
				name = "after_id"
			}
			next = name + "=" + url.QueryEscape(result.LastID)
		}
		if next == "" {
			break
		}
		if visited[next] {
			return nil, errors.New("模型目录分页异常，请重试")
		}
		visited[next] = true
		c, _ := url.Parse(catalog)
		query, _ := url.ParseQuery(next)
		params := c.Query()
		for k, list := range query {
			for _, v := range list {
				params.Set(k, v)
			}
		}
		c.RawQuery = params.Encode()
		endpoint = c.String()
	}
	list := make([]string, 0, len(seen))
	for id := range seen {
		list = append(list, id)
	}
	if len(list) == 0 {
		return nil, errors.New("目录已连接，未发现可用的对话模型")
	}
	sort.Strings(list)
	return list, nil
}
func usableModelID(s string) bool {
	if len(s) == 0 || len(s) > 255 || strings.ContainsAny(s, "\r\n\x00") {
		return false
	}
	s = strings.ToLower(s)
	for _, n := range []string{"embedding", "whisper", "speech-", "image-", "moderation", "rerank"} {
		if strings.Contains(s, n) {
			return false
		}
	}
	return true
}

func modelHeaders(x Args, wire, key string) map[string]string {
	h := protocolHeaders(wire, key)
	mode := x.Options["auth"]
	if mode == "" || mode == "automatic" {
		return h
	}
	for _, name := range []string{"Authorization", "x-api-key", "x-goog-api-key", "api-key"} {
		delete(h, name)
	}
	if mode == "bearer" && key != "" {
		h["Authorization"] = strings.Join([]string{"Bearer", key}, " ")
	}
	if (mode == "api-key" || mode == "x-api-key" || mode == "x-goog-api-key") && key != "" {
		h[mode] = key
	}
	return h
}
func modelURL(base, operation string, options map[string]string) string {
	u, e := url.Parse(strings.TrimRight(base, "/") + "/" + strings.TrimLeft(operation, "/"))
	if e != nil {
		return ""
	}
	if version := options["version"]; version != "" {
		q := u.Query()
		q.Set("api-version", version)
		u.RawQuery = q.Encode()
	}
	return u.String()
}
func modelCatalogURL(base string, options map[string]string) (string, error) {
	raw := options["models"]
	if raw == "" {
		raw = "models"
	}
	u, e := url.Parse(raw)
	if e != nil {
		return "", errors.New("模型目录地址无效")
	}
	b, _ := url.Parse(base)
	if !u.IsAbs() {
		u, e = url.Parse(strings.TrimRight(base, "/") + "/" + strings.TrimLeft(raw, "/"))
		if e != nil {
			return "", e
		}
	}
	if u.Scheme != b.Scheme || u.Host != b.Host || u.User != nil || u.RawQuery != "" || u.Fragment != "" {
		return "", errors.New("模型目录需属于同一个服务地址")
	}
	if version := options["version"]; version != "" {
		if len(version) > 64 || strings.ContainsAny(version, " &?#\r\n") {
			return "", errors.New("API 版本参数格式无效")
		}
		q := u.Query()
		q.Set("api-version", version)
		u.RawQuery = q.Encode()
	}
	return u.String(), nil
}
func importedModels(b []byte) ([]string, error) {
	if len(b) > 12<<20 {
		return nil, errors.New("模型目录文件过大")
	}
	var raw any
	if json.Unmarshal(b, &raw) != nil {
		return nil, errors.New("模型目录需要 JSON 格式")
	}
	rows, ok := raw.([]any)
	if !ok {
		if value, ok := raw.(map[string]any); ok {
			for _, name := range []string{"data", "models", "model_list"} {
				if v, ok := value[name].([]any); ok {
					rows = v
					break
				}
			}
		}
	}
	names := map[string]bool{}
	for _, row := range rows {
		id, _ := row.(string)
		if value, ok := row.(map[string]any); ok {
			for _, name := range []string{"id", "model", "name"} {
				if v, ok := value[name].(string); ok && v != "" {
					id = v
					break
				}
			}
		}
		id = strings.TrimPrefix(id, "models/")
		if usableModelID(id) && !strings.HasPrefix(id, "sk-") && !strings.Contains(id, "Bearer") && !strings.ContainsAny(id, " \r\n") {
			names[id] = true
		}
	}
	out := []string{}
	for name := range names {
		out = append(out, name)
	}
	sort.Strings(out)
	if len(out) == 0 {
		return nil, errors.New("文件里没有可选择的模型目录")
	}
	return out, nil
}
