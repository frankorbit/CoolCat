#pragma once
// 从 Sources/CatRoam.swift 翻译：满屏漫游的世界（可落脚的面、窗框侧边、举牌 / 踢文件 / 一起玩的目标）和
// RoamDirector（什么时候出门、走到哪、跳到哪、什么时候回家）。纯逻辑，坐标都是屏幕坐标（y 向上），位置是脚底中点。
// 和 Swift 的差别（C++ 语法所限，行为不变）：
// - RoamEdge 挪到 RoamWorld 前面声明（RoamWorld 要用它）；RoamDirector 的嵌套类型（Stalk、Pounce、Climb、Hop）
//   挪到 Activity 前面声明（Activity 要存它们）
// - 有关联值的枚举（Activity、RoamEvent）→ struct + kind 枚举 + 各字段，同名静态函数构造；
//   Activity 里没标签的关联值字段叫 xxxState（peekState、napState……），RoamEvent.releasedTrinket 的 kind 叫 trinketKind
//   （kind 已经是区分 case 的字段）
// - 具名元组返回值 → 小 struct（ClipEdge、KickPose、PlacedTrinket、CursorInterest、KickSide）
// - Swift 里同一个表达式 / 参数列表里调两次 random() 是从左到右求值；C++ 求值顺序不定，这种地方拆成先后两条语句
#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>
#include <unordered_set>
#include <utility>
#include <vector>
#include "Geometry.hpp"
#include "Platform.hpp"

namespace coolcat {

/// Swift 的 ClosedRange<CGFloat>
struct ClosedRangeF {
    float lowerBound = 0;
    float upperBound = 0;
};

namespace roamdetail {
inline bool samePt(Pt a, Pt b) { return a.x == b.x && a.y == b.y; }
}  // namespace roamdetail

// MARK: - World

/// 小猫漫游时能落脚的水平面：屏幕底部，或某个窗口的上沿（屏幕坐标，y 向上）
struct RoamSurface {
    /// 0 = 屏幕底部；其他 = 窗口号
    int id = 0;
    float minX = 0;
    float maxX = 0;
    float y = 0;

    float width() const { return maxX - minX; }

    bool contains(float x, float margin = 0) const { return x >= minX + margin && x <= maxX - margin; }

    friend bool operator==(const RoamSurface& a, const RoamSurface& b) {
        return a.id == b.id && a.minX == b.minX && a.maxX == b.maxX && a.y == b.y;
    }
    friend bool operator!=(const RoamSurface& a, const RoamSurface& b) { return !(a == b); }
};

/// 能爬的窗框侧边：窗口顶太高跳不上去时，顺着侧边爬上去（屏幕坐标，y 向上）
struct RoamWall {
    /// 侧边所在的 x
    float x = 0;
    /// 窗口在侧边的右边（这是窗口的左框）；false = 窗口在左边（右框）
    bool windowOnRight = false;
    /// 侧边露在外面的那段：从 minY 爬到 top（窗口上沿）
    float minY = 0;
    float top = 0;
    /// 爬到顶后站上去的那段窗口上沿
    int surfaceID = 0;

    friend bool operator==(const RoamWall& a, const RoamWall& b) {
        return a.x == b.x && a.windowOnRight == b.windowOnRight && a.minY == b.minY && a.top == b.top &&
               a.surfaceID == b.surfaceID;
    }
    friend bool operator!=(const RoamWall& a, const RoamWall& b) { return !(a == b); }
};

/// 举牌提醒的目的地：agent 等你批准时，小猫跑到你正在看的窗口顶上（或它正下方的屏幕底边）坐着举牌
struct RoamSignTarget {
    /// 坐在哪个面上：窗口上沿的 id，或者 0 = 屏幕底部
    int surfaceID = 0;
    /// 坐在哪儿（屏幕 x）
    float x = 0;

    /// 你正在看的那扇窗口上方：挑它离中间最近的那段上沿（上沿的 id = 窗口号 × 8 + 段号 + 1），离两端留点地方；
    /// 窗口顶站不上去（贴着屏幕顶、被挡住）就在它正下方的屏幕底边
    static RoamSignTarget over(int windowID, const Rect& rect, const std::vector<RoamSurface>& surfaces,
                               ClosedRangeF floorX, float scale) {
        const float margin = 40 * scale;
        std::vector<RoamSurface> segments;
        for (const auto& s : surfaces) {
            if (s.id > 0 && (s.id - 1) / 8 == windowID) segments.push_back(s);
        }
        const auto offCenter = [&](const RoamSurface& seg) { return std::fabs((seg.minX + seg.maxX) / 2 - rect.midX()); };
        if (!segments.empty()) {
            const RoamSurface& seg = *std::min_element(
                segments.begin(), segments.end(),
                [&](const RoamSurface& a, const RoamSurface& b) { return offCenter(a) < offCenter(b); });
            return RoamSignTarget{seg.id, std::min(std::max(rect.midX(), seg.minX + margin), seg.maxX - margin)};
        }
        const float floorSpot = std::min(std::max(rect.midX(), floorX.lowerBound + margin), floorX.upperBound - margin);
        return RoamSignTarget{0, floorSpot};
    }

    friend bool operator==(const RoamSignTarget& a, const RoamSignTarget& b) {
        return a.surfaceID == b.surfaceID && a.x == b.x;
    }
    friend bool operator!=(const RoamSignTarget& a, const RoamSignTarget& b) { return !(a == b); }
};

/// 要踢飞的文件：躺在哪个面上、在哪儿。小猫跑过去站在它旁边，一脚踢飞
struct RoamKickTarget {
    /// 文件躺在（或者正往下掉、马上要落在）哪个面上：窗口上沿的 id，或者 0 = 屏幕底部
    int surfaceID = 0;
    /// 文件底边中点的 x（屏幕坐标）
    float x = 0;
    /// 文件图标的半宽（屏幕点）：小猫站在离它这么远再加一条腿长的地方
    float halfWidth = 0;
    /// 已经落稳了：小猫到了就能踢；还在掉的时候先跑过去等着
    bool ready = false;

    friend bool operator==(const RoamKickTarget& a, const RoamKickTarget& b) {
        return a.surfaceID == b.surfaceID && a.x == b.x && a.halfWidth == b.halfWidth && a.ready == b.ready;
    }
    friend bool operator!=(const RoamKickTarget& a, const RoamKickTarget& b) { return !(a == b); }
};

/// 一起玩的另一只猫（串门来的客人，或者主人家的猫）：它现在在哪、跑多快
struct RoamPlaymate {
    /// 它的脚底中点（屏幕坐标）
    Pt pos;
    /// 它站在哪个面上；在半空（跳、扑）时 nil
    std::optional<int> surfaceID;
    /// 它的水平速度（屏幕点/秒）：跑得快就去追
    float speed = 0;
    /// 玩完了回座位（自家猫）；false = 接着自己溜达（客人猫）
    bool homeAfter = false;
    /// 对方正在盯梢 / 扑击：本猫优先跑开或原地看，避免双向互扑叠在一起
    bool hunting = false;

    friend bool operator==(const RoamPlaymate& a, const RoamPlaymate& b) {
        return roamdetail::samePt(a.pos, b.pos) && a.surfaceID == b.surfaceID && a.speed == b.speed &&
               a.homeAfter == b.homeAfter && a.hunting == b.hunting;
    }
    friend bool operator!=(const RoamPlaymate& a, const RoamPlaymate& b) { return !(a == b); }
};

/// 屏幕的哪条边（Swift 里声明在 RoamPose 后面；C++ 里 RoamWorld 要用，挪到前面）
enum class RoamEdge {
    left,
    right,
    bottom,
};

/// 每帧喂给漫游逻辑的外部状态（全部由调用方采集，逻辑本身不碰窗口系统）
struct RoamWorld {
    /// 屏幕底部（Dock 上方）
    RoamSurface floor;
    /// 可站的窗口上沿（已去掉被遮挡、太窄、贴着屏幕顶站不下的）
    std::vector<RoamSurface> windowTops;
    /// 座位上小猫脚底的位置
    Pt seat;
    /// 键盘所在的主窗口：下地时避开它
    Rect homeRect;
    /// 距离上次按键的秒数
    double keyIdle = 0;
    /// 刚按过键：立刻回家
    bool userActive = false;
    /// 必须待在座位上：开会、吃东西、被摸、在跳舞……（手动出发也不出门，在外面立刻回来）
    bool mustStayHome = false;
    /// 可以自己出门：设置里开着、没有 agent 在等你
    bool wanderAllowed = true;
    /// agent 在等你（批准 / 回复）：刚出现的那一刻，在外面的小猫跑回来提醒你
    bool needsAttention = false;
    /// 屏幕点 / 画布点：所有速度、距离都跟着小猫尺寸缩放
    float scale = 1;
    /// 可用区域顶部（菜单栏下沿）：侧边偷看时别探到菜单栏里
    float screenTop = 10'000;
    /// 光标（屏幕坐标）；nil = 不在这块屏上，或者设置里关了「光标逗猫」
    std::optional<Pt> cursor;
    /// 光标速度（屏幕点/秒）
    float cursorSpeed = 0;
    /// 能爬的窗框侧边
    std::vector<RoamWall> walls;
    /// 举牌提醒：有值时小猫放下手头的事，跑过去坐下举牌，直到它变回 nil
    std::optional<RoamSignTarget> signTarget;
    /// 番茄钟陪你专注：有值时小猫去那儿蜷成一团睡，到点（变回 nil）才醒。
    /// 陪着的时候你打字很正常，不因此回家；只有开会（mustStayHome）叫得回去
    std::optional<RoamSignTarget> focusSpot;
    /// 积雪够厚的窗口上沿（在上面走久了会抖爪子，下来时甩身子）
    std::unordered_set<int> snowySurfaces;
    /// 设置里允许把东西推下桌
    bool knockAllowed = false;
    /// 你让小猫踢飞的文件：有值时小猫放下手头的事跑过去踢，打字、开会都拦不住（是你刚叫它去的）
    std::optional<RoamKickTarget> kickTarget;
    /// 去同事家串门：有值时小猫走到这条屏幕边走出去，在屏幕外待着（这时候它在同事屏幕上）；变回 nil 就从这条边走回来。
    /// 什么时候叫它回来由调用方决定（开会、agent 等你、要踢文件……），这期间你打字不算叫它回来
    std::optional<RoamEdge> visitExit;
    /// 客人猫（串门来的）进门先去打个招呼的地方：跑过去坐一会儿，只去一次
    std::optional<RoamSignTarget> greetSpot;
    /// 一起玩：有值时小猫放下手头的事（坐在键盘前也跳下来）跑去找它，盯着扭屁股扑它、凑过去碰鼻子、故意从它身边跑过去让它追；
    /// 变回 nil 就不玩了（自家猫回座位）。什么时候玩、玩多久由调用方决定，这期间打字不算叫它回来
    std::optional<RoamPlaymate> playmate;
    /// 任务（举牌 / 陪番茄钟 / 踢文件）结束或步数用完后是否回座位（自家猫 true；客人猫 false，免得走回屏幕外提前回家）
    bool returnAfterTask = true;
    /// 停在原地坐好（吃小鱼干、被摸头时），不打断空中/爬窗动作
    bool holdStill = false;

    std::vector<RoamSurface> surfaces() const {
        std::vector<RoamSurface> out;
        out.reserve(windowTops.size() + 1);
        out.push_back(floor);
        out.insert(out.end(), windowTops.begin(), windowTops.end());
        return out;
    }

    std::optional<RoamSurface> surface(int id) const {
        if (floor.id == id) return floor;
        for (const auto& s : windowTops) {
            if (s.id == id) return s;
        }
        return std::nullopt;
    }
};

// MARK: - Director

enum class RoamPose {
    stand,
    walk,
    run,
    crouch,
    air,
    land,
    sit,
    /// 扒着屏幕边偷看：只露脑袋和两只爪子
    peek,
    /// 压低身子慢慢挪近（盯上光标了）
    stalk,
    /// 蹲着扭屁股蓄力，马上要扑
    wiggle,
    /// 顺着窗框侧边往上爬
    climb,
    /// 坐着举牌（agent 等你批准）
    sign,
    /// 蜷成一团睡觉（趴下 → 蜷起来 → 醒来伸展）
    curl,
    /// 在雪里走久了：站住抬起一只前爪甩一甩
    pawShake,
    /// 从积雪的窗口下来：从头到尾巴甩一甩全身的雪
    bodyShake,
    /// 站着伸出前爪往前拨（把东西拨下桌）
    knockTap,
    /// 瞄准 → 往后蓄力 → 一脚踢出去（把文件踢飞）
    kick,
};

/// Swift 里有关联值的 enum RoamEvent
struct RoamEvent {
    enum class Kind {
        /// 跳下座位，开始溜达
        leftSeat,
        /// 跳回座位
        arrivedHome,
        /// 落地（跳下来或从窗口上掉下来）
        landed,
        /// 漫游时扑到了光标
        caughtCursor,
        /// 扑空
        missedCursor,
        /// 叼着 / 放着的小东西离开了小猫：推下去了，或者半路放弃丢下了（调用方接手让它往下掉）
        releasedTrinket,
        /// 一脚踢中了文件：往 dir 那边（+1 = 右）、仰角 angle（弧度，0 = 水平）踢出去
        kickedFile,
        /// 文件落在了上不去的窗口顶上：让它掉到屏幕底边再踢
        kickTargetUnreachable,
        /// 串门：走出屏幕边了（现在在同事那边）
        wentVisiting,
        /// 串门回来：从屏幕边走回来了
        backFromVisit,
        /// 客人猫跑到主人家的猫旁边打了个招呼
        greeted,
    };
    Kind kind = Kind::landed;
    /// releasedTrinket(kind:at:vx:)
    int trinketKind = 0;
    Pt at;
    float vx = 0;
    /// kickedFile(angle:dir:)
    float angle = 0;
    float dir = 0;

    static RoamEvent leftSeat() { return make(Kind::leftSeat); }
    static RoamEvent arrivedHome() { return make(Kind::arrivedHome); }
    static RoamEvent landed() { return make(Kind::landed); }
    static RoamEvent caughtCursor() { return make(Kind::caughtCursor); }
    static RoamEvent missedCursor() { return make(Kind::missedCursor); }
    static RoamEvent releasedTrinket(int kind, Pt at, float vx) {
        RoamEvent e = make(Kind::releasedTrinket);
        e.trinketKind = kind;
        e.at = at;
        e.vx = vx;
        return e;
    }
    static RoamEvent kickedFile(float angle, float dir) {
        RoamEvent e = make(Kind::kickedFile);
        e.angle = angle;
        e.dir = dir;
        return e;
    }
    static RoamEvent kickTargetUnreachable() { return make(Kind::kickTargetUnreachable); }
    static RoamEvent wentVisiting() { return make(Kind::wentVisiting); }
    static RoamEvent backFromVisit() { return make(Kind::backFromVisit); }
    static RoamEvent greeted() { return make(Kind::greeted); }

    friend bool operator==(const RoamEvent& a, const RoamEvent& b) {
        if (a.kind != b.kind) return false;
        switch (a.kind) {
            case Kind::releasedTrinket:
                return a.trinketKind == b.trinketKind && roamdetail::samePt(a.at, b.at) && a.vx == b.vx;
            case Kind::kickedFile: return a.angle == b.angle && a.dir == b.dir;
            default: return true;
        }
    }
    friend bool operator!=(const RoamEvent& a, const RoamEvent& b) { return !(a == b); }

private:
    static RoamEvent make(Kind kind) {
        RoamEvent e;
        e.kind = kind;
        return e;
    }
};

/// 满屏漫游的纯逻辑：什么时候出门、走到哪、跳到哪、什么时候回家。坐标都是屏幕坐标（y 向上），位置是脚底中点。
struct RoamDirector {
    bool allowsTricks=false;
    float artMagnification=1;
    int nextTrick=0;
    static constexpr float trickDurations[5]={1.72f,2.05f,1.78f,1.85f,3.86f};
    struct Jump {
        Pt from;
        Pt to;
        float t = 0;
        float duration = 0;
        /// 弧线比两端中较高的一端再高多少
        float apex = 0;
        /// 落在哪个面上；nil = 跳回座位
        std::optional<int> surface;
        /// 跳过去抓住窗框侧边（落地后接着往上爬）
        bool toWall = false;

        Jump() = default;
        Jump(Pt from, Pt to, float duration, float apex, std::optional<int> surface)
            : from(from), to(to), duration(duration), apex(apex), surface(surface) {}

        /// 抛物线：两端连线再往上鼓一个弧，弧高 = apex + 高度差的一半（往上跳时能越过高的那一端）
        Pt point(float t) const {
            const float arc = apex + std::fabs(to.y - from.y) * 0.5f;
            return Pt{from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t + arc * 4 * t * (1 - t)};
        }

        friend bool operator==(const Jump& a, const Jump& b) {
            return roamdetail::samePt(a.from, b.from) && roamdetail::samePt(a.to, b.to) && a.t == b.t &&
                   a.duration == b.duration && a.apex == b.apex && a.surface == b.surface && a.toWall == b.toWall;
        }
        friend bool operator!=(const Jump& a, const Jump& b) { return !(a == b); }
    };

    /// 偷看：（底边）先蹲下沉到屏幕外 → 慢慢探出脑袋 → 东张西望 → 缩回去
    struct Peek {
        static constexpr float sinkTime = 0.45f;
        static constexpr float revealTime = 0.7f;
        static constexpr float hideTime = 0.45f;
        RoamEdge edge = RoamEdge::bottom;
        float t = 0;
        float hold = 0;

        Peek() = default;
        Peek(RoamEdge edge, float hold) : edge(edge), hold(hold) {}

