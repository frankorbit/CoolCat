#pragma once
// 从 Sources/KeyHabits.swift 翻译：从按键流里识别键盘习惯（狂删、保存、截图、KPM 破纪录）。
// Windows 上 Win 键映射成 leftCommand / rightCommand；打开 windowsShortcuts() 后保存认 Ctrl+S、截图认 Win+Shift+S。
#include <algorithm>
#include <limits>
#include <optional>
#include <string>
#include <unordered_set>
#include <vector>
#include "KeyMap.hpp"
#include "Platform.hpp"

namespace coolcat {

/// 从按键流里识别出的"键盘习惯"事件，小猫据此做小反应。
/// Swift 的带关联值枚举 → kind + 字段
struct KeyHabitEvent {
    enum class Kind {
        /// 短时间狂按退格：改来改去，冒汗
        backspaceStorm,
        /// ⌘S / ⌘⇧S：盖"已保存"章
        save,
        /// ⌘⇧3 / ⌘⇧4 / ⌘⇧5：截图，比耶
        screenshot,
        /// 本次连打的 KPM 刚超过历史最高：先戴上皇冠
        recordBurstStarted,
        /// 连打结束，结算新纪录
        newKPMRecord,
    };
    Kind kind = Kind::backspaceStorm;
    /// newKPMRecord 的关联值（峰值 KPM）
    int kpm = 0;

    static KeyHabitEvent backspaceStorm() { return {Kind::backspaceStorm, 0}; }
    static KeyHabitEvent save() { return {Kind::save, 0}; }
    static KeyHabitEvent screenshot() { return {Kind::screenshot, 0}; }
    static KeyHabitEvent recordBurstStarted() { return {Kind::recordBurstStarted, 0}; }
    static KeyHabitEvent newKPMRecord(int kpm) { return {Kind::newKPMRecord, kpm}; }

    bool operator==(const KeyHabitEvent& other) const {
        return kind == other.kind && (kind != Kind::newKPMRecord || kpm == other.kpm);
    }
    bool operator!=(const KeyHabitEvent& other) const { return !(*this == other); }
};

/// 纯逻辑的按键习惯识别器：不依赖 UI，便于单测。所有时间用 `mediaTime()`（CACurrentMediaTime）同一时基。
struct KeyHabitDetector {
    static constexpr const char* bestKPMKey = "CoolCat.BestKPM";

private:
    /// 1.6 秒内退格 ≥ 6 次算"狂删"
    double backspaceWindow = 1.6;
    int backspaceThreshold = 6;
    double backspaceCooldown = 25;
    /// 连续 ⌘S 不要每次都盖章
    double saveCooldown = 1.5;
    /// 低于这个 KPM 不算破纪录，避免第一天随便打几下就戴皇冠
    int recordFloor = 240;
    /// 连打峰值回落到一半以下视为这一轮结束
    double burstEndRatio = 0.5;

    std::vector<double> backspaceTimes;
    double lastBackspaceStorm = -std::numeric_limits<double>::infinity();
    double lastSave = -std::numeric_limits<double>::infinity();

public:
    /// Swift 是 private(set)：外部只读
    int bestKPM;

    /// 按 Windows 的快捷键习惯识别（Windows 版启动时打开）
    static bool& windowsShortcuts() {
        static bool on = false;
        return on;
    }

private:
    int burstPeak = 0;
    bool inRecordBurst = false;

public:
    /// UserDefaults.integer(forKey:)：没存过是 0
    explicit KeyHabitDetector(int bestKPM = static_cast<int>(Defaults::standard().number(bestKPMKey).value_or(0)))
        : bestKPM(bestKPM) {}

