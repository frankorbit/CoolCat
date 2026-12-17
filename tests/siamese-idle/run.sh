#!/usr/bin/env bash
# Standalone review of poses 01–12. No app launch, network, hooks or preference changes.
# Usage: bash tests/siamese-idle/run.sh output-directory [--frames|--typing|--petting|--nuzzle|--yawn|--stretch|--look-around|--knead|--lick-paw|--look-at-tail|--slow-blink|--pat-mouse]
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:?Choose an output directory for the review frames}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 -module-cache-path "$work/cache" \
    "$root/Sources/VectorCatSkin.swift" "$root/Sources/SiameseLight.swift" "$root/Sources/LimbSpan.swift" "$root/Sources/KeyMap.swift" "$root/Sources/SiameseTyping.swift" \
    "$root/Sources/SiameseIdleMotion.swift" \
    "$root/Sources/SiameseLickPaw.swift" \
    "$root/Sources/SiameseKnead.swift" \
    "$root/Sources/SiameseLookAround.swift" \
    "$root/Sources/SiameseStretch.swift" \
    "$root/Sources/SiameseYawn.swift" "$root/Sources/SiameseNuzzle.swift" "$root/Sources/SiamesePetting.swift" "$root/Sources/SiameseIdle.swift" "$root/tests/siamese-idle/main.swift" -o "$work/review"
"$work/review" "$out" "${2:-}"
