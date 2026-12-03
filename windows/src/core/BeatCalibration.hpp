#pragma once
// 从 Sources/BeatCalibration.swift 翻译：锁拍统计、拍子稳定度、跟拍校准、按输出设备记住的节拍偏移。
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <limits>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>
#include "Platform.hpp"

namespace coolcat {

// MARK: - Lock Statistics

/// 最近一段时间（约 5 秒）检测到的鼓点相对小猫节拍网格的统计：衡量"猫的拍子和音乐里的鼓点对得有多齐"。
/// 只反映内部一致性；猫的拍子和你耳朵听到的拍子差多少，要靠跟拍校准来量。
struct BeatLockSummary {
    /// 检测到的鼓点数
    int beats = 0;
    /// 落在整拍附近（|误差| < 0.3 拍）的鼓点数
    int onGrid = 0;
    /// 严丝合缝（|误差| < 0.1 拍）的鼓点数
    int locked = 0;
    /// 落在反拍上（0.35…0.5 拍）的鼓点数：多了说明网格可能整体偏了半拍
    int offBeat = 0;
    /// 落在整拍附近的鼓点，平均绝对误差（毫秒）：抖动
    double meanAbsMs = 0;
    /// 落在整拍附近的鼓点，平均有符号误差（毫秒）：正 = 鼓点比猫的拍晚
    double biasMs = 0;
    double bpm = 0;

    /// 0…1 锁拍率：严丝合缝的鼓点占全部鼓点的比例
    double lockRatio() const { return beats > 0 ? static_cast<double>(locked) / static_cast<double>(beats) : 0; }

    /// 从一批误差（单位：拍，-0.5…0.5）汇总
    BeatLockSummary(const std::vector<double>& errors, double bpm) {
        const double msPerBeat = 60000 / std::max(1.0, bpm);
        std::vector<double> nearBeats;
        for (double error : errors) {
            if (std::fabs(error) < 0.3) nearBeats.push_back(error);
        }
        beats = static_cast<int>(errors.size());
        onGrid = static_cast<int>(nearBeats.size());
        locked = static_cast<int>(std::count_if(nearBeats.begin(), nearBeats.end(), [](double v) { return std::fabs(v) < 0.1; }));
        offBeat = static_cast<int>(std::count_if(errors.begin(), errors.end(), [](double v) { return std::fabs(v) >= 0.35; }));
        double absSum = 0;
        double sum = 0;
        for (double v : nearBeats) {
            absSum += std::fabs(v);
            sum += v;
        }
        meanAbsMs = nearBeats.empty() ? 0 : absSum / static_cast<double>(nearBeats.size()) * msPerBeat;
        biasMs = nearBeats.empty() ? 0 : sum / static_cast<double>(nearBeats.size()) * msPerBeat;
        this->bpm = bpm;
    }

    std::string logLine() const {
        char buffer[160];
        std::snprintf(buffer, sizeof(buffer),
                      "beats=%d onGrid=%d locked=%d offBeat=%d jitter=%.0fms bias=%+.0fms bpm=%.1f",
                      beats, onGrid, locked, offBeat, meanAbsMs, biasMs, bpm);
        return buffer;
    }

    bool operator==(const BeatLockSummary& other) const {
        return beats == other.beats && onGrid == other.onGrid && locked == other.locked && offBeat == other.offBeat
            && meanAbsMs == other.meanAbsMs && biasMs == other.biasMs && bpm == other.bpm;
    }
    bool operator!=(const BeatLockSummary& other) const { return !(*this == other); }
};

// MARK: - Steadiness

/// 拍子锁稳了没有：只有锁稳了才跳硬卡点的舞步。冲击曲线把"踩在拍上"放大了，也把"踩错拍"放大了，
/// 没锁稳时跳平滑的舒缓舞步，误差被柔和的动作掩盖掉。
///
/// 判断用最近 6 秒：
/// - 准：落在整拍附近的鼓点里，严丝合缝的占多少（不用"占全部鼓点"——反拍上的镲片、拍手很常见，不代表网格错了），加上抖动
/// - 没偏半拍：整拍附近的鼓点不能明显少于反拍上的
/// - 速度不飘：6 秒内 BPM 的起伏
/// 迟滞：连续 3 秒都好才算锁稳；只有明显变差才退回，免得一个样本很少的窗口就来回跳
struct BeatSteadinessTracker {
    static constexpr double window = 6.0;
    static constexpr double settleTime = 3.0;

