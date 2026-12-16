#pragma once

// 对应 Sources/ArenaScript.swift：八角笼约架的剧本，只由种子和谁赢算出来，两边屏幕各演各的、演的是同一场。
// 随机数的取用顺序、伤害分配和 Swift 一模一样（tests/combat 的指纹 Windows 也要对得上）
//
//     0.0  升台（剧本时间）          1.0  两只猫跳进笼子      2.2  亮相（名字、战斗力、VS）
//     3.4  对峙                  4.4  三个回合：第 1、3 回合一拳一拳对打，第 2 回合滚成一团烟尘
//     12.2 K.O.（输的被打飞）    13.8 结果（涨跌）        17.0 笼子升走          17.8 散场
//
// 准备时间（prep，两边都认得围观时 10 秒）：亮相演完先定格在亮相上，倒数 prep 秒给同事们押注，之后整条时间线往后挪 prep 秒。
// 剧本里的时间都按没有准备时间算：客户端先用 playbackTime 把开场时间换成剧本时间
//
// 坐标：x 是笼子地面上的位置（−1 左边笼壁 … 1 右边笼壁，发起方在左），lift 是离地多高（笼子地面宽的一半为 1）

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "CatRoam.hpp"
#include "FightBrawlFX.hpp"

namespace coolcat {

struct ArenaScript {
    enum class Side { challenger, challenged };
    static Side other(Side side) { return side == Side::challenger ? Side::challenged : Side::challenger; }

    enum class Phase { descend, entrance, intro, faceOff, rounds, knockout, result, lift, over };

    /// 一拳
    struct Strike {
        double time = 0;
        Side attacker = Side::challenger;
        int damage = 0;
        bool heavy = false;
        /// 在烟尘里打的（看不见出拳，只掉血）
        bool inCloud = false;
        std::string label;
        bool operator==(const Strike& o) const {
            return time == o.time && attacker == o.attacker && damage == o.damage && heavy == o.heavy &&
                   inCloud == o.inCloud && label == o.label;
        }
    };

    /// 猫身上冒什么
    struct Effect {
        enum class Kind { hackles, anger, stars, victory, tear };
        Kind kind = Kind::hackles;
        float progress = 0;
        bool operator==(const Effect& o) const { return kind == o.kind && progress == o.progress; }
    };

    /// 一只猫这一刻的样子
    struct Fighter {
        float x = 0;
        float lift = 0;
        RoamPose pose = RoamPose::stand;
        float facing = 1;
        float crouch = 0;
        float shake = 0;
        std::vector<Effect> effects;
        bool hidden = false;
    };

    static constexpr double descendEnd = 1.0;
    static constexpr double entranceEnd = 2.2;
    static constexpr double introEnd = 3.4;
    static constexpr double faceOffEnd = 4.4;
    static constexpr double roundLength = 2.6;
    static constexpr int roundCount = 3;
    /// 每回合开头亮「第 N 回合」的时间
    static constexpr double bannerTime = 0.5;
    static constexpr double roundsEnd = faceOffEnd + roundLength * roundCount;
    static constexpr double knockoutEnd = roundsEnd + 1.6;
    static constexpr double resultEnd = knockoutEnd + 3.2;
    static constexpr double duration = resultEnd + 0.8;
    /// 烟尘回合（第 2 回合）
    static constexpr int cloudRound = 1;
    /// 站位：离笼子中间多远
    static constexpr float stance = 0.42f;
    /// 出拳冲到离中间多近
    static constexpr float reach = 0.12f;

    /// 押注的准备时间上限（对方发来的再长也只认这么多）
    static constexpr double maxPrep = 15.0;

    int64_t seed = 0;
    bool challengerWins = false;
    /// 亮相后定格倒数多少秒（0 = 不停，旧版本对旧版本）
    double prep = 0;
    std::vector<Strike> strikes;
    // One marker per contact (three for claws), in the server's clock.
    struct Contact {
        int ms, target, hp;
        bool operator==(const Contact& o) const { return ms==o.ms && target==o.target && hp==o.hp; }
    };
    std::vector<Contact> contacts;
    struct Action { double start; std::string id; bool miss; };
    std::vector<Action> actions;
    std::vector<std::array<int,2>> rageAfter;
    std::vector<std::pair<int,int>> roundStarts;
    bool knockout = true;
    bool ranked() const { return !contacts.empty(); }
    double fightEnd() const { return ranked() ? contacts.back().ms/1000.0 + 0.28 : roundsEnd; }
    double verdictEnd() const { return fightEnd() + (knockout ? 1.6 : 0.0); }
    double awardEnd() const { return verdictEnd() + 3.2; }

