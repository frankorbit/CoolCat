#pragma once

// 对应 Sources/RingsideWindow.swift：围观小笼子。摆在主屏幕底部偏左，上面是缩小的八角笼（两只都是同事的猫），
// 下面是押注栏。和八角笼窗口不同，它点得到（筹码、叉）：一块分层窗口，笼子和押注栏画在同一张画布上

#include <windows.h>

#include <algorithm>
#include <cmath>
#include <functional>
#include <memory>

#include "../core/ArenaMatch.hpp"
#include "../core/ArenaScene.hpp"
#include "../core/RingsideArt.hpp"
#include "VisitLetterImage.hpp"
#include "ArenaSound.hpp"

namespace coolcat {

class RingsideWindow {
public:
    std::function<void(ArenaScript::Side)> onBet;
    std::function<void()> onDismiss;

    RingsideWindow() : surface_(std::make_unique<VisitLayeredSurface>(false)) {
        surface_->onMouseDown = [this](Pt point) { mouseDown(point); };
    }

    RingsideWindow(const RingsideWindow&) = delete;
    RingsideWindow& operator=(const RingsideWindow&) = delete;

    /// 摆到这块屏幕（visible：可见区域，Mac 屏幕坐标）底部偏左，画这一场第 time 秒（含准备时间）。unit：小笼子的画布单位对应的像素
    void show(const ArenaMatch& match, double time, const RingsideBar& bar, const Rect& visible, float unit) {
        unit_ = std::max(0.01f, unit);
        bar_ = bar;
        const float width = ArenaArt::canvas.width * unit_;
        const float height = (ArenaArt::canvas.height + RingsideArt::size.height) * unit_;
        const float margin = std::round(24 * unit_);
        const float x0 = std::floor(std::max(visible.minX(),visible.midX() - 2*width - margin)), y0 = std::floor(visible.minY() + margin);
        frame_ = Rect{x0, y0, std::ceil(x0 + width) - x0, std::ceil(y0 + height) - y0};
        surface_->render(visit_win::toWindowsRect(frame_), unit_, [&](Canvas& ctx) {
            scene_.draw(ctx, match, time);
            ctx.saveGState();
            ctx.translateBy(0, ArenaArt::canvas.height);
            RingsideArt::draw(ctx, bar, 1);
            ctx.restoreGState();
        });
        effect_.advance(scene_,match,time);
        if (!surface_->isVisible()) {
            surface_->orderFront();
        } else if (CatSettings::shared().fullScreenOverlay) {
            surface_->raise();
        }
    }

    void orderOut() { effect_.stopSkill();surface_->hide(); }
    bool isVisible() const { return surface_->isVisible(); }

private:
    /// point：画布单位（y 朝下）。只有押注栏点得动，笼子那块点了当没点
    void mouseDown(Pt point) {
        const Pt local{point.x, point.y - ArenaArt::canvas.height};
        const std::optional<RingsideArt::Target> target = RingsideArt::hit(local, bar_, 1);
        if (!target) return;
        // 回调里外面可能把这个窗口删掉：先拷一份，调完不再碰成员
        if (target->kind == RingsideArt::Target::Kind::dismiss) {
            auto handler = onDismiss;
            if (handler) handler();
        } else {
            auto handler = onBet;
            if (handler) handler(target->side);
        }
    }

    std::unique_ptr<VisitLayeredSurface> surface_;
    ArenaScene scene_;
    ArenaSound effect_;
    RingsideBar bar_;
    Rect frame_{0, 0, 0, 0};
    float unit_ = 1;
};

}  // namespace coolcat
