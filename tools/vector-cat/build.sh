#!/bin/bash
# Compile the app's actual drawing sources, without Swift Foundation or a DLL.
set -euo pipefail
cd "$(dirname "$0")/../.."
work="${1:?build directory}"
mkdir -p "$work"
swift="${SWIFT_FRONTEND:-swift-frontend}"
zig="${ZIG:-zig}"
headers=$("$zig" env | python3 -c 'import sys,json;print(json.load(sys.stdin)["lib_dir"]+"/include")')
python3 tools/vector-cat/prepare.py "$work/rig"
args=(-module-cache-path "$work/modules" -enable-experimental-feature Embedded
      -enable-experimental-feature Extern -Xcc -ffreestanding -Xcc "-I$headers"
      -wmo -O -parse-as-library -module-name VectorCat)
sources=("$work"/rig/*.swift tools/vector-cat/*.swift)
if [[ "${2:-}" == --native ]]; then
    "$swift" "${args[@]}" -target "$(uname -m)-apple-macosx14.0" -sdk "$(xcrun --show-sdk-path)" \
        -emit-object "${sources[@]}" -o "$work/VectorCat.o"
    exit 0
fi
"$swift" "${args[@]}" -target x86_64-unknown-none-elf -emit-ir "${sources[@]}" -o "$work/rig.ll"
# The freestanding x64 stdlib uses LP64. Our boundary contains only pointers,
# doubles and int32_t. Have LLVM lower all calls with the Windows x64 ABI.
# Pair aligned allocations with _aligned_free only inside this module.
sed -e 's/@posix_memalign(/@vc_alloc(/g' -e 's/@free(/@vc_free(/g' \
    -e 's/@arc4random_buf(/@vc_random(/g' "$work/rig.ll" > "$work/win.ll"
"${CLANG:-clang}" -target x86_64-w64-windows-gnu -Wno-override-module -O2 -c "$work/win.ll" -o "$work/VectorCat.obj"
