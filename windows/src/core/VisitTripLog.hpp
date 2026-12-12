#pragma once
// 自家猫这趟串门的小纸条：Sources/VisitTripLog.swift 逐段翻译（纯逻辑）。
#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <vector>
#include "Platform.hpp"
#include "VisitFight.hpp"
#include "VisitInteraction.hpp"

namespace coolcat {

// MARK: - Trip Log

/// 自家猫这趟在同事家遇到的事：攒成一张小纸条。吃了亏马上贴在空座位上，回家后整理成「串门小报告」跟着猫
/// Swift 里的字段都是 private(set)：只在本类里写（照 InjuryState 的写法留成公开字段）
struct VisitTripLog {
    int hits = 0;
    int bullies = 0;
    int fish = 0;
    /// 被拴住的时刻、主人家说要拴多久、实际拴了多久（松开或回家时才知道）
    std::optional<Date> leashedAt;
    double leashSpan = 0;
    std::optional<double> leashHeld;
    /// 家里有急事，挣断绳子跑回来的
    bool brokeFree = false;
    /// 打了一架：赢了没有、输了落下哪些伤
    std::optional<bool> fightWon;
    std::vector<FightInjury> injuries;

    bool isEmpty() const { return hits == 0 && bullies == 0 && fish == 0 && !leashedAt && !fightWon; }

    /// 吃亏了（挨揍、被揪尾巴、被拴、打输）：值得主人马上知道
    bool gotHurt() const { return hits > 0 || bullies > 0 || leashedAt.has_value() || fightWon == false; }

    /// - seconds: 拴多久（主人家发来的，已经过 VisitorLeash.maxDuration 封顶）
    void record(VisitEvent event, std::optional<double> seconds, Date date) {
        switch (event) {
            case VisitEvent::hit: hits += 1; break;
            case VisitEvent::bully: bullies += 1; break;
            case VisitEvent::feed: fish += 1; break;
            case VisitEvent::leash:
                leashedAt = date;
                leashSpan = seconds.value_or(VisitorLeash::maxDuration);
                break;
            case VisitEvent::unleash:
                if (leashedAt && !leashHeld) leashHeld = std::min(date - *leashedAt, leashSpan);
                break;
        }
    }

    void recordFight(bool won, const std::vector<FightInjury>& injuries) {
        fightWon = won;
        this->injuries = won ? std::vector<FightInjury>{} : injuries;
    }

    /// 家里有急事（开会、agent 等你……）：还拴着就挣断绳子跑回来
    void breakFree(Date date) {
        if (!leashedAt || leashHeld) return;
        brokeFree = true;
        record(VisitEvent::unleash, std::nullopt, date);
    }

    /// 回家了：还拴着就按拴到现在算（断线、叫回来了）
    void finish(Date date) { record(VisitEvent::unleash, std::nullopt, date); }

    /// 一件事一行，要紧的在前面
    std::vector<std::string> lines() const {
        std::vector<std::string> lines;
        if (fightWon) {
            if (*fightWon) {
                lines.push_back("🏆 和它家的猫打了一架，打赢了");
            } else {
                lines.push_back(injuries.empty() ? "🥊 打架打输了" : "🥊 打架打输了：" + FightInjuryDescribe(injuries));
            }
        }
        if (hits > 0) lines.push_back(hits == 1 ? "👊 挨了一拳" : "👊 挨了 " + std::to_string(hits) + " 拳");
        if (bullies > 0) {
            lines.push_back(bullies == 1 ? "😈 被揪了尾巴" : "😈 被揪了 " + std::to_string(bullies) + " 次尾巴");
        }
        if (leashedAt) {
            if (leashHeld) {
                const double held = *leashHeld;
                const std::string base =
                    held < 60 ? "🪢 被拴了一会儿" : "🪢 被拴了 " + std::to_string(static_cast<int>(held / 60)) + " 分钟";
                lines.push_back(brokeFree ? base + "，家里有急事，挣断绳子跑回来了" : base);
            } else {
                const std::string span =
                    leashSpan < 60 ? std::to_string(std::max(1, static_cast<int>(std::round(leashSpan)))) + " 秒"
                                   : std::to_string(static_cast<int>(std::ceil(leashSpan / 60))) + " 分钟";
                lines.push_back("🪢 被拴起来了，要拴 " + span + "（菜单栏上有倒计时）");
            }
        }
        if (fish > 0) lines.push_back(fish == 1 ? "🐟 吃了一条小鱼干" : "🐟 吃了 " + std::to_string(fish) + " 条小鱼干");
        return lines;
    }

    friend bool operator==(const VisitTripLog& a, const VisitTripLog& b) {
        return a.hits == b.hits && a.bullies == b.bullies && a.fish == b.fish && a.leashedAt == b.leashedAt &&
               a.leashSpan == b.leashSpan && a.leashHeld == b.leashHeld && a.brokeFree == b.brokeFree &&
               a.fightWon == b.fightWon && a.injuries == b.injuries;
    }
    friend bool operator!=(const VisitTripLog& a, const VisitTripLog& b) { return !(a == b); }
};

/// 小本本里的一趟串门
struct VisitTripRecord {
    Date date = 0;
    std::string host;
    std::vector<std::string> lines;
    /// 吃亏了（日记上盖个红章）
    bool gotHurt = false;

    std::string summary() const {
        std::string out;
        for (size_t i = 0; i < lines.size(); ++i) {
            if (i > 0) out += "、";
            out += lines[i];
        }
        return out;
    }

    friend bool operator==(const VisitTripRecord& a, const VisitTripRecord& b) {
        return a.date == b.date && a.host == b.host && a.lines == b.lines && a.gotHurt == b.gotHurt;
    }
    friend bool operator!=(const VisitTripRecord& a, const VisitTripRecord& b) { return !(a == b); }
};

}  // namespace coolcat
