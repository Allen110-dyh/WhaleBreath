"""Decode one short, mono Float32 microphone capture entirely in memory."""
import contextlib
import sys
from pathlib import Path

assets = Path(sys.argv[1])
sample_rate = int(sys.argv[2])
sys.path.insert(0, str(assets / "packages"))

with contextlib.redirect_stdout(sys.stderr):
    import numpy as np
    import sherpa_onnx as sherpa

    samples = np.frombuffer(sys.stdin.buffer.read(), dtype="<f4")
    if not (8000 <= sample_rate <= 192000 and 0 < len(samples) <= sample_rate * 62):
        raise ValueError("Invalid recording format")
    recognizer = sherpa.OfflineRecognizer.from_sense_voice(
        model=str(assets / "content.onnx"), tokens=str(assets / "tokens.txt"),
        provider="cpu", num_threads=2, language=sys.argv[3] if len(sys.argv)>3 and sys.argv[3] in ("zh","en") else "zh", use_itn=True)
    stream = recognizer.create_stream()
    stream.accept_waveform(sample_rate, samples)
    recognizer.decode_stream(stream)
    transcript = stream.result.text.strip()

print(transcript, flush=True)
