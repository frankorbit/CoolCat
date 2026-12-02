#!/usr/bin/env bash
# Windows 版公共层（windows/src/core）在 Mac 上的测试，不启动 app：
#   1. 画布语义：和直接调 CoreGraphics 逐像素比
#   3. 漫游逻辑：Swift 和 C++ 跑同样的脚本，逐行比状态（tests/windows-core/roam）
#   2. 渲染器：C++ 渲染器和 Swift 渲染器画 tests/windows-core/scenarios.txt 里的场景，逐像素比
#   4. 满屏溜达的侧身小猫：两边的 drawWalker 画 tests/windows-core/walker-scenarios.txt 里的姿势，逐像素比
# 用法：scripts/check-windows-core.sh [不一致时存图的目录]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
OUT="${1:-$CHECK_DIR/out}"
mkdir -p "$OUT"
python3 "$ROOT/scripts/generate-builtin-pets.py" --check

# Swift 参考图：和全部 Sources 一起编（除了 app 入口 main.swift）；CatPhysics 去掉 private(set) 好摆姿势
sed 's/private(set) //' "$ROOT/Sources/CatPhysics.swift" > "$CHECK_DIR/CatPhysics.swift"
SOURCES=("$CHECK_DIR/CatPhysics.swift")
for file in "$ROOT"/Sources/*.swift; do
    case "$(basename "$file")" in main.swift|CatPhysics.swift) ;; *) SOURCES+=("$file") ;; esac
done
swiftc -swift-version 5 -suppress-warnings -module-cache-path "$CHECK_DIR/cache" \
    "${SOURCES[@]}" "$ROOT/tests/windows-core/swift-golden/main.swift" -o "$CHECK_DIR/golden" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
    -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI \
    -framework QuickLookThumbnailing
(cd "$ROOT" && COOLCAT_DATA_DIR="$CHECK_DIR/data" "$CHECK_DIR/golden" tests/windows-core/scenarios.txt "$CHECK_DIR/swift" \
    tests/windows-core/walker-scenarios.txt)

clang++ -std=c++17 -Wall -Wextra -Werror -O1 "$ROOT/tests/windows-core/main.cpp" -o "$CHECK_DIR/check" \
    -framework ApplicationServices -framework CoreText -framework ImageIO
"$CHECK_DIR/check" "$OUT" "$ROOT/tests/windows-core/scenarios.txt" "$CHECK_DIR/swift" \
    "$ROOT/tests/windows-core/walker-scenarios.txt"

# 漫游逻辑：Swift 和 C++ 跑同一组脚本，逐行比状态
bash "$ROOT/tests/windows-core/roam/run.sh"
