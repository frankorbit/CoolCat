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
#include "ArenaPlayback.hpp"
#include "ArenaRise.hpp"

namespace coolcat {

/// 画一场八角笼的一帧。坐标是画布单位（ArenaArt::canvas，y 朝下）；外面先按侧身小猫的画布单位缩放好
class ArenaScene {
    animation::ArenaPlayback playback_;
    ArenaScript health_;
    double lastTime_=-1;
    const ArenaMatch* activeMatch_=nullptr;
public:
    const animation::Skill* soundAt(const ArenaMatch& match,double from,double to) const {
        for(const auto& cue:playback_.plan)
            if(cue.skill && !cue.skill->pcm.empty() && from<cue.hit && to>=cue.hit && to-cue.hit<.12 &&
               activeMatch_==&match) return cue.skill;
        return nullptr;
    }
    /// 烟尘回合的节奏（种子跟着这一场走，两边一样）和两只猫的毛色：换了一场才重算
    void prepare(const ArenaMatch& match) {
        const std::optional<std::string> left =
            match.homeCard() ? std::optional<std::string>(match.homeCard()->displayName()) : std::nullopt;
        if (brawl_ && brawlSeed_ == match.script.seed && brawlLeft_ == left) return;
        brawlSeed_ = match.script.seed;
        brawlLeft_ = left;
        brawl_ = BrawlFX(static_cast<uint64_t>(match.script.seed), static_cast<float>(ArenaScript::cloudDuration()));
        fighters_ = {CatRenderer::fighterColors(match.homeCard()), CatRenderer::fighterColors(match.opponent)};
    }

    /// rawTime：这一场开打多久了（含准备时间）
    void draw(Canvas& ctx, const ArenaMatch& match, double rawTime) {
        if (activeMatch_!=&match || rawTime<lastTime_ || !brawl_ || brawlSeed_!=match.script.seed) {
            playback_.prepare(match);
            health_=animation::ArenaPlayback::healthScript(match.script,match.skills);
            activeMatch_=&match;
        }
        lastTime_=rawTime;
        prepare(match);
        const double intro=match.script.openingTime(rawTime);
        const bool opening=intro<ArenaScript::openingEnd && ArenaRise::available();
        int dodge=0;
        std::function<void(double)> nativeDodge;
        if(opening && !match.script.ranked() && !playback_.plan.empty()) {
            const auto& first=playback_.plan.front();
            if(first.nativeMove==XHStep || first.tiger==animation::ArenaPlayback::TigerMove::dodge)
                dodge=first.side==match.mySide?1:-1;
            // The cinematic owns the camera. Draw both layers in its local
            // coordinates instead of playing a different fighter's dodge.
            if(first.tiger==animation::ArenaPlayback::TigerMove::dodge) {
                nativeDodge=[&](double u) {
                    const auto& q=playback_.plan.front();
                    const double at=q.hit+u*(u<0?q.hit-q.start:q.end-q.hit);
                    // The intro is already zoomed. Cancel the arena close-up
                    // at the feet and leave space for the vault below the HUD.
                    const auto camera=riseTigerDodge(intro,u,dodge);
                    const float k=float(camera.scale);
                    const Pt ground{float(camera.x),486};
                    animation::ArenaPlayback::draw(ctx,match,q,at,ground,k,true);
                    const Pt vault{ground.x,float(ground.y+camera.lift)};
                    animation::ArenaPlayback::draw(ctx,match,q,at,vault,k,false);
                };
            }
        }
        const bool shown=opening && ArenaRise::draw(ctx,match,intro,dodge,nativeDodge);
        if(shown && !match.script.ranked() && !playback_.plan.empty()) {
            const auto& first=playback_.plan.front();
            if(first.opening())
                ArenaRise::drawTitle(ctx,first.title(),intro-10.13,10.94-intro,first.side==match.mySide);
        }
        if (!shown) drawAll(ctx,match,match.script.playbackTime(rawTime));
        if (const auto left = match.script.prepRemaining(rawTime)) {
            ctx.saveGState();
            if (shown) ctx.translateBy(0,-62);
            ArenaArt::drawPrep(ctx, *left, match.prepCaption, layout(match.script.playbackTime(rawTime)));
            ctx.restoreGState();
        }
    }

