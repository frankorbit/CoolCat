#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
out="${1:-$work}"
mkdir -p "$out"
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
cp Resources/Rise.ccr "$work/"
cp -R Resources/ArenaTitles "$work/"
swiftc -I shared/Arcade -j 6 -swift-version 5 -suppress-warnings -module-cache-path "$work/cache" \
    "${sources[@]}" tests/arena-pack/main.swift -o "$work/receiver" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit \
    -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
    -framework SwiftUI -framework QuickLookThumbnailing -framework Security
COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" python3 tests/arena-pack/check.py "$work/receiver" "$out" "${2:-}"
