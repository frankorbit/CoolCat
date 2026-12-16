#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?usage: scripts/export-siamese-pack.sh destination-directory revision}"
revision="${2:?provide a positive integer revision}"
command -v cwebp >/dev/null || { echo "Install the webp command-line tools for export." >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
swiftc -I shared/Arcade -j 6 -swift-version 5 -suppress-warnings -module-cache-path "$work/cache" \
    "${sources[@]}" tools/visit-pack/main.swift -o "$work/export" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit \
    -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
    -framework SwiftUI -framework QuickLookThumbnailing -framework Security
"$work/export" "$work/frames"
python3 tools/visit-pack/encode.py "$work/frames" "$out" siamese-v2 "$revision" 59.28 163.8
