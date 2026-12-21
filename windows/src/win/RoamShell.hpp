#pragma once
// 满屏漫游的 Windows 外壳：macOS 版 AppDelegate 里 updateRoaming / updateDesk / updateSnow / rescanRoamSurfaces 的移植。
// 漫游逻辑（RoamDirector）、积雪（Snowpack）、掉下桌的小东西（TrinketPhysics）、侧身小猫的画法都在公共层；
// 这里负责：每帧把屏幕、窗口顶、座位、按键空闲喂给漫游逻辑，处理它冒出来的事件，再把侧身小猫和积雪画到分层窗口上。
// 串门（第三期）照 macOS 的 updateRoaming 接上了：叫回来的规则、开会时不开门、陪客人玩（playdate / 玩伴）、
// 去串门时走出屏幕边（visitExit）、叼着信出门、每帧推客人猫（stepVisitors）和回话气泡 / 小纸条（stepHomeReply）、
// 客人猫踩雪、客人猫放在窗口顶上的小东西、自家猫打架的样子（hostFightLook）、出门时 20% 顺路串门（visitSomeone）。
// 第四期接上了：agent 等你批准时去你最前面的窗口举牌（agentSignTarget）、番茄钟到点举牌 / 专注时趴在窗口上陪你
// （FocusCompanion）、踢飞文件（FileKickCompanion：kickTarget、kickedFile / kickTargetUnreachable、文件在别的屏幕上时
// 先回座位再跳过去的 roamScreen / holdKick、桌面覆盖层上画文件图标和飞行残影）、串门时家里有事叫回来的全部条件。
// 客人猫一直踩自家座位那块屏幕（visitorHostWorld）：自家猫跨屏去踢文件时，客人不跟着跑到另一块屏幕上。
// 坐标约定：macOS 那套（主屏左下角为原点、y 向上），单位是物理像素。
// include 顺序：VisitCompanionWin.hpp 第一个（经 VisitNetwork.hpp 先 include <winsock2.h> 再 <windows.h>）。
#include "VisitCompanionWin.hpp"
#include <algorithm>
#include <cmath>
#include <optional>
#include <unordered_map>
#include <vector>
#include "../core/Core.hpp"
#include "../core/FileKickCompanion.hpp"
#include "../core/FocusCompanion.hpp"
#include "../core/RoamScan.hpp"
#include "../core/Snowpack.hpp"
#include "LayeredWindow.hpp"
#include "WindowList.hpp"

namespace coolcat {

class RoamShell {
public:
    static float desktopScale() {
        return CatRenderer::walkerArtScale * CatRenderer::desktopMagnification(CatSettings::shared().customPetID.value_or(""));
    }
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
        visits.onVisitorGone = [this](const std::string& id) {
            if (fileKick_) fileKick_->releaseClaim(id);
            snowpack.forgetWalker(id);
        };
    }

    /// 番茄钟、踢飞文件（macOS 的 AppDelegate.focus / fileKick）：AppState 持有，这里只借用（AppState 先放掉 RoamShell 的引用再析构它们）。
    /// 番茄钟要的「你最前面的窗口」用这边扫窗口的同一个 WindowList：上沿 id 里的窗口号才对得上
    void connectCompanions(FocusCompanion& focus, FileKickCompanion& fileKick) {
        focus_ = &focus;
        fileKick_ = &fileKick;
        focus.frontmostWindow = [this](const RoamScreen& screen) { return windows_.frontmostWindow(screen); };
        // 客人猫帮着踢（Swift 里直接把 FileKickCompanion 塞进 VisitCoopContext）
        fileKickHooks_.kickTarget = [this](const std::string& id, const std::vector<RoamSurface>& surfaces,
                                           const RoamSurface& floor, float scale, Pt from) {
            return fileKick_ ? fileKick_->kickTarget(surfaces, floor, scale, from, id) : std::nullopt;
        };
        fileKickHooks_.kicked = [this](const std::string& id, float angle, float dir) {
            if (fileKick_) fileKick_->kicked(angle, dir, id);
        };
        fileKickHooks_.targetUnreachable = [this](const std::string& id) {
            if (fileKick_) fileKick_->targetUnreachable(id);
        };
        fileKickHooks_.releaseClaim = [this](const std::string& id) {
            if (fileKick_) fileKick_->releaseClaim(id);
        };
    }

    /// 退出前：FileKickCompanion 要在 GdiplusShutdown 之前放掉（图标是 GDI+ 位图），先断开这边的借用
    void disconnectCompanions() {
        if (focus_) focus_->frontmostWindow = nullptr;
        focus_ = nullptr;
        fileKick_ = nullptr;
    }

