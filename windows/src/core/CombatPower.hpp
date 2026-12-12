#pragma once

// 对应 Sources/CombatPower.swift：战斗力、体力的规则和自家猫的存档（键名和 macOS 版一样）

#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <utility>

#include "Platform.hpp"

namespace coolcat {

// MARK: - Combat Power

/// 战斗力：每只猫 10 起步，满级 100，最低 1。名片里带着（CatProfile.power），旧版本没写的当 10。
///
///     普通打架（串门时打起来）：赢 +1，输 −1
///     约架（八角笼，两边都点了头）：按胜率定涨跌，赢 +round(8 × 输的几率)，输 −round(8 × 赢的几率)，至少 1；
///         两边用同一个胜率算，一个涨多少另一个就跌多少，长期期望是 0（挑软柿子刷分、躲着不应战都占不到便宜）
///     飞爪抓来打的：友谊赛，两边战斗力都不变
///
/// 胜率：我 / (我 + 对方)，夹在 5%…95%；飞爪抓来的在人家地盘上，自家猫的赔率再乘 7/3
namespace CombatPower {
inline constexpr int initial = 10;
inline constexpr int maximum = 100;
inline constexpr int minimum = 1;
inline constexpr double minChance = 0.05;
inline constexpr double maxChance = 0.95;
/// 主场优势：赔率乘数
inline constexpr double homeOdds = 0.7 / 0.3;
/// 约架的分量：势均力敌时一场涨跌这一半
inline constexpr double arenaStakes = 8.0;

/// 这一架是什么性质（决定涨跌多少）
/// friendly：飞爪抓来打的友谊赛，不涨不跌（抓的一方照样累）
enum class Bout { casual, friendly, challenger, challenged };

inline int clamp(int value) { return std::min(maximum, std::max(minimum, value)); }

}  // namespace CombatPower

// MARK: - Stamina

/// 体力：0…100，满的起步。打一架就累（输的更累），歇着、吃小鱼干慢慢回来；太累了（低于 15）不打架、不接战书。
///
///     普通打架、放飞爪：赢 −10，输 −20      约架：赢 −20，输 −30      被飞爪抓走的一方不扣
///     在座位上歇着每分钟 +1，出门溜达每分钟 +0.4（App 没开的时候也算歇着）；喂一条小鱼干 +15
namespace Stamina {
inline constexpr int maximum = 100;
/// 低于这个就太累了
inline constexpr int tiredBelow = 15;
inline constexpr double restPerMinute = 1.0;
inline constexpr double roamPerMinute = 0.4;
inline constexpr int perFish = 15;

inline int clamp(int value) { return std::min(maximum, std::max(0, value)); }
inline bool isTired(int value) { return value < tiredBelow; }

/// 打一架累掉多少
inline int cost(CombatPower::Bout bout, bool won) {
    const bool light = bout == CombatPower::Bout::casual || bout == CombatPower::Bout::friendly;
    return light ? (won ? 10 : 20) : (won ? 20 : 30);
}
}  // namespace Stamina

namespace CombatPower {

/// 体力打折以后的战斗力：体力见底只剩一半的劲
inline double effective(int power, int stamina) {
    return static_cast<double>(clamp(power)) *
           (0.5 + 0.5 * static_cast<double>(Stamina::clamp(stamina)) / static_cast<double>(Stamina::maximum));
}

/// 我这边打赢的几率（体力不传就当满的）
inline double winChance(int mine, int theirs, bool homeEdge = false, int myStamina = Stamina::maximum,
                        int theirStamina = Stamina::maximum) {
    double odds = effective(mine, myStamina) / effective(theirs, theirStamina);
    if (homeEdge) odds *= homeOdds;
    return std::min(maxChance, std::max(minChance, odds / (1 + odds)));
}

/// 这一架打完战斗力涨跌多少。chance 是自己这边开打时的胜率（约架按它定涨跌，别的不看）
inline int delta(Bout bout, bool won, double chance = 0.5) {
    switch (bout) {
        case Bout::casual: return won ? 1 : -1;
        case Bout::friendly: return 0;
        case Bout::challenger:
        case Bout::challenged: {
            const double odds = std::min(maxChance, std::max(minChance, chance));
            const double stake = won ? arenaStakes * (1 - odds) : arenaStakes * odds;
            const int points = std::max(1, static_cast<int>(std::lround(stake)));
            return won ? points : -points;
        }
    }
    return 0;
}

/// 打完以后的战斗力（夹在 1…100）
inline int applying(Bout bout, bool won, int power, double chance = 0.5) {
    return clamp(clamp(power) + delta(bout, won, chance));
}

/// 涨跌写成「+5」「−10」「±0」
inline std::string describe(int delta) {
    if (delta > 0) return "+" + std::to_string(delta);
    if (delta < 0) return "−" + std::to_string(-delta);
    return "±0";
}

}  // namespace CombatPower

/// 小猫面板键盘下面显示的战斗力和体力
struct CombatBadge {
    int power = CombatPower::initial;
    int stamina = Stamina::maximum;
    bool operator==(const CombatBadge& other) const { return power == other.power && stamina == other.stamina; }
};

/// 涨跌前后
struct PowerChange {
    int before = 0;
    int after = 0;
    bool operator==(const PowerChange& other) const { return before == other.before && after == other.after; }
};

/// 自家猫的体力（存数值和上次结算的时间，重新打开 App 时把关着的这段补成歇着）
class MyStamina {
public:
    static constexpr const char* key = "CoolCat.Stamina";
    static constexpr const char* timeKey = "CoolCat.StaminaTime";

