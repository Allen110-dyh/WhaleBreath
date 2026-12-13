package main

import (
	"encoding/binary"
	"testing"
)

func makeTestWave(frames int) []byte {
	b := make([]byte, 44+frames*2)
	copy(b, "RIFF")
	binary.LittleEndian.PutUint32(b[4:], uint32(len(b)-8))
	copy(b[8:], "WAVEfmt ")
	binary.LittleEndian.PutUint32(b[16:], 16)
	binary.LittleEndian.PutUint16(b[20:], 1)
	binary.LittleEndian.PutUint16(b[22:], 1)
	binary.LittleEndian.PutUint32(b[24:], 24000)
	binary.LittleEndian.PutUint32(b[28:], 48000)
	binary.LittleEndian.PutUint16(b[32:], 2)
	binary.LittleEndian.PutUint16(b[34:], 16)
	copy(b[36:], "data")
	binary.LittleEndian.PutUint32(b[40:], uint32(frames*2))
	return b
}
func TestReadingRetainsAllSegmentsAndExactSeekStarts(t *testing.T) {
	merged, starts, e := joinWaves([][]byte{makeTestWave(24000), makeTestWave(48000), makeTestWave(12000)})
	if e != nil {
		t.Fatal(e)
	}
	p, e := parseWave(merged)
	if e != nil {
		t.Fatal(e)
	}
	if len(p.Data) != 168000 || len(starts) != 3 || starts[1] != 1 || starts[2] != 3 {
		t.Fatal("reading segments or seek timestamps were lost")
	}
	corrupt := makeTestWave(24000)[:20]
	if _, _, e = joinWaves([][]byte{corrupt}); e == nil {
		t.Fatal("truncated segment accepted")
	}
	changed := makeTestWave(24000)
	binary.LittleEndian.PutUint32(changed[24:], 16000)
	if _, _, e = joinWaves([][]byte{makeTestWave(24000), changed}); e == nil {
		t.Fatal("changing profile accepted")
	}
}
