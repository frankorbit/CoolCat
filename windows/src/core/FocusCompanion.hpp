#pragma once
// Sources/FocusCompanion.swift 逐段翻译：番茄钟的 App 这一侧。
// 和 macOS 的差别只在平台口子：
//   · 每秒推进：Swift 自己挂一个 Timer；这里 startTicking() 只记一个开关，平台每秒（Windows：SetTimer 1000ms）
//     调一次 tickIfRunning()
//   · 屏幕：NSScreen → RoamScreen（RoamScan.hpp）；最前面的窗口：RoamSurfaceScanner.frontmostWindow →
//     frontmostWindow 口子（Windows：WindowList::frontmostWindow）
#include <algorithm>
#include <cstdlib>
#include <functional>
#include <optional>
#include <string>
#include <vector>
#include "CatRenderer.hpp"
#include "FocusTimer.hpp"
#include "LifeCompanion.hpp"
#include "Platform.hpp"
#include "RoamScan.hpp"

namespace coolcat {

// MARK: - Focus Companion

/// 番茄钟的 App 这一侧：每秒推进计时（菜单栏倒计时、到点事件），每帧告诉漫游小猫去哪儿趴着陪你、到点去哪儿举牌。
/// 计时本身在纯逻辑 FocusTimer 里；这里只管读窗口位置、判断「你看到牌子了没有」、把今天的番茄数存起来
class FocusCompanion {
public:
    /// 到点、休息结束（举牌之外的反应：亲密度、提示气泡）
    std::function<void(const FocusTimer::Event&)> onEvent;
    /// 每秒一次、以及开始 / 结束时：刷新菜单栏倒计时
    std::function<void()> onTick;
    /// 屏幕上你最前面的那扇窗口（平台装：Windows 用 WindowList::frontmostWindow）
    std::function<std::optional<RoamWindowInfo>(const RoamScreen&)> frontmostWindow;

    /// 到点的牌子最多举多久
    static constexpr double signMaxTime = 45;
    /// 举起牌子后这么久之内打字不算「看到了」（你多半正打到一半）
    static constexpr double signGrace = 4;

    /// - Parameter arguments: 命令行（`--focus-seconds N` 调试用）
    explicit FocusCompanion(const std::vector<std::string>& arguments = {})
        : timer_(today(), 0) {
        DefaultsStore& defaults = Defaults::standard();
        const std::string day = today();
        const int count = defaults.string(Key::day) == std::optional<std::string>(day)
                              ? static_cast<int>(defaults.number(Key::count).value_or(0))
                              : 0;
        timer_ = FocusTimer(day, count);
        auto flag = std::find(arguments.begin(), arguments.end(), "--focus-seconds");
        if (flag != arguments.end() && flag + 1 != arguments.end()) {
            char* end = nullptr;
            const double seconds = std::strtod((flag + 1)->c_str(), &end);
            if (end && *end == 0 && end != (flag + 1)->c_str() && seconds > 0) {
                debugSeconds_ = seconds;
                timer_.restDuration = std::max(5.0, seconds / 2);
                timer_.longRestDuration = std::max(5.0, seconds / 2);
            }
        }
    }

    const FocusTimer& timer() const { return timer_; }
    /// 陪你专注时趴的地方：选定后不跟着你切窗口搬家，那段上沿没了（窗口关了、被挡住、挪走了）才重选
    const std::optional<RoamSignTarget>& spot() const { return spot_; }
    /// 牌子上的字
    const std::vector<std::string>& signLines() const { return signLines_; }

    void startTicking() { ticking_ = true; }
    void stopTicking() { ticking_ = false; }
    /// 平台每秒调一次（Swift 的 Timer 回调）
    void tickIfRunning() {
        if (ticking_) tick();
    }

    // MARK: Controls

    void startFocus(int minutes) {
        timer_.startFocus(debugSeconds_ ? *debugSeconds_ : static_cast<double>(minutes * 60), wallNow());
        resetCompany();
        tick();
    }

    void skipRest() {
        timer_.skipRest(wallNow());
        resetCompany();
        tick();
    }

    void stop() {
        timer_.stop();
        resetCompany();
        tick();
    }

    /// 调试模式（`--focus-seconds`）：不记今天的番茄数、不加亲密度
    bool isDebug() const { return debugSeconds_.has_value(); }

    double remaining() const { return timer_.remaining(wallNow()); }
    float fractionLeft() const { return static_cast<float>(timer_.fractionLeft(wallNow())); }

    // MARK: Per Frame

