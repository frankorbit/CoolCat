#pragma once
// VisitCompanion 的 Windows 平台：把 VisitCompanion.hpp 里的模板（VisitCompanionT<P>）接到真的网络和窗口上。
//   · Network / Link：VisitNetwork / VisitLink（VisitNetwork.hpp：回调只从 pump() 里出来，App 每一圈主循环调一次）
//   · Bubble / NoteOverlay / UrgentOverlay / RoamWin / Decor：VisitBubbleWindow / VisitNoteOverlay / VisitUrgentOverlay /
//     VisitorRoamWindow / VisitorDecor（各自文件开头有用法）
//   · ClawWin：这里的 ClawWindow（机械飞爪，点击穿透的分层窗口）
//   · ArenaWin：ArenaWindow.hpp（八角笼，点击穿透的分层窗口）
//   · RingsideWin：RingsideWindow.hpp（围观小笼子，点得到筹码的分层窗口）
//   · FightCloud：这里的 FightCloudWindow（Swift 的 FightCloudWindow + FightOverlayView：点击穿透的分层窗口，
//     画对峙的闪电、扭打的烟尘、打完散开的尘团）
//   · 图片：VisitLetterImage（WIC 编码 / 校验 / 解码）、VisitImageViewer（放大看、另存）
//   · 菜单：TrackPopupMenu（Swift 的 NSMenu.popUpContextMenu）。拥有者窗口用 App 的 menuOwner（这几扇串门窗口都不抢焦点，
//     当不了菜单的拥有者）：main.cpp 启动时设 visitMenuOwner()
// include 顺序：VisitNetwork.hpp 第一个（它先 include <winsock2.h> 再 <windows.h>）；main.cpp 也要在 <windows.h> 之前
// include 这个文件，或者先 include <winsock2.h>。
// COM：VisitLetterImage / 文件对话框要 OleInitialize（main.cpp 在建窗口前调）。
// 析构：VisitCompanion 里握着 GDI+ 位图（带话附的图）和分层窗口，要在 GdiplusShutdown 之前析构（main.cpp 里先 reset）。
#include "VisitNetwork.hpp"
#include <windows.h>
#include <cmath>
#include <functional>
#include <limits>
#include <memory>
#include <optional>
#include <random>
#include <string>
#include <utility>
#include <vector>
#include "PaperIcons.hpp"
#include "../core/FightArt.hpp"
#include "../core/FightBrawlArt.hpp"
#include "../core/FightBrawlFX.hpp"
#include "../core/FightBrawlParts.hpp"
#include "../core/FightFlourish.hpp"
#include "VisitBubbleWindow.hpp"
#include "VisitLetterImage.hpp"
#include "VisitNoteOverlay.hpp"
#include "VisitUrgentOverlay.hpp"
#include "VisitorRoamWindow.hpp"
#include "ArenaWindow.hpp"
#include "RingsideWindow.hpp"
#include "VisitCompanion.hpp"

namespace coolcat {

// MARK: - Menu

/// 串门菜单的拥有者窗口（App 的 menuOwner：普通的隐藏窗口，能拿前台，TrackPopupMenu 才不会一点就消失）
inline HWND& visitMenuOwner() {
    static HWND owner = nullptr;
    return owner;
}

/// 把 VisitActionItem 拼进 Win32 菜单：每项分一个命令号，点了按命令号找回闭包。托盘菜单（main.cpp）和点客人猫弹的菜单都用它
class VisitMenuBuilder {
public:
    /// 命令号从 firstID 开始往上分（main.cpp 给串门留了一段，不和别的菜单项撞）
    explicit VisitMenuBuilder(UINT firstID) : first_(firstID), next_(firstID) {}

