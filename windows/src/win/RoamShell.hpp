#pragma once
// 满屏漫游的 Windows 外壳：macOS 版 AppDelegate 里 updateRoaming / updateDesk / updateSnow / rescanRoamSurfaces 的移植。
// 漫游逻辑（RoamDirector）、积雪（Snowpack）、掉下桌的小东西（TrinketPhysics）、侧身小猫的画法都在公共层；
// 这里负责：每帧把屏幕、窗口顶、座位、按键空闲喂给漫游逻辑，处理它冒出来的事件，再把侧身小猫和积雪画到分层窗口上。
// 串门（第三期）、举牌 / 番茄钟陪伴 / 踢文件（第四期）还没移植：对应的目标先一律为空，接口位置留好了。
// 坐标约定：macOS 那套（主屏左下角为原点、y 向上），单位是物理像素。
#include <cmath>
#include <optional>
#include <unordered_map>
#include <vector>
#include "../core/Core.hpp"
#include "../core/RoamScan.hpp"
#include "../core/Snowpack.hpp"
#include "LayeredWindow.hpp"
#include "WindowList.hpp"

namespace coolcat {

class RoamShell {
public:
    RoamDirector roam;
    TrinketPhysics trinkets;
    Snowpack snowpack;

    /// 每帧调一次
    /// - home: 桌面猫窗口（macOS 坐标）
    /// - pixelsPerPoint: 设置里的大小 × 屏幕缩放（画布一个点占多少像素）
    /// - petVisible: 小猫没被藏起来
    void update(float dt, double now, CatPhysics& physics, const Rect& home, float pixelsPerPoint, bool petVisible) {
        if (!petVisible) {
            walker_.hide();
            desk_.hide();
            return;
        }
        const CatSettings& settings = CatSettings::shared();
        const float k = pixelsPerPoint;
        // 小猫在座位那块屏幕上活动（踢文件跨屏是第四期的事）
        const RoamScreen screen = WindowList::screenContaining({home.midX(), home.midY()});
        const Rect& visible = screen.visibleFrame;
        if (!lastScreen_ || *lastScreen_ != screen) {
            lastScreen_ = screen;
            lastSurfaceScan_ = 0;
        }
        // 窗口上沿：在外面溜达时每秒扫一次，在家时 5 秒一次；窗口顶有雪、地上有东西时 0.3 秒一次（窗口一拖雪要马上滑下来）
        const bool deskBusy = snowpack.hasVisibleSnow() || !trinkets.isEmpty() || roam.placedTrinket().has_value();
        const double scanEvery = deskBusy ? 0.3 : (roam.isHome ? 5.0 : 1.0);
        if (now - lastSurfaceScan_ > scanEvery) {
            lastSurfaceScan_ = now;
            rescanSurfaces(screen, now, k);
        }
        const InputEngine& engine = InputEngine::shared();
        // 启动后还没按过键：从启动那一刻算闲置
        if (roamClockStart_ == 0) roamClockStart_ = now;
        const double keyIdle = now - std::max(engine.lastKeyActivityTime(), roamClockStart_);
        RoamSurface floor;
        floor.id = 0;
        floor.minX = visible.minX();
        floor.maxX = visible.maxX();
        floor.y = visible.minY() + 2;

        RoamWorld world;
        world.floor = floor;
        world.windowTops = surfaces_;
        world.seat = {home.minX() + CatPhysics::seatAnchor.x * k, home.maxY() - CatPhysics::seatAnchor.y * k};
        world.homeRect = home;
        world.keyIdle = keyIdle;
        world.userActive = keyIdle < 0.4;
        world.mustStayHome = physics.prefersStayingHome();
        world.wanderAllowed = settings.roaming && !settings.focusMode && !physics.agentNeedsYou();
        world.needsAttention = physics.agentNeedsYou();
        // 走路速度、跳跃距离跟着侧身小猫的体型放大
        world.scale = k * CatRenderer::walkerArtScale;
        world.screenTop = visible.maxY();
        // 光标逗猫：只看小猫这块屏幕上的光标；设置里关了就当没有
        const Pt mouse = engine.lastMouseLocation();
        if (settings.cursorPlay && screen.frame.contains(mouse)) world.cursor = mouse;
        const Vector2 velocity = engine.mouseVelocity();
        world.cursorSpeed = std::hypot(velocity.dx, velocity.dy);
        world.walls = scan_.walls;
        world.snowySurfaces = snowpack.snowySurfaces();
        world.knockAllowed = settings.knockThings;

        for (const RoamEvent& event : roam.update(dt, world)) handle(event, physics);

        updateDesk(dt, screen, physics, k);
        // 在座位上 / 去同事家了：这边不画
        if (roam.isHome || roam.isAwayVisiting()) {
            walker_.hide();
            return;
        }
        drawWalker(physics, screen, k);
    }

