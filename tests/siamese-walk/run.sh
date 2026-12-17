#!/usr/bin/env bash
# Review the walking preview without launching the app or sending a visit.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:?Choose an output directory for the review frames}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swiftc -O -swift-version 5 -module-cache-path "$work/cache" \
    "$root/Sources/VectorCatSkin.swift" "$root/Sources/SiameseLight.swift" "$root/Sources/SiameseWalk.swift" "$root/Sources/SiameseWalkArt.swift" \
    "$root/tests/siamese-walk/main.swift" -o "$work/review"
"$work/review" "$out" "${2:-}"
