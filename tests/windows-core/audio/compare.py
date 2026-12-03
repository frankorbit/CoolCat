#!/usr/bin/env python3
"""对比 Swift（真 SpectrumDSP + vDSP）和 C++（core/AudioSpectrumAnalyzer.hpp）逐块打印的分析结果。

容差（理由见 tests/windows-core/audio/README 段落，写在 run.sh 头部）：
  - 窗：绝对 2.5e-7（≤ 2 ulp；vDSP 用 float 算 cos，C++ 用 double 算完再转 float）
  - FFT 功率：1e-4 × 该谱最大值（vDSP 是 float 运算，C++ 是 double）
  - 频段 / level / bass / 置信度：绝对 1e-3（都是 0..1）
  - arousal / rhythmStrength：绝对 1e-2。它们是约 2~4 秒的慢平滑量，只在"起音包络局部最大"时更新一步；
    没有瞬态的信号（扫频）上包络只有 1e-7 量级的 log 抖动，0 和 1e-7 谁大由浮点末位决定，
    多/少一次更新就差约 hop/4s ≈ 0.5%。鼓点本身（要过阈值）不受影响，逐块完全一致
  - bpm：相对 1e-3；secondsSinceBeat：绝对 2e-3 秒（远小于一个 hop ≈ 21ms）
  - 鼓点：每个信号逐块比 beatSerial 和"本块有鼓点"，必须完全一致
  - tempoDebug：拆出里面的数字按 bpm 1e-3 / 得分 0.011 比（打印时已四舍五入到 0.01）
用法：compare.py swift.txt cpp.txt
"""
import math
import re
import sys

BAND_TOL = 1e-3
SLOW_TOL = 1e-2
BPM_REL = 1e-3
PHASE_TOL = 2e-3


def num(text):
    return None if text == "nil" else float(text)


