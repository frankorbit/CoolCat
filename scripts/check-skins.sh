#!/usr/bin/env bash
# Native renderer regression and action sheets; never launches the app or changes settings.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
python3 "$ROOT/scripts/generate-coat-patterns.py" --check
# 和旧版渲染器（be51bdc）逐像素比对；旧版只改名，设置直接读 app 的 CatSettings
git -C "$ROOT" show be51bdcd8fd43fb5ac07ab330a5ac98241fad3ef:Sources/CatRenderer.swift \
 | sed -e 's/enum CatRenderer {/enum LegacyRenderer {/' -e 's/CatHitZone/LegacyCatHitZone/g' \
 > "$CHECK_DIR/LegacyRenderer.swift"
# 测试要直接摆姿势：CatPhysics 去掉 private(set) 后放进临时目录
sed 's/private(set) //' "$ROOT/Sources/CatPhysics.swift" > "$CHECK_DIR/CatPhysics.swift"
# 编译除 main.swift（app 入口）以外的全部源码：只挑几个文件编译，CatPhysics 一加新依赖就编不过
SOURCES=("$CHECK_DIR/CatPhysics.swift")
for file in "$ROOT"/Sources/*.swift; do
 case "$(basename "$file")" in main.swift|CatPhysics.swift) ;; *) SOURCES+=("$file") ;; esac
done
swiftc -swift-version 5 -suppress-warnings -module-cache-path "$CHECK_DIR/cache" \
 "${SOURCES[@]}" "$CHECK_DIR/LegacyRenderer.swift" "$ROOT/tests/skins/main.swift" -o "$CHECK_DIR/check" \
 -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
 -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI \
 -framework QuickLookThumbnailing
# 旧画法只在缺少内置资源时启用，单独校验它和当前图鉴两条路径。
mkdir -p "$CHECK_DIR/fallback"
COOLCAT_BUILTIN_PETS_DIR="$CHECK_DIR/fallback" COOLCAT_DEFAULTS_SUITE="CoolCat.Fallback.$$" \
    COOLCAT_DATA_DIR="$CHECK_DIR/data" "$CHECK_DIR/check" "${1:-$CHECK_DIR}"
bash "$ROOT/scripts/check-breed-atlas.sh" "${1:-$CHECK_DIR}/atlas"