    ArenaScript() = default;
    ArenaScript(int64_t seedValue, bool challengerWinsValue, double prepValue = 0)
        : seed(seedValue), challengerWins(challengerWinsValue),
          prep(std::min(maxPrep, std::max(0.0, std::isfinite(prepValue) ? prepValue : 0.0))),
          strikes(makeStrikes(seedValue, challengerWinsValue ? Side::challenger : Side::challenged)) {}

    bool operator==(const ArenaScript& o) const {
        return rageAfter == o.rageAfter && contacts == o.contacts && roundStarts == o.roundStarts && knockout == o.knockout && seed == o.seed && challengerWins == o.challengerWins && prep == o.prep && strikes == o.strikes;
    }

    // MARK: Prep

    /// 整场多长（含准备时间）
    // Same presentation clock as ArenaScript.swift. Wager deadlines stay on LAN time.
    static constexpr double openingEnd = 11.5;
    double hold() const { return std::max(0., betsClose() - 7.7); }
    double playbackDuration() const { return awardEnd() + 0.8 + openingEnd - faceOffEnd + hold(); }
    double openingTime(double raw) const {
        if (raw < 7.7 || raw >= 7.7 + hold()) return raw < 7.7 ? raw : raw - hold();
        return 7.7 + 0.38 * std::sin(4 * 3.141592653589793 * (raw - 7.7) / hold());
    }
    double playbackTime(double raw) const {
        double t = raw - (openingEnd + hold());
        if (t >= 0) return faceOffEnd + t;
        if (raw <= 7.7) return std::max(0.,raw)*introEnd/7.7;
        return introEnd + std::max(0.,raw-7.7-hold())/(openingEnd-7.7)*(faceOffEnd-introEnd);
    }

    double totalDuration() const { return awardEnd() + 0.8 + prep; }
    /// 押注截止（rawTime）：准备时间倒数完，开始对峙
    double betsClose() const { return introEnd + prep; }

    /// rawTime 换成剧本时间：准备时间里定格在亮相的最后一刻，之后往回挪 prep 秒
    double scriptTime(double rawTime) const {
        if (prep <= 0 || rawTime < introEnd - prepHold) return rawTime;
        if (rawTime < betsClose() - prepHold) return introEnd - prepHold;
        return rawTime - prep;
    }

    /// 准备时间还剩几秒（不在准备时间里 = nullopt）
    std::optional<double> prepRemaining(double rawTime) const {
        if (prep <= 0 || rawTime < introEnd || rawTime >= betsClose()) return std::nullopt;
        return betsClose() - rawTime;
    }

    /// 定格在亮相结束前这么一点（停在 intro 上：VS 还亮着、两只猫竖着毛对视）
    static constexpr double prepHold = 0.001;
    bool operator!=(const ArenaScript& o) const { return !(*this == o); }

    Side winner() const { return challengerWins ? Side::challenger : Side::challenged; }
    Side loser() const { return other(winner()); }

    // MARK: Timeline

    Phase phase(double time) const {
        if (time < descendEnd) return Phase::descend;
        if (time < entranceEnd) return Phase::entrance;
        if (time < introEnd) return Phase::intro;
        if (time < faceOffEnd) return Phase::faceOff;
        if (time < fightEnd()) return Phase::rounds;
        if (time < verdictEnd()) return Phase::knockout;
        if (time < awardEnd()) return Phase::result;
        if (time < awardEnd() + 0.8) return Phase::lift;
        return Phase::over;
    }

    static double roundStart(int index) { return faceOffEnd + roundLength * index; }

    struct Round {
        int index = 0;
        double age = 0;
    };

    /// 第几回合（0 起）、开打多久了
    std::optional<Round> round(double time) const {
        if (phase(time) != Phase::rounds) return std::nullopt;
        if (ranked()) {
            for (auto it=roundStarts.rbegin(); it!=roundStarts.rend(); ++it)
                if (it->second/1000.0 <= time) return Round{it->first-1,time-it->second/1000.0};
            return std::nullopt;
        }
        const int index = std::min(roundCount - 1, static_cast<int>((time - faceOffEnd) / roundLength));
        return Round{index, time - roundStart(index)};
    }

    /// 烟尘回合演到第几秒（不在烟尘里打 = nil）
    std::optional<double> cloudTime(double time) const {
        if (ranked()) return std::nullopt;
        const double start = roundStart(cloudRound) + bannerTime;
        const double end = roundStart(cloudRound + 1);
        if (time >= start && time < end) return time - start;
        return std::nullopt;
    }

    static double cloudDuration() { return roundLength - bannerTime; }

    /// 血量 0…100：挨一拳 0.25 秒内掉下去
    double health(Side side, double time) const {
        if (ranked()) {
            const int index = side == Side::challenger ? 0 : 1;
            for (auto it=contacts.rbegin(); it!=contacts.rend(); ++it)
                if (it->target==index && it->ms/1000.0 <= time) return it->hp;
            return 100;
        }
        double value = 100;
        for (const Strike& strike : strikes) {
            if (strike.attacker == side || !(strike.time <= time)) continue;
            value -= static_cast<double>(strike.damage) * std::min(1.0, (time - strike.time) / 0.25);
        }
        return std::max(0.0, value);
    }