        /// 底边偷看要先沉下去，侧边是直接从屏幕外探进来
        float start() const { return edge == RoamEdge::bottom ? sinkTime : 0; }
        float total() const { return start() + revealTime + hold + hideTime; }

        /// 0...1 脑袋露出来多少（缓入缓出）
        float reveal() const {
            const float local = t - start();
            if (local <= 0) return 0;
            if (local < revealTime) return ease(local / revealTime);
            const float hideStart = revealTime + hold;
            if (local < hideStart) return 1;
            return 1 - ease(std::min(1.0f, (local - hideStart) / hideTime));
        }

        /// 底边偷看开始时整只猫往下沉的程度 0...1
        float sink() const { return edge == RoamEdge::bottom ? std::min(1.0f, t / sinkTime) : 0; }

        friend bool operator==(const Peek& a, const Peek& b) {
            return a.edge == b.edge && a.t == b.t && a.hold == b.hold;
        }
        friend bool operator!=(const Peek& a, const Peek& b) { return !(a == b); }

    private:
        float ease(float x) const { return x * x * (3 - 2 * x); }
    };

    /// 打盹：趴下慢慢蜷成一团 → 睡一会儿 → 舒展开醒来
    struct Nap {
        static constexpr float settleTime = 1.8f;
        static constexpr float wakeTime = 1.2f;
        float t = 0;
        /// 睡多久
        float hold = 0;
        /// 被吵醒时动作加快
        float speed = 1;

        Nap() = default;
        explicit Nap(float hold) : hold(hold) {}

        float total() const { return settleTime + hold + wakeTime; }

        /// 0 = 刚趴下，1 = 完全蜷成一团
        float curl() const {
            if (t < settleTime) return ease(t / settleTime);
            if (t < wakeAt()) return 1;
            return 1 - ease(std::min(1.0f, (t - wakeAt()) / wakeTime));
        }

        /// 睡着了：闭眼、冒 Zzz
        bool asleep() const { return t > settleTime * 0.6f && t < wakeAt() + 0.15f; }

        /// 马上醒：还在趴下就原路舒展回去，睡着的直接进入醒来阶段（curl 连续不跳变）
        void wakeNow(bool startled) {
            const float c = curl();
            if (t < wakeAt()) {
                hold = std::max(0.0f, std::min(hold, t - settleTime));
                t = wakeAt() + wakeTime * (1 - c);
            }
            if (startled) speed = 2.2f;
        }

        friend bool operator==(const Nap& a, const Nap& b) {
            return a.t == b.t && a.hold == b.hold && a.speed == b.speed;
        }
        friend bool operator!=(const Nap& a, const Nap& b) { return !(a == b); }

    private:
        float wakeAt() const { return settleTime + hold; }
        float ease(float x) const { return x * x * (3 - 2 * x); }
    };

    /// 把东西推下桌：去哪扇窗口、往哪边推（+1 = 从右边推下去）
    struct KnockGoal {
        int surfaceID = 0;
        float dir = 0;

        friend bool operator==(const KnockGoal& a, const KnockGoal& b) {
            return a.surfaceID == b.surfaceID && a.dir == b.dir;
        }
        friend bool operator!=(const KnockGoal& a, const KnockGoal& b) { return !(a == b); }
    };

    /// 推东西的几个阶段：放下 → 盯着看 → 一下下拨 →（掉下去了）探头看它掉
    enum class KnockPhase {
        setDown,
        stare,
        tap,
        watch,
    };

    struct Knock {
        KnockPhase phase = KnockPhase::setDown;
        float t = 0;
        /// 盯着看多久
        float hold = 0;
        /// 这一下已经碰到东西了
        bool hit = false;
        /// 碰完之后往前挪的距离（跟上被拨远的东西）
        float scoot = 0;

        Knock() = default;
        explicit Knock(KnockPhase phase, float hold = 0) : phase(phase), hold(hold) {}

        friend bool operator==(const Knock& a, const Knock& b) {
            return a.phase == b.phase && a.t == b.t && a.hold == b.hold && a.hit == b.hit && a.scoot == b.scoot;
        }
        friend bool operator!=(const Knock& a, const Knock& b) { return !(a == b); }
    };

    /// 叼着的（surfaceID == nil）或者放在窗口顶上的小东西
    struct CarriedTrinket {
        int kind = 0;
        std::optional<int> surfaceID;
        /// 放在面上时：离这段上沿左端多远（窗口挪动时跟着走）
        float dx = 0;
        /// 现在在哪（放着时是它底边中点）
        Pt at;

        friend bool operator==(const CarriedTrinket& a, const CarriedTrinket& b) {
            return a.kind == b.kind && a.surfaceID == b.surfaceID && a.dx == b.dx && roamdetail::samePt(a.at, b.at);
        }
        friend bool operator!=(const CarriedTrinket& a, const CarriedTrinket& b) { return !(a == b); }
    };

    /// 东西放在嘴前方多远（画布单位，乘体型缩放）：前爪伸出去正好够到
    static constexpr float trinketReach = 58;
    /// 一下拨多远
    static constexpr ClosedRangeF tapPush{9, 13};
    /// 一下拨爪的时长、爪子碰到东西的时刻
    static constexpr float tapDuration = 0.55f;
    static constexpr float tapContact = 0.24f;
    /// 一趟里顺手推东西的概率（叼着出门）
    static constexpr double knockChance = 0.15;

    /// 抖雪：抬爪甩一甩（短），或者全身从头甩到尾（长一点）
    struct Shake {
        bool paw = false;
        float t = 0;
        float duration = 0;

        Shake() = default;
        Shake(bool paw, float duration) : paw(paw), duration(duration) {}

        friend bool operator==(const Shake& a, const Shake& b) {
            return a.paw == b.paw && a.t == b.t && a.duration == b.duration;
        }
        friend bool operator!=(const Shake& a, const Shake& b) { return !(a == b); }
    };

    /// 一脚踢飞文件：先瞄一眼 → 往后蓄力 → 踢出去（碰到文件的那一刻把它踢飞）→ 腿停在半空 → 收回来
    struct Kick {
        static constexpr float aimEnd = 0.35f;
        static constexpr float windupEnd = 0.7f;
        static constexpr float strikeEnd = 0.8f;
        /// 爪子碰到文件的时刻
        static constexpr float contact = 0.76f;
        static constexpr float holdEnd = 1.15f;
        static constexpr float total = 1.5f;
        /// 踢出去的仰角（弧度）：随机，腿踢多高文件就往多高飞
        static constexpr ClosedRangeF angles{0.21f, 1.19f};
        float t = 0;
        float angle = 0;
        bool launched = false;

        Kick() = default;
        explicit Kick(float angle) : angle(angle) {}

        friend bool operator==(const Kick& a, const Kick& b) {
            return a.t == b.t && a.angle == b.angle && a.launched == b.launched;
        }
        friend bool operator!=(const Kick& a, const Kick& b) { return !(a == b); }
    };

    /// 踢的时候脚底离文件近边多远（画布单位，乘体型缩放）：前腿往前一甩正好踢到
    static constexpr float kickReach = 40;

    /// 在积雪的窗口顶上走了这么久就停下来抖抖爪子
    static constexpr float snowWalkBeforePawShake = 1.6f;
    /// 这一趟在雪里待了这么久，下到没雪的地方时甩一甩全身
    static constexpr float snowBeforeBodyShake = 2.5f;

    // Swift 里 Stalk / Pounce 声明在「Cursor Play」、Climb 在「Climbing」、Hop 在「Hopping」；Activity 要存它们，挪到这里

    /// 漫游时的光标逗猫（键盘前那套的漫游版）：慢慢晃 → 盯上 → 潜伏挪近 → 扭屁股 → 扑；甩得快就冲刺追
    struct Stalk {
        enum class Phase {
            /// 停下来盯着看
            notice,
            /// 压低身子慢慢挪近
            creep,
            /// 蹲着扭屁股蓄力
            wiggle,
            /// 光标甩远了：飞奔去追
            dash,
        };
        Phase phase = Phase::notice;
        float t = 0;
        /// 扭够这么久才扑（真猫扑之前会扭上一阵子）
        float wiggleNeeded = 0;

        Stalk() = default;
        Stalk(Phase phase, float wiggleNeeded) : phase(phase), wiggleNeeded(wiggleNeeded) {}

        friend bool operator==(const Stalk& a, const Stalk& b) {
            return a.phase == b.phase && a.t == b.t && a.wiggleNeeded == b.wiggleNeeded;
        }
        friend bool operator!=(const Stalk& a, const Stalk& b) { return !(a == b); }
    };

    struct Pounce {
        Jump jump;
        bool caught = false;

        friend bool operator==(const Pounce& a, const Pounce& b) { return a.jump == b.jump && a.caught == b.caught; }
        friend bool operator!=(const Pounce& a, const Pounce& b) { return !(a == b); }
    };

    /// 顺着窗框侧边往上爬
    struct Climb {
        RoamWall wall;
        /// 现在爬到的高度（脚的位置）
        float y = 0;

        friend bool operator==(const Climb& a, const Climb& b) { return a.wall == b.wall && a.y == b.y; }
        friend bool operator!=(const Climb& a, const Climb& b) { return !(a == b); }
    };

    /// 从一张桌子跳到另一张：在哪起跳、落在哪
    struct Hop {
        float launchX = 0;
        float landX = 0;

        friend bool operator==(const Hop& a, const Hop& b) { return a.launchX == b.launchX && a.landX == b.landX; }
        friend bool operator!=(const Hop& a, const Hop& b) { return !(a == b); }
    };

    /// Swift 里有关联值的 enum Activity
    struct Activity {
        enum class Kind {
            walk,
            peek,
            nap,
            crouch,
            jump,
            /// 盯上光标：发现 → 潜伏 → 扭屁股；光标一甩就冲刺追
            stalk,
            /// 朝光标扑过去；飞行途中前爪碰到光标就算抓到
            pounce,
            /// 顺着窗框侧边往上爬，到顶翻上窗口
            climb,
            /// 坐着举牌，直到 signTarget 没了
            sign,
            /// 抖掉爪子上 / 身上的雪
            shake,
            /// 把叼来的东西放在窗口边上，一下下拨下去
            knock,
            /// 把你让它踢的文件一脚踢飞
            kick,
            /// 串门去了：人在屏幕外（同事那边），这边什么都不画
            away,
            land,
            sit,
            fall,
            /// 被机械飞爪拎着：位置由飞爪每帧定，漫游逻辑都停下
            carried,
        };
        Kind kind = Kind::sit;
        /// walk(toX:run:)
        float toX = 0;
        bool run = false;
        Peek peekState;
        Nap napState;
        /// crouch(t:duration:then:) / land(t:duration:skidding:)
        float t = 0;
        float duration = 0;
        Jump then;
        bool skidding = false;
        Jump jumpState;
        Stalk stalkState;
        Pounce pounceState;
        Climb climbState;
        Shake shakeState;
        Knock knockState;
        Kick kickState;
        /// sit(remaining:)
        float remaining = 0;
        // An interruptible, planted pause. Existing return, grab and travel rules still apply.
        int trick=-1;
        /// fall(vy:)
        float vy = 0;

        static Activity walk(float toX, bool run) {
            Activity a = make(Kind::walk);
            a.toX = toX;
            a.run = run;
            return a;
        }
        static Activity peek(const Peek& p) {
            Activity a = make(Kind::peek);
            a.peekState = p;
            return a;
        }
        static Activity nap(const Nap& n) {
            Activity a = make(Kind::nap);
            a.napState = n;
            return a;
        }
        static Activity crouch(float t, float duration, const Jump& then) {
            Activity a = make(Kind::crouch);
            a.t = t;
            a.duration = duration;
            a.then = then;
            return a;
        }
        static Activity jump(const Jump& j) {
            Activity a = make(Kind::jump);
            a.jumpState = j;
            return a;
        }
        static Activity stalk(const Stalk& s) {
            Activity a = make(Kind::stalk);
            a.stalkState = s;
            return a;
        }
        static Activity pounce(const Pounce& p) {
            Activity a = make(Kind::pounce);
            a.pounceState = p;
            return a;
        }
        static Activity climb(const Climb& c) {
            Activity a = make(Kind::climb);
            a.climbState = c;
            return a;
        }
        static Activity sign() { return make(Kind::sign); }
        static Activity shake(const Shake& s) {
            Activity a = make(Kind::shake);
            a.shakeState = s;
            return a;
        }
        static Activity knock(const Knock& k) {
            Activity a = make(Kind::knock);
            a.knockState = k;
            return a;
        }
        static Activity kick(const Kick& k) {
            Activity a = make(Kind::kick);
            a.kickState = k;
            return a;
        }
        static Activity away() { return make(Kind::away); }
        static Activity land(float t, float duration, bool skidding = false) {
            Activity a = make(Kind::land);
            a.t = t;
            a.duration = duration;
            a.skidding = skidding;
            return a;
        }
        static Activity sit(float remaining) {
            Activity a = make(Kind::sit);
            a.remaining = remaining;
            return a;
        }
        static Activity fall(float vy) {
            Activity a = make(Kind::fall);
            a.vy = vy;
            return a;
        }
        static Activity carried() { return make(Kind::carried); }

        friend bool operator==(const Activity& a, const Activity& b) {
            if (a.kind != b.kind) return false;
            switch (a.kind) {
                case Kind::walk: return a.toX == b.toX && a.run == b.run;
                case Kind::peek: return a.peekState == b.peekState;
                case Kind::nap: return a.napState == b.napState;
                case Kind::crouch: return a.t == b.t && a.duration == b.duration && a.then == b.then;
                case Kind::jump: return a.jumpState == b.jumpState;
                case Kind::stalk: return a.stalkState == b.stalkState;
                case Kind::pounce: return a.pounceState == b.pounceState;
                case Kind::climb: return a.climbState == b.climbState;
                case Kind::sign: return true;
                case Kind::shake: return a.shakeState == b.shakeState;
                case Kind::knock: return a.knockState == b.knockState;
                case Kind::kick: return a.kickState == b.kickState;
                case Kind::away: return true;
                case Kind::land: return a.t == b.t && a.duration == b.duration && a.skidding == b.skidding;
                case Kind::sit: return a.remaining == b.remaining && a.trick==b.trick;
                case Kind::fall: return a.vy == b.vy;
                case Kind::carried: return true;
            }
            return false;
        }
        friend bool operator!=(const Activity& a, const Activity& b) { return !(a == b); }

    private:
        static Activity make(Kind kind) {
            Activity a;
            a.kind = kind;
            return a;
        }
    };

    /// Swift 是 private(set)：外部只读
    bool isHome = true;
    Pt pos;
    /// 1 = 朝右，-1 = 朝左
    float facing = 1;
    // 一直累加不清零：用 double（Swift 的 CGFloat 本来就是双精度），float 走上几个小时腿会抖
    double gaitPhase = 0;
    std::optional<int> surfaceID;
    std::optional<Activity> activity;

private:
    /// 平滑水平速度（未缩放画布单位/秒）
    float currentSpeed = 0;

public:
    /// 0...1 平滑跑步强度、移动强度、转身缩放（Swift 是 private(set)：外部只读）
    float runBlend = 0;
    float moveBlend = 0;
    float turnScale = 1;

private:
    /// 这次在积雪上连着走了多久（抖完爪子清零）
    float snowWalk = 0;
    /// 这一趟在雪里一共走了多久（甩完身子清零）
    float snowTrip = 0;

public:
    /// Swift 是 private(set)：外部只读
    bool returning = false;
    /// 这趟回家是急着跑回去的（你在打字、要开会……）；慢悠悠往回走时一有急事就改成飞奔
    bool returningUrgently = false;
    /// 这趟还能再玩几件事
    int budget = 0;

private:
    float tripTime = 0;
    float cooldown = 25;
    float checkTimer = 0;
    bool forced = false;
    /// 这一趟是手动「出发」的：agent 本来就在等你时也不因此赶回家
    bool tripForced = false;
    bool lastNeedsAttention = false;
    std::function<double()> random;

public:
    /// 漫游最长时间，到点自己回家
    static constexpr float maxTrip = 120;
    /// 闲置多久之后才自己出门（秒）
    static constexpr double idleBeforeWander = 30;
    /// 闲置这么久（人大概离开了）就不再出门，安心在座位上睡觉
    static constexpr double napAfter = 600;
    /// 在地上溜达时突然狂奔的概率
    static constexpr double zoomiesChance = 0.25;
    static constexpr float walkSpeed = 76;
    static constexpr float runSpeed = 240;
    static constexpr float gravity = 1800;
    /// 一跳最远能跳多远、多高（画布点，乘 scale）
    static constexpr float maxJumpDX = 420;
    static constexpr float maxJumpUp = 330;

    explicit RoamDirector(std::function<double()> random = [] { return randomDouble(0, 1); })
        : random(std::move(random)) {}

