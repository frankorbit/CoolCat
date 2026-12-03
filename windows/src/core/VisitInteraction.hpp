#pragma once
// 串门时主人家对客人猫做的事：Sources/VisitInteraction.swift 逐段翻译（纯逻辑）。
// 事件（原始值走网络）、客人猫演的反应、拴绳、这一帧画成什么样、自家猫记仇记恩。
// Swift 里挂在类型上的 static func（VisitEvent.homecoming）照 FightInjuryDescribe 的写法变成「类型名 + 方法名」的自由函数；
// 实例的计算属性 / 方法（isReaction、menuTitle、guestNotice）变成以枚举值为第一个参数的自由函数。
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <optional>
#include <string>
#include <tuple>
#include <unordered_map>
#include <vector>
#include "CatRoam.hpp"
#include "Geometry.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Events

/// 主人家对客人猫做的事（右键客人猫的菜单）。原始值走网络，只加不改
enum class VisitEvent {
    /// 揍一拳：眼冒金星，缓过来就哭着跑回家
    hit,
    /// 揪尾巴：炸毛跳起来，甩一甩接着玩
    bully,
    /// 喂小鱼干：坐下吃完，多待一会儿
    feed,
    /// 拴起来：原地挣扎，最多 10 分钟
    leash,
    /// 绳子松开了（主人家解开、到点了、开会了）
    unleash,
};

inline const char* rawValue(VisitEvent v) {
    switch (v) {
        case VisitEvent::hit: return "hit";
        case VisitEvent::bully: return "bully";
        case VisitEvent::feed: return "feed";
        case VisitEvent::leash: return "leash";
        case VisitEvent::unleash: return "unleash";
    }
    return "hit";
}

inline const std::vector<VisitEvent>& VisitEventAllCases() {
    static const std::vector<VisitEvent> all = {VisitEvent::hit, VisitEvent::bully, VisitEvent::feed,
                                                VisitEvent::leash, VisitEvent::unleash};
    return all;
}

inline std::optional<VisitEvent> VisitEventFromRaw(const std::string& raw) {
    for (VisitEvent event : VisitEventAllCases()) {
        if (raw == rawValue(event)) return event;
    }
    return std::nullopt;
}

/// 演一段的动作（拴 / 解开不算，它们是持续状态）
inline bool isReaction(VisitEvent v) { return v == VisitEvent::hit || v == VisitEvent::bully || v == VisitEvent::feed; }

/// 主人家这边菜单上的字
inline std::string menuTitle(VisitEvent v) {
    switch (v) {
        case VisitEvent::hit: return "👊 揍一拳";
        case VisitEvent::bully: return "😈 揪尾巴";
        case VisitEvent::feed: return "🐟 喂小鱼干";
        case VisitEvent::leash: return "🪢 拴起来（最多 10 分钟）";
        case VisitEvent::unleash: return "🪢 解开绳子";
    }
    return "";
}

/// VisitEvent.homecoming(after:host:)：客人那边，猫回到家时的提示（最后遇到的是什么）
inline std::string VisitEventHomecoming(VisitEvent event, const std::string& host) {
    switch (event) {
        case VisitEvent::hit: return "😿 挨了一拳，哭着从「" + host + "」家跑回来了";
        case VisitEvent::bully: return "😾 被「" + host + "」揪了尾巴，气鼓鼓地回来了";
        case VisitEvent::feed: return "😋 在「" + host + "」家吃了小鱼干，心满意足地回来了";
        case VisitEvent::leash:
        case VisitEvent::unleash: return "🪢 被「" + host + "」拴了一会儿，终于跑回来了";
    }
    return "";
}

/// 客人那边（猫的主人）收到的提示
inline std::string guestNotice(VisitEvent v, const std::string& host) {
    switch (v) {
        case VisitEvent::hit: return "👊 你家猫在「" + host + "」家挨了一拳 😿";
        case VisitEvent::bully: return "😈 「" + host + "」揪了你家猫的尾巴";
        case VisitEvent::feed: return "🐟 「" + host + "」喂了你家猫一条小鱼干";
        case VisitEvent::leash: return "🪢 你家猫被「" + host + "」拴起来了！最多 10 分钟";
        case VisitEvent::unleash: return "🪢 「" + host + "」家的绳子松开了";
    }
    return "";
}

// MARK: - Reaction

