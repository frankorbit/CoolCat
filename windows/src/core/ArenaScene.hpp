#pragma once

// 对应 Sources/ArenaWindow.swift 里 ArenaView / ArenaFrontView 的画法：后半圈笼子 → 两只猫 → 前半圈笼子和血条、特效。
// 和窗口分开放，Mac 上的像素对照（tests/windows-core）也能直接画

#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <utility>

#include "ArenaArt.hpp"
#include "ArenaMatch.hpp"
#include "ArenaScript.hpp"
#include "CatRenderer.hpp"
#include "FightArt.hpp"
#include "FightBrawlFX.hpp"
#include "FightFlourish.hpp"
#include "VisitorEffectArt.hpp"

namespace coolcat {

/// 画一场八角笼的一帧。坐标是画布单位（ArenaArt::canvas，y 朝下）；外面先按侧身小猫的画布单位缩放好
class ArenaScene {
public:
    /// 烟尘回合的节奏（种子跟着这一场走，两边一样）和两只猫的毛色：换了一场才重算
    void prepare(const ArenaMatch& match) {
        const std::optional<std::string> left =
            match.leftCat ? std::optional<std::string>(match.leftCat->displayName()) : std::nullopt;
        if (brawl_ && brawlSeed_ == match.script.seed && brawlLeft_ == left) return;
        brawlSeed_ = match.script.seed;
        brawlLeft_ = left;
        brawl_ = BrawlFX(static_cast<uint64_t>(match.script.seed), static_cast<float>(ArenaScript::cloudDuration()));
        fighters_ = {CatRenderer::fighterColors(match.leftCat), CatRenderer::fighterColors(match.opponent)};
    }

    /// rawTime：这一场开打多久了（含准备时间）
    void draw(Canvas& ctx, const ArenaMatch& match, double rawTime) {
        prepare(match);
        drawAll(ctx, match, match.script.scriptTime(rawTime));
        if (const auto left = match.script.prepRemaining(rawTime)) {
            ArenaArt::drawPrep(ctx, *left, match.prepCaption, layout(match.script.scriptTime(rawTime)));
        }
    }

    static Size size() { return ArenaArt::canvas; }

    /// 笼子从天而降、散场升走：整体往上挪多少（画布单位）
    static float cageOffset(double time) {
        const float height = size().height;
        if (time < ArenaScript::descendEnd) {
            const float progress = static_cast<float>(time / ArenaScript::descendEnd);
            // 砸下来、弹一下
            const float fall = progress < 0.75f ? 1 - std::pow(progress / 0.75f, 2.0f) : 0;
            const float bounce = progress >= 0.75f ? std::sin((progress - 0.75f) / 0.25f * kPi) * 0.04f : 0;
            return -height * (fall + bounce);
        }
        if (time > ArenaScript::resultEnd) {
            return -height * FightFlourish::easeOut(static_cast<float>((time - ArenaScript::resultEnd) / 0.8));
        }
        return 0;
    }

    static ArenaArt::Layout layout(double time) {
        ArenaArt::Layout result(1, size());
        result.center.y += cageOffset(time);
        return result;
    }

    /// 散场最后 0.3 秒整体淡掉
    static float fade(double time) {
        return static_cast<float>(std::min(1.0, std::max(0.0, (ArenaScript::duration - time) / 0.3)));
    }

    /// 这只猫的脚底（画布坐标，y 朝下）
    static Pt feet(ArenaScript::Side side, const ArenaMatch& match, double time) {
        const ArenaScript::Fighter fighter = match.script.fighter(side, time);
        return layout(time).feet(fighter.x * match.mirror(), fighter.lift);
    }

    /// 脑袋大概在哪
    static Pt head(ArenaScript::Side side, const ArenaMatch& match, double time) {
        const ArenaScript::Fighter fighter = match.script.fighter(side, time);
        const Pt foot = feet(side, match, time);
        return Pt{foot.x + fighter.facing * match.mirror() * 24, foot.y - 72};
    }

