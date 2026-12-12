#!/usr/bin/env bash
# 音乐分析 Swift ↔ C++ 对照：
#   1. DSP：C++ 生成测试信号（扫频、90/120 摇摆/128/174 BPM 鼓组带底噪、静音段、100→140 变速、22.05k/44.1k/48k/96k、纯噪声），
#      真 Sources/AudioSpectrumAnalyzer.swift 的 SpectrumDSP（vDSP）和 windows/src/core/AudioSpectrumAnalyzer.hpp 按同样的块大小喂同一份样本，
#      逐块比频段、响度、鼓点、BPM、相位、置信度、能量感（compare.py，容差写在它的文件头）。
#      顺带比 vDSP 的 Hann(NORM) 窗和 FFT 功率标度。
#   2. MusicMonitor（core/MusicMonitor.hpp）的防抖 / 升级 / 通知过期 / 切歌去重 / SMTC 会话合并。
#   3. AudioSpectrumAnalyzer 门面：状态机、失败退避、静音判定、设备切换重建（假采集源，真线程）。
# 用法：bash tests/windows-core/audio/run.sh   （只能在 Mac 上跑，要 swiftc）
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
mkdir -p "$out/signals"

# Swift 不会把 a*b+c 融合成 FMA；C++ 这边关掉浮点收缩才能逐位对上
clang++ -std=c++17 -O2 -ffp-contract=off -Wall -Wextra -Werror -I "$root/windows/src/core" \
  -o "$out/audio-cpp" "$here/main.cpp"
swiftc -O -swift-version 5 -suppress-warnings -module-cache-path "$out/cache" \
  "$root/Sources/AudioSpectrumAnalyzer.swift" "$root/Sources/MusicMonitor.swift" "$here/main.swift" \
  -o "$out/audio-swift"

"$out/audio-cpp" gen "$out/signals"
"$out/audio-swift" "$out/signals" > "$out/swift.txt"
"$out/audio-cpp" dsp "$out/signals" > "$out/cpp.txt"
python3 -I "$here/compare.py" "$out/swift.txt" "$out/cpp.txt"
"$out/audio-cpp" monitor
"$out/audio-cpp" analyzer