/// 客人猫正在演的一段反应（挨揍、炸毛、吃鱼）。演的时候漫游暂停，画面由这里接管
struct VisitorReaction {
    VisitEvent event = VisitEvent::hit;
    double start = 0;

    static double duration(VisitEvent event) {
        switch (event) {
            case VisitEvent::hit: return 1.8;
            case VisitEvent::bully: return 1.4;
            case VisitEvent::feed: return 3.6;
            case VisitEvent::leash:
            case VisitEvent::unleash: return 0;
        }
        return 0;
    }

    float progress(double now) const {
        const double total = duration(event);
        if (!(total > 0)) return 1;
        return static_cast<float>(std::min(1.0, std::max(0.0, (now - start) / total)));
    }

    bool isDone(double now) const { return now - start >= duration(event); }

    /// 吃一条小鱼干多待多久、最多多待多久（两边都照这个算，主人家留得住、客人那边也不会提前把猫叫回去）
    static constexpr double feedStay = 30;
    static constexpr double feedStayCap = 60;

    /// 已经多待了 already，再吃一条还能多待多久
    static double extraStay(double already) { return std::min(feedStay, std::max(0.0, feedStayCap - already)); }

    friend bool operator==(const VisitorReaction& a, const VisitorReaction& b) {
        return a.event == b.event && a.start == b.start;
    }
    friend bool operator!=(const VisitorReaction& a, const VisitorReaction& b) { return !(a == b); }
};

// MARK: - Leash

/// 拴在地上（或窗口顶上）的一根小木桩：客人猫绕着它来回挣扎
struct VisitorLeash {
    /// 木桩在哪（屏幕坐标，脚底那一层）
    Pt stake;
    /// 木桩钉在哪个面上（0 = 屏幕底边）：窗口挪了木桩跟着挪，窗口没了掉到底边
    int surfaceID = 0;
    double until = 0;
    /// 木桩两边各要留多宽（屏幕点）：绳子长度加半个爪子，挣扎到头脚也还踩在面上
    float room = 0;

    /// 最多拴多久
    static constexpr double maxDuration = 600;
    /// 绳子多长（侧身小猫画布单位）：比半个猫身长，走到头时木桩露在身子外面
    static constexpr float reach = 62;
    /// 挣扎到头时脚离面的边缘至少还留多少（画布单位）
    static constexpr float footMargin = 14;

    /// - unit: 一个画布单位是多少屏幕点（小猫缩放 × 侧身小猫的放大）
    VisitorLeash(Pt stake, int surfaceID, double until, float unit)
        : stake(stake), surfaceID(surfaceID), until(until), room((reach + footMargin) * unit) {}

    double remaining(double now) const { return std::max(0.0, until - now); }

    /// 挣扎的一瞬间：离木桩多远（画布单位，正 = 在木桩右边）、朝向、是在走还是在拽
    struct Struggle {
        float offset = 0;
        float facing = 1;
        bool pulling = false;
    };

    /// 挣扎的样子：沿着绳子来回走，走到头拽一下（停住、身子往外倾）
    Struggle struggle(float time) const {
        // 一个来回 4 秒：-1...1 的三角波，头尾各停一下当作拽绳子
        const float cycle = std::fmod(time / 4, 1.0f);
        const float wave = cycle < 0.5f ? cycle * 4 - 1 : 3 - cycle * 4;
        const float clamped = std::max(-1.0f, std::min(1.0f, wave * 1.25f));
        const bool pulling = std::fabs(wave * 1.25f) >= 1;
        // 往右走（前半个来回）朝右；拽的时候脸冲外面使劲
        const float facing = pulling ? (clamped > 0 ? 1.0f : -1.0f) : (cycle < 0.5f ? 1.0f : -1.0f);
        return Struggle{clamped * reach, facing, pulling};
    }

    /// 窗口挪了 / 没了：木桩跟着那个面走，往里挪到两边都留够挣扎的地方（别走到半空、走出屏幕）；
    /// 面没了、或者窄得留不够，掉到底边
    void follow(const std::vector<RoamSurface>& surfaces, const RoamSurface& floor) {
        auto it = std::find_if(surfaces.begin(), surfaces.end(),
                               [&](const RoamSurface& surface) { return surface.id == surfaceID; });
        if (it != surfaces.end() && it->contains(stake.x) && it->width() >= room * 2) {
            stake = Pt{std::min(std::max(stake.x, it->minX + room), it->maxX - room), it->y};
            return;
        }
        surfaceID = floor.id;
        stake = Pt{std::min(std::max(stake.x, floor.minX + room), floor.maxX - room), floor.y};
    }

