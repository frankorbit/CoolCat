#!/usr/bin/env bash
# 漫游逻辑 Swift ↔ C++ 行为对照：两边各跑同一组脚本（5 个场景 × 16000 步，步长 1/64 秒），逐行比输出。
# 用法：bash tests/windows-core/roam/run.sh   （在仓库根目录或任何地方都行；只能在 Mac 上跑，要 swiftc）
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
out="${TMPDIR:-/tmp}/coolcat-roam-parity"
mkdir -p "$out"

swiftc -O -o "$out/roam-swift" \
  "$root/Sources/CatRoam.swift" "$root/Sources/Trinkets.swift" "$root/Sources/Snowpack.swift" \
  "$here/main.swift"
clang++ -std=c++17 -O2 -Wall -Wextra -Werror -I "$root/windows/src/core" -o "$out/roam-cpp" "$here/main.cpp"

"$out/roam-swift" > "$out/swift.txt"
"$out/roam-cpp" > "$out/cpp.txt"
python3 -I "$here/compare.py" "$out/swift.txt" "$out/cpp.txt"
