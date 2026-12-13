#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
name="WhaleBreath-macOS-$(uname -m).zip"
archive="../dist/$name"
if [[ ! -f "$archive" ]]; then
  if [[ "$(uname -m)" != arm64 ]]; then echo "本脚本面向 Apple 芯片。Intel Mac 可运行 bash macos/build.sh 本地构建。";exit 1;fi
  mkdir -p ../dist
  base='https://github.com/Allen110-dyh/WhaleBreath/releases/latest/download'
  curl --proto '=https' --proto-redir '=https' -fsSL "$base/$name" -o "$archive"
  curl --proto '=https' --proto-redir '=https' -fsSL "$base/SHA256SUMS" -o ../dist/SHA256SUMS
fi
if [[ ! -s ../dist/SHA256SUMS ]]; then echo "缺少 SHA256SUMS，请下载完整发布包。";exit 1;fi
(cd ../dist;awk -v n="$name" '$2==n {print $1"  "n}' SHA256SUMS |shasum -a 256 -c -)
mkdir -p "$HOME/Applications"
stage=$(mktemp -d "$HOME/Applications/.whale-XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
unzip -q "$archive" -d "$stage"
codesign --verify --deep --strict "$stage/WhaleBreath.app"
id=$(plutil -extract CFBundleIdentifier raw "$stage/WhaleBreath.app/Contents/Info.plist")
[[ "$id" == "org.whalebreath.desktop" ]] || exit 1
target="$HOME/Applications/WhaleBreath.app"
if [[ -e "$target" ]];then
  echo "已安装，请先退出公开版，再将解压的 WhaleBreath.app 拖到个人应用程序文件夹并选择替换。"
  open "$HOME/Applications"
  open "$archive"
  exit 0
fi
mv "$stage/WhaleBreath.app" "$target"
open "$target"
