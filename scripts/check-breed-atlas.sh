#!/usr/bin/env bash
# 使用独立偏好设置，通过真正的品种选择和绘制流程生成预览。
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
files=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then files+=("$file"); fi
done
swiftc -j6 -swift-version 5 -suppress-warnings "${files[@]}" tests/breed-atlas/main.swift -o "$work/check" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
    -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI -framework QuickLookThumbnailing
COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" COOLCAT_DEFAULTS_SUITE=CoolCat.Atlas.$$ COOLCAT_DATA_DIR="$work/data" "$work/check" "${1:-$work}"