    struct Impact {
        Strike strike;
        double age = 0;
    };

    /// 最近 0.42 秒内看得见的命中（画爆炸星用）
    std::vector<Impact> impacts(double time) const {
        std::vector<Impact> out;
        for (const Strike& strike : strikes) {
            const double age = time - strike.time;
            if (!strike.inCloud && age >= 0 && age < 0.42) out.push_back({strike, age});
        }
        return out;
    }

    /// 打到现在一共几拳（连击数）
    int strikeCount(double time) const {
        return static_cast<int>(std::count_if(strikes.begin(), strikes.end(),
                                              [&](const Strike& s) { return s.time <= time; }));
    }

    // MARK: Fighters

    /// 这只猫这一刻在哪、什么姿势。发起方在左边（x < 0），朝右
    Fighter fighter(Side side, double time) const {
        const float dir = side == Side::challenger ? -1.0f : 1.0f;
        Fighter result;
        result.x = dir * stance;
        result.facing = -dir;
        switch (phase(time)) {
            case Phase::descend: result.hidden = true; break;
            case Phase::entrance: {
                // 从笼子外面一跃而入：跳起来的弧线，落地压一下
                const float progress = static_cast<float>((time - descendEnd) / (entranceEnd - descendEnd));
                const float jump = std::min(1.0f, progress / 0.8f);
                result.x = dir * (1.35f - (1.35f - stance) * jump);
                result.lift = 0.55f * 4 * jump * (1 - jump);
                result.pose = jump < 1 ? RoamPose::air : RoamPose::land;
                if (jump >= 1) result.crouch = 1 - (progress - 0.8f) / 0.2f;
                break;
            }
            case Phase::intro:
                result.pose = RoamPose::stand;
                result.effects = {Effect{Effect::Kind::anger,
                                         static_cast<float>(std::min(1.0, (time - entranceEnd) / 0.6))}};
                break;
            case Phase::faceOff:
                result.pose = time - introEnd < 0.6 ? RoamPose::stalk : RoamPose::wiggle;
                result.effects = {Effect{Effect::Kind::hackles, 0}};
                break;
            case Phase::rounds: result = roundFighter(side, result, time); break;
            case Phase::knockout: result = knockoutFighter(side, result, time); break;
            case Phase::result:
            case Phase::lift:
            case Phase::over: {
                const bool won = side == winner();
                result.pose = won ? RoamPose::stand : RoamPose::crouch;
                result.crouch = won ? 0 : 0.6f;
                result.x = won || !knockout ? dir * stance : dir * 0.78f;
                result.effects = {Effect{won ? Effect::Kind::victory : Effect::Kind::tear, 0}};
                break;
            }
        }
        return result;
    }

private:
    /// 回合里：站位压低身子，出拳的冲过去、挨打的往后一缩
    Fighter roundFighter(Side side, Fighter base, double time) const {
        Fighter result = std::move(base);
        const float dir = side == Side::challenger ? -1.0f : 1.0f;
        result.pose = RoamPose::stalk;
        result.crouch = 0.3f;
        if (cloudTime(time)) {
            result.hidden = true;
            return result;
        }
        for (const Strike& strike : strikes) {
            if (strike.inCloud) continue;
            const double delta = time - strike.time;
            if (!(delta > -0.3) || !(delta < 0.6)) continue;
            if (strike.attacker == side) {
                if (delta < -0.12) {
                    // 蓄力：往后一缩、扭屁股
                    result.pose = RoamPose::wiggle;
                    result.x = dir * (stance + 0.04f);
                } else if (delta < 0) {
                    // 扑出去
                    const float leap = static_cast<float>((delta + 0.12) / 0.12);
                    result.pose = RoamPose::air;
                    result.x = dir * (stance - (stance - reach) * leap);
                    result.lift = 0.18f * std::sin(leap * kPi * 0.9f);
                } else if (delta < 0.35) {
                    // 打中了，弹回站位
                    const float back = static_cast<float>(delta / 0.35);
                    result.pose = back < 0.5f ? RoamPose::land : RoamPose::stalk;
                    result.x = dir * (reach + (stance - reach) * back);
                }
            } else if (strike.damage == 0 && delta > -0.14 && delta < 0.25) {
                result.pose = RoamPose::air;
                result.lift = 0.16f * static_cast<float>(std::sin((delta+0.14)/0.39*3.1415926536));
            } else if (delta >= 0 && strike.damage > 0) {
                // 挨打：往后一滑、抖一下，重的冒金星
                const float hurt = static_cast<float>(std::min(1.0, delta / 0.3));
                result.x = dir * (stance + 0.1f * std::sin(hurt * kPi * 0.5f));
                result.shake = delta < 0.3 ? 1 - hurt : 0;
                result.pose = RoamPose::crouch;
                result.crouch = 0.8f * (1 - hurt) + 0.3f;
                if (strike.heavy) {
                    result.effects = {Effect{Effect::Kind::stars, static_cast<float>(std::min(1.0, delta / 0.6))}};
                }
            }
        }
        return result;
    }

