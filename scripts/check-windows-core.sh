#!/usr/bin/env bash
# Windows 版公共层（windows/src/core）在 Mac 上的测试，不启动 app：
#   1. 画布语义：和直接调 CoreGraphics 逐像素比
#   3. 漫游逻辑：Swift 和 C++ 跑同样的脚本，逐行比状态（tests/windows-core/roam）
#   2. 渲染器：C++ 渲染器和 Swift 渲染器画 tests/windows-core/scenarios.txt 里的场景，逐像素比
#   4. 满屏溜达的侧身小猫：两边的 drawWalker 画 tests/windows-core/walker-scenarios.txt 里的姿势，逐像素比
#   5. 串门带话的三种窗口：Swift 真视图和 VisitBubbleArt / VisitNoteArt / VisitUrgentArt 画 tests/windows-core/visit-scenarios.txt，逐像素比
#   6. 小本本、客人猫的互动特效、打架烟尘：两边画 tests/windows-core/visit-art-scenarios.txt，逐像素比
#   7. 串门互动的纯逻辑：Swift 和 C++ 跑同样的调用，逐行比结果（tests/windows-core/visits）
#   8. 陪你干活的纯逻辑和 JSON：Swift 和 C++ 跑同样的调用，逐行 / 逐字节比（tests/windows-core/agents）
# 用法：scripts/check-windows-core.sh [不一致时存图的目录]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
OUT="${1:-$CHECK_DIR/out}"
mkdir -p "$OUT"
python3 "$ROOT/scripts/generate-builtin-pets.py" --check

# Swift 参考图：和全部 Sources 一起编（除了 app 入口 main.swift）；CatPhysics 去掉 private(set) 好摆姿势
sed 's/private(set) //' "$ROOT/Sources/CatPhysics.swift" > "$CHECK_DIR/CatPhysics.swift"
# 小本本的手写体（手札体 / 翩翩体 / 系统圆体）换成系统字体：Windows 上只有系统字体，C++ 的 NotebookArt::hand 也是，
# 两边字的度量一样，排版才对得上（其余一行不改）
sed -e 's/let names = bold ? \["HannotateSC-W7", "HanziPenSC-W5"\] : \["HannotateSC-W5", "HanziPenSC-W3"\]/let names: [String] = []/' \
    -e 's/return base\.fontDescriptor\.withDesign(\.rounded)\.flatMap { NSFont(descriptor: \$0, size: size) } ?? base/return base/' \
    "$ROOT/Sources/NotebookArt.swift" > "$CHECK_DIR/NotebookArt.swift"
grep -q 'let names: \[String\] = \[\]' "$CHECK_DIR/NotebookArt.swift" && grep -q '^        return base$' "$CHECK_DIR/NotebookArt.swift" \
    || { echo "NotebookArt.hand() 改了：更新 check-windows-core.sh 里换字体的 sed"; exit 1; }
SOURCES=("$CHECK_DIR/CatPhysics.swift" "$CHECK_DIR/NotebookArt.swift")
for file in "$ROOT"/Sources/*.swift; do
    case "$(basename "$file")" in main.swift|CatPhysics.swift|NotebookArt.swift) ;; *) SOURCES+=("$file") ;; esac
done
swiftc -I "$ROOT/shared/Arcade" -swift-version 5 -suppress-warnings -module-cache-path "$CHECK_DIR/cache" \
    "${SOURCES[@]}" "$ROOT/tests/windows-core/swift-golden/main.swift" "$ROOT/tests/windows-core/swift-golden/visit.swift" \
    "$ROOT/tests/windows-core/swift-golden/visit-art.swift" \
    -o "$CHECK_DIR/golden" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
    -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI \
    -framework QuickLookThumbnailing
(cd "$ROOT" && COOLCAT_DATA_DIR="$CHECK_DIR/data" "$CHECK_DIR/golden" tests/windows-core/scenarios.txt "$CHECK_DIR/swift" \
    tests/windows-core/walker-scenarios.txt tests/windows-core/visit-scenarios.txt tests/windows-core/visit-art-scenarios.txt)

clang++ -std=c++17 -Wall -Wextra -Werror -O1 "$ROOT/tests/windows-core/main.cpp" -o "$CHECK_DIR/check" \
    -framework ApplicationServices -framework CoreText -framework ImageIO
"$CHECK_DIR/check" "$OUT" "$ROOT/tests/windows-core/scenarios.txt" "$CHECK_DIR/swift" \
    "$ROOT/tests/windows-core/walker-scenarios.txt" "$ROOT/tests/windows-core/visit-scenarios.txt" \
    "$ROOT/tests/windows-core/visit-art-scenarios.txt"

# 漫游逻辑：Swift 和 C++ 跑同一组脚本，逐行比状态
bash "$ROOT/tests/windows-core/roam/run.sh"

# 串门互动的纯逻辑：Swift 和 C++ 跑同一组调用，逐行比结果
bash "$ROOT/tests/windows-core/visits/run.sh"

# 音乐：频谱 / 鼓点 / 速度分析 Swift(vDSP) ↔ C++ 逐块对照，MusicMonitor 与分析器门面的逻辑测试
bash "$ROOT/tests/windows-core/audio/run.sh"

# 陪你干活（Claude / Codex hook、状态文件与 ctl 命令行、番茄钟、开会、踢文件）的纯逻辑：Swift 和 C++ 跑同一组调用，
# 逐行比结果；hook 配置文件、状态 JSON、ctl 的输出逐字节比（tests/windows-core/agents）
bash "$ROOT/tests/windows-core/agents/run.sh"

# 串门状态机：Swift 的 VisitCompanion 和 C++ 移植跑同一套剧本（假网络、假时钟），逐行比
bash "$ROOT/tests/windows-core/visit-companion/run.sh"