    RoamPose pose() const {
        if (!activity) return RoamPose::stand;
        const Activity& a = *activity;
        switch (a.kind) {
            case Activity::Kind::walk: return a.run ? RoamPose::run : RoamPose::walk;
            case Activity::Kind::crouch: return RoamPose::crouch;
            case Activity::Kind::jump:
            case Activity::Kind::fall:
            case Activity::Kind::pounce:
            case Activity::Kind::carried: return RoamPose::air;
            case Activity::Kind::stalk:
                switch (a.stalkState.phase) {
                    case Stalk::Phase::notice: return RoamPose::stand;
                    case Stalk::Phase::creep: return RoamPose::stalk;
                    case Stalk::Phase::wiggle: return RoamPose::wiggle;
                    case Stalk::Phase::dash: return RoamPose::run;
                }
                return RoamPose::stand;
            case Activity::Kind::land: return RoamPose::land;
            case Activity::Kind::sit: return a.trick<0?RoamPose::sit:RoamPose::stand;
            case Activity::Kind::peek: return a.peekState.t < a.peekState.start() ? RoamPose::crouch : RoamPose::peek;
            case Activity::Kind::nap: return RoamPose::curl;
            case Activity::Kind::climb: return RoamPose::climb;
            case Activity::Kind::sign: return RoamPose::sign;
            case Activity::Kind::shake: return a.shakeState.paw ? RoamPose::pawShake : RoamPose::bodyShake;
            case Activity::Kind::knock:
                switch (a.knockState.phase) {
                    case KnockPhase::setDown:
                    case KnockPhase::watch: return RoamPose::crouch;
                    case KnockPhase::stare: return RoamPose::sit;
                    case KnockPhase::tap: return RoamPose::knockTap;
                }
                return RoamPose::crouch;
            case Activity::Kind::kick: return RoamPose::kick;
            case Activity::Kind::away: return RoamPose::stand;
        }
        return RoamPose::stand;
    }

    /// 正在偷看的那条边
    std::optional<RoamEdge> peekEdge() const {
        if (is(Activity::Kind::peek)) return activity->peekState.edge;
        return std::nullopt;
    }

    /// 0...1 偷看时脑袋露出来多少
    float peekReveal() const {
        if (is(Activity::Kind::peek)) return activity->peekState.reveal();
        return 0;
    }

    /// 0...1 底边偷看前往下沉的程度（画的时候整只猫往下挪、被屏幕底边裁掉）
    float sinkDepth() const {
        if (is(Activity::Kind::peek)) return activity->peekState.sink();
        return 0;
    }

    /// Swift 的具名元组 (edge:, at:)
    struct ClipEdge {
        RoamEdge edge;
        float at;
    };

    /// 需要沿哪条屏幕边裁掉：屏幕外的部分一律不画（多屏时不会画到隔壁屏上）
    std::optional<ClipEdge> clipEdge() const {
        if (!lastFloor) return std::nullopt;
        const RoamSurface& f = *lastFloor;
        if (is(Activity::Kind::peek)) {
            switch (activity->peekState.edge) {
                case RoamEdge::left: return ClipEdge{RoamEdge::left, f.minX};
                case RoamEdge::right: return ClipEdge{RoamEdge::right, f.maxX};
                case RoamEdge::bottom: return ClipEdge{RoamEdge::bottom, f.y};
            }
        }
        if (pos.y < f.y - 0.5f) return ClipEdge{RoamEdge::bottom, f.y};
        if (pos.x < f.minX + 140 * lastScale * artMagnification) return ClipEdge{RoamEdge::left, f.minX};
        if (pos.x > f.maxX - 140 * lastScale * artMagnification) return ClipEdge{RoamEdge::right, f.maxX};
        return std::nullopt;
    }

private:
    std::optional<RoamSurface> lastFloor;
    float lastScale = 1;
    /// 走出屏幕侧边后要接的偷看
    std::optional<RoamEdge> pendingPeek;

public:
    /// 0...1 蜷成一团的程度
    float napCurl() const {
        if (is(Activity::Kind::nap)) return activity->napState.curl();
        return 0;
    }

    /// 正在睡（闭眼、冒 Zzz）
    bool napAsleep() const {
        if (is(Activity::Kind::nap)) return activity->napState.asleep();
        return false;
    }

    bool isNapping() const { return is(Activity::Kind::nap); }

    /// 拨爪的进度 0...1
    float tapProgress() const {
        if (is(Activity::Kind::knock) && activity->knockState.phase == KnockPhase::tap) {
            return std::min(1.0f, activity->knockState.t / tapDuration);
        }
        return 0;
    }

    /// Swift 的具名元组 (t:, angle:)
    struct KickPose {
        float t;
        float angle;
    };

    /// 踢腿：开始了多久（秒）、往多高踢（弧度）；不在踢时 nil
    std::optional<KickPose> kickPose() const {
        if (is(Activity::Kind::kick)) return KickPose{activity->kickState.t, activity->kickState.angle};
        return std::nullopt;
    }

    /// 嘴里叼着的东西
    std::optional<int> carriedTrinket() const {
        if (!trinket || trinket->surfaceID) return std::nullopt;
        return trinket->kind;
    }

    /// Swift 的具名元组 (kind:, at:)
    struct PlacedTrinket {
        int kind;
        Pt at;
    };

    /// 放在窗口顶上、正准备拨下去的东西
    std::optional<PlacedTrinket> placedTrinket() const {
        if (!trinket || !trinket->surfaceID) return std::nullopt;
        return PlacedTrinket{trinket->kind, trinket->at};
    }

    /// 抖雪的进度 0...1
    float shakeProgress() const {
        if (is(Activity::Kind::shake)) return std::min(1.0f, activity->shakeState.t / activity->shakeState.duration);
        return 0;
    }

    /// 跳跃进度 0...1（腾空时身体前倾 → 后仰）
    float airProgress() const {
        if (is(Activity::Kind::jump)) return activity->jumpState.t;
        if (is(Activity::Kind::pounce)) return activity->pounceState.jump.t;
        return 0.5f;
    }

    /// 蓄力下蹲进度 0...1
    float crouchProgress() const {
        if (is(Activity::Kind::crouch)) return std::min(1.0f, activity->t / std::max(0.01f, activity->duration));
        return 0;
    }

    /// 落地/急刹进度 0...1
    float landProgress() const {
        if (is(Activity::Kind::land)) return std::min(1.0f, activity->t / std::max(0.01f, activity->duration));
        return 0;
    }

    /// 是否处于急刹滑行
    bool isSkidding() const {
        if (is(Activity::Kind::land)) return activity->skidding;
        return false;
    }

    /// 立刻出门溜达一圈（设置里的演示按钮）
    void goOutNow() {
        if (!isHome) return;
        forced = true;
        cooldown = 0;
        checkTimer = 0;
    }

    /// 出门后的第一件事就是去偷看（设置里的「偷看一下」）
    void peekNow(std::optional<RoamEdge> edge = std::nullopt) {
        goOutNow();
        forcedPeek = edge.value_or(RoamEdge::bottom);
    }

    /// 出门后的第一件事就是找地方打个盹（设置里的「打个盹」）
    void napNow() {
        goOutNow();
        forcedNap = true;
    }

    /// 推东西演示：叼着东西出门，直接去窗口边上推（设置里的「推东西」）
    void knockNow() {
        goOutNow();
        forcedKnock = true;
    }

    /// 跳台演示：出门直接跳上窗口，再在窗口之间连跳几下（设置里的「跳台」）
    void hopNow() {
        goOutNow();
        forcedHops = 3;
    }

    // MARK: Claw

    /// 被机械飞爪拎着（feet：这一帧脚底在哪）。在座位上的直接被拎离座位；手头的事全放下
    void hang(Pt feet) {
        if (is(Activity::Kind::carried)) {
            pos = feet;
            return;
        }
        if (isHome) {
            isHome = false;
            tripTime = 0;
            budget = 0;
            greeted = false;
            greetingSit = false;
            runBlend = 0;
            moveBlend = 0;
        }
        releaseTrinket();
        knockGoal = std::nullopt;
        endPlay();
        pendingPeek = std::nullopt;
        pendingJump = std::nullopt;
        pendingClimb = std::nullopt;
        resumeStalk = false;
        returning = false;
        returningUrgently = false;
        delivering = false;
        keepingCompany = false;
        kicking = false;
        surfaceID = std::nullopt;
        currentSpeed = 0;
        pos = feet;
        activity = Activity::carried();
    }

    /// 飞爪松开：从半空掉下去，落到脚下最高的面上
    void dropFromClaw() {
        if (!is(Activity::Kind::carried)) return;
        activity = Activity::fall(0);
    }

    /// 被飞爪拎出屏幕顶：算作串门去了，回来时从 edge 那条屏幕边走回来（visitExit 清掉的那一帧）
    void carriedAway(RoamEdge edge) {
        if (!is(Activity::Kind::carried)) return;
        visiting = true;
        tripForced = true;
        visitEdge = edge;
        activity = Activity::away();
    }

    bool isCarried() const { return is(Activity::Kind::carried); }

private:
    std::optional<RoamEdge> forcedPeek;
    bool forcedNap = false;
    bool forcedKnock = false;
    /// 串门走出去的是哪条屏幕边（回来时从这条边走回来）
    std::optional<RoamEdge> visitEdge;

public:
    /// 叼着 / 放着的小东西，和要去推它的地方（Swift 是 private(set)：外部只读）
    std::optional<CarriedTrinket> trinket;

private:
    std::optional<KnockGoal> knockGoal;
    /// 规划函数里产生的事件，update 结束时一起交出去
    std::vector<RoamEvent> pendingEvents;
    int forcedHops = 0;
    /// 这一轮光标逗猫：扑了几次、玩了多久；玩够了歇一会儿
    bool playSession = false;
    int playPounces = 0;
    float playTime = 0;
    float playCooldown = 0;
    /// 扑完落地后接着盯
    bool resumeStalk = false;

public:
    /// 正在送牌（跑去举牌提醒的路上，或者正举着）（Swift 是 private(set)：外部只读）
    bool delivering = false;
    bool isHoldingSign() const { return activity == Activity::sign(); }
    /// 番茄钟：正在陪你专注（去趴着的路上，或者已经睡着了）
    bool keepingCompany = false;
    /// 陪你专注、已经蜷在那儿了（画番茄计时器用）
    bool isFocusNapping() const { return keepingCompany && isNapping() && !delivering; }
    /// 陪你专注时这一觉的长度：到点前一直续，不会自己醒
    static constexpr float focusNapHold = 600;
    /// 正在去踢文件的路上，或者正在踢
    bool kicking = false;
    /// 去串门的路上，或者已经在同事那边了
    bool visiting = false;
    /// 在同事那边（屏幕外）：这边不画小猫
    bool isAwayVisiting() const { return activity == Activity::away(); }
    /// 这一趟已经跟主人家的猫打过招呼了（客人猫用）
    bool greeted = false;

private:
    /// 刚打完招呼坐下停留中（不提前被陪玩拉走）
    bool greetingSit = false;

public:
    bool hasFinishedGreeting() const { return greeted && !greetingSit; }
    /// 正在盯梢或扑击（供玩伴错峰躲避）
    bool isHunting() const { return is(Activity::Kind::stalk) || is(Activity::Kind::pounce); }
    /// 正在和另一只猫玩
    bool romping = false;

private:
    /// 玩完了回座位
    bool rompHomeAfter = true;
    /// 走过去了就坐下碰鼻子
    bool rompSitNext = false;
    /// 扑击或碰鼻子后优先远离对方跑开，防止原地粘连
    bool rompFleeNext = false;
    /// 正在执行 rompFlee 跑离（贴边折返脱困时不被迎面刹停拦截）
    bool rompFleeing = false;
    /// 走到窗框旁边后要开始的那次攀爬；跳上窗框侧边后接着爬的那次
    std::optional<Climb> pendingClimb;
    std::optional<Climb> wallJumpClimb;
    /// 这一趟已经睡过了：一趟最多睡一觉
    bool nappedThisTrip = false;
    /// 这一趟已经安排了几件事（第一件多半是先走远一点）
    int stepsThisTrip = 0;

public:
    /// 调试日志用
    std::optional<RoamEdge> pendingForcedPeek() const { return forcedPeek; }

    std::vector<RoamEvent> update(float dt, const RoamWorld& world) {
        std::vector<RoamEvent> events = step(dt, world);
        events.insert(events.end(), pendingEvents.begin(), pendingEvents.end());
        pendingEvents.clear();
        return events;
    }

private:
    /// activity 是不是某种 case（Swift 的 `if case .xxx = activity`）
    bool is(Activity::Kind kind) const { return activity && activity->kind == kind; }

