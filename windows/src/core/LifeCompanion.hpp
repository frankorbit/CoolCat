#pragma once
// 从 Sources/LifeCompanion.swift 翻译：电池状态、生活陪伴事件（深夜、早晨咖啡、低电量、插电、久坐）。
// 和 Swift 版的差别：
//   · PowerSourceProbe 在 macOS 上读 IOKit；这里只是个口子，平台用 PowerSourceProbe::install 装上读法
//     （Windows：GetSystemPowerStatus，放 win/），没装时 read() 返回 nil（当台式机）
//   · Calendar 参数去掉：一律用本机本地时间（Platform.hpp 的 localTime）
#include <cstdio>
#include <functional>
#include <optional>
#include <string>
#include <unordered_set>
#include <vector>
#include "Platform.hpp"

namespace coolcat {

// MARK: - Power Source

struct BatteryStatus {
    /// 0...100
    int percent = 0;
    /// 接着电源（不一定在充：满电时也是 true）
    bool onAC = false;

    friend bool operator==(const BatteryStatus& a, const BatteryStatus& b) {
        return a.percent == b.percent && a.onAC == b.onAC;
    }
    friend bool operator!=(const BatteryStatus& a, const BatteryStatus& b) { return !(a == b); }
};

/// 读取内置电池状态。台式机没有电池时返回 nil。具体读法由平台装上
struct PowerSourceProbe {
    using Reader = std::function<std::optional<BatteryStatus>()>;

    static void install(Reader reader) { slot() = std::move(reader); }

    static std::optional<BatteryStatus> read() {
        const Reader& reader = slot();
        return reader ? reader() : std::nullopt;
    }

private:
    static Reader& slot() {
        static Reader reader;
        return reader;
    }
};

// MARK: - Life Companion

struct LifeEvent {
    enum class Kind {
        /// 深夜提醒睡觉（文案已带时间）
        nightReminder,
        /// 今天第一次在早上开工
        morningCoffee,
        /// 电量跌破 20% / 10%
        lowBattery,
        /// 刚插上电源
        pluggedIn,
        /// 连续工作了这么多分钟
        workBreak,
    };

    Kind kind = Kind::morningCoffee;
    /// nightReminder 的文案
    std::string text;
    /// lowBattery 的电量
    int percent = 0;
    /// workBreak(minutes:)
    int minutes = 0;

    static LifeEvent nightReminder(std::string text) { return {Kind::nightReminder, std::move(text), 0, 0}; }
    static LifeEvent morningCoffee() { return {Kind::morningCoffee, {}, 0, 0}; }
    static LifeEvent lowBattery(int percent) { return {Kind::lowBattery, {}, percent, 0}; }
    static LifeEvent pluggedIn() { return {Kind::pluggedIn, {}, 0, 0}; }
    static LifeEvent workBreak(int minutes) { return {Kind::workBreak, {}, 0, minutes}; }

    friend bool operator==(const LifeEvent& a, const LifeEvent& b) {
        if (a.kind != b.kind) return false;
        switch (a.kind) {
            case Kind::nightReminder: return a.text == b.text;
            case Kind::lowBattery: return a.percent == b.percent;
            case Kind::workBreak: return a.minutes == b.minutes;
            case Kind::morningCoffee:
            case Kind::pluggedIn: return true;
        }
        return false;
    }
    friend bool operator!=(const LifeEvent& a, const LifeEvent& b) { return !(a == b); }
};

/// "生活陪伴"的纯逻辑：每隔几秒喂一次当前时间、最近一次键鼠操作、电池状态，返回该触发的事件。
/// 不依赖 UI，便于单测；时间全部由调用方传入。
struct LifeCompanion {
    struct Options {
        bool night = true;
        bool morning = true;
        bool battery = true;
        bool workBreak = true;
    };

    /// 连续工作多久提醒一次、提醒后多久再提醒、歇多久算休息过
    double workLimit = 50 * 60;
    double workRepeat = 25 * 60;
    double breakGap = 5 * 60;

    explicit LifeCompanion(std::optional<std::string> lastCoffeeDay = std::nullopt)
        : lastCoffeeDay_(std::move(lastCoffeeDay)) {}

    bool isNight() const { return isNight_; }
    const std::optional<BatteryStatus>& battery() const { return battery_; }

    /// 今天已经喝过早晨咖啡的日期（"yyyy-MM-dd"），由调用方持久化
    const std::optional<std::string>& coffeeDay() const { return lastCoffeeDay_; }

