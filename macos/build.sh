#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export COPYFILE_DISABLE=1
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
dest="$stage/WhaleBreath.app/Contents"
assets="$dest/Resources"
mkdir -p "$dest/MacOS" "$assets/art" "$stage/modules" ../dist
swiftc -parse-as-library -swift-version 5 -O -module-name WhaleBreath \
  -target "$(uname -m)-apple-macos14.0" -lsqlite3 -I KeychainSupport \
  -file-prefix-map "$PWD"=. -module-cache-path "$stage/modules" Sources/*.swift -o "$dest/MacOS/WhaleBreath"
cp Info.plist "$dest/"
mkdir -p "$assets/Localization"
cp Resources/Localization/en.json "$assets/Localization/"
python3 Tools/PrepareSounds.py
mkdir -p "$assets/sounds" "$assets/ThirdParty" "$assets/CatSounds"
cp Resources/ThirdParty/{chrono-zh.js,chrono-LICENSE.txt,stretchly-ideas.json,stretchly-LICENSE.txt,NOTICE.md} "$assets/ThirdParty/"
cp Resources/CatSounds/{black,ginger,purr,rust,tabby,tuxedo}.wav Resources/CatSounds/{SOURCE.txt,levels.json} "$assets/CatSounds/"
cp Resources/sounds/{wood,water,ceramic,harp,bowl}.wav "$assets/sounds/"
cp Resources/{MusicControl.applescript,LocalSpeech.py,MandarinSpeech.py,RecognizeSpeech.py} "$assets/"
cp Resources/PrepareOnlineVoice.sh Resources/OnlineVoice.json "$assets/"
cp ../LICENSE "$assets/LICENSE.txt"
swift -module-cache-path "$stage/modules" Tools/RenderAppIcon.swift "$stage/icons"
iconutil -c icns "$stage/icons/WhaleCompanion.iconset" -o "$assets/WhaleCompanion.icns"
cp "$stage/icons/WhaleCompanion.iconset/icon_128x128.png" "$assets/art/app-icon.png"
cp "$stage/icons/CompanionTemplate.png" "$assets/art/"
codesign --force --sign - "$stage/WhaleBreath.app"
codesign --verify --deep --strict "$stage/WhaleBreath.app"
zipname="WhaleBreath-macOS-$(uname -m).zip"
(cd "$stage" && /usr/bin/zip -q -X -r "$zipname" WhaleBreath.app)
mv "$stage/$zipname" ../dist/
echo "Built dist/$zipname"