    /// 小猫藏起来了：侧身小猫和桌面上的东西都收起来
    void hideAll() {
        walker_.hide();
        desk_.hide();
    }

    /// 设置里的预览、调试：马上出门溜达
    void goOutNow() { roam.goOutNow(); }

    /// 这次扫描的说明（菜单 / 设置里显示有几处能跳、为什么不能跳）
    std::string scanSummary() const { return scan_.summary(); }

private:
    void handle(const RoamEvent& event, CatPhysics& physics) {
        switch (event.kind) {
            case RoamEvent::Kind::leftSeat: physics.catAway = true; break;
            case RoamEvent::Kind::arrivedHome: physics.landBackInSeat(); break;
            case RoamEvent::Kind::landed: snowpack.puff(roam.pos, roam.surfaceID); break;
            case RoamEvent::Kind::caughtCursor: physics.roamPlayResult(true); break;
            case RoamEvent::Kind::missedCursor: physics.roamPlayResult(false); break;
            case RoamEvent::Kind::releasedTrinket: {
                // 推下去的往外翻跟头；从嘴里掉下来的轻轻转一点
                const float spin = event.vx == 0 ? randomFloat(-2, 2) : event.vx / 14;
                trinkets.release(TrinketFromRaw(event.trinketKind).value_or(Trinket::pen), event.at, event.vx, spin);
                break;
            }
            // 串门、踢文件：第三、四期
            default: break;
        }
    }

    void rescanSurfaces(const RoamScreen& screen, double now, float k) {
        // 侧身小猫放大后站着约 120 画布点高
        const float walkerK = k * CatRenderer::walkerArtScale;
        const RoamScanReport previous = scan_;
        scan_ = RoamSurfaceScanner::scan(windows_.visibleWindows(), screen, 120 * walkerK, 110 * walkerK);
        std::vector<RoamSurface> kept = surfacesInGrace(previous, now);
        surfaces_ = scan_.surfaces;
        surfaces_.insert(surfaces_.end(), kept.begin(), kept.end());
    }

    /// 窗口还在、也没挪，只是这一次扫描里它的上沿没了（一闪而过的菜单挡了一下）：先留着 0.8 秒，
    /// 免得站在上面的小猫和东西凭空掉下去。窗口真关了、挪了就立刻不算
    std::vector<RoamSurface> surfacesInGrace(const RoamScanReport& previous, double now) {
        std::unordered_set<int> present;
        for (const RoamSurface& s : scan_.surfaces) present.insert(s.id);
        for (auto it = graceSince_.begin(); it != graceSince_.end();) {
            it = present.count(it->first) ? graceSince_.erase(it) : std::next(it);
        }
        std::vector<RoamSurface> kept;
        for (const RoamSurface& old : surfaces_) {
            if (present.count(old.id)) continue;
            const std::optional<int> window = Snowpack::windowID(old.id);
            if (!window) continue;
            auto frame = scan_.frames.find(*window);
            auto before = previous.frames.find(*window);
            if (frame == scan_.frames.end() || before == previous.frames.end() ||
                Snowpack::moved(before->second, frame->second)) {
                continue;
            }
            const double since = graceSince_.count(old.id) ? graceSince_[old.id] : now;
            if (now - since >= 0.8) continue;
            graceSince_[old.id] = since;
            kept.push_back(old);
        }
        return kept;
    }

