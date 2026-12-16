#!/bin/bash
# macOS, Homebrew webp and ffmpeg. The outputs ship on both platforms.
set -euo pipefail
cd "$(dirname "$0")"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
webp="$(brew --prefix webp)"
clang++ -std=c++17 -O2 film.cpp -o "$out/film" -framework CoreGraphics -framework CoreText -framework CoreFoundation -Wno-deprecated-declarations -I"$webp/include" -L"$webp/lib" -lwebp
clang++ -std=c++17 -O2 sound.cpp -o "$out/sound"
"$out/sound" | ffmpeg -loglevel error -f f32le -ar 48000 -ac 2 -i - -af volume=-3dB -ar 32000 -ac 1 -c:a pcm_s16le "$out/Rise.wav"
"$out/film" > "$out/Rise.ccr"
cp "$out"/Rise.* ../../Resources/