    /// - date: 墙上时间（判断深夜/早晨）
    /// - clock: 单调时钟秒数（判断连续工作）
    /// - lastInput: 最近一次键鼠操作的单调时钟秒数（0 表示还没有）
    /// - newBattery: 当前电池状态，台式机为 nil
    std::vector<LifeEvent> update(Date date, double clock, double lastInput,
                                  const std::optional<BatteryStatus>& newBattery, const Options& options) {
        std::vector<LifeEvent> events;
        const LocalTime local = localTime(date);
        const int hour = local.hour;
        const int minute = local.minute;
        const bool activeNow = lastInput > 0 && clock - lastInput < 60;

        // 深夜：23 点后、1 点后各提醒一次（只在人还在用电脑时）
        isNight_ = hour >= 23 || hour < 5;
        if (options.night && isNight_ && activeNow) {
            // 以"这一晚开始的日期"区分不同的夜晚：凌晨算前一天
            const Date nightDate = hour < 5 ? date - 24 * 60 * 60 : date;
            const std::string night = dayKey(nightDate);
            const std::string stage = hour >= 23 ? "23" : "1";
            const std::string key = night + "@" + stage;
            if (!remindedNightStages_.count(key)) {
                remindedNightStages_.insert(key);
                char time[16];
                std::snprintf(time, sizeof time, "%02d:%02d", hour, minute);
                events.push_back(LifeEvent::nightReminder(stage == "23"
                                                              ? std::string("🌙 已经 ") + time + " 了，早点休息吧"
                                                              : std::string("🌙 都 ") + time + " 了，真的该睡啦"));
            }
        }

        // 早晨：今天第一次在 6–10 点开工，端一杯咖啡
        if (options.morning && hour >= 6 && hour < 10 && activeNow) {
            const std::string today = dayKey(date);
            if (lastCoffeeDay_ != today) {
                lastCoffeeDay_ = today;
                events.push_back(LifeEvent::morningCoffee());
            }
        }

        // 电量：跌破 20%、10% 各提醒一次；插上电源时喝奶（启动时就插着电不算）
        if (newBattery) {
            const BatteryStatus& current = *newBattery;
            if (battery_ && !battery_->onAC && current.onAC && options.battery) {
                events.push_back(LifeEvent::pluggedIn());
            }
            if (current.onAC) {
                lowBatteryAlerted_.clear();
            } else if (options.battery) {
                for (int threshold : {20, 10}) {
                    if (!(current.percent <= threshold && !lowBatteryAlerted_.count(threshold))) continue;
                    lowBatteryAlerted_.insert(threshold);
                    // 同时跌破两档时只提醒更低的那一档
                    if (threshold == 20 && current.percent <= 10) continue;
                    events.push_back(LifeEvent::lowBattery(current.percent));
                }
            }
        }
        battery_ = newBattery;

        // 久坐：歇满 5 分钟算休息过；连续工作 50 分钟提醒，之后每 25 分钟再提醒
        if (lastInput > 0) {
            if (previousInput_ && lastInput - *previousInput_ >= breakGap) {
                sessionStart_ = lastInput;
                lastWorkReminder_.reset();
            }
            if (!sessionStart_) sessionStart_ = lastInput;
            previousInput_ = lastInput;
        }
        if (clock - previousInput_.value_or(clock) >= breakGap) {
            sessionStart_.reset();
            lastWorkReminder_.reset();
        }
        if (options.workBreak && activeNow && sessionStart_ && clock - *sessionStart_ >= workLimit) {
            const double start = *sessionStart_;
            const bool due = lastWorkReminder_ ? clock - *lastWorkReminder_ >= workRepeat : true;
            if (due) {
                lastWorkReminder_ = clock;
                events.push_back(LifeEvent::workBreak(static_cast<int>((clock - start) / 60)));
            }
        }
        return events;
    }

    /// 电量低到让猫没精神的程度：0 正常，0.6（≤20%），1（≤10%）
    double tiredness() const {
        if (!battery_ || battery_->onAC) return 0;
        if (battery_->percent <= 10) return 1;
        if (battery_->percent <= 20) return 0.6;
        return 0;
    }

    /// 本地日期 "yyyy-MM-dd"
    static std::string dayKey(Date date) {
        const LocalTime c = localTime(date);
        char buf[32];
        std::snprintf(buf, sizeof buf, "%04d-%02d-%02d", c.year, c.month, c.day);
        return buf;
    }

private:
    bool isNight_ = false;
    std::optional<BatteryStatus> battery_;

    std::unordered_set<std::string> remindedNightStages_;
    std::optional<std::string> lastCoffeeDay_;
    std::unordered_set<int> lowBatteryAlerted_;
    std::optional<double> sessionStart_;
    std::optional<double> lastWorkReminder_;
    std::optional<double> previousInput_;
};

}  // namespace coolcat