    // MARK: 桌面上的东西：积雪、小东西

    void updateDesk(float dt, const RoamScreen& screen, CatPhysics& physics, float k) {
        updateSnow(dt, screen, physics, k);
        const Rect& visible = screen.visibleFrame;
        RoamSurface floor;
        floor.id = 0;
        floor.minX = visible.minX();
        floor.maxX = visible.maxX();
        floor.y = visible.minY() + 2;
        if (!trinkets.isEmpty()) {
            std::vector<RoamSurface> all = {floor};
            all.insert(all.end(), surfaces_.begin(), surfaces_.end());
            trinkets.update(dt, all, ClosedRangeF{visible.minX(), visible.maxX()});
        }
        struct Sprite {
            Trinket kind;
            Pt pos;
            float angle;
            float opacity;
        };
        std::vector<Sprite> sprites;
        for (const TrinketPhysics::Item& item : trinkets.items) {
            sprites.push_back({item.kind, item.pos, item.angle, TrinketPhysics::opacity(item)});
        }
        // 放在窗口顶上、正准备拨下去的那个
        if (const auto placed = roam.placedTrinket()) {
            if (const auto kind = TrinketFromRaw(placed->kind)) sprites.push_back({*kind, placed->at, 0, 1});
        }
        if (!snowpack.hasVisibleSnow() && sprites.empty()) {
            desk_.hide();
            return;
        }
        // 只覆盖有东西的那块（整块屏幕每帧推一遍太贵）：所有窗口顶 + 地面 + 小东西的外接矩形
        const float unit = k * CatRenderer::walkerArtScale;
        Rect area = visible;
        if (!snowpack.hasVisibleSnow()) {
            bool first = true;
            for (const Sprite& s : sprites) {
                const Size size = CatRenderer::trinketImageSize(s.kind, unit);
                const Rect r{s.pos.x - size.width, s.pos.y - size.height / 2, size.width * 2, size.height * 2};
                area = first ? r : unionRect(area, r);
                first = false;
            }
        }
        const RECT win = toWindowsRect(area);
        desk_.render(win, [&](Canvas& ctx) {
            // 画布：y 向下、原点在区域左上；积雪路径是 macOS 坐标（y 向上，原点在区域左下）→ 上下翻一下
            const float height = area.height;
            if (snowpack.hasVisibleSnow()) {
                ctx.saveGState();
                ctx.translateBy(0, height);
                ctx.scaleBy(1, -1);
                const Pt origin{area.minX(), area.minY()};
                ctx.addPath(snowpack.capShadePath(origin));
                ctx.setFillColor(CatRenderer::rgb(0xDCE5F0, 0.9f));
                ctx.fillPath();
                const Path caps = snowpack.capPath(origin);
                ctx.addPath(caps);
                ctx.setFillColor(Color{0.985f, 0.99f, 1, 1});
                ctx.fillPath();
                // 淡蓝描边：浅色窗口标题栏上也看得见
                ctx.addPath(caps);
                ctx.setStrokeColor(CatRenderer::rgb(0xAFC0D6, 0.9f));
                ctx.setLineWidth(0.8f);
                ctx.strokePath();
                ctx.addPath(snowpack.printPath(origin));
                ctx.setFillColor(CatRenderer::rgb(0x9FB4CC, 0.8f));
                ctx.fillPath();
                const Path clumps = snowpack.clumpPath(origin);
                ctx.addPath(clumps);
                ctx.setFillColor(Color{1, 1, 1, 1});
                ctx.fillPath();
                ctx.addPath(clumps);
                ctx.setStrokeColor(CatRenderer::rgb(0xAFC0D6, 0.7f));
                ctx.setLineWidth(0.6f);
                ctx.strokePath();
                ctx.restoreGState();
            }
            for (const Sprite& s : sprites) {
                // 底边中点在 pos：中心往上半个东西的高度；macOS 坐标 → 画布（y 向下）
                const float half = size(s.kind).height / 2 * unit;
                ctx.saveGState();
                ctx.setAlpha(s.opacity);
                ctx.translateBy(s.pos.x - area.minX(), height - (s.pos.y - area.minY() + half));
                ctx.rotate(s.angle);
                ctx.scaleBy(unit, unit);
                CatRenderer::drawTrinket(ctx, s.kind);
                ctx.restoreGState();
            }
        });
    }

