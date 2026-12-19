#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:?Specify an output directory}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# This standalone art audit has no application, arena or network runtime.
sources=("$root"/Sources/{KeyMap,LimbSpan,VectorCatSkin}.swift)
for file in "$root"/Sources/Siamese*.swift; do
    case "${file##*/}" in
        SiameseArena*.swift|SiameseDress.swift|SiameseReactions.swift|SiamesePet.swift) continue ;;
    esac
    sources+=("$file")
done
swiftc -j 4 -swift-version 5 -module-cache-path "$tmp/cache" "${sources[@]}" \
    "$root/tests/siamese-volume/main.swift" -o "$tmp/audit"
"$tmp/audit" "$out" "${2:-}"
