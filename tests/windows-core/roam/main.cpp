// 漫游逻辑的行为对照测试（C++ 一侧）：和 main.swift 跑同一组脚本，逐行比输出（run.sh）。
// 随机数从 RoamDirector / Snowpack 的构造参数注入同一个 LCG；步长 1/64 秒（float / double 累加都精确）。
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>

#include "CatRoam.hpp"
#include "Snowpack.hpp"
#include "Trinkets.hpp"

using namespace coolcat;

namespace {

/// 64 位 LCG（Knuth MMIX 常数），取高 53 位成 [0, 1)：和 main.swift 的 Rng 一模一样
class Rng {
public:
    explicit Rng(uint64_t seed) : state_(seed) {}
    double next() {
        state_ = state_ * 6364136223846793005ULL + 1442695040888963407ULL;
        return static_cast<double>(state_ >> 11) / 9007199254740992.0;
    }

private:
    uint64_t state_;
};

const float dt = 1.0f / 64.0f;
const int stepsPerScenario = 16000;

std::string f(double v) {
    char buf[64];
    std::snprintf(buf, sizeof(buf), "%.2f", v);
    return buf;
}

const char* poseName(RoamPose p) {
    switch (p) {
        case RoamPose::stand: return "stand";
        case RoamPose::walk: return "walk";
        case RoamPose::run: return "run";
        case RoamPose::crouch: return "crouch";
        case RoamPose::air: return "air";
        case RoamPose::land: return "land";
        case RoamPose::sit: return "sit";
        case RoamPose::peek: return "peek";
        case RoamPose::stalk: return "stalk";
        case RoamPose::wiggle: return "wiggle";
        case RoamPose::climb: return "climb";
        case RoamPose::sign: return "sign";
        case RoamPose::curl: return "curl";
        case RoamPose::pawShake: return "pawShake";
        case RoamPose::bodyShake: return "bodyShake";
        case RoamPose::knockTap: return "knockTap";
        case RoamPose::kick: return "kick";
    }
    return "?";
}

const char* stalkPhaseName(RoamDirector::Stalk::Phase p) {
    switch (p) {
        case RoamDirector::Stalk::Phase::notice: return "notice";
        case RoamDirector::Stalk::Phase::creep: return "creep";
        case RoamDirector::Stalk::Phase::wiggle: return "wiggle";
        case RoamDirector::Stalk::Phase::dash: return "dash";
    }
    return "?";
}

const char* knockPhaseName(RoamDirector::KnockPhase p) {
    switch (p) {
        case RoamDirector::KnockPhase::setDown: return "setDown";
        case RoamDirector::KnockPhase::stare: return "stare";
        case RoamDirector::KnockPhase::tap: return "tap";
        case RoamDirector::KnockPhase::watch: return "watch";
    }
    return "?";
}

std::string actName(const std::optional<RoamDirector::Activity>& activity) {
    if (!activity) return "nil";
    const auto& a = *activity;
    using K = RoamDirector::Activity::Kind;
    switch (a.kind) {
        case K::walk: return "walk(" + f(a.toX) + "," + (a.run ? "1" : "0") + ")";
        case K::peek: return "peek(" + f(a.peekState.t) + "," + f(a.peekState.hold) + ")";
        case K::nap: return "nap(" + f(a.napState.t) + "," + f(a.napState.hold) + ")";
        case K::crouch: return "crouch(" + f(a.t) + "," + f(a.duration) + ")";
        case K::jump: return "jump(" + f(a.jumpState.t) + "," + f(a.jumpState.duration) + ")";
        case K::stalk: return std::string("stalk(") + stalkPhaseName(a.stalkState.phase) + "," + f(a.stalkState.t) + ")";
        case K::pounce: return "pounce(" + f(a.pounceState.jump.t) + "," + (a.pounceState.caught ? "1" : "0") + ")";
        case K::climb: return "climb(" + f(a.climbState.y) + ")";
        case K::sign: return "sign";
        case K::shake: return std::string("shake(") + (a.shakeState.paw ? "1" : "0") + "," + f(a.shakeState.t) + ")";
        case K::knock: return std::string("knock(") + knockPhaseName(a.knockState.phase) + "," + f(a.knockState.t) + ")";
        case K::kick: return "kick(" + f(a.kickState.t) + "," + f(a.kickState.angle) + ")";
        case K::away: return "away";
        case K::land: return "land(" + f(a.t) + "," + f(a.duration) + "," + (a.skidding ? "1" : "0") + ")";
        case K::sit: return "sit(" + f(a.remaining) + ")";
        case K::fall: return "fall(" + f(a.vy) + ")";
        case K::carried: return "carried";
    }
    return "?";
}

std::string evName(const RoamEvent& e) {
    using K = RoamEvent::Kind;
    switch (e.kind) {
        case K::leftSeat: return "leftSeat";
        case K::arrivedHome: return "arrivedHome";
        case K::landed: return "landed";
        case K::caughtCursor: return "caughtCursor";
        case K::missedCursor: return "missedCursor";
        case K::releasedTrinket:
            return "released(" + std::to_string(e.trinketKind) + "," + f(e.at.x) + "," + f(e.at.y) + "," + f(e.vx) + ")";
        case K::kickedFile: return "kicked(" + f(e.angle) + "," + f(e.dir) + ")";
        case K::kickTargetUnreachable: return "kickUnreachable";
        case K::wentVisiting: return "wentVisiting";
        case K::backFromVisit: return "backFromVisit";
        case K::greeted: return "greeted";
    }
    return "?";
}

/// 窗口：号码 + 位置（屏幕坐标，y 向上）
struct Win {
    int no;
    Rect frame;
};

std::vector<Win> windows(int scenario, int step) {
    Rect w1{200, 60, 420, 240};
    Rect w2{1250, 60, 450, 360};
    const Rect w3{1300, 60, 200, 760};
    // 窗口挪动：站在上面的猫跟着走或者掉下来，积雪滑落
    if (scenario == 4 && step >= 6000) w1.x = 350;
    if (scenario == 1 && step >= 9000) w2.x = 1150;
    std::vector<Win> out = {Win{1, w1}, Win{2, w2}, Win{3, w3}};
    if (scenario == 5) {
        // 窗口 2 关掉一会儿（站在上面的猫掉下来）；窗口 4 很高、没窗框可爬（上不去）
        if (step >= 7000 && step < 7400) out.erase(out.begin() + 1);
        out.push_back(Win{4, Rect{1750, 60, 150, 840}});
    }
    return out;
}

class Driver {
public:
    explicit Driver(int scenario)
        : scenario_(scenario),
          rng_(std::make_shared<Rng>(static_cast<uint64_t>(1000 + scenario))),
          snowRng_(std::make_shared<Rng>(static_cast<uint64_t>(5000 + scenario))),
          director_([rng = rng_] { return rng->next(); }),
          snow_([rng = snowRng_] { return rng->next(); }) {}

