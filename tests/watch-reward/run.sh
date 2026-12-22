#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
out=${1:?pass a temporary output directory}
mkdir -p "$out"
out=$(cd "$out" && pwd)
clang++ -std=c++17 -I windows/src/core -I shared/Arcade tests/shortcuts/layout.cpp -o "$out/layout"
"$out/layout"
"$out/layout" seeded
ln -sfn "$PWD/Resources/PaperKit" "$out/PaperKit"
sources=()
for file in Sources/*.swift; do
    if [[ $file != Sources/main.swift ]]; then sources+=("$file"); fi
done
swiftc -I shared/Arcade -swift-version 5 -suppress-warnings -j 5 "${sources[@]}" tests/watch-reward/main.swift -o "$out/watch" \
    -framework AppKit -framework Metal -framework CoreGraphics -framework QuartzCore -framework IOKit \
    -framework CoreAudio -framework CoreMediaIO -framework Accelerate -framework ApplicationServices \
    -framework SwiftUI -framework QuickLookThumbnailing -framework Security
COOLCAT_DATA_DIR="$out/local" COOLCAT_BUILTIN_PETS_DIR="$PWD/Resources/pets" "$out/watch" "$out"
