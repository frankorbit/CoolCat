#!/usr/bin/env bash
# macOS host check for the Windows C++ character renderer. Does not start the app or use live accounts.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
OUT="${1:-$CHECK_DIR/frames}"
python3 "$ROOT/scripts/generate-builtin-pets.py" --check
clang++ -std=c++17 -O1 -Wall -Wextra -Werror "$ROOT/tests/character-sprites/main.cpp" \
    -framework ApplicationServices -framework CoreText -framework ImageIO -o "$CHECK_DIR/check"
COOLCAT_DATA_DIR="$CHECK_DIR/data" "$CHECK_DIR/check" "$ROOT" "$OUT"
