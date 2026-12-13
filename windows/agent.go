package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"sort"
	"strings"
	"time"
)

var endpoints = map[string]string{"OpenAI": "https://api.openai.com/v1", "DeepSeek": "https://api.deepseek.com"}

func request(ctx context.Context, p, key, route string, body any, output any) error {
	base := endpoints[p]
	if base == "" || strings.TrimSpace(key) == "" {
		return errors.New("请先选择服务并提供自己的密钥")
	}
	var buf bytes.Buffer
	method := "GET"
	if body != nil {
		method = "POST"
		if err := json.NewEncoder(&buf).Encode(body); err != nil {
			return err
		}
	}
	req, err := http.NewRequestWithContext(ctx, method, base+route, &buf)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+strings.TrimSpace(key))
	req.Header.Set("Content-Type", "application/json")
	c := http.Client{Timeout: 40 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, err := c.Do(req)
	if err != nil {
		return errors.New("连接失败，请检查网络和服务状态")
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return fmt.Errorf("服务返回 %d，请检查账户、密钥或模型支持", resp.StatusCode)
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 2<<20)).Decode(output)
}
func models(ctx context.Context, p, key string) ([]string, error) {
	var out struct{ Data []struct{ ID string } }
	if err := request(ctx, p, key, "/models", nil, &out); err != nil {
		return nil, err
	}
	var names []string
	for _, r := range out.Data {
		if r.ID != "" && !strings.ContainsAny(r.ID, "\r\n\x00") {
			names = append(names, r.ID)
		}
	}
	if len(names) == 0 {
		return nil, errors.New("这个账户没有可选模型")
	}
	sort.Strings(names)
	return names, nil
}

type Suggestion struct {
	Kind, Title, When string
	Daily             bool
}
type Reply struct {
	Answer string
	Items  []Suggestion
}

func (r Reply) apply(s *State, now time.Time) error {
	if len(r.Items) == 0 || len(r.Items) > 12 {
		return errors.New("一次可添加 1 至 12 项")
	}
	copyState := *s
	copyState.Entries = append([]Entry(nil), s.Entries...)
	for _, x := range r.Items {
		if strings.ContainsAny(x.Title, "\n\r\x00") {
			return errors.New("请重试，结果中含有无效字符")
		}
		if err := copyState.add(x.Kind, x.Title, x.When, x.Daily, now); err != nil {
			return err
		}
	}
	*s = copyState
	return nil
}
func plan(ctx context.Context, p, model, key, text string, now time.Time) (Reply, error) {
	prompt := "当地时间 " + now.Format(stampLayout) + "。你是桌面规划助手。只返回一个 JSON 对象，answer 为简短中文回复，items 为数组。只有明确要求新建事项才提供 items，最多 12 条，不声称已执行。每项只有 kind（待办、目标、倒数日三选一）、title、when 和 daily。普通待办时间是 YYYY-MM-DD HH:MM 或空字符串。每天重复的待办 daily 为 true，时间只写 HH:MM。目标写 YYYY-MM-DD 或留空，倒数日必须写 YYYY-MM-DD。目标与倒数日不能重复。无日期不要猜测。"
	body := map[string]any{"model": model, "messages": []map[string]string{{"role": "system", "content": prompt}, {"role": "user", "content": text}}}
	var out struct {
		Choices []struct{ Message struct{ Content string } }
	}
	var r Reply
	if e := request(ctx, p, key, "/chat/completions", body, &out); e != nil {
		return r, e
	}
	if len(out.Choices) == 0 {
		return r, errors.New("未收到回复")
	}
	raw := strings.TrimSpace(out.Choices[0].Message.Content)
	start, end := strings.Index(raw, "{"), strings.LastIndex(raw, "}")
	if start < 0 || end <= start || json.Unmarshal([]byte(raw[start:end+1]), &r) != nil {
		return Reply{Answer: raw}, nil
	}
	if len(r.Items) > 12 {
		return Reply{}, errors.New("事项过多，请拆分请求")
	}
	return r, nil
}