    /// 加一项（handler 为空 = 灰着的说明行）
    void add(HMENU menu, const std::string& title, bool enabled, std::function<void()> handler = nullptr,
             bool checked = false) {
        const std::wstring text = escaped(title);
        if (!handler) enabled = false;
        UINT flags = MF_STRING | (enabled ? 0 : MF_GRAYED) | (checked ? MF_CHECKED : 0);
        if (!handler) {
            AppendMenuW(menu, flags, 0, text.c_str());
            return;
        }
        const UINT id = next_++;
        handlers_.push_back(std::move(handler));
        AppendMenuW(menu, flags, id, text.c_str());
    }

    void separator(HMENU menu) { AppendMenuW(menu, MF_SEPARATOR, 0, nullptr); }

    /// 子菜单（菜单销毁时跟着父菜单一起销毁）
    HMENU submenu(HMENU parent, const std::string& title) {
        HMENU sub = CreatePopupMenu();
        AppendMenuW(parent, MF_POPUP, reinterpret_cast<UINT_PTR>(sub), escaped(title).c_str());
        return sub;
    }

    void append(HMENU menu, const std::vector<VisitActionItem>& items) {
        for (const VisitActionItem& item : items) {
            if (item.separator) {
                separator(menu);
            } else {
                add(menu, item.title, item.enabled, item.handler);
            }
        }
    }

    bool owns(UINT cmd) const { return cmd >= first_ && cmd < next_; }

    /// 点了哪一项：跑它的闭包（菜单已经关掉了，闭包里随便弹窗、改菜单都行）
    bool dispatch(UINT cmd) {
        if (!owns(cmd)) return false;
        std::function<void()> handler = handlers_[cmd - first_];
        if (handler) handler();
        return true;
    }

private:
    /// 菜单里 & 是助记符：带话里的 & 要写成 &&
    static std::wstring escaped(const std::string& title) {
        std::wstring text = visit_win::widen(title);
        std::wstring out;
        out.reserve(text.size());
        for (const wchar_t ch : text) {
            out += ch;
            if (ch == L'&') out += L'&';
        }
        return out;
    }

    UINT first_;
    UINT next_;
    std::vector<std::function<void()>> handlers_;
};

// MARK: - Fight Cloud

/// 打架时盖在两只猫上面的特效层：点击穿透的透明窗口，大到装得下闪电、烟尘和往外飞的毛
class FightCloudWindow {
public:
    FightCloudWindow() : surface_(std::make_unique<VisitLayeredSurface>(true)), brawl_(newBrawl()) {}

    FightCloudWindow(const FightCloudWindow&) = delete;
    FightCloudWindow& operator=(const FightCloudWindow&) = delete;

    void setFighters(std::pair<FightArt::Fighter, FightArt::Fighter> fighters) { fighters_ = std::move(fighters); }