    /// 设置里的「举牌预览」、`--sign-demo`：到这个时刻（mediaTime）为止当作 agent 在等你
    double signDemoUntil = 0;
    /// 牌子上的字（状态文件、客人猫陪着举牌都看它）
    const std::vector<std::string>& signLines() const { return signLines_; }

    /// 每帧调一次（macOS 的 updateRoaming）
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
        // connectCompanions 之前（启动的头一帧之前）不推：番茄钟、踢文件决定了这一帧的大半规则
        if (!focus_ || !fileKick_) return;
        FocusCompanion& focus = *focus_;
        FileKickCompanion& fileKick = *fileKick_;
        const CatSettings& settings = CatSettings::shared();
        const float k = pixelsPerPoint;
        const float walkerK = k * desktopScale();
        const RoamScreen homeScreen = WindowList::screenContaining({home.midX(), home.midY()});
        // 这一帧在哪块屏幕上活动：要踢的文件在别的屏幕上时去那块（正在别处溜达就先回座位：holdKick）
        bool holdKick = false;
        // 八角笼摆在座位那块屏幕上：打着的时候漫游世界也用那块（在别的屏幕上溜达时被拎进笼子，散场掉在那块屏幕上）
        const RoamScreen screen = visits.isInArena() ? homeScreen : roamScreen(homeScreen, holdKick);
        const bool isHomeScreen = screen == homeScreen;
        const Rect& visible = screen.visibleFrame;
        // 换了一块屏幕活动：马上重扫那块屏幕上的窗口
        if (!lastScreen_ || *lastScreen_ != screen) {
            lastScreen_ = screen;
            lastSurfaceScan_ = 0;
        }
        // 窗口上沿：在外面溜达时每秒扫一次，在家时 5 秒一次；窗口顶有雪、地上有东西、有文件要踢时 0.3 秒一次
        // （窗口一拖，雪和文件要马上滑下来，不能悬在半空）
        const bool deskBusy = snowpack.hasVisibleSnow() || !trinkets.isEmpty() || roam.placedTrinket().has_value() ||
                              fileKick.hasFiles();
        const double scanEvery = deskBusy ? 0.3 : (roam.isHome ? 5.0 : 1.0);
        if (now - lastSurfaceScan_ > scanEvery) {
            lastSurfaceScan_ = now;
            rescanSurfaces(screen, now, k);
        }
        const InputEngine& engine = InputEngine::shared();
        // 启动后还没按过键：从启动那一刻算闲置
        if (roamClockStart_ == 0) roamClockStart_ = now;
        const double keyIdle = now - std::max(engine.lastKeyActivityTime(), roamClockStart_);
        const bool focusing = focus.timer().phase() == FocusTimer::Phase::focusing;

        // 在同事家串门时家里有事：开会、agent 等你、要踢文件、开了番茄钟、关了串门 —— 叫它回来（被拴着也挣断绳子回来）
        if (visits.isOut() && (physics.isInMeeting() || physics.agentNeedsYou() || fileKick.isBusy() || focusing ||
                               !settings.visits)) {
            visits.recallUrgently();
        }
        // 门口有猫在敲门时开起会来了（可能在共享屏幕）：不开了，告诉对方在开会
        if (physics.isInMeeting() && visits.knockRequest) {
            visits.answerKnock(false, VisitBusyReason::meeting);
        }
        const std::optional<RoamSignTarget> signTarget = updateSignTarget(physics, screen, keyIdle, now, k);
        const std::optional<RoamSignTarget> focusSpot = focus.focusSpot(surfaces_, screen, now);
        RoamSurface floor;
        floor.id = 0;
        floor.minX = visible.minX();
        floor.maxX = visible.maxX();
        floor.y = visible.minY() + 2;
        // 同事的猫来串门：自家猫放下手头的事去陪它玩一会儿，你在打字就玩够一会儿回座位，过一阵又惦记着去玩
        const bool canPlay = settings.visits && !physics.isInMeeting() && !physics.agentNeedsYou() &&
                             !fileKick.isBusy() && !focusing && !visits.isOut() && !physics.feedAge;
        // 专注模式：不自己跳下座位陪客人玩（点了「打一架」照样冲过去）
        const bool playing = visits.updatePlaydate(now, canPlay, canPlay && !settings.focusMode, keyIdle < 2);
        const std::optional<RoamPlaymate> playmate =
            playing && isHomeScreen ? visits.playmateForHost(roam.isHome ? Pt{home.midX(), home.minY()} : roam.pos)
                                    : std::nullopt;
        // 好几个文件时从近到远：离小猫（在座位上就是座位）最近的先踢
        const Pt catSpot = roam.isHome ? Pt{home.midX(), home.minY()} : roam.pos;
        const std::optional<RoamKickTarget> kickTarget =
            holdKick ? std::nullopt : fileKick.kickTarget(surfaces_, floor, walkerK, catSpot, "home");

