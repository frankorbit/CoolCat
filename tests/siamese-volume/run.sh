#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:?Specify an output directory}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 -module-cache-path "$tmp/cache" "$root"/Sources/{KeyMap,LimbSpan,Siamese*}.swift \
    "$root/tests/siamese-volume/main.swift" -o "$tmp/audit"
"$tmp/audit" "$out" "${2:-}"
