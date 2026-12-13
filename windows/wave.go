package main

import (
	"bytes"
	"encoding/binary"
	"errors"
)

type wavePCM struct {
	Format, Data []byte
	ByteRate     uint32
}

func parseWave(b []byte) (wavePCM, error) {
	v := wavePCM{}
	if len(b) < 44 || string(b[:4]) != "RIFF" || string(b[8:12]) != "WAVE" {
		return v, errors.New("语音服务未返回 WAV 音频")
	}
	for at := 12; at+8 <= len(b); {
		size := int(binary.LittleEndian.Uint32(b[at+4 : at+8]))
		if at+8+size > len(b) && string(b[at:at+4]) == "data" && (size == 0x7fffffff || uint64(size) == 0xffffffff) {
			size = len(b) - at - 8
		}
		if size < 0 || at+8+size > len(b) {
			return v, errors.New("WAV 音频不完整")
		}
		switch string(b[at : at+4]) {
		case "fmt ":
			v.Format = append([]byte(nil), b[at+8:at+8+size]...)
		case "data":
			v.Data = append(v.Data, b[at+8:at+8+size]...)
		}
		at += 8 + size + size%2
	}
	if len(v.Format) < 16 || len(v.Data) == 0 {
		return v, errors.New("WAV 音频缺少数据")
	}
	v.ByteRate = binary.LittleEndian.Uint32(v.Format[8:12])
	if v.ByteRate == 0 {
		return v, errors.New("WAV 音频参数无效")
	}
	return v, nil
}
func joinWaves(parts [][]byte) ([]byte, []float64, error) {
	var format, data []byte
	var rate uint32
	var starts []float64
	for _, b := range parts {
		p, e := parseWave(b)
		if e != nil {
			return nil, nil, e
		}
		if format == nil {
			format = p.Format
			rate = p.ByteRate
		} else if !bytes.Equal(format[:16], p.Format[:16]) {
			return nil, nil, errors.New("同一播报的音频格式发生变化，已停止")
		}
		starts = append(starts, float64(len(data))/float64(rate))
		data = append(data, p.Data...)
	}
	if len(data) == 0 || len(data) > 96<<20 {
		return nil, nil, errors.New("语音内容为空或过长")
	}
	out := new(bytes.Buffer)
	out.WriteString("RIFF")
	binary.Write(out, binary.LittleEndian, uint32(4+8+len(format)+len(format)%2+8+len(data)))
	out.WriteString("WAVEfmt ")
	binary.Write(out, binary.LittleEndian, uint32(len(format)))
	out.Write(format)
	if len(format)%2 != 0 {
		out.WriteByte(0)
	}
	out.WriteString("data")
	binary.Write(out, binary.LittleEndian, uint32(len(data)))
	out.Write(data)
	return out.Bytes(), starts, nil
}