    /// 摆到 center（Mac 屏幕坐标，像素）周围，画这一幕。radius 是像素；画的时候换成点（和 Mac 上一样粗细）
    void render(const FightCloudScene& scene, Pt center, float radius) {
        const float scale = std::max(0.01f, visit_win::dpiScaleAt(center));
        const Size size{radius * 6, radius * 4.4f};
        // CGRect.integral
        const float x0 = std::floor(center.x - size.width / 2);
        const float y0 = std::floor(center.y - size.height * 0.45f);
        const float x1 = std::ceil(center.x + size.width / 2);
        const float y1 = std::ceil(center.y - size.height * 0.45f + size.height);
        const Rect frame{x0, y0, x1 - x0, y1 - y0};
        const float radiusPt = radius / scale;
        // 屏幕坐标 → 视图里的点（y 朝下）
        auto local = [&](Pt point) { return Pt{(point.x - frame.minX()) / scale, (frame.maxY() - point.y) / scale}; };
        surface_->render(visit_win::toWindowsRect(frame), scale, [&](Canvas& ctx) {
            const Size bounds{frame.width / scale, frame.height / scale};
            FightArt::BrawlStage stage;
            stage.center = Pt{bounds.width / 2, bounds.height * 0.55f};
            stage.radius = radiusPt;
            stage.fighters = fighters_;
            switch (scene.kind) {
                case FightCloudScene::Kind::tension: {
                    const Pt from = local(scene.from), toward = local(scene.target);
                    FightArt::drawTension(ctx, scene.time, from, toward);
                    FightFlourish::drawVersus(ctx, scene.time,
                                              Pt{(from.x + toward.x) / 2, (from.y + toward.y) / 2 - radiusPt * 0.5f},
                                              radiusPt * 0.55f);
                    break;
                }
                case FightCloudScene::Kind::brawl: {
                    // 新的一架开打：换一套节奏
                    if (scene.time < lastBrawlTime_) brawl_ = newBrawl();
                    lastBrawlTime_ = scene.time;
                    // 重击那一下整团一震
                    const Pt shake = FightFlourish::shake(brawl_, scene.time, radiusPt);
                    ctx.saveGState();
                    ctx.translateBy(shake.x, shake.y);
                    FightArt::drawBrawl(ctx, brawl_, scene.time, stage);
                    FightFlourish::drawBrawlExtras(ctx, brawl_, scene.time, stage.center, radiusPt);
                    ctx.restoreGState();
                    break;
                }
                case FightCloudScene::Kind::aftermath:
                    lastBrawlTime_ = std::numeric_limits<float>::max();
                    if (scene.time < settleTime) FightArt::drawSettling(ctx, scene.time / settleTime, stage);
                    FightFlourish::drawKnockout(ctx, scene.time, local(scene.target), local(scene.from),
                                                radiusPt * 0.7f);
                    break;
            }
        });
        if (!surface_->isVisible()) surface_->orderFront();
    }

    void orderOut() { surface_->hide(); }
    bool isVisible() const { return surface_->isVisible(); }

    /// 烟尘散开要多久
    static constexpr float settleTime = 0.6f;

private:
    static BrawlFX newBrawl() {
        static std::mt19937_64 engine{std::random_device{}()};
        return BrawlFX(engine(), static_cast<float>(VisitFight::brawlTime));
    }

    std::unique_ptr<VisitLayeredSurface> surface_;
    std::pair<FightArt::Fighter, FightArt::Fighter> fighters_{
        FightArt::Fighter{Color{1, 1, 1, 1}, Color{0.5f, 0.5f, 0.5f, 1}, Color{0, 0, 0, 1}},
        FightArt::Fighter{Color{1, 1, 1, 1}, Color{0.5f, 0.5f, 0.5f, 1}, Color{0, 0, 0, 1}}};
    /// 这一架的节奏（每次打都换一套）
    BrawlFX brawl_;
    float lastBrawlTime_ = std::numeric_limits<float>::max();
};

// MARK: - Claw Window

/// 机械飞爪（Swift 的 ClawWindow）：顶着小螺旋桨的机器人，肚子下面两根钢爪。点击穿透的分层窗口，
/// 盖在猫的窗口上面（爪子要包住后颈）
class ClawWindow {
public:
    ClawWindow() : surface_(std::make_unique<VisitLayeredSurface>(true)) { applyWindowLevelAndBehavior(); }

    ClawWindow(const ClawWindow&) = delete;
    ClawWindow& operator=(const ClawWindow&) = delete;

    /// 和客人猫窗口同一套规则：「盖住全屏应用」开着时每帧重新提到最上层
    void applyWindowLevelAndBehavior() { raiseEveryFrame_ = CatSettings::shared().fullScreenOverlay; }