    /// 名字牌上的倒计时：「9:32」
    static std::string countdown(double seconds) {
        const int total = static_cast<int>(std::ceil(seconds));
        char text[32];
        std::snprintf(text, sizeof(text), "%d:%02d", total / 60, total % 60);
        return text;
    }
};

// MARK: - Look

/// 客人猫身上的特效（画在猫上面）。Swift 里是带关联值的枚举
struct VisitorEffect {
    enum class Kind {
        /// 眼冒金星（进度 0...1）
        stars,
        /// 气鼓鼓（头上一个怒气符号）
        anger,
        /// 木桩在猫的哪边（画布单位，相对脚底）、绳子拽紧了没有
        leash,
        /// 打架对峙：背毛竖起来
        hackles,
        /// 打输了：眼角挂一滴泪
        tear,
        /// 打赢了：身边冒小星星
        victory,
    };

    Kind kind = Kind::hackles;
    /// stars / anger 的进度
    float progress = 0;
    /// leash 的 stakeOffset、taut
    float stakeOffset = 0;
    bool taut = false;

    static VisitorEffect stars(float progress) { return {Kind::stars, progress, 0, false}; }
    static VisitorEffect anger(float progress) { return {Kind::anger, progress, 0, false}; }
    static VisitorEffect leash(float stakeOffset, bool taut) { return {Kind::leash, 0, stakeOffset, taut}; }
    static VisitorEffect hackles() { return {Kind::hackles, 0, 0, false}; }
    static VisitorEffect tear() { return {Kind::tear, 0, 0, false}; }
    static VisitorEffect victory() { return {Kind::victory, 0, 0, false}; }

    friend bool operator==(const VisitorEffect& a, const VisitorEffect& b) {
        if (a.kind != b.kind) return false;
        switch (a.kind) {
            case Kind::stars:
            case Kind::anger: return a.progress == b.progress;
            case Kind::leash: return a.stakeOffset == b.stakeOffset && a.taut == b.taut;
            case Kind::hackles:
            case Kind::tear:
            case Kind::victory: return true;
        }
        return true;
    }
    friend bool operator!=(const VisitorEffect& a, const VisitorEffect& b) { return !(a == b); }
};

/// 有反应 / 拴着时，客人猫这一帧画成什么样：覆盖漫游给的姿势
struct VisitorLook {
    RoamPose pose = RoamPose::stand;
    float facing = 1;
    /// 脚底离基准点多远（画布单位）：横着是挣扎时离木桩的距离，竖着是炸毛跳起来的高度
    Pt offset{};
    float phase = 0;
    /// 跳起来的进度 0...1（炸毛时）
    float air = 0;
    float shake = 0;
    float crouch = 0;
    std::optional<float> feedAge = std::nullopt;
    std::vector<VisitorEffect> effects;
    /// 整只不画（扭打时两只猫都裹在烟尘里）
    bool hidden = false;

    /// 拴着的时候被揍 / 喂：就在木桩旁边演（木桩露在身子外面）
    static constexpr float besideStake = 62;

    /// 这一帧怎么画
    /// - reaction: 正在演的反应（nil = 没有）
    /// - leash: 拴着（nil = 没拴）
    /// - facing: 漫游里本来朝哪边（没拴着时演反应不转身）
    static std::optional<VisitorLook> make(const std::optional<VisitorReaction>& reaction,
                                           const std::optional<VisitorLeash>& leash, float facing, double now,
                                           float time) {
        VisitorLook look;
        if (reaction) {
            look = reactionLook(*reaction, !leash ? facing : -1.0f, now);
            if (leash) {
                look.offset.x = besideStake;
                look.effects.push_back(VisitorEffect::leash(-besideStake, false));
            }
            return look;
        }
        if (!leash) return std::nullopt;
        const VisitorLeash::Struggle move = leash->struggle(time);
        look.pose = move.pulling ? RoamPose::stand : RoamPose::walk;
        look.facing = move.facing;
        look.offset = Pt{move.offset, 0};
        look.phase = move.pulling ? 0 : time * 9;
        look.effects = {VisitorEffect::leash(-move.offset, move.pulling)};
        return look;
    }

