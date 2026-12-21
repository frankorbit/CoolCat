#pragma once
// Sources/RoamWindow.swift 里客人猫的那一半：RoamWindow（NSPanel）+ RoamView（NSView）+ VisitorDecor + extension RoamWindow.show。
// 串门来的客人猫：照它的名片画（CatRenderer::drawing(as:)），头上顶着名字牌，木桩画在猫后面、绳子 / 金星 / 怒气 / 小鱼干
// 画在猫前面（core/VisitorEffectArt.hpp），跳进跳出屏幕时屏幕外的部分不画。
// 点击：平时整块点击穿透（WS_EX_TRANSPARENT）；鼠标在猫身上停够 0.4 秒才接鼠标，名字牌变橘色写「点击逗它」，
// 这时左键、右键都调 onClick（猫常坐在窗口标题栏上，你一晃而过去拖窗口、点关闭钮，不会点到猫）。
// 坐标：Mac 约定（主屏左下角为原点、y 向上，物理像素）；petScale 是 RoamShell 那个 pixelsPerPoint（设置里的大小 × 屏幕缩放）。
// 和 Swift 的差别：
//   · Swift 的 window.walkerView.onClick / isHovered / hoverSince / clickHint 在这里直接是窗口的成员
//   · onClick 收点击处的 Mac 屏幕坐标（Swift 收 NSEvent，拿来弹菜单）；VisitCompanion 用 visit_win::toWindowsPoint 换成
//     Windows 坐标给 TrackPopupMenu（菜单的拥有者要用 app 的 menuOwner 窗口 + SetForegroundWindow，这扇窗口不抢焦点）
#include <cmath>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <unordered_set>
#include <vector>
#include "../core/CatPhysics.hpp"
#include "../core/CatRenderer.hpp"
#include "../core/CatRoam.hpp"
#include "../core/VisitInteraction.hpp"
#include "../core/VisitProtocol.hpp"
#include "VisitLetterImage.hpp"

namespace coolcat {

// MARK: - Visitor

/// 客人猫这一帧除了漫游本身之外还要画什么
struct VisitorDecor {
    /// 送信的猫举着的牌子（举着牌时不顶名字牌：牌子第一行就写着是谁的信）
    std::vector<std::string> signLines;
    /// 嘴里叼着的东西（送信时的信封）
    std::optional<Trinket> trinket;
    /// 被揍、被拴：这一帧的姿势和特效（nullopt = 照漫游画）
    std::optional<VisitorLook> look;
    /// 拴着时以木桩为准（nullopt = 漫游的位置）
    std::optional<Pt> base;
    /// 名字牌后面再加一段（拴着时的倒计时）
    std::string tagSuffix;
    /// 能点（右键出菜单）：只有鼠标在猫身上时窗口才接鼠标，别的地方照样点穿
    bool clickable = false;
    /// 节日圣诞帽、爪雪、踢文件姿势、悬停撸猫与听歌同步视觉
    bool santaHat = false;
    float pawSnow = 0;
    float kickTime = 0;
    float kickAngle = 0;
    float petting = 0;
    std::optional<float> musicBeat = std::nullopt;
    bool musicNotes = false;
    bool headphones = false;
    /// 身上还没好的伤（打架打输了）
    std::unordered_set<FightInjury> injuries;
};

/// 客人猫的侧身小窗口（RoamWindow + RoamView）
class VisitorRoamWindow {
public:
    /// 鼠标停够多久才接鼠标
    static constexpr double hoverToClick = 0.4;

    /// 点了客人猫（左键、右键都算）：弹出互动菜单。参数是点击处的 Mac 屏幕坐标
    std::function<void(Pt screenPoint)> onClick;
    /// 鼠标从什么时候开始停在客人猫身上（mediaTime）；停够 hoverToClick 才接鼠标
    std::optional<double> hoverSince;
    /// 现在点得到它：名字牌高亮提示
    bool clickHint = false;

