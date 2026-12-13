package main

import (
	"strings"
)

func contentText(value any) string {
	if s, ok := value.(string); ok {
		return s
	}
	var out []string
	if parts, ok := value.([]any); ok {
		for _, raw := range parts {
			if p, ok := raw.(map[string]any); ok {
				kind, _ := p["type"].(string)
				if kind == "" || kind == "text" || kind == "output_text" {
					if s, ok := p["text"].(string); ok {
						out = append(out, s)
					}
				}
			}
		}
	}
	return strings.Join(out, "")
}