        Pt seat{home.minX() + CatPhysics::seatAnchor.x * k, home.maxY() - CatPhysics::seatAnchor.y * k};
        if(desktopScale()>CatRenderer::walkerArtScale) {
            const float border=std::min(visible.width*.5f,90*walkerK);
            seat.x=std::clamp(seat.x,visible.minX()+border,visible.maxX()-border);
        }
        // 同事的飞爪来抓自家猫：先推飞爪（拎出屏幕的那一帧 exitEdge 才定下来，漫游世界要用新的）
        updateSnatch(now, screen, seat, walkerK, physics, visits);
        updateArena(now, homeScreen, walkerK, physics, visits);
        // 体力：在座位上歇着回得快，出门溜达回得慢
        MyStamina::shared().tick(coolcat::now(), roam.isHome);
        const auto& account = AccountCombat::shared();
        if (account.active() && !account.ready()) physics.combatBadge.reset();
        else physics.combatBadge = CombatBadge{MyCombatPower::shared().value(), MyStamina::shared().value()};

        RoamWorld world;
        world.floor = floor;
        world.windowTops = surfaces_;
        world.seat = seat;
        world.homeRect = home;
        world.keyIdle = keyIdle;
        // 举牌预览期间不管打字：你可能正在别处打字，预览也要看得到；到点举牌的路上也不管打字（番茄钟是你自己定的）
        world.userActive = keyIdle < 0.4 && now >= signDemoUntil && !focus.signIgnoresTyping(now);
        // 送牌、陪你专注时只有开会才拦得住；踢文件是你刚叫它去的：开会、跳舞都拦不住；
        // 串门、陪客人玩时什么时候回来由串门那边决定（上面已经按开会、agent 等你叫回来了）
        world.mustStayHome = holdKick || (kickTarget || visits.exitEdge() || playmate
                                              ? false
                                              : (signTarget || focusSpot ? physics.isInMeeting()
                                                                         : physics.prefersStayingHome()));
        world.wanderAllowed = settings.roaming && !settings.focusMode && !physics.agentNeedsYou() && !focusing;
        world.needsAttention = physics.agentNeedsYou();
        // 走路速度、跳跃距离跟着侧身小猫的体型放大
        world.scale=k*CatRenderer::walkerArtScale;
        roam.artMagnification=walkerK/world.scale;
        const auto petID=settings.customPetID.value_or("");
        roam.allowsTricks=roam.artMagnification>1 &&
            (animation::library.get(1,petID) || animation::vectorPet(petID));
        world.screenTop = visible.maxY();
        // 光标逗猫：只看小猫这块屏幕上的光标；设置里关了就当没有
        const Pt mouse = engine.lastMouseLocation();
        if (settings.cursorPlay && screen.frame.contains(mouse)) world.cursor = mouse;
        const Vector2 velocity = engine.mouseVelocity();
        world.cursorSpeed = std::hypot(velocity.dx, velocity.dy);
        world.walls = scan_.walls;
        world.signTarget = signTarget;
        world.focusSpot = focusSpot;
        world.snowySurfaces = snowpack.snowySurfaces();
        world.knockAllowed = settings.knockThings;
        world.kickTarget = kickTarget;
        world.visitExit = visits.exitEdge();
        world.playmate = playmate;

        // 自家猫正在和客人猫打架：漫游停下，原地打完
        const std::optional<VisitorLook> hostFight = visits.hostFightLook(now);
        if (!hostFight) {
            for (const RoamEvent& event : roam.update(dt, world)) {
                handle(event, physics);
                switch (event.kind) {
                    case RoamEvent::Kind::leftSeat: {
                        // 自己出门溜达（不是送牌、陪专注、踢文件、串门、陪客人叫出去的）：偶尔顺路去同事家串个门
                        const bool plainWander =
                            !signTarget && !focusSpot && !kickTarget && !visits.exitEdge() && !playmate;
                        if (settings.visits && !settings.focusMode && plainWander && randomDouble(0, 1) < 0.2) {
                            visits.visitSomeone();
                        }
                        break;
                    }
                    case RoamEvent::Kind::wentVisiting: visits.catWentAway(); break;
                    case RoamEvent::Kind::kickedFile: fileKick.kicked(event.angle, event.dir); break;
                    case RoamEvent::Kind::kickTargetUnreachable: fileKick.targetUnreachable(); break;
                    default: break;
                }
            }
        }
        awayScreen_ = roam.isHome || isHomeScreen ? std::nullopt : std::optional<RoamScreen>(screen);

