#pragma once

// 对应 Sources/ArenaWindow.swift：八角笼窗口，摆在主屏幕底部正中，点击穿透。
// Mac 上是三层视图（后半圈笼子 / 两只猫 / 前半圈和血条）；这里一块分层窗口按同样的顺序画在一张画布上

#include <windows.h>
#include <mmsystem.h>
#include <filesystem>

#include <algorithm>
#include <cmath>
#include <memory>

#include "../core/ArenaMatch.hpp"
#include "../core/ArenaScene.hpp"
#include "../core/CatPhysics.hpp"
#include "VisitLetterImage.hpp"
#include "ArenaSound.hpp"

namespace coolcat {

// MARK: - Window

/// 八角笼升起、两只猫跳进去打、打完笼子升走。坐标和别的串门窗口一样：Mac 屏幕坐标（像素，y 朝上）
class ArenaWindow {
public:
    ArenaWindow() : surface_(std::make_unique<VisitLayeredSurface>(true)) {}

    ~ArenaWindow() { stopAudio(); }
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
            orderOut();
            return;
        }
        soundtrack(match.script,time);
        surface_->render(visit_win::toWindowsRect(frame_), unit_, [&](Canvas& ctx) { scene_.draw(ctx, match, time); });
        effect_.advance(scene_,match,time);
        if (!surface_->isVisible()) {
            surface_->orderFront();
        } else if (CatSettings::shared().fullScreenOverlay) {
            surface_->raise();
        }
    }

    void orderOut() { effect_.stopSkill(); stopAudio(); surface_->hide(); }

    /// 自家猫这一刻站在哪（Mac 屏幕坐标）：散场时从这儿跳出笼子、自己走回座位。time 含准备时间
    Pt myFeetOnScreen(const ArenaMatch& match, double time) const {
        const Pt local = ArenaScene::feet(match.mySide, match, match.script.playbackTime(time));
        return Pt{frame_.minX() + local.x * unit_, frame_.maxY() - local.y * unit_};
    }

private:
    ArenaSound effect_;
    // Use a per-window device so hiding the match never stops another sound.
    MCIDEVICEID audio_=0;
    double previousPosition_=-1;
    bool paused_=false, attempted_=false;
    void stopAudio() {
        if (audio_) mciSendCommandW(audio_,MCI_CLOSE,0,0);
        audio_=0;
        attempted_=paused_=false;
    }
    void soundtrack(const ArenaScript& script,double raw) {
        const double t=script.openingTime(raw);
        if (t<0 || !ArenaRise::available()) { stopAudio(); return; }
        const bool hold=raw>=7.7 && raw<script.betsClose();
        double position=hold?7.7:riseSoundPosition(t,script.playbackTime(raw),script.fightEnd(),script.verdictEnd());
        bool seek=std::abs(position-previousPosition_)>.25;
        previousPosition_=position;
        if (!attempted_) {
            attempted_=true;
            wchar_t exe[32768];
            auto n=GetModuleFileNameW(nullptr,exe,32768);
            if (!n || n>=32768) return;
            auto file=std::filesystem::path(exe).parent_path()/"Resources"/"Rise.wav";
            MCI_OPEN_PARMSW open{};
            open.lpstrElementName=file.c_str();
            open.lpstrDeviceType=L"waveaudio";
            if (mciSendCommandW(0,MCI_OPEN,MCI_OPEN_TYPE|MCI_OPEN_ELEMENT,reinterpret_cast<DWORD_PTR>(&open))) return;
            audio_=open.wDeviceID;
            seek=true;
        }
        if (audio_ && (seek || (paused_ && !hold))) {
            MCI_PLAY_PARMS play{};
            play.dwFrom=DWORD(1000*position);
            mciSendCommandW(audio_,MCI_PLAY,MCI_FROM,reinterpret_cast<DWORD_PTR>(&play));
        }
        if (audio_ && paused_!=hold) {
            if(hold)mciSendCommandW(audio_,MCI_PAUSE,0,0);
            paused_=hold;
        }
    }
    std::unique_ptr<VisitLayeredSurface> surface_;
    ArenaScene scene_;
    Rect frame_{0, 0, 0, 0};
    float unit_ = 1;
};

}  // namespace coolcat
