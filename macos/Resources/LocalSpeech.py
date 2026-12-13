"""Local, single-speaker Mandarin synthesis. Only the JSON protocol uses stdout."""
import contextlib
import difflib
import json
import os
from pathlib import Path
import re
import sys

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"
os.environ["TOKENIZERS_PARALLELISM"] = "false"

MODEL = Path(sys.argv[1])
CHECKS = MODEL / "verification"
sys.path.insert(0, str(CHECKS / "packages"))
with contextlib.redirect_stdout(sys.stderr):
    import mlx.core as mx
    import numpy as np
    import sherpa_onnx as sherpa
    from mlx_audio.tts.utils import load_model
    from scipy.io import wavfile
    from scipy.signal import resample_poly

# A fixed speaker, style and sampling seed are used for every request, including
# previews. A second attempt never changes the speaker or the language.
SPEAKERS = {"serena": "Serena", "vivian": "Vivian", "sohee": "Sohee",
            "unclefu": "Uncle_Fu", "dylan": "Dylan", "eric": "Eric"}
PLAIN = "平和、自然、日常的普通话，正常音高和语速。"
GENTLE = "用轻柔、平稳的普通话小声说，像平时和朋友说话一样。"
MEASURED = "标准普通话。用日常交谈的正常声音，像跟身边一位同事说话。放松，平和，清楚，语气自然，语速适中，句尾自然收住。"
PROFILES = {
    "serena": (PLAIN, .50, 28),
    "vivian": (PLAIN, .50, 28),
    "sohee": (MEASURED, .62, 42),
    "unclefu": (PLAIN, .50, 28),
    "dylan": (GENTLE, .65, 17),
    "eric": (PLAIN, .55, 18),
}


def speech_matches(text, heard):
    # Ignore punctuation, digits and English spelling. Require the spoken
    # Mandarin to correspond to the prompt, allowing ASR homophone errors.
    def han(value):
        return "".join(re.findall(r"[\u3400-\u9fff]", value))

    expected, actual = han(text), han(heard)
    if len(expected) < 4:
        return bool(heard.strip()) and len(actual) <= max(9, len(text) * 3)
    if not actual or len(actual) > len(text) * 1.65 + 3:
        return False
    match = difflib.SequenceMatcher(None, expected, actual, autojunk=False)
    common = sum(block.size for block in match.get_matching_blocks())
    return common >= len(expected) * .74 and common >= min(len(actual), len(text)) * .62


def finish(samples, rate):
    # Short edge fades suppress clicks. Apply one gain per utterance so that
    # pauses and natural changes in emphasis are preserved.
    samples = samples - np.mean(samples)
    width = int(rate * .01)
    blocks = np.pad(samples, (0, -len(samples) % width)).reshape(-1, width)
    levels = np.sqrt(np.mean(blocks ** 2, axis=1))
    active = np.flatnonzero(levels > max(.002, levels.max() * .035))
    if len(active) < 12:
        return None
    if np.max(np.diff(active)) > 120:
        return None
    start = max(0, active[0] - 6) * width
    end = min(len(samples), (active[-1] + 12) * width)
    samples = samples[start:end].copy()
    rms = float(np.sqrt(np.mean(samples ** 2)))
    if rms < .001:
        return None
    samples *= min(.05 / rms, .58 / np.max(np.abs(samples)), 4.0)
    ramp = np.linspace(0, 1, width, dtype=np.float32)
    samples[:width] *= ramp
    samples[-width:] *= ramp[::-1]
    return samples