    // RoamView 画的东西（show 每帧填好；也可以单独改了再 redraw）
    CatRenderer::WalkerPose pose;
    /// 沿屏幕边裁剪（画布坐标）：屏幕外的部分不画，多屏时不会画到隔壁屏上
    std::optional<RoamDirector::ClipEdge> clip;
    /// 串门来的客人猫：照它的名片画（nullopt = 画你自己的猫）
    std::optional<CatProfile> visitor;
    /// 顶在头上的名字牌（客人猫）
    std::optional<std::string> nameTag;
    /// 被揍、被拴时画在猫身上的特效（VisitorEffectArt）
    std::vector<VisitorEffect> effects;

    VisitorRoamWindow() : surface_(std::make_unique<VisitLayeredSurface>(true)) {
        surface_->onMouseDown = [this](Pt) { clicked(); };
        surface_->onRightMouseDown = [this](Pt) { clicked(); };
        applyWindowLevelAndBehavior();
    }

    VisitorRoamWindow(const VisitorRoamWindow&) = delete;
    VisitorRoamWindow& operator=(const VisitorRoamWindow&) = delete;

    /// 鼠标停在客人猫身上（它会原地坐好等你点）
    bool isHovered() const { return hoverSince.has_value(); }

    /// 和主窗口同一层级：「盖住全屏应用」开着时每帧重新提到最上层
    void applyWindowLevelAndBehavior() { raiseEveryFrame_ = CatSettings::shared().fullScreenOverlay; }

    bool isVisible() const { return surface_->isVisible(); }

    /// orderOut(nil)
    void orderOut() {
        surface_->hide();
        hoverSince.reset();
        clickHint = false;
        surface_->setClickThrough(true);
    }

    /// orderFrontRegardless：提到所有置顶窗口最上面（全屏信纸、加急弹出来之后，客人猫坐到它们前面）
    void orderFrontRegardless() { surface_->orderFront(); }

    /// 窗口在屏幕上的位置（Mac 坐标，像素）
    const Rect& frame() const { return frame_; }

    HWND handle() const { return surface_->handle(); }

    /// 把窗口摆到「画布上的 anchor 落在屏幕上的 feet」的位置。平时 anchor 是脚底；爬窗框时是贴着窗框的那一点
    void place(Pt feet, float scale, Pt anchor = CatRenderer::walkerFeet) {
        // 侧身小猫额外放大，和坐着的小猫体型一致
        const float k = scale * CatRenderer::walkerArtScale;
        const Size size{CatRenderer::walkerCanvas.width * k, CatRenderer::walkerCanvas.height * k};
        const Pt origin{feet.x - anchor.x * k, feet.y - (CatRenderer::walkerCanvas.height - anchor.y) * k};
        // CGRect.integral
        const float x0 = std::floor(origin.x);
        const float y0 = std::floor(origin.y);
        const float x1 = std::ceil(origin.x + size.width);
        const float y1 = std::ceil(origin.y + size.height);
        frame_ = Rect{x0, y0, x1 - x0, y1 - y0};
    }