    static Size size() { return ArenaArt::canvas; }

    /// 八角笼升起、散场升走：整体往上挪多少（画布单位）
    static float cageOffset(double time, double end = ArenaScript::resultEnd) {
        const float height = size().height;
        if (time < ArenaScript::descendEnd) {
            const float progress = static_cast<float>(time / ArenaScript::descendEnd);
            return height * std::pow(1-progress,3.f);
        }
        if (time > end) {
            return -height * FightFlourish::easeOut(static_cast<float>((time - end) / 0.8));
        }
        return 0;
    }

    static ArenaArt::Layout layout(double time, double end = ArenaScript::resultEnd) {
        ArenaArt::Layout result(1, size());
        if (ArenaRise::available()) result.center.y=riseFloor+float(riseExitY(time-end));
        else result.center.y += cageOffset(time,end);
        return result;
    }

    /// 散场最后 0.3 秒整体淡掉
    static float fade(double time, double end = ArenaScript::duration) {
        return static_cast<float>(std::min(1.0, std::max(0.0, (end - time) / 0.3)));
    }

    /// 这只猫的脚底（画布坐标，y 朝下）
    static Pt feet(ArenaScript::Side side, const ArenaMatch& match, double time) {
        const ArenaScript::Fighter fighter = match.script.fighter(side, time);
        return layout(time, match.script.awardEnd()).feet(fighter.x * match.mirror(), fighter.lift);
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
                        const std::optional<CatProfile>& profile, float scale=1, float reaction=0,
                        const animation::ArenaPlayback::Cue* cue=nullptr) {
        auto fighter = match.script.fighter(side, time);
        if (fighter.hidden || match.script.phase(time) == ArenaScript::Phase::over) return;
        if(cue && cue->nativeMove==XHDragon && !match.script.ranked() && time>cue->hit) {
            float t=float(std::min(1.,(time-cue->hit)/(ArenaScript::roundsEnd+.55-cue->hit)));
            fighter.x=(side==ArenaScript::Side::challenger?-1:1)*(ArenaScript::stance+.36f*t*(2-t));
            fighter.lift=.16f*4*t*(1-t);
            if(t<1) fighter.pose=RoamPose::air;
        }
        const auto mat=layout(time,match.script.awardEnd());
        Pt foot=mat.feet(fighter.x*match.mirror(),fighter.lift);
        foot.x=mat.center.x+(foot.x-mat.center.x)*scale;
        foot.y=mat.center.y+(foot.y-mat.center.y)*scale;
        foot.x+=(side==match.mySide?-1:1)*43*reaction;
        scale*=1+.55f*reaction;
        CatRenderer::WalkerPose pose;
        pose.pose = fighter.pose;
        pose.phase = static_cast<float>(time) * 8;
        pose.facing = fighter.facing * match.mirror();
        pose.air = 0.5f;
        pose.time = static_cast<float>(time);
        pose.poseAge=pose.time;
        if(profile) {
            if(profile->injuries) for(const auto& name:*profile->injuries)
                if(auto w=FightInjuryFromRaw(name)) pose.injuries.insert(*w);
            pose.santaHat=profile->siameseSanta.value_or(false);
        } else pose.injuries=MyInjuries::shared().state.current(now());
        VisitorLook look;
        look.pose = fighter.pose;
        look.facing = fighter.facing * match.mirror();
        look.shake = fighter.shake;
        look.crouch = fighter.crouch;
        look.air = fighter.pose == RoamPose::air ? 0.5f : 0;
        for (const auto& effect : fighter.effects) look.effects.push_back(visitorEffect(effect));
        CatRenderer::apply(pose, look);
        ctx.saveGState();
        const bool leaving=ArenaRise::available() && time>match.script.awardEnd();
        if (leaving) {
            ctx.setAlpha(float(1-riseEase((time-match.script.awardEnd())/.38)));
            ctx.beginTransparencyLayer();
        }
        if (ArenaRise::available() && !leaving) {
            ctx.setFillColor(Color::hex(0x090622,.48f*std::max(0.f,1-fighter.lift*2)));
            ctx.fillEllipse(Rect{foot.x-54,layout(time,match.script.awardEnd()).center.y-8,108,18});
        }
        ctx.translateBy(foot.x,foot.y);
        ctx.scaleBy(scale,scale);
        ctx.translateBy(-CatRenderer::walkerFeet.x,-CatRenderer::walkerFeet.y);
        VisitorEffectArt::drawEffects(ctx, pose, look.effects, false);
        if(ArenaRise::isXiaohei(profile))
            ArenaRise::stance(ctx,time,pose.facing,fighter.pose==RoamPose::air,fighter.crouch,fighter.shake,0);
        else CatRenderer::drawing(profile, [&] { CatRenderer::drawWalker(ctx, pose); });
        VisitorEffectArt::drawEffects(ctx, pose, look.effects, true);
        if(leaving)ctx.endTransparencyLayer();
        ctx.restoreGState();
    }

