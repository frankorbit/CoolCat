#pragma once
// 从 Sources/AudioSpectrumAnalyzer.swift 翻译：SpectrumDSP（频段、鼓点、速度、相位、能量感，逐行对照）和
// AudioSpectrumAnalyzer（对外门面：状态机、静音判定、失败退避重试、线程模型）。
// AudioSpectrumSnapshot 早先已单独翻译在 AudioSpectrumSnapshot.hpp。
//
// 和 Swift 的差别：
// - vDSP → RealFFT（见下方说明，幅度标度和 vDSP_fft_zrip 一致）；vDSP_rmsqv / svesq / dotpr 用 double 累加再转 float，
//   和 vDSP 的累加顺序不同，结果差在 float 的末一两位（tests/windows-core/audio 对照过）。
// - CoreAudio tap（SystemAudioTap）是平台代码：抽象成 AudioCaptureSource，Windows 用 WASAPI loopback（win/AudioLoopbackWin.hpp）。
//   Windows 的 loopback 抓的是整个默认输出设备的混音，而不是只 tap 音乐 App 的进程（Win10 1809 没有进程级 loopback）。
// - DispatchQueue.main → 内部主线程队列，由 UI 线程每帧调 pumpMainThread() 执行；controlQueue → SerialQueue（一个工作线程）；
//   ioQueue → 采集源自己的采集线程（process() 在那里跑，ioMutex 保证和重建互斥）。
// - os.Logger → log 回调（Windows 上接 OutputDebugString）。
// - 没有 `shared` 单例：由平台门面（win/MusicWin.hpp）持有一个实例，构造时传入采集源。
//
// 编译注意：Swift 不会把 a * b + c 融合成 FMA；在 ARM64 上用 clang 编时要加 -ffp-contract=off 才能和 Swift 逐位一致
// （x86-64 的 MSVC / mingw 默认不融合）。
#include <algorithm>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <utility>
#include <vector>
#include "AudioSpectrumSnapshot.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - FFT（替代 vDSP_fft_zrip）

/// 实数 FFT：n 点实数输入 → n/2 个频点的功率。
///
/// 标度和 Swift 用的 vDSP 调用链完全一致：
/// `vDSP_ctoz` 打包 → `vDSP_fft_zrip(FFT_FORWARD)` → `vDSP_zvmags`。vDSP 的实数正变换输出是数学 DFT 的 **2 倍**，
/// 所以 `power[k] = |2·X[k]|² = 4·|X[k]|²`（k = 1 … n/2-1，X[k] = Σ x[t]·e^{-2πikt/n}）；
/// `power[0]` 是打包在一起的 DC 和 Nyquist：`(2·X[0])² + (2·X[n/2])²`（Swift 随后把它清零）。
/// 实现：n/2 点复数基 2 FFT（偶数样本作实部、奇数样本作虚部）再拆分成实数谱，全程 double，最后转 float。
class RealFFT {
public:
    explicit RealFFT(int log2n) : n_(1 << log2n), half_(n_ / 2) {
        // n/2 点复数 FFT 的旋转因子 e^{-2πij/(n/2)}，以及实数拆分用的 e^{-2πik/n}
        twiddle_.resize(static_cast<size_t>(half_ / 2));
        for (int j = 0; j < half_ / 2; ++j) {
            const double angle = -2.0 * kPi * j / half_;
            twiddle_[static_cast<size_t>(j)] = {std::cos(angle), std::sin(angle)};
        }
        split_.resize(static_cast<size_t>(half_));
        for (int k = 0; k < half_; ++k) {
            const double angle = -2.0 * kPi * k / n_;
            split_[static_cast<size_t>(k)] = {std::cos(angle), std::sin(angle)};
        }
        // 位反转下标
        bitReverse_.resize(static_cast<size_t>(half_));
        int bits = 0;
        while ((1 << bits) < half_) ++bits;
        for (int i = 0; i < half_; ++i) {
            int r = 0;
            for (int b = 0; b < bits; ++b) {
                if (i & (1 << b)) r |= 1 << (bits - 1 - b);
            }
            bitReverse_[static_cast<size_t>(i)] = r;
        }
        re_.resize(static_cast<size_t>(half_));
        im_.resize(static_cast<size_t>(half_));
    }

    int size() const { return n_; }

    /// input：n 个样本；power：n/2 个输出（标度见类注释）
    void powerSpectrum(const float* input, float* power) {
        // 打包：z[m] = x[2m] + i·x[2m+1]，按位反转顺序放好
        for (int m = 0; m < half_; ++m) {
            const size_t dst = static_cast<size_t>(bitReverse_[static_cast<size_t>(m)]);
            re_[dst] = static_cast<double>(input[2 * m]);
            im_[dst] = static_cast<double>(input[2 * m + 1]);
        }
        // 迭代蝶形
        for (int len = 2; len <= half_; len <<= 1) {
            const int step = half_ / len;
            const int halfLen = len / 2;
            for (int start = 0; start < half_; start += len) {
                for (int j = 0; j < halfLen; ++j) {
                    const Complex& w = twiddle_[static_cast<size_t>(j * step)];
                    const size_t a = static_cast<size_t>(start + j);
                    const size_t b = a + static_cast<size_t>(halfLen);
                    const double tr = re_[b] * w.re - im_[b] * w.im;
                    const double ti = re_[b] * w.im + im_[b] * w.re;
                    re_[b] = re_[a] - tr;
                    im_[b] = im_[a] - ti;
                    re_[a] += tr;
                    im_[a] += ti;
                }
            }
        }
        // 拆分：X[k] = E[k] + W^k·O[k]，E = (Z[k] + conj Z[M-k]) / 2，O = (Z[k] - conj Z[M-k]) / 2i
        {
            const double x0 = re_[0] + im_[0];  // X[0]
            const double xn = re_[0] - im_[0];  // X[n/2]
            power[0] = static_cast<float>(4.0 * (x0 * x0 + xn * xn));
        }
        for (int k = 1; k < half_; ++k) {
            const size_t a = static_cast<size_t>(k);
            const size_t b = static_cast<size_t>(half_ - k);
            const double er = 0.5 * (re_[a] + re_[b]);
            const double ei = 0.5 * (im_[a] - im_[b]);
            const double orr = 0.5 * (im_[a] + im_[b]);
            const double oi = -0.5 * (re_[a] - re_[b]);
            const Complex& w = split_[a];
            const double xr = er + w.re * orr - w.im * oi;
            const double xi = ei + w.re * oi + w.im * orr;
            power[k] = static_cast<float>(4.0 * (xr * xr + xi * xi));
        }
    }

    /// vDSP_hann_window(…, vDSP_HANN_NORM)：w[i] = √(2/3)·(1 − cos(2πi/n))（实测：普通 Hann 的 1.63299 倍）
    static std::vector<float> hannWindowNorm(int n) {
        std::vector<float> w(static_cast<size_t>(n));
        const double scale = std::sqrt(2.0 / 3.0);
        for (int i = 0; i < n; ++i) {
            w[static_cast<size_t>(i)] = static_cast<float>(scale * (1.0 - std::cos(2.0 * kPi * i / n)));
        }
        return w;
    }

private:
    static constexpr double kPi = 3.14159265358979323846;
    struct Complex {
        double re;
        double im;
    };
    int n_;
    int half_;
    std::vector<Complex> twiddle_;
    std::vector<Complex> split_;
    std::vector<int> bitReverse_;
    std::vector<double> re_;
    std::vector<double> im_;
};

// MARK: - DSP（纯逻辑，可离线测试）

