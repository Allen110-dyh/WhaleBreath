package main

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/url"
	"strings"
)

var voiceNames = []string{"shimmer", "nova", "coral", "onyx", "ash", "echo"}
var voiceInstructions = []string{"轻柔、清楚的成年女声。", "清亮、平和的成年女声。", "舒缓、平稳的成年女声。", "沉稳、清晰的成年男声。", "自然、放松的成年男声。", "温和、清楚的成年男声。"}

func speechRequest(p Settings, text string, index int) (string, map[string]any, map[string]string, error) {
	if index < 0 || index >= 6 {
		return "", nil, nil, errors.New("请重新选择音色")
	}
	endpoints := map[string][2]string{
		"openai":  {"https://api.openai.com/v1/audio/speech", "gpt-4o-mini-tts"},
		"silicon": {"https://api.siliconflow.cn/v1/audio/speech", "FunAudioLLM/CosyVoice2-0.5B"},
		"fish":    {"https://api.fish.audio/v1/tts", "s1"},
		"minimax": {"https://api.minimax.io/v1/t2a_v2", "speech-2.6-hd"},
	}
	config := endpoints[p.SpeechProvider]
	address, model := config[0], config[1]
	local := p.Engine == "本机 Qwen"
	if p.SpeechProvider == "compatible" || local {
		address = p.SpeechEndpoint
	}
	u, e := url.Parse(address)
	if e != nil || u.User != nil || u.Host == "" || !(validLink(address) || local && u.Scheme == "http" && (u.Hostname() == "localhost" || u.Hostname() == "127.0.0.1")) {
		return "", nil, nil, errors.New("请输入语音服务的 HTTPS 地址或本机 Qwen 地址")
	}
	if p.SpeechModel != "" {
		model = p.SpeechModel
	}
	voice := p.CustomVoice
	if voice == "" {
		voice = voiceNames[index]
	}
	headers := map[string]string{"Content-Type": "application/json"}
	body := map[string]any{"model": model, "input": text, "voice": voice, "response_format": "wav", "speed": p.Speed}
	switch p.SpeechProvider {
	case "openai":
		if model != "tts-1" && model != "tts-1-hd" && model != "gpt-4o-mini-tts" {
			model = "gpt-4o-mini-tts"
			body["model"] = model
		}
		if model == "gpt-4o-mini-tts" {
			body["instructions"] = voiceInstructions[index] + "用标准普通话平静地读出原文，像平时和一位同事说话。全程保持同一声线、正常音高和音量，按意思短暂停顿，句尾自然落下。"
		}
	case "fish":
		body = map[string]any{"text": text, "format": "wav"}
		headers["model"] = model
		if p.CustomVoice != "" {
			body["reference_id"] = p.CustomVoice
		}
	case "minimax":
		if p.CustomVoice == "" {
			voice = "female-shaonv"
			if index >= 3 {
				voice = "male-qn-qingse"
			}
		}
		body = map[string]any{"model": model, "text": text, "stream": false, "audio_setting": map[string]any{"format": "wav"}, "voice_setting": map[string]any{"voice_id": voice, "speed": p.Speed}}
	case "silicon":
		if p.CustomVoice == "" {
			voice = model + ":anna"
			if index >= 3 {
				voice = model + ":alex"
			}
			body["voice"] = voice
		}
	default:
		body["speed"] = p.Speed
	}
	return address, body, headers, nil
}
func naturalSpeech(ctx context.Context, p Settings, text string, index int, key string) ([]byte, error) {
	address, body, headers, e := speechRequest(p, text, index)
	if e != nil {
		return nil, e
	}
	if key == "" && p.Engine != "本机 Qwen" {
		return nil, errors.New("请为所选语音服务配置密钥")
	}
	if key != "" {
		headers["Authorization"] = strings.Join([]string{"Bearer", key}, " ")
	}
	raw, _ := json.Marshal(body)
	b, e := do(ctx, address, raw, headers, strings.HasPrefix(address, "http://"), 32<<20)
	if e != nil {
		return nil, e
	}
	if p.SpeechProvider == "minimax" {
		var v struct{ Data struct{ Audio string } }
		if json.Unmarshal(b, &v) != nil || v.Data.Audio == "" {
			return nil, errors.New("未收到完整的语音音频")
		}
		b, e = hex.DecodeString(v.Data.Audio)
		if e != nil {
			return nil, errors.New("语音服务返回的音频格式有误")
		}
	}
	if len(b) < 128 {
		return nil, errors.New("未收到可播放的音频")
	}
	return b, nil
}

func voiceSlot(voice, fallback string) int {
	if voice == "" || voice == "跟随对话" {
		voice = fallback
	}
	for i, name := range []string{"Serena · 轻柔女声", "清亮女声", "Sohee · 舒缓女声", "Uncle Fu · 沉稳男声", "青年男声", "低沉男声"} {
		if name == voice || strings.HasPrefix(voice, []string{"女声一", "女声二", "女声三", "男声一", "男声二", "男声三"}[i]) {
			return i
		}
	}
	return 0
}
