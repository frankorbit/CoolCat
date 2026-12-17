#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
python3 tools/bundle-mac-packs.py Resources "$work/bundle"
clang -O3 -c tests/mac-native-packs/compare.c -o "$work/pixels.o"
swiftc -I shared/Arcade -j 5 -swift-version 5 -suppress-warnings -module-cache-path "$work/cache" \
    "${sources[@]}" tests/mac-native-packs/main.swift "$work/pixels.o" -o "$work/check" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit \
    -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
    -framework SwiftUI -framework QuickLookThumbnailing -framework Security
COOLCAT_DATA_DIR="$work/data" COOLCAT_DEFAULTS_SUITE="ai.today.coolcat.test-packs.$RANDOM" \
    COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" "$work/check" "$PWD/Resources" "$work/bundle"