    static VisitorEffect visitorEffect(const ArenaScript::Effect& effect) {
        switch (effect.kind) {
            case ArenaScript::Effect::Kind::hackles: return VisitorEffect::hackles();
            case ArenaScript::Effect::Kind::anger: return VisitorEffect::anger(effect.progress);
            case ArenaScript::Effect::Kind::stars: return VisitorEffect::stars(effect.progress);
            case ArenaScript::Effect::Kind::victory: return VisitorEffect::victory();
            case ArenaScript::Effect::Kind::tear: return VisitorEffect::tear();
        }
        return VisitorEffect::hackles();
    }

    /// 一只猫：和客人猫一个画法（RoamView），自家猫照自己的样子画，对手照名片画
    static void drawCat(Canvas& ctx, ArenaScript::Side side, const ArenaMatch& match, double time,
                        const std::optional<CatProfile>& profile) {
        const ArenaScript::Fighter fighter = match.script.fighter(side, time);
        if (fighter.hidden || match.script.phase(time) == ArenaScript::Phase::over) return;
        const Pt foot = feet(side, match, time);
        CatRenderer::WalkerPose pose;
        pose.pose = fighter.pose;
        pose.phase = static_cast<float>(time) * 8;
        pose.facing = fighter.facing * match.mirror();
        pose.air = 0.5f;
        pose.time = static_cast<float>(time);
        VisitorLook look;
        look.pose = fighter.pose;
        look.facing = fighter.facing * match.mirror();
        look.shake = fighter.shake;
        look.crouch = fighter.crouch;
        look.air = fighter.pose == RoamPose::air ? 0.5f : 0;
        for (const auto& effect : fighter.effects) look.effects.push_back(visitorEffect(effect));
        CatRenderer::apply(pose, look);
        ctx.saveGState();
        ctx.translateBy(foot.x - CatRenderer::walkerFeet.x, foot.y - CatRenderer::walkerFeet.y);
        VisitorEffectArt::drawEffects(ctx, pose, look.effects, false);
        CatRenderer::drawing(profile, [&] { CatRenderer::drawWalker(ctx, pose); });
        VisitorEffectArt::drawEffects(ctx, pose, look.effects, true);
        ctx.restoreGState();
    }

    void drawAll(Canvas& ctx, const ArenaMatch& match, double time) {
        const ArenaScript& script = match.script;
        const ArenaArt::Layout cage = layout(time);
        const ArenaScript::Phase phase = script.phase(time);
        const ArenaScript::Side mine = match.mySide, them = ArenaScript::other(mine);
        ctx.saveGState();
        ctx.setAlpha(fade(time));
        ArenaArt::drawBack(ctx, cage);
        drawCat(ctx, mine, match, time, match.leftCat);
        drawCat(ctx, them, match, time, match.opponent);
        ArenaArt::drawFront(ctx, cage);
        if (phase >= ArenaScript::Phase::intro && phase < ArenaScript::Phase::lift) {
            const float plateAlpha = static_cast<float>(std::min(1.0, (time - ArenaScript::entranceEnd) / 0.3));
            auto plate = [&](ArenaScript::Side side, const std::string& name, int power) {
                ArenaArt::Plate result;
                result.name = name;
                result.power = power;
                result.health = script.health(side, time);
                result.trailing = script.health(side, time - 0.5);
                result.red = side == ArenaScript::Side::challenger;
                return result;
            };
            ArenaArt::drawPlates(ctx,
                                 {plate(mine, match.myName, match.myPower.before),
                                  plate(them, match.opponent.displayName(), match.theirPower.before)},
                                 cage, plateAlpha);
        }
        switch (phase) {
            case ArenaScript::Phase::intro:
                FightFlourish::drawVersus(ctx, static_cast<float>(time - ArenaScript::entranceEnd),
                                          Pt{cage.center.x, cage.center.y - 130}, 56);
                break;
            case ArenaScript::Phase::faceOff:
                FightArt::drawTension(ctx, static_cast<float>(time - ArenaScript::introEnd), head(mine, match, time),
                                      head(them, match, time));
                break;
            case ArenaScript::Phase::rounds: drawRounds(ctx, match, cage, time); break;
            case ArenaScript::Phase::knockout: {
                const float age = static_cast<float>(time - ArenaScript::roundsEnd);
                // 最后一拳：整个笼子白光一闪
                ctx.setFillColor(Color::white(1, 0.55f * std::exp(-age * 8)));
                ctx.fill(Rect{0, 0, size().width, size().height});
                FightFlourish::drawKnockout(ctx, age, head(script.loser(), match, time),
                                            head(script.winner(), match, time), 64);
                break;
            }
            case ArenaScript::Phase::result:
                FightFlourish::drawConfetti(ctx, static_cast<float>(time - ArenaScript::knockoutEnd),
                                            head(script.winner(), match, time), 64);
                if (match.spectatorResult) {
                    ArenaArt::drawResult(ctx, match.spectatorResult->title, match.spectatorResult->good,
                                         match.resultLines(), time - ArenaScript::knockoutEnd, cage);
                } else {
                    ArenaArt::drawResult(ctx, match.iWon() ? "你赢了！" : "你输了…", match.iWon(),
                                         match.resultLines(), time - ArenaScript::knockoutEnd, cage);
                }
                break;
            case ArenaScript::Phase::descend:
            case ArenaScript::Phase::entrance:
            case ArenaScript::Phase::lift:
            case ArenaScript::Phase::over: break;
        }
        ctx.restoreGState();
    }

