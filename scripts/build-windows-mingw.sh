#!/usr/bin/env bash
# 在 Mac 上用 mingw-w64 交叉编译 Windows 版（检查能不能编过、给 Windows 机器试用）。
# 正式包以 CI 上 MSVC 编的为准（windows/build.bat）。需要先 brew install mingw-w64。
# 用法：scripts/build-windows-mingw.sh [输出的 exe 路径]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/windows/CoolCat.exe}"
command -v x86_64-w64-mingw32-g++ >/dev/null || { echo "[ERROR] 没找到 mingw-w64：brew install mingw-w64" >&2; exit 1; }
python3 "$ROOT/tools/windows-pack/breaker.py" "$(dirname "$OUT")"
RES_DIR="$(mktemp -d)"
trap 'rm -f "$RES_DIR/PaperIcons.o"; rmdir "$RES_DIR"' EXIT
(cd "$ROOT/windows" && x86_64-w64-mingw32-windres PaperIcons.rc -O coff -o "$RES_DIR/PaperIcons.o")
x86_64-w64-mingw32-g++ -I"$(dirname "$OUT")/WebView2SDK" -std=c++17 -O2 -mwindows -municode -DUNICODE -D_UNICODE \
    -D_WIN32_WINNT=0x0A00 -DWINVER=0x0A00 -static -Wall \
    "$ROOT/windows/src/main.cpp" "$RES_DIR/PaperIcons.o" -o "$OUT" \
    -luser32 -lgdi32 -lgdiplus -lshell32 -ladvapi32 -lwinhttp -lwtsapi32 -ldwmapi -lws2_32 -ldnsapi -liphlpapi -lole32 -loleaut32 -lwindowscodecs -lshlwapi -lcomdlg32 -limm32 -luuid -lwinmm
echo "==> $OUT"