    std::vector<RoamEvent> step(float dt, const RoamWorld& input) {
        RoamWorld world = input;
        // 陪你专注时你本来就在打字：不当作「快回来」；踢文件是你刚叫它去的、串门由调用方决定什么时候叫回来，也不因为打字回来
        if (world.focusSpot || world.kickTarget || world.visitExit || world.playmate) {
            world.userActive = false;
        }
        // 一起玩：把「光标」换成玩伴的脑袋，盯着扭屁股、扑、追那一整套照搬
        if (world.playmate) {
            const RoamPlaymate& mate = *world.playmate;
            world.cursor = Pt{mate.pos.x, mate.pos.y + 38 * world.scale};
            world.cursorSpeed = std::fabs(mate.speed);
        }
        std::vector<RoamEvent> events;
        const float k = world.scale;
        lastFloor = world.floor;
        lastScale = k;
        if (!is(Activity::Kind::sit)) greetingSit = false;
        if (!is(Activity::Kind::walk)) rompFleeing = false;
        if (isHome) {
            pos = world.seat;
            cooldown = std::max(0.0f, cooldown - dt);
            checkTimer -= dt;
            lastNeedsAttention = world.needsAttention;
            // 你让它踢文件：比什么都优先，不管冷却、不管漫游开没开，直接跳下座位
            if (world.kickTarget && !world.mustStayHome) {
                tripForced = true;
                startTrip(world, true);
                kicking = true;
                events.push_back(RoamEvent::leftSeat());
                return events;
            }
            // 去同事家串门：不管冷却，跳下座位往屏幕边走
            if (world.visitExit && !world.mustStayHome) {
                tripForced = true;
                startTrip(world, true);
                visiting = true;
                events.push_back(RoamEvent::leftSeat());
                return events;
            }
            // 有玩伴来了：不管冷却、坐在键盘前也跳下来去找它玩
            if (world.playmate && !world.mustStayHome) {
                tripForced = true;
                startTrip(world, true);
                events.push_back(RoamEvent::leftSeat());
                return events;
            }
            // 举牌提醒：不管冷却、不管漫游开没开（调用方已经判断过），直接跳下座位出发
            if (world.signTarget && !world.mustStayHome && !world.userActive) {
                tripForced = true;
                startTrip(world, true);
                delivering = true;
                events.push_back(RoamEvent::leftSeat());
                return events;
            }
            // 番茄钟开始了：不管冷却，跳下座位去你的窗口上趴着
            if (world.focusSpot && !world.mustStayHome) {
                tripForced = true;
                startTrip(world, true);
                keepingCompany = true;
                events.push_back(RoamEvent::leftSeat());
                return events;
            }
            if (world.mustStayHome || world.userActive || cooldown > 0) {
                forced = false;
                forcedKnock = false;
                return events;
            }
            const bool idleEnough = world.keyIdle > idleBeforeWander && world.keyIdle < napAfter;
            if (forced || (world.wanderAllowed && idleEnough && checkTimer <= 0 && random() < 0.3)) {
                tripForced = forced;
                forced = false;
                startTrip(world);
                considerKnockErrand(world);
                events.push_back(RoamEvent::leftSeat());
            } else if (checkTimer <= 0) {
                checkTimer = 5;
            }
            return events;
        }

        tripTime += dt;
        // 被飞爪拎着：什么都不管，等飞爪松开（掉下来）或拎出屏幕（算串门去了）
        if (is(Activity::Kind::carried)) {
            currentSpeed = 0;
            return events;
        }
        // agent 刚开始等你：跑回去提醒（手动出门时本来就在等的不算）
        const bool attentionRaised = world.needsAttention && !lastNeedsAttention;
        lastNeedsAttention = world.needsAttention;
        updateKick(world);
        updateVisit(world, events);
        updateRomp(world);
        updateFocus(world);
        updateDelivery(world);
        if (world.holdStill && !returning && !kicking && !visiting && activity != Activity::away() &&
            (activity ? isGrounded(*activity) : true)) {
            releaseTrinket();
            knockGoal = std::nullopt;
            endPlay();
            pendingPeek = std::nullopt;
            pendingJump = std::nullopt;
            pendingClimb = std::nullopt;
            resumeStalk = false;
            currentSpeed = 0;
            if (is(Activity::Kind::nap)) {
                Nap nap = activity->napState;
                nap.wakeNow(false);
                activity = Activity::nap(nap);
            } else {
                activity = Activity::sit(0.25f);
            }
        }
        // 你一打字、或者有事要它待在座位上：跑回家（送牌的路上 agent 本来就在等你，不算叫它回来；
        // 陪你专注、去踢文件时 agent 等你，就地去举牌 / 踢完再说，不先跑回家）
        const bool urgent = world.userActive || world.mustStayHome ||
                            (attentionRaised && !delivering && !keepingCompany && !kicking && !visiting && !romping);
        // 睡着时不因为到点就叫醒，睡完这一觉再回家；陪你专注时一直陪到番茄钟到点；踢文件时踢完再说
        const bool tripOver = world.returnAfterTask && tripTime > maxTrip && !isNapping() && !playSession &&
                              !delivering && !keepingCompany && !kicking && !visiting && !romping;
        if (!returning && (urgent || tripOver || (!tripForced && !world.wanderAllowed && !delivering))) {
            beginReturn(world, urgent);
        } else if (returning && urgent && !returningUrgently) {
            // 正慢慢往回走时你开始打字：别闲逛了，立刻飞奔回去
            beginReturn(world, true);
        }

        // 站着的面被移走/关掉：跟着动，或者掉下去
        if (surfaceID && (activity ? isGrounded(*activity) : true)) {
            const int id = *surfaceID;
            // 屏幕底部当作左右无限长：走出屏幕侧边（去偷看）不算踩空
            const std::optional<RoamSurface> s = id == world.floor.id ? std::nullopt : world.surface(id);
            if (id == world.floor.id) {
                pos.y = world.floor.y;
            } else if (s && s->contains(pos.x, -4) && std::fabs(s->y - pos.y) < 160) {
                pos.y = s->y;
            } else {
                surfaceID = std::nullopt;
                activity = Activity::fall(0);
            }
        }

        playCooldown = std::max(0.0f, playCooldown - dt);
        followPlacedTrinket(world);
        // 送牌、推东西、踢文件的路上、陪你专注、或停着吃鱼被摸时不被光标勾走
        if (!world.holdStill && !returning && !delivering && !knockGoal && !keepingCompany && !kicking && !visiting &&
            (!romping || playSession)) {
            considerCursorPlay(world);
        }

        if (!activity) {
            currentSpeed *= std::exp(-18 * dt);
        } else {
            switch (activity->kind) {
                case Activity::Kind::walk: {
                    const float toX = activity->toX;
                    const bool run = activity->run;
                    const float dx = toX - pos.x;
                    const float dist = std::fabs(dx);
                    const float newFacing = dx >= 0 ? 1.0f : -1.0f;
                    if (newFacing != facing) {
                        currentSpeed *= 0.25f;
                        facing = newFacing;
                    }
                    const float distCanvas = dist / std::max(0.01f, k);
                    float targetSpeed;
                    float accel;
                    float decel;
                    if (run) {
                        targetSpeed = (!returning && distCanvas < 48)
                                          ? std::max(runSpeed * 0.45f, runSpeed * (distCanvas / 48))
                                          : runSpeed;
                        accel = 1100;
                        decel = 900;
                    } else {
                        targetSpeed = distCanvas < 18 ? std::max(walkSpeed * 0.35f, walkSpeed * (distCanvas / 18))
                                                      : walkSpeed;
                        accel = 520;
                        decel = 480;
                    }
                    if (currentSpeed < targetSpeed) {
                        currentSpeed = std::min(targetSpeed, currentSpeed + accel * dt);
                    } else {
                        currentSpeed = std::max(targetSpeed, currentSpeed - decel * dt);
                    }
                    const float stepX = std::min(dist, currentSpeed * k * dt);
                    pos.x += stepX * facing;
                    // 飞奔步幅约 88 点（~2.7 次轻快大跳/秒），走路步幅约 44 点
                    gaitPhase += stepX / ((run ? 88.0f : 44.0f) * k) * kPi * 2;
                    if (surfaceID && world.snowySurfaces.count(*surfaceID) > 0) {
                        snowWalk += dt;
                        snowTrip += dt;
                    }
                    if (std::fabs(toX - pos.x) < 0.5f) {
                        // 疯跑到地方：压低身子带惯性急刹（往家跑时不刹，直接接着跳）。
                        // 接下来要在这一点起跳、爬窗框、偷看、举牌、放东西、陪你专注或踢文件时原地刹住，不滑过头：
                        // 滑过头会让起跳点对不上（跳的时候瞬移回去），举牌 / 推东西的目的地也永远到不了
                        const bool mustStopHere = pendingJump || pendingPeek || pendingClimb || delivering || knockGoal ||
                                                  keepingCompany || kicking || romping ||
                                                  (world.greetSpot && !greeted);
                        if (run && !returning) {
                            activity = Activity::land(0, mustStopHere ? 0.3f : 0.38f, !mustStopHere);
                        } else {
                            activity = std::nullopt;
                        }
                    } else if (romping && !rompSitNext && !rompFleeing && !returning && !delivering && !keepingCompany &&
                               !kicking && !visiting && !pendingJump && !pendingPeek && !pendingClimb &&
                               (!world.greetSpot || greeted) && world.playmate &&
                               world.playmate->surfaceID == surfaceID) {
                        const RoamPlaymate& mate = *world.playmate;
                        const float toMate = mate.pos.x - pos.x;
                        // 迎面朝玩伴跑近时，一进入安全停靠距离即原地刹停，避免长距离冲向旧坐标擦身重叠
                        if (toMate * facing > 0 && std::fabs(toMate) <= rompApproachDist * k) {
                            if (run) {
                                activity = Activity::land(0, 0.24f, false);
                            } else {
                                activity = std::nullopt;
                            }
                        }
                    }
                    break;
                }
                case Activity::Kind::crouch: {
                    const float nt = activity->t + dt;
                    const float duration = activity->duration;
                    const Jump jump = activity->then;
                    activity = nt >= duration ? Activity::jump(jump) : Activity::crouch(nt, duration, jump);
                    break;
                }
                case Activity::Kind::jump: {
                    Jump j = activity->jumpState;
                    currentSpeed *= std::exp(-18 * dt);
                    j.t = std::min(1.0f, j.t + dt / j.duration);
                    pos = j.point(j.t);
                    facing = j.to.x >= j.from.x ? 1.0f : -1.0f;
                    if (j.t >= 1) {
                        pos = j.to;
                        if (j.toWall) {
                            // 抓住了窗框侧边：接着往上爬；半路上要回家了就直接松爪掉下来
                            if (wallJumpClimb && !returning) {
                                activity = Activity::climb(*wallJumpClimb);
                            } else {
                                surfaceID = std::nullopt;
                                activity = Activity::fall(0);
                            }
                            wallJumpClimb = std::nullopt;
                        } else if (j.surface) {
                            surfaceID = *j.surface;
                            activity = Activity::land(0, 0.24f);
                            events.push_back(RoamEvent::landed());
                        } else {
                            // 跳回座位
                            arriveHome();
                            events.push_back(RoamEvent::arrivedHome());
                            return events;
                        }
                    } else {
                        activity = Activity::jump(j);
                    }
                    break;
                }
                case Activity::Kind::climb: {
                    Climb climb = activity->climbState;
                    currentSpeed *= std::exp(-18 * dt);
                    // 窗口挪动了就跟着挪；关掉了就掉下来
                    const auto found = std::find_if(world.walls.begin(), world.walls.end(), [&](const RoamWall& w) {
                        return w.surfaceID == climb.wall.surfaceID && w.windowOnRight == climb.wall.windowOnRight &&
                               std::fabs(w.x - climb.wall.x) < 40;
                    });
                    if (found == world.walls.end()) {
                        surfaceID = std::nullopt;
                        activity = Activity::fall(0);
                        break;
                    }
                    const RoamWall wall = *found;
                    climb.wall = wall;
                    const float stepY = climbSpeed * k * dt;
                    climb.y += stepY;
                    // 一个攀爬周期约爬 48 点：每秒倒腾三四下，不像在原地刨
                    gaitPhase += stepY / (48 * k) * kPi * 2;
                    facing = wall.windowOnRight ? 1.0f : -1.0f;
                    pos = Pt{wall.x, std::min(climb.y, wall.top)};
                    if (climb.y >= wall.top) {
                        // 爬到顶：翻上窗口，站在离角落一点点的地方
                        pos = Pt{wall.x + (wall.windowOnRight ? 22.0f : -22.0f) * k, wall.top};
                        surfaceID = wall.surfaceID;
                        activity = Activity::land(0, 0.26f);
                        events.push_back(RoamEvent::landed());
                    } else {
                        activity = Activity::climb(climb);
                    }
                    break;
                }
                case Activity::Kind::sign:
                    currentSpeed *= std::exp(-18 * dt);
                    // 你切到了别的窗口（目的地变了）：起身改去新的地方
                    if (world.signTarget && (std::optional<int>(world.signTarget->surfaceID) != surfaceID ||
                                             std::fabs(world.signTarget->x - pos.x) > 80 * k)) {
                        activity = std::nullopt;
                    }
                    break;
                case Activity::Kind::stalk: {
                    Stalk stalk = activity->stalkState;
                    stepStalk(stalk, dt, world);
                    break;
                }
                case Activity::Kind::pounce: {
                    Pounce pounce = activity->pounceState;
                    currentSpeed *= std::exp(-18 * dt);
                    pounce.jump.t = std::min(1.0f, pounce.jump.t + dt / pounce.jump.duration);
                    pos = pounce.jump.point(pounce.jump.t);
                    // 前爪大约在脚前方 24、上方 62（画布点）：碰到光标就算抓到，一次扑只算一次
                    if (!pounce.caught && world.cursor) {
                        const Pt cursor = *world.cursor;
                        const Pt paw{pos.x + facing * 24 * k, pos.y + 62 * k};
                        if (std::hypot(cursor.x - paw.x, cursor.y - paw.y) < 42 * k) {
                            pounce.caught = true;
                            if (!romping) events.push_back(RoamEvent::caughtCursor());
                        }
                    }
                    if (pounce.jump.t >= 1) {
                        pos = pounce.jump.to;
                        surfaceID = pounce.jump.surface;
                        if (!pounce.caught && !romping) events.push_back(RoamEvent::missedCursor());
                        playPounces += 1;
                        if (romping) {
                            endPlay();
                            resumeStalk = false;
                            rompFleeNext = true;
                        } else {
                            resumeStalk = playSession;
                        }
                        activity = Activity::land(0, 0.30f);
                    } else {
                        activity = Activity::pounce(pounce);
                    }
                    break;
                }
                case Activity::Kind::shake: {
                    Shake shake = activity->shakeState;
                    currentSpeed *= std::exp(-18 * dt);
                    shake.t += dt;
                    if (shake.t >= shake.duration) {
                        activity = std::nullopt;
                    } else {
                        activity = Activity::shake(shake);
                    }
                    break;
                }
                case Activity::Kind::knock: {
                    Knock knock = activity->knockState;
                    currentSpeed *= std::exp(-18 * dt);
                    stepKnock(knock, dt, world);
                    break;
                }
                case Activity::Kind::kick: {
                    Kick kick = activity->kickState;
                    currentSpeed *= std::exp(-18 * dt);
                    stepKick(kick, dt, world, events);
                    break;
                }
                case Activity::Kind::away:
                    currentSpeed = 0;
                    break;
                case Activity::Kind::land: {
                    const float t = activity->t;
                    const float duration = activity->duration;
                    const bool skidding = activity->skidding;
                    if (skidding) {
                        currentSpeed *= std::exp(-9.5f * dt);
                        if (surfaceID) {
                            if (const std::optional<RoamSurface> here = world.surface(*surfaceID)) {
                                const float nextX = pos.x + currentSpeed * k * dt * facing;
                                const float inset = screenClearance(world.floor,k);
                                float lo = here->minX + 20*k, hi = here->maxX - 20*k;
                                if (inset > 0) {
                                    lo = std::max(lo, std::min(pos.x, world.floor.minX + inset));
                                    hi = std::min(hi, std::max(pos.x, world.floor.maxX - inset));
                                }
                                pos.x = std::min(std::max(nextX, lo), hi);
                            }
                        }
                    } else {
                        currentSpeed *= std::exp(-18 * dt);
                    }
                    const float nt = t + dt;
                    if (nt >= duration) {
                        activity = std::nullopt;
                    } else {
                        activity = Activity::land(nt, duration, skidding);
                    }
                    break;
                }
                case Activity::Kind::sit: {
                    const float remaining = activity->remaining;
                    currentSpeed *= std::exp(-18 * dt);
                    if (remaining - dt <= 0) {
                        greetingSit = false;
                        activity = std::nullopt;
                    } else {
                        activity->remaining=remaining-dt;
                        if(!allowsTricks) activity->trick=-1;
                    }
                    break;
                }
                case Activity::Kind::peek: {
                    Peek p = activity->peekState;
                    currentSpeed *= std::exp(-18 * dt);
                    p.t += dt;
                    if (p.t >= p.total()) {
                        finishPeek(p, world);
                    } else {
                        activity = Activity::peek(p);
                    }
                    break;
                }
                case Activity::Kind::nap: {
                    Nap n = activity->napState;
                    currentSpeed *= std::exp(-18 * dt);
                    n.t += dt * n.speed;
                    // 陪你专注：番茄钟没到点就一直睡，快醒时再续一觉
                    if (keepingCompany && !delivering && !kicking && n.asleep() && n.t > Nap::settleTime + n.hold - 1) {
                        n.hold += focusNapHold;
                    }
                    // 醒了：伸个懒腰（落地那种压低身子的姿势）再接着溜达
                    if (n.t >= n.total()) {
                        activity = Activity::land(0, 0.45f);
                    } else {
                        activity = Activity::nap(n);
                    }
                    break;
                }
                case Activity::Kind::carried:
                    currentSpeed = 0;
                    break;
                case Activity::Kind::fall: {
                    const float vy = activity->vy;
                    currentSpeed *= std::exp(-18 * dt);
                    const float newVy = vy - gravity * k * dt;
                    const float newY = pos.y + newVy * dt;
                    // 落到脚下最高的那个面（窗口上沿或屏幕底）
                    std::optional<RoamSurface> below;
                    for (const auto& s : world.surfaces()) {
                        if (s.contains(pos.x) && s.y <= pos.y + 0.5f && s.y >= newY) {
                            if (!below || below->y < s.y) below = s;
                        }
                    }
                    if (!below && newY <= world.floor.y) below = world.floor;
                    if (below) {
                        const RoamSurface landing = *below;
                        pos.y = landing.y;
                        surfaceID = landing.id;
                        activity = Activity::land(0, 0.28f);
                        events.push_back(RoamEvent::landed());
                        if (returning) planReturnStep(world, returningUrgently);
                    } else {
                        pos.y = newY;
                        activity = Activity::fall(newVy);
                    }
                    break;
                }
            }
        }

        if (!activity && !pendingJump && !pendingPeek && !pendingClimb && !resumeStalk) {
            considerShakingOffSnow(world);
        }
        if (!activity && pendingClimb) {
            const Climb climb = *pendingClimb;
            pendingClimb = std::nullopt;
            beginClimb(climb, world);
        }
        if (!activity && resumeStalk) {
            resumeStalk = false;
            if (!returning && playSession && playPounces < maxPounces && cursorInterest(world)) {
                activity = Activity::stalk(Stalk(Stalk::Phase::notice, 0.5f + static_cast<float>(random()) * 0.6f));
            } else {
                endPlay();
            }
        }
        if (!activity && pendingPeek) {
            // 走出屏幕侧边了：在这条边的某个高度探头
            const RoamEdge edge = *pendingPeek;
            pendingPeek = std::nullopt;
            startSidePeek(edge, world);
        } else if (!activity && pendingJump) {
            // 走到起跳点了：蹲一下再跳
            const Jump jump = *pendingJump;
            pendingJump = std::nullopt;
            activity = Activity::crouch(0, pendingAim, jump);
            pendingAim = 0.26f;
        } else if (!activity) {
            if (kicking && !returning) {
                planKickStep(world, events);
            } else if (visiting && !returning) {
                planVisitStep(world, events);
            } else if (delivering && !returning) {
                planDeliveryStep(world);
            } else if (keepingCompany && !returning) {
                planFocusStep(world);
            } else if (knockGoal && !returning) {
                planKnockStep(world);
            } else if (returning) {
                planReturnStep(world, returningUrgently);
            } else if (world.holdStill) {
                activity = Activity::sit(0.25f);
            } else if (world.greetSpot && !greeted) {
                planGreetStep(*world.greetSpot, world, events);
            } else if (romping && world.playmate) {
                planRompStep(*world.playmate, world);
            } else if (budget <= 0) {
                if (world.returnAfterTask) {
                    beginReturn(world, false);
                } else {
                    budget = 3;
                    planActivity(world);
                }
            } else {
                budget -= 1;
                planActivity(world);
            }
        }
        updateBlends(dt);
        return events;
    }

    void updateBlends(float dt) {
        const RoamPose currentPose = pose();
        const float targetRun =
            currentPose == RoamPose::run ? std::min(1.0f, std::max(0.35f, currentSpeed / runSpeed)) : 0.0f;
        const bool isMovingPose =
            currentPose == RoamPose::walk || currentPose == RoamPose::run || currentPose == RoamPose::stalk;
        const float targetMove =
            (isMovingPose && currentSpeed > 2) ? std::min(1.0f, currentSpeed / (walkSpeed * 0.6f)) : 0.0f;
        runBlend += (targetRun - runBlend) * std::min(1.0f, 1 - std::exp(-11 * dt));
        moveBlend += (targetMove - moveBlend) * std::min(1.0f, 1 - std::exp(-12 * dt));
        if (artMagnification > 1 && is(Activity::Kind::walk) && !activity->run) {
            const float u = std::min(1.f, std::fabs(activity->toX - pos.x) / std::max(1.f, 6*lastScale));
            moveBlend = std::min(moveBlend, u * u * (3 - 2 * u));
        }
        const float turnStep = (runBlend > 0.35f ? 14.0f : 9.5f) * dt;
        if (turnScale < facing) {
            turnScale = std::min(facing, turnScale + turnStep);
        } else if (turnScale > facing) {
            turnScale = std::max(facing, turnScale - turnStep);
        }
    }

    /// 一件事做完、下一件还没开始：在雪里走久了就站住抖抖爪子；从积雪的窗口下来就甩甩全身。
    /// 急着回家、送牌、逗猫时不抖
    void considerShakingOffSnow(const RoamWorld& world) {
        if (returningUrgently || delivering || playSession || !surfaceID) return;
        const int id = *surfaceID;
        if (world.snowySurfaces.count(id) > 0) {
            if (snowWalk < snowWalkBeforePawShake) return;
            snowWalk = 0;
            if (random() < 0.65) activity = Activity::shake(Shake(true, 0.9f));
        } else if (snowTrip >= snowBeforeBodyShake) {
            snowTrip = 0;
            snowWalk = 0;
            activity = Activity::shake(Shake(false, 1.1f));
        }
    }

    bool isGrounded(const Activity& a) const {
        switch (a.kind) {
            case Activity::Kind::walk:
            case Activity::Kind::sit:
            case Activity::Kind::land:
            case Activity::Kind::crouch:
            case Activity::Kind::nap:
            case Activity::Kind::stalk:
            case Activity::Kind::sign:
            case Activity::Kind::shake:
            case Activity::Kind::knock:
            case Activity::Kind::kick:
            case Activity::Kind::away: return true;
            case Activity::Kind::jump:
            case Activity::Kind::fall:
            case Activity::Kind::peek:
            case Activity::Kind::pounce:
            case Activity::Kind::climb:
            case Activity::Kind::carried: return false;
        }
        return false;
    }