    /// 窗口顶积雪：下雪的季节（或节日预览）里慢慢积；小猫走过踩脚印、跑起来踢雪、抖爪子甩身子
    void updateSnow(float dt, const RoamScreen& screen, CatPhysics& physics, float k) {
        const bool snowing = physics.activeHoliday().snow;
        if (!snowing && snowpack.isEmpty()) return;
        // 真下雪的季节积得慢；预览时几秒就积起来；关掉节日装扮时很快化掉
        const bool decor = CatSettings::shared().holidayDecor;
        const bool realSeason = decor && physics.holidaySeason.snow;
        const float grow = realSeason ? Snowpack::growTime : Snowpack::previewGrowTime;
        const float melt = decor ? (realSeason ? Snowpack::meltTime : Snowpack::previewMeltTime) : 3;
        snowpack.update(dt, snowing, grow, melt, surfaces_, scan_.frames, screen.visibleFrame.minY());
        const float walkerK = k * CatRenderer::walkerArtScale;
        if (roam.isHome) return;
        const RoamPose pose = roam.pose();
        Snowpack::Walker walker;
        walker.pos = roam.pos;
        walker.surfaceID = roam.surfaceID;
        walker.moving = pose == RoamPose::walk || pose == RoamPose::run || pose == RoamPose::stalk;
        walker.running = pose == RoamPose::run;
        // 步态相位一直累加：取模后再转 float（每半个周期落一步，取 2π 的整数倍不影响落步时刻）
        walker.gaitPhase = static_cast<float>(std::fmod(roam.gaitPhase, 2 * kPi * 512));
        walker.facing = roam.facing;
        snowpack.track(walker, walkerK);
        // 抖到一半（爪子甩出去 / 身子拧开）时把雪甩出去
        if (pose == RoamPose::pawShake || pose == RoamPose::bodyShake) {
            if (!snowShakeSpawned_ && roam.shakeProgress() > 0.3f) {
                snowShakeSpawned_ = true;
                snowpack.shakeOff(pose == RoamPose::pawShake ? Snowpack::Shake::paw : Snowpack::Shake::body, roam.pos,
                                  roam.facing, walkerK);
            }
        } else {
            snowShakeSpawned_ = false;
        }
    }

    // MARK: 侧身小猫