    void run() {
        for (int s = 0; s < stepsPerScenario; ++s) stepOnce(s);
    }

private:
    int scenario_;
    std::shared_ptr<Rng> rng_;
    std::shared_ptr<Rng> snowRng_;
    RoamDirector director_;
    TrinketPhysics trinkets_;
    Snowpack snow_;
    std::optional<RoamKickTarget> kick_;
    bool kickDone_ = false;
    RoamPose lastPose_ = RoamPose::stand;
    int homeStreak_ = 0;
    int demoIndex_ = 0;
    /// 喂给 Snowpack.track 的步态相位：director.gaitPhase 在 C++ 里是 float、Swift 里是 double，一直累加下去
    /// 两边会差零点几弧度，落脚的那一帧可能差一帧（多踩一个脚印、多取一次随机数，之后雪块全对不上）。
    /// 这里用二进制精确的增量自己累加，两边一模一样
    double walkPhase_ = 0;

    void stepOnce(int s) {
        const double t = static_cast<double>(s) * static_cast<double>(dt);
        const std::vector<Win> wins = windows(scenario_, s);
        const float scale = scenario_ == 4 ? 1.25f : (scenario_ == 5 ? 0.8f : 1.0f);
        const RoamSurface floor{0, 0, 1920, 60};
        std::vector<RoamSurface> tops;
        for (const auto& w : wins) tops.push_back(RoamSurface{w.no * 8 + 1, w.frame.minX(), w.frame.maxX(), w.frame.maxY()});
        Rect w3;
        for (const auto& w : wins) {
            if (w.no == 3) w3 = w.frame;
        }
        RoamWorld world;
        world.floor = floor;
        world.windowTops = tops;
        world.seat = Pt{960, 250};
        world.homeRect = Rect{800, 60, 320, 230};
        world.keyIdle = 40 + t;
        world.userActive = false;
        world.mustStayHome = false;
        world.scale = scale;
        world.screenTop = 1100;
        world.walls = {RoamWall{w3.minX(), true, w3.minY(), w3.maxY(), 25},
                       RoamWall{w3.maxX(), false, w3.minY(), w3.maxY(), 25}};
        world.knockAllowed = true;
        world.snowySurfaces = snow_.snowySurfaces();

        switch (scenario_) {
            case 1:
                // 自己溜达；中间打一下字叫它回来，再闲下来；开一小会儿会
                if (s == 0) director_.goOutNow();
                if (s >= 4000) world.keyIdle = static_cast<double>(s - 4000) * static_cast<double>(dt);
                if (s == 4000) world.userActive = true;
                if (s >= 12000 && s < 12100) world.mustStayHome = true;
                // 机械飞爪：拎起来晃一会儿松开掉下去；再拎一次拎出屏幕（算串门去了），过一阵从左边回来
                if (s >= 6000 && s < 6150) director_.hang(Pt{1000 + static_cast<float>(s - 6000), 700});
                if (s == 6150) director_.dropFromClaw();
                if (s >= 9500 && s < 9600) director_.hang(Pt{500, 800 + static_cast<float>(s - 9500) * 3});
                if (s == 9600) director_.carriedAway(RoamEdge::left);
                if (s >= 9600 && s < 10500) world.visitExit = RoamEdge::left;
                break;
            case 2:
                // 光标逗猫：慢慢晃，偶尔甩一下，偶尔离开屏幕
                if (s == 0) director_.goOutNow();
                if (s >= 200 && static_cast<int>(t) % 40 < 35) {
                    double x = 960 + 600 * std::sin(0.35 * t);
                    double vx = 600 * 0.35 * std::cos(0.35 * t);
                    if (static_cast<int>(t) % 17 == 0) {
                        x += 400 * std::sin(6 * t);
                        vx += 2400 * std::cos(6 * t);
                    }
                    const double y = 60 + 30 + 80 * std::max(0.0, std::sin(0.9 * t));
                    world.cursor = Pt{static_cast<float>(x), static_cast<float>(y)};
                    world.cursorSpeed = static_cast<float>(std::fabs(vx));
                }
                break;
            case 5:
                // 客人猫：不回座位，一直在外面；光标逗猫、在窗口顶上一起玩、窗口关掉掉下来、踢上不去的窗口上的文件、串门
                world.returnAfterTask = false;
                if (s == 0) director_.goOutNow();
                if ((s >= 100 && s < 3000) || s >= 12500) {
                    double x = 960 + 600 * std::sin(0.35 * t);
                    double vx = 600 * 0.35 * std::cos(0.35 * t);
                    if (static_cast<int>(t) % 17 == 0) {
                        x += 400 * std::sin(6 * t);
                        vx += 2400 * std::cos(6 * t);
                    }
                    const double y = 60 + 30 + 80 * std::max(0.0, std::sin(0.9 * t));
                    world.cursor = Pt{static_cast<float>(x), static_cast<float>(y)};
                    world.cursorSpeed = static_cast<float>(std::fabs(vx));
                }
                if (s >= 3000 && s < 6000) {
                    const double tp = static_cast<double>(s - 3000) * static_cast<double>(dt);
                    const bool inAir = static_cast<int>(tp) % 7 == 3;
                    RoamPlaymate mate;
                    mate.pos = Pt{static_cast<float>(1475 + 150 * std::sin(0.7 * tp)), inAir ? 470.0f : 420.0f};
                    mate.surfaceID = inAir ? std::nullopt : std::optional<int>(17);
                    mate.speed = static_cast<float>(105 * std::cos(0.7 * tp));
                    mate.homeAfter = false;
                    mate.hunting = static_cast<int>(tp) % 5 < 2;
                    world.playmate = mate;
                }
                if (s == 9000 && !kickDone_) kick_ = RoamKickTarget{33, 1820, 16, true};
                world.kickTarget = kick_;
                if (s >= 11000 && s < 12500) world.visitExit = RoamEdge::left;
                break;
            case 3:
                // 任务：跳台 → 举牌 → 踢文件 → 陪番茄钟（要爬窗框）→ 串门 → 打招呼 → 一起玩 → 停住 → agent 等你
                if (s == 0) director_.hopNow();
                if (s >= 1500 && s < 3000) world.signTarget = RoamSignTarget{17, 1400};
                if (s == 3500 && !kickDone_) kick_ = RoamKickTarget{9, 500, 20, false};
                if (s == 3600 && kick_) kick_->ready = true;
                if (s == 4800 && kick_) kick_ = std::nullopt;
                world.kickTarget = kick_;
                if (s >= 5500 && s < 8000) world.focusSpot = RoamSignTarget{25, 1400};
                if (s >= 8500 && s < 10000) world.visitExit = RoamEdge::right;
                if (s >= 10200) world.greetSpot = RoamSignTarget{0, 600};
                if (s >= 10500 && s < 13000) {
                    const double tp = static_cast<double>(s - 10500) * static_cast<double>(dt);
                    RoamPlaymate mate;
                    mate.pos = Pt{static_cast<float>(700 + 350 * std::sin(0.5 * tp)), 60};
                    mate.surfaceID = 0;
                    mate.speed = static_cast<float>(175 * std::cos(0.5 * tp));
                    mate.homeAfter = true;
                    mate.hunting = static_cast<int>(tp) % 6 < 2;
                    world.playmate = mate;
                }
                if (s >= 13500 && s < 13700) world.holdStill = true;
                if (s >= 14000) world.needsAttention = true;
                if (s >= 14800) world.wanderAllowed = false;
                break;
            default: {
                // 设置里的演示按钮：在家待够一秒就按下一个
                const int demos = 7;
                if (director_.isHome) {
                    homeStreak_ += 1;
                } else {
                    homeStreak_ = 0;
                }
                if (homeStreak_ >= 64 && demoIndex_ < demos) {
                    switch (demoIndex_) {
                        case 0: director_.napNow(); break;
                        case 1: director_.knockNow(); break;
                        case 2: director_.peekNow(RoamEdge::left); break;
                        case 3: director_.peekNow(RoamEdge::bottom); break;
                        case 4: director_.hopNow(); break;
                        case 5: director_.peekNow(RoamEdge::right); break;
                        default: director_.goOutNow(); break;
                    }
                    demoIndex_ += 1;
                    homeStreak_ = 0;
                }
                world.keyIdle = 10;
                break;
            }
        }

        const std::vector<RoamEvent> events = director_.update(dt, world);
        for (const auto& e : events) {
            switch (e.kind) {
                case RoamEvent::Kind::releasedTrinket:
                    trinkets_.release(TrinketFromRaw(e.trinketKind).value_or(Trinket::pen), e.at, e.vx,
                                      e.vx * 0.05f + 3);
                    break;
                case RoamEvent::Kind::landed:
                    snow_.puff(director_.pos, director_.surfaceID);
                    break;
                case RoamEvent::Kind::kickedFile:
                    kick_ = std::nullopt;
                    kickDone_ = true;
                    break;
                case RoamEvent::Kind::kickTargetUnreachable:
                    if (kick_) kick_->surfaceID = 0;
                    break;
                default:
                    break;
            }
        }
        trinkets_.update(dt, world.surfaces(), ClosedRangeF{world.floor.minX, world.floor.maxX});
        std::unordered_map<int, Rect> frames;
        for (const auto& w : wins) frames[w.no] = w.frame;
        snow_.update(dt, true, Snowpack::previewGrowTime, Snowpack::previewMeltTime, world.windowTops, frames,
                     world.floor.y);
        const RoamPose pose = director_.pose();
        Snowpack::Walker walker;
        walker.pos = director_.pos;
        walker.surfaceID = director_.surfaceID;
        walker.moving = pose == RoamPose::walk || pose == RoamPose::run || pose == RoamPose::stalk;
        walker.running = pose == RoamPose::run;
        if (walker.moving) walkPhase_ += pose == RoamPose::run ? 0.375 : 0.1875;
        walker.gaitPhase = static_cast<float>(walkPhase_);
        walker.facing = director_.facing;
        snow_.track(walker, scale);
        if (pose != lastPose_) {
            if (pose == RoamPose::pawShake) snow_.shakeOff(Snowpack::Shake::paw, director_.pos, director_.facing, scale);
            if (pose == RoamPose::bodyShake) snow_.shakeOff(Snowpack::Shake::body, director_.pos, director_.facing, scale);
        }
        lastPose_ = pose;

        if (!events.empty() || s % 16 == 0) {
            std::string line = std::to_string(scenario_) + " " + std::to_string(s) + " " + poseName(pose) + " " +
                               actName(director_.activity) + " " + f(director_.pos.x) + " " + f(director_.pos.y);
            line += " " + f(director_.facing) + " " +
                    (director_.surfaceID ? std::to_string(*director_.surfaceID) : std::string("-")) + " " +
                    (director_.isHome ? "1" : "0");
            line += std::string(" ") + (director_.returning ? "1" : "0") + " " + std::to_string(director_.budget) + " " +
                    f(director_.runBlend) + " " + f(director_.moveBlend);
            const std::optional<int> carried = director_.carriedTrinket();
            line += " " + f(director_.turnScale) + " " + (carried ? std::to_string(*carried) : std::string("-"));
            line += " |";
            for (size_t i = 0; i < events.size(); ++i) line += (i == 0 ? " " : " ") + evName(events[i]);
            if (events.empty()) line += " ";
            line += " | " + std::to_string(trinkets_.items.size());
            if (!trinkets_.items.empty()) {
                const auto& first = trinkets_.items.front();
                line += " " + f(first.pos.x) + " " + f(first.pos.y) + " " + (first.resting ? "1" : "0");
            }
            line += " | " + std::to_string(snow_.prints.size()) + " " + std::to_string(snow_.clumps.size()) + " " +
                    f(snow_.pawSnow) + " " + std::to_string(snow_.revision);
            std::printf("%s\n", line.c_str());
        }
    }
};

}  // namespace

int main() {
    for (int scenario = 1; scenario <= 5; ++scenario) {
        Driver driver(scenario);
        driver.run();
    }
    return 0;
}
