#!/usr/bin/env bash
# Isolated, deterministic rendering. Pass --frames for the 60 fps clip.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:?Choose an output directory for the review frames}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swiftc -O -swift-version 5 -module-cache-path "$work/cache" \
    "$root/Sources/VectorCatSkin.swift" "$root/Sources/SiameseLight.swift" "$root/Sources/LimbSpan.swift" "$root/Sources/SiameseWalk.swift" "$root/Sources/SiameseWalkArt.swift" \
    "$root/Sources/SiameseRun.swift" "$root/Sources/SiameseRunArt.swift" \
    "$root/Sources/SiameseActions.swift" "$root/Sources/SiameseActionArt.swift" \
    "$root/tests/siamese-actions/main.swift" -o "$work/review"
"$work/review" "$out" "${2:-}"
