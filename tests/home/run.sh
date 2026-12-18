#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -module-cache-path "$out/cache" Sources/HomeRules.swift Sources/HomeStore.swift tests/home/main.swift -o "$out/home"
"$out/home"
"${CXX:-c++}" -std=c++17 -I windows/src/core tests/home/windows.cpp -o "$out/windows"
"$out/windows"
