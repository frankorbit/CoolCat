#pragma once
// Sources/VisitBubbleWindow.swift 的窗口部分：串门时跟在猫头顶上方的带话 / 回话信封气泡。
// 排版、画、点到了哪、摆放算术都在公共层（core/VisitBubbleArt.hpp）；这里是 NSPanel 那一层：
//   · 透明置顶、不抢焦点的分层窗口（VisitLayeredSurface），按钮第一下点击就生效；全透明的边点得穿
//   · 鼠标进入 / 移动 / 离开 / 按下 / 抬起换成视图坐标（点，y 向下）转给 VisitBubbleView，手形 / 箭头光标跟着它切
//   · place(aboveHead:in:alpha:)：Mac 坐标（主屏左下角为原点、y 向上，物理像素）；摆放算术在「点」里算（坐标先除以
//     那块屏幕的缩放），和 Mac 上一样留 8 点边、尾巴离边 22 点，再乘回像素
// 和 Swift 的差别：onReply / onDismiss / onImageClick 是公开的 std::function 成员（Swift 是转发到视图的计算属性），
// 每次转鼠标、重画前同步给视图（视图按「有没有 onImageClick」决定图能不能点）。
#include <cmath>
#include <functional>
#include <memory>
#include <optional>
#include "../core/CatPhysics.hpp"
#include "../core/VisitBubbleArt.hpp"
#include "VisitLetterImage.hpp"
#include "PaperLetter.hpp"

namespace coolcat {

// MARK: - Bubble Window

/// 串门时跟在猫头顶上方的带话 / 回话信封气泡：不抢焦点，按钮首次点击即生效
class VisitBubbleWindow {
public:
    std::function<void()> onReply;
    std::function<void()> onDismiss;
    /// 点了信纸上的图
    std::function<void()> onImageClick;

    VisitBubbleWindow() : surface_(std::make_unique<VisitLayeredSurface>(false)) {
        view_.drawImage = &VisitLetterImage::drawImage;
        // 视图的回调只记下来，等鼠标事件处理完再调外面的（外面可能顺手把这个气泡删掉）
        view_.onReply = [this] { pending_ = Pending::reply; };
        view_.onDismiss = [this] { pending_ = Pending::dismiss; };
        view_.onCursorChange = [this](bool hand) { surface_->setPointingHand(hand); };
        surface_->onMouseEntered = [this](Pt pt) {
            syncCallbacks();
            view_.mouseEntered(pt);
            afterMouse();
        };
        surface_->onMouseMoved = [this](Pt pt) {
            syncCallbacks();
            view_.mouseMoved(pt);
            afterMouse();
        };
        surface_->onMouseExited = [this] {
            view_.mouseExited();
            afterMouse();
        };
        surface_->onMouseDown = [this](Pt pt) {
            syncCallbacks();
            view_.mouseDown(pt);
            afterMouse();
        };
        surface_->onMouseUp = [this](Pt pt) {
            syncCallbacks();
            view_.mouseUp(pt);
            afterMouse();
        };
        // 排过一次重画、但这一帧 place 已经画过了就不再画
        surface_->onDisplay = [this] {
            if (view_.needsDisplay || frameDirty_) display();
        };
        applyWindowLevelAndBehavior();
    }

    VisitBubbleWindow(const VisitBubbleWindow&) = delete;
    VisitBubbleWindow& operator=(const VisitBubbleWindow&) = delete;

    /// 鼠标悬停在气泡上时暂停自动消失计时，方便看字和点回话
    bool isHovered() const { return view_.isHovered(); }

    /// .floating（平时）/ .statusBar（全屏应用上也盖得住）：Windows 上都是置顶窗口；
    /// 「盖住全屏应用」打开时每次摆放都重新提到最上层（全屏视频、游戏抢了置顶也压得回去）
    void applyWindowLevelAndBehavior() { raiseEveryPlace_ = CatSettings::shared().fullScreenOverlay; }

    void update(const VisitBubbleContent& content) {
        if (currentContent_ && *currentContent_ == content) return;
        currentContent_ = content;
        syncCallbacks();
        visit_win::MeasureCanvas measure;
        Size size = view_.configure(measure.canvas(), content);
        paper_.reset();
        if (content.style == VisitBubbleStyle::openedLetter && PaperLetter::available()) {
            paper_.emplace();
            size = paper_->configure(measure.canvas(), view_);
        }
        if (size.width != currentSize_.width || size.height != currentSize_.height) {
            currentSize_ = size;
            frameDirty_ = true;
        }
        surface_->setNeedsDisplay();
    }

    /// 更新信封拆封动画进度（0 = 刚合拢，1 = 完全展开）
    void setOpenProgress(float progress) {
        view_.updateOpenProgress(progress);
        if (view_.needsDisplay) surface_->setNeedsDisplay();
    }