    // MARK: Cursor Play

public:
    /// 光标在这个水平距离内才会被注意到（画布点，乘 scale）
    static constexpr float playNotice = 420;
    /// 扑击距离：离光标这么远时开始扭屁股
    static constexpr float pounceNear = 70;
    static constexpr float pounceFar = 240;
    static constexpr float creepSpeed = 34;
    /// 光标比这个快算"甩"：去追；比 30 慢算没在动
    static constexpr float flickSpeed = 900;
    /// 陪玩间距常量（画布单位，乘 scale）：按猫头前伸(+59)与坐姿(+34)校准，避免贴脸叠头
    static constexpr float rompSafeSpacing = 120;
    static constexpr float rompApproachDist = 130;
    static constexpr float rompNoseDist = 100;
    static constexpr float rompMinPounceDist = 110;
    /// 陪玩下触发追逐的速度阈值（乘 scale，适配猫的 runSpeed = 240）
    static constexpr float rompChaseSpeed = 150;
    /// 一轮最多扑几次、玩多久；之后歇一会儿
    static constexpr int maxPounces = 3;
    static constexpr float maxPlayTime = 25;

    bool isPlaying() const { return playSession; }

private:
    /// Swift 的具名元组 (dx:, height:, here:)
    struct CursorInterest {
        float dx;
        float height;
        RoamSurface here;
    };

    /// 光标在不在逗猫范围里：返回它相对脚下这张桌子的水平距离和高度
    /// - chasing: 正在追（光标被甩远了）：不限水平距离，追不上靠 6 秒上限兜底
    std::optional<CursorInterest> cursorInterest(const RoamWorld& world, bool chasing = false) const {
        if (!world.cursor || !surfaceID) return std::nullopt;
        const std::optional<RoamSurface> here = world.surface(*surfaceID);
        if (!here) return std::nullopt;
        const Pt cursor = *world.cursor;
        const float k = world.scale;
        const float dx = cursor.x - pos.x;
        const float height = cursor.y - here->y;
        if (!((chasing || std::fabs(dx) < playNotice * k * 1.6f) && height > -60 * k && height < maxJumpUp * k)) {
            return std::nullopt;
        }
        return CursorInterest{dx, height, *here};
    }

    /// 溜达、坐着、刚落地发呆时，光标在附近晃动：开始一轮逗猫
    void considerCursorPlay(const RoamWorld& world) {
        if (playSession || playCooldown > 0) return;
        if (activity) {
            if (activity->kind == Activity::Kind::sit) {
            } else if (activity->kind == Activity::Kind::walk && !activity->run) {
            } else {
                return;
            }
        }
        if (!(world.cursorSpeed > 30 && world.cursorSpeed < 1500)) return;
        const std::optional<CursorInterest> interest = cursorInterest(world);
        if (!interest || !(std::fabs(interest->dx) < playNotice * world.scale)) return;
        // 半路被光标吸引：原本要去偷看、要去起跳的计划作废
        pendingPeek = std::nullopt;
        pendingJump = std::nullopt;
        playSession = true;
        playPounces = 0;
        playTime = 0;
        activity = Activity::stalk(Stalk(Stalk::Phase::notice, 0.7f + static_cast<float>(random()) * 0.6f));
    }

    void endPlay() {
        if (!playSession) return;
        playSession = false;
        // 玩够了歇久一点，被打断的很快又能玩
        playCooldown = playPounces >= maxPounces || playTime >= maxPlayTime ? 15 : 5;
    }

    void stepStalk(Stalk& stalk, float dt, const RoamWorld& world) {
        const float k = world.scale;
        const float chaseThreshold = romping ? rompChaseSpeed * k : flickSpeed;
        const bool chasing = stalk.phase == Stalk::Phase::dash || world.cursorSpeed > chaseThreshold;
        const std::optional<CursorInterest> interest = playSession ? cursorInterest(world, chasing) : std::nullopt;
        if (!playSession || !interest || !world.cursor || !(playTime < maxPlayTime)) {
            endPlay();
            activity = std::nullopt;
            return;
        }
        const Pt cursor = *world.cursor;
        playTime += dt;
        stalk.t += dt;
        const RoamSurface here = interest->here;
        const float dist = std::fabs(interest->dx);
        facing = interest->dx >= 0 ? 1.0f : -1.0f;
        if (romping && dist < rompMinPounceDist * k) {
            endPlay();
            rompFleeNext = true;
            activity = std::nullopt;
            return;
        }
        const bool flicked = world.cursorSpeed > chaseThreshold;
        const bool inRange = dist <= pounceFar * k;
        /// 沿脚下这张桌子往 goal 挪 speed 的距离，步态按 stride 走
        const auto move = [&](float goal, float speed, float stride) {
            const float clamped = std::min(std::max(goal, here.minX + 20 * k), here.maxX - 20 * k);
            const float accel = speed > walkSpeed ? 1100.0f : 420.0f;
            if (currentSpeed < speed) {
                currentSpeed = std::min(speed, currentSpeed + accel * dt);
            } else {
                currentSpeed = std::max(speed, currentSpeed - 900 * dt);
            }
            const float stepX = std::min(std::fabs(clamped - pos.x), currentSpeed * k * dt);
            pos.x += stepX * (clamped >= pos.x ? 1.0f : -1.0f);
            gaitPhase += stepX / (stride * k) * kPi * 2;
        };
        switch (stalk.phase) {
            case Stalk::Phase::notice:
                currentSpeed *= std::exp(-18 * dt);
                if (stalk.t >= 0.4f) {
                    stalk.phase = flicked ? Stalk::Phase::dash : (inRange ? Stalk::Phase::wiggle : Stalk::Phase::creep);
                    stalk.t = 0;
                }
                break;
            case Stalk::Phase::creep:
                if (flicked) {
                    stalk.phase = Stalk::Phase::dash;
                    stalk.t = 0;
                } else if (inRange) {
                    stalk.phase = Stalk::Phase::wiggle;
                    stalk.t = 0;
                } else {
                    move(cursor.x - facing * 160 * k, creepSpeed, 28);
                }
                break;
            case Stalk::Phase::wiggle:
                currentSpeed *= std::exp(-18 * dt);
                if (romping && world.playmate && world.playmate->hunting) {
                    endPlay();
                    rompFleeNext = true;
                    activity = std::nullopt;
                    return;
                }
                if (flicked) {
                    stalk.phase = Stalk::Phase::dash;
                    stalk.t = 0;
                } else if (dist > pounceFar * k * 1.2f) {
                    stalk.phase = Stalk::Phase::creep;
                    stalk.t = 0;
                } else if (stalk.t >= stalk.wiggleNeeded) {
                    startPounce(cursor, here, k);
                    return;
                }
                break;
            case Stalk::Phase::dash: {
                const float chaseGoal = cursor.x - facing * rompApproachDist * k;
                if (romping && (chaseGoal - pos.x) * facing <= 2 * k) {
                    currentSpeed *= std::exp(-18 * dt);
                } else {
                    move(chaseGoal, runSpeed, 88);
                }
                if (!flicked && inRange && stalk.t > 0.3f) {
                    // 追上了：短短扭一下就扑
                    stalk.phase = Stalk::Phase::wiggle;
                    stalk.t = 0;
                    stalk.wiggleNeeded = 0.35f;
                } else if (stalk.t > 6) {
                    endPlay();
                    activity = std::nullopt;
                    return;
                }
                break;
            }
        }
        activity = Activity::stalk(stalk);
    }

    /// 朝光标扑：落在光标正下方稍远一点的位置；光标在半空就跳到差不多的高度去够
    void startPounce(Pt cursor, const RoamSurface& here, float k) {
        // 前爪比脚高约 55、靠前约 24：弧线顶点让前爪正好够到光标
        const float reachUp = std::max(0.0f, cursor.y - here.y - 55 * k);
        if (romping) {
            const float minX = here.minX + 20 * k;
            const float maxX = here.maxX - 20 * k;
            const float safe = rompSafeSpacing * k;
            const float minSafe = rompMinPounceDist * k;
            const float beyondX = std::min(std::max(cursor.x + facing * safe, minX), maxX);
            const bool beyondValid = std::fabs(beyondX - cursor.x) >= minSafe && (beyondX - pos.x) * facing > 20 * k;
            const float beforeX = std::min(std::max(cursor.x - facing * safe, minX), maxX);
            const bool beforeValid = std::fabs(beforeX - cursor.x) >= minSafe && (beforeX - pos.x) * facing > 20 * k;
            std::optional<float> chosenX;
            if (beyondValid && beforeValid) {
                chosenX = random() < 0.55 ? beyondX : beforeX;
            } else if (beyondValid) {
                chosenX = beyondX;
            } else if (beforeValid) {
                chosenX = beforeX;
            } else {
                chosenX = std::nullopt;
            }
            if (!chosenX) {
                endPlay();
                rompFleeNext = true;
                activity = std::nullopt;
                return;
            }
            const float toX = *chosenX;
            const float apex = std::min(maxJumpUp * k, std::max(38 * k, reachUp + 18 * k));
            const float dist = std::fabs(toX - pos.x);
            const float duration = std::min(0.75f, std::max(0.35f, 0.28f + dist / (1100 * k) + apex / (1800 * k)));
            const Jump jump(pos, Pt{toX, here.y}, duration, apex, here.id);
            activity = Activity::pounce(Pounce{jump});
            return;
        }
        // 光标在半空：弧线最高点在起跳和落点正中间，所以落点放到光标后面，让最高点正好在光标下方；
        // 光标贴着桌面：直接扑到它身上
        const float rawX = reachUp > 30 * k ? 2 * (cursor.x - facing * 24 * k) - pos.x : cursor.x + facing * 12 * k;
        const float toX = std::min(std::max(rawX, here.minX + 20 * k), here.maxX - 20 * k);
        const float apex = std::min(maxJumpUp * k, std::max(28 * k, reachUp + 10 * k));
        const float dist = std::fabs(toX - pos.x);
        const float duration = std::min(0.75f, std::max(0.35f, 0.28f + dist / (1100 * k) + apex / (1800 * k)));
        const Jump jump(pos, Pt{toX, here.y}, duration, apex, here.id);
        activity = Activity::pounce(Pounce{jump});
    }

    // MARK: Climbing

public:
    /// 爬的速度（画布点/秒，乘 scale）
    static constexpr float climbSpeed = 170;

    /// 正在爬：窗口在小猫的右边（true）还是左边；不在爬时 nil（画的时候把小猫转 90 度）
    std::optional<bool> climbWallOnRight() const {
        if (is(Activity::Kind::climb)) return activity->climbState.wall.windowOnRight;
        return std::nullopt;
    }

private:
    /// 地上能爬的窗框：窗口顶太高、跳不上去的才爬；侧边下端要够得着（贴地，或者跳一下能抓住）。挑最近的
    std::optional<RoamWall> climbTarget(const RoamSurface& here, const RoamWorld& world) const {
        const float k = world.scale;
        std::optional<RoamWall> best;
        for (const auto& wall : world.walls) {
            const float start = std::max(wall.minY, here.y);
            if (!(start - here.y <= maxJumpUp * k * 0.8f && wall.top - here.y > maxJumpUp * k * 0.9f)) continue;
            if (!best || std::fabs(wall.x - pos.x) < std::fabs(best->x - pos.x)) best = wall;
        }
        return best;
    }

    /// 先走到窗框旁边（窗口外侧）
    void startClimb(const RoamWall& wall, const RoamSurface& here, float k, bool run = false) {
        const float standX = wall.x + (wall.windowOnRight ? -16.0f : 16.0f) * k;
        const Climb climb{wall, std::max(wall.minY, here.y)};
        if (std::fabs(standX - pos.x) > 1) {
            activity = Activity::walk(standX, run);
            pendingClimb = climb;
        } else {
            activity = std::nullopt;
            pendingClimb = climb;
        }
    }

    /// 走到窗框旁边了：侧边贴地就直接爬；悬在半空就先蹲一下跳上去抓住
    void beginClimb(const Climb& climb, const RoamWorld& world) {
        const float k = world.scale;
        facing = climb.wall.windowOnRight ? 1.0f : -1.0f;
        if (climb.y > pos.y + 8 * k) {
            Jump jump = makeJump(pos, Pt{climb.wall.x, climb.y}, std::nullopt, k);
            jump.toWall = true;
            wallJumpClimb = climb;
            activity = Activity::crouch(0, 0.28f, jump);
        } else {
            pos.x = climb.wall.x;
            activity = Activity::climb(climb);
        }
    }

    // MARK: Sign Delivery

    /// 举牌提醒开始 / 结束：开始时放下手头的事（正在跳、在掉、在扑的让它落地）；结束时放下牌子回家
    void updateDelivery(const RoamWorld& world) {
        if (world.signTarget && !delivering && !world.userActive && !world.mustStayHome) {
            releaseTrinket();
            delivering = true;
            returning = false;
            returningUrgently = false;
            endPlay();
            pendingPeek = std::nullopt;
            pendingJump = std::nullopt;
            pendingClimb = std::nullopt;
            resumeStalk = false;
            if (!activity) {
                activity = std::nullopt;
            } else {
                switch (activity->kind) {
                    case Activity::Kind::jump:
                    case Activity::Kind::fall:
                    case Activity::Kind::pounce:
                    case Activity::Kind::crouch:
                    case Activity::Kind::climb:
                        break;  // 让这一下做完，落地后再规划
                    case Activity::Kind::kick:
                        break;  // 正在踢文件：踢完再去
                    case Activity::Kind::nap: {
                        Nap nap = activity->napState;
                        nap.wakeNow(true);  // 一激灵醒来再去
                        activity = Activity::nap(nap);
                        break;
                    }
                    case Activity::Kind::peek: {
                        Peek peek = activity->peekState;
                        const float hideAt = peek.start() + Peek::revealTime;
                        peek.hold = std::min(peek.hold, std::max(0.0f, peek.t - hideAt));
                        activity = Activity::peek(peek);
                        break;
                    }
                    default:
                        activity = std::nullopt;
                        break;
                }
            }
        } else if (!world.signTarget && delivering) {
            // 你批准了（或者 agent 不等了）：放下牌子回家
            delivering = false;
            if (activity == Activity::sign()) activity = Activity::land(0, 0.3f);
            // 陪你专注时举完牌：回去接着趴着；去踢文件的路上：接着去踢
            if (world.returnAfterTask && !returning && !keepingCompany && !kicking) {
                beginReturn(world, false);
            }
        }
    }

    // MARK: Focus Company

    /// 番茄钟开始 / 到点。开始时放下手头的事（叼着的东西掉下来、不玩了），去你的窗口上趴着；
    /// 到点时醒过来慢慢回家（到点举牌由送牌接手：同一帧里 signTarget 会把它叫过去）
    void updateFocus(const RoamWorld& world) {
        if (world.focusSpot && !keepingCompany) {
            keepingCompany = true;
            tripForced = true;
            releaseTrinket();
            knockGoal = std::nullopt;
            endPlay();
            pendingPeek = std::nullopt;
            pendingJump = std::nullopt;
            pendingClimb = std::nullopt;
            resumeStalk = false;
            // 正往家走（不是开会叫回去的）：掉头去陪你
            if (returning && !world.mustStayHome) {
                returning = false;
                returningUrgently = false;
            }
            if (!activity) {
                if (!returning) activity = std::nullopt;
            } else {
                switch (activity->kind) {
                    case Activity::Kind::jump:
                    case Activity::Kind::fall:
                    case Activity::Kind::pounce:
                    case Activity::Kind::crouch:
                    case Activity::Kind::climb:
                        break;  // 让这一下做完，落地后再去
                    case Activity::Kind::nap: {
                        Nap nap = activity->napState;
                        nap.wakeNow(false);  // 在别处睡着呢：醒过来换个地方接着睡
                        activity = Activity::nap(nap);
                        break;
                    }
                    case Activity::Kind::peek: {
                        Peek peek = activity->peekState;
                        const float hideAt = peek.start() + Peek::revealTime;
                        peek.hold = std::min(peek.hold, std::max(0.0f, peek.t - hideAt));
                        activity = Activity::peek(peek);
                        break;
                    }
                    case Activity::Kind::sign:
                    case Activity::Kind::kick:
                        break;  // 正举着牌、正在踢文件：做完再去
                    default:
                        if (!returning) activity = std::nullopt;
                        break;
                }
            }
        } else if (!world.focusSpot && keepingCompany) {
            keepingCompany = false;
            if (is(Activity::Kind::nap)) {
                Nap nap = activity->napState;
                nap.wakeNow(false);
                activity = Activity::nap(nap);
            }
            if (world.returnAfterTask && !delivering && !returning && !kicking) {
                beginReturn(world, false);
            }
        }
    }

    /// 陪你专注的下一步：到了就蜷成一团睡；在别处就按跳台 / 爬窗 / 下地的顺序赶过去。
    /// 窗口顶上不去：在它正下方的屏幕底边睡
    void planFocusStep(const RoamWorld& world) {
        if (!world.focusSpot) return;
        const RoamSignTarget spot = *world.focusSpot;
        if (travelStep(spot, world, true) == TravelStep::arrived) {
            nappedThisTrip = true;
            activity = Activity::nap(Nap(focusNapHold));
        }
    }

    // MARK: Kick File