/// 单声道 PCM → 对数频段 + 鼓点检测 + BPM 估计。非线程安全，由调用方保证串行。
class SpectrumDSP {
public:
    const double sampleRate;

private:
    struct BinRange {
        int lo;
        int hi;
    };
    struct CombPhase {
        double secondsSinceBeat;
        float confidence;
    };

    /// 窗口固定约 43ms：48k→2048、96k→4096、24k→1024。这样 hop 时长恒为 ~21ms，
    /// 低频分辨率、平滑系数和鼓点历史长度都不随采样率漂移
    int fftSize;
    int hopSize;
    int log2n;
    RealFFT fft;
    std::vector<float> window;
    std::vector<float> ring;
    int ringFill = 0;
    int pendingSinceHop = 0;

    std::vector<float> power;
    std::vector<BinRange> bandEdges;
    BinRange bassRange{1, 2};

    /// 自适应增益：频段 dB 的滑动峰值，慢慢回落
    float peakDB = -30;
    /// 每个频段近 ~2 秒的平均响度（dB）。柱高 = 当前相对平均高了多少，
    /// 平时停在三四成，鼓点/重音一来才往上冲——这样才看得出节奏
    std::optional<std::vector<float>> bandMeanDB;
    /// 每段的倾斜补偿（dB）：音乐能量随频率下降，约 +3dB/倍频程；只用于判断"是不是底噪"
    std::vector<float> tiltDB;
    float levelPeakDB = -30;
    std::vector<float> windowed;
    std::vector<float> smoothed = std::vector<float>(AudioSpectrumSnapshot::bandCount, 0.0f);
    float level = 0;
    float bass = 0;

    // 鼓点检测：逐频点对数谱通量（低频为主、中频为辅）→ 滑动中位数阈值 + 局部最大
    BinRange onsetRange{1, 2};  // ~30–2000Hz
    int lowSplit = 2;           // < ~200Hz 记为"低频"
    std::vector<float> prevLogPower;
    /// 起音强度包络（每个 hop 一个值），约 6 秒，用于中位数阈值和速度自相关
    std::vector<float> onsetEnvelope;
    /// 只含低频（<200Hz，底鼓/低音鼓）的起音包络：用来判断"鼓点有多强"，钢琴、吉他再规整也不算
    std::vector<float> lowOnsetEnvelope;
    /// 选中速度的拍长（hop），给低频梳状对比度用
    std::optional<double> lastChosenLag;
    float lastLowContrast = 0;
    /// 4–12kHz 的起音包络（镲片、军鼓的噪声）：有它才说明是"鼓组"，而不是规整弹奏的钢琴
    std::vector<float> highOnsetEnvelope;
    BinRange highRange{1, 2};
    std::vector<float> prevHighLog;
    float lastHighContrast = 0;
    int envelopeLength;
    int medianWindow;  // ~0.5 秒
    int hopsSinceTempo = 0;
    double lastBeatTime = -10;
    std::optional<float> pendingTempo;
    /// 新速度需要连续多少次估计（每次约 0.5 秒）一致才切换
    int pendingCount = 0;
    /// 梳状相位：最近一个拍点在多少秒前 + 置信度
    std::optional<CombPhase> combPhase;
    /// 近 6 秒的鼓点时刻（算起音密度）
    std::vector<double> recentBeatTimes;
    /// 最近一次速度估计的周期强度（自相关得分）
    float pulseClarity = 0;
    /// 选中速度的梳状对比度：真正的鼓点网格通常 > 1.8，铺底音色的缓慢起伏只有 1.2~1.5
    float lastCombContrast = 0;
    float arousal = 0.5f;
    float rhythmStrength = 0.5f;

public:
    /// Swift 里是 private(set)：外部只读
    int beatSerial = 0;
    std::optional<float> bpm;

private:
    /// 已处理的样本总数，作为音频时钟
    int64_t samplesProcessed = 0;

    static int fftExponent(double sampleRate) {
        return std::max(9, std::min(14, static_cast<int>(std::round(std::log2(std::max(8000.0, sampleRate) * 0.0427)))));
    }

public:
    explicit SpectrumDSP(double sampleRate)
        : sampleRate(sampleRate),
          fftSize(1 << fftExponent(sampleRate)),
          hopSize(fftSize / 2),
          log2n(fftExponent(sampleRate)),
          fft(log2n),
          envelopeLength(0),
          medianWindow(0) {
        const double hopSecondsD = static_cast<double>(fftSize / 2) / sampleRate;
        envelopeLength = static_cast<int>(8.0 / hopSecondsD);
        medianWindow = std::max(8, static_cast<int>(0.5 / hopSecondsD));
        window = RealFFT::hannWindowNorm(fftSize);
        ring.assign(static_cast<size_t>(fftSize), 0.0f);
        windowed.assign(static_cast<size_t>(fftSize), 0.0f);
        power.assign(static_cast<size_t>(fftSize / 2), 0.0f);

        // 对数分布的频段边界（bin 下标），保证每段至少 1 个 bin
        const double binHz = sampleRate / static_cast<double>(fftSize);
        const double lo = 40.0;
        const double hi = std::min(16000.0, sampleRate / 2 - binHz);
        const int count = AudioSpectrumSnapshot::bandCount;
        int previousHi = 1;
        for (int i = 0; i < count; ++i) {
            const double f0 = lo * std::pow(hi / lo, static_cast<double>(i) / static_cast<double>(count));
            const double f1 = lo * std::pow(hi / lo, static_cast<double>(i + 1) / static_cast<double>(count));
            const int b0 = std::max(previousHi, static_cast<int>(f0 / binHz));
            const int b1 = std::max(b0 + 1, static_cast<int>(f1 / binHz));
            bandEdges.push_back(BinRange{b0, std::min(b1, fftSize / 2)});
            tiltDB.push_back(static_cast<float>(3 * std::log2(std::sqrt(f0 * f1) / lo)));
            previousHi = b1;
        }
        bassRange = BinRange{std::max(1, static_cast<int>(40 / binHz)), std::max(2, static_cast<int>(160 / binHz))};
        onsetRange = BinRange{std::max(1, static_cast<int>(30 / binHz)),
                              std::min(fftSize / 2, std::max(3, static_cast<int>(2000 / binHz)))};
        lowSplit = std::max(onsetRange.lo + 1, static_cast<int>(200 / binHz));
        prevLogPower.assign(static_cast<size_t>(fftSize / 2), -10.0f);
        highRange = BinRange{
            std::min(fftSize / 2 - 2, static_cast<int>(4000 / binHz)),
            std::min(fftSize / 2, std::max(static_cast<int>(4000 / binHz) + 2,
                                           static_cast<int>(std::min(12000.0, sampleRate / 2 - binHz) / binHz)))};
        prevHighLog.assign(static_cast<size_t>(fftSize / 2), -10.0f);
    }

    /// 喂入单声道样本；每攒够一个 hop 就分析一次。返回本次调用里是否检测到了鼓点。
    bool feed(const float* samples, size_t count) {
        bool beat = false;
        size_t index = 0;
        while (index < count) {
            const int take = static_cast<int>(std::min(count - index, static_cast<size_t>(fftSize - ringFill)));
            // 环形缓冲：满了就整体左移 hop，保留最近 fftSize 个样本
            for (int j = 0; j < take; ++j) ring[static_cast<size_t>(ringFill + j)] = samples[index + static_cast<size_t>(j)];
            ringFill += take;
            index += static_cast<size_t>(take);
            pendingSinceHop += take;
            samplesProcessed += take;
            if (ringFill == fftSize) {
                if (pendingSinceHop >= hopSize) {
                    pendingSinceHop = 0;
                    if (analyze()) beat = true;
                }
                std::memmove(ring.data(), ring.data() + hopSize, static_cast<size_t>(fftSize - hopSize) * sizeof(float));
                ringFill = fftSize - hopSize;
            }
        }
        return beat;
    }

