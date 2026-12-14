#!/usr/bin/env bash
# macOS: exercise the real offscreen window with bundled artwork and no running pet or network.
# Pass a directory to retain the rendered frames for visual comparison.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
frames="${1:-$work/frames}"
app="$work/Review.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$frames"
cp -R "$root/Resources/PaperKit" "$app/Resources/"
swiftc -swift-version 5 -module-cache-path "$work/cache" \
    "$root/Sources/PaperArt.swift" "$root/Sources/PaperLetter.swift" \
    "$root/Sources/VisitBubbleWindow.swift" "$root/Sources/VisitLetterImage.swift" \
    "$root/tests/paper/main.swift" -o "$app/MacOS/Review"
"$app/MacOS/Review" "$frames"
