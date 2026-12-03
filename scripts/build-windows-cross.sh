#!/usr/bin/env bash
# Portable LLVM-MinGW toolchain: https://github.com/mstorsjo/llvm-mingw/releases
# LLVM_MINGW_DIR=/path/to/llvm-mingw scripts/build-windows-cross.sh [output-directory]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${LLVM_MINGW_DIR:?Set LLVM_MINGW_DIR to an extracted official LLVM-MinGW toolchain}"
COMPILER="$LLVM_MINGW_DIR/bin/x86_64-w64-mingw32-clang++"
WINDRES="$LLVM_MINGW_DIR/bin/x86_64-w64-mingw32-windres"
OUT="${1:-$ROOT/build/windows-x64}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
"$WINDRES" -I "$ROOT/windows" "$ROOT/windows/app.rc" -o "$OUT/manifest.o"
"$COMPILER" -std=c++17 -O2 -mwindows -municode -DUNICODE -D_UNICODE \
 -D_WIN32_WINNT=0x0A00 -DWINVER=0x0A00 -static \
 "$ROOT/windows/src/main.cpp" "$OUT/manifest.o" -o "$OUT/CoolCat.exe" \
 -luser32 -lgdi32 -lgdiplus -lshell32 -ladvapi32 -lwinhttp -lwtsapi32 -ldwmapi \
 -lws2_32 -ldnsapi -liphlpapi -lole32 -loleaut32 -lwindowscodecs -lshlwapi -lcomdlg32 -limm32 -luuid
rm "$OUT/manifest.o"
echo "Built $OUT/CoolCat.exe"