    /// 你让它踢文件 / 不踢了。开始时放下手头的事（叼着的东西掉下来、不玩了、睡着的醒过来、举着的牌放下），
    /// 掉头去踢；文件没了（你按 Esc 取消了）就回家。正常踢完由 stepKick 收尾
    void updateKick(const RoamWorld& world) {
        if (world.kickTarget && !kicking) {
            kicking = true;
            tripForced = true;
            releaseTrinket();
            knockGoal = std::nullopt;
            endPlay();
            pendingPeek = std::nullopt;
            pendingJump = std::nullopt;
            pendingClimb = std::nullopt;
            resumeStalk = false;
            if (returning) {
                returning = false;
                returningUrgently = false;
            }
            if (!activity) {
                activity = std::nullopt;
            } else {
                switch (activity->kind) {
                    case Activity::Kind::jump:
                    case Activity::Kind::fall:
                    case Activity::Kind::pounce:
                    case Activity::Kind::crouch:
                    case Activity::Kind::climb:
                        break;  // 让这一下做完，落地后再去
                    case Activity::Kind::nap: {
                        Nap nap = activity->napState;
                        nap.wakeNow(true);  // 一激灵醒来就去
                        activity = Activity::nap(nap);
                        break;
                    }
                    case Activity::Kind::peek: {
                        Peek peek = activity->peekState;
                        const float hideAt = peek.start() + Peek::revealTime;
                        peek.hold = std::min(peek.hold, std::max(0.0f, peek.t - hideAt));
                        activity = Activity::peek(peek);
                        break;
                    }
                    default:
                        activity = std::nullopt;  // 举着的牌也先放下：踢完再回去举
                        break;
                }
            }
        } else if (!world.kickTarget && kicking) {
            if (is(Activity::Kind::kick)) return;  // 已经踢出去了：把这一脚做完
            kicking = false;
            if (world.returnAfterTask && !delivering && !keepingCompany && !returning) {
                beginReturn(world, false);
            }
        }
    }

    /// Swift 的具名元组 (dir:, standX:)
    struct KickSide {
        float dir;
        float standX;
    };

    /// 站在文件哪一边踢：从哪边过来就往前踢（助跑一脚）；那一边站不下（文件贴着窗口边）就绕到另一边
    KickSide kickSide(const RoamKickTarget& target, const std::optional<RoamSurface>& surface, float scale) const {
        const float reach = kickReach * scale + target.halfWidth;
        float dir = pos.x <= target.x ? 1.0f : -1.0f;
        if (surface) {
            const auto fits = [&](float side) {
                const float standX = target.x - side * reach;
                return standX >= surface->minX + 30 * scale && standX <= surface->maxX - 30 * scale;
            };
            if (!fits(dir) && fits(-dir)) dir = -dir;
        }
        return KickSide{dir, target.x - dir * reach};
    }

    /// 踢文件的下一步：赶到文件旁边；文件还在往下掉就等它落稳；到了就转过身起脚
    void planKickStep(const RoamWorld& world, std::vector<RoamEvent>& events) {
        if (!world.kickTarget) {
            kicking = false;
            return;
        }
        const RoamKickTarget target = *world.kickTarget;
        const KickSide side = kickSide(target, world.surface(target.surfaceID), world.scale);
        switch (travelStep(RoamSignTarget{target.surfaceID, side.standX}, world, false)) {
            case TravelStep::moving:
                break;
            case TravelStep::unreachable:
                // 上不去那扇窗口：让文件掉下来，在地上踢
                events.push_back(RoamEvent::kickTargetUnreachable());
                activity = Activity::sit(0.3f);
                break;
            case TravelStep::arrived: {
                if (!target.ready) {
                    activity = Activity::sit(0.2f);
                    return;
                }
                facing = side.dir;
                const ClosedRangeF range = Kick::angles;
                activity = Activity::kick(
                    Kick(range.lowerBound + static_cast<float>(random()) * (range.upperBound - range.lowerBound)));
                break;
            }
        }
    }

    /// 一脚踢出去：爪子碰到文件的那一刻交出 .kickedFile。碰到之前文件掉走了（窗口挪了）就重新去追
    void stepKick(Kick& kick, float dt, const RoamWorld& world, std::vector<RoamEvent>& events) {
        kick.t += dt;
        if (!kick.launched) {
            const float scale = world.scale;
            const std::optional<RoamKickTarget>& target = world.kickTarget;
            if (!(target && target->ready && std::optional<int>(target->surfaceID) == surfaceID &&
                  std::fabs(std::fabs(target->x - pos.x) - (kickReach * scale + target->halfWidth)) < 24 * scale &&
                  (target->x - pos.x) * facing > 0)) {
                activity = std::nullopt;
                return;
            }
            if (kick.t >= Kick::contact) {
                kick.launched = true;
                events.push_back(RoamEvent::kickedFile(kick.angle, facing));
            }
        }
        if (!(kick.t < Kick::total)) {
            // 踢完了：站着看它飞走一会儿，再回家（或者接着去举牌、回去陪你专注）
            kicking = false;
            budget = world.returnAfterTask ? 0 : std::max(budget, 2);
            activity = Activity::sit(0.9f);
            return;
        }
        activity = Activity::kick(kick);
    }

    // MARK: Visits

    /// 要去串门 / 叫它回来。开始时放下手头的事（叼着的东西掉下来、不玩了、睡着的醒过来）往屏幕边走；
    /// 叫回来时：已经在同事那边的从那条边走回来，还在路上的直接掉头回家
    void updateVisit(const RoamWorld& world, std::vector<RoamEvent>& events) {
        if (world.visitExit && !visiting && !kicking) {
            visiting = true;
            tripForced = true;
            releaseTrinket();
            knockGoal = std::nullopt;
            endPlay();
            pendingPeek = std::nullopt;
            pendingJump = std::nullopt;
            pendingClimb = std::nullopt;
            resumeStalk = false;
            returning = false;
            returningUrgently = false;
            if (!activity) {
                activity = std::nullopt;
            } else {
                switch (activity->kind) {
                    case Activity::Kind::jump:
                    case Activity::Kind::fall:
                    case Activity::Kind::pounce:
                    case Activity::Kind::crouch:
                    case Activity::Kind::climb:
                        break;  // 让这一下做完，落地后再走
                    case Activity::Kind::nap: {
                        Nap nap = activity->napState;
                        nap.wakeNow(false);
                        activity = Activity::nap(nap);
                        break;
                    }
                    case Activity::Kind::peek: {
                        Peek peek = activity->peekState;
                        const float hideAt = peek.start() + Peek::revealTime;
                        peek.hold = std::min(peek.hold, std::max(0.0f, peek.t - hideAt));
                        activity = Activity::peek(peek);
                        break;
                    }
                    default:
                        activity = std::nullopt;
                        break;
                }
            }
        } else if (!world.visitExit && visiting) {
            visiting = false;
            if (activity == Activity::away() && visitEdge) {
                const RoamEdge edge = *visitEdge;
                // 从走出去的那条边走回来，进屏幕一段再回家
                const RoamSurface floor = world.floor;
                const float k = world.scale;
                const bool left = edge == RoamEdge::left;
                pos = Pt{left ? floor.minX - 60 * k : floor.maxX + 60 * k, floor.y};
                surfaceID = floor.id;
                facing = left ? 1.0f : -1.0f;
                turnScale = facing;
                budget = 0;
                activity = Activity::walk(left ? floor.minX + 140 * k : floor.maxX - 140 * k, false);
                events.push_back(RoamEvent::backFromVisit());
            } else if (!returning && !kicking && !delivering && !keepingCompany) {
                beginReturn(world, false);
            }
            visitEdge = std::nullopt;
        }
    }

    /// 去串门的下一步：在窗口顶上先下到地上；在地上就朝那条屏幕边走，走出屏幕就算到了
    void planVisitStep(const RoamWorld& world, std::vector<RoamEvent>& events) {
        if (!world.visitExit) return;
        const RoamEdge edge = *world.visitExit;
        visitEdge = edge;
        const RoamSurface floor = world.floor;
        const float k = world.scale;
        const float outX = edge == RoamEdge::left ? floor.minX - 90 * k : floor.maxX + 90 * k;
        if (surfaceID != std::optional<int>(floor.id)) {
            (void)travelStep(RoamSignTarget{floor.id, outX}, world, true);
            return;
        }
        if (std::fabs(pos.x - outX) < 2 * k) {
            activity = Activity::away();
            events.push_back(RoamEvent::wentVisiting());
        } else {
            // 离屏幕边远就小跑过去，近了慢慢走出去
            activity = Activity::walk(outX, std::fabs(pos.x - outX) > 500 * k);
        }
    }

    // MARK: Playdate

    /// 有玩伴了 / 不玩了。开始时放下手头的事（叼着的东西掉下来、睡着的醒过来、举着的牌放下）；
    /// 不玩了：自家猫回座位，客人猫接着自己溜达
    void updateRomp(const RoamWorld& world) {
        if (world.playmate && !romping && !kicking && !visiting) {
            const RoamPlaymate& mate = *world.playmate;
            romping = true;
            rompHomeAfter = mate.homeAfter;
            rompSitNext = false;
            rompFleeNext = false;
            rompFleeing = false;
            tripForced = true;
            releaseTrinket();
            knockGoal = std::nullopt;
            pendingPeek = std::nullopt;
            pendingJump = std::nullopt;
            pendingClimb = std::nullopt;
            if (returning) {
                returning = false;
                returningUrgently = false;
            }
            if (!activity) {
                activity = std::nullopt;
            } else {
                switch (activity->kind) {
                    case Activity::Kind::jump:
                    case Activity::Kind::fall:
                    case Activity::Kind::pounce:
                    case Activity::Kind::crouch:
                    case Activity::Kind::climb:
                    case Activity::Kind::stalk:
                        break;  // 让这一下做完
                    case Activity::Kind::nap: {
                        Nap nap = activity->napState;
                        nap.wakeNow(false);
                        activity = Activity::nap(nap);
                        break;
                    }
                    case Activity::Kind::peek: {
                        Peek peek = activity->peekState;
                        const float hideAt = peek.start() + Peek::revealTime;
                        peek.hold = std::min(peek.hold, std::max(0.0f, peek.t - hideAt));
                        activity = Activity::peek(peek);
                        break;
                    }
                    case Activity::Kind::sit:
                        if (greetingSit) break;  // 刚打完招呼坐着：保留坐姿直到结束
                        activity = std::nullopt;
                        break;
                    default:
                        activity = std::nullopt;
                        break;
                }
            }
        } else if (!world.playmate && romping) {
            romping = false;
            rompSitNext = false;
            rompFleeNext = false;
            rompFleeing = false;
            endPlay();
            if (is(Activity::Kind::stalk)) activity = std::nullopt;
            if (!rompHomeAfter || returning || kicking || visiting || delivering || keepingCompany) return;
            beginReturn(world, false);
        }
    }

    /// 陪玩时朝远离对方的方向跑开；若当前在窄窗口顶上拉不开则跳下地面
    void rompFlee(const RoamPlaymate& mate, const RoamSurface& here, const RoamWorld& world) {
        const float k = world.scale;
        const float minX = here.minX + 30 * k;
        const float maxX = std::max(minX, here.maxX - 30 * k);
        const float safe = rompSafeSpacing * k;
        if (here.id != world.floor.id && maxX - minX < safe * 1.8f) {
            const RoamSurface floor = world.floor;
            const float awayDir = pos.x >= mate.pos.x ? 1.0f : -1.0f;
            const float downX = std::min(std::max(pos.x + awayDir * safe, floor.minX + 30 * k), floor.maxX - 30 * k);
            activity = Activity::crouch(0, 0.12f, makeJump(pos, Pt{downX, floor.y}, floor.id, k));
            return;
        }
        float awayDir;
        if (std::fabs(pos.x - mate.pos.x) > 1) {
            awayDir = pos.x >= mate.pos.x ? 1.0f : -1.0f;
        } else {
            awayDir = (maxX - pos.x) >= (pos.x - minX) ? 1.0f : -1.0f;
        }
        const float runDist = (130 + static_cast<float>(random()) * 90) * k;
        const float roomAhead = awayDir > 0 ? (maxX - pos.x) : (pos.x - minX);
        const float rawGoal = roomAhead >= safe ? pos.x + awayDir * runDist : pos.x - awayDir * std::max(runDist, safe * 2);
        const float goal = std::min(std::max(rawGoal, minX), maxX);
        if (std::fabs(goal - pos.x) > 12 * k) {
            rompFleeing = true;
            activity = Activity::walk(goal, true);
        } else {
            facing = mate.pos.x >= pos.x ? 1.0f : -1.0f;
            activity = Activity::sit(0.5f);
        }
    }

    /// 在目标表面上挑一个离对方安全距离的停靠点；桌面太窄两侧都放不下时返回 nil
    std::optional<float> rompApproachX(float mateX, float side, const RoamSurface& surface, float k) const {
        const float minX = surface.minX + 30 * k;
        const float maxX = surface.maxX - 30 * k;
        if (!(maxX >= minX)) return std::nullopt;
        const float dist = rompApproachDist * k;
        const float minSafe = rompMinPounceDist * k;
        for (float dir : {-side, side}) {
            const float candidate = std::min(std::max(mateX + dir * dist, minX), maxX);
            if (std::fabs(candidate - mateX) >= minSafe) return candidate;
        }
        return std::nullopt;
    }

    /// 和玩伴玩的下一步：离得远就跑过去；到了身边按角色错峰——扑、碰鼻子或远离跑开引对方追
    void planRompStep(const RoamPlaymate& mate, const RoamWorld& world) {
        const float k = world.scale;
        const float side = mate.pos.x >= pos.x ? 1.0f : -1.0f;
        if (!mate.surfaceID) {
            facing = side;
            activity = Activity::sit(0.3f);
            return;
        }
        const int mateSurface = *mate.surfaceID;
        const float dx = std::fabs(mate.pos.x - pos.x);
        const RoamSurface here = (surfaceID ? world.surface(*surfaceID) : std::nullopt).value_or(world.floor);
        if (rompFleeNext) {
            rompFleeNext = false;
            if (surfaceID == std::optional<int>(mateSurface) && dx < rompApproachDist * k * 1.4f) {
                rompFlee(mate, here, world);
                return;
            }
        }
        if (surfaceID != std::optional<int>(mateSurface) || dx > pounceFar * k) {
            rompSitNext = false;
            const RoamSurface targetSurface = world.surface(mateSurface).value_or(world.floor);
            if (const std::optional<float> approachX = rompApproachX(mate.pos.x, side, targetSurface, k)) {
                (void)travelStep(RoamSignTarget{mateSurface, *approachX}, world, true);
            } else {
                // 对方站在窄窗口上放不下两只猫：在下方地面留出安全距离守着，不硬挤上去重叠
                const float floorX = rompApproachX(mate.pos.x, side, world.floor, k).value_or(mate.pos.x);
                if (travelStep(RoamSignTarget{world.floor.id, floorX}, world, true) == TravelStep::arrived) {
                    facing = side;
                    activity = Activity::sit(0.8f);
                }
            }
            return;
        }
        if (dx < rompNoseDist * k - 8 * k) {
            rompSitNext = false;
            rompFlee(mate, here, world);
            return;
        }
        if (rompSitNext) {
            // 碰鼻子：脸对脸坐一会儿，之后自然跑开拉开距离
            rompSitNext = false;
            rompFleeNext = true;
            facing = side;
            activity = Activity::sit(1.2f + static_cast<float>(random()) * 1.1f);
            return;
        }
        if (mate.hunting) {
            // 对方正在盯梢/扑击：不反向互扑；距离够安全就原地盯着看等它扑过来，太近了才先退开
            if (dx < rompMinPounceDist * k) {
                rompFlee(mate, here, world);
            } else {
                facing = side;
                activity = Activity::sit(0.5f);
            }
            return;
        }
        const double roll = random();
        if (roll < 0.40 && dx >= rompMinPounceDist * k) {
            facing = side;
            playSession = true;
            playPounces = 0;
            playTime = 0;
            activity = Activity::stalk(Stalk(Stalk::Phase::notice, 0.5f + static_cast<float>(random()) * 0.6f));
        } else if (roll < 0.68) {
            // 凑过去碰碰鼻子（留够坐姿间距，若被边缘夹紧则改为跑开）
            const float rawNoseX = mate.pos.x - side * rompNoseDist * k;
            const float noseX = std::min(std::max(rawNoseX, here.minX + 20 * k), here.maxX - 20 * k);
            if (std::fabs(noseX - mate.pos.x) < rompNoseDist * k - 8 * k) {
                rompFlee(mate, here, world);
            } else if (std::fabs(noseX - pos.x) > 6 * k) {
                rompSitNext = true;
                activity = Activity::walk(noseX, false);
            } else {
                rompFleeNext = true;
                facing = side;
                activity = Activity::sit(1.2f + static_cast<float>(random()) * 1.1f);
            }
        } else {
            rompFlee(mate, here, world);
        }
    }

    /// 客人猫进门先去打个招呼：跑到主人家的猫旁边，坐下待一会儿
    void planGreetStep(const RoamSignTarget& spot, const RoamWorld& world, std::vector<RoamEvent>& events) {
        if (travelStep(spot, world, true) != TravelStep::arrived) return;
        greeted = true;
        greetingSit = true;
        activity = Activity::sit(3.2f);
        events.push_back(RoamEvent::greeted());
    }

    /// 送牌的下一步：到了就坐下举牌；在别处就按跳台 / 爬窗 / 下地的顺序赶过去
    void planDeliveryStep(const RoamWorld& world) {
        if (!world.signTarget) return;
        const RoamSignTarget target = *world.signTarget;
        // 窗口顶上不去：在它正下方的屏幕底边举牌
        if (travelStep(target, world, true) == TravelStep::arrived) {
            activity = Activity::sign();
        }
    }

    enum class TravelStep {
        moving,
        arrived,
        unreachable,
    };

