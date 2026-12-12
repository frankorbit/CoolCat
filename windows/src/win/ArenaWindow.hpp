#pragma once

// 对应 Sources/ArenaWindow.swift：八角笼窗口，摆在主屏幕底部正中，点击穿透。
// Mac 上是三层视图（后半圈笼子 / 两只猫 / 前半圈和血条）；这里一块分层窗口按同样的顺序画在一张画布上

#include <windows.h>

#include <algorithm>
#include <cmath>
#include <memory>

#include "../core/ArenaMatch.hpp"
#include "../core/ArenaScene.hpp"
#include "../core/CatPhysics.hpp"
#include "VisitLetterImage.hpp"

namespace coolcat {

// MARK: - Window

/// 笼子从天而降、两只猫跳进去打、打完笼子升走。坐标和别的串门窗口一样：Mac 屏幕坐标（像素，y 朝上）
class ArenaWindow {
public:
    ArenaWindow() : surface_(std::make_unique<VisitLayeredSurface>(true)) {}

    ArenaWindow(const ArenaWindow&) = delete;
    ArenaWindow& operator=(const ArenaWindow&) = delete;

    /// 摆到这块屏幕（visible：可见区域，Mac 屏幕坐标）底部正中，画剧本第 time 秒。unit：侧身小猫画布单位对应的像素。
    /// onScreen = false：位置照算（散场时猫从哪儿出来），窗口先收起来（开会时）
    void show(const ArenaMatch& match, double time, const Rect& visible, float unit, bool onScreen = true) {
        unit_ = std::max(0.01f, unit);
        const float width = ArenaArt::canvas.width * unit_, height = ArenaArt::canvas.height * unit_;
        const float x0 = std::floor(visible.midX() - width / 2), y0 = std::floor(visible.minY());
        frame_ = Rect{x0, y0, std::ceil(x0 + width) - x0, std::ceil(y0 + height) - y0};
        if (!onScreen) {
            if (surface_->isVisible()) surface_->hide();
            return;
        }
        surface_->render(visit_win::toWindowsRect(frame_), unit_, [&](Canvas& ctx) { scene_.draw(ctx, match, time); });
        if (!surface_->isVisible()) {
            surface_->orderFront();
        } else if (CatSettings::shared().fullScreenOverlay) {
            surface_->raise();
        }
    }

    void orderOut() { surface_->hide(); }

    /// 自家猫这一刻站在哪（Mac 屏幕坐标）：散场时从这儿跳出笼子、自己走回座位。time 含准备时间
    Pt myFeetOnScreen(const ArenaMatch& match, double time) const {
        const Pt local = ArenaScene::feet(match.mySide, match, match.script.scriptTime(time));
        return Pt{frame_.minX() + local.x * unit_, frame_.maxY() - local.y * unit_};
    }

private:
    std::unique_ptr<VisitLayeredSurface> surface_;
    ArenaScene scene_;
    Rect frame_{0, 0, 0, 0};
    float unit_ = 1;
};

}  // namespace coolcat