        // 来串门的客人猫：和自家猫踩同一套地面、窗口顶；进门先跑去自家猫旁边打招呼。
        // 一直用自家座位那块屏幕：自家猫跨屏去踢文件时，客人不跟着跑到另一块屏幕上
        if (isHomeScreen) visitorHostWorld_ = world;
        const bool catHere = !roam.isHome && isHomeScreen;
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
        const RoamWorld& hostWorld = visitorHostWorld_ ? *visitorHostWorld_ : world;
        VisitCoopContext coop;
        coop.focusSpot = isHomeScreen ? focusSpot : std::nullopt;
        coop.signTarget = isHomeScreen ? signTarget : std::nullopt;
        coop.signLines = signLines_;
        coop.isFocusSign = focus.timer().phase() != FocusTimer::Phase::idle && !focus.signLines().empty() &&
                           signLines_ == focus.signLines();
        coop.santaHat = physics.activeHoliday().christmas;
        const bool enjoying = physics.isEnjoyingMusic() && !physics.isAudioQuiet && !physics.isInMeeting();
        coop.musicBeat = enjoying && settings.musicDance ? std::optional<float>(static_cast<float>(physics.beatPhase))
                                                         : std::nullopt;
        coop.musicNotes = enjoying;
        coop.headphones = physics.wearsMusicHeadphones() && !physics.isInMeeting();
        coop.petEnabled = settings.petInteraction;
        coop.canKickOnHomeScreen =
            fileKick.isBusy() && (!fileKick.targetScreen() || *fileKick.targetScreen() == homeScreen);
        coop.fileKick = &fileKickHooks_;
        coop.surfaces = hostWorld.windowTops;
        coop.floor = hostWorld.floor;
        coop.screenBounds = homeScreen.visibleFrame;
        // 飞爪先推：挂在爪子上的客人猫这一帧的位置要在摆客人窗口之前定下来，不然慢一帧
        stepGrabClaw(now, homeScreen, hostWorld, catHere ? roam.pos : hostWorld.seat, static_cast<float>(physics.time),
                     visits);
        visits.stepVisitors(dt, hostWorld, homeCat, static_cast<float>(physics.time), coop,
                            [&physics](const CatProfile& profile, const std::optional<std::string>& note) {
                                physics.showVisitNotice(note ? "💌 「" + profile.displayName() + "」来带话啦"
                                                             : "👋 「" + profile.displayName() + "」来串门啦");
                            });

        updateDesk(dt, screen, isHomeScreen, physics, k, visits);
        // 在座位上 / 去同事家了：这边不画；扭打时整只裹进烟尘里
        if (roam.isHome || roam.isAwayVisiting() || (hostFight && hostFight->hidden)) {
            walker_.hide();
            visits.stepHomeReply(dt, roam, walkerFrame_, visible, home, homeScreen.visibleFrame, k, true);
            return;
        }
        drawWalker(physics, screen, k, visits, hostFight);
        visits.stepHomeReply(dt, roam, walkerFrame_, visible, home, homeScreen.visibleFrame, k, true);
    }

    /// 小猫藏起来了：侧身小猫和桌面上的东西都收起来（回话气泡收掉、小纸条先藏着，再出来时接着贴）
    void hideAll(VisitCompanion* visits = nullptr) {
        walker_.hide();
        desk_.hide();
        if (visits) visits->stepHomeReply(0, roam, std::nullopt, Rect{}, Rect{}, Rect{}, 1, false);
    }

    /// 设置里的预览、调试：马上出门溜达
    void goOutNow() { roam.goOutNow(); }

    /// 设置窗口里「出发 / 偷看 / 打盹 / 跳台 / 推东西」几个预览（macOS AppDelegate.runDemo 的漫游部分）
    enum class Demo { roam, peek, nap, hop, knock };

    /// 做不了时冒气泡说明原因（不然点了像没反应）；跳台、推东西先现扫一遍小猫所在屏幕的窗口顶
    /// - home: 桌面猫窗口（macOS 坐标）；pixelsPerPoint: 设置里的大小 × 屏幕缩放
    void runDemo(Demo demo, CatPhysics& physics, const Rect& home, float pixelsPerPoint) {
        if (const std::optional<std::string> reason = physics.stayHomeReason()) {
            physics.explainCannotRoam(*reason);
            return;
        }
        if (demo == Demo::hop || demo == Demo::knock) {
            const RoamScreen screen = WindowList::screenContaining({home.midX(), home.midY()});
            rescanSurfaces(screen, mediaTime(), pixelsPerPoint);
        }
        switch (demo) {
            case Demo::roam: roam.goOutNow(); break;
            case Demo::peek:
                roam.peekNow(randomElement(std::vector<RoamEdge>{RoamEdge::bottom, RoamEdge::left, RoamEdge::right}));
                break;
            case Demo::nap: roam.napNow(); break;
            case Demo::hop:
                if (scan_.surfaces.empty()) {
                    physics.showNotice("🪟 " + scan_.summary());
                    return;
                }
                roam.hopNow();
                break;
            case Demo::knock: {
                const float k = pixelsPerPoint * desktopScale();
                const bool wideEnough = std::any_of(scan_.surfaces.begin(), scan_.surfaces.end(),
                                                    [k](const RoamSurface& s) { return s.width() >= 170 * k; });
                if (!wideEnough) {
                    physics.showNotice("😼 没有够宽的窗口顶可以推东西。" + scan_.summary());
                    return;
                }
                roam.knockNow();
                break;
            }
        }
    }

    /// 这次扫描的说明（菜单 / 设置里显示有几处能跳、为什么不能跳）
    std::string scanSummary() const { return scan_.summary(); }