    void drawAll(Canvas& ctx, const ArenaMatch& match, double time) {
        const ArenaScript& script = match.script;
        const ArenaArt::Layout cage = layout(time,script.awardEnd());
        const ArenaScript::Phase phase = script.phase(time);
        const ArenaScript::Side mine = match.mySide, them = ArenaScript::other(mine);
        ctx.saveGState();
        ctx.setAlpha(fade(time,script.awardEnd()+0.8));
        const auto cue=playback_.active(time);
        const bool live=ArenaRise::available();
        const auto title=cue ? cue->title() : std::string();
        if(live){
            ctx.clipTo(Rect{0,82.5f,600,337.5f});
            ArenaRise::live(ctx,match,time,title);
        } else ArenaArt::drawBack(ctx, cage);
        float scale=1, reaction=0;
        if(live && cue && (cue->tiger!=animation::ArenaPlayback::TigerMove::none || (cue->skill && cue->skill->closeUp))) {
            double u=(time-cue->hit)/(time<cue->hit?cue->hit-cue->start:cue->end-cue->hit);
            scale=float(riseActionScale(u,cue->tiger==animation::ArenaPlayback::TigerMove::finale || (cue->skill && cue->skill->slot=="finish")));
            reaction=float(riseEase((u+1)/.62)*(1-riseEase((u-.32)/.68)));
        }
        if(cue) animation::ArenaPlayback::draw(ctx,match,*cue,time,cage.center,scale,true);
        if(!cue || cue->side!=mine) drawCat(ctx, mine, match, time, match.homeCard(),scale,reaction,cue);
        if(!cue || cue->side!=them) drawCat(ctx, them, match, time, match.opponent,scale,reaction,cue);
        if(cue && !animation::ArenaPlayback::draw(ctx,match,*cue,time,cage.center,scale,false))
            drawCat(ctx,cue->side,match,time,cue->side==mine?match.homeCard():std::optional<CatProfile>(match.opponent));
        if (!live && !(cue && cue->nativeMove)) ArenaArt::drawFront(ctx, cage);
        std::pair<ArenaArt::Plate,ArenaArt::Plate> plates;
        if (phase >= ArenaScript::Phase::intro && phase < ArenaScript::Phase::lift) {
            const float plateAlpha = static_cast<float>(std::min(1.0, (time - ArenaScript::entranceEnd) / 0.3));
            auto plate = [&](ArenaScript::Side side, const std::string& name, int power) {
                ArenaArt::Plate result;
                result.name = name;
                result.power = power;
                result.health = health_.health(side, time);
                result.trailing = health_.health(side, time - 0.5);
                result.red = side == ArenaScript::Side::challenger;
                const auto n = static_cast<size_t>(script.strikeCount(time));
                if (n>0 && n<=script.rageAfter.size()) result.rage = script.rageAfter[n-1][result.red ? 0 : 1];
                return result;
            };
            plates={plate(mine, match.myName, match.myPower.before),
                    plate(them, match.opponent.displayName(), match.theirPower.before)};
            if (!live) ArenaArt::drawPlates(ctx,plates,cage,plateAlpha);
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
                const float age = static_cast<float>(time - script.fightEnd());
                // 新版由灯光层绘制局部闪光，避免照亮窗口边界
                ctx.setFillColor(Color::white(1, 0.55f * std::exp(-age * 8)));
                if (!live) ctx.fill(Rect{0, 0, size().width, size().height});
                if(live){
                    FightFlourish::drawStamp(ctx,"K.O.!",age,Pt{300,150},44,1.6f);
                    break;
                }
                FightFlourish::drawKnockout(ctx, age, head(script.loser(), match, time),
                                            head(script.winner(), match, time), 64);
                break;
            }
            case ArenaScript::Phase::result:
                FightFlourish::drawConfetti(ctx, static_cast<float>(time - script.verdictEnd()),
                                            head(script.winner(), match, time), 64);
                if (live) break;
                if (match.spectatorResult) {
                    ArenaArt::drawResult(ctx, match.spectatorResult->title, match.spectatorResult->good,
                                         match.resultLines(), time - script.verdictEnd(), cage);
                } else {
                    ArenaArt::drawResult(ctx, match.iWon() ? "你赢了！" : "你输了…", match.iWon(),
                                         match.resultLines(), time - script.verdictEnd(), cage);
                }
                break;
            case ArenaScript::Phase::descend:
            case ArenaScript::Phase::entrance:
            case ArenaScript::Phase::lift:
            case ArenaScript::Phase::over: break;
        }
        if(live && phase<ArenaScript::Phase::lift) ArenaRise::live(ctx,match,time,title,&plates);
        if(cue && (phase==ArenaScript::Phase::rounds || phase==ArenaScript::Phase::faceOff))
            ArenaRise::drawTitle(ctx,title,time-cue->start,std::min(cue->end,script.fightEnd())-time,
                                 cue->side==mine, cue->tiger==animation::ArenaPlayback::TigerMove::finale,
                                 cue->skill?&cue->skill->icon:nullptr);
        ctx.restoreGState();
    }