    /// 摆到这一帧：frame.tip 是爪尖（Mac 坐标、像素，y 朝上），unit = 侧身小猫画布单位对应的像素
    void show(const ClawRig::Frame& frame, float unit, float time) {
        const float scale = std::max(0.01f, unit);
        // CGRect.integral
        const float x0 = std::floor(frame.tip.x - ClawArt::tipX * scale);
        const float y0 = std::floor(frame.tip.y - ClawArt::tipY * scale);
        const float x1 = std::ceil(frame.tip.x + (ClawArt::canvasWidth - ClawArt::tipX) * scale);
        const float y1 = std::ceil(frame.tip.y + (ClawArt::canvasHeight - ClawArt::tipY) * scale);
        const Rect rect{x0, y0, x1 - x0, y1 - y0};
        // 取整后爪尖在画布里的位置（y 朝上）
        const Pt tip{(frame.tip.x - x0) / scale, (frame.tip.y - y0) / scale};
        const float height = rect.height / scale;
        ClawArt::State state;
        state.open = frame.open;
        state.sway = frame.sway;
        state.time = time;
        surface_->render(visit_win::toWindowsRect(rect), scale, [&](Canvas& ctx) {
            // 视图 y 朝下；ClawArt 按 y 朝上画：上下翻一下，再把爪尖对准
            ctx.translateBy(0, height);
            ctx.scaleBy(1, -1);
            ctx.translateBy(tip.x - ClawArt::tipX, tip.y - ClawArt::tipY);
            ClawArt::draw(ctx, state);
        });
        if (!surface_->isVisible()) {
            surface_->orderFront();
        } else if (raiseEveryFrame_) {
            surface_->raise();
        }
    }

    void orderOut() { surface_->hide(); }
    bool isVisible() const { return surface_->isVisible(); }

private:
    std::unique_ptr<VisitLayeredSurface> surface_;
    bool raiseEveryFrame_ = true;
};

// MARK: - Platform

struct WinVisitPlatform {
    using Network = VisitNetwork;
    using Link = VisitLink;
    using Bubble = VisitBubbleWindow;
    using NoteOverlay = VisitNoteOverlay;
    using UrgentOverlay = VisitUrgentOverlay;
    using RoamWin = VisitorRoamWindow;
    using Decor = VisitorDecor;
    using FightCloud = FightCloudWindow;
    using ClawWin = ClawWindow;
    using ArenaWin = ArenaWindow;
    using RingsideWin = RingsideWindow;

    static double mediaTime() { return coolcat::mediaTime(); }

    static std::optional<std::string> encodeLetterImage(const CanvasImage& image) {
        return VisitLetterImage::encode(image);
    }
    static std::optional<std::vector<uint8_t>> validatedLetterImage(const std::string& base64) {
        return VisitLetterImage::validatedData(base64);
    }
    static std::optional<CanvasImage> letterImage(const std::vector<uint8_t>& data) {
        return VisitLetterImage::image(data);
    }
    static void showImage(const CanvasImage& image, std::optional<std::vector<uint8_t>> data,
                          const std::string& sender) {
        VisitImageViewer::shared().show(image, std::move(data), sender);
    }

    static Pt mouseLocation() { return visit_win::mouseLocation(); }
    static RoamScreen screenContaining(Pt point) { return WindowList::screenContaining(point); }

    /// NSMenu.popUpContextMenu：在 screenPoint（Mac 坐标）弹出来，点了就跑那一项的闭包
    static void popUpMenu(const std::vector<VisitActionItem>& items, Pt screenPoint) {
        HWND owner = visitMenuOwner();
        if (!owner) return;
        HMENU menu = CreatePopupMenu();
        VisitMenuBuilder builder(1);
        builder.append(menu, items);
        const POINT at = visit_win::toWindowsPoint(screenPoint);
        SetForegroundWindow(owner);
        paper::MenuImages icons;
        icons.attach(menu);
        const UINT cmd = static_cast<UINT>(TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, at.x, at.y, 0, owner,
                                                          nullptr));
        PostMessageW(owner, WM_NULL, 0, 0);
        DestroyMenu(menu);
        builder.dispatch(cmd);
    }
};

using VisitCompanion = VisitCompanionT<WinVisitPlatform>;

}  // namespace coolcat
