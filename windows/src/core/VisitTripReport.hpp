#pragma once
// 串门小报告：Sources/VisitTripReport.swift 里不碰窗口的部分（常量、小本本这一页怎么拼、气泡贴在哪）。
// Swift 里这些是 extension VisitCompanion 的成员；VisitCompanion 另外移植，这里先放进 struct VisitTripReport，
// 用到的 VisitCompanion 状态（memory、notebook、tripHistory）作为参数传进来。
// 留给 Windows 外壳（要建 / 挪 VisitBubbleWindow）：VisitTripNote、logTrip、tripFinished 里贴纸条的那半、showTripNote、
// dismissTripNote、stepTripNote。tripFinished 里记日记、拼小报告文字的那半在 finishTrip 里。
#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>
#include "Geometry.hpp"
#include "NotebookArt.hpp"
#include "Platform.hpp"
#include "VisitFight.hpp"
#include "VisitInteraction.hpp"
#include "VisitNotebook.hpp"
#include "VisitTripLog.hpp"

namespace coolcat {

// MARK: - Companion

struct VisitTripReport {
    /// 在外面吃了亏的纸条：猫回来之前一直贴着（拴最多 10 分钟，留足余量）
    static constexpr double alertNoteDuration = 15 * 60;
    /// 吃了亏回来的小报告：贴 10 分钟，你离开电脑回来也看得到；点 × 收起
    static constexpr double hurtReportDuration = 10 * 60;
    /// 只是吃了鱼、打赢了架：看一眼就行
    static constexpr double happyReportDuration = 30;
    /// 小本本里留几趟
    static constexpr int tripHistoryLimit = 6;

    /// logTrip 里贴纸条的抬头：「⚠️ 你家猫在「某某」家」（纸条正文是 log.lines()）
    static std::string alertHeader(const std::string& hostName) { return "⚠️ 你家猫在「" + hostName + "」家"; }

    /// tripFinished 拼出来的小报告：抬头、正文、贴多久（贴纸条交给外壳）
    struct Report {
        std::string header;
        std::vector<std::string> lines;
        double duration = 0;
    };

    /// tripFinished 里不碰窗口的那半：收尾这趟的 log，记进 tripHistory（最新的在前，最多 tripHistoryLimit 趟），
    /// 拼好回家的小报告。没遇到事（log 是空的）返回 nil，什么也不记
    static std::optional<Report> finishTrip(VisitTripLog log, const std::string& hostName, Date date,
                                            std::vector<VisitTripRecord>& tripHistory) {
        log.finish(date);
        if (log.isEmpty()) return std::nullopt;
        const std::vector<std::string> lines = log.lines();
        const VisitTripRecord record{date, hostName, lines, log.gotHurt()};
        tripHistory.insert(tripHistory.begin(), record);
        if (static_cast<int>(tripHistory.size()) > tripHistoryLimit) tripHistory.pop_back();
        const std::string header =
            log.gotHurt() ? "🤕 从「" + hostName + "」家回来了" : "😋 从「" + hostName + "」家回来了";
        return Report{header, lines, log.gotHurt() ? hurtReportDuration : happyReportDuration};
    }

    // MARK: Notebook

    /// 小本本这一刻的样子：自己的伤、记仇记恩、来过的客人、战绩、串门日记。
    /// injuries 默认取 MyInjuries.shared.state（和 Swift 一样）
    static NotebookPage notebookPage(const std::string& catName, Date date, const VisitMemory& memory,
                                     const VisitNotebook& notebook, const std::vector<VisitTripRecord>& tripHistory,
                                     const InjuryState& state = MyInjuries::shared().state) {
        const std::unordered_set<FightInjury> current = state.current(date);
        std::vector<FightInjury> injuries(current.begin(), current.end());
        std::sort(injuries.begin(), injuries.end(), [](FightInjury a, FightInjury b) {
            return std::string(rawValue(a)) < std::string(rawValue(b));
        });
        std::optional<int> heal;
        if (!injuries.empty() && state.healAt) {
            heal = std::max(1, static_cast<int>(std::ceil((*state.healAt - date) / 60)));
        }
        std::unordered_map<std::string, CatProfile> looks;
        const std::vector<VisitGuestEntry> recent = notebook.recentGuests();
        for (const VisitGuestEntry& guest : recent) looks[guest.name()] = guest.profile;
        NotebookPage page;
        page.catName = catName;
        page.date = date;
        page.injuries = injuries;
        page.healMinutes = heal;
        page.friends = memory.friends(date);
        page.guests = recent;
        page.fightsWon = notebook.fightsWon;
        page.fightsLost = notebook.fightsLost;
        page.diary = tripHistory;
        page.looks = looks;
        return page;
    }
};

/// 气泡贴在哪：猫头顶（或空座位）的屏幕坐标、所在屏幕的可见范围、贴屏幕边时的淡出
struct HomeBubbleAnchor {
    Pt point;
    Rect bounds;
    float edgeAlpha = 1;
};

}  // namespace coolcat