    /// 回合里：回合牌、看得见的每一拳、连击数；烟尘回合整团滚来滚去
    void drawRounds(Canvas& ctx, const ArenaMatch& match, const ArenaArt::Layout& cage, double time) {
        const ArenaScript& script = match.script;
        if (const auto round = script.round(time); round && !ArenaRise::available() && !playback_.active(time)) {
            static const char* titles[] = {"第 1 回合", "第 2 回合", "决胜回合"};
            const std::string label = script.ranked() ? (round->index==5 ? "加赛" : "第 " + std::to_string(round->index+1) + " 回合")
                                                      : titles[std::min(round->index, 2)];
            ArenaArt::drawRoundBanner(ctx, label, round->age, cage);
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
            if (ArenaRise::available() && !script.ranked() && playback_.active(impact.strike.time)) continue;
            const Pt target = head(ArenaScript::other(impact.strike.attacker), match, time);
            auto label=impact.strike.label;
            if(script.ranked() && impact.strike.damage>0 && label!="格挡" && playback_.active(impact.strike.time))
                label=(label.rfind("暴击",0)==0 ? "暴击 −" : "−")+std::to_string(impact.strike.damage);
            FightFlourish::drawImpact(ctx, Pt{target.x, target.y + 14}, static_cast<float>(impact.age), 56,
                                      impact.strike.heavy, label);
        }
        const int count = script.strikeCount(time);
        if (count < 3 || ArenaRise::available()) return;
        if (playback_.active(time)) return;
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