    /// 回合里：回合牌、看得见的每一拳、连击数；烟尘回合整团滚来滚去
    void drawRounds(Canvas& ctx, const ArenaMatch& match, const ArenaArt::Layout& cage, double time) {
        const ArenaScript& script = match.script;
        if (const auto round = script.round(time)) {
            static const char* titles[] = {"第 1 回合", "第 2 回合", "决胜回合"};
            ArenaArt::drawRoundBanner(ctx, titles[std::min(round->index, 2)], round->age, cage);
        }
        if (const auto cloud = script.cloudTime(time); cloud && brawl_) {
            const Pt center{cage.center.x, cage.center.y - 48};
            const float radius = 80;
            const Pt shake = FightFlourish::shake(*brawl_, static_cast<float>(*cloud), radius);
            ctx.saveGState();
            ctx.translateBy(shake.x, shake.y);
            FightArt::BrawlStage stage;
            stage.center = center;
            stage.radius = radius;
            stage.fighters = match.mirror() > 0 ? fighters_ : std::make_pair(fighters_.second, fighters_.first);
            FightArt::drawBrawl(ctx, *brawl_, static_cast<float>(*cloud), stage);
            FightFlourish::drawBrawlExtras(ctx, *brawl_, static_cast<float>(*cloud), center, radius);
            ctx.restoreGState();
            return;
        }
        for (const auto& impact : script.impacts(time)) {
            const Pt target = head(ArenaScript::other(impact.strike.attacker), match, time);
            FightFlourish::drawImpact(ctx, Pt{target.x, target.y + 14}, static_cast<float>(impact.age), 56,
                                      impact.strike.heavy, impact.strike.label);
        }
        const int count = script.strikeCount(time);
        if (count < 3) return;
        const ArenaScript::Strike* last = nullptr;
        for (const auto& strike : script.strikes) {
            if (strike.time <= time) last = &strike;
        }
        if (last) {
            FightFlourish::drawCombo(ctx, count, static_cast<float>(time - last->time), Pt{cage.center.x, 92}, 24);
        }
    }

private:
    std::optional<BrawlFX> brawl_;
    int64_t brawlSeed_ = 0;
    std::optional<std::string> brawlLeft_;
    std::pair<FightArt::Fighter, FightArt::Fighter> fighters_;
};

}  // namespace coolcat
