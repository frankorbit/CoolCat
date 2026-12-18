#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
python3 tools/bundle-breaker.py "$out/Breaker/index.html"
swiftc -swift-version 5 Sources/BreakerWindow.swift tests/breaker/main.swift -o "$out/smoke"
"$out/smoke"