    /// 相位准：鼓点稳稳落在小猫的拍上 → 可以用冲击曲线硬卡点（Swift 是 private(set)：外部只读）
    bool isSteady = false;
    /// 速度稳：BPM 不乱跳 → 可以跳有节奏感的舞步（点头、弹跳……），只是相位不准时动作放软（外部只读）
    bool tempoStable = false;

private:
    struct Sample {
        double time;
        double error;
    };
    struct Tempo {
        double time;
        double bpm;
    };
    std::vector<Sample> samples;
    std::vector<Tempo> tempos;
    std::optional<double> goodSince;
    std::optional<double> tempoGoodSince;

    /// (bpms.max() ?? bpm) - (bpms.min() ?? bpm)：空数组时为 0
    static double spread(const std::vector<Tempo>& list) {
        if (list.empty()) return 0;
        double lo = list.front().bpm;
        double hi = list.front().bpm;
        for (const Tempo& item : list) {
            lo = std::min(lo, item.bpm);
            hi = std::max(hi, item.bpm);
        }
        return hi - lo;
    }

public:
    /// 每检测到一个鼓点：它离小猫最近整拍的误差（拍，-0.5…0.5）
    void record(double error, double time) { samples.push_back({time, error}); }

    /// 每帧调用。live = 拿到了真实音频且拍子锁着（模拟节拍永远不算稳）
    void update(double time, double bpm, bool live) {
        samples.erase(std::remove_if(samples.begin(), samples.end(),
                                     [&](const Sample& s) { return time - s.time > window; }),
                      samples.end());
        if (time - (tempos.empty() ? -1.0 : tempos.back().time) >= 0.5) tempos.push_back({time, bpm});
        tempos.erase(std::remove_if(tempos.begin(), tempos.end(),
                                    [&](const Tempo& s) { return time - s.time > window; }),
                     tempos.end());
        if (!live) {
            isSteady = false;
            tempoStable = false;
            goodSince = std::nullopt;
            tempoGoodSince = std::nullopt;
            return;
        }
        updateTempoStability(time, bpm);
        if (samples.size() < 6) {
            isSteady = false;
            goodSince = std::nullopt;
            return;
        }
        std::vector<double> nearBeats;
        int offBeat = 0;
        for (const Sample& s : samples) {
            if (std::fabs(s.error) < 0.3) nearBeats.push_back(s.error);
            if (std::fabs(s.error) >= 0.35) ++offBeat;
        }
        const double msPerBeat = 60000 / std::max(1.0, bpm);
        double absSum = 0;
        int lockedCount = 0;
        for (double v : nearBeats) {
            absSum += std::fabs(v);
            if (std::fabs(v) < 0.1) ++lockedCount;
        }
        const double nearCount = static_cast<double>(nearBeats.size());
        const double jitterMs = nearBeats.empty() ? std::numeric_limits<double>::infinity() : absSum / nearCount * msPerBeat;
        const double precision = nearBeats.empty() ? 0 : static_cast<double>(lockedCount) / nearCount;
        const double drift = spread(tempos) / std::max(1.0, bpm);
        const bool good = jitterMs < 30 && precision >= 0.6 && nearCount >= 0.8 * offBeat && drift < 0.03;
        const bool bad = jitterMs > 50 || precision < 0.4 || nearCount < 0.5 * offBeat || drift > 0.05;
        if (isSteady) {
            if (bad) {
                isSteady = false;
                goodSince = std::nullopt;
            }
        } else if (good) {
            const double since = goodSince.value_or(time);
            goodSince = since;
            if (time - since >= settleTime) isSteady = true;
        } else {
            goodSince = std::nullopt;
        }
    }

private:
    /// 速度稳定：最近 6 秒 BPM 起伏 < 3% 并保持 3 秒；起伏 > 5% 立刻算不稳
    void updateTempoStability(double time, double bpm) {
        if (tempos.size() < 6) {
            tempoStable = false;
            tempoGoodSince = std::nullopt;
            return;
        }
        const double drift = spread(tempos) / std::max(1.0, bpm);
        if (tempoStable) {
            if (drift > 0.05) {
                tempoStable = false;
                tempoGoodSince = std::nullopt;
            }
        } else if (drift < 0.03) {
            const double since = tempoGoodSince.value_or(time);
            tempoGoodSince = since;
            if (time - since >= settleTime) tempoStable = true;
        } else {
            tempoGoodSince = std::nullopt;
        }
    }
};

// MARK: - Tap Calibration

/// 跟拍校准：放着歌，用户跟着鼓点按键；每一下和小猫的节拍网格比，求出"猫比你听到的早/晚多少"。
/// 节奏游戏的标准做法。按拍内相位做圆周平均，所以拍点附近的前后抖动不会因为跨过整拍而抵消。
struct BeatTapCalibrator {
    /// Swift 的带关联值枚举 → kind + 字段
    struct Outcome {
        enum class Kind {
            /// 还要再按几下
            needMore,
            /// 成功：offsetSeconds 正 = 猫比你听到的早，应该再晚这么多；spreadMs 是你按键的离散程度
            done,
            /// 按得太散，量不准
            inconsistent,
            /// 基本都按在两拍中间：多半是在跟反拍（军鼓、拍手）或者网格偏了半拍，不自动修正
            offBeat,
        };
        Kind kind = Kind::needMore;
        /// needMore 的关联值
        int remaining = 0;
        /// done 的关联值
        double offsetSeconds = 0;
        /// done / inconsistent 的关联值
        double spreadMs = 0;

