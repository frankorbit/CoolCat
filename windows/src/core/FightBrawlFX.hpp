#pragma once
// 扭打那团烟尘的动画节奏：Sources/FightBrawlFX.swift 逐段翻译（纯逻辑，只由时间算出来）。
#include <algorithm>
#include <cstdint>
#include <initializer_list>
#include <optional>
#include <string>
#include <vector>
#include "Geometry.hpp"

namespace coolcat {

/// 很小的确定性随机数：同一个种子每次排出同一场架（预览和屏幕上一致）
struct SplitMix {
private:
    uint64_t state;

public:
    explicit SplitMix(uint64_t seed) : state(seed + 0x9E3779B97F4A7C15ull) {}

    float next() {
        state = state + 0x9E3779B97F4A7C15ull;
        uint64_t mixed = state;
        mixed = (mixed ^ (mixed >> 30)) * 0xBF58476D1CE4E5B9ull;
        mixed = (mixed ^ (mixed >> 27)) * 0x94D049BB133111EBull;
        mixed ^= mixed >> 31;
        return static_cast<float>(static_cast<double>(mixed >> 11) / static_cast<double>(1ull << 53));
    }

    /// 和 next() 推进同样的状态，但按 Swift 的 CGFloat（Double）精度返回：八角笼剧本要和 Mac 一拳不差
    double nextDouble() {
        state = state + 0x9E3779B97F4A7C15ull;
        uint64_t mixed = state;
        mixed = (mixed ^ (mixed >> 30)) * 0xBF58476D1CE4E5B9ull;
        mixed = (mixed ^ (mixed >> 27)) * 0x94D049BB133111EBull;
        mixed ^= mixed >> 31;
        return static_cast<double>(mixed >> 11) / static_cast<double>(1ull << 53);
    }

    /// 不用存状态的随机数：同样的几个数进来，同样的数出去（边缘「沸腾」、火星方向用）
    /// Swift 里是可变参数 hash(_ values: Int...)：调用写成 SplitMix::hash({a, b, c})
    static float hash(std::initializer_list<int> values) {
        uint64_t seed = 1469;
        for (int value : values) seed = seed * 31 + static_cast<uint64_t>(static_cast<int64_t>(value));
        SplitMix generator(seed);
        return generator.next();
    }
};

// MARK: - Brawl Animation

/// 扭打那团烟尘的动画，照漫画的打法编排：
/// - 每一下命中都定格一小下（hitstop），烟尘被打得一扁一鼓、往旁边一滚；
/// - 「啪！」的爆炸星先冲过头，再抖两下缩回去；重击还有三道爪痕划过，白热冷却成橙红；
/// - 爪子尾巴从烟里一伸一缩，两双生气的眼睛在烟里打转，挨打那一下挤成「> <」；
/// - 毛和火星往外飞、带重力落下，地上扬起小尘团；最后「噗」地散开，撒一把小星星。
/// 节奏参考 pixelfx 的卡通 POW、爪击和定格（https://github.com/patch-gg/pixelfx ，MIT），画法全部重写成矢量 Q 版。
/// 整段只由时间算出来（不存状态）：屏幕上实时画、预览拼帧是同一套
struct BrawlFX {
    struct Hit {
        float time = 0;
        /// 打在烟尘边上的哪个方向
        float angle = 0;
        std::string label;
        /// 重击：爆炸星更大、带三道爪痕
        bool heavy = false;
    };

    struct Poke {
        float start = 0;
        float angle = 0;
        /// 哪只猫的爪子（0 = 自家猫，1 = 客人）
        int fighter = 0;
    };

    float duration = 0;
    std::vector<Hit> hits;
    std::vector<Poke> pokes;

    /// 命中定格多久
    static constexpr float hitStop = 0.07f;
    /// 爆炸星从冲出来到缩没的时长
    static constexpr float burstLife = 0.42f;
    /// 最后散开的那一下
    static constexpr float poofTime = 0.3f;

    // Swift 里是 private static let
    static const std::vector<std::string>& labels() {
        static const std::vector<std::string> all = {"啪！", "砰！", "喵！", "嗷！", "嘭！"};
        return all;
    }

    BrawlFX(uint64_t seed, float duration) : duration(duration) {
        SplitMix rng(seed);
        float time = 0.12f;
        int index = 0;
        while (time < duration - poofTime - 0.2f) {
            const bool heavy = index % 3 == 2;
            const float angle = rng.next() * 2 * kPi;
            const std::string& label = labels()[static_cast<size_t>(static_cast<int>(rng.next() * 5) % 5)];
            hits.push_back(Hit{time, angle, label, heavy});
            time += 0.3f + rng.next() * 0.16f;
            index += 1;
        }
        float pokeTime = 0.05f;
        while (pokeTime < duration - poofTime) {
            const float angle = rng.next() * 2 * kPi;
            pokes.push_back(Poke{pokeTime, angle, static_cast<int>(pokes.size() % 2)});
            pokeTime += 0.08f + rng.next() * 0.07f;
        }
    }

    /// 动作时间：命中那一下停住（定格），之后接着走
    float motionTime(float time) const {
        float out = time;
        for (const Hit& hit : hits) out -= std::min(std::max(0.0f, time - hit.time), hitStop);
        return out;
    }

    /// 正在定格吗（挨打那一下眼睛挤成「> <」）
    bool isFrozen(float time) const {
        return std::any_of(hits.begin(), hits.end(),
                           [&](const Hit& hit) { return time >= hit.time && time < hit.time + hitStop; });
    }

    /// sinceLastHit 的具名元组 (since:, hit:)
    struct SinceHit {
        float since = 0;
        Hit hit;
    };

    /// 最近一下命中过去多久了（烟尘被打扁、回弹用）
    std::optional<SinceHit> sinceLastHit(float time) const {
        for (auto it = hits.rbegin(); it != hits.rend(); ++it) {
            if (it->time <= time) return SinceHit{time - it->time, *it};
        }
        return std::nullopt;
    }
};

}  // namespace coolcat
