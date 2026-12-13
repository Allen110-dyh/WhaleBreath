package main

import (
	"bytes"
	"context"
	"encoding/json"
	"encoding/xml"
	"errors"
	"fmt"
	"html"
	"io"
	"net"
	"net/http"
	"net/url"
	"regexp"
	"sort"
	"strings"
	"time"
)

var endpoints = map[string]string{"OpenAI": "https://api.openai.com/v1", "DeepSeek": "https://api.deepseek.com", "Anthropic": "https://api.anthropic.com/v1", "Gemini": "https://generativelanguage.googleapis.com/v1beta/openai", "OpenRouter": "https://openrouter.ai/api/v1", "硅基流动": "https://api.siliconflow.cn/v1"}

func validLink(s string) bool {
	u, e := url.Parse(s)
	return e == nil && u.Scheme == "https" && u.User == nil && u.Hostname() != "" && !strings.ContainsAny(s, "\r\n\\")
}
func endpoint(p, custom string) (string, error) {
	if base, ok := endpoints[p]; ok {
		return base, nil
	}
	if p != "自定义" && p != "Ollama" {
		return "", errors.New("未选择支持的服务")
	}
	u, e := url.Parse(custom)
	if e == nil && u.User == nil && u.RawQuery == "" && u.Fragment == "" && (validLink(custom) || u.Scheme == "http" && (u.Hostname() == "localhost" || net.ParseIP(u.Hostname()).IsLoopback())) {
		return strings.TrimRight(custom, "/"), nil
	}
	return "", errors.New("模型地址需要 HTTPS 或本机回环地址")
}
func do(ctx context.Context, addr string, body []byte, headers map[string]string, local bool, limit int64) ([]byte, error) {
	method := "GET"
	if body != nil {
		method = "POST"
	}
	req, err := http.NewRequestWithContext(ctx, method, addr, bytes.NewReader(body))
	if err != nil {
		return nil, errors.New("地址无效")
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	req.Header.Set("User-Agent", "WhaleBreath/2.25 (desktop)")
	tr := &http.Transport{DisableKeepAlives: true}
	if !local {
		if !validLink(addr) {
			return nil, errors.New("只支持公开 HTTPS 地址")
		}
		tr.DialContext = func(ctx context.Context, network, ip string) (net.Conn, error) {
			host, port, e := net.SplitHostPort(ip)
			if e != nil {
				return nil, e
			}
			all, e := net.DefaultResolver.LookupIPAddr(ctx, host)
			if e != nil {
				return nil, e
			}
			for _, item := range all {
				v := item.IP
				if !v.IsGlobalUnicast() || v.IsPrivate() || v.IsLoopback() {
					continue
				}
				conn, e := (&net.Dialer{Timeout: 6 * time.Second}).DialContext(ctx, network, net.JoinHostPort(v.String(), port))
				if e == nil {
					return conn, nil
				}
			}
			return nil, errors.New("来源不可用")
		}
	}
	c := http.Client{Timeout: 60 * time.Second, Transport: tr, CheckRedirect: func(r *http.Request, via []*http.Request) error {
		if len(headers) > 0 || local || len(via) >= 3 || !validLink(r.URL.String()) {
			return http.ErrUseLastResponse
		}
		return nil
	}}
	var resp *http.Response
	var e error
	for attempt := 0; attempt < 3; attempt++ {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		attemptReq := req.Clone(ctx)
		if req.GetBody != nil {
			attemptReq.Body, e = req.GetBody()
			if e != nil {
				return nil, e
			}
		}
		resp, e = c.Do(attemptReq)
		if e == nil {
			break
		}
		if attempt < 2 {
			select {
			case <-ctx.Done():
				return nil, ctx.Err()
			case <-time.After(time.Duration(attempt+1) * 400 * time.Millisecond):
			}
		}
	}
	if e != nil {
		return nil, errors.New("连接失败，请检查网络、地址和服务状态")
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 128<<10))
		return nil, modelError(resp.StatusCode, body)
	}
	b, e := io.ReadAll(io.LimitReader(resp.Body, limit+1))
	if int64(len(b)) > limit {
		return nil, errors.New("结果过大")
	}
	return b, e
}
func language(ctx context.Context, x Args, key string, list bool) (any, error) {
	if list {
		return modelList(ctx, x, key)
	}
	baseOverride, wireOverride, epErr := resolveEndpoint(x.Provider, x.Endpoint, x.Protocol)
	if epErr != nil {
		return nil, epErr
	}
	if wireOverride == "gemini" {
		return geminiText(ctx, x, key)
	}
	if len(x.History) < 2 {
		return nil, errors.New("请提供对话内容")
	}
	if wireOverride == "responses" {
		x.Instructions = x.History[0]["content"]
		for _, m := range x.History[1:] {
			x.Input = append(x.Input, map[string]any{"role": m["role"], "content": m["content"]})
		}
		value, e := agentTurn(ctx, x, key)
		if e != nil {
			return nil, e
		}
		return value.(AgentReply).Reply, nil
	}

	base, e := baseOverride, error(nil)
	if e != nil {
		return nil, e
	}
	if key == "" && x.Provider != "Ollama" && x.Provider != "自定义" {
		return nil, errors.New("请先配置该服务的密钥")
	}
	h := modelHeaders(x, wireOverride, key)
	claude := wireOverride == "anthropic"
	path := "/models"
	var b []byte
	if !list {
		if x.Model == "" || len(x.History) < 2 {
			return nil, errors.New("请先选择对话模型")
		}
		path = "/chat/completions"
		payload := map[string]any{"model": x.Model, "messages": x.History}
		if claude {
			path = "/messages"
			payload["system"] = x.History[0]["content"]
			payload["max_tokens"] = 1800
			payload["messages"] = x.History[1:]
		}
		b, _ = json.Marshal(payload)
	}
	buf, e := do(ctx, modelURL(base, path, x.Options), b, h, strings.HasPrefix(base, "http://"), 4<<20)
	if e != nil {
		return nil, e
	}
	var res struct {
		Data    []struct{ ID string }
		Choices []struct{ Message struct{ Content string } }
		Content []struct{ Text string }
	}
	if json.Unmarshal(buf, &res) != nil {
		return nil, errors.New("服务返回格式无效")
	}
	if list {
		var items []string
		for _, m := range res.Data {
			if len(m.ID) > 0 && len(m.ID) < 220 && !strings.ContainsAny(m.ID, "\r\n\x00") && !regexp.MustCompile("embedding|whisper|speech-|image-|moderation").MatchString(m.ID) {
				items = append(items, m.ID)
			}
		}
		if len(items) == 0 {
			return nil, errors.New("没有可用模型")
		}
		sort.Strings(items)
		return items, nil
	}
	if len(res.Choices) > 0 && contentText(res.Choices[0].Message.Content) != "" {
		return contentText(res.Choices[0].Message.Content), nil
	}
	if len(res.Content) > 0 {
		return res.Content[0].Text, nil
	}
	return nil, errors.New("未收到文字回复")
}

