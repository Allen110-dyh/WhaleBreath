package main

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
)

type Message struct {
	ID        int
	Nonce, Op string
	Arg       json.RawMessage
}
type Args struct {
	Text, Query, Provider, Endpoint, Model, Key, Voice, City, URL, Kind string
	App                                                                 string
	Work                                                                int
	Enabled                                                             bool
	History                                                             []map[string]string
	Protocol                                                            string
	Options                                                             map[string]string
	Instructions                                                        string
	Input                                                               []map[string]any
	Tools                                                               []map[string]any
	Parts                                                               []string
}
type Settings struct {
	QuietEnabled                                                                                                *bool
	QuietStart, QuietEnd, Language                                                                              string
	Intervals                                                                                                   map[string]int
	KeepVideo                                                                                                   bool
	NudgeLimit                                                                                                  int
	Armed                                                                                                       *bool
	StartDashboard                                                                                              *bool
	ForceBreaks, HideTaskbar, ShowPetTools, AlarmSound, GentleSound, RestEndSound, AutoAdjust                   bool
	CatCoat, Passive                                                                                            int
	RestBackdrop, OnFocusCommand, OffFocusCommand                                                               string
	ModelOptions                                                                                                map[string]string
	Protocol, SpeechProvider, SpeechEndpoint, SpeechModel, CustomVoice                                          string
	CueVolume                                                                                                   *int
	ModeUntil                                                                                                   int64
	SprintUntil                                                                                                 int64
	BargeIn, Continuous                                                                                         bool
	Tone, Terms                                                                                                 string
	Work, Rest, Away, Grace, Focus, Pause, Theme, PetSize, CatVolume, Volume, Sensitivity, Exercise             int
	NoticeX, NoticeY                                                                                            *int
	PetX, PetY                                                                                                  *int
	QuietTo                                                                                                     int64
	PauseSeconds, Speed                                                                                         float64
	AutoReset, AutoReturn, Motion, Chime, PetSound, Asleep, Speak, CareSpeak, Attention, Activity, Watch, Reply bool
	Pet, BreakMode, Mode, RecordKey, PaletteKey, Voice, Engine, Region, Care, Noise, Learn                      string
	Rules                                                                                                       map[string]string
	Exclude                                                                                                     []string
}
type Commit struct {
	Revision uint64
	State    json.RawMessage
}

func validateWorkspace(doc []byte) (Settings, error) {
	var v struct {
		Version                int
		Prefs                  Settings
		Tasks, Projects, Dates []json.RawMessage
	}
	if len(doc) > 20<<20 || json.Unmarshal(doc, &v) != nil || v.Version != 3 || v.Tasks == nil || v.Dates == nil || v.Projects == nil {
		return Settings{}, errors.New("存档格式无效或超过 20 MB，保留上次保存")
	}
	p := v.Prefs
	if (p.QuietStart != "" && quietMinute(p.QuietStart, -1) < 0) || (p.QuietEnd != "" && quietMinute(p.QuietEnd, -1) < 0) || (p.Language != "" && p.Language != "zh" && p.Language != "en") {
		return Settings{}, errors.New("请检查静音时间和界面语言")
	}
	if p.Work < 5 || p.Work > 180 || p.Rest < 1 || p.Rest > 20 || p.Grace < 1 || p.Grace > 10 || p.Theme < 0 || p.Theme > 5 || p.Volume < 0 || p.Volume > 100 || p.Speed < 0.5 || p.Speed > 2 {
		return Settings{}, errors.New("请检查工作、休息和音量的取值")
	}
	return p, nil
}
func atomicWrite(path string, b []byte) error {
	f, e := os.CreateTemp(filepath.Dir(path), ".writing-*")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	_, e = f.Write(b)
	if e == nil {
		e = f.Sync()
	}
	ce := f.Close()
	if e != nil {
		return e
	}
	if ce != nil {
		return ce
	}
	return os.Rename(f.Name(), path)
}
func parseKey(key string) (uintptr, uintptr) {
	var flags uintptr
	parts := strings.Split(key, "+")
	for _, s := range parts[:len(parts)-1] {
		switch s {
		case "Ctrl":
			flags |= 2
		case "Shift":
			flags |= 4
		case "Alt":
			flags |= 1
		default:
			return 0, 0
		}
	}
	last := parts[len(parts)-1]
	if flags < 3 {
		return 0, 0
	}
	if last == "Space" {
		return 32, flags
	}
	if len(last) == 1 && last[0] >= 'A' && last[0] <= 'Z' {
		return uintptr(last[0]), flags
	}
	return 0, 0
}