    bool feed(const std::vector<float>& samples) { return feed(samples.data(), samples.size()); }

private:
    /// 诊断：最近一次速度估计的候选和结果
    std::optional<std::string> lastTempoDebug;

public:
    /// 诊断：节奏强度的原始分量（低频/高频/整体梳状对比度、周期强度），用来按真实歌曲标定阈值
    std::string rhythmFeatures() const {
        char buffer[160];
        std::snprintf(buffer, sizeof(buffer), "low=%.2f high=%.2f comb=%.2f clarity=%.2f", static_cast<double>(lastLowContrast),
                      static_cast<double>(lastHighContrast), static_cast<double>(lastCombContrast), static_cast<double>(pulseClarity));
        return buffer;
    }

    AudioSpectrumSnapshot snapshot() const {
        AudioSpectrumSnapshot snap;
        snap.bands = smoothed;
        snap.level = level;
        snap.bass = bass;
        snap.beatSerial = beatSerial;
        snap.bpm = bpm;
        // 由离线测试标定：鼓点进入窗口最新的部分就会被看到，再加局部最大判定的一个 hop
        snap.analysisDelay = static_cast<double>(fftSize) / sampleRate;
        snap.arousal = arousal;
        snap.rhythmStrength = rhythmStrength;
        if (lastTempoDebug) {
            char conf[32];
            std::snprintf(conf, sizeof(conf), " conf=%.2f ", combPhase ? static_cast<double>(combPhase->confidence) : 0.0);
            snap.tempoDebug = *lastTempoDebug + conf + rhythmFeatures();
        }
        if (combPhase) {
            snap.secondsSinceBeat = combPhase->secondsSinceBeat;
            snap.beatConfidence = combPhase->confidence;
        }
        snap.isLive = true;
        return snap;
    }

private:
    template <typename T>
    static void trimFront(std::vector<T>& values, int limit) {
        if (static_cast<int>(values.size()) > limit) {
            values.erase(values.begin(), values.begin() + static_cast<std::ptrdiff_t>(values.size() - static_cast<size_t>(limit)));
        }
    }

    static float clamp01(float v) { return std::max(0.0f, std::min(1.0f, v)); }

    bool analyze() {
        for (int i = 0; i < fftSize; ++i) windowed[static_cast<size_t>(i)] = ring[static_cast<size_t>(i)] * window[static_cast<size_t>(i)];

        // vDSP_rmsqv
        double squareSum = 0;
        for (float s : ring) squareSum += static_cast<double>(s) * static_cast<double>(s);
        const float rms = static_cast<float>(std::sqrt(squareSum / fftSize));

        fft.powerSpectrum(windowed.data(), power.data());
        power[0] = 0;  // DC 与 Nyquist 打包在一起，直接丢弃

        // 频段 dB
        std::vector<float> bandDB(bandEdges.size(), -120.0f);
        float frameMax = -120;
        for (size_t i = 0; i < bandEdges.size(); ++i) {
            const BinRange edge = bandEdges[i];
            float sum = 0;
            for (int bin = edge.lo; bin < edge.hi; ++bin) sum += power[static_cast<size_t>(bin)];
            const float mean = sum / static_cast<float>(std::max(1, edge.hi - edge.lo));
            const float db = 10 * std::log10(mean + 1e-12f);
            bandDB[i] = db;
            frameMax = std::max(frameMax, db);
        }
        // 峰值跟随：立刻上升，每秒回落约 6dB，让安静段落也有起伏
        const float hopSeconds = static_cast<float>(hopSize) / static_cast<float>(sampleRate);
        peakDB = std::max(frameMax, peakDB - 6 * hopSeconds);
        const float range = 42;
        // 整体静音（暂停、曲间空白、底噪）：所有柱子归零，平均值也冻结，
        // 否则平均值会慢慢降到底噪水平，把底噪"放大"成闪动的柱子
        const float frameLevelDB = 20 * std::log10(rms + 1e-9f);
        const bool frameSilent = frameLevelDB < -55;
        // 平均值的时间常数 2 秒；hop 约 21ms
        const float meanAlpha = frameSilent ? 0.0f : std::min(1.0f, hopSeconds / 2.0f);
        std::vector<float> means = bandMeanDB ? *bandMeanDB : bandDB;
        for (size_t i = 0; i < bandDB.size(); ++i) {
            means[i] += (bandDB[i] - means[i]) * meanAlpha;
            // 比全局峰值低 45dB、或绝对电平极低的频段视为底噪，不点亮
            const bool audible = !frameSilent && bandDB[i] + tiltDB[i] > std::max(peakDB - 45, -85.0f);
            // 相对平均：+0dB → 0.33，+10dB → 1.0，-5dB → 0
            const float v = audible ? std::max(0.0f, std::min(1.0f, (bandDB[i] - means[i] + 5) / 15)) : 0.0f;
            // 快攻、较快回落（每 hop 回落 30%），拍与拍之间柱子能落下来
            smoothed[i] = v > smoothed[i] ? smoothed[i] + (v - smoothed[i]) * 0.75f : smoothed[i] * 0.7f + v * 0.3f;
        }
        bandMeanDB = means;

        const float levelDB = 20 * std::log10(rms + 1e-9f);
        levelPeakDB = std::max(levelDB, levelPeakDB - 4 * hopSeconds);
        const bool silence = levelDB < -60;
        level = silence ? level * 0.8f : std::max(0.0f, std::min(1.0f, (levelDB - (levelPeakDB - 30)) / 30));

        // 低频能量（给频谱用）
        float bassSum = 0;
        for (int bin = bassRange.lo; bin < bassRange.hi; ++bin) bassSum += power[static_cast<size_t>(bin)];
        const float bassLog = std::log10(bassSum + 1e-9f);
        bass = std::max(0.0f, std::min(1.0f, (10 * bassLog - (peakDB - range)) / range));

        // 起音强度：每个频点"比上一帧响了多少"（对数，只取正值），低频权重 1、中频 0.4。
        // 比"低频总能量差"灵敏得多：贝斯线持续占着能量时，底鼓的起音仍然看得出来
        float lowFlux = 0, midFlux = 0;
        // 地板：比当前最响频段低 50dB 以下的能量视为底噪。没有它的话，近乎无声的频点
        // 取对数后的随机抖动会被放大成巨大的"上升"，把真正的鼓点淹没
        const float floorPower = std::max(1e-12f, std::pow(10.0f, (peakDB - 50) / 10));
        for (int bin = onsetRange.lo; bin < onsetRange.hi; ++bin) {
            const size_t b = static_cast<size_t>(bin);
            const float lp = std::log10(power[b] + floorPower);
            const float rise = std::max(0.0f, lp - prevLogPower[b]);
            prevLogPower[b] = lp;
            if (bin < lowSplit) {
                lowFlux += rise;
            } else {
                midFlux += rise;
            }
        }
        const float lowBins = static_cast<float>(std::max(1, lowSplit - onsetRange.lo));
        const float midBins = static_cast<float>(std::max(1, onsetRange.hi - lowSplit));
        const float onset = silence ? 0.0f : lowFlux / lowBins + 0.4f * midFlux / midBins;
        onsetEnvelope.push_back(onset);
        trimFront(onsetEnvelope, envelopeLength);
        lowOnsetEnvelope.push_back(silence ? 0.0f : lowFlux / lowBins);
        trimFront(lowOnsetEnvelope, envelopeLength);
        float highFlux = 0;
        for (int bin = highRange.lo; bin < highRange.hi; ++bin) {
            const size_t b = static_cast<size_t>(bin);
            const float lp = std::log10(power[b] + floorPower);
            highFlux += std::max(0.0f, lp - prevHighLog[b]);
            prevHighLog[b] = lp;
        }
        highOnsetEnvelope.push_back(silence ? 0.0f : highFlux / static_cast<float>(std::max(1, highRange.hi - highRange.lo)));
        trimFront(highOnsetEnvelope, envelopeLength);

        updateCombPhase(static_cast<double>(hopSeconds));
        hopsSinceTempo += 1;
        if (hopsSinceTempo >= medianWindow) {
            hopsSinceTempo = 0;
            estimateTempo(static_cast<double>(hopSeconds));
        }

        // 局部最大判定需要看后一帧，所以判定的是"上一帧"：检测延迟多一个 hop（已计入 analysisDelay）
        const int n = static_cast<int>(onsetEnvelope.size());
        if (silence || !(n > medianWindow + 2)) return false;
        const float candidate = onsetEnvelope[static_cast<size_t>(n - 2)];
        if (!(candidate > onsetEnvelope[static_cast<size_t>(n - 3)] && candidate >= onsetEnvelope[static_cast<size_t>(n - 1)])) return false;
        std::vector<float> recent(onsetEnvelope.begin() + (n - 2 - medianWindow), onsetEnvelope.begin() + (n - 2));
        std::sort(recent.begin(), recent.end());
        const float median = recent[recent.size() / 2];
        float recentSum = 0;
        for (float v : recent) recentSum += v;
        const float mean = recentSum / static_cast<float>(recent.size());
        // 中位数阈值对持续的密集起音（镲片、扫弦）不敏感，只有明显突出的起音才算鼓点
        // 再要求达到最近 ~2 秒最强起音的 30%：抒情段落拍间几乎没起音时，中位数会低到让零碎小起音也过关
        const int suffix = std::min(n, medianWindow * 4);
        const float recentPeak = suffix > 0 ? *std::max_element(onsetEnvelope.end() - suffix, onsetEnvelope.end()) : 0.0f;
        const float threshold = std::max(median * 1.5f + mean * 0.15f + 0.004f, recentPeak * 0.3f);
        const double beatTime = static_cast<double>(samplesProcessed - hopSize) / sampleRate;
        // 0.25s 不应期：最快 240 BPM
        updateArousal(beatTime, static_cast<double>(hopSeconds));
        if (!(candidate > threshold && beatTime - lastBeatTime > 0.25)) return false;
        lastBeatTime = beatTime;
        beatSerial = static_cast<int>(static_cast<unsigned int>(beatSerial) + 1u);
        recentBeatTimes.push_back(beatTime);
        return true;
    }

