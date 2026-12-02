#!/usr/bin/env bash
# Windows 版公共层（windows/src/core）在 Mac 上的测试：画布语义和 CoreGraphics 逐像素对比。不启动 app。
# 用法：scripts/check-windows-core.sh [不一致时存图的目录]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
clang++ -std=c++17 -Wall -Wextra -Werror -O1 "$ROOT/tests/windows-core/main.cpp" -o "$CHECK_DIR/check" \
    -framework ApplicationServices -framework CoreText -framework ImageIO
"$CHECK_DIR/check" "${1:-$CHECK_DIR}"
