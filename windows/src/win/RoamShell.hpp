#pragma once
// 满屏漫游的 Windows 外壳：macOS 版 AppDelegate 里 updateRoaming / updateDesk / updateSnow / rescanRoamSurfaces 的移植。
// 漫游逻辑（RoamDirector）、积雪（Snowpack）、掉下桌的小东西（TrinketPhysics）、侧身小猫的画法都在公共层；
// 这里负责：每帧把屏幕、窗口顶、座位、按键空闲喂给漫游逻辑，处理它冒出来的事件，再把侧身小猫和积雪画到分层窗口上。
// 串门（第三期）照 macOS 的 updateRoaming 接上了：叫回来的规则、开会时不开门、陪客人玩（playdate / 玩伴）、
// 去串门时走出屏幕边（visitExit）、叼着信出门、每帧推客人猫（stepVisitors）和回话气泡 / 小纸条（stepHomeReply）、
// 客人猫踩雪、客人猫放在窗口顶上的小东西、自家猫打架的样子（hostFightLook）、出门时 20% 顺路串门（visitSomeone）。
// 举牌 / 番茄钟陪伴 / 踢文件（第四期）还没移植：对应的目标先一律为空（sign / focus / kick），接口位置留好了。
// 和 macOS 的差别：小猫只在座位那块屏幕上活动（跨屏踢文件是第四期），所以客人猫的世界（visitorHostWorld）就是这一帧的世界。
// 坐标约定：macOS 那套（主屏左下角为原点、y 向上），单位是物理像素。
// include 顺序：VisitCompanionWin.hpp 第一个（经 VisitNetwork.hpp 先 include <winsock2.h> 再 <windows.h>）。
#include "VisitCompanionWin.hpp"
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

    /// 客人猫落地扬雪、推下桌的小东西、走了以后忘掉它的脚印步态：交给这边的积雪和桌面物理（macOS 的 setupVisits 里那几行）
    void connectVisits(VisitCompanion& visits) {
        visits.onVisitorLanded = [this](Pt pos, std::optional<int> surfaceID) {
            snowpack.puff(pos, surfaceID, false);
        };
        visits.onVisitorReleasedTrinket = [this](int kind, Pt at, float vx) {
            const float spin = vx == 0 ? randomFloat(-2, 2) : vx / 14;
            trinkets.release(TrinketFromRaw(kind).value_or(Trinket::pen), at, vx, spin);
        };
        visits.onVisitorGone = [this](const std::string& id) { snowpack.forgetWalker(id); };
    }

    /// 每帧调一次
    /// - home: 桌面猫窗口（macOS 坐标）
    /// - pixelsPerPoint: 设置里的大小 × 屏幕缩放（画布一个点占多少像素）
    /// - petVisible: 小猫没被藏起来
    /// - visits: 串门（客人猫、回话气泡、叫回来……都在这里每帧推一下）
    void update(float dt, double now, CatPhysics& physics, const Rect& home, float pixelsPerPoint, bool petVisible,
                VisitCompanion& visits) {
        if (!petVisible) {
            hideAll(&visits);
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

        // 在同事家串门时家里有事：开会、agent 等你、关了串门 —— 叫它回来（被拴着也挣断绳子回来）。
        // 踢文件、番茄钟（第四期）接上以后也算在这里
        if (visits.isOut() && (physics.isInMeeting() || physics.agentNeedsYou() || !settings.visits)) {
            visits.recallUrgently();
        }
        // 门口有猫在敲门时开起会来了（可能在共享屏幕）：不开了，告诉对方在开会
        if (physics.isInMeeting() && visits.knockRequest) {
            visits.answerKnock(false, VisitBusyReason::meeting);
        }
        // 同事的猫来串门：自家猫放下手头的事去陪它玩一会儿，你在打字就玩够一会儿回座位，过一阵又惦记着去玩
        const bool canPlay = settings.visits && !physics.isInMeeting() && !physics.agentNeedsYou() &&
                             !visits.isOut() && !physics.feedAge;
        // 专注模式：不自己跳下座位陪客人玩（点了「打一架」照样冲过去）
        const bool playing = visits.updatePlaydate(now, canPlay, canPlay && !settings.focusMode, keyIdle < 2);
        const std::optional<RoamPlaymate> playmate =
            playing ? visits.playmateForHost(roam.isHome ? Pt{home.midX(), home.minY()} : roam.pos) : std::nullopt;
        // 串门、陪客人玩时什么时候回来由串门那边决定（上面已经按开会、agent 等你叫回来了）
        world.mustStayHome = visits.exitEdge() || playmate ? false : physics.prefersStayingHome();
        world.visitExit = visits.exitEdge();
        world.playmate = playmate;

        // 自家猫正在和客人猫打架：漫游停下，原地打完
        const std::optional<VisitorLook> hostFight = visits.hostFightLook(now);
        if (!hostFight) {
            for (const RoamEvent& event : roam.update(dt, world)) {
                handle(event, physics);
                switch (event.kind) {
                    case RoamEvent::Kind::leftSeat: {
                        // 自己出门溜达（不是串门、陪客人叫出去的）：偶尔顺路去同事家串个门
                        const bool plainWander = !visits.exitEdge() && !playmate;
                        if (settings.visits && !settings.focusMode && plainWander && randomDouble(0, 1) < 0.2) {
                            visits.visitSomeone();
                        }
                        break;
                    }
                    case RoamEvent::Kind::wentVisiting: visits.catWentAway(); break;
                    default: break;
                }
            }
        }

        // 来串门的客人猫：和自家猫踩同一套地面、窗口顶；进门先跑去自家猫旁边打招呼
        const bool catHere = !roam.isHome;
        // 自家猫正陪客人玩：客人们也把它当玩伴（跑多快看这一帧挪了多少）
        const float catSpeed = dt > 0 ? (roam.pos.x - lastRoamPos_.x) / dt : 0;
        lastRoamPos_ = roam.pos;
        VisitHostCat homeCat;
        if (playing && catHere && !roam.isAwayVisiting()) {
            RoamPlaymate mate;
            mate.pos = roam.pos;
            mate.surfaceID = roam.pose() == RoamPose::air ? std::nullopt : roam.surfaceID;
            mate.speed = catSpeed;
            mate.homeAfter = false;
            mate.hunting = roam.isHunting();
            homeCat.playmate = mate;
        }
        if (catHere && roam.surfaceID) homeCat.cat = VisitHostCatPosition{roam.pos, *roam.surfaceID};
        homeCat.keyIdle = keyIdle;
        VisitCoopContext coop;
        coop.santaHat = physics.activeHoliday().christmas;
        const bool enjoying = physics.isEnjoyingMusic() && !physics.isAudioQuiet && !physics.isInMeeting();
        coop.musicBeat = enjoying && settings.musicDance ? std::optional<float>(static_cast<float>(physics.beatPhase))
                                                         : std::nullopt;
        coop.musicNotes = enjoying;
        coop.headphones = physics.wearsMusicHeadphones() && !physics.isInMeeting();
        coop.petEnabled = settings.petInteraction;
        coop.surfaces = world.windowTops;
        coop.floor = world.floor;
        coop.screenBounds = visible;
        visits.stepVisitors(dt, world, homeCat, static_cast<float>(physics.time), coop,
                            [&physics](const CatProfile& profile, const std::optional<std::string>& note) {
                                physics.showVisitNotice(note ? "💌 「" + profile.displayName() + "」来带话啦"
                                                             : "👋 「" + profile.displayName() + "」来串门啦");
                            });

        updateDesk(dt, screen, physics, k, visits);
        // 在座位上 / 去同事家了：这边不画；扭打时整只裹进烟尘里
        if (roam.isHome || roam.isAwayVisiting() || (hostFight && hostFight->hidden)) {
            walker_.hide();
            visits.stepHomeReply(dt, roam, walkerFrame_, visible, home, visible, k, true);
            return;
        }
        drawWalker(physics, screen, k, visits, hostFight);
        visits.stepHomeReply(dt, roam, walkerFrame_, visible, home, visible, k, true);
    }

    /// 小猫藏起来了：侧身小猫和桌面上的东西都收起来（回话气泡收掉、小纸条先藏着，再出来时接着贴）
    void hideAll(VisitCompanion* visits = nullptr) {
        walker_.hide();
        desk_.hide();
        if (visits) visits->stepHomeReply(0, roam, std::nullopt, Rect{}, Rect{}, Rect{}, 1, false);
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
            // 串门（wentVisiting、leftSeat 顺路串门）在 update 里接着处理；踢文件：第四期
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

    void updateDesk(float dt, const RoamScreen& screen, CatPhysics& physics, float k, VisitCompanion& visits) {
        updateSnow(dt, screen, physics, k, visits);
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
        // 客人猫放在窗口顶上的（客人猫和自家猫在同一块屏幕上）
        for (const RoamDirector::PlacedTrinket& placed : visits.placedTrinkets()) {
            if (const auto kind = TrinketFromRaw(placed.kind)) sprites.push_back({*kind, placed.at, 0, 1});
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
    void updateSnow(float dt, const RoamScreen& screen, CatPhysics& physics, float k, VisitCompanion& visits) {
        const bool snowing = physics.activeHoliday().snow;
        if (!snowing && snowpack.isEmpty()) return;
        // 真下雪的季节积得慢；预览时几秒就积起来；关掉节日装扮时很快化掉
        const bool decor = CatSettings::shared().holidayDecor;
        const bool realSeason = decor && physics.holidaySeason.snow;
        const float grow = realSeason ? Snowpack::growTime : Snowpack::previewGrowTime;
        const float melt = decor ? (realSeason ? Snowpack::meltTime : Snowpack::previewMeltTime) : 3;
        snowpack.update(dt, snowing, grow, melt, surfaces_, scan_.frames, screen.visibleFrame.minY());
        const float walkerK = k * CatRenderer::walkerArtScale;
        // 客人猫也踩雪留脚印、爪子沾雪、抖落雪块
        visits.trackSnow(snowpack, walkerK);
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

    void drawWalker(CatPhysics& physics, const RoamScreen& screen, float k, const VisitCompanion& visits,
                    const std::optional<VisitorLook>& hostFight) {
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
        // 叼着推下桌的小东西；去带话或带着回话进屏幕时叼着信封
        if (const auto carried = roam.carriedTrinket()) {
            pose.trinket = TrinketFromRaw(*carried);
        } else if ((visits.isCarryingLetter() && roam.visiting) || visits.isCarryingHomeReply()) {
            pose.trinket = Trinket::letter;
        }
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
        // 打架打输了还没好的伤；打着架时照打架的样子画（对峙炸毛、结果冒星星或掉眼泪）
        pose.injuries = MyInjuries::shared().state.current(coolcat::now());
        if (hostFight) CatRenderer::apply(pose, *hostFight);
        const std::vector<VisitorEffect> effects = hostFight ? hostFight->effects : std::vector<VisitorEffect>{};

        // 摆窗口：画布上的 anchor 落在屏幕上的 feet（平时是脚底；爬窗框时是贴着窗框的那一点）
        const float unit = k * CatRenderer::walkerArtScale;
        const Pt anchor = roam.climbWallOnRight() ? CatRenderer::climbAnchor(*roam.climbWallOnRight())
                                                  : CatRenderer::walkerFeet;
        const Size size{CatRenderer::walkerCanvas.width * unit, CatRenderer::walkerCanvas.height * unit};
        const Rect frame{std::round(roam.pos.x - anchor.x * unit),
                         std::round(roam.pos.y - (CatRenderer::walkerCanvas.height - anchor.y) * unit),
                         std::round(size.width), std::round(size.height)};
        walkerFrame_ = frame;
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
            // 打架的特效：炸毛画在猫后面，金星、眼泪、小星星画在猫前面
            if (!effects.empty()) VisitorEffectArt::drawEffects(ctx, pose, effects, false);
            CatRenderer::drawWalker(ctx, pose);
            if (!effects.empty()) VisitorEffectArt::drawEffects(ctx, pose, effects, true);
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
    /// 侧身小猫窗口这一帧摆在哪（回话气泡、小纸条跟着它）；藏起来时还是上一帧的
    std::optional<Rect> walkerFrame_;
    /// 上一帧自家猫在哪：算它跑多快（客人猫把它当玩伴时追不追）
    Pt lastRoamPos_;
    LayeredWindow walker_;
    LayeredWindow desk_;
};

}  // namespace coolcat