    // Swift 里是 private static
    static VisitorLook reactionLook(const VisitorReaction& reaction, float facing, double now) {
        const float progress = reaction.progress(now);
        VisitorLook look;
        look.facing = facing;
        switch (reaction.event) {
            case VisitEvent::hit:
                // 一拳下去压低身子、耳朵往后贴，冒金星
                look.pose = RoamPose::stalk;
                look.effects = {VisitorEffect::stars(progress)};
                return look;
            case VisitEvent::bully:
                // 前 40% 炸毛跳起来，后面落地甩一甩
                if (progress < 0.4f) {
                    const float hop = std::sin(progress / 0.4f * kPi) * 22;
                    look.pose = RoamPose::air;
                    look.offset = Pt{0, hop};
                    look.air = progress / 0.4f;
                    look.effects = {VisitorEffect::anger(progress)};
                    return look;
                }
                look.pose = RoamPose::bodyShake;
                look.shake = (progress - 0.4f) / 0.6f;
                look.effects = {VisitorEffect::anger(progress)};
                return look;
            case VisitEvent::feed: {
                const float age = progress * static_cast<float>(VisitorReaction::duration(VisitEvent::feed));
                look.pose = RoamPose::sit;
                look.feedAge = age;
                return look;
            }
            case VisitEvent::leash:
            case VisitEvent::unleash:
                look.pose = RoamPose::sit;
                return look;
        }
        return look;
    }

    friend bool operator==(const VisitorLook& a, const VisitorLook& b) {
        return a.pose == b.pose && a.facing == b.facing && a.offset.x == b.offset.x && a.offset.y == b.offset.y &&
               a.phase == b.phase && a.air == b.air && a.shake == b.shake && a.crouch == b.crouch &&
               a.feedAge == b.feedAge && a.effects == b.effects && a.hidden == b.hidden;
    }
    friend bool operator!=(const VisitorLook& a, const VisitorLook& b) { return !(a == b); }
};

// MARK: - Memory

/// 自家猫记仇记恩：在谁家挨揍、被欺负、被拴，一小时内不太爱去；被喂过小鱼干就更爱去（喂一条也就原谅了）。
/// 只在内存里，退出就忘
struct VisitMemory {
    struct Feeling {
        /// 记仇到什么时候
        std::optional<Date> grudgeUntil;
        /// 吃过几条小鱼干
        int fish = 0;
        /// 那位同事的猫叫什么（菜单里的小本本用；按编号记，名字可能会变）
        std::optional<std::string> name;

        friend bool operator==(const Feeling& a, const Feeling& b) {
            return a.grudgeUntil == b.grudgeUntil && a.fish == b.fish && a.name == b.name;
        }
        friend bool operator!=(const Feeling& a, const Feeling& b) { return !(a == b); }
    };

    /// 按同事的名字记。Swift 里是 private(set)：只在本类里写
    std::unordered_map<std::string, Feeling> feelings;
    /// 记仇记多久
    static constexpr double grudgeSpan = 3600;
    /// 记仇时还想去的意愿（正常是 1）
    static constexpr double grudgeWeight = 0.15;
    /// 每条小鱼干多加的意愿、最多算几条
    static constexpr double fishWeight = 0.75;
    static constexpr int fishCap = 4;

    void record(VisitEvent event, const std::string& host, const std::optional<std::string>& name, Date date) {
        auto found = feelings.find(host);
        Feeling feeling = found != feelings.end() ? found->second : Feeling{};
        if (name) feeling.name = *name;
        switch (event) {
            case VisitEvent::hit:
            case VisitEvent::bully:
            case VisitEvent::leash: feeling.grudgeUntil = date + grudgeSpan; break;
            case VisitEvent::feed:
                feeling.fish += 1;
                feeling.grudgeUntil = std::nullopt;
                break;
            case VisitEvent::unleash: return;
        }
        feelings[host] = feeling;
    }

    void record(VisitEvent event, const std::string& host, Date date) { record(event, host, std::nullopt, date); }

    bool isHolding(const std::string& host, Date date) const {
        auto found = feelings.find(host);
        if (found == feelings.end() || !found->second.grudgeUntil) return false;
        return *found->second.grudgeUntil > date;
    }

