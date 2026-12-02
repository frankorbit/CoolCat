#pragma once
// 对照用的测试信号：正弦扫频、不同速度的鼓组（带摇摆、底噪）、静音段、变速。
// 只在 C++ 里生成一次写成 float32 文件，Swift 和 C++ 两边读同一份样本，保证输入逐位相同。
#include <cmath>
#include <cstdint>
#include <string>
#include <vector>

namespace audiotest {

constexpr double kPi = 3.14159265358979323846;

/// 64 位 LCG（Knuth MMIX 常数），取高 53 位成 [0, 1)
struct Rng {
    uint64_t state;
    explicit Rng(uint64_t seed) : state(seed) {}
    double next() {
        state = state * 6364136223846793005ULL + 1442695040888963407ULL;
        return static_cast<double>(state >> 11) / 9007199254740992.0;
    }
    double symmetric() { return next() * 2 - 1; }
};

struct Signal {
    std::string name;
    double sampleRate;
    std::vector<float> samples;
};

/// 往 buffer 的 at 秒处叠加一个鼓件
struct Mixer {
    double sr;
    std::vector<double> buffer;
    Rng rng;
    Mixer(double sampleRate, double seconds, uint64_t seed)
        : sr(sampleRate), buffer(static_cast<size_t>(sampleRate * seconds), 0.0), rng(seed) {}

    size_t index(double t) const { return static_cast<size_t>(t * sr); }

    /// 底鼓：起始 150Hz 快速滑到 50Hz 的正弦 + 一个很短的咔哒
    void kick(double t, double gain) {
        const size_t start = index(t);
        const size_t len = static_cast<size_t>(0.35 * sr);
        double phase = 0;
        for (size_t i = 0; i < len && start + i < buffer.size(); ++i) {
            const double s = static_cast<double>(i) / sr;
            const double freq = 50 + 100 * std::exp(-s * 30);
            phase += 2 * kPi * freq / sr;
            const double env = std::exp(-s * 9);
            const double click = s < 0.003 ? (1 - s / 0.003) * 0.6 : 0;
            buffer[start + i] += gain * (std::sin(phase) * env + click);
        }
    }

    /// 军鼓：噪声爆发 + 190Hz 鼓皮
    void snare(double t, double gain) {
        const size_t start = index(t);
        const size_t len = static_cast<size_t>(0.25 * sr);
        for (size_t i = 0; i < len && start + i < buffer.size(); ++i) {
            const double s = static_cast<double>(i) / sr;
            const double body = std::sin(2 * kPi * 190 * s) * std::exp(-s * 25);
            const double noise = rng.symmetric() * std::exp(-s * 18);
            buffer[start + i] += gain * (0.5 * body + 0.7 * noise);
        }
    }

    /// 踩镲：高通味的短噪声（相邻样本差分）
    void hat(double t, double gain, double decay) {
        const size_t start = index(t);
        const size_t len = static_cast<size_t>(0.12 * sr);
        double prev = 0;
        for (size_t i = 0; i < len && start + i < buffer.size(); ++i) {
            const double s = static_cast<double>(i) / sr;
            const double n = rng.symmetric();
            buffer[start + i] += gain * (n - prev) * 0.5 * std::exp(-s * decay);
            prev = n;
        }
    }

    /// 持续的正弦音符（贝斯、铺底）
    void tone(double t, double duration, double freq, double gain) {
        const size_t start = index(t);
        const size_t len = static_cast<size_t>(duration * sr);
        for (size_t i = 0; i < len && start + i < buffer.size(); ++i) {
            const double s = static_cast<double>(i) / sr;
            const double env = std::min(1.0, s / 0.01) * std::min(1.0, (duration - s) / 0.02);
            buffer[start + i] += gain * env * std::sin(2 * kPi * freq * s);
        }
    }

    void noise(double gain) {
        for (double& v : buffer) v += gain * rng.symmetric();
    }

    void silence(double from, double to) {
        for (size_t i = index(from); i < index(to) && i < buffer.size(); ++i) buffer[i] = 0;
    }

