#pragma once
// Sources/VisitNoteOverlay.swift 的窗口部分：同事的猫带话来了，整块屏幕铺开一张大信纸（设置里「带话占满屏幕」，默认开）。
// 排版和画在公共层（core/VisitNoteArt.hpp 的 VisitNoteView）；这里是 NSPanel 那一层：
//   · 铺满整块屏幕（连任务栏一起）的分层窗口，不抢焦点：你照样能接着打字（打字算「看到了」的判断在 VisitCompanion）
//   · 点任意处 =「知道了」，点「回话」写一句让它带回去，点图放大看（视图坐标 = 客户区像素 ÷ 那块屏幕的缩放）
//   · 0.3 秒淡入；dismiss 时一开始就点击穿透、0.25 秒淡出后收起。拥有者在淡出途中就放手（析构），窗口照样淡完再收
//   · 读屏：窗口名 =「「谁」给你带话」，出现时发 EVENT_SYSTEM_ALERT（NSAccessibility 公告的近似）；
//     VisitNoteView::accessibilityButtons()（画出来的两个按钮）由同位置的原生按钮向 UI Automation 提供名称与 Invoke
// 和 Swift 的差别：present(on:) 收 RoamScreen（WindowList::screens() 里的一项，Mac 坐标、物理像素）。
#include <memory>
#include <optional>
#include <string>
#include "../core/CatPhysics.hpp"
#include "../core/VisitNoteArt.hpp"
#include "VisitLetterImage.hpp"

namespace coolcat {

// MARK: - Note Overlay Window

/// 同事的猫带话来了：整块屏幕铺开一张大信纸。不抢焦点：你照样能接着打字，打字就算看到了；
/// 点任意处 =「知道了」，点「回话」写一句让它带回去
class VisitNoteOverlay {
public:
    /// 点了「知道了」或者点了信纸外面
    std::function<void()> onAcknowledge;
    /// 点了「回话」
    std::function<void()> onReply;
    /// 点了信纸上的图（放大看）
    std::function<void()> onImageClick;

    VisitNoteOverlay(const std::string& sender, const std::string& text, bool canReply,
                     std::optional<CanvasImage> image = std::nullopt)
        : surface_(std::make_unique<VisitLayeredSurface>(false)) {
        view_.sender = sender;
        view_.text = text;
        view_.canReply = canReply;
        view_.image = std::move(image);
        view_.drawImage = &VisitLetterImage::drawImage;
        view_.onAcknowledge = [this] { pending_ = Pending::acknowledge; };
        view_.onReply = [this] { pending_ = Pending::reply; };
        surface_->onMouseDown = [this](Pt pt) {
            syncCallbacks();
            view_.mouseDown(pt);
            firePending();
        };
        surface_->setTitle("「" + sender + "」给你带话");
        applyWindowLevelAndBehavior();
    }

    VisitNoteOverlay(const VisitNoteOverlay&) = delete;
    VisitNoteOverlay& operator=(const VisitNoteOverlay&) = delete;

    /// 正在淡出就交给 VisitLayeredSurface 淡完再收（Swift 的收尾闭包强引用 self：调用方马上放手也不会留一块盖住屏幕的窗口）
    ~VisitNoteOverlay() { removeButtons(); VisitLayeredSurface::releaseAfterFade(std::move(surface_)); }

    /// 和客人猫同一层（全屏应用上也盖得住）；客人猫随后再提到它上面（VisitorRoamWindow::orderFrontRegardless），坐在信纸前。
    /// Windows 上都是置顶窗口，这里没有别的要切
    void applyWindowLevelAndBehavior() {}

    /// 铺满这块屏幕（连任务栏一起），淡入
    void present(const RoamScreen& screen) {
        const RECT frame = visit_win::toWindowsRect(screen.frame);
        const float scale = visit_win::dpiScaleAt({screen.frame.midX(), screen.frame.midY()});
        view_.bounds = Rect{0, 0, static_cast<float>(frame.right - frame.left) / scale,
                            static_cast<float>(frame.bottom - frame.top) / scale};
        syncCallbacks();
        surface_->setAlpha(0, false);
        surface_->setClickThrough(false);
        if (!surface_->render(frame, scale, [this](Canvas& ctx) { view_.draw(ctx); })) return;
        installButtons(scale);
        surface_->orderFront();
        surface_->fade(1, 0.3);
        // 读屏念出来：谁带的话、说了什么
        surface_->setTitle(view_.accessibilitySummary());
        surface_->announce();
    }

    /// 淡出后收起。一开始收就让点击穿透（淡出那一下别吃掉你接着点编辑器的那一下）
    void dismiss() {
        removeButtons();
        onAcknowledge = nullptr;
        onReply = nullptr;
        onImageClick = nullptr;
        view_.onImageClick = nullptr;
        surface_->setClickThrough(true);
        VisitLayeredSurface* surface = surface_.get();
        surface_->fade(0, 0.25, [surface] { surface->hide(); });
    }

    bool isVisible() const { return surface_ && surface_->isVisible(); }

    /// 窗口句柄（调试、读屏用）
    HWND handle() const { return surface_ ? surface_->handle() : nullptr; }

    /// 画出来的「回话」「知道了」（读屏用；present 之后才有位置）
    std::vector<VisitNoteView::ButtonElement> accessibilityButtons() { return view_.accessibilityButtons(); }

private:
    // Native BUTTON supplies the UIA/MSAA invoke provider. The owner-drawn
    // artwork stays in the layered bitmap, with bounds matching its DPI.
    std::vector<std::pair<HWND,std::function<void()>>> buttons_;
    void removeButtons() {
        surface_->onButton=nullptr;
        for(auto& button:buttons_) DestroyWindow(button.first);
        buttons_.clear();
    }
    void installButtons(float scale) {
        removeButtons();
        surface_->onButton=[this](HWND source) {
            for(auto& button:buttons_) if(button.first==source) {
                button.second();
                firePending();
                return;
            }
        };
        for(auto& button:view_.accessibilityButtons()) {
            const auto& r=button.frame;
            HWND h=CreateWindowExW(WS_EX_NOACTIVATE|WS_EX_TRANSPARENT,L"BUTTON",visit_win::widen(button.label).c_str(),
                WS_CHILD|WS_VISIBLE|BS_OWNERDRAW,int(r.x*scale),int(r.y*scale),int(r.width*scale),int(r.height*scale),
                handle(),reinterpret_cast<HMENU>(2001+buttons_.size()),GetModuleHandleW(nullptr),nullptr);
            if(h) buttons_.emplace_back(h,std::move(button.press));
        }
    }
    enum class Pending { none, acknowledge, reply, image };

    /// 视图看 onImageClick 有没有设来决定图能不能点
    void syncCallbacks() {
        if (onImageClick) {
            if (!view_.onImageClick) view_.onImageClick = [this] { pending_ = Pending::image; };
        } else {
            view_.onImageClick = nullptr;
        }
    }

    /// 最后一步才调外面的回调（外面多半会 dismiss 并放手这个对象）
    void firePending() {
        const Pending pending = pending_;
        pending_ = Pending::none;
        switch (pending) {
            case Pending::acknowledge: visit_win::fire(onAcknowledge); break;
            case Pending::reply: visit_win::fire(onReply); break;
            case Pending::image: visit_win::fire(onImageClick); break;
            case Pending::none: break;
        }
    }

    VisitNoteView view_;
    std::unique_ptr<VisitLayeredSurface> surface_;
    Pending pending_ = Pending::none;
};

}  // namespace coolcat