class MandarinVoice:
    def __init__(self):
        mx.set_cache_limit(128 * 1024 ** 2)
        mx.set_memory_limit(4000 * 1024 ** 2)
        self.model = load_model(str(MODEL))
        if self.model.config.tts_model_size != "1b7":
            raise ValueError("The Mandarin voice model needs style support")
        # The MLX default otherwise overrides Chinese with a dialect for two IDs.
        self.model.config.talker_config.spk_is_dialect = {}
        self.rate = self.model.sample_rate
        self.verifier = sherpa.SpeakerEmbeddingExtractor(sherpa.SpeakerEmbeddingExtractorConfig(
            model=str(CHECKS / "tone.onnx"), provider="cpu", num_threads=2))
        self.profiles = np.load(CHECKS / "speakers.npy", allow_pickle=False)
        self.recognizer = sherpa.OfflineRecognizer.from_sense_voice(
            model=str(CHECKS / "content.onnx"), tokens=str(CHECKS / "tokens.txt"),
            num_threads=2, language="zh", use_itn=False)

    def scores(self, signal):
        stream = self.verifier.create_stream()
        stream.accept_waveform(16000, signal)
        stream.input_finished()
        if not self.verifier.is_ready(stream):
            return None
        signature = np.asarray(self.verifier.compute(stream))
        return self.profiles @ (signature / max(np.linalg.norm(signature), 1e-9))

    def speaker_matches(self, signal, voice):
        # These are comparisons between synthetic voices. Check individual
        # passages too, so a long sentence cannot mask a sudden change.
        index = list(SPEAKERS).index(voice)
        scores = self.scores(signal)
        minimum = .50 if len(signal) > 24000 else .40
        if scores is None or scores[index] < minimum or int(scores.argmax()) != index:
            return False
        if len(signal) > 80000:
            for chunk in np.array_split(signal, max(2, round(len(signal) / 48000))):
                local = self.scores(chunk)
                if local is not None and local.max() - local[index] > .10:
                    return False
        return True

    def validate(self, samples, text, voice):
        pcm = resample_poly(samples, 16000, self.rate)
        if not self.speaker_matches(pcm, voice):
            return "speaker"
        stream = self.recognizer.create_stream()
        stream.accept_waveform(16000, pcm)
        self.recognizer.decode_stream(stream)
        return "ok" if speech_matches(text, stream.result.text) else "content"

    def synthesize(self, text, voice):
        prompt, temperature, seed = PROFILES[voice]
        units = len(re.findall(r"[\u3400-\u9fff0-9]|[a-zA-Z]{1,3}", text))
        max_tokens = min(540, max(48, round(12.5 * (1.5 + units * .53))))
        reason = "empty"
        for attempt in range(2):
            if attempt:
                prompt, temperature, seed = (GENTLE, .65, 17) if voice == "eric" else (PLAIN, .57, 95)
            mx.random.seed(seed)
            parts = list(self.model.generate_custom_voice(
                text=text, speaker=SPEAKERS[voice], language="Chinese", instruct=prompt,
                temperature=temperature, top_p=.92, top_k=35, repetition_penalty=1.08,
                stream=True, streaming_interval=1.6, max_tokens=max_tokens))
            if not parts or sum(p.token_count for p in parts) >= max_tokens:
                reason = "duration"
                continue
            raw = np.asarray(mx.concatenate([p.audio for p in parts]), dtype=np.float32)
            if not np.isfinite(raw).all() or len(raw) < self.rate * .28:
                reason = "signal"
                continue
            samples = finish(raw, self.rate)
            if samples is None:
                reason = "silence"
                continue
            reason = self.validate(samples, text, voice)
            if reason == "ok":
                return samples, reason
        return None, reason


def run():
    with contextlib.redirect_stdout(sys.stderr):
        worker = MandarinVoice()
    for line in sys.stdin:
        try:
            request = json.loads(line)
            with contextlib.redirect_stdout(sys.stderr):
                samples, reason = worker.synthesize(request["text"], request["voice"])
                if samples is not None:
                    wavfile.write(request["path"], worker.rate, np.rint(samples * 32767).astype("<i2"))
            print(json.dumps({"ok": samples is not None, "reason": reason}), flush=True)
        except Exception as error:
            print(json.dumps({"ok": False, "reason": type(error).__name__}), flush=True)


if __name__ == "__main__":
    run()