    /// 梳状相位估计：以当前拍长为齿距，在最近约 4 秒的起音包络上找"齿尖总能量"最大的对齐位置。
    /// 强拍能量占主导，零碎的十六分音符/切分起音对结果影响很小——比"每个起音都去拽相位"稳得多。
    /// 越近的拍权重越高（0.85^k），这样换段落时相位能跟上
    void updateCombPhase(double hopSeconds) {
        if (!bpm) {
            combPhase.reset();
            return;
        }
        const float tempo = *bpm;
        const double period = 60.0 / static_cast<double>(tempo) / hopSeconds;  // 拍长（hop，带小数）
        const int n = static_cast<int>(onsetEnvelope.size());
        const int beatsBack = static_cast<int>(6.0 * static_cast<double>(tempo) / 60.0);  // 约 6 秒
        if (!(period >= 4 && n > static_cast<int>(period * static_cast<double>(beatsBack + 1)) + 2)) {
            combPhase.reset();
            return;
        }
        const int offsets = static_cast<int>(std::ceil(period));
        std::vector<float> scores(static_cast<size_t>(offsets), 0.0f);
        for (int o = 0; o < offsets; ++o) {
            float sum = 0, weight = 1;
            for (int k = 0; k < beatsBack; ++k) {
                const int idx = n - 1 - o - static_cast<int>(std::round(static_cast<double>(k) * period));
                if (idx < 0) break;
                sum += onsetEnvelope[static_cast<size_t>(idx)] * weight;
                weight *= 0.9f;
            }
            scores[static_cast<size_t>(o)] = sum;
        }
        if (scores.empty()) return;
        const int best = static_cast<int>(std::max_element(scores.begin(), scores.end()) - scores.begin());
        float scoreSum = 0;
        for (float s : scores) scoreSum += s;
        const float mean = scoreSum / static_cast<float>(scores.size());
        if (!(mean > 1e-9f)) {
            combPhase.reset();
            return;
        }
        // 抛物线插值到亚 hop 精度（环形）
        const float l = scores[static_cast<size_t>((best - 1 + offsets) % offsets)];
        const float m = scores[static_cast<size_t>(best)];
        const float r = scores[static_cast<size_t>((best + 1) % offsets)];
        const float denom = l - 2 * m + r;
        const float frac = std::fabs(denom) > 1e-9f ? std::max(-0.5f, std::min(0.5f, 0.5f * (l - r) / denom)) : 0.0f;
        // 包络第 n-1 项对应的鼓点，实际发生在约 (fft - hop)/2 之前（窗口里最新的那一段被看到）
        const double hopsAgo = static_cast<double>(best) + static_cast<double>(frac);
        const double envelopeLag = (static_cast<double>(fftSize) - static_cast<double>(hopSize)) * 0.5 / sampleRate;
        double since = hopsAgo * hopSeconds + envelopeLag;
        const double beatSeconds = 60.0 / static_cast<double>(tempo);
        since = std::fmod(since, beatSeconds);
        // 置信度：最佳对齐比平均高出多少（1.0 = 高出一倍）
        const float confidence = std::max(0.0f, std::min(1.0f, (m / mean - 1) / 1.0f));
        combPhase = CombPhase{since, confidence};
    }

    /// 速度 50%、起音密度 30%、节奏清晰度 20% 合成能量感，时间常数约 4 秒
    void updateArousal(double now, double hopSeconds) {
        recentBeatTimes.erase(std::remove_if(recentBeatTimes.begin(), recentBeatTimes.end(), [now](double t) { return now - t > 6; }),
                              recentBeatTimes.end());
        // 周期性很弱 = 没有明确节拍（氛围、自由节奏的弹唱）：速度不可信，整体按舒缓处理
        const bool rhythmic = pulseClarity >= 0.15f && lastCombContrast >= 1.7f;
        const float tempo = rhythmic ? (bpm ? std::max(0.0f, std::min(1.0f, (*bpm - 65) / 60)) : 0.5f) : 0.0f;
        const float density = std::max(0.0f, std::min(1.0f, (static_cast<float>(recentBeatTimes.size()) / 6 - 0.8f) / 2.2f));
        const float clarity = std::max(0.0f, std::min(1.0f, (pulseClarity - 0.08f) / 0.3f));
        float raw = 0.5f * tempo + 0.3f * density + 0.2f * clarity;
        if (!rhythmic) raw = std::min(raw, 0.3f);
        // 节奏强度 = 有底鼓网格 × 有镲片/军鼓的高频瞬态网格（缺一个都不算"鼓组"），约 2 秒平滑
        // 只看低频（鼓）网格：底鼓清晰 → 强；只有钢琴/吉他规整地弹 → 弱
        const float kickF = std::max(0.0f, std::min(1.0f, (lastLowContrast - 1.6f) / 1.2f));
        const float kitF = std::max(0.0f, std::min(1.0f, (lastHighContrast - 1.3f) / 0.8f));
        const float drumF = kickF * kitF;
        const float strengthRaw = rhythmic ? 0.75f * drumF + 0.25f * clarity * drumF : 0.0f;
        rhythmStrength += (strengthRaw - rhythmStrength) * static_cast<float>(std::min(1.0, hopSeconds / 2));
        arousal += (raw - arousal) * static_cast<float>(std::min(1.0, hopSeconds / 4));
    }