        static Outcome needMore(int remaining) {
            Outcome o;
            o.kind = Kind::needMore;
            o.remaining = remaining;
            return o;
        }
        static Outcome done(double offsetSeconds, double spreadMs) {
            Outcome o;
            o.kind = Kind::done;
            o.offsetSeconds = offsetSeconds;
            o.spreadMs = spreadMs;
            return o;
        }
        static Outcome inconsistent(double spreadMs) {
            Outcome o;
            o.kind = Kind::inconsistent;
            o.spreadMs = spreadMs;
            return o;
        }
        static Outcome offBeat() {
            Outcome o;
            o.kind = Kind::offBeat;
            return o;
        }

        bool operator==(const Outcome& other) const {
            if (kind != other.kind) return false;
            switch (kind) {
                case Kind::needMore: return remaining == other.remaining;
                case Kind::done: return offsetSeconds == other.offsetSeconds && spreadMs == other.spreadMs;
                case Kind::inconsistent: return spreadMs == other.spreadMs;
                case Kind::offBeat: return true;
            }
            return true;
        }
        bool operator!=(const Outcome& other) const { return !(*this == other); }
    };

    /// 一共按几下；前 warmup 下用来找感觉，不计入
    static constexpr int taps = 12;
    static constexpr int warmup = 2;
    /// 离散程度超过这个就算不准（人按键本身就有 30–50ms 的抖动）
    static constexpr double maxSpreadMs = 70.0;

    /// Swift 是 private(set)：外部只读
    std::vector<double> phases;

    /// Double.pi（双精度；Geometry.hpp 的 kPi 是 float）
    static constexpr double piDouble = 3.14159265358979323846;

private:
    std::vector<double> secondsPerBeat;

public:
    int count() const { return static_cast<int>(phases.size()); }

    /// - Parameters:
    ///   - beatPosition: 按下那一刻小猫的节拍位置（单位：拍，可以带整数部分）
    ///   - secondsPerBeat: 当前拍长
    void record(double beatPosition, double spb) {
        phases.push_back(beatPosition - std::round(beatPosition));
        secondsPerBeat.push_back(spb);
    }

    void reset() {
        phases.clear();
        secondsPerBeat.clear();
    }

    Outcome outcome() const {
        if (static_cast<int>(phases.size()) < taps) return Outcome::needMore(taps - static_cast<int>(phases.size()));
        const std::vector<double> used(phases.begin() + warmup, phases.end());
        // 圆周平均：拍内相位映射到圆上
        double sumCos = 0.0, sumSin = 0.0;
        for (double phase : used) {
            sumCos += std::cos(2 * piDouble * phase);
            sumSin += std::sin(2 * piDouble * phase);
        }
        const double count = static_cast<double>(used.size());
        const double resultant = std::min(1.0, std::hypot(sumCos, sumSin) / count);
        const double meanPhase = std::atan2(sumSin, sumCos) / (2 * piDouble);  // -0.5…0.5 拍
        double spbSum = 0;
        for (size_t i = warmup; i < secondsPerBeat.size(); ++i) spbSum += secondsPerBeat[i];
        const double spb = spbSum / count;
        // 圆周标准差（拍）→ 毫秒
        const double spreadBeats = std::sqrt(std::max(0.0, -2 * std::log(std::max(1e-9, resultant)))) / (2 * piDouble);
        const double spreadMs = spreadBeats * spb * 1000;
        if (std::fabs(meanPhase) > 0.42) return Outcome::offBeat();
        if (spreadMs > maxSpreadMs) return Outcome::inconsistent(spreadMs);
        return Outcome::done(meanPhase * spb, spreadMs);
    }
};

// MARK: - Per-Device Offset

/// 每个输出设备一份节拍偏移（毫秒）：系统报告的输出延迟经常不准（蓝牙尤其如此），用户校准后按设备记住。
/// 正 = 小猫的拍子往后挪（原来太早），负 = 往前挪。
/// UserDefaults 里存的是字典 [String: Double]；DefaultsStore 只有标量，这里在同一个键下存成 JSON 对象字符串。
class BeatOffsetStore {
public:
    static BeatOffsetStore& shared() {
        static BeatOffsetStore instance;
        return instance;
    }

