#!/bin/bash
# Build a static Windows x64 release on macOS with Zig 0.13.0.
# ZIG=/path/to/zig LIBWEBP_ARCHIVE=/path/to/libwebp-1.6.0.tar.gz bash scripts/package-windows.sh [destination]
set -euo pipefail
cd "$(dirname "$0")/.."
Z="${ZIG:-zig}"
out="${1:-$PWD/dist}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
src="$work/libwebp-1.6.0"
archive="${LIBWEBP_ARCHIVE:-$work/webp.tgz}"
if [[ ! -f "$archive" ]]; then
    curl -fsSL https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0.tar.gz -o "$work/webp.tgz"
    archive="$work/webp.tgz"
fi
echo "e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564  $archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$work"
(
    cd "$src"
    dsp=()
    for file in src/dsp/{alpha_processing,cpu,dec,dec_clip_tables,filters,lossless,rescaler,upsampling,yuv}{,_sse2,_sse41}.c; do
        if [[ -f "$file" ]]; then dsp+=("$file"); fi
    done
    "$Z" build-lib -target x86_64-windows-gnu -O ReleaseFast -lc -I. -Isrc -femit-bin="$work/webp.lib" \
      src/dec/*.c "${dsp[@]}" src/utils/{bit_reader_utils,color_cache_utils,filters_utils,huffman_utils,quant_levels_dec_utils,random_utils,rescaler_utils,thread_utils,utils,palette}.c
)
bash tools/vector-cat/build.sh "$work"
python3 tools/windows-pack/breaker.py "$work"
python3 tools/windows-pack/resource.py "$work/CoolCat.res"
"$Z" c++ -DCOOLCAT_VECTOR -DCOOLCAT_WEBP -I"$src/src" -I"$work/WebView2SDK" -target x86_64-windows-gnu -std=c++17 -O2 -g0 -DUNICODE -D_UNICODE \
    -U_WIN32_WINNT -D_WIN32_WINNT=0x0A00 -DWINVER=0x0A00 -c -o "$work/CoolCat.obj" windows/src/main.cpp
"$Z" c++ -target x86_64-windows-gnu -O2 -s -municode -mwindows -Wl,--subsystem,windows \
    "$work/CoolCat.obj" "$work/VectorCat.obj" "$work/webp.lib" "$work/CoolCat.res" -o "$work/CoolCat.exe" \
    -lbcrypt -luser32 -lgdi32 -lgdiplus -lshell32 -ladvapi32 -lwinhttp -lwtsapi32 -ldwmapi -lws2_32 -ldnsapi -liphlpapi \
    -lole32 -loleaut32 -lwindowscodecs -lshlwapi -lcomdlg32 -limm32 -luuid -lwinmm
python3 tools/windows-pack/package.py "$work/CoolCat.exe" "$out"