    /// 串门来的客人猫：照它的名片画，头上顶着名字，摆到它现在的位置；它跳出屏幕了（回到「家」）就收起来
    void show(const RoamDirector& roam, const CatProfile& profile, float petScale, float time,
              const VisitorDecor& decor = VisitorDecor()) {
        // 跳出屏幕回家了、扭打时整只裹在烟尘里：不画
        if (roam.isHome || (decor.look && decor.look->hidden)) {
            if (isVisible()) orderOut();
            return;
        }
        const std::vector<std::string>& signLines = decor.signLines;
        const float unit = petScale * CatRenderer::walkerArtScale;
        const std::optional<VisitorLook>& look = decor.look;
        const Pt base = decor.base ? *decor.base : roam.pos;
        const Pt feet = look ? Pt{base.x + look->offset.x * unit, base.y + look->offset.y * unit} : base;
        Pt anchor = CatRenderer::walkerFeet;
        if (!look) {
            if (const std::optional<bool> wallOnRight = roam.climbWallOnRight()) {
                anchor = CatRenderer::climbAnchor(*wallOnRight);
            }
        }
        place(feet, petScale, anchor);
        visitor = profile;
        nameTag = signLines.empty() ? std::optional<std::string>(profile.displayName() + decor.tagSuffix)
                                    : std::nullopt;
        effects = look ? look->effects : std::vector<VisitorEffect>{};

        CatRenderer::WalkerPose next;
        next.pose = roam.pose();
        if (next.pose!=lastPose_ || time<poseStart_) {lastPose_=next.pose;poseStart_=time;}
        next.poseAge=time-poseStart_;
        // 步态相位一直累加：取模后再转 float（每半个周期落一步，取 2π 的整数倍不影响落步时刻）
        if (next.pose == RoamPose::sit && roam.activity) next.sitRemaining = roam.activity->remaining;
        next.phase = static_cast<float>(std::fmod(roam.gaitPhase / roam.artMagnification, 2 * kPi * 512));
        next.facing = roam.facing;
        next.air = roam.airProgress();
        next.time = time;
        next.blink = std::fmod(time, 3.7f) < 0.13f;
        next.peekEdge = roam.peekEdge();
        next.peekReveal = roam.peekReveal();
        next.sink = roam.sinkDepth();
        next.curl = roam.napCurl();
        next.asleep = roam.napAsleep();
        next.hunting = roam.isPlaying();
        next.santaHat = decor.santaHat || profile.siameseSanta.value_or(false);
        next.signLines = signLines;
        next.shake = roam.shakeProgress();
        next.pawSnow = decor.pawSnow;
        next.tap = roam.tapProgress();
        next.trinket = decor.trinket;
        next.runBlend = roam.runBlend;
        next.moveBlend = roam.moveBlend;
        next.crouchProgress = roam.crouchProgress();
        next.landProgress = roam.landProgress();
        next.skidding = roam.isSkidding();
        next.turnScale = roam.turnScale;
        next.kickTime = decor.kickTime;
        next.kickAngle = decor.kickAngle;
        next.petting = decor.petting;
        next.musicBeat = decor.musicBeat;
        next.musicNotes = decor.musicNotes;
        next.headphones = decor.headphones;
        if (look) CatRenderer::apply(next, *look);
        next.injuries = decor.injuries;
        pose = next;
        // 被拴着、在演反应时不在屏幕边，不用裁
        clip = look ? std::nullopt : visitorClip(roam, frame_, petScale);

        // 鼠标在猫身上停一小会儿才接鼠标（点了出菜单），别的时候照样点穿：
        // 猫常坐在窗口标题栏上，你一晃而过去拖窗口、点关闭钮，不会点到猫
        const Rect body{feet.x - 40 * unit, feet.y, 80 * unit, 72 * unit};
        const double now = mediaTime();
        if (decor.clickable && body.contains(visit_win::mouseLocation())) {
            if (!hoverSince) hoverSince = now;
        } else {
            hoverSince.reset();
        }
        const bool capture = hoverSince ? now - *hoverSince >= hoverToClick : false;
        if (surface_->clickThrough() == capture) surface_->setClickThrough(!capture);
        // 能点了：名字牌变成橘色、写「点击逗它」，让你知道这一下点下去是点猫
        clickHint = capture;
        redraw(petScale);
        if (!isVisible()) {
            surface_->orderFront();
        } else if (raiseEveryFrame_) {
            surface_->raise();
        }
    }

