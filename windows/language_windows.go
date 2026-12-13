package main

import (
	"encoding/json"
	"html"
	"strings"
	"sync"
)

var englishLabels map[string]string
var englishOnce sync.Once

func labels() map[string]string {
	englishOnce.Do(func() { b, _ := content.ReadFile("desktop/language.json"); _ = json.Unmarshal(b, &englishLabels) })
	return englishLabels
}
func uiText(text string) string {
	if prefs.Language != "en" {
		return text
	}
	if value, ok := labels()[text]; ok {
		return value
	}
	return text
}
func uiMarkup(text string) string {
	if prefs.Language != "en" {
		return text
	}
	for source, target := range labels() {
		text = strings.ReplaceAll(text, ">"+source+"<", ">"+html.EscapeString(target)+"<")
	}
	return text
}