    /// `held` 为按下这个键时仍按住的所有键（含它自己）。
    std::optional<KeyHabitEvent> keyDown(PhysicalKey key, const std::unordered_set<PhysicalKey>& held, double now) {
        const bool cmd = held.count(PhysicalKey::leftCommand) > 0 || held.count(PhysicalKey::rightCommand) > 0;
        const bool ctrl = held.count(PhysicalKey::leftControl) > 0 || held.count(PhysicalKey::rightControl) > 0;
        const bool shift = held.count(PhysicalKey::leftShift) > 0 || held.count(PhysicalKey::rightShift) > 0;
        // Windows：保存是 Ctrl+S，截图是 Win+Shift+S（Win 键映射成 leftCommand / rightCommand）
        const bool command = windowsShortcuts() ? ctrl : cmd;
        const bool screenshot = windowsShortcuts()
            ? (cmd && shift && key == PhysicalKey::s)
            : (cmd && shift && (key == PhysicalKey::k3 || key == PhysicalKey::k4 || key == PhysicalKey::k5));

        if (screenshot) {
            return KeyHabitEvent::screenshot();
        }
        if (command && key == PhysicalKey::s) {
            if (!(now - lastSave >= saveCooldown)) return std::nullopt;
            lastSave = now;
            return KeyHabitEvent::save();
        }
        if (key == PhysicalKey::backspace || key == PhysicalKey::forwardDelete) {
            backspaceTimes.push_back(now);
            backspaceTimes.erase(std::remove_if(backspaceTimes.begin(), backspaceTimes.end(),
                                                [&](double t) { return now - t > backspaceWindow; }),
                                 backspaceTimes.end());
            if (static_cast<int>(backspaceTimes.size()) >= backspaceThreshold
                && now - lastBackspaceStorm >= backspaceCooldown) {
                lastBackspaceStorm = now;
                backspaceTimes.clear();
                return KeyHabitEvent::backspaceStorm();
            }
        }
        return std::nullopt;
    }

    /// 周期性喂入当前 KPM（约每 0.25s）。超过纪录时先返回 `.recordBurstStarted`，
    /// 这一轮连打结束后返回 `.newKPMRecord(峰值)` 并持久化。
    std::optional<KeyHabitEvent> sampleKPM(int kpm) {
        if (inRecordBurst) {
            burstPeak = std::max(burstPeak, kpm);
            if (!(static_cast<double>(kpm) < static_cast<double>(burstPeak) * burstEndRatio)) return std::nullopt;
            inRecordBurst = false;
            bestKPM = burstPeak;
            Defaults::standard().setNumber(bestKPMKey, bestKPM);
            return KeyHabitEvent::newKPMRecord(burstPeak);
        }
        if (!(kpm >= recordFloor && kpm > bestKPM)) return std::nullopt;
        inRecordBurst = true;
        burstPeak = kpm;
        return KeyHabitEvent::recordBurstStarted();
    }
};

/// 机械飞爪的暗号（Sources/KeyHabits.swift 的 ClawUnlockGesture）：按住 ⌘⇧ 连按 5 下 O，每两下间隔不超过 1 秒。
/// Windows（windowsShortcuts()）上 ⌘ 换成 Ctrl：Win+Shift 的组合多被系统占着。
/// 中途按了别的键、松开修饰键再按、多按了别的修饰键，都从头数；修饰键本身按下不打断
struct ClawUnlockGesture {
    static constexpr int presses = 5;
    /// 两下 O 之间最长隔多久
    static constexpr double maxGap = 1.0;

    /// `held` 为按下这个键时仍按住的所有键（含它自己）。凑满 5 下返回 true（并清零，再来 5 下又是一次）
    bool keyDown(PhysicalKey key, const std::unordered_set<PhysicalKey>& held, double now) {
        const auto has = [&](PhysicalKey k) { return held.count(k) > 0; };
        const bool cmd = has(PhysicalKey::leftCommand) || has(PhysicalKey::rightCommand);
        const bool ctrl = has(PhysicalKey::leftControl) || has(PhysicalKey::rightControl);
        const bool option = has(PhysicalKey::leftOption) || has(PhysicalKey::rightOption);
        const bool shift = has(PhysicalKey::leftShift) || has(PhysicalKey::rightShift);
        const bool windows = KeyHabitDetector::windowsShortcuts();
        const bool command = windows ? ctrl : cmd;
        const bool extra = option || (windows ? cmd : ctrl);
        const bool isModifier = key == PhysicalKey::leftShift || key == PhysicalKey::rightShift
            || (windows ? (key == PhysicalKey::leftControl || key == PhysicalKey::rightControl)
                        : (key == PhysicalKey::leftCommand || key == PhysicalKey::rightCommand));
        if (isModifier) return false;
        if (key != PhysicalKey::o || !command || !shift || extra) {
            count = 0;
            return false;
        }
        count = now - lastPress <= maxGap ? count + 1 : 1;
        lastPress = now;
        if (count < presses) return false;
        count = 0;
        lastPress = -std::numeric_limits<double>::infinity();
        return true;
    }

private:
    int count = 0;
    double lastPress = -std::numeric_limits<double>::infinity();
};

}  // namespace coolcat