type Article struct {
	Title  string `json:"title"`
	Text   string `json:"text"`
	Link   string `json:"url"`
	Source string `json:"source"`
	Time   string `json:"time"`
}

var tags = regexp.MustCompile("<[^>]+>")

func cleanText(s string, limit int) string {
	a := []rune(strings.Join(strings.Fields(tags.ReplaceAllString(html.UnescapeString(s), " ")), " "))
	return string(a[:min(len(a), limit)])
}

type FeedEntry struct{ Title, Link, Href, Description, Summary, Date, Published, Updated string }

func parseArticles(buf []byte, recent bool) ([]Article, error) {
	type item struct {
		Title       string `xml:"title"`
		Link        string `xml:"link"`
		Description string `xml:"description"`
		Summary     string `xml:"summary"`
		Date        string `xml:"pubDate"`
		Published   string `xml:"published"`
		Updated     string `xml:"updated"`
		ID          string `xml:"id"`
	}
	var doc struct {
		Items   []item `xml:"channel>item"`
		Entries []item `xml:"entry"`
	}
	if xml.Unmarshal(buf, &doc) != nil {
		return nil, errors.New("无法解析订阅源")
	}
	out := []Article{}
	for _, a := range append(doc.Items, doc.Entries...) {
		if a.Link == "" {
			a.Link = strings.Replace(a.ID, "http://arxiv.org/", "https://arxiv.org/", 1)
		}
		if a.Description == "" {
			a.Description = a.Summary
		}
		stamp := a.Date
		if stamp == "" {
			stamp = a.Published
		}
		if stamp == "" {
			stamp = a.Updated
		}
		var published time.Time
		for _, f := range []string{time.RFC1123Z, time.RFC1123, time.RFC3339, time.RFC822Z, time.RFC822, time.RFC850, "Mon, 2 Jan 2006 15:04:05 -0700"} {
			published, _ = time.Parse(f, stamp)
			if !published.IsZero() {
				break
			}
		}
		if recent && (published.IsZero() || time.Since(published) > 36*time.Hour || time.Until(published) > 5*time.Minute) {
			continue
		}
		u, _ := url.Parse(a.Link)
		if !validLink(a.Link) || a.Title == "" {
			continue
		}
		if !published.IsZero() {
			stamp = published.Local().Format(stampLayout)
		}
		out = append(out, Article{cleanText(a.Title, 200), cleanText(a.Description, 390), a.Link, u.Hostname(), stamp})
		if len(out) == 24 {
			break
		}
	}
	return out, nil
}
func getJSON(ctx context.Context, addr string, out any, local bool) error {
	b, e := do(ctx, addr, nil, nil, local, 5<<20)
	if e != nil {
		return e
	}
	return json.Unmarshal(b, out)
}
func query(op string, x Args, key string) (any, error) {
	return queryContext(context.Background(), op, x, key)
}
func queryContext(parent context.Context, op string, x Args, key string) (any, error) {
	ctx, cancel := context.WithTimeout(parent, 66*time.Second)
	defer cancel()
	q := url.QueryEscape(x.Query)
	switch op {
	case "agent":
		return agentTurn(ctx, x, key)
	case "models", "chat":
		return language(ctx, x, key, op == "models")
	case "weather":
		var a struct {
			Results []struct {
				Name                string
				Latitude, Longitude float64
			}
		}
		if e := getJSON(ctx, "https://geocoding-api.open-meteo.com/v1/search?count=1&language=zh&name="+q, &a, false); e != nil || len(a.Results) == 0 {
			return nil, errors.New("无法获取城市位置")
		}
		r := a.Results[0]
		var v struct {
			Current struct {
				T    float64 `json:"temperature_2m"`
				Rain float64 `json:"precipitation"`
				Code int     `json:"weather_code"`
			}
		}
		addr := fmt.Sprintf("https://api.open-meteo.com/v1/forecast?latitude=%f&longitude=%f&current=temperature_2m,precipitation,weather_code", r.Latitude, r.Longitude)
		if e := getJSON(ctx, addr, &v, false); e != nil {
			return nil, e
		}
		text := "晴"
		if v.Current.Code > 0 {
			text = "多云"
		}
		if v.Current.Code >= 45 {
			text = "阴或有雾"
		}
		if v.Current.Code >= 51 || v.Current.Rain > 0 {
			text = "有降水，记得带伞"
		}
		return fmt.Sprintf("%s %.0f°C · %s", r.Name, v.Current.T, text), nil
	case "watch":
		var buckets map[string]struct{ Type string }
		const host = "http://127.0.0.1:5600/api/0/buckets/"
		if getJSON(ctx, host, &buckets, true) != nil {
			return nil, errors.New("请先启动本机 ActivityWatch 服务")
		}
		for id, v := range buckets {
			if v.Type != "afkstatus" {
				continue
			}
			var rows []struct {
				Duration float64
				Data     struct{ Status string }
			}
			t := time.Now()
			start := time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, t.Location())
			if e := getJSON(ctx, host+url.PathEscape(id)+"/events?start="+url.QueryEscape(start.Format(time.RFC3339))+"&end="+url.QueryEscape(t.Format(time.RFC3339)), &rows, true); e != nil {
				return nil, e
			}
			seconds := 0.
			for _, row := range rows {
				if row.Data.Status == "not-afk" {
					seconds += row.Duration
				}
			}
			return int(seconds / 60), nil
		}
		return nil, errors.New("没有可读取的活跃记录")
	case "feed":
		b, e := do(ctx, x.URL, nil, nil, false, 4<<20)
		if e != nil {
			return nil, e
		}
		return parseArticles(b, true)
	case "reference":
		if !validLink(x.URL) {
			return nil, errors.New("需要公开 HTTPS 原文地址")
		}
		b, e := do(ctx, x.URL, nil, nil, false, 2<<20)
		if e != nil {
			return nil, e
		}
		raw := string(b)
		title := "原文"
		if m := regexp.MustCompile(`(?is)<title[^>]*>(.*?)</title>`).FindStringSubmatch(raw); len(m) > 1 {
			title = cleanText(m[1], 160)
		}
		raw = regexp.MustCompile(`(?is)<(script|style|nav|footer|aside)[^>]*>.*?</(?:script|style|nav|footer|aside)>`).ReplaceAllString(raw, " ")
		if m := regexp.MustCompile(`(?is)<(?:article|main)[^>]*>(.*?)</(?:article|main)>`).FindStringSubmatch(raw); len(m) > 1 {
			raw = m[1]
		}
		return Article{Title: title, Text: cleanText(raw, 6000), Link: x.URL, Source: "原文"}, nil
	case "research":
		rows := []Article{}
		switch x.Kind {
		case "Crossref":
			var res struct {
				Message struct {
					Items []struct {
						Title          []string
						DOI, Publisher string
					}
				}
			}
			if e := getJSON(ctx, "https://api.crossref.org/works?rows=12&query="+q, &res, false); e != nil {
				return nil, e
			}
			for _, r := range res.Message.Items {
				if len(r.Title) > 0 && r.DOI != "" {
					rows = append(rows, Article{r.Title[0], r.DOI, "https://doi.org/" + r.DOI, r.Publisher, ""})
				}
			}
		case "GitHub":
			var res struct {
				Items []struct {
					Name, Description string
					URL               string `json:"html_url"`
				}
			}
			if e := getJSON(ctx, "https://api.github.com/search/repositories?per_page=12&q="+q, &res, false); e != nil {
				return nil, e
			}
			for _, r := range res.Items {
				rows = append(rows, Article{r.Name, r.Description, r.URL, "GitHub", ""})
			}
		case "Zotero":
			var res []struct {
				Data struct{ Title, URL, Date, DOI string }
			}
			if e := getJSON(ctx, "http://127.0.0.1:23119/api/users/0/items/top?limit=15&q="+q, &res, true); e != nil {
				return nil, errors.New("请在 Zotero 开启本机 API")
			}
			for _, r := range res {
				rows = append(rows, Article{r.Data.Title, r.Data.DOI, r.Data.URL, "Zotero", r.Data.Date})
			}
		default:
			addr := "https://news.google.com/rss/search?hl=zh-CN&gl=CN&ceid=CN:zh-Hans&q=" + q
			if x.Kind == "arXiv" {
				addr = "https://export.arxiv.org/api/query?max_results=12&search_query=all:" + q
			}
			if x.Kind == "RSS" {
				addr = x.Query
			}
			b, e := do(ctx, addr, nil, nil, false, 4<<20)
			if e != nil {
				return nil, e
			}
			return parseArticles(b, false)
		}
		return rows, nil
	}
	return nil, errors.New("无法执行请求")
}
