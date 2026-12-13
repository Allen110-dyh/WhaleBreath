"""Install the pinned Kokoro 1.1 zh model from a local release archive."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import tarfile
import tempfile

RELEASE = "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_1.tar.bz2"
SHA256 = "b78e1ac42b852e839cceaafbe88f66806bf5860992d1d7b9a3f2ad1198427aed"
FOLDER = "kokoro-zh-v1_1"
FILES = {"LICENSE", "README.md", "model.onnx", "tokens.txt", "voices.bin", "lexicon-us-en.txt",
         "lexicon-zh.txt", "date-zh.fst", "number-zh.fst", "phone-zh.fst"}


def digest(path):
    with path.open("rb") as stream:
        value = hashlib.sha256()
        for block in iter(lambda:stream.read(1048576), b""):
            value.update(block)
        return value.hexdigest()


def install(source, root):
    dest = root / FOLDER
    if digest(source) != SHA256:
        raise ValueError("模型包校验失败。")
    if dest.exists():
        raise FileExistsError("已有本地语音目录，保留原文件。")
    root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=root, prefix=".voice-install-") as stage:
        folder = Path(stage) / FOLDER
        with tarfile.open(source, "r|bz2") as archive:
            for entry in archive:
                path = Path(entry.name)
                if path.parts[0] != "kokoro-multi-lang-v1_1" or ".." in path.parts:
                    raise ValueError("模型包目录错误。")
                if not entry.isfile():
                    continue
                name = Path(*path.parts[1:])
                if str(name) not in FILES and name.parts[0] != "espeak-ng-data":
                    continue
                output = folder / name
                output.parent.mkdir(exist_ok=True, parents=True)
                with archive.extractfile(entry) as src, output.open("xb") as dst:
                    shutil.copyfileobj(src, dst, 1024 * 1024)
        hashes = {str(f.relative_to(folder)):digest(f) for f in sorted(folder.rglob("*")) if f.is_file()}
        if not FILES.issubset(hashes) or not (folder / "espeak-ng-data/phondata").is_file():
            raise ValueError("模型文件不完整。")
        (folder / "manifest.json").write_text(json.dumps({"source":RELEASE, "sha256":SHA256,
                                                           "files":hashes}, indent=2), encoding="utf-8")
        folder.rename(dest)
    print("Verified", SHA256, len(hashes), "files.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--runtime", type=Path, default=Path.home() / "Library/Application Support/WhaleBreath/SpeechRuntime")
    args = parser.parse_args()
    install(args.archive, args.runtime)
