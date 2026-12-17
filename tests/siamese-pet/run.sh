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
swiftc -I shared/Arcade -j 6 -swift-version 5 -suppress-warnings -module-cache-path "$work/cache" \
    "${sources[@]}" tests/siamese-pet/main.swift -o "$work/siamese-check" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit \
    -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
    -framework SwiftUI -framework QuickLookThumbnailing -framework Security
COOLCAT_DATA_DIR="$work/data" COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" "$work/siamese-check" "$out"
