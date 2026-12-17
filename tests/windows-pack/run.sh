#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
folder="${1:?review directory}"
mkdir -p "$folder"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
webp=$(brew --prefix webp)
bash tools/vector-cat/build.sh "$dir" --native
clang++ -std=c++17 -O1 -Wall -Wextra -Werror -I"$webp/include" -L"$webp/lib" -lwebp \
    tests/windows-pack/main.cpp "$dir/VectorCat.o" -framework ApplicationServices \
    -framework CoreText -framework ImageIO -o "$dir/check"
pack() {
    python3 -c 'import json,sys; d=sys.argv[1]; print(d+"/"+json.load(open(d+"/index.json"))[sys.argv[2]]["sha256"]+".ccpack")' "$1" "$2"
}
for id in siamese-v2 calico-v2; do
    mkdir -p "$folder/$id"
    COOLCAT_DATA_DIR="$dir/data" "$dir/check" "$(pack Resources/VisitPacks "$id")" \
        "$(pack Resources/ArenaPacks "$id")" "$id" "$folder/$id"
done
mkdir -p "$folder/tiger-v2"
COOLCAT_DATA_DIR="$dir/data" "$dir/check" - - tiger-v2 "$folder/tiger-v2"
if cmp -s "$folder/siamese-v2/rest.png" "$folder/calico-v2/rest.png"; then
    echo "Expected different coat colors" >&2
    exit 1
fi