def main():
    swift_lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
    cpp_lines = open(sys.argv[2], encoding="utf-8").read().splitlines()
    if len(swift_lines) != len(cpp_lines):
        print(f"line count differs: swift {len(swift_lines)} vs c++ {len(cpp_lines)}")
        return 1

    failures = []
    worst = {"window": 0.0, "power": 0.0, "bands": 0.0, "scalars": 0.0, "slow": 0.0, "bpm": 0.0, "phase": 0.0}
    per_signal = {}

    for line_no, (s, c) in enumerate(zip(swift_lines, cpp_lines), 1):
        sf, cf = s.split(" "), c.split(" ")
        if sf[0] in ("window", "power"):
            sv = [float(x) for x in sf[2:]]
            cv = [float(x) for x in cf[2:]]
            if len(sv) != len(cv):
                failures.append(f"{sf[0]} {sf[1]}: length differs")
                continue
            if sf[0] == "window":
                err = max(abs(a - b) for a, b in zip(sv, cv))
                worst["window"] = max(worst["window"], err)
                if err > 2.5e-7:
                    failures.append(f"window {sf[1]}: abs err {err:.3g}")
            else:
                # 第 0 项是打包的 DC + Nyquist：分析里被清零，只对 1..n/2-1 比
                scale = max(sv[1:])
                err = max(abs(a - b) for a, b in zip(sv[1:], cv[1:])) / scale
                worst["power"] = max(worst["power"], err)
                if err > 1e-4:
                    failures.append(f"power {sf[1]}: err/max {err:.3g}")
            continue

        name = sf[0]
        stats = per_signal.setdefault(name, {"chunks": 0, "beats": 0, "bpm": None, "conf": 0.0, "mismatch": 0})
        stats["chunks"] += 1
        bar_s, bar_c = s.index(" | "), c.index(" | ")
        sv, cv = s[:bar_s].split(" "), c[:bar_c].split(" ")
        dbg_s, dbg_c = s[bar_s + 3:], c[bar_c + 3:]
        where = f"line {line_no} {name} chunk {sv[1]}"

        def fail(msg):
            stats["mismatch"] += 1
            if len(failures) < 40:
                failures.append(f"{where}: {msg}")

        # 0 name 1 chunk 2 samples 3 beat 4 serial 5 bpm 6 level 7 bass 8 conf 9 since 10 arousal 11 rhythm 12 delay 13.. bands
        if sv[2] != cv[2]:
            fail("samples differ")
        if sv[3] != cv[3] or sv[4] != cv[4]:
            fail(f"beat {sv[3]}/{sv[4]} vs {cv[3]}/{cv[4]}")
        stats["beats"] = int(sv[4])
        bs, bc = num(sv[5]), num(cv[5])
        if (bs is None) != (bc is None):
            fail(f"bpm {sv[5]} vs {cv[5]}")
        elif bs is not None:
            rel = abs(bs - bc) / bs
            worst["bpm"] = max(worst["bpm"], rel)
            if rel > BPM_REL:
                fail(f"bpm {bs} vs {bc}")
            stats["bpm"] = bs
        ps, pc = num(sv[9]), num(cv[9])
        if (ps is None) != (pc is None):
            fail(f"secondsSinceBeat {sv[9]} vs {cv[9]}")
        elif ps is not None:
            # 相位是对拍长取模的：跨过 0 时两边可能一个在 0 附近、一个在拍长附近
            beat_len = 60.0 / bs if bs else 1.0
            d = abs(ps - pc)
            d = min(d, abs(d - beat_len))
            worst["phase"] = max(worst["phase"], d)
            if d > PHASE_TOL:
                fail(f"secondsSinceBeat {ps} vs {pc}")
        for idx in (6, 7, 8):
            d = abs(float(sv[idx]) - float(cv[idx]))
            worst["scalars"] = max(worst["scalars"], d)
            if d > BAND_TOL:
                fail(f"field {idx} {sv[idx]} vs {cv[idx]}")
        for idx in (10, 11):
            d = abs(float(sv[idx]) - float(cv[idx]))
            worst["slow"] = max(worst["slow"], d)
            if d > SLOW_TOL:
                fail(f"field {idx} {sv[idx]} vs {cv[idx]}")
        stats["conf"] = float(sv[8])
        if sv[12] != cv[12]:
            fail("analysisDelay differs")
        for i, (a, b) in enumerate(zip(sv[13:], cv[13:])):
            d = abs(float(a) - float(b))
            worst["bands"] = max(worst["bands"], d)
            if d > BAND_TOL:
                fail(f"band {i} {a} vs {b}")
        # tempoDebug：结构一致，数字在容差内
        ns = re.findall(r"-?\d+(?:\.\d+)?", dbg_s)
        nc = re.findall(r"-?\d+(?:\.\d+)?", dbg_c)
        if re.sub(r"-?\d+(?:\.\d+)?", "#", dbg_s) != re.sub(r"-?\d+(?:\.\d+)?", "#", dbg_c) or len(ns) != len(nc):
            fail(f"tempoDebug '{dbg_s}' vs '{dbg_c}'")
        else:
            for a, b in zip(ns, nc):
                fa, fb = float(a), float(b)
                tol = max(0.011, abs(fa) * BPM_REL) if "." in a else max(1.0, abs(fa) * BPM_REL)
                if abs(fa - fb) > tol:
                    fail(f"tempoDebug '{dbg_s}' vs '{dbg_c}'")
                    break

    print("signal              chunks  beats   bpm     conf  mismatches")
    for name, st in per_signal.items():
        bpm = f"{st['bpm']:.2f}" if st["bpm"] is not None else "-"
        print(f"{name:<18} {st['chunks']:>7} {st['beats']:>6} {bpm:>7} {st['conf']:>7.2f}  {st['mismatch']}")
    print("worst: " + ", ".join(f"{k}={v:.3g}" for k, v in worst.items()))
    if failures:
        print("\n".join(failures))
        print("AUDIO DSP PARITY: FAILED")
        return 1
    print("AUDIO DSP PARITY: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
