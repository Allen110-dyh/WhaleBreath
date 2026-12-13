"""Local Kokoro zh v1.1 worker. One speaker and one rate per reading."""
import contextlib
import json
import math
from pathlib import Path
import re
import struct
import sys

import numpy as np

RATE = 24000


def engine(runtime):
    root = runtime / "kokoro-zh-v1_1"
    sys.path.insert(0, str(runtime / "model/verification/packages"))
    import sherpa_onnx as sherpa

    def files(*names):
        return ",".join(str(root / name) for name in names)

    voice = sherpa.OfflineTtsKokoroModelConfig(
        model=files("model.onnx"), voices=files("voices.bin"), tokens=files("tokens.txt"),
        data_dir=files("espeak-ng-data"), lexicon=files("lexicon-us-en.txt", "lexicon-zh.txt"))
    config = sherpa.OfflineTtsConfig(
        model=sherpa.OfflineTtsModelConfig(kokoro=voice, num_threads=3, provider="cpu"),
        rule_fsts=files("date-zh.fst", "phone-zh.fst", "number-zh.fst"),
        max_num_sentences=1, silence_scale=0.45)
    if not config.validate():
        raise ValueError("Invalid Kokoro assets")
    return sherpa.OfflineTts(config)


def phrases(text):
    # Prefer full sentences. Bound the first chunk so playback can start quickly.
    rest = re.sub(r"\s+", " ", text).strip()
    while rest:
        end = min(len(rest), 32)
        sentence = re.search(r"[。！？；!?]", rest[:end])
        if sentence:
            end = sentence.end()
        elif end < len(rest):
            split = max(rest.rfind(ch, 8, end) for ch in "，,、：: ")
            if split > 0:
                end = split + 1
        part, rest = rest[:end].strip(), rest[end:].lstrip()
        if any(c.isalnum() for c in part):
            yield part


def prepare(samples, gap):
    # Remove only edge silence. Use gentle gain limits and fades to avoid clicks.
    pcm = np.asarray(samples, dtype=np.float32)
    if pcm.size < RATE // 10 or not np.all(np.isfinite(pcm)):
        raise ValueError("Invalid audio")
    size = RATE // 100
    rms = np.sqrt(np.mean(np.pad(pcm, (0, -pcm.size % size)).reshape(-1, size)**2, axis=1))
    voiced = np.flatnonzero(rms > max(0.002, np.max(rms)*0.025))
    if not len(voiced):
        raise ValueError("Empty audio")
    start = max(0, voiced[0]-3)*size
    pcm = pcm[start:(voiced[-1]+5)*size].copy()
    level = np.sqrt(np.mean(pcm**2))
    pcm *= min(0.061/max(level, 0.001), 0.84/max(np.max(np.abs(pcm)), 0.001), 1.8)
    fade = np.linspace(0., 1., min(size, len(pcm)//2), dtype=np.float32)
    pcm[:len(fade)] *= fade
    pcm[-len(fade):] *= fade[::-1]
    return np.pad(pcm, (0, int(gap*RATE))).astype("<f4", copy=False)


def render(model, lines, speaker, speed):
    if not 3 <= speaker < model.num_speakers or model.sample_rate != RATE or not math.isfinite(speed):
        raise ValueError("Invalid speech profile")
    speed = min(1.7, max(0.65, speed))
    for index, line in enumerate(lines):
        chunks = list(phrases(line))
        if not chunks:
            raise ValueError("Missing spoken text")
        for i, part in enumerate(chunks):
            final = i == len(chunks)-1
            # The text frontend and speaker are fixed for Chinese and English alike.
            clip = model.generate(text=part, sid=speaker, speed=speed)
            gap = (0.24 if final else 0.17 if part[-1] in "。！？!?" else 0.07) / speed
            yield index, final, prepare(clip.samples, gap)


def main():
    transport = sys.stdout.buffer
    request = json.load(sys.stdin)
    with contextlib.redirect_stdout(sys.stderr):
        model = engine(Path(sys.argv[1]))
        for index, final, pcm in render(model, request["lines"], request["speaker"], request["rate"]):
            transport.write(struct.pack("<4sIII", b"XJ01", index, int(final), len(pcm)))
            transport.write(pcm.tobytes())
            transport.flush()


if __name__ == "__main__":
    main()