    /// 赶往 target 的下一步：在脚下这张桌子上就走过去；在别处就按跳台 / 爬窗 / 下地的顺序赶过去。
    /// 到了返回 .arrived（到了做什么由调用方决定）。上不去那扇窗口时：belowIsFine 就去它正下方的屏幕底边，否则 .unreachable
    TravelStep travelStep(const RoamSignTarget& target, const RoamWorld& world, bool belowIsFine) {
        const float k = world.scale;
        const std::optional<RoamSurface> hereOpt = surfaceID ? world.surface(*surfaceID) : std::nullopt;
        if (!hereOpt) {
            activity = Activity::fall(0);
            return TravelStep::moving;
        }
        const int id = *surfaceID;
        const RoamSurface here = *hereOpt;
        const RoamSurface floor = world.floor;
        /// 在脚下这张桌子上走到 x
        const auto goTo = [&](float x) {
            const float spot = std::min(std::max(x, here.minX + 30 * k), here.maxX - 30 * k);
            if (!(std::fabs(spot - pos.x) > 3 * k)) return TravelStep::arrived;
            activity = Activity::walk(spot, true);
            return TravelStep::moving;
        };
        /// 从窗口顶跳到地上，落在离目标近的那一侧
        const auto dropToFloor = [&]() {
            const float downX =
                std::min(std::max(pos.x + (target.x > pos.x ? 60.0f : -60.0f) * k, floor.minX + 20 * k), floor.maxX - 20 * k);
            activity = Activity::crouch(0, 0.12f, makeJump(pos, Pt{downX, floor.y}, floor.id, k));
            return TravelStep::moving;
        };
        const auto below = [&]() {
            if (!belowIsFine) return TravelStep::unreachable;
            return id == floor.id ? goTo(target.x) : dropToFloor();
        };
        if (id == target.surfaceID) return goTo(target.x);
        if (target.surfaceID == floor.id) return id == floor.id ? goTo(target.x) : dropToFloor();
        // 那扇窗口没了
        const std::optional<RoamSurface> goal = world.surface(target.surfaceID);
        if (!goal) return below();
        if (startRoute(*goal, here, world)) return TravelStep::moving;
        // 从这扇窗口过不去：先下到地上，地上可能有窗框能爬
        return id == floor.id ? below() : dropToFloor();
    }

    /// 往那扇窗口去的第一步：直接跳过去；在地上就找窗框爬；在窗口上就在窗口之间跳过去。出发了返回 true
    bool startRoute(const RoamSurface& goal, const RoamSurface& here, const RoamWorld& world) {
        const float k = world.scale;
        if (const std::optional<Hop> hop = hopPlan(here, pos.x, goal, k, 0.5f)) {
            startHop(*hop, here, goal, k, true);
            return true;
        }
        if (here.id == world.floor.id) {
            std::optional<RoamWall> wall;
            for (const auto& w : world.walls) {
                if (!(w.surfaceID == goal.id && std::max(w.minY, here.y) - here.y <= maxJumpUp * k * 0.8f)) continue;
                if (!wall || std::fabs(w.x - pos.x) < std::fabs(wall->x - pos.x)) wall = w;
            }
            if (!wall) return false;
            startClimb(*wall, here, k, true);
            return true;
        }
        const auto next = nextHop(here, pos.x, world, [&](const RoamSurface& s) { return s.id == goal.id; });
        if (!next) return false;
        startHop(next->second, here, next->first, k, true);
        return true;
    }

    /// 从地上（座位旁）能不能到那段窗口上沿：直接跳上去、顺着窗框爬、或者在窗口之间跳过去
    bool reachable(const RoamSurface& target, const RoamWorld& world) const {
        const float k = world.scale;
        const RoamSurface floor = world.floor;
        const float x = world.seat.x;
        if (hopPlan(floor, x, target, k, 0.5f)) return true;
        if (std::any_of(world.walls.begin(), world.walls.end(), [&](const RoamWall& w) {
                return w.surfaceID == target.id && w.minY - floor.y <= maxJumpUp * k * 0.8f;
            })) {
            return true;
        }
        return nextHop(floor, x, world, [&](const RoamSurface& s) { return s.id == target.id; }).has_value();
    }

    // MARK: Knock Things Off

    /// 出门时偶尔叼走你桌上的一样小东西，打算找扇窗口把它推下去
    void considerKnockErrand(const RoamWorld& world) {
        const bool force = forcedKnock;
        forcedKnock = false;
        if (!(force || world.knockAllowed)) return;
        if (!(force || random() < knockChance)) return;
        const std::optional<KnockGoal> goal = pickKnockGoal(world);
        if (!goal) return;
        knockGoal = goal;
        CarriedTrinket item;
        item.kind = static_cast<int>(random() * 5) % 5;
        item.surfaceID = std::nullopt;
        item.at = world.seat;
        trinket = item;
        budget = std::max(budget, 2);
    }

    /// 挑一扇够宽的窗口，随便往哪边推
    std::optional<KnockGoal> pickKnockGoal(const RoamWorld& world) const {
        const float k = world.scale;
        const float need = (trinketReach + tapPush.upperBound * 3 + 70) * k;
        // 只挑够宽、而且到得了的窗口（太高又没窗框可爬的不去）
        std::vector<RoamSurface> options;
        for (const auto& top : world.windowTops) {
            if (top.width() >= need && reachable(top, world)) options.push_back(top);
        }
        if (options.empty()) return std::nullopt;
        const int count = static_cast<int>(options.size());
        const RoamSurface pick = options[static_cast<size_t>(static_cast<int>(random() * static_cast<double>(count)) % count)];
        return KnockGoal{pick.id, random() < 0.5 ? -1.0f : 1.0f};
    }

    /// 坐在哪儿放东西：东西放下时离边还有三四下的距离
    float knockSpot(const KnockGoal& goal, const RoamSurface& surface, float k) const {
        const float edge = goal.dir > 0 ? surface.maxX : surface.minX;
        return edge - goal.dir * (trinketReach + 38) * k;
    }

    void planKnockStep(const RoamWorld& world) {
        const std::optional<RoamSurface> surface = knockGoal ? world.surface(knockGoal->surfaceID) : std::nullopt;
        if (!knockGoal || !surface) {
            // 那扇窗口没了：东西丢下，接着溜达
            releaseTrinket();
            return;
        }
        const KnockGoal goal = *knockGoal;
        const RoamSignTarget target{goal.surfaceID, knockSpot(goal, *surface, world.scale)};
        switch (travelStep(target, world, false)) {
            case TravelStep::moving:
                break;
            case TravelStep::unreachable:
                releaseTrinket();
                break;
            case TravelStep::arrived:
                facing = goal.dir;
                activity = Activity::knock(Knock(KnockPhase::setDown));
                break;
        }
    }

    void stepKnock(Knock& knock, float dt, const RoamWorld& world) {
        knock.t += dt;
        const float k = world.scale;
        const std::optional<RoamSurface> surfaceOpt = knockGoal ? world.surface(knockGoal->surfaceID) : std::nullopt;
        if (!knockGoal || surfaceID != std::optional<int>(knockGoal->surfaceID) || !surfaceOpt) {
            releaseTrinket();
            activity = std::nullopt;
            return;
        }
        const KnockGoal goal = *knockGoal;
        const RoamSurface surface = *surfaceOpt;
        facing = goal.dir;
        switch (knock.phase) {
            case KnockPhase::setDown:
                // 低头把嘴里的东西放在面前
                if (knock.t >= 0.3f) putDownTrinket(surface, k);
                if (knock.t >= 0.55f) knock = Knock(KnockPhase::stare, 1.2f + static_cast<float>(random()) * 0.9f);
                break;
            case KnockPhase::stare:
                if (knock.t >= knock.hold) knock = Knock(KnockPhase::tap);
                break;
            case KnockPhase::tap:
                stepTap(knock, dt, surface, k);
                knock = followUpTap(knock);
                break;
            case KnockPhase::watch:
                // 探头看它掉下去
                if (knock.t >= 1.5f) {
                    knockGoal = std::nullopt;
                    activity = std::nullopt;
                    return;
                }
                break;
        }
        activity = Activity::knock(knock);
    }

    /// 拨完一下之后：推下去了就探头看；没推下去多半接着拨，偶尔停下来再盯一会儿（像在想「推不推呢」）
    Knock followUpTap(const Knock& knock) {
        if (!trinket) return Knock(KnockPhase::watch);
        if (!(knock.t >= tapDuration)) return knock;
        if (random() < 0.35) return Knock(KnockPhase::stare, 0.5f + static_cast<float>(random()) * 0.5f);
        return Knock(KnockPhase::tap);
    }

    /// 嘴里的东西放到面前的窗口顶上（已经放下了就什么都不做）
    void putDownTrinket(const RoamSurface& surface, float k) {
        if (!trinket || trinket->surfaceID) return;
        CarriedTrinket item = *trinket;
        const float x = pos.x + facing * trinketReach * k;
        item.surfaceID = surface.id;
        item.dx = x - surface.minX;
        item.at = Pt{x, surface.y};
        trinket = item;
    }

    /// 一下拨爪：碰到的那一刻把东西往边上推一段，推过了边就掉下去；之后往前挪一点跟上
    void stepTap(Knock& knock, float dt, const RoamSurface& surface, float k) {
        if (!trinket || !trinket->surfaceID) return;
        CarriedTrinket item = *trinket;
        if (!knock.hit && knock.t >= tapContact) {
            knock.hit = true;
            const ClosedRangeF range = tapPush;
            const float push = (range.lowerBound + static_cast<float>(random()) * (range.upperBound - range.lowerBound)) * k;
            item.dx += facing * push;
            item.at.x = surface.minX + item.dx;
            const float edge = facing > 0 ? surface.maxX : surface.minX;
            if (facing * (item.at.x - edge) > 0) {
                // 推过了边：掉下去
                pendingEvents.push_back(RoamEvent::releasedTrinket(item.kind, Pt{item.at.x, surface.y},
                                                                   facing * static_cast<float>(70 + random() * 60)));
                trinket = std::nullopt;
                return;
            }
            trinket = item;
            knock.scoot = push;
        }
        // 碰完往前挪，挪到和东西保持原来的距离（别走出窗口）
        if (knock.scoot > 0) {
            const float stepX = std::min(knock.scoot, walkSpeed * 0.6f * k * dt);
            const float limit = facing > 0 ? surface.maxX - 30 * k : surface.minX + 30 * k;
            pos.x = facing > 0 ? std::min(pos.x + stepX, limit) : std::max(pos.x - stepX, limit);
            knock.scoot -= stepX;
        }
    }

    /// 放着的东西跟着窗口走；窗口没了就掉下去
    void followPlacedTrinket(const RoamWorld& world) {
        if (!trinket || !trinket->surfaceID) return;
        CarriedTrinket item = *trinket;
        const std::optional<RoamSurface> surface = world.surface(*item.surfaceID);
        if (!surface) {
            releaseTrinket();
            return;
        }
        item.at = Pt{surface->minX + item.dx, surface->y};
        trinket = item;
    }

    /// 东西离开小猫：从嘴里掉下来，或者留在窗口顶上（调用方接手让它往下掉 / 躺着）
    void releaseTrinket() {
        knockGoal = std::nullopt;
        if (!trinket) return;
        const CarriedTrinket item = *trinket;
        trinket = std::nullopt;
        const float k = lastScale;
        // 嘴大约在脚前方 46、上方 62（3/4 视角小猫画布单位）
        const Pt at = !item.surfaceID ? Pt{pos.x + facing * 46 * k, pos.y + 62 * k} : item.at;
        pendingEvents.push_back(RoamEvent::releasedTrinket(item.kind, at, 0));
    }

    // MARK: Planning

    /// - toFloor: 一定先跳到地上（送牌时不随机跳上旁边的窗口，路线交给送牌规划）
    void startTrip(const RoamWorld& world, bool toFloor = false) {
        isHome = false;
        returning = false;
        returningUrgently = false;
        tripTime = 0;
        budget = 3 + static_cast<int>(random() * 3);
        nappedThisTrip = false;
        greeted = false;
        greetingSit = false;
        rompFleeNext = false;
        rompFleeing = false;
        stepsThisTrip = 0;
        currentSpeed = 0;
        runBlend = 0;
        moveBlend = 0;
        pos = world.seat;
        surfaceID = std::nullopt;
        const float k = world.scale;
        // 旁边有够得着的窗口：一半的时候直接从座位跳上去（像从这张桌子跳到那张桌子）
        const Pt seat = world.seat;
        const float clearance = screenClearance(world.floor,k);
        struct Landing {
            int id;
            Pt at;
        };
        std::vector<Landing> landings;
        for (const auto& top : world.windowTops) {
            if (!(top.width() > 90 * k && top.y - seat.y <= maxJumpUp * k * 0.8f)) continue;
            const float landX = std::min(std::max(seat.x, top.minX + 40 * k), top.maxX - 40 * k);
            // 落点在键盘窗口后面（被挡住）的不算；几乎原地不动的也不算
            if (!((clearance == 0 || world.floor.contains(landX,clearance)) && std::fabs(landX - seat.x) <= maxJumpDX * k * 0.7f &&
                  (std::fabs(landX - seat.x) > 50 * k || std::fabs(top.y - seat.y) > 60 * k) &&
                  !world.homeRect.contains(Pt{landX, top.y + 20 * k}))) {
                continue;
            }
            landings.push_back(Landing{top.id, Pt{landX, top.y}});
        }
        if (!toFloor && !landings.empty() && (forcedHops > 0 || random() < 0.5)) {
            const int count = static_cast<int>(landings.size());
            const Landing pick = landings[static_cast<size_t>(static_cast<int>(random() * static_cast<double>(count)) % count)];
            const Jump jump = makeJump(seat, pick.at, pick.id, k);
            facing = jump.to.x >= jump.from.x ? 1.0f : -1.0f;
            turnScale = facing;
            activity = Activity::crouch(0, 0.35f, jump);
            return;
        }
        const RoamSurface floor = world.floor;
        // 座位在别的屏幕上（去另一块屏幕踢文件）：一个大跳跳过去，落在这块屏幕靠座位那边的边上
        if (!floor.contains(world.seat.x)) {
            const float edgeX = world.seat.x > floor.maxX ? floor.maxX - 70 * k : floor.minX + 70 * k;
            const Jump leap = makeLeap(world.seat, Pt{edgeX, floor.y}, floor.id, k);
            facing = leap.to.x >= leap.from.x ? 1.0f : -1.0f;
            turnScale = facing;
            activity = Activity::crouch(0, 0.30f, leap);
            return;
        }
        // 从座位跳到主窗口旁边的地上（左边地方够就往左，否则往右）
        const float leftX = world.homeRect.minX() - 40 * k;
        const float rightX = world.homeRect.maxX() + 40 * k;
        const float margin = std::max(20 * k, clearance);
        const float x = floor.contains(leftX, margin) ? leftX : (floor.contains(rightX, margin) ? rightX :
                        std::min(floor.maxX - clearance, std::max(floor.minX + clearance, world.seat.x)));
        const Pt to{x, floor.y};
        const Jump jump = makeJump(world.seat, to, floor.id, k);
        facing = jump.to.x >= jump.from.x ? 1.0f : -1.0f;
        turnScale = facing;
        activity = Activity::crouch(0, 0.30f, jump);
    }