    Signal finish(const std::string& name) const {
        Signal s{name, sr, {}};
        s.samples.reserve(buffer.size());
        for (double v : buffer) s.samples.push_back(static_cast<float>(std::max(-1.0, std::min(1.0, v))));
        return s;
    }
};

/// 一段鼓组：from..to 秒，bpm，swing（0.5 = 不摇摆，0.6 = 后半拍推迟）
inline void drumKit(Mixer& m, double from, double to, double bpm, double swing, bool bassLine) {
    const double beat = 60.0 / bpm;
    int index = 0;
    for (double t = from; t + 0.01 < to; t += beat, ++index) {
        m.kick(t, 0.8);
        if (index % 2 == 1) m.snare(t, 0.45);
        m.hat(t, 0.25, 60);
        m.hat(t + beat * swing, 0.18, 60);
        if (bassLine) {
            static const double notes[] = {55.0, 55.0, 65.41, 49.0};
            m.tone(t, beat * 0.9, notes[(index / 2) % 4], 0.18);
        }
    }
}

inline std::vector<Signal> makeSignals() {
    std::vector<Signal> out;
    {
        // 对数扫频 40Hz → 16kHz，前 1 秒静音
        Mixer m(48000, 13, 1);
        const double f0 = 40, f1 = 16000, dur = 12;
        const double k = std::log(f1 / f0);
        for (size_t i = m.index(1); i < m.buffer.size(); ++i) {
            const double t = static_cast<double>(i) / m.sr - 1;
            const double phase = 2 * kPi * f0 * dur / k * (std::exp(t / dur * k) - 1);
            m.buffer[i] = 0.4 * std::sin(phase);
        }
        out.push_back(m.finish("sweep_48k"));
    }
    {
        // 90 BPM 只有底鼓 + 底噪
        Mixer m(44100, 30, 2);
        for (double t = 0.2; t < 30; t += 60.0 / 90) m.kick(t, 0.9);
        m.noise(0.01);
        out.push_back(m.finish("kick90_44k"));
    }
    {
        // 120 BPM 鼓组，60% 摇摆，带贝斯
        Mixer m(48000, 30, 3);
        drumKit(m, 0.1, 30, 120, 0.6, true);
        m.noise(0.004);
        out.push_back(m.finish("kit120_swing_48k"));
    }
    {
        // 128 BPM 四踩 + 反拍开镲 + 铺底和弦
        Mixer m(48000, 30, 4);
        const double beat = 60.0 / 128;
        for (double t = 0.05; t < 30; t += beat) {
            m.kick(t, 0.8);
            m.hat(t + beat / 2, 0.3, 20);
        }
        for (double t = 0; t < 30; t += 4) {
            m.tone(t, 3.9, 220, 0.06);
            m.tone(t, 3.9, 277.18, 0.05);
            m.tone(t, 3.9, 329.63, 0.05);
        }
        m.noise(0.003);
        out.push_back(m.finish("house128_48k"));
    }
    {
        // 174 BPM 鼓打贝斯：底鼓在 1 和 2 的后半拍，军鼓在 2、4，十六分踩镲
        Mixer m(48000, 30, 5);
        const double beat = 60.0 / 174;
        for (double bar = 0.1; bar < 30; bar += beat * 4) {
            m.kick(bar, 0.8);
            m.kick(bar + beat * 1.5, 0.7);
            m.snare(bar + beat, 0.55);
            m.snare(bar + beat * 3, 0.55);
            for (int s = 0; s < 16; ++s) m.hat(bar + beat * s / 4, (s % 2 == 0) ? 0.2 : 0.12, 70);
        }
        m.noise(0.004);
        out.push_back(m.finish("dnb174_48k"));
    }
    {
        // 静音 → 120 鼓组 → 静音 → 100 鼓组
        Mixer m(48000, 30, 6);
        drumKit(m, 4, 16, 120, 0.5, true);
        drumKit(m, 22, 30, 100, 0.5, false);
        out.push_back(m.finish("silence_gap_48k"));
    }
    {
        // 变速：100 BPM 20 秒 → 140 BPM 20 秒（96k：FFT 4096）
        Mixer m(96000, 40, 7);
        drumKit(m, 0.1, 20, 100, 0.5, true);
        drumKit(m, 20, 40, 140, 0.5, true);
        m.noise(0.003);
        out.push_back(m.finish("tempo_change_96k"));
    }
    {
        // 22.05k（FFT 1024）
        Mixer m(22050, 15, 8);
        drumKit(m, 0.1, 15, 120, 0.5, false);
        m.noise(0.004);
        out.push_back(m.finish("kit120_22k"));
    }
    {
        // 只有白噪声：没有节拍
        Mixer m(48000, 10, 9);
        m.noise(0.2);
        out.push_back(m.finish("noise_48k"));
    }
    return out;
}

/// 两边一样的喂入块大小（frame 数），循环使用：覆盖环形缓冲各种对齐情况
inline const std::vector<size_t>& chunkPattern() {
    static const std::vector<size_t> pattern = {480, 441, 1024, 160, 2048, 7, 960, 4096, 333};
    return pattern;
}

}  // namespace audiotest