    /// K.O.：输的被打飞、摔在笼边冒金星；赢的站着喘气
    Fighter knockoutFighter(Side side, Fighter base, double time) const {
        Fighter result = std::move(base);
        const float dir = side == Side::challenger ? -1.0f : 1.0f;
        const double age = time - fightEnd();
        if (side == winner()) {
            result.pose = RoamPose::stand;
            result.effects = {Effect{Effect::Kind::anger, 1}};
            return result;
        }
        const float flight = static_cast<float>(std::min(1.0, age / 0.55));
        result.x = dir * (stance + (0.78f - stance) * flight);
        if (flight < 1) {
            result.pose = RoamPose::air;
            result.lift = 0.35f * 4 * flight * (1 - flight);
        } else {
            result.pose = RoamPose::crouch;
            result.crouch = 1;
            result.effects = {Effect{Effect::Kind::stars, static_cast<float>(std::min(1.0, (age - 0.55) / 0.8))}};
        }
        return result;
    }

    static const std::array<const char*, 6>& labels() {
        static const std::array<const char*, 6> all = {"啪！", "砰！", "喵！", "嗷！", "嘭！", "咚！"};
        return all;
    }

    /// 排出一场的十拳：第 1、3 回合各三拳（看得见），烟尘回合四拳（只掉血）；最后一拳一定是赢家打的，打空输家的血
    static std::vector<Strike> makeStrikes(int64_t seed, Side winner) {
        SplitMix rng(static_cast<uint64_t>(seed));
        struct Slot {
            double time;
            bool inCloud;
        };
        std::vector<Slot> plan;
        for (int round = 0; round < roundCount; ++round) {
            const double start = roundStart(round);
            if (round == cloudRound) {
                for (const double offset : {0.35, 0.8, 1.25, 1.7}) plan.push_back({start + bannerTime + offset, true});
            } else {
                for (const double offset : {0.75, 1.4, 2.05}) {
                    plan.push_back({start + offset + rng.nextDouble() * 0.12, false});
                }
            }
        }
        const size_t count = plan.size();
        // 谁出的拳：赢家多一些（六成），最后一拳归赢家
        std::vector<Side> attackers;
        for (size_t i = 0; i < count; ++i) attackers.push_back(rng.nextDouble() < 0.6 ? winner : other(winner));
        attackers[count - 1] = winner;
        // 输家的 100 血分给赢家打的那几拳（最后一拳分量加重）；赢家剩 15…64 血，分给输家打的那几拳
        std::vector<double> weights;
        for (size_t i = 0; i < count; ++i) weights.push_back(0.6 + rng.nextDouble() * 0.8);
        const bool loserHits = std::find(attackers.begin(), attackers.end(), other(winner)) != attackers.end();
        const int winnerLeft = loserHits ? 15 + static_cast<int>(rng.nextDouble() * 50) : 100;
        std::vector<int> damage(count, 0);
        for (const Side side : {winner, other(winner)}) {
            const int total = side == winner ? 100 : 100 - winnerLeft;
            std::vector<size_t> hits;
            for (size_t i = 0; i < count; ++i) {
                if (attackers[i] == side) hits.push_back(i);
            }
            if (hits.empty()) continue;
            const size_t last = hits.back();
            std::vector<double> shares;
            for (const size_t i : hits) shares.push_back(i == count - 1 ? weights[i] * 1.8 : weights[i]);
            double sum = 0;
            for (const double share : shares) sum += share;
            int given = 0;
            for (size_t offset = 0; offset < hits.size(); ++offset) {
                const size_t index = hits[offset];
                if (index == last) continue;
                damage[index] = static_cast<int>(static_cast<double>(total) * shares[offset] / sum);
                given += damage[index];
            }
            damage[last] = total - given;
        }
        std::vector<Strike> out;
        for (size_t i = 0; i < count; ++i) {
            Strike strike;
            strike.time = plan[i].time;
            strike.attacker = attackers[i];
            strike.damage = damage[i];
            strike.heavy = damage[i] >= 22 || i == count - 1;
            strike.inCloud = plan[i].inCloud;
            strike.label = labels()[static_cast<size_t>(static_cast<int>(rng.nextDouble() * 6) % 6)];
            out.push_back(std::move(strike));
        }
        return out;
    }
};

}  // namespace coolcat
