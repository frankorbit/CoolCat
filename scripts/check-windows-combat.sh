#!/usr/bin/env bash
# Windows 版（windows/src/core）战斗力、体力、约架消息和八角笼剧本的检查：在 Mac 上用 clang++ 编，不启动 app。
# 剧本指纹和 Swift 版（scripts/check-combat.sh）定死的那几份比，一拳不差两边屏幕才演得一样
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
clang++ -std=c++17 -O1 -Wall -Wextra -Werror -I "$ROOT/windows/src/core" \
    -o "$CHECK_DIR/check" "$ROOT/tests/windows-core/combat/main.cpp"
if command -v php >/dev/null; then
    php "$ROOT/tests/siamese-arena/official.php" > "$CHECK_DIR/reports.json"
    export COOLCAT_TEST_REPORTS="$CHECK_DIR/reports.json"
fi
"$CHECK_DIR/check"
