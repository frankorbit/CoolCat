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
    "${sources[@]}" tests/siamese-arena/main.swift -o "$work/siamese-check" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit \
    -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
    -framework SwiftUI -framework QuickLookThumbnailing -framework Security
if command -v php >/dev/null; then
    php tests/siamese-arena/official.php > "$work/official.json"
    export COOLCAT_TEST_REPORTS="$work/official.json"
fi
COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" "$work/siamese-check" "$out"