    /// 想去这家的意愿：1 = 正常
    double weight(const std::string& host, Date date) const {
        auto found = feelings.find(host);
        const Feeling feeling = found != feelings.end() ? found->second : Feeling{};
        const double fond = 1 + static_cast<double>(std::min(feeling.fish, fishCap)) * fishWeight;
        return isHolding(host, date) ? grudgeWeight : fond;
    }

    /// 自己挑一家去串门：按意愿抽。意愿合起来不到「每家 1」的部分算「不想去，在家待着」（nil）
    /// - roll: 0..<1 的随机数
    std::optional<std::string> pick(const std::vector<std::string>& hosts, Date date, double roll) const {
        std::vector<double> weights;
        weights.reserve(hosts.size());
        for (const std::string& host : hosts) weights.push_back(weight(host, date));
        double total = 0;
        for (double w : weights) total += w;
        double target = roll * std::max(total, static_cast<double>(hosts.size()));
        for (size_t i = 0; i < hosts.size(); ++i) {
            if (target < weights[i]) return hosts[i];
            target -= weights[i];
        }
        return std::nullopt;
    }

    /// 小本本里的一位同事：记着仇还要气几分钟、吃过几条鱼、想去这家的劲头
    struct Friend {
        std::string host;
        std::string name;
        /// 还要气几分钟（nil = 没在记仇）
        std::optional<int> grudgeMinutes;
        int fish = 0;
        /// 想去这家的劲头（1 = 正常）
        double urge = 1;

        friend bool operator==(const Friend& a, const Friend& b) {
            return a.host == b.host && a.name == b.name && a.grudgeMinutes == b.grudgeMinutes && a.fish == b.fish &&
                   a.urge == b.urge;
        }
        friend bool operator!=(const Friend& a, const Friend& b) { return !(a == b); }
    };

    /// 记着仇的、吃过鱼的同事（仇消了、也没吃过鱼的不算），记仇的在前、再按名字排
    std::vector<Friend> friends(Date date) const {
        std::vector<Friend> out;
        for (const auto& [host, feeling] : feelings) {
            std::optional<int> grudge;
            if (feeling.grudgeUntil && *feeling.grudgeUntil > date) {
                grudge = std::max(1, static_cast<int>(std::ceil((*feeling.grudgeUntil - date) / 60)));
            }
            if (!grudge && feeling.fish <= 0) continue;
            out.push_back(Friend{host, feeling.name.value_or("某位同事"), grudge, feeling.fish, weight(host, date)});
        }
        std::sort(out.begin(), out.end(), [](const Friend& a, const Friend& b) {
            return std::make_tuple(a.grudgeMinutes ? 0 : 1, a.name) < std::make_tuple(b.grudgeMinutes ? 0 : 1, b.name);
        });
        return out;
    }

    /// 小本本里的一行文字（测试、无障碍描述用）
    std::vector<std::string> entries(Date date) const {
        std::vector<std::string> out;
        for (const Friend& item : friends(date)) {
            const int urge = static_cast<int>(std::round(item.urge * 100));
            if (item.grudgeMinutes) {
                const std::string fish =
                    item.fish > 0 ? "，吃过的 " + std::to_string(item.fish) + " 条鱼也不管用" : "";
                out.push_back("😾 记恨「" + item.name + "」：还要气 " + std::to_string(*item.grudgeMinutes) + " 分钟" +
                              fish + "（想去的劲头 " + std::to_string(urge) + "%）");
                continue;
            }
            out.push_back("🐟 「" + item.name + "」喂过 " + std::to_string(item.fish) + " 条小鱼干，更爱去了（想去的劲头 " +
                          std::to_string(urge) + "%）");
        }
        return out;
    }

    /// 菜单里名字后面的小标记：😾 记仇中、🐟×2 吃过鱼
    std::string badge(const std::string& host, Date date) const {
        if (isHolding(host, date)) return " 😾";
        auto found = feelings.find(host);
        const int fish = found != feelings.end() ? found->second.fish : 0;
        return fish > 0 ? " 🐟×" + std::to_string(fish) : "";
    }

    friend bool operator==(const VisitMemory& a, const VisitMemory& b) { return a.feelings == b.feelings; }
    friend bool operator!=(const VisitMemory& a, const VisitMemory& b) { return !(a == b); }
};

}  // namespace coolcat
