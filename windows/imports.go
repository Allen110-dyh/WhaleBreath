package main

import (
	"archive/zip"
	"encoding/csv"
	"encoding/xml"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

type Training struct {
	Title   string `json:"title"`
	Date    string `json:"date"`
	Start   int64  `json:"start"`
	Minutes int    `json:"minutes"`
}

func training(title, stamp string, duration float64) (Training, bool) {
	var t time.Time
	for _, layout := range []string{time.RFC3339, "2006-01-02 15:04:05 -0700", stampLayout, dateLayout} {
		x, e := time.ParseInLocation(layout, stamp, time.Local)
		if e == nil {
			t = x
			break
		}
	}
	if t.IsZero() || duration <= 0 || duration > 1440 || t.After(time.Now()) {
		return Training{}, false
	}
	title = strings.TrimPrefix(title, "HKWorkoutActivityType")
	if label := map[string]string{"Walking": "步行", "Running": "跑步", "Cycling": "骑行", "Yoga": "瑜伽", "Swimming": "游泳", "TraditionalStrengthTraining": "力量训练"}[title]; label != "" {
		title = label
	}
	return Training{title, t.Local().Format(dateLayout), t.UnixMilli(), max(1, int(duration+.5))}, true
}
func parseWorkouts(r io.Reader, ext string) ([]Training, error) {
	out := []Training{}
	add := func(t Training, ok bool) {
		if ok && len(out) < 10000 {
			out = append(out, t)
		}
	}
	if ext == ".csv" {
		reader := csv.NewReader(io.LimitReader(r, 8<<20))
		reader.FieldsPerRecord = -1
		for {
			row, e := reader.Read()
			if e == io.EOF {
				break
			}
			if e != nil {
				return nil, e
			}
			if len(row) >= 3 {
				n, _ := strconv.ParseFloat(strings.TrimSpace(row[2]), 64)
				add(training(row[1], strings.TrimPrefix(row[0], "\ufeff"), n))
			}
		}
	} else {
		decoder := xml.NewDecoder(io.LimitReader(r, 2048<<20))
		var first, last time.Time
		for {
			token, e := decoder.Token()
			if e == io.EOF {
				break
			}
			if e != nil {
				return nil, errors.New("无法读取健康 XML，请选择完整导出")
			}
			start, ok := token.(xml.StartElement)
			if !ok {
				continue
			}
			if start.Name.Local == "time" && ext == ".gpx" {
				var text string
				if decoder.DecodeElement(&text, &start) == nil {
					stamp, err := time.Parse(time.RFC3339, text)
					if err == nil {
						if first.IsZero() {
							first = stamp
						}
						last = stamp
					}
				}
			}
			if start.Name.Local != "Workout" {
				continue
			}
			attr := map[string]string{}
			for _, kv := range start.Attr {
				attr[kv.Name.Local] = kv.Value
			}
			duration, _ := strconv.ParseFloat(attr["duration"], 64)
			switch attr["durationUnit"] {
			case "s", "sec":
				duration /= 60
			case "hr", "h":
				duration *= 60
			}
			add(training(attr["workoutActivityType"], attr["startDate"], duration))
		}
		if !first.IsZero() {
			add(training("户外运动", first.Format(time.RFC3339), last.Sub(first).Minutes()))
		}
	}
	if len(out) == 0 {
		return nil, errors.New("没有可导入的训练。CSV 每行依次为开始时间、运动类型、分钟数")
	}
	return out, nil
}
func readFile(kind, path string) (any, error) {
	if kind == "catalog" {
		file, e := os.Open(path)
		if e != nil {
			return nil, e
		}
		defer file.Close()
		b, e := io.ReadAll(io.LimitReader(file, 12<<20+1))
		if e != nil {
			return nil, e
		}
		return importedModels(b)
	}
	if kind == "folder" {
		rows := []Article{}
		files, e := os.ReadDir(path)
		if e != nil {
			return nil, e
		}
		for _, f := range files {
			if f.IsDir() || strings.HasPrefix(f.Name(), ".") || f.Type()&os.ModeSymlink != 0 {
				continue
			}
			switch strings.ToLower(filepath.Ext(f.Name())) {
			case ".md", ".txt", ".pdf", ".docx", ".bib", ".ris":
			default:
				continue
			}
			info, e := f.Info()
			if e != nil {
				continue
			}
			excerpt := "本地文件"
			if strings.HasSuffix(f.Name(), ".md") || strings.HasSuffix(f.Name(), ".txt") {
				if file, e := os.Open(filepath.Join(path, f.Name())); e == nil {
					b, _ := io.ReadAll(io.LimitReader(file, 2048))
					file.Close()
					excerpt = cleanText(string(b), 450)
				}
			}
			rows = append(rows, Article{f.Name(), excerpt, "", "本机目录", info.ModTime().Format(stampLayout)})
			if len(rows) >= 100 {
				break
			}
		}
		return rows, nil
	}
	ext := strings.ToLower(filepath.Ext(path))
	if kind == "workout" && ext == ".zip" {
		z, e := zip.OpenReader(path)
		if e != nil {
			return nil, e
		}
		defer z.Close()
		var found *zip.File
		for _, item := range z.File {
			if strings.HasSuffix(strings.ToLower(item.Name), ".xml") && !strings.Contains(strings.ToLower(item.Name), "cda") && (found == nil || item.UncompressedSize64 > found.UncompressedSize64) {
				found = item
			}
		}
		if found == nil {
			return nil, errors.New("未找到健康导出的训练 XML")
		}
		r, e := found.Open()
		if e != nil {
			return nil, e
		}
		defer r.Close()
		return parseWorkouts(r, ".xml")
	}
	f, e := os.Open(path)
	if e != nil {
		return nil, e
	}
	defer f.Close()
	if kind == "workout" {
		return parseWorkouts(f, ext)
	}
	b, e := io.ReadAll(io.LimitReader(f, 20<<20))
	if e != nil {
		return nil, e
	}
	return strings.TrimPrefix(string(b), "\ufeff"), nil
}
