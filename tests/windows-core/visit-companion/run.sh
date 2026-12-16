#!/usr/bin/env bash
# VisitCompanion（串门的 App 这一侧）Swift ↔ C++ 逻辑对照：真的 Sources/VisitCompanion*.swift 和
# windows/src/win/VisitCompanion*.hpp（VisitCompanionT<P>）各接一套假网络、假时钟，跑同一串调用
# （敲门 / 来吧 / 婉拒 / 应门 / 进门 / 叫回来 / 走了 / 已读 / 遇到了事 / 打了架、超时、拴绳、打架、陪玩的玩伴），
# 逐行比发出去的消息、冒的气泡和状态（文字一字不差，数字差 0.05 以内）。
# 用法：bash tests/windows-core/visit-companion/run.sh   （只能在 Mac 上跑，要 swiftc）
# Swift 那边的「最小桩」：
#   · Sources/VisitNetwork.swift 换成 VisitNetworkStub.swift（同样的公开接口，消息打印出来、不连网）
#   · main.swift 里声明的 CACurrentMediaTime() 遮住 QuartzCore 的（假时钟）
#   · CatRoam.swift 去掉 isHome / pos / surfaceID 的 private(set)，好把客人猫直接摆在地上（不跑漫游：两边随机数不同）
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

sed -e 's/private(set) var isHome = true/var isHome = true/' \
    -e 's/private(set) var pos: CGPoint = .zero/var pos: CGPoint = .zero/' \
    -e 's/private(set) var surfaceID: Int?/var surfaceID: Int?/' \
    "$root/Sources/CatRoam.swift" > "$out/CatRoam.swift"
grep -q '^    var isHome = true' "$out/CatRoam.swift" && grep -q '^    var pos: CGPoint = .zero' "$out/CatRoam.swift" \
    || { echo "CatRoam.swift 改了：更新 visit-companion/run.sh 里去掉 private(set) 的 sed"; exit 1; }
sources=("$out/CatRoam.swift")
for file in "$root"/Sources/*.swift; do
    case "$(basename "$file")" in main.swift|VisitNetwork.swift|CatRoam.swift) ;; *) sources+=("$file") ;; esac
done
swiftc -I "$root/shared/Arcade" -swift-version 5 -suppress-warnings -module-cache-path "$out/cache" "${sources[@]}" \
    "$here/VisitNetworkStub.swift" "$here/main.swift" -o "$out/visit-companion-swift" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
    -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI \
    -framework QuickLookThumbnailing -framework Network
clang++ -std=c++17 -O1 -Wall -Wextra -Werror -I "$root/windows/src/core" -o "$out/visit-companion-cpp" "$here/main.cpp"

(cd "$root" && COOLCAT_DATA_DIR="$out/data" "$out/visit-companion-swift" > "$out/swift.txt")
# 测试改了偏好设置（门的模式、名字……）：清掉这个测试程序自己的偏好域
defaults delete visit-companion-swift >/dev/null 2>&1 || true
rm -f "$HOME/Library/Preferences/visit-companion-swift.plist"
"$out/visit-companion-cpp" > "$out/cpp.txt"
python3 -I "$here/../roam/compare.py" "$out/swift.txt" "$out/cpp.txt"
