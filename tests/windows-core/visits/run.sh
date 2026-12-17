#!/usr/bin/env bash
# 串门互动纯逻辑 Swift ↔ C++ 对照：VisitInteraction（事件、反应、拴绳、这一帧的样子、记仇记恩）、VisitTripLog、
# VisitNotebook、BrawlFX 两边跑同一组调用，逐行比输出（文字一字不差，数字差 0.05 以内：CGFloat 是 Double、C++ 是 float）。
# 用法：bash tests/windows-core/visits/run.sh   （只能在 Mac 上跑，要 swiftc）
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

# Swift：和全部 Sources 一起编（除了 app 入口 main.swift），CatProfile / CatSettings 这些都要
sources=()
for file in "$root"/Sources/*.swift; do
    [ "$(basename "$file")" = main.swift ] || sources+=("$file")
done
swiftc -I "$root/shared/Arcade" -swift-version 5 -suppress-warnings -module-cache-path "$out/cache" "${sources[@]}" "$here/main.swift" \
    -o "$out/visits-swift" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
    -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI \
    -framework QuickLookThumbnailing
clang++ -std=c++17 -O1 -Wall -Wextra -Werror -I "$root/windows/src/core" -o "$out/visits-cpp" "$here/main.cpp"

(cd "$root" && COOLCAT_DATA_DIR="$out/data" "$out/visits-swift" > "$out/swift.txt")
"$out/visits-cpp" > "$out/cpp.txt"
python3 -I "$here/../roam/compare.py" "$out/swift.txt" "$out/cpp.txt"