    static double gaussOctaves(double octaves) { return std::exp(-0.5 * (octaves / 0.9) * (octaves / 0.9)); }

    /// 选速度分两步：
    /// 1. 起音包络的自相关**只负责提名**：取前 3 个周期峰，再加上它们的 ×2、÷2、×1.5、÷1.5（最常见的误判关系）
    /// 2. 每个候选用**梳状对比度**打分（按这个拍长对齐时，齿尖处起音比平均强多少）× 以 120 BPM 为中心的先验。
    ///    真正的拍同时对齐底鼓和军鼓，对比度最高；快一倍会混进较弱的八分音符，2:3 会一半落在反拍，慢一半只采到一半的重音
    void estimateTempo(double hopSeconds) {
        const int n = static_cast<int>(onsetEnvelope.size());
        if (!(n >= static_cast<int>(4.0 / hopSeconds))) return;
        float envelopeSum = 0;
        for (float v : onsetEnvelope) envelopeSum += v;
        const float mean = envelopeSum / static_cast<float>(n);
        std::vector<float> centered(static_cast<size_t>(n));
        for (int i = 0; i < n; ++i) centered[static_cast<size_t>(i)] = onsetEnvelope[static_cast<size_t>(i)] - mean;
        // vDSP_svesq
        double energySum = 0;
        for (float v : centered) energySum += static_cast<double>(v) * static_cast<double>(v);
        const float energy = static_cast<float>(energySum);
        if (!(energy > 1e-9f)) return;

        auto tempoOf = [hopSeconds](double lag) { return 60.0 / (lag * hopSeconds); };
        const int minLag = std::max(2, static_cast<int>((60.0 / 190.0) / hopSeconds));
        const int maxLag = std::min(n / 3, static_cast<int>((60.0 / 55.0) / hopSeconds) + 1);
        if (!(maxLag > minLag + 2)) return;
        std::vector<float> acf(static_cast<size_t>(maxLag + 2), 0.0f);
        for (int lag = minLag - 1; lag <= maxLag + 1; ++lag) {
            // vDSP_dotpr
            double dot = 0;
            for (int i = 0; i < n - lag; ++i) {
                dot += static_cast<double>(centered[static_cast<size_t>(i)]) * static_cast<double>(centered[static_cast<size_t>(i + lag)]);
            }
            acf[static_cast<size_t>(lag)] = static_cast<float>(dot) / energy;
        }
        // 自相关的局部峰（抛物线插值到小数 lag）
        struct Peak {
            double lag;
            float score;
        };
        std::vector<Peak> peaks;
        for (int lag = minLag; lag <= maxLag; ++lag) {
            const float l = acf[static_cast<size_t>(lag - 1)], m = acf[static_cast<size_t>(lag)], r = acf[static_cast<size_t>(lag + 1)];
            if (!(m > l && m >= r && m > 0)) continue;
            const float denom = l - 2 * m + r;
            const double offset = std::fabs(denom) > 1e-9f ? static_cast<double>(std::max(-0.5f, std::min(0.5f, 0.5f * (l - r) / denom))) : 0.0;
            peaks.push_back(Peak{static_cast<double>(lag) + offset, m});
        }
        std::stable_sort(peaks.begin(), peaks.end(), [](const Peak& a, const Peak& b) { return a.score > b.score; });
        if (peaks.empty()) {
            pulseClarity = 0;
            return;
        }
        const Peak strongest = peaks.front();
        pulseClarity = strongest.score;
        // 周期性太弱（散拍、纯人声）就不给速度
        if (!(strongest.score > 0.08f)) return;

        std::vector<double> candidates;
        const double ratios[] = {1.0, 2.0, 0.5, 1.5, 1.0 / 1.5};
        for (size_t p = 0; p < std::min<size_t>(3, peaks.size()); ++p) {
            for (double ratio : ratios) {
                const double lag = peaks[p].lag * ratio;
                const double tempo = tempoOf(lag);
                if (!(tempo >= 60 && tempo <= 180)) continue;
                bool duplicate = false;
                for (double c : candidates) {
                    if (std::fabs(c - lag) / lag < 0.03) {
                        duplicate = true;
                        break;
                    }
                }
                if (duplicate) continue;
                candidates.push_back(lag);
            }
        }
        const bool warm = static_cast<double>(n) * hopSeconds >= 7.5;
        std::optional<std::pair<double, double>> best;  // (lag, score)
        for (double lag : candidates) {
            const std::optional<float> contrast = combContrast(lag);
            if (!contrast) continue;
            const double tempo = tempoOf(lag);
            const double octaves = std::log2(tempo / 120.0);
            double score = static_cast<double>(*contrast) * gaussOctaves(octaves);
            // 很弱的连续性偏好，且热身期（前 ~8 秒）不启用，避免把开头的误判粘住
            if (warm && bpm) {
                const double drift = std::log2(tempo / static_cast<double>(*bpm));
                score *= 0.9 + 0.1 * std::exp(-0.5 * (drift / 0.05) * (drift / 0.05));
            }
            if (!best || score > best->second) best = std::make_pair(lag, score);
        }
        if (!best) return;
        const double chosenLag = best->first;
        const double chosenScore = best->second;
        // 在位优势：已经锁着一个速度时，只有证据够强、新速度明显更好才换。
        // 实测抒情歌（6/8、三连音）里 140/93/70 这几种"数法"得分常常只差几个百分点，
        // 节奏清晰度一低（间奏、鼓停）就会被拽到另一种数法上，小猫的拍子跟着乱跳
        if (warm && bpm) {
            const float current = *bpm;
            const double currentLag = 60.0 / static_cast<double>(current) / hopSeconds;
            const double currentOctaves = std::log2(static_cast<double>(current) / 120.0);
            const std::optional<float> currentContrast = combContrast(currentLag);
            const double currentScore = (currentContrast ? static_cast<double>(*currentContrast) : 0.0) * gaussOctaves(currentOctaves);
            if (!shouldSwitchTempo(static_cast<double>(current), currentScore, tempoOf(chosenLag), chosenScore,
                                   static_cast<double>(pulseClarity))) {
                char buffer[160];
                std::snprintf(buffer, sizeof(buffer), "hold=%.1f (cand %.0f:%.2f vs %.2f, clarity %.2f)", static_cast<double>(current),
                              tempoOf(chosenLag), chosenScore, currentScore, static_cast<double>(pulseClarity));
                lastTempoDebug = std::string(buffer);
                applyTempoEstimate(current);
                return;
            }
        }
        // 记下打分最高的几个候选：哪首歌在 2:3、1:2 之间犹豫，一眼能看出来
        std::vector<std::pair<double, double>> scored;  // (bpm, score)
        for (double lag : candidates) {
            const std::optional<float> contrast = combContrast(lag);
            if (!contrast) continue;
            const double tempo = tempoOf(lag);
            const double octaves = std::log2(tempo / 120.0);
            scored.emplace_back(tempo, static_cast<double>(*contrast) * gaussOctaves(octaves));
        }
        std::stable_sort(scored.begin(), scored.end(), [](const auto& a, const auto& b) { return a.second > b.second; });
        std::string top;
        for (size_t i = 0; i < std::min<size_t>(4, scored.size()); ++i) {
            char item[48];
            std::snprintf(item, sizeof(item), "%.0f:%.2f", scored[i].first, scored[i].second);
            if (!top.empty()) top += ",";
            top += item;
        }
        {
            char buffer[64];
            std::snprintf(buffer, sizeof(buffer), "pick=%.1f cand=[", tempoOf(chosenLag));
            lastTempoDebug = std::string(buffer) + top + "]";
        }
        lastCombContrast = combContrast(chosenLag).value_or(0.0f);
        lastChosenLag = chosenLag;
        lastLowContrast = combContrast(chosenLag, &lowOnsetEnvelope).value_or(0.0f);
        // 镲片常打在八分、十六分音符上：拍长、1/2、1/4 都试，取最强
        std::optional<float> highBest;
        for (double ratio : {1.0, 0.5, 0.25}) {
            const double period = chosenLag * ratio;
            if (!(period >= 2)) continue;
            const std::optional<float> c = combContrast(period, &highOnsetEnvelope);
            if (c && (!highBest || *c > *highBest)) highBest = c;
        }
        lastHighContrast = highBest.value_or(0.0f);
        applyTempoEstimate(static_cast<float>(tempoOf(chosenLag)));
    }

public:
    /// 要不要从当前速度换到候选速度。和当前差不到 4% 的算同一个速度（正常微调），直接放行；
    /// 否则要求节奏足够清晰（clarity ≥ 0.15），且候选得分比当前高 12% 以上
    static bool shouldSwitchTempo(double current, double currentScore, double candidate, double candidateScore, double clarity) {
        if (std::fabs(candidate - current) / current <= 0.04) return true;
        if (!(clarity >= 0.15)) return false;
        return candidateScore > currentScore * 1.12;
    }

private:
    /// 以 period（hop，可带小数）为齿距，在最近约 8 秒包络上找最佳对齐，返回"齿尖平均强度 / 整体平均"
    std::optional<float> combContrast(double period, const std::vector<float>* envelope = nullptr) const {
        const std::vector<float>& env = envelope ? *envelope : onsetEnvelope;
        const double hopSeconds = static_cast<double>(hopSize) / sampleRate;
        const int n = static_cast<int>(env.size());
        const int windowLength = std::min(n, static_cast<int>(8.0 / hopSeconds));
        const int teeth = static_cast<int>(static_cast<double>(windowLength - 1) / period);
        if (!(teeth >= 3)) return std::nullopt;
        const int base = n - windowLength;
        float overall = 0;
        for (int i = base; i < n; ++i) overall += std::max(0.0f, env[static_cast<size_t>(i)]);
        overall /= static_cast<float>(windowLength);
        if (!(overall > 1e-9f)) return std::nullopt;
        float bestMean = 0;
        const int offsets = static_cast<int>(std::ceil(period));
        for (int o = 0; o < offsets; ++o) {
            float sum = 0;
            for (int k = 0; k < teeth; ++k) {
                const int idx = n - 1 - o - static_cast<int>(std::round(static_cast<double>(k) * period));
                if (idx < base) break;
                // 齿尖 ±1 hop 取最大，容忍量化抖动
                const int lo = std::max(base, idx - 1), hi = std::min(n - 1, idx + 1);
                float peak = 0;
                for (int j = lo; j <= hi; ++j) peak = std::max(peak, env[static_cast<size_t>(j)]);
                sum += peak;
            }
            bestMean = std::max(bestMean, sum / static_cast<float>(teeth));
        }
        return bestMean / overall;
    }

