#!/usr/bin/env bash
# macOS pixel regression against the upstream renderer before the eyelid fix; no app is launched.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
python3 - "$ROOT" "$CHECK_DIR" <<'PY'
from pathlib import Path
import subprocess, sys
root, out = map(Path, sys.argv[1:])
# 闭眼程度改由测试直接给（testEyeClosure）
physics = (root/'Sources/CatPhysics.swift').read_text()
a = physics.index('        let petClose', physics.index('var effectiveEyeClosure'))
b = physics.index('\n    }', a)
(out/'CatPhysics.swift').write_text(physics[:a]+'        return testEyeClosure'+physics[b:])
# 现在的渲染器只放开 drawEye3D；旧版（073bc6d）改名后一起编译，逐像素比对
current = (root/'Sources/CatRenderer.swift').read_text()
(out/'CatRenderer.swift').write_text(current.replace('private static func drawEye3D', 'static func drawEye3D'))
original = subprocess.check_output(['git','-C',str(root),'show','073bc6d97c76a99db72a0eb103a2bd3245fe1ab1:Sources/CatRenderer.swift'], text=True)
original = original.replace('enum CatRenderer {','enum OriginalRenderer {').replace('private static func drawEye3D','static func drawEye3D')
(out/'OriginalRenderer.swift').write_text(original.replace('CatHitZone','OriginalCatHitZone'))
PY
# 编译除 main.swift（app 入口）以外的全部源码：只挑几个文件编译，CatPhysics 一加新依赖就编不过
SOURCES=("$CHECK_DIR/CatPhysics.swift" "$CHECK_DIR/CatRenderer.swift")
for file in "$ROOT"/Sources/*.swift; do
    case "$(basename "$file")" in main.swift|CatPhysics.swift|CatRenderer.swift) ;; *) SOURCES+=("$file") ;; esac
done
swiftc -I "$ROOT/shared/Arcade" -swift-version 5 -suppress-warnings -module-cache-path "$CHECK_DIR/cache" \
    "${SOURCES[@]}" "$CHECK_DIR/OriginalRenderer.swift" "$ROOT/tests/eye-closure/main.swift" -o "$CHECK_DIR/check" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
    -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI \
    -framework QuickLookThumbnailing
"$CHECK_DIR/check"
