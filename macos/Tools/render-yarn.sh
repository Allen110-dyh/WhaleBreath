#!/bin/bash
# Regenerate the Windows cat atlas using the exact Mac drawing routines.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
sed '/^struct CatSoundGate/,$d' Sources/CatSound.swift > "$stage/Envelope.swift"
swiftc -parse-as-library -module-cache-path "${CLANG_MODULE_CACHE_PATH:-$stage/modules}" \
    Sources/CatMotion.swift Sources/CatDrawing.swift "$stage/Envelope.swift" \
    Sources/WhaleResources.swift Tools/YarnAtlas.swift -o "$stage/render"
"$stage/render" ../windows/yarn.png