    void applyTempoEstimate(float estimate) {
        // 迟滞：新估计和当前差 4% 以上时，要连续 3 次（约 1.5 秒）一致才切换，防止在 2:3、1:2 间来回跳
        if (bpm && std::fabs(estimate - *bpm) / *bpm > 0.04f) {
            if (pendingTempo && std::fabs(estimate - *pendingTempo) / *pendingTempo < 0.04f) {
                const float pending = *pendingTempo;
                pendingCount += 1;
                pendingTempo = pending + (estimate - pending) * 0.5f;
                if (pendingCount >= 3) {
                    bpm = pendingTempo;
                    pendingTempo.reset();
                    pendingCount = 0;
                }
            } else {
                pendingTempo = estimate;
                pendingCount = 1;
            }
        } else if (bpm) {
            const float current = *bpm;
            bpm = current + (estimate - current) * 0.3f;
            pendingTempo.reset();
            pendingCount = 0;
        } else {
            bpm = estimate;
        }
    }
};

// MARK: - 串行队列（替代 controlQueue 的 DispatchQueue）

/// 一个工作线程按提交顺序执行任务；asyncAfter 到点后排进队列。析构时丢掉没执行的任务并等线程结束。
class SerialQueue {
public:
    SerialQueue() : worker_([this] { run(); }) {}
    ~SerialQueue() { shutdown(); }
    SerialQueue(const SerialQueue&) = delete;
    SerialQueue& operator=(const SerialQueue&) = delete;

    void async(std::function<void()> task) { asyncAfter(0, std::move(task)); }

    void asyncAfter(double seconds, std::function<void()> task) {
        std::lock_guard<std::mutex> lock(mutex_);
        if (stopped_) return;
        const auto deadline = Clock::now() + std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>(std::max(0.0, seconds)));
        tasks_.push_back(Task{deadline, nextSeq_++, std::move(task)});
        cv_.notify_all();
    }

    /// 停止并等待工作线程退出（正在执行的任务会跑完）
    void shutdown() {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            if (stopped_ && !worker_.joinable()) return;
            stopped_ = true;
            tasks_.clear();
            cv_.notify_all();
        }
        if (worker_.joinable() && worker_.get_id() != std::this_thread::get_id()) worker_.join();
    }

private:
    using Clock = std::chrono::steady_clock;
    struct Task {
        Clock::time_point deadline;
        uint64_t seq;
        std::function<void()> fn;
    };

    void run() {
        std::unique_lock<std::mutex> lock(mutex_);
        while (!stopped_) {
            if (tasks_.empty()) {
                cv_.wait(lock);
                continue;
            }
            // 最早到点的任务；同一时刻按提交顺序
            auto next = std::min_element(tasks_.begin(), tasks_.end(), [](const Task& a, const Task& b) {
                return a.deadline != b.deadline ? a.deadline < b.deadline : a.seq < b.seq;
            });
            if (next->deadline > Clock::now()) {
                cv_.wait_until(lock, next->deadline);
                continue;
            }
            std::function<void()> fn = std::move(next->fn);
            tasks_.erase(next);
            lock.unlock();
            fn();
            lock.lock();
        }
    }

    std::mutex mutex_;
    std::condition_variable cv_;
    std::vector<Task> tasks_;
    uint64_t nextSeq_ = 0;
    bool stopped_ = false;
    std::thread worker_;
};

// MARK: - 采集源接口（替代 SystemAudioTap + AudioProcessProbe 的设备查询）

