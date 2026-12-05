#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
xcrun swiftc -swift-version 5 -module-cache-path "$CHECK_DIR/cache" \
    "$ROOT/Sources/CatRoam.swift" "$ROOT/Sources/VisitProtocol.swift" \
    "$ROOT/Sources/VisitNetwork.swift" "$ROOT/Sources/CloudVisitClient.swift" \
    "$ROOT/Sources/VisitChat.swift" "$ROOT/tests/chat/Support.swift" \
    "$ROOT/tests/chat/main.swift" -o "$CHECK_DIR/check" \
    -framework AppKit -framework CoreGraphics -framework Foundation \
    -framework Security -framework Network -framework Combine -framework QuartzCore
"$CHECK_DIR/check" --chat-tests
