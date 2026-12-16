#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
folder="${1:?review directory}"
mkdir -p "$folder"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
webp=$(brew --prefix webp)
clang++ -std=c++17 -O1 -Wall -Wextra -Werror -I"$webp/include" -L"$webp/lib" -lwebp tests/windows-pack/main.cpp -framework ApplicationServices -framework CoreText -framework ImageIO -o "$dir/check"
pack() {
  python3 -c 'import json,sys; d=sys.argv[1]; print(d+"/"+json.load(open(d+"/index.json"))["siamese-v2"]["sha256"]+".ccpack")' "$1"
}
COOLCAT_DATA_DIR="$dir/data" "$dir/check" "$(pack Resources/VisitPacks)" "$(pack Resources/ArenaPacks)" "${2:-Resources/Windows/Siamese.ccpack}" "$folder"