/// 平台的系统声音采集：Windows = WASAPI loopback（win/AudioLoopbackWin.hpp）。
/// 线程约定：start / stop / defaultOutputLatency / defaultOutputDevice 都在分析器的 controlQueue 上调用；
/// handler 在采集源自己的线程（ioQueue）上调用；observe / remove 在主线程调用，onChange 可以从任意线程回调。
class AudioCaptureSource {
public:
    struct OutputDevice {
        std::string uid;
        std::string name;
    };
    /// 交错排列的 float 样本（channels 个声道 × frames 帧），采样率 sampleRate
    using Handler = std::function<void(const float* interleaved, size_t frames, int channels, double sampleRate)>;

    virtual ~AudioCaptureSource() = default;
    /// macOS：`#available(macOS 14.2, *)`；不支持时分析器进 unsupported
    virtual bool isSupported() const { return true; }
    /// 开始采集。失败返回 false 并写 error（分析器会按 2/5/10/20 秒退避重试）。
    /// onFormatChange：格式变了或设备失效，需要重建（可在采集线程里调用，调用后采集线程应自行退出循环）
    virtual bool start(Handler handler, std::function<void()> onFormatChange, std::string& error) = 0;
    /// 停止采集并等采集线程退出；之后不再调用 handler
    virtual void stop() = 0;
    /// 默认输出设备的总延迟（秒），读不到返回 0
    virtual double defaultOutputLatency() = 0;
    /// 默认输出设备的唯一标识和名字：节拍偏移按设备分别记
    virtual std::optional<OutputDevice> defaultOutputDevice() = 0;
    /// 监听默认输出设备切换（插拔耳机、换蓝牙）
    virtual void observeOutputDeviceChanges(std::function<void()> onChange) = 0;
    virtual void removeOutputListener() = 0;
};

// MARK: - Analyzer Facade

/// 对外的分析器。
/// - 主线程：`setWanted(_:)`、`snapshot()`、状态回调；每帧调 `pumpMainThread()` 执行投递回主线程的任务
/// - controlQueue：建/拆采集（同步的系统调用可能上百毫秒，不能卡渲染）
/// - ioQueue（采集源的线程）：音频回调与 DSP
class AudioSpectrumAnalyzer {
public:
    struct State {
        enum class Kind {
            off,
            starting,
            running,
            /// 一直只收到静音：多半没给「录制系统音频」授权。停用到用户重新打开开关或重启 App
            silentNoPermission,
            unsupported,
            failed,
        };
        Kind kind = Kind::off;
        /// failed 的原因
        std::string message;

        static State off() { return State{Kind::off, {}}; }
        static State starting() { return State{Kind::starting, {}}; }
        static State running() { return State{Kind::running, {}}; }
        static State silentNoPermission() { return State{Kind::silentNoPermission, {}}; }
        static State unsupported() { return State{Kind::unsupported, {}}; }
        static State failed(std::string message) { return State{Kind::failed, std::move(message)}; }

        bool operator==(const State& other) const { return kind == other.kind && message == other.message; }
        bool operator!=(const State& other) const { return !(*this == other); }

        std::string description() const {
            switch (kind) {
                case Kind::off: return "off";
                case Kind::starting: return "starting";
                case Kind::running: return "running";
                case Kind::silentNoPermission: return "silentNoPermission";
                case Kind::unsupported: return "unsupported";
                case Kind::failed: return "failed(\"" + message + "\")";
            }
            return "?";
        }
    };

    explicit AudioSpectrumAnalyzer(std::unique_ptr<AudioCaptureSource> source)
        : source_(std::move(source)),
          everSeenSignal(Defaults::standard().boolean("CoolCat.AudioCaptureSeenSignal").value_or(false)) {}

    ~AudioSpectrumAnalyzer() {
        // 先停 controlQueue（丢掉退避重试），再同步拆掉采集
        controlQueue.shutdown();
        if (source_) {
            source_->removeOutputListener();
            source_->stop();
        }
    }

    AudioSpectrumAnalyzer(const AudioSpectrumAnalyzer&) = delete;
    AudioSpectrumAnalyzer& operator=(const AudioSpectrumAnalyzer&) = delete;

    const State& state() const { return state_; }
    /// 主线程回调
    std::function<void(const State&)> onStateChange;
    /// 运行日志（对应 os.Logger "audio"）：只含采样率/峰值/鼓点数/BPM 等统计量。可能从任意线程调用
    std::function<void(const std::string&)> log;

    AudioSpectrumSnapshot snapshot() {
        std::lock_guard<std::mutex> guard(lock);
        return latest;
    }

    /// 主线程每帧调用：执行从 controlQueue / ioQueue 投递回来的任务（DispatchQueue.main.async 的替身）
    void pumpMainThread() {
        std::vector<std::function<void()>> tasks;
        {
            std::lock_guard<std::mutex> guard(mainMutex);
            tasks.swap(mainTasks);
        }
        for (auto& task : tasks) task();
    }

    /// 用户在菜单里重新打开"真实音频"：忘掉上次"疑似没授权"的判断，允许再试
    void resetPermissionMemory() {
        permissionLikelyDenied = false;
        if (state_ == State::silentNoPermission()) setState(State::off());
    }

    /// 主线程调用：音乐响起时 true，停播/关开关时 false
    void setWanted(bool wanted) {
        if (!source_ || !source_->isSupported()) {
            if (wanted) setState(State::unsupported());
            return;
        }
        const bool effective = wanted && !permissionLikelyDenied;
        bool changed = false;
        int gen = 0;
        {
            std::lock_guard<std::mutex> guard(lock);
            changed = wantedFlag != effective;
            wantedFlag = effective;
            generation = static_cast<int>(static_cast<unsigned int>(generation) + 1u);
            gen = generation;
        }
        if (!changed) return;

        if (effective) {
            observeOutputDeviceChanges();
            setState(State::starting());
            controlQueue.async([this, gen] { rebuild(gen); });
        } else {
            removeOutputListener();
            controlQueue.async([this] { teardown(); });
            {
                std::lock_guard<std::mutex> guard(lock);
                latest = AudioSpectrumSnapshot();
            }
            if (state_ != State::silentNoPermission() && state_ != State::unsupported()) setState(State::off());
        }
    }

private:
    std::unique_ptr<AudioCaptureSource> source_;
    State state_ = State::off();

    SerialQueue controlQueue;
    std::mutex lock;

    // lock 保护
    AudioSpectrumSnapshot latest;
    bool wantedFlag = false;
    int generation = 0;

    // 主线程
    bool permissionLikelyDenied = false;
    bool observingOutput = false;
    std::mutex mainMutex;
    std::vector<std::function<void()>> mainTasks;

    // controlQueue
    bool tapActive = false;
    int retryAttempt = 0;
    /// controlQueue 写、ioQueue 读，lock 保护
    double outputLatency = 0;
    std::optional<AudioCaptureSource::OutputDevice> outputDevice;

    /// 这台机器上是否曾经收到过真实信号：收到过就说明授权没问题，之后的全零只是"在安静"
    /// （网易云这类 App 暂停/切歌时不关音频流，会持续输出数字静音）。ioQueue 读写
    bool everSeenSignal;

    // ioQueue（ioMutex 保护：rebuild 重置时和 process 互斥，相当于 Swift 的 ioQueue.sync）
    std::mutex ioMutex;
    std::unique_ptr<SpectrumDSP> dsp;
    std::vector<float> mono;
    double silentSeconds = 0;
    bool reportedSilence = false;
    /// 每 5 秒打一条运行摘要，便于确认是否真的拿到了音频
    double statsSeconds = 0;
    int statsBeats = 0;
    float statsPeak = 0;