    static MyStamina& shared() {
        static MyStamina instance(Defaults::standard(), now());
        return instance;
    }

    MyStamina(DefaultsStore& defaults, Date at) : defaults_(defaults) {
        exact_ = defaults.number(key).value_or(static_cast<double>(Stamina::maximum));
        lastTick_ = defaults.number(timeKey).value_or(at);
        regen(at, true);
        save(at);
    }

    int value() const { return static_cast<int>(std::floor(exact_)); }
    bool isTired() const { return Stamina::isTired(value()); }

    /// 每帧推一下：歇着（在座位上）回得快，出门溜达回得慢；最多半分钟存一次
    void tick(Date at, bool resting) {
        regen(at, resting);
        if (at - lastSaved_ > 30) save(at);
    }

    /// 吃了一条小鱼干
    void feed(Date at) {
        regen(at, true);
        exact_ = std::min(static_cast<double>(Stamina::maximum), exact_ + Stamina::perFish);
        save(at);
    }

    /// 打完一架：扣体力、马上存，返回扣之前、之后
    PowerChange spend(CombatPower::Bout bout, bool won, Date at) {
        regen(at, true);
        const int before = value();
        exact_ = std::max(0.0, exact_ - Stamina::cost(bout, won));
        save(at);
        return {before, value()};
    }

private:
    void regen(Date at, bool resting) {
        const double minutes = std::max(0.0, (at - lastTick_) / 60);
        lastTick_ = at;
        const double rate = resting ? Stamina::restPerMinute : Stamina::roamPerMinute;
        exact_ = std::min(static_cast<double>(Stamina::maximum), exact_ + minutes * rate);
    }

    void save(Date at) {
        lastSaved_ = at;
        defaults_.setNumber(key, exact_);
        defaults_.setNumber(timeKey, lastTick_);
    }

    DefaultsStore& defaults_;
    double exact_ = Stamina::maximum;
    Date lastTick_ = 0;
    Date lastSaved_ = -1e18;
};

/// 自家猫的战斗力（存在 CoolCat.CombatPower 里）
class MyCombatPower {
public:
    static constexpr const char* key = "CoolCat.CombatPower";

    static MyCombatPower& shared() {
        static MyCombatPower instance(Defaults::standard());
        return instance;
    }

    explicit MyCombatPower(DefaultsStore& defaults) : defaults_(defaults) {
        value_ = CombatPower::clamp(static_cast<int>(defaults.number(key).value_or(CombatPower::initial)));
    }

    int value() const { return value_; }

    /// 记一架的输赢：马上存（约架开打前就记上，中途退出、断网也躲不掉），返回涨跌前后
    PowerChange record(CombatPower::Bout bout, bool won, double chance = 0.5) {
        const int before = value_;
        value_ = CombatPower::applying(bout, won, before, chance);
        defaults_.setNumber(key, value_);
        return {before, value_};
    }

private:
    DefaultsStore& defaults_;
    int value_ = CombatPower::initial;
};

}  // namespace coolcat
