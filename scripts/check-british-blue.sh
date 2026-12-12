#!/usr/bin/env bash
# 隔离配置后用真实的桌面与漫游渲染器检查英短，不启动应用。
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
swiftc -swift-version 5 -suppress-warnings "${sources[@]}" tests/british-blue/*.swift -o "$work/check" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
    -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI \
    -framework QuickLookThumbnailing
COOLCAT_DATA_DIR="$work/data" COOLCAT_DEFAULTS_SUITE="CoolCat.BlueTest.$$" "$work/check"
