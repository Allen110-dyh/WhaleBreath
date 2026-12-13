#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
stage="$(mktemp -d)"
trap 'rm -rf -- "$stage"' EXIT
bundle="$stage/Renderer.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources/CatSounds" "$stage/modules"
cp macos/Resources/CatSounds/levels.json "$bundle/Resources/CatSounds/"
cat > "$bundle/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>renderer</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleIdentifier</key><string>org.whaleflow.tools.render</string></dict></plist>
PLIST
swiftc -O -parse-as-library -module-cache-path "$stage/modules" \
 macos/Sources/{CatMotion,CatDrawing,CatEnvelope,WhaleResources}.swift \
 macos/Tools/RenderCatFrames.swift -o "$bundle/MacOS/renderer"
"$bundle/MacOS/renderer" windows/desktop/art
