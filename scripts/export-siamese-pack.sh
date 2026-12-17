#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?usage: scripts/export-siamese-pack.sh destination-directory revision [siamese-v2|calico-v2]}"
revision="${2:?provide a positive integer revision}"
pet="${3:-siamese-v2}"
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
COOLCAT_DATA_DIR="$work/data" "$work/export" "$work/frames" "$pet"
python3 tools/visit-pack/encode.py "$work/frames" "$out" "$pet" "$revision" 59.28 163.8