private:
    RoamPose lastPose_ = RoamPose::stand;
    float poseStart_ = 0;
    // MARK: 机械飞爪

    /// 被抓的一方：同事的飞爪从屏幕顶飞下来揪住自家猫（在座位上就从座位上拎走），拎出屏幕顶就算去对方家了
    void updateSnatch(double now, const RoamScreen& screen, Pt seat, float unit, CatPhysics& physics,
                      VisitCompanion& visits) {
        const auto& trip = visits.trip();
        if (!trip || trip->state != VisitCompanion::TripState::snatched) {
            // 拎到一半不拎了（叫回来了、断了、藏起来又出来了）：松爪，猫掉下来自己回家
            // （八角笼里的猫由 updateArena 拎着，不归这里管）
            if (visits.snatchRig || (roam.isCarried() && !visits.isInArena())) {
                visits.snatchRig.reset();
                if (visits.snatchWindow) visits.snatchWindow->orderOut();
                roam.dropFromClaw();
            }
            return;
        }
        if (!visits.snatchRig) {
            const Pt feet = roam.isHome ? seat : roam.pos;
            visits.snatchRig = ClawRig{ClawRig::Mission::snatch, now, screen.frame.maxY(),
                                       ClawRig::gripPoint(feet, roam.facing, unit), ClawRig::offscreenMargin(unit)};
        }
        const ClawRig rig = *visits.snatchRig;
        const ClawRig::Frame frame = rig.frame(now);
        if (!visits.snatchWindow) visits.snatchWindow = std::make_shared<ClawWindow>();
        visits.snatchWindow->show(frame, unit, static_cast<float>(physics.time));
        if (frame.holding) {
            if (roam.isHome) physics.catAway = true;
            roam.hang(ClawRig::feet(frame.tip, roam.facing, unit));
        }
        if (rig.isDone(now)) {
            const RoamEdge edge = randomBool() ? RoamEdge::left : RoamEdge::right;
            roam.carriedAway(edge);
            visits.snatchLifted(edge);
            visits.snatchRig.reset();
            visits.snatchWindow->orderOut();
        }
    }

    // MARK: 八角笼约架

    /// 约架开打：自家猫被「拎」进笼子（漫游里藏起来，笼子窗口里画），散场时从笼子里的位置掉下来自己回家
    void updateArena(double now, const RoamScreen& homeScreen, float unit, CatPhysics& physics,
                     VisitCompanion& visits) {
        const ArenaCatControl control = visits.stepArena(now, homeScreen.visibleFrame, unit);
        visits.stepRingside(now, homeScreen.visibleFrame, unit);
        switch (control.kind) {
            case ArenaCatControl::Kind::none: break;
            case ArenaCatControl::Kind::hold:
                if (roam.isHome) physics.catAway = true;
                roam.hang(control.point);
                break;
            case ArenaCatControl::Kind::release:
                roam.hang(control.point);
                roam.dropFromClaw();
                break;
        }
    }

    /// 抓的一方：飞爪从自家猫头顶出发，拎着抓来的猫回来，松爪丢在自家猫旁边（客人猫都在座位那块屏幕上）
    void stepGrabClaw(double now, const RoamScreen& homeScreen, const RoamWorld& host, Pt catFeet, float time,
                      VisitCompanion& visits) {
        // 漫游世界的 scale 已经是侧身小猫的画布单位（k × walkerArtScale）
        const float unit = host.scale;
        const RoamSurface& floor = host.floor;
        const Pt launch{catFeet.x, catFeet.y + (ClawRig::gripAboveFeet + 110) * unit};
        // 丢在自家猫靠屏幕中间那一侧，离开一段好冲上去打
        const float side = catFeet.x > (floor.minX + floor.maxX) / 2 ? -1.0f : 1.0f;
        const float margin = 90 * unit;
        const float dropX = std::min(std::max(catFeet.x + side * 230 * unit, floor.minX + margin), floor.maxX - margin);
        ClawScene scene;
        scene.unit = unit;
        scene.top = homeScreen.frame.maxY();
        scene.launchSpot = launch;
        scene.dropSpot = Pt{dropX, floor.y + (ClawRig::gripAboveFeet + 130) * unit};
        scene.time = time;
        visits.stepClaw(now, scene);
    }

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
            // 串门（wentVisiting、leftSeat 顺路串门）、踢文件（kickedFile、kickTargetUnreachable）在 update 里接着处理
            default: break;
        }
    }

    // MARK: 举牌提醒

    /// agent 等你批准、你 3 秒没打字（多半在看别的窗口）：小猫去你最前面的窗口顶上举牌；
    /// 窗口顶站不上去就在它正下方的屏幕底边举。每次等待只送一次，开会时不去
    std::optional<RoamSignTarget> updateSignTarget(CatPhysics& physics, const RoamScreen& screen, double keyIdle,
                                                   double now, float k) {
        if (std::optional<RoamSignTarget> agent = agentSignTarget(physics, screen, keyIdle, now, k)) return agent;
        // 番茄钟到点：在你的窗口顶上举「第 N 个番茄完成」（agent 等你更要紧，排在前面）；开会时不去
        if (physics.isInMeeting()) {
            focus_->cancelSign();
            return std::nullopt;
        }
        std::optional<RoamSignTarget> target =
            focus_->reminderSign(scan_.surfaces, screen, keyIdle, now, roam.isHoldingSign());
        if (!target) return std::nullopt;
        signLines_ = focus_->signLines();
        return target;
    }

    std::optional<RoamSignTarget> agentSignTarget(CatPhysics& physics, const RoamScreen& screen, double keyIdle,
                                                  double now, float k) {
        const CatSettings& settings = CatSettings::shared();
        const bool demo = now < signDemoUntil;
        const bool waiting = physics.agentNeedsYou() || demo;
        if (!waiting) {
            signEpisodeDone_ = false;
            frontWindow_.reset();
            return std::nullopt;
        }
        // 送牌路上你打字了：你已经在回应了，这次等待不再送
        if (roam.delivering && keyIdle < 0.4 && !demo) signEpisodeDone_ = true;
        // 专注模式：守在键盘前挥爪提醒，不跑过去（预览照样跑；陪番茄钟时本来就不在键盘前，照常醒来去举牌）
        const bool staysAtKeyboard = settings.focusMode && focus_->timer().phase() != FocusTimer::Phase::focusing;
        if (!(settings.agentSign && (demo || !staysAtKeyboard) && !signEpisodeDone_ && !physics.isInMeeting() &&
              (demo || keyIdle >= 3 || roam.delivering))) {
            return std::nullopt;
        }
        if (now - lastFrontScan_ > 0.5) {
            const bool wasNone = !frontWindow_ && !roam.delivering;
            lastFrontScan_ = now;
            frontWindow_ = windows_.frontmostWindow(screen);
            // 刚开始送：现扫一遍跳台，路线用最新的窗口位置
            if (wasNone) rescanSurfaces(screen, now, k);
        }
        if (!frontWindow_) return std::nullopt;
        if (demo) {
            signLines_ = {"Claude Code 等你批准", "举牌提醒预览"};
        } else {
            for (const ClaudeSessionLine& line : physics.claudeLines) {
                if (line.kind != ClaudeSessionLine::Kind::waiting) continue;
                signLines_ = {std::string(displayName(line.agent)) + " " + line.detail, line.project};
                break;
            }
        }
        const Rect& visible = screen.visibleFrame;
        return RoamSignTarget::over(frontWindow_->id, frontWindow_->rect, scan_.surfaces,
                                    ClosedRangeF{visible.minX(), visible.maxX()}, k * desktopScale());
    }

    // MARK: 踢飞文件

    /// 这一帧小猫在哪块屏幕上活动：平时在座位那块；要踢的文件在别的屏幕上时去那块。
    /// 正在另一块屏幕上溜达时先不去（holdKick：叫它回座位，回来了再从座位跳过去）
    RoamScreen roamScreen(const RoamScreen& home, bool& holdKick) const {
        holdKick = false;
        const std::optional<RoamScreen> here = roam.isHome ? std::nullopt : awayScreen_;
        if (!fileKick_->isBusy()) return here ? *here : home;
        const RoamScreen target = fileKick_->targetScreen() ? *fileKick_->targetScreen() : home;
        if (roam.isHome) return target;
        const RoamScreen current = here ? *here : home;
        holdKick = current != target;
        return current;
    }

    void rescanSurfaces(const RoamScreen& screen, double now, float k) {
        // 侧身小猫放大后站着约 120 画布点高
        const float walkerK = k * desktopScale();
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

    void updateDesk(float dt, const RoamScreen& screen, bool isHomeScreen, CatPhysics& physics, float k,
                    VisitCompanion& visits) {
        updateSnow(dt, screen, isHomeScreen, physics, k, visits);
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
        // 客人猫放在窗口顶上的（客人猫只在自家座位那块屏幕上）
        if (isHomeScreen) {
            for (const RoamDirector::PlacedTrinket& placed : visits.placedTrinkets()) {
                if (const auto kind = TrinketFromRaw(placed.kind)) sprites.push_back({*kind, placed.at, 0, 1});
            }
        }
        // 要踢的文件：一个个蹦出来、落稳、被踢飞；任意一只小猫靠近时瑟瑟发抖
        const float unit = k * desktopScale();
        fileKick_->update(dt, surfaces_, floor, screen, unit);
        std::vector<float> catXs;
        if (!roam.isHome) catXs.push_back(roam.pos.x);
        if (isHomeScreen) {
            const std::vector<float> visitorXs = visits.visitorXs();
            catXs.insert(catXs.end(), visitorXs.begin(), visitorXs.end());
        }
        const std::vector<FileKickSprite> files = fileKick_->sprites(catXs, unit);
        if (!snowpack.hasVisibleSnow() && sprites.empty() && files.empty()) {
            desk_.hide();
            return;
        }
        // 只覆盖有东西的那块（整块屏幕每帧推一遍太贵）：所有窗口顶 + 地面 + 小东西、文件（连同残影）的外接矩形
        Rect area = visible;
        if (!snowpack.hasVisibleSnow()) {
            bool first = true;
            auto include = [&](const Rect& r) {
                area = first ? r : unionRect(area, r);
                first = false;
            };
            for (const Sprite& s : sprites) {
                const Size size = CatRenderer::trinketImageSize(s.kind, unit);
                include(Rect{s.pos.x - size.width, s.pos.y - size.height / 2, size.width * 2, size.height * 2});
            }
            for (const FileKickSprite& file : files) {
                // 转着飞时对角线比边长长：按 0.75 倍边长（> √2 / 2）留余量
                const float half = file.size * std::max(file.scale, 1.0f) * 0.75f;
                include(Rect{file.center.x - half, file.center.y - half, half * 2, half * 2});
                for (const KickGhost& ghost : file.trail) {
                    const float h = file.size * std::max(ghost.scale, 1.0f) * 0.75f;
                    include(Rect{ghost.center.x - h, ghost.center.y - h, h * 2, h * 2});
                }
            }
            // 飞出屏幕的文件不再撑大覆盖层
            area = intersectRect(area, screen.frame);
            if (!(area.width >= 1) || !(area.height >= 1)) {
                desk_.hide();
                return;
            }
        }
        const RECT win = toWindowsRect(area);
        // 积雪、小东西那一层比猫低一档：垫在自家猫窗口下面
        desk_.setBelowOwnWindows(true);
        desk_.renderWithGraphics(win, [&](Gdiplus::Graphics& graphics, Canvas& ctx) {
            // 文件图标是 GDI+ 位图：画位图的回调要知道底下这块 Graphics
            visit_win::ImageRenderScope imageScope(graphics);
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
            // 文件画在最上面（盖过积雪和小东西）：飞起来时后面先拖几道残影
            for (const FileKickSprite& file : files) drawFile(ctx, file, area);
        });
    }

    /// DeskOverlay 的 FileLayerGroup：图标本身 + 飞行残影（取第 2 / 4 / 6 帧前的位置，越往后越淡）。
    /// 角度是 macOS 的逆时针为正（y 向上）；画布 y 向下，所以转 -angle。和 macOS 的差别：图标下没有投影（画布没有阴影接口）
    static void drawFile(Canvas& ctx, const FileKickSprite& file, const Rect& area) {
        if (!file.icon) return;
        auto place = [&](Pt center, float angle, float scale, float opacity) {
            const float side = file.size * scale;
            if (!(side > 0) || !(opacity > 0)) return;
            ctx.saveGState();
            ctx.setAlpha(opacity);
            ctx.translateBy(center.x - area.minX(), area.height - (center.y - area.minY()));
            ctx.rotate(-angle);
            VisitLetterImage::drawImage(ctx, *file.icon, Rect{-side / 2, -side / 2, side, side});
            ctx.restoreGState();
        };
        static constexpr struct {
            int back;
            float opacity;
        } ghostSteps[] = {{6, 0.08f}, {4, 0.18f}, {2, 0.32f}};
        for (const auto& step : ghostSteps) {
            const int index = static_cast<int>(file.trail.size()) - step.back;
            if (index < 0) continue;
            const KickGhost& ghost = file.trail[static_cast<size_t>(index)];
            place(ghost.center, ghost.angle, ghost.scale, step.opacity);
        }
        place(file.center, file.angle, file.scale, file.opacity);
    }

    /// 窗口顶积雪：下雪的季节（或节日预览）里慢慢积；小猫走过踩脚印、跑起来踢雪、抖爪子甩身子
    void updateSnow(float dt, const RoamScreen& screen, bool isHomeScreen, CatPhysics& physics, float k,
                    VisitCompanion& visits) {
        const bool snowing = physics.activeHoliday().snow;
        if (!snowing && snowpack.isEmpty()) return;
        // 真下雪的季节积得慢；预览时几秒就积起来；关掉节日装扮时很快化掉
        const bool decor = CatSettings::shared().holidayDecor;
        const bool realSeason = decor && physics.holidaySeason.snow;
        const float grow = realSeason ? Snowpack::growTime : Snowpack::previewGrowTime;
        const float melt = decor ? (realSeason ? Snowpack::meltTime : Snowpack::previewMeltTime) : 3;
        snowpack.update(dt, snowing, grow, melt, surfaces_, scan_.frames, screen.visibleFrame.minY());
        const float walkerK = k * desktopScale();
        // 客人猫也踩雪留脚印、爪子沾雪、抖落雪块（客人猫只在自家座位那块屏幕上）
        if (isHomeScreen) visits.trackSnow(snowpack, walkerK);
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
        if (pose.pose!=lastPose_ || static_cast<float>(physics.time)<poseStart_) {lastPose_=pose.pose;poseStart_=static_cast<float>(physics.time);}
        pose.poseAge=static_cast<float>(physics.time)-poseStart_;
        if (pose.pose == RoamPose::sit && roam.activity) pose.sitRemaining = roam.activity->remaining;
        pose.phase=static_cast<float>(std::fmod(roam.gaitPhase/roam.artMagnification,2*kPi*512));
        if(roam.activity && roam.activity->trick>=0 && !hostFight) {
            pose.trick=roam.activity->trick;
            pose.trickProgress=1-roam.activity->remaining/RoamDirector::trickDurations[pose.trick];
        }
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
        pose.signLines = signLines_;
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
        // 陪你专注时蜷着睡：身上显示这个番茄还剩多少
        if (roam.isFocusNapping() && focus_) pose.focusLeft = focus_->fractionLeft();
        if (const auto kick = roam.kickPose()) {
            pose.kickTime = kick->t;
            pose.kickAngle = kick->angle;
        }
        // 打架打输了还没好的伤；打着架时照打架的样子画（对峙炸毛、结果冒星星或掉眼泪）
        pose.injuries = MyInjuries::shared().state.current(coolcat::now());
        if (hostFight) CatRenderer::apply(pose, *hostFight);
        const std::vector<VisitorEffect> effects = hostFight ? hostFight->effects : std::vector<VisitorEffect>{};

        // 摆窗口：画布上的 anchor 落在屏幕上的 feet（平时是脚底；爬窗框时是贴着窗框的那一点）
        const float unit = k * desktopScale();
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

    static Rect intersectRect(const Rect& a, const Rect& b) {
        const float x0 = std::max(a.minX(), b.minX());
        const float y0 = std::max(a.minY(), b.minY());
        const float x1 = std::min(a.maxX(), b.maxX());
        const float y1 = std::min(a.maxY(), b.maxY());
        return {x0, y0, std::max(0.0f, x1 - x0), std::max(0.0f, y1 - y0)};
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

    // MARK: 第四期：番茄钟、踢文件、举牌

    FocusCompanion* focus_ = nullptr;
    FileKickCompanion* fileKick_ = nullptr;
    /// 客人猫帮着踢文件时调的口子（VisitCoopContext 只存指针，要活得比每一帧长）
    VisitFileKickHooks fileKickHooks_;
    /// 小猫跑去别的屏幕踢文件时在哪块屏幕上（回到座位就清掉）
    std::optional<RoamScreen> awayScreen_;
    /// 自家座位那块屏幕上最近一帧的漫游世界：客人猫一直踩这块屏幕
    std::optional<RoamWorld> visitorHostWorld_;
    /// 这次等待已经送过牌、你也回应过了：不再反复跑过去（等 agent 不等了再重置）
    bool signEpisodeDone_ = false;
    /// 你正在看的窗口（每 0.5 秒看一次）
    std::optional<RoamWindowInfo> frontWindow_;
    double lastFrontScan_ = 0;
    std::vector<std::string> signLines_;
};

}  // namespace coolcat
