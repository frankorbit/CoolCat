#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
swiftc "$ROOT/Sources/CatRoam.swift" "$ROOT/tests/roam-gaze/main.swift" -o "$CHECK_DIR/check"
"$CHECK_DIR/check"