    /// orderOut(nil)
    void orderOut() {
        view_.resetHover();
        surface_->hide();
    }

    bool isVisible() const { return surface_->isVisible(); }

    /// 把气泡尾巴尖摆在 aboveHead（猫头 / 名字牌上方，Mac 坐标），不超出 screenBounds（所在屏幕可见区域，Mac 坐标）
    void place(Pt aboveHead, const Rect& screenBounds, float alpha) {
        if (!(alpha > 0.01f && currentSize_.width > 0 && currentSize_.height > 0)) {
            if (isVisible()) orderOut();
            lastAlpha_ = 0;
            return;
        }
        // 在「点」里算摆放（和 Mac 一样的边距），再乘回像素
        const float scale = visit_win::dpiScaleAt(aboveHead);
        const Pt headPt{aboveHead.x / scale, aboveHead.y / scale};
        const Rect boundsPt{screenBounds.x / scale, screenBounds.y / scale, screenBounds.width / scale,
                            screenBounds.height / scale};
        const VisitBubblePlacement placement = placeVisitBubble(headPt, boundsPt, alpha, currentSize_);
        if (!placement.visible) {
            if (isVisible()) orderOut();
            lastAlpha_ = 0;
            return;
        }
        view_.updateTailX(placement.tailX);
        const Pt origin{std::round(placement.origin.x * scale), std::round(placement.origin.y * scale)};
        if (!lastOrigin_ || lastOrigin_->x != origin.x || lastOrigin_->y != origin.y || scale != scale_) {
            lastOrigin_ = origin;
            scale_ = scale;
            frameDirty_ = true;
        }
        bool pushedAlpha = false;
        if (std::fabs(alpha - lastAlpha_) > 0.01f) {
            lastAlpha_ = alpha;
            pushedAlpha = true;
        }
        if (frameDirty_ || view_.needsDisplay) {
            // 重画时一起带上新的透明度
            surface_->setAlpha(lastAlpha_, false);
            display();
        } else if (pushedAlpha) {
            surface_->setAlpha(lastAlpha_);
        }
        if (!isVisible()) {
            surface_->orderFront();
        } else if (raiseEveryPlace_) {
            surface_->raise();
        }
    }

    /// 窗口句柄（调试、读屏用）
    HWND handle() const { return surface_->handle(); }

    /// NSWindow.frame：最近一次摆放的位置和大小（Mac 坐标，像素）；还没摆过时是空的
    Rect frame() const {
        if (!lastOrigin_) return Rect{};
        return Rect{lastOrigin_->x, lastOrigin_->y, std::ceil(currentSize_.width * scale_),
                    std::ceil(currentSize_.height * scale_)};
    }

private:
    enum class Pending { none, reply, dismiss, image };

    /// 视图看 onImageClick 有没有设来决定图能不能点：外面的回调设了才给视图一个「记下来」的闭包
    void syncCallbacks() {
        if (onImageClick) {
            if (!view_.onImageClick) view_.onImageClick = [this] { pending_ = Pending::image; };
        } else {
            view_.onImageClick = nullptr;
        }
    }

    /// 鼠标事件转给视图之后：要重画就排一次，然后（最后一步）调外面的回调
    void afterMouse() {
        if (view_.needsDisplay) surface_->setNeedsDisplay();
        const Pending pending = pending_;
        pending_ = Pending::none;
        switch (pending) {
            case Pending::reply: visit_win::fire(onReply); break;
            case Pending::dismiss: visit_win::fire(onDismiss); break;
            case Pending::image: visit_win::fire(onImageClick); break;
            case Pending::none: break;
        }
    }

    /// 窗口左下角在 lastOrigin_（Mac 坐标），大小 = 视图大小 × 缩放
    void display() {
        if (!lastOrigin_ || !(currentSize_.width > 0)) return;
        syncCallbacks();
        const Rect frame{lastOrigin_->x, lastOrigin_->y, std::ceil(currentSize_.width * scale_),
                         std::ceil(currentSize_.height * scale_)};
        surface_->render(visit_win::toWindowsRect(frame), scale_, [this](Canvas& ctx) {
            if (paper_) paper_->draw(ctx, view_);
            else view_.draw(ctx);
        });
        view_.needsDisplay = false;
        frameDirty_ = false;
    }

    VisitBubbleView view_;
    std::optional<PaperLetter> paper_;
    std::unique_ptr<VisitLayeredSurface> surface_;
    std::optional<VisitBubbleContent> currentContent_;
    Size currentSize_{};
    std::optional<Pt> lastOrigin_;
    float lastAlpha_ = -1;
    float scale_ = 1;
    bool frameDirty_ = true;
    bool raiseEveryPlace_ = true;
    Pending pending_ = Pending::none;
};

}  // namespace coolcat