    struct ClosedRange {
        double lowerBound;
        double upperBound;
    };
    static constexpr ClosedRange range{-300, 500};

private:
    static std::string key() { return "CoolCat.BeatOffsetMs"; }
    /// nullptr = 每次都用 Defaults::standard()（install 换掉实现后也不会悬空）
    DefaultsStore* defaults_ = nullptr;
    std::unordered_map<std::string, double> cache;

    DefaultsStore& defaults() const { return defaults_ ? *defaults_ : Defaults::standard(); }

public:
    explicit BeatOffsetStore(DefaultsStore* defaults = nullptr) : defaults_(defaults) {
        try {
            cache = decode(this->defaults().string(key()).value_or(""));
        } catch (...) {
            cache.clear();  // 存的东西坏了：当成空字典
        }
    }

    /// 没拿到设备标识时用这个键
    static std::string key(const std::optional<std::string>& deviceUID) { return deviceUID.value_or("default"); }

    double offsetMs(const std::optional<std::string>& deviceUID) const {
        auto it = cache.find(key(deviceUID));
        return it == cache.end() ? 0 : it->second;
    }

    void setOffsetMs(double value, const std::optional<std::string>& deviceUID) {
        const double clamped = std::min(range.upperBound, std::max(range.lowerBound, value));
        cache[key(deviceUID)] = clamped;
        defaults().setString(key(), encode(cache));
    }

private:
    // MARK: 字典 ↔ JSON（只处理 {"字符串": 数字} 这一种形状）

    static std::string encode(const std::unordered_map<std::string, double>& dict) {
        std::string out = "{";
        bool first = true;
        for (const auto& entry : dict) {
            if (!first) out += ",";
            first = false;
            out += "\"";
            for (char ch : entry.first) {
                const unsigned char uc = static_cast<unsigned char>(ch);
                if (ch == '"' || ch == '\\') {
                    out += '\\';
                    out += ch;
                } else if (uc < 0x20) {
                    char escaped[8];
                    std::snprintf(escaped, sizeof(escaped), "\\u%04x", uc);
                    out += escaped;
                } else {
                    out += ch;
                }
            }
            char number[40];
            std::snprintf(number, sizeof(number), "%.17g", entry.second);
            out += "\":";
            out += number;
        }
        out += "}";
        return out;
    }

    /// 形状不对返回空字典，数字解析失败抛异常（构造函数兜底成空字典，和 Swift 里 `as? [String: Double] ?? [:]` 一样宽容）
    static std::unordered_map<std::string, double> decode(const std::string& text) {
        std::unordered_map<std::string, double> out;
        size_t i = 0;
        auto skipSpace = [&] {
            while (i < text.size() && (text[i] == ' ' || text[i] == '\n' || text[i] == '\r' || text[i] == '\t')) ++i;
        };
        skipSpace();
        if (i >= text.size() || text[i] != '{') return out;
        ++i;
        while (true) {
            skipSpace();
            if (i >= text.size()) return {};
            if (text[i] == '}') return out;
            if (text[i] == ',') {
                ++i;
                continue;
            }
            if (text[i] != '"') return {};
            ++i;
            std::string name;
            while (i < text.size() && text[i] != '"') {
                if (text[i] == '\\' && i + 1 < text.size()) {
                    ++i;
                    if (text[i] == 'u' && i + 4 < text.size()) {
                        // 只会是 encode 写的控制字符（\u00XX）
                        name += static_cast<char>(std::stoi(text.substr(i + 1, 4), nullptr, 16));
                        i += 4;
                    } else {
                        name += text[i];
                    }
                } else {
                    name += text[i];
                }
                ++i;
            }
            if (i >= text.size()) return {};
            ++i;  // 收尾的引号
            skipSpace();
            if (i >= text.size() || text[i] != ':') return {};
            ++i;
            skipSpace();
            const size_t start = i;
            while (i < text.size() && text[i] != ',' && text[i] != '}' && text[i] != ' ') ++i;
            const std::string token = text.substr(start, i - start);
            size_t used = 0;
            const double value = std::stod(token, &used);  // 不是数字会抛，由构造函数兜底
            if (used == token.size()) out[name] = value;
        }
    }
};

}  // namespace coolcat