    /// 按现在的 pose / clip / nameTag / effects 重画（RoamView.needsDisplay）。scale 是 petScale（像素 / 点）
    void redraw(float petScale) {
        const RECT win = visit_win::toWindowsRect(frame_);
        // 画布按「侧身小猫画布单位」画：窗口宽 / walkerCanvas 宽；VisitLayeredSurface 先乘 scale，这里补剩下的
        const float scale = std::max(0.01f, petScale);
        surface_->render(win, scale, [this, scale](Canvas& ctx) { drawView(ctx, scale); });
    }

private:
    RoamPose lastPose_ = RoamPose::stand;
    float poseStart_ = 0;
    /// 屏幕边换算到画布坐标：跳进来、跳出去时屏幕外的部分不画
    static std::optional<RoamDirector::ClipEdge> visitorClip(const RoamDirector& roam, const Rect& frame,
                                                             float petScale) {
        const auto edge = roam.clipEdge();
        if (!edge) return std::nullopt;
        const float unit = petScale * CatRenderer::walkerArtScale;
        switch (edge->edge) {
            case RoamEdge::left:
            case RoamEdge::right: return RoamDirector::ClipEdge{edge->edge, (edge->at - frame.minX()) / unit};
            case RoamEdge::bottom:
                return RoamDirector::ClipEdge{RoamEdge::bottom,
                                              CatRenderer::walkerCanvas.height - (edge->at - frame.minY()) / unit};
        }
        return std::nullopt;
    }

    /// RoamView.draw：画布已经按 scale 缩放过（1 单位 = 1 点），再缩到侧身小猫的画布大小
    void drawView(Canvas& ctx, float scale) {
        ctx.saveGState();
        const float boundsW = frame_.width / scale;
        const float boundsH = frame_.height / scale;
        ctx.scaleBy(boundsW / CatRenderer::walkerCanvas.width, boundsH / CatRenderer::walkerCanvas.height);
        if (clip) {
            const float w = CatRenderer::walkerCanvas.width;
            const float h = CatRenderer::walkerCanvas.height;
            switch (clip->edge) {
                case RoamEdge::left: ctx.clipTo({clip->at, 0, std::max(0.0f, w - clip->at), h}); break;
                case RoamEdge::right: ctx.clipTo({0, 0, std::max(0.0f, clip->at), h}); break;
                case RoamEdge::bottom: ctx.clipTo({0, 0, w, std::max(0.0f, clip->at)}); break;
            }
        }
        // 木桩在猫后面；金星、小鱼干在猫前面
        VisitorEffectArt::drawEffects(ctx, pose, effects, false);
        CatRenderer::drawing(visitor, [&] { CatRenderer::drawWalker(ctx, pose); });
        VisitorEffectArt::drawEffects(ctx, pose, effects, true);
        if (nameTag && !nameTag->empty()) drawNameTag(ctx, *nameTag);
        ctx.restoreGState();
    }

    /// 头顶上方一块半透明深色圆角牌，白字写名字；蜷着睡时头低，牌子跟着往下挪。不跟着朝向翻转
    void drawNameTag(Canvas& ctx, const std::string& name) {
        const Font font{11, 0.3f};
        const std::string label = clickHint ? name + " · 点击逗它" : name;
        const Size size = ctx.measureText(label, font);
        const float width = size.width + 14;
        const float height = size.height + 5;
        const float headX = CatRenderer::walkerFeet.x + pose.facing * 12;
        const float centerY = pose.pose == RoamPose::curl ? 104.0f : 46.0f;
        const Rect rect{headX - width / 2, centerY - height / 2, width, height};
        ctx.saveGState();
        const Path pill = Path::roundedRectIn(rect, height / 2, height / 2);
        ctx.addPath(pill);
        const Color hintFill{0.93f, 0.52f, 0.20f, 0.95f};
        ctx.setFillColor(clickHint ? hintFill : Color::white(0.1f, 0.72f));
        ctx.fillPath();
        ctx.addPath(pill);
        ctx.setStrokeColor(Color::white(1, clickHint ? 0.8f : 0.35f));
        ctx.setLineWidth(0.8f);
        ctx.strokePath();
        ctx.restoreGState();
        ctx.drawText(label, font, Color::white(1), Pt{rect.minX() + 7, rect.minY() + 2.5f});
    }

    /// 最后一步才调外面的回调（弹菜单是模态循环，菜单里的动作可能把这只客人猫连窗口一起删掉）
    void clicked() { visit_win::fire(onClick, visit_win::mouseLocation()); }

    std::unique_ptr<VisitLayeredSurface> surface_;
    Rect frame_{};
    bool raiseEveryFrame_ = true;
};

}  // namespace coolcat
