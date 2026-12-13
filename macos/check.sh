#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
stage="$(mktemp -d)"
trap 'rm -rf -- "$stage"' EXIT
files=()
for f in Sources/*.swift; do
  if [[ "$f" != Sources/Launch.swift ]]; then files+=("$f"); fi
done
swiftc -j 4 -warnings-as-errors -parse-as-library -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" -lsqlite3 -I KeychainSupport -module-cache-path "${CLANG_MODULE_CACHE_PATH:-$stage/modules}" "${files[@]}" Checks.swift -o "$stage/check"
"$stage/check"
