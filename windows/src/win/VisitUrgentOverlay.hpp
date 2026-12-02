#pragma once
// Sources/VisitUrgentOverlay.swift 的窗口部分：加急带话在屏幕上陆续弹出一大片加急气泡 + 底部操作条，
// 直到点「知道了（全部收起）」/「马上回话」/ 气泡上的小叉，或超时自动散去（超时在 VisitCompanion）。
// 随时间变化、画、点到了哪、悬停都在公共层（core/VisitUrgentArt.hpp 的 VisitUrgentView）；这里是 NSPanel 那一层：
//   · 铺满整块屏幕的分层窗口，不抢焦点；一开始压暗的那层还是全透明，点得穿（和 Mac 上透明像素点得穿一样）
//   · 鼠标进入 / 移动 / 离开 / 按下转给视图，手形 / 箭头光标跟着它切
//   · step(age:) 每帧由 VisitCompanion 调：视图 update(age) 后整块重画一次（4K 屏上 GDI+ 软件画满屏，开销不小，见报告）
//   · present 时 alpha 直接 1；dismiss 时一开始就点击穿透、0.22 秒淡出后收起。拥有者淡出途中放手也照样淡完再收
// 和 Swift 的差别：present(on:) 收 RoamScreen；onAcknowledge / onReply 是公开的 std::function 成员。
#include <memory>
#include <string>
#include "../core/CatPhysics.hpp"
#include "../core/VisitUrgentArt.hpp"
#include "VisitLetterImage.hpp"

namespace coolcat {

// MARK: - Urgent Barrage Overlay Window

/// 加急带话：在屏幕上陆续弹出大片加急气泡占满屏幕一大截，直到点「知道了（全部收起）」/「马上回话」或超时自动散去
class VisitUrgentOverlay {
public:
    std::function<void()> onAcknowledge;
    std::function<void()> onReply;

    VisitUrgentOverlay(const std::string& sender, const std::string& text, bool canReply)
        : surface_(std::make_unique<VisitLayeredSurface>(false)) {
        view_.sender = sender;
        view_.text = text;
        view_.canReply = canReply;
        view_.onAcknowledge = [this] { pending_ = Pending::acknowledge; };
        view_.onReply = [this] { pending_ = Pending::reply; };
        view_.onCursorChange = [this](bool hand) { surface_->setPointingHand(hand); };
        surface_->onMouseEntered = [this](Pt pt) {
            view_.mouseEntered(pt);
            redrawIfNeeded();
        };
        surface_->onMouseMoved = [this](Pt pt) {
            view_.mouseMoved(pt);
            redrawIfNeeded();
        };
        surface_->onMouseExited = [this] {
            view_.mouseExited();
            redrawIfNeeded();
        };
        surface_->onMouseDown = [this](Pt pt) {
            view_.mouseDown(pt);
            firePending();
        };
        surface_->onDisplay = [this] { redrawIfNeeded(); };
        surface_->setTitle("「" + sender + "」发来加急带话");
        applyWindowLevelAndBehavior();
    }

    VisitUrgentOverlay(const VisitUrgentOverlay&) = delete;
    VisitUrgentOverlay& operator=(const VisitUrgentOverlay&) = delete;

    ~VisitUrgentOverlay() { VisitLayeredSurface::releaseAfterFade(std::move(surface_)); }

    /// 鼠标停在底部操作条上（VisitCompanion 据此暂停超时）
    bool isControlHovered() const { return view_.isControlHovered(); }

    /// Windows 上都是置顶窗口，这里没有别的要切（客人猫每帧提到它上面）
    void applyWindowLevelAndBehavior() {}

    void present(const RoamScreen& screen) {
        frame_ = visit_win::toWindowsRect(screen.frame);
        scale_ = visit_win::dpiScaleAt({screen.frame.midX(), screen.frame.midY()});
        view_.bounds = Rect{0, 0, static_cast<float>(frame_.right - frame_.left) / scale_,
                            static_cast<float>(frame_.bottom - frame_.top) / scale_};
        presented_ = true;
        surface_->setAlpha(1, false);
        surface_->setClickThrough(false);
        render();
        surface_->orderFront();
        // 读屏念出来
        surface_->setTitle(view_.accessibilityAnnouncement());
        surface_->announce();
    }

    /// 每帧：气泡陆续弹出、晃动
    void step(double age) {
        view_.update(age);
        if (presented_ && !dismissing_) render();
    }

    void dismiss() {
        onAcknowledge = nullptr;
        onReply = nullptr;
        dismissing_ = true;
        surface_->setClickThrough(true);
        VisitLayeredSurface* surface = surface_.get();
        surface_->fade(0, 0.22, [surface] { surface->hide(); });
    }

    bool isVisible() const { return surface_ && surface_->isVisible(); }

    HWND handle() const { return surface_ ? surface_->handle() : nullptr; }

private:
    enum class Pending { none, acknowledge, reply };

    void render() {
        surface_->render(frame_, scale_, [this](Canvas& ctx) { view_.draw(ctx); });
        view_.needsDisplay = false;
    }

    /// 悬停变了（视图只在变了时置 needsDisplay）：马上重画，不等下一帧 step
    void redrawIfNeeded() {
        if (presented_ && !dismissing_ && view_.needsDisplay) render();
    }

    /// 最后一步才调外面的回调（外面多半会 dismiss 并放手这个对象）
    void firePending() {
        const Pending pending = pending_;
        pending_ = Pending::none;
        switch (pending) {
            case Pending::acknowledge: visit_win::fire(onAcknowledge); break;
            case Pending::reply: visit_win::fire(onReply); break;
            case Pending::none: break;
        }
    }

    VisitUrgentView view_;
    std::unique_ptr<VisitLayeredSurface> surface_;
    RECT frame_ = {};
    float scale_ = 1;
    bool presented_ = false;
    bool dismissing_ = false;
    Pending pending_ = Pending::none;
};

}  // namespace coolcat
