#!/bin/bash
set -euo pipefail
runtime="$1"
manifest="$2"
if [[ -x "$runtime/python/bin/python" ]] && "$runtime/python/bin/python" -I -c 'import edge_tts' >/dev/null 2>&1; then
  printf '%s\n' "$runtime/python/bin/python"
  exit 0
fi
version="$(/usr/bin/plutil -extract edgeVersion raw "$manifest")"
destination="$runtime/OnlineVoice/edge-$version"
if [[ -x "$destination/bin/python" ]] && "$destination/bin/python" -I -c 'import edge_tts' >/dev/null 2>&1; then
  printf '%s\n' "$destination/bin/python"
  exit 0
fi
if [[ -e "$destination" ]]; then
  echo "Online voice folder is incomplete; existing files were preserved." >&2
  exit 2
fi
mkdir -p "$runtime/OnlineVoice"
stage="$(mktemp -d "$runtime/.online-prepare.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
case "$(uname -m)" in
  arm64) platform="darwin_arm64"; triple="aarch64-apple-darwin";;
  x86_64) platform="darwin_x64"; triple="x86_64-apple-darwin";;
  *) exit 3;;
esac
url="$(/usr/bin/plutil -extract "assets.$platform.url" raw "$manifest")"
expected="$(/usr/bin/plutil -extract "assets.$platform.sha256" raw "$manifest")"
/usr/bin/curl -fLsS --retry 2 --connect-timeout 15 --max-time 150 "$url" -o "$stage/uv.tar.gz"
actual="$(/usr/bin/shasum -a 256 "$stage/uv.tar.gz" | /usr/bin/cut -d ' ' -f 1)"
[[ "$actual" == "$expected" ]] || exit 4
/usr/bin/tar -xzf "$stage/uv.tar.gz" -C "$stage"
uv="$stage/uv-$triple/uv"
export UV_NO_PROGRESS=1 UV_CACHE_DIR="$stage/cache" UV_PYTHON_INSTALL_DIR="$runtime/OnlineVoice/managed-python"
"$uv" --no-config venv --managed-python --python 3.13 "$stage/python" >&2
"$uv" --no-config pip install --index-url https://pypi.org/simple --python "$stage/python/bin/python" --only-binary=:all: "edge-tts==$version" >&2
"$stage/python/bin/python" -I -c 'import edge_tts' >/dev/null
# Never replace an existing runtime. A concurrently prepared environment may win.
if [[ ! -e "$destination" ]]; then /bin/mv "$stage/python" "$destination"; fi
"$destination/bin/python" -I -c 'import edge_tts' >/dev/null
printf '%s\n' "$destination/bin/python"
