#pragma once
// 从 Sources/CatPlay.swift 翻译：逗猫（光标挑逗 → 蓄力 → 出爪）和喂小鱼干的每日计数。
#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include "Geometry.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Cursor Play

enum class PawSide { left, right };

/// Swift 的带关联值枚举 → kind + 字段
struct PlayEvent {
    enum class Kind {
        /// 出爪那一刻光标还在原地：抓到了（streak = 连续抓到次数）
        caught,
        /// 扑空
        missed,
    };
    Kind kind = Kind::missed;
    /// caught 的关联值
    int streak = 0;

    static PlayEvent caught(int streak) { return {Kind::caught, streak}; }
    static PlayEvent missed() { return {Kind::missed, 0}; }

    bool operator==(const PlayEvent& other) const {
        return kind == other.kind && (kind != Kind::caught || streak == other.streak);
    }
    bool operator!=(const PlayEvent& other) const { return !(*this == other); }
};

/// 逗猫：光标在小猫身前/身侧慢慢晃 → 盯上 → 压低扭屁股蓄力 → 出爪拍。纯逻辑，便于单测。
struct PlayDirector {
    struct Swat {
        PawSide side;
        Pt target;
        float age = 0;
        bool judged = false;
    };

    /// Swift 的具名元组 (left:, right:)
    struct Shoulders {
        Pt left;
        Pt right;
    };

    /// 0..1 盯梢 / 蓄力程度（stalk / swat / streak 在 Swift 是 private(set)：外部只读）
    float stalk = 0;
    std::optional<Swat> swat;
    int streak = 0;

private:
    float cooldown = 0;
    /// 已经扭了多久屁股；扭够了才出爪（真猫扑之前会扭上一阵子）
    float wiggleTime = 0;
    float wiggleNeeded = 1.0f;

public:
    /// 爪子最远够得着的距离（从肩膀算，画布坐标）
    static constexpr float reach = 105;
    /// 出爪到最远所需时间；此刻判定抓没抓到
    static constexpr float strikeTime = 0.12f;
    static constexpr float swatDuration = 0.36f;
    /// 光标离出爪瞄准点多近算"抓到"
    static constexpr float catchRadius = 18;

    /// 0..1 屁股扭动强度（蓄力满了、还没出爪时）
    float wiggle() const {
        if (swat) return 0;
        return std::max(0.0f, std::min(1.0f, (stalk - 0.6f) / 0.25f));
    }

    /// 0..1 出爪伸展程度：0.12s 内伸到底，再用 0.24s 收回
    float extension_() const {
        if (!swat) return 0;
        const Swat& s = *swat;
        if (s.age < strikeTime) return s.age / strikeTime;
        return std::max(0.0f, 1 - (s.age - strikeTime) / (swatDuration - strikeTime));
    }

    /// - Parameters:
    ///   - cursor: 光标在画布上的位置（不在逗猫区时传 nil）
    ///   - speed: 光标速度（画布 px/s）；太快是"捕猎"，不是逗猫
    ///   - available: 小猫此刻有空（没打字、没跳舞、手里没东西……）
    ///   - shoulders: 左右肩膀位置
    std::optional<PlayEvent> update(float dt, std::optional<Pt> cursor, float speed, bool available,
                                    Shoulders shoulders) {
        cooldown = std::max(0.0f, cooldown - dt);
        std::optional<PlayEvent> event;

        // 进行中的出爪：到最远那一刻判定
        if (swat) {
            Swat s = *swat;
            s.age += dt;
            if (!s.judged && s.age >= strikeTime) {
                s.judged = true;
                if (cursor && std::hypot(cursor->x - s.target.x, cursor->y - s.target.y) < catchRadius) {
                    streak += 1;
                    event = PlayEvent::caught(streak);
                    if (streak >= 3) streak = 0;
                } else {
                    streak = 0;
                    event = PlayEvent::missed();
                }
            }
            if (s.age >= swatDuration) {
                swat = std::nullopt;
                cooldown = 0.5f;
                stalk = std::min(stalk, 0.6f);  // 收爪后很快再蓄力
            } else {
                swat = s;
            }
            return event;
        }

        const bool engaged = available && cursor.has_value() && speed < 1400;
        stalk = std::max(0.0f, std::min(1.0f, stalk + (engaged ? dt * 1.4f : -dt * 2)));
        wiggleTime = stalk >= 0.6f ? wiggleTime + dt : 0;

        if (!(engaged && cursor && stalk > 0.85f && wiggleTime >= wiggleNeeded && cooldown <= 0)) return std::nullopt;
        const Pt c = *cursor;
        const float dl = std::hypot(c.x - shoulders.left.x, c.y - shoulders.left.y);
        const float dr = std::hypot(c.x - shoulders.right.x, c.y - shoulders.right.y);
        const PawSide side = dl <= dr ? PawSide::left : PawSide::right;
        if (!(std::min(dl, dr) <= reach)) return std::nullopt;
        swat = Swat{side, c};
        wiggleTime = 0;
        wiggleNeeded = randomFloat(0.7f, 1.3f);
        return std::nullopt;
    }

    /// 出爪时爪子的目标点：肩膀 → 瞄准点，略微冲过头一点更有力
    std::optional<Pt> swatPawTarget(Pt shoulder) const {
        if (!swat) return std::nullopt;
        const Swat& s = *swat;
        const float e = extension_() * 1.06f;
        return Pt{shoulder.x + (s.target.x - shoulder.x) * e, shoulder.y + (s.target.y - shoulder.y) * e};
    }
};

// MARK: - Feeding

/// 喂小鱼干：每天最多 6 条，超过就摇头。按天持久化计数。
struct FeedLog {
    static constexpr int dailyLimit = 6;
    /// Swift 是 private(set)：外部只读
    std::string day;
    int count = 0;

    /// Swift 的 init(defaults: = .standard, today:)：C++ 默认参数只能放末尾，所以拆成两个构造函数
    FeedLog(DefaultsStore& defaults, const std::string& today) {
        const std::optional<std::string> savedDay = defaults.string("CoolCat.FeedDay");
        day = today;
        count = savedDay == today ? static_cast<int>(defaults.number("CoolCat.FeedCount").value_or(0)) : 0;
    }

    explicit FeedLog(const std::string& today) : FeedLog(Defaults::standard(), today) {}

    bool isFull() const { return count >= dailyLimit; }

    /// 新的一天自动清零
    void roll(const std::string& today) {
        if (today != day) {
            day = today;
            count = 0;
        }
    }

    void recordMeal(DefaultsStore& defaults = Defaults::standard()) {
        count += 1;
        defaults.setString("CoolCat.FeedDay", day);
        defaults.setNumber("CoolCat.FeedCount", count);
    }
};

}  // namespace coolcat
