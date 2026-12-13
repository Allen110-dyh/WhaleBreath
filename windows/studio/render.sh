#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
S=../macos/Sources
sed '/^struct CatSoundGate/,$d' "$S"/CatSound.swift > "$stage/Envelope.swift"
sed 's/private static func whaleImage/static func whaleImage/' "$S"/TideCanvas.swift > "$stage/Ocean.swift"
swiftc -parse-as-library -module-cache-path "$stage/modules" "$S"/Cat{Motion,Drawing}.swift "$S"/WhaleResources.swift "$stage"/{Envelope,Ocean}.swift studio/Companions.swift -o "$stage/render"
"$stage/render"
swift -module-cache-path "$stage/modules" ../macos/Tools/RenderAppIcon.swift "$stage/art"
cp "$stage/art/WhaleCompanion.iconset/icon_128x128.png" desktop/art/logo.png
cp ../macos/Resources/CatSounds/*.wav desktop/art/
