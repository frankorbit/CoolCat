#pragma once

// 对应 Sources/FishJar.swift：围观八角笼押小鱼干的赔率（Wager）和押注用的鱼干罐（MyFishJar）

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <string>

#include "CombatPower.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Wager

/// 围观八角笼押小鱼干：和「庄家」对赌，赔率按开打时的胜率算（谁都不用给谁转账，只在自己机器上记账）。
///
///     押哪边胜率是 p：赢了连本带利拿回 ⌊押的 ÷ p⌋（至少拿回本钱），输了押的就没了
///     向下取整：长期期望略小于 0，刷不出鱼干。一场最多押 5 条，只能押一边；准备时间倒数完就不能再押
struct Wager {
    static constexpr int maxStake = 5;

    /// 押中了连本带利拿回多少（chance：押的那边开打时的胜率）
    static int payout(int stake, double chance) {
        if (stake <= 0) return 0;
        const double odds = std::min(CombatPower::maxChance, std::max(CombatPower::minChance, chance));
        return std::max(stake, static_cast<int>(std::floor(static_cast<double>(stake) / odds)));
    }

    /// 赔率写成「×1.9」（押 1 条理论上拿回多少）
    static std::string describe(double chance) {
        const double odds = std::min(CombatPower::maxChance, std::max(CombatPower::minChance, chance));
        char text[32];
        std::snprintf(text, sizeof text, "×%.1f", 1 / odds);
        return text;
    }
};

// MARK: - Fish Jar

/// 鱼干罐：押注用的小鱼干（和每天喂猫的 6 条分开算）。第一次用有 10 条；每天第一次打开时不到 5 条的补到 5 条（低保），
/// 押赢了往里加、押了先从里面扣（这场没打成退回来）。存在 CoolCat.FishJar / CoolCat.FishJarDay
class MyFishJar {
public:
    static constexpr const char* key = "CoolCat.FishJar";
    static constexpr const char* dayKey = "CoolCat.FishJarDay";
    static constexpr int initial = 10;
    static constexpr int allowance = 5;
    /// 罐子装不下更多了（防止数字太离谱）
    static constexpr int capacity = 9999;

    /// 按本地日历算的「今天」（yyyy-MM-dd）
    static std::string today(Date date = now()) {
        const LocalTime c = localTime(date);
        char text[32];
        std::snprintf(text, sizeof text, "%04d-%02d-%02d", c.year, c.month, c.day);
        return text;
    }

    static MyFishJar& shared() {
        static MyFishJar instance(Defaults::standard(), today());
        return instance;
    }

    MyFishJar(DefaultsStore& defaults, const std::string& todayKey) : defaults_(defaults) {
        day_ = defaults.string(dayKey).value_or("");
        value_ = static_cast<int>(defaults.number(key).value_or(initial));
        refill(todayKey);
    }

    int value() const { return value_; }

    /// 新的一天：不到低保的补到低保
    void refill(const std::string& todayKey = today()) {
        if (todayKey == day_) return;
        day_ = todayKey;
        value_ = std::max(value_, allowance);
        save();
    }

    /// 拿出几条（押注）：不够就一条也不拿
    bool take(int count, const std::string& todayKey = today()) {
        refill(todayKey);
        if (count <= 0 || value_ < count) return false;
        value_ -= count;
        save();
        return true;
    }

    /// 放回去几条（押赢了、这场没打成退回来）
    void add(int count) {
        if (count <= 0) return;
        value_ = std::min(capacity, value_ + count);
        save();
    }

private:
    void save() {
        defaults_.setNumber(key, value_);
        defaults_.setString(dayKey, day_);
    }

    DefaultsStore& defaults_;
    std::string day_;
    int value_ = initial;
};

}  // namespace coolcat