    void drawWalker(CatPhysics& physics, const RoamScreen& screen, float k) {
        CatRenderer::WalkerPose pose;
        pose.pose = roam.pose();
        pose.phase = static_cast<float>(std::fmod(roam.gaitPhase, 2 * kPi * 512));
        pose.facing = roam.facing;
        pose.air = roam.airProgress();
        pose.time = static_cast<float>(physics.time);
        pose.blink = std::fmod(physics.time, 4.1) < 0.13;
        pose.peekEdge = roam.peekEdge();
        pose.peekReveal = roam.peekReveal();
        pose.sink = roam.sinkDepth();
        pose.curl = roam.napCurl();
        pose.asleep = roam.napAsleep();
        pose.hunting = roam.isPlaying();
        pose.santaHat = physics.activeHoliday().christmas;
        pose.shake = roam.shakeProgress();
        pose.pawSnow = snowpack.pawSnow;
        pose.tap = roam.tapProgress();
        // 叼着推下桌的小东西
        if (const auto carried = roam.carriedTrinket()) pose.trinket = TrinketFromRaw(*carried);
        pose.runBlend = roam.runBlend;
        pose.moveBlend = roam.moveBlend;
        pose.crouchProgress = roam.crouchProgress();
        pose.landProgress = roam.landProgress();
        pose.skidding = roam.isSkidding();
        pose.turnScale = roam.turnScale;
        if (const auto kick = roam.kickPose()) {
            pose.kickTime = kick->t;
            pose.kickAngle = kick->angle;
        }

        // 摆窗口：画布上的 anchor 落在屏幕上的 feet（平时是脚底；爬窗框时是贴着窗框的那一点）
        const float unit = k * CatRenderer::walkerArtScale;
        const Pt anchor = roam.climbWallOnRight() ? CatRenderer::climbAnchor(*roam.climbWallOnRight())
                                                  : CatRenderer::walkerFeet;
        const Size size{CatRenderer::walkerCanvas.width * unit, CatRenderer::walkerCanvas.height * unit};
        const Rect frame{std::round(roam.pos.x - anchor.x * unit),
                         std::round(roam.pos.y - (CatRenderer::walkerCanvas.height - anchor.y) * unit),
                         std::round(size.width), std::round(size.height)};
        // 屏幕边换算到画布坐标：走出屏幕、偷看时屏幕外的部分不画；跨屏大跳的半空中不裁
        std::optional<RoamDirector::ClipEdge> clip;
        const bool leapingAcross = pose.pose == RoamPose::air && !screen.frame.contains(roam.pos);
        if (const auto edge = roam.clipEdge(); edge && !leapingAcross) {
            switch (edge->edge) {
                case RoamEdge::left:
                case RoamEdge::right: clip = RoamDirector::ClipEdge{edge->edge, (edge->at - frame.minX()) / unit}; break;
                case RoamEdge::bottom:
                    clip = RoamDirector::ClipEdge{
                        RoamEdge::bottom, CatRenderer::walkerCanvas.height - (edge->at - frame.minY()) / unit};
                    break;
            }
        }
        walker_.render(toWindowsRect(frame), [&](Canvas& ctx) {
            ctx.saveGState();
            ctx.scaleBy(frame.width / CatRenderer::walkerCanvas.width, frame.height / CatRenderer::walkerCanvas.height);
            if (clip) {
                const float w = CatRenderer::walkerCanvas.width;
                const float h = CatRenderer::walkerCanvas.height;
                switch (clip->edge) {
                    case RoamEdge::left: ctx.clipTo({clip->at, 0, std::max(0.0f, w - clip->at), h}); break;
                    case RoamEdge::right: ctx.clipTo({0, 0, std::max(0.0f, clip->at), h}); break;
                    case RoamEdge::bottom: ctx.clipTo({0, 0, w, std::max(0.0f, clip->at)}); break;
                }
            }
            CatRenderer::drawWalker(ctx, pose);
            ctx.restoreGState();
        });
    }

    // MARK: 坐标

    /// macOS 坐标的矩形 → Windows 屏幕像素矩形
    static RECT toWindowsRect(const Rect& r) {
        const float primaryHeight = static_cast<float>(GetSystemMetrics(SM_CYSCREEN));
        RECT out;
        out.left = static_cast<LONG>(std::lround(r.minX()));
        out.right = static_cast<LONG>(std::lround(r.maxX()));
        out.top = static_cast<LONG>(std::lround(primaryHeight - r.maxY()));
        out.bottom = static_cast<LONG>(std::lround(primaryHeight - r.minY()));
        return out;
    }

    static Rect unionRect(const Rect& a, const Rect& b) {
        const float x0 = std::min(a.minX(), b.minX());
        const float y0 = std::min(a.minY(), b.minY());
        const float x1 = std::max(a.maxX(), b.maxX());
        const float y1 = std::max(a.maxY(), b.maxY());
        return {x0, y0, x1 - x0, y1 - y0};
    }

    WindowList windows_;
    RoamScanReport scan_;
    std::vector<RoamSurface> surfaces_;
    std::unordered_map<int, double> graceSince_;
    std::optional<RoamScreen> lastScreen_;
    double lastSurfaceScan_ = 0;
    double roamClockStart_ = 0;
    bool snowShakeSpawned_ = false;
    LayeredWindow walker_;
    LayeredWindow desk_;
};

}  // namespace coolcat