    void writeLog(const std::string& line) {
        if (log) log(line);
    }

    void postToMain(std::function<void()> task) {
        std::lock_guard<std::mutex> guard(mainMutex);
        mainTasks.push_back(std::move(task));
    }

    bool isCurrent(int gen) {
        std::lock_guard<std::mutex> guard(lock);
        return wantedFlag && generation == gen;
    }

    int currentGeneration() {
        std::lock_guard<std::mutex> guard(lock);
        return generation;
    }

    void setState(const State& next) {
        if (next == state_) return;
        writeLog("analyzer " + state_.description() + " → " + next.description());
        state_ = next;
        if (onStateChange) onStateChange(next);
    }

    void publishState(State next) {
        postToMain([this, next] { setState(next); });
    }

    // MARK: controlQueue

    void teardown() {
        if (tapActive) source_->stop();
        tapActive = false;
    }

    /// 拆掉旧采集再重建；失败按 2/5/10/20 秒退避重试，直到不再需要
    void rebuild(int gen) {
        teardown();
        if (!isCurrent(gen)) return;

        // 新一轮：清空 DSP 与静音检测状态，避免上一首歌的 BPM / "疑似无权限"标记串过来
        {
            std::lock_guard<std::mutex> io(ioMutex);
            dsp.reset();
            silentSeconds = 0;
            reportedSilence = false;
            statsSeconds = 0;
            statsBeats = 0;
            statsPeak = 0;
        }
        {
            std::lock_guard<std::mutex> guard(lock);
            latest = AudioSpectrumSnapshot();
        }

        writeLog("capturing default output");
        std::string error;
        const bool started = source_->start(
            [this](const float* data, size_t frames, int channels, double sampleRate) { process(data, frames, channels, sampleRate); },
            [this] {
                // 跳出采集回调再重建，避免在采集线程里等自己退出
                const int current = currentGeneration();
                controlQueue.async([this, current] {
                    if (!isCurrent(current)) return;
                    rebuild(current);
                });
            },
            error);
        if (started) {
            tapActive = true;
            retryAttempt = 0;
            const double latency = source_->defaultOutputLatency();
            const std::optional<AudioCaptureSource::OutputDevice> device = source_->defaultOutputDevice();
            {
                std::lock_guard<std::mutex> guard(lock);
                outputLatency = latency;
                outputDevice = device;
            }
            writeLog("output " + (device ? device->name : std::string("?")) + " latency " + std::to_string(static_cast<int>(latency * 1000)) + "ms");
            publishState(State::running());
        } else {
            publishState(State::failed(error));
            static const double delays[] = {2, 5, 10, 20};
            const double delay = delays[std::min(retryAttempt, 3)];
            retryAttempt += 1;
            controlQueue.asyncAfter(delay, [this, gen] {
                if (!isCurrent(gen)) return;
                rebuild(gen);
            });
        }
    }

    // MARK: main thread

    /// 切换输出设备（插拔耳机 / 换蓝牙）：延迟和格式可能都变了，重建一次。
    /// 监听器的生命周期跟"需要分析"绑定，不跟采集是否建成绑定，所以失败后切回设备也能恢复
    void observeOutputDeviceChanges() {
        if (observingOutput) return;
        observingOutput = true;
        source_->observeOutputDeviceChanges([this] {
            const int gen = currentGeneration();
            controlQueue.async([this, gen] {
                if (!isCurrent(gen)) return;
                retryAttempt = 0;
                rebuild(gen);
            });
        });
    }

    void removeOutputListener() {
        if (!observingOutput) return;
        source_->removeOutputListener();
        observingOutput = false;
    }

    /// 持续静音 → 判定疑似未授权：停掉采集，不再每首歌都重试
    void handleLikelyDenied() {
        if (state_ != State::running()) return;
        permissionLikelyDenied = true;
        setState(State::silentNoPermission());
        {
            std::lock_guard<std::mutex> guard(lock);
            wantedFlag = false;
            generation = static_cast<int>(static_cast<unsigned int>(generation) + 1u);
            latest = AudioSpectrumSnapshot();
        }
        removeOutputListener();
        controlQueue.async([this] { teardown(); });
    }

    // MARK: ioQueue

    /// 混成单声道喂给 DSP。只做定长缓冲复用，不在这里做锁之外的阻塞操作
    void process(const float* data, size_t frames, int channels, double sampleRate) {
        if (!(sampleRate > 0) || data == nullptr || frames == 0) return;
        std::lock_guard<std::mutex> io(ioMutex);
        if (!dsp || dsp->sampleRate != sampleRate) dsp = std::make_unique<SpectrumDSP>(sampleRate);

        const int channelCount = std::max(1, channels);
        if (mono.size() < frames) mono.assign(frames, 0.0f);
        for (size_t i = 0; i < frames; ++i) {
            float sum = 0;
            for (int c = 0; c < channelCount; ++c) sum += data[i * static_cast<size_t>(channelCount) + static_cast<size_t>(c)];
            mono[i] = sum / static_cast<float>(channelCount);
        }

        // 连续 8 秒全是 0：采集被系统静音了（多半没授权）。阈值大于 MusicMonitor 的 3 秒停播防抖
        float peak = 0;
        for (size_t i = 0; i < frames; ++i) peak = std::max(peak, std::fabs(mono[i]));
        if (peak == 0) {
            silentSeconds += static_cast<double>(frames) / sampleRate;
            if (silentSeconds > 8 && !reportedSilence && !everSeenSignal) {
                reportedSilence = true;
                postToMain([this] { handleLikelyDenied(); });
            }
        } else {
            silentSeconds = 0;
            if (!everSeenSignal) {
                everSeenSignal = true;
                postToMain([] { Defaults::standard().setBool("CoolCat.AudioCaptureSeenSignal", true); });
            }
        }

        const bool hadBeat = dsp->feed(mono.data(), frames);
        statsSeconds += static_cast<double>(frames) / sampleRate;
        statsPeak = std::max(statsPeak, peak);
        if (hadBeat) statsBeats += 1;
        if (statsSeconds >= 5) {
            char bpmText[32] = "-";
            if (dsp->bpm) std::snprintf(bpmText, sizeof(bpmText), "%.1f", static_cast<double>(*dsp->bpm));
            const AudioSpectrumSnapshot snapNow = dsp->snapshot();
            char line[320];
            std::snprintf(line, sizeof(line), "stats 5s: sr=%.0f peak=%.3f beats=%d bpm=%s level=%.2f rhythm=%.2f arousal=%.2f %s silent=%s",
                          sampleRate, static_cast<double>(statsPeak), statsBeats, bpmText, static_cast<double>(snapNow.level),
                          static_cast<double>(snapNow.rhythmStrength), static_cast<double>(snapNow.arousal), dsp->rhythmFeatures().c_str(),
                          reportedSilence ? "yes" : "no");
            writeLog(line);
            statsSeconds = 0;
            statsBeats = 0;
            statsPeak = 0;
        }
        AudioSpectrumSnapshot snap = dsp->snapshot();
        snap.isLive = !reportedSilence;
        std::lock_guard<std::mutex> guard(lock);
        snap.outputLatency = outputLatency;
        snap.outputDeviceUID = outputDevice ? std::optional<std::string>(outputDevice->uid) : std::nullopt;
        snap.outputDeviceName = outputDevice ? std::optional<std::string>(outputDevice->name) : std::nullopt;
        latest = snap;
    }
};

}  // namespace coolcat
