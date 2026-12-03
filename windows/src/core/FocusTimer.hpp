#pragma once
// Sources/FocusTimer.swift 逐段翻译：番茄钟的纯逻辑（时间由调用方传入）。
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <string>
#include <vector>

namespace coolcat {

// MARK: - Focus Timer

/// 番茄钟：专注 N 分钟 → 休息 5 分钟（每完成 4 个番茄长休息 15 分钟）→ 回到空闲，等你开始下一个。
///
/// 纯逻辑：时间由调用方传入。用墙上时间（秒）而不是单调时钟：合上盖子睡一觉，番茄钟照样往前走
struct FocusTimer {
    enum class Phase { idle, focusing, resting };

    struct Event {
        enum class Kind {
            /// 专注到点：今天第几个番茄、接下来休息几分钟
            focusDone,
            /// 休息结束
            restDone,
        };
        Kind kind = Kind::restDone;
        /// focusDone(count:restMinutes:)
        int count = 0;
        int restMinutes = 0;

        static Event focusDone(int count, int restMinutes) { return {Kind::focusDone, count, restMinutes}; }
        static Event restDone() { return {Kind::restDone, 0, 0}; }

        friend bool operator==(const Event& a, const Event& b) {
            return a.kind == b.kind && a.count == b.count && a.restMinutes == b.restMinutes;
        }
        friend bool operator!=(const Event& a, const Event& b) { return !(a == b); }
    };

    /// 菜单里给的专注时长（分钟），第一个是默认
    static const std::vector<int>& choices() {
        static const std::vector<int> values = {25, 45, 15};
        return values;
    }
    static constexpr int longRestEvery = 4;

    /// 休息时长（秒）：调试时可以改短
    double restDuration = 5 * 60;
    double longRestDuration = 15 * 60;

    explicit FocusTimer(std::string day, int completedToday = 0)
        : completedToday_(completedToday), day_(std::move(day)) {}

    Phase phase() const { return phase_; }
    double startedAt() const { return startedAt_; }
    double endsAt() const { return endsAt_; }
    /// 这个番茄定的专注时长（秒）：「跳过休息」时照这个时长接着来
    double focusDuration() const { return focusDuration_; }
    /// 今天完成了几个（day 是 "yyyy-MM-dd"，换天清零）
    int completedToday() const { return completedToday_; }
    const std::string& day() const { return day_; }

    bool isRunning() const { return phase_ != Phase::idle; }

    /// 开始专注（正在专注 / 休息时也可以直接重新开始）
    void startFocus(double duration, double now) {
        phase_ = Phase::focusing;
        focusDuration_ = std::max(1.0, duration);
        startedAt_ = now;
        endsAt_ = now + focusDuration_;
    }

    /// 休息时「跳过休息」：马上开始下一个同样长的番茄
    void skipRest(double now) {
        if (phase_ != Phase::resting) return;
        startFocus(focusDuration_, now);
    }

    /// 提前结束：这个番茄不算完成
    void stop() { phase_ = Phase::idle; }

    /// 这一段还剩几秒（空闲时 0）
    double remaining(double now) const { return phase_ == Phase::idle ? 0 : std::max(0.0, endsAt_ - now); }

    /// 这一段还剩的比例：1 = 刚开始，0 = 到点
    double fractionLeft(double now) const {
        const double total = endsAt_ - startedAt_;
        if (phase_ == Phase::idle || !(total > 0)) return 0;
        return std::max(0.0, std::min(1.0, (endsAt_ - now) / total));
    }

    /// 每秒喂一次时间：到点就进入下一段。合盖睡过了好几段时，一次补齐（先完成专注，再结束休息）
    std::vector<Event> update(double now, const std::string& today) {
        if (today != day_) {
            day_ = today;
            completedToday_ = 0;
        }
        std::vector<Event> events;
        if (phase_ == Phase::focusing && now >= endsAt_) {
            completedToday_ += 1;
            const bool isLong = completedToday_ % longRestEvery == 0;
            const double rest = isLong ? longRestDuration : restDuration;
            // Int((rest / 60).rounded())：.rounded() 是四舍五入（.5 远离 0），和 std::round 一样
            events.push_back(Event::focusDone(completedToday_, std::max(1, static_cast<int>(std::round(rest / 60)))));
            phase_ = Phase::resting;
            // 休息从专注到点那一刻算起，不从「这一秒才发现」算起
            startedAt_ = endsAt_;
            endsAt_ += rest;
        }
        if (phase_ == Phase::resting && now >= endsAt_) {
            events.push_back(Event::restDone());
            phase_ = Phase::idle;
        }
        return events;
    }

    /// 倒计时文字："24:59"，一小时以上 "1:05:00"
    static std::string clock(double seconds) {
        const int total = static_cast<int>(std::ceil(seconds));
        char buffer[32];
        if (total >= 3600) {
            std::snprintf(buffer, sizeof buffer, "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60);
        } else {
            std::snprintf(buffer, sizeof buffer, "%02d:%02d", total / 60, total % 60);
        }
        return buffer;
    }

    friend bool operator==(const FocusTimer& a, const FocusTimer& b) {
        return a.restDuration == b.restDuration && a.longRestDuration == b.longRestDuration && a.phase_ == b.phase_ &&
               a.startedAt_ == b.startedAt_ && a.endsAt_ == b.endsAt_ && a.focusDuration_ == b.focusDuration_ &&
               a.completedToday_ == b.completedToday_ && a.day_ == b.day_;
    }
    friend bool operator!=(const FocusTimer& a, const FocusTimer& b) { return !(a == b); }

private:
    Phase phase_ = Phase::idle;
    double startedAt_ = 0;
    double endsAt_ = 0;
    double focusDuration_ = 25 * 60;
    int completedToday_ = 0;
    std::string day_;
};

/// FocusTimer.Phase.apiName（AgentControl.swift 里的 extension）
inline const char* apiName(FocusTimer::Phase phase) {
    switch (phase) {
        case FocusTimer::Phase::idle: return "idle";
        case FocusTimer::Phase::focusing: return "focusing";
        case FocusTimer::Phase::resting: return "resting";
    }
    return "idle";
}

}  // namespace coolcat