    /// 这一帧陪你专注的地方；不在专注时 nil。第一次 / 原来那段上沿没了时，挑你最前面的那扇窗口（半秒看一次）
    std::optional<RoamSignTarget> focusSpot(const std::vector<RoamSurface>& surfaces, const RoamScreen& screen,
                                            double now) {
        if (timer_.phase() != FocusTimer::Phase::focusing) {
            spot_.reset();
            return std::nullopt;
        }
        if (spot_) {
            const int id = spot_->surfaceID;
            if (id == 0 || std::any_of(surfaces.begin(), surfaces.end(),
                                       [&](const RoamSurface& s) { return s.id == id; })) {
                return spot_;
            }
        }
        if (!(now - lastSpotScan_ > 0.5 || !spot_)) return spot_;
        lastSpotScan_ = now;
        const Rect& visible = screen.visibleFrame;
        if (const std::optional<RoamWindowInfo> front = frontmostWindow ? frontmostWindow(screen) : std::nullopt) {
            spot_ = RoamSignTarget::over(front->id, front->rect, surfaces, ClosedRangeF{visible.minX(), visible.maxX()},
                                         walkerScale());
        } else {
            // 屏幕上一扇窗口都没有：在屏幕底边中间陪你
            spot_ = RoamSignTarget{0, visible.midX()};
        }
        return spot_;
    }

    /// 到点举牌：去你最前面的窗口顶上举「第 N 个番茄完成」。举满几秒后你一打字就算看到了，最多举 45 秒
    /// - Parameter holding: 小猫这会儿正举着牌子
    std::optional<RoamSignTarget> reminderSign(const std::vector<RoamSurface>& surfaces, const RoamScreen& screen,
                                               double keyIdle, double now, bool holding) {
        if (!(now < signUntil_)) return std::nullopt;
        if (holding && !signHeldSince_) signHeldSince_ = now;
        if (signHeldSince_ && now - *signHeldSince_ > signGrace && keyIdle < 0.4) {
            signUntil_ = 0;
            return std::nullopt;
        }
        if (!signWindow_ || now - lastSignScan_ > 0.5) {
            lastSignScan_ = now;
            if (std::optional<RoamWindowInfo> front = frontmostWindow ? frontmostWindow(screen) : std::nullopt) {
                signWindow_ = front;
            }
        }
        const Rect& visible = screen.visibleFrame;
        if (!signWindow_) return RoamSignTarget{0, visible.midX()};
        return RoamSignTarget::over(signWindow_->id, signWindow_->rect, surfaces,
                                    ClosedRangeF{visible.minX(), visible.maxX()}, walkerScale());
    }

    /// 到点举牌的路上、刚举起来那几秒：你在打字也照样去，不当作叫它回家
    bool signIgnoresTyping(double now) const {
        return now < signUntil_ && (signHeldSince_ ? now - *signHeldSince_ < signGrace : true);
    }

    /// 开会了：这次不举了
    void cancelSign() { signUntil_ = 0; }

private:
    FocusTimer timer_;
    bool ticking_ = false;
    /// `--focus-seconds N`（调试用）：专注 N 秒、休息 N/2 秒，几分钟内看完一整轮
    std::optional<double> debugSeconds_;

    std::optional<RoamSignTarget> spot_;
    double lastSpotScan_ = 0;

    /// 到点举牌：举到这个时刻为止
    double signUntil_ = 0;
    /// 小猫举起牌子的时刻
    std::optional<double> signHeldSince_;
    std::optional<RoamWindowInfo> signWindow_;
    double lastSignScan_ = 0;
    std::vector<std::string> signLines_;

    struct Key {
        static constexpr const char* day = "CoolCat.Focus.Day";
        static constexpr const char* count = "CoolCat.Focus.Count";
    };

    static std::string today() { return LifeCompanion::dayKey(now()); }
    /// 侧身小猫画布单位到屏幕点的缩放（离窗口两端留多少地方）
    static float walkerScale() {
        return CatSettings::shared().scale * CatRenderer::walkerArtScale * screenPixelsPerPoint();
    }
    /// 墙上时间：合盖睡眠期间也在走
    static double wallNow() { return now(); }

    void resetCompany() {
        spot_.reset();
        signUntil_ = 0;
        signHeldSince_.reset();
    }

    void tick() {
        for (const FocusTimer::Event& event : timer_.update(wallNow(), today())) {
            if (event.kind == FocusTimer::Event::Kind::focusDone) {
                if (!isDebug()) {
                    Defaults::standard().setString(Key::day, timer_.day());
                    Defaults::standard().setNumber(Key::count, timer_.completedToday());
                }
                spot_.reset();
                signUntil_ = mediaTime() + signMaxTime;
                signHeldSince_.reset();
                signWindow_.reset();
                signLines_ = {"🍅 第 " + std::to_string(event.count) + " 个番茄完成",
                              "起来活动 " + std::to_string(event.restMinutes) + " 分钟吧"};
            }
            if (onEvent) onEvent(event);
        }
        if (onTick) onTick();
    }
};

}  // namespace coolcat