    void planActivity(const RoamWorld& world) {
        const float k = world.scale;
        const std::optional<RoamSurface> hereOpt = surfaceID ? world.surface(*surfaceID) : std::nullopt;
        if (!hereOpt) {
            activity = Activity::fall(0);
            return;
        }
        const int id = *surfaceID;
        const RoamSurface here = *hereOpt;
        stepsThisTrip += 1;
        const double roll = random();
        if (forcedPeek && id == world.floor.id) {
            const RoamEdge edge = *forcedPeek;
            // 演示：直接去偷看
            forcedPeek = std::nullopt;
            if (edge == RoamEdge::bottom) {
                surfaceID = std::nullopt;
                activity = Activity::peek(Peek(RoamEdge::bottom, 5));
            } else {
                activity = Activity::walk(edge == RoamEdge::left ? world.floor.minX - 60 * k : world.floor.maxX + 60 * k,
                                          false);
                pendingPeek = edge;
            }
            return;
        }
        // 刚跳下座位：多半先走远一段再说，不然总在键盘边上打转
        const bool free = forcedHops == 0 && !forcedNap;
        if(allowsTricks && free && stepsThisTrip==2 && here.contains(pos.x,97*k*artMagnification)
            && world.screenTop-pos.y>185*k*artMagnification) {
            activity=Activity::sit(trickDurations[nextTrick]);
            activity->trick=nextTrick;
            nextTrick=(nextTrick+1)%5;
            return;
        }
        if (free && stepsThisTrip == 1 && id == world.floor.id && random() < 0.7) {
            // Swift 里参数从左到右求值：先挑目的地，再掷要不要狂奔
            const float toX = exploreTarget(here, k);
            const bool run = random() < zoomiesChance;
            activity = Activity::walk(toX, run);
            return;
        }
        // 打盹：一趟最多一次，先溜达过再睡；窗口顶上（高处）更想睡，闲得越久越困
        const bool onHighPlace = id != world.floor.id;
        const double napChance = (onHighPlace ? 0.35 : 0.16) * (world.keyIdle > 120 ? 1.7 : 1);
        if (forcedHops == 0 && (forcedNap || (!nappedThisTrip && stepsThisTrip > 1 && random() < napChance))) {
            const float hold =
                forcedNap ? 12.0f : 15 + static_cast<float>(random()) * (world.keyIdle > 120 ? 35.0f : 20.0f);
            forcedNap = false;
            nappedThisTrip = true;
            activity = Activity::nap(Nap(hold));
            return;
        }
        // 能跳过去的其他面：窗口顶就是一张张桌子，地面是最大的那张
        std::vector<std::pair<RoamSurface, Hop>> hops;
        for (const auto& target : world.surfaces()) {
            if (!(target.id != id && target.width() > 90 * k)) continue;
            if (const std::optional<Hop> hop = hopPlan(here, pos.x, target, k, static_cast<float>(random()))) {
                hops.emplace_back(target, *hop);
            }
        }
        const bool onWindow = id != world.floor.id;
        std::vector<std::pair<RoamSurface, Hop>> windowHops;
        for (const auto& h : hops) {
            if (h.first.id != world.floor.id) windowHops.push_back(h);
        }
        // 在窗口顶上：多半接着跳去别的窗口（桌子之间跳来跳去）；在地上：偶尔跳上窗口
        const double hopChance = onWindow ? (windowHops.empty() ? 0.3 : 0.6) : 0.35;
        if (forcedHops > 0 && !windowHops.empty()) {
            forcedHops -= 1;
            budget = std::max(budget, 1);
            const int count = static_cast<int>(windowHops.size());
            const auto& pick = windowHops[static_cast<size_t>(static_cast<int>(random() * static_cast<double>(count)) % count)];
            startHop(pick.second, here, pick.first, k, false);
            return;
        }
        // 窗口顶太高跳不上去：在地上时找一条窗框侧边爬上去（演示时一定爬）
        if (id == world.floor.id) {
            if (const std::optional<RoamWall> wall = climbTarget(here, world)) {
                if (forcedHops > 0 || random() < 0.3) {
                    startClimb(*wall, here, k);
                    return;
                }
            }
        }
        forcedHops = 0;
        if (roll < hopChance && !hops.empty()) {
            const auto& pool = onWindow && !windowHops.empty() ? windowHops : hops;
            const int count = static_cast<int>(pool.size());
            const auto& pick = pool[static_cast<size_t>(static_cast<int>(random() * static_cast<double>(count)) % count)];
            startHop(pick.second, here, pick.first, k, false);
            return;
        }
        const double other = random();
        if (other < 0.22) {
            activity = Activity::sit(3 + static_cast<float>(random() * 5));
            return;
        }
        // 在地上时偶尔躲到屏幕边外面偷看
        if (other < 0.52 && id == world.floor.id) {
            if (random() < 0.45) {
                surfaceID = std::nullopt;
                activity = Activity::peek(Peek(RoamEdge::bottom, 3.5f + static_cast<float>(random() * 2.5)));
            } else {
                // 左右随机挑一边：远的那边就一路走过去，顺便逛遍整个屏幕
                const RoamEdge edge = random() < 0.5 ? RoamEdge::left : RoamEdge::right;
                const float offX = edge == RoamEdge::left ? world.floor.minX - 60 * k : world.floor.maxX + 60 * k;
                activity = Activity::walk(offX, false);
                pendingPeek = edge;
            }
            return;
        }
        // 沿着脚下这张桌子溜达；在地上偶尔突然发疯狂奔一段（猫的 zoomies）
        const float toX = exploreTarget(here, k);
        const bool run = id == world.floor.id && random() < zoomiesChance;
        activity = Activity::walk(toX, run);
    }

    /// 溜达的目的地：离当前位置至少桌面宽度的三成，空间大的那一侧更容易被选中（往没去过的地方走）
    float screenClearance(const RoamSurface& floor, float k) const {
        return artMagnification > 1 ? std::min(floor.width()/2, 90*k*artMagnification) : 0;
    }

    float exploreTarget(const RoamSurface& here, float k) const {
        const float margin = 30 * k;
        float lo = here.minX + margin, hi = here.maxX - margin;
        if (artMagnification > 1 && lastFloor) {
            const float inset = screenClearance(*lastFloor,k);
            lo = std::max(lo, lastFloor->minX + inset);
            hi = std::min(hi, lastFloor->maxX - inset);
        }
        if (!(hi > lo)) return pos.x;
        const float minDist = (hi - lo) * 0.3f;
        const float leftRoom = std::max(0.0f, pos.x - minDist - lo);
        const float rightRoom = std::max(0.0f, hi - (pos.x + minDist));
        if (!(leftRoom + rightRoom > 1)) return lo + static_cast<float>(random()) * (hi - lo);
        const float pick = static_cast<float>(random()) * (leftRoom + rightRoom);
        return pick < leftRoom ? lo + pick : pos.x + minDist + (pick - leftRoom);
    }

    // MARK: Hopping

public:
    /// 能不能从 here（站在 x 附近）跳到 target。
    /// 上下叠着的两张桌子在重叠的那段里起跳；左右分开的要走到桌边，跨过缝隙落到对面桌边。
    /// - jitter: 0...1，落点离桌边多远（让每次跳的落点不一样）
    std::optional<Hop> hopPlan(const RoamSurface& here, float x, const RoamSurface& target, float k, float jitter) const {
        const float up = target.y - here.y;
        if (!(up <= maxJumpUp * k)) return std::nullopt;
        const float lo = std::max(here.minX, target.minX);
        const float hi = std::min(here.maxX, target.maxX);
        if (hi - lo >= 50 * k) {
            // 同一高度又左右重叠：其实是同一张桌子，不用跳
            if (!(std::fabs(up) > 30 * k)) return std::nullopt;
            const float launch = std::min(std::max(x, lo + 20 * k), hi - 20 * k);
            const float land =
                std::min(std::max(launch + (jitter * 2 - 1) * 90 * k, target.minX + 30 * k), target.maxX - 30 * k);
            return Hop{launch, land};
        }
        const bool toRight = target.minX + target.maxX > here.minX + here.maxX;
        const float launch = toRight ? here.maxX - 14 * k : here.minX + 14 * k;
        const float inset = (30 + jitter * 70) * k;
        const float land = toRight ? std::min(target.minX + inset, target.maxX - 20 * k)
                                   : std::max(target.maxX - inset, target.minX + 20 * k);
        if (!(std::fabs(land - launch) <= maxJumpDX * k)) return std::nullopt;
        return Hop{launch, land};
    }

private:
    /// 先走到起跳点（桌边），蹲下瞄准再跳。跨大缝之前多蹲一会儿
    void startHop(const Hop& hop, const RoamSurface& here, const RoamSurface& target, float k, bool run) {
        const Jump jump = makeJump(Pt{hop.launchX, here.y}, Pt{hop.landX, target.y}, target.id, k);
        const float aim = run ? 0.12f : (std::fabs(hop.landX - hop.launchX) > 150 * k ? 0.55f : 0.28f);
        if (std::fabs(hop.launchX - pos.x) > 1) {
            activity = Activity::walk(hop.launchX, run);
            pendingJump = jump;
            pendingAim = aim;
        } else {
            activity = Activity::crouch(0, aim, jump);
        }
    }

    /// 站在 surface 上能不能一跳回到座位；能的话在哪起跳
    std::optional<float> seatLaunchX(const RoamSurface& surface, const RoamWorld& world) const {
        const float k = world.scale;
        const Pt seat = world.seat;
        const float launch = std::min(std::max(seat.x, surface.minX + 20 * k), surface.maxX - 20 * k);
        if (!(std::fabs(seat.x - launch) <= maxJumpDX * k * 0.6f && seat.y - surface.y <= maxJumpUp * k)) {
            return std::nullopt;
        }
        return launch;
    }

    /// 回家路线：只踩窗口顶，最多跳几下能到一个够得着座位的窗口。返回第一跳；找不到返回 nil（那就先下地）
    std::optional<std::pair<RoamSurface, Hop>> nextHopHome(const RoamSurface& here, float x,
                                                           const RoamWorld& world) const {
        return nextHop(here, x, world, [&](const RoamSurface& s) { return seatLaunchX(s, world).has_value(); });
    }

    /// 只踩窗口顶，最多跳 4 下到达满足 isGoal 的那张桌子：返回第一跳
    std::optional<std::pair<RoamSurface, Hop>> nextHop(const RoamSurface& here, float x, const RoamWorld& world,
                                                       const std::function<bool(const RoamSurface&)>& isGoal) const {
        const float k = world.scale;
        std::vector<RoamSurface> tops;
        for (const auto& top : world.windowTops) {
            if (top.width() > 90 * k) tops.push_back(top);
        }
        // 广度优先：(当前面, 落脚 x, 第一跳)
        struct Node {
            RoamSurface surface;
            float at;
            std::optional<std::pair<RoamSurface, Hop>> first;
        };
        std::vector<Node> frontier = {Node{here, x, std::nullopt}};
        std::unordered_set<int> seen = {here.id};
        for (int depth = 0; depth < 4; ++depth) {
            std::vector<Node> next;
            for (const Node& node : frontier) {
                for (const auto& target : tops) {
                    if (seen.count(target.id) > 0) continue;
                    const std::optional<Hop> hop = hopPlan(node.surface, node.at, target, k, 0.5f);
                    if (!hop) continue;
                    const std::pair<RoamSurface, Hop> firstHop = node.first.value_or(std::make_pair(target, *hop));
                    if (isGoal(target)) return firstHop;
                    seen.insert(target.id);
                    next.push_back(Node{target, hop->landX, firstHop});
                }
            }
            if (next.empty()) break;
            frontier = next;
        }
        return std::nullopt;
    }

    /// 走到起跳点之后要接的那一跳
    std::optional<Jump> pendingJump;
    /// 起跳前蹲多久（瞄准）
    float pendingAim = 0.26f;

    void beginReturn(const RoamWorld& world, bool run) {
        releaseTrinket();
        delivering = false;
        if (activity == Activity::sign()) activity = std::nullopt;
        returning = true;
        returningUrgently = returningUrgently || run;
        budget = 0;
        // 正在跳的那一下让它跳完，落地后再规划
        if (is(Activity::Kind::jump)) return;
        if (is(Activity::Kind::pounce)) return;
        endPlay();
        pendingClimb = std::nullopt;
        if (is(Activity::Kind::climb)) {
            // 爬到一半要回家：松爪跳下来
            surfaceID = std::nullopt;
            activity = Activity::fall(0);
            return;
        }
        if (is(Activity::Kind::fall)) return;
        if (is(Activity::Kind::carried)) return;
        if (is(Activity::Kind::nap)) {
            // 在睡觉：醒过来（被吵醒的话一激灵），醒透了再回家
            Nap n = activity->napState;
            n.wakeNow(run);
            activity = Activity::nap(n);
            return;
        }
        if (is(Activity::Kind::peek)) {
            // 正在偷看：别再看了，马上缩回去，缩回来之后再回家
            Peek p = activity->peekState;
            const float hideAt = p.start() + Peek::revealTime;
            p.hold = std::min(p.hold, std::max(0.0f, p.t - hideAt));
            activity = Activity::peek(p);
            return;
        }
        pendingJump = std::nullopt;
        pendingPeek = std::nullopt;
        planReturnStep(world, run);
    }

    // MARK: Peek

    void startSidePeek(RoamEdge edge, const RoamWorld& world) {
        const float k = world.scale;
        const RoamSurface floor = world.floor;
        // 探头的高度：地面以上、菜单栏以下的随便一个位置
        const float room = std::max(0.0f, world.screenTop - floor.y - 260 * k);
        const float y = floor.y + 70 * k + static_cast<float>(random()) * std::min(room, 360 * k);
        pos = Pt{edge == RoamEdge::left ? floor.minX : floor.maxX, y};
        facing = edge == RoamEdge::left ? 1.0f : -1.0f;
        turnScale = facing;
        surfaceID = std::nullopt;
        activity = Activity::peek(Peek(edge, 3.5f + static_cast<float>(random() * 2.5)));
    }

    /// 偷看完：底边 → 从下面跳回地面；侧边 → 从那条边走回屏幕里
    void finishPeek(const Peek& p, const RoamWorld& world) {
        const float k = world.scale;
        const RoamSurface floor = world.floor;
        switch (p.edge) {
            case RoamEdge::bottom: {
                const float x = std::min(std::max(pos.x, floor.minX + 30 * k), floor.maxX - 30 * k);
                const Pt from{x, floor.y - 70 * k};
                activity = Activity::jump(Jump(from, Pt{x, floor.y}, 0.42f, 26 * k, floor.id));
                pos = from;
                break;
            }
            case RoamEdge::left:
            case RoamEdge::right: {
                const bool left = p.edge == RoamEdge::left;
                pos = Pt{left ? floor.minX - 50 * k : floor.maxX + 50 * k, floor.y};
                surfaceID = floor.id;
                facing = left ? 1.0f : -1.0f;
                turnScale = facing;
                activity = Activity::walk(left ? floor.minX + 120 * k : floor.maxX - 120 * k, returningUrgently);
                break;
            }
        }
    }

    /// 回家的下一步：够得着座位就直接跳回去；否则先跳到地上，再走到座位旁边起跳
    void planReturnStep(const RoamWorld& world, bool run) {
        const float k = world.scale;
        pendingJump = std::nullopt;
        const Pt seat = world.seat;
        const float dx = std::fabs(seat.x - pos.x);
        const float up = seat.y - pos.y;
        // 在地上走到座位旁边了，哪怕座位很高也一个大跳跳回去（不然会原地踏步）
        const bool onFloorNearSeat = surfaceID == std::optional<int>(world.floor.id) && dx <= maxJumpDX * k * 0.45f;
        if (dx <= maxJumpDX * k * 0.6f && (up <= maxJumpUp * k || onFloorNearSeat)) {
            activity = Activity::crouch(0, run ? 0.12f : 0.25f, makeJump(pos, seat, std::nullopt, k));
            return;
        }
        if (surfaceID && *surfaceID != world.floor.id) {
            if (const std::optional<RoamSurface> here = world.surface(*surfaceID)) {
                // 在窗口顶上：这张桌子够得着座位就走到桌边跳回去；不然顺着别的窗口一路跳回去
                if (const std::optional<float> launch = seatLaunchX(*here, world)) {
                    const Jump jump = makeJump(Pt{*launch, here->y}, seat, std::nullopt, k);
                    if (std::fabs(*launch - pos.x) > 1) {
                        activity = Activity::walk(*launch, run);
                        pendingJump = jump;
                        pendingAim = run ? 0.12f : 0.25f;
                    } else {
                        activity = Activity::crouch(0, run ? 0.12f : 0.25f, jump);
                    }
                    return;
                }
                if (const auto next = nextHopHome(*here, pos.x, world)) {
                    startHop(next->second, *here, next->first, k, run);
                    return;
                }
            }
        }
        if (surfaceID != std::optional<int>(world.floor.id)) {
            // 先跳到地上
            const RoamSurface floor = world.floor;
            const float downX =
                std::min(std::max(pos.x + (seat.x > pos.x ? 60.0f : -60.0f) * k, floor.minX + 20 * k), floor.maxX - 20 * k);
            const Pt to{downX, floor.y};
            activity = Activity::crouch(0, 0.12f, makeJump(pos, to, world.floor.id, k));
            return;
        }
        // 座位在别的屏幕上：跑到这块屏幕靠座位那边的边上，一个大跳跳回去
        if (!world.floor.contains(seat.x)) {
            const RoamSurface floor = world.floor;
            const float edgeX = seat.x > floor.maxX ? floor.maxX - 40 * k : floor.minX + 40 * k;
            const Jump leap = makeLeap(Pt{edgeX, floor.y}, seat, std::nullopt, k);
            if (std::fabs(edgeX - pos.x) > 3 * k) {
                activity = Activity::walk(edgeX, true);
                pendingJump = leap;
                pendingAim = 0.2f;
            } else {
                activity = Activity::crouch(0, 0.2f, leap);
            }
            return;
        }
        // 在地上：走到座位水平距离够得着的地方
        const float approach = seat.x + (pos.x < seat.x ? -1.0f : 1.0f) * std::min(dx, maxJumpDX * k * 0.4f);
        activity = Activity::walk(approach, run);
    }

    Jump makeJump(Pt from, Pt to, std::optional<int> surface, float k) const {
        const float dist = std::hypot(to.x - from.x, to.y - from.y);
        const float duration = std::min(0.85f, std::max(0.38f, 0.3f + dist / (900 * k)));
        return Jump(from, to, duration, (28 + std::min(60.0f, dist * 0.12f)) * k, surface);
    }

    /// 跨屏的大跳：比平常的跳慢一点、弧线高一点，看得清是飞过去的
    Jump makeLeap(Pt from, Pt destination, std::optional<int> surface, float scale) const {
        const float dist = std::hypot(destination.x - from.x, destination.y - from.y);
        const float duration = std::min(1.4f, std::max(0.6f, 0.35f + dist / (1600 * scale)));
        return Jump(from, destination, duration, (90 + std::min(160.0f, dist * 0.08f)) * scale, surface);
    }

    void arriveHome() {
        releaseTrinket();
        isHome = true;
        currentSpeed = 0;
        runBlend = 0;
        moveBlend = 0;
        snowWalk = 0;
        snowTrip = 0;
        returning = false;
        returningUrgently = false;
        activity = std::nullopt;
        surfaceID = std::nullopt;
        pendingJump = std::nullopt;
        pendingPeek = std::nullopt;
        forcedNap = false;
        forcedHops = 0;
        playSession = false;
        resumeStalk = false;
        pendingClimb = std::nullopt;
        wallJumpClimb = std::nullopt;
        delivering = false;
        // 开会被叫回来的：会开完了，在家里重新看一眼番茄钟还在不在
        keepingCompany = false;
        kicking = false;
        visiting = false;
        romping = false;
        rompSitNext = false;
        rompFleeNext = false;
        rompFleeing = false;
        greetingSit = false;
        cooldown = 60 + static_cast<float>(random() * 60);
        checkTimer = 5;
    }
};

}  // namespace coolcat
