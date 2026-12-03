#pragma once
// 打架的动画画法：Sources/FightBrawlArt.swift 逐函数翻译（extension FightArt）。
// 对峙时两猫之间噼啪的闪电、扭打那团会动的烟尘（BrawlFX 排的节奏）、打完尘埃落定。配图坐标 y 朝下。
// 本文件在 FightArt.hpp 里、struct FightArt 定义之后被 include；成员声明见 FightArtBrawl.inc。
// Fighter 已经在 FightArt.hpp 的 struct FightArt 开头定义（Swift 里它也在本文件）。
#include <algorithm>
#include <cmath>
#include <utility>
#include <vector>
#include "Canvas.hpp"
#include "Color.hpp"
#include "FightBrawlFX.hpp"
#include "Geometry.hpp"
#include "Path.hpp"

namespace coolcat {

// MARK: - Brawl Drawing

// MARK: Brawl

/// 扭打这一帧
inline void FightArt::drawBrawl(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage) {
    const float motion = brawl.motionTime(time);
    const float poof = std::max(0.0f, (time - (brawl.duration - BrawlFX::poofTime)) / BrawlFX::poofTime);
    // 被打的那一下：烟尘往挨打的反方向一滚、一扁一鼓
    Pt center = stage.center;
    float squash = 0;
    if (std::optional<BrawlFX::SinceHit> last = brawl.sinceLastHit(time)) {
        const float decay = std::exp(-last->since * 9);
        squash = decay * std::cos(last->since * 30);
        center.x -= std::cos(last->hit.angle) * stage.radius * 0.12f * decay;
        center.y -= std::sin(last->hit.angle) * stage.radius * 0.08f * decay;
    }
    center.x += std::sin(motion * 4.2f) * stage.radius * 0.07f;
    center.y -= std::fabs(std::sin(motion * 6.5f)) * stage.radius * 0.06f;
    BrawlStage rolled = stage;
    rolled.center = center;
    drawDust(ctx, brawl, time, stage);
    if (poof < 1) drawSpinLines(ctx, motion, rolled, 1 - poof);
    if (poof < 1) {
        ctx.saveGState();
        ctx.setAlpha(1 - poof);
        // 透明图层：爪子、烟、眼睛先画成一整团，再一起淡出（叠在一起的地方不会互相透出来）
        ctx.beginTransparencyLayer();
        drawPokes(ctx, brawl, motion, rolled);
        drawCloud(ctx, motion, squash, poof, rolled);
        drawEyes(ctx, brawl, time, motion, rolled);
        drawClaws(ctx, brawl, time, rolled);
        ctx.endTransparencyLayer();
        ctx.restoreGState();
    }
    drawBursts(ctx, brawl, time, rolled);
    drawDebris(ctx, brawl, time, rolled);
    if (poof > 0) drawPoofStars(ctx, poof, rolled);
}

/// 烟尘外面几道打转的动作线：一团东西在翻滚
inline void FightArt::drawSpinLines(Canvas& ctx, float motion, const BrawlStage& stage, float alpha) {
    ctx.saveGState();
    ctx.setStrokeColor(cloudInk.withAlpha(0.55f * alpha));
    ctx.setLineWidth(stage.radius * 0.035f);
    ctx.setLineCap(LineCap::Round);
    for (int index = 0; index < 4; ++index) {
        const float start = motion * 7 + static_cast<float>(index) * kPi / 2;
        ctx.saveGState();
        ctx.translateBy(stage.center.x, stage.center.y);
        ctx.scaleBy(1, 0.72f);
        ctx.addArc(Pt{0, 0}, stage.radius * 1.32f, start, start + 0.55f, false);
        ctx.strokePath();
        ctx.restoreGState();
    }
    ctx.restoreGState();
}

/// 一团鼓鼓的烟：一圈圆疙瘩，边缘每秒「沸腾」12 次（像一张张手绘的），描深色边，里面几道打转的线
inline void FightArt::drawCloud(Canvas& ctx, float motion, float squash, float swell, const BrawlStage& stage) {
    const float radius = stage.radius * (1 + swell * 0.3f);
    const int boil = static_cast<int>(motion * 12);
    Path path;
    path.addEllipse(Rect{-radius * 0.82f, -radius * 0.6f, radius * 1.64f, radius * 1.2f});
    const int puffs = 12;
    for (int index = 0; index < puffs; ++index) {
        const float angle = static_cast<float>(index) / static_cast<float>(puffs) * 2 * kPi + motion * 0.9f;
        const float size = radius * (0.30f + 0.09f * SplitMix::hash({index, boil, 3}));
        const Pt spot{std::cos(angle) * radius * 0.8f, std::sin(angle) * radius * 0.58f};
        path.addEllipse(Rect{spot.x - size, spot.y - size, size * 2, size * 2});
    }
    ctx.saveGState();
    ctx.translateBy(stage.center.x, stage.center.y);
    ctx.scaleBy(1 + 0.16f * squash, 1 - 0.13f * squash);
    ctx.addPath(path);
    ctx.setLineWidth(radius * 0.075f);
    ctx.setLineJoin(LineJoin::Round);
    ctx.setStrokeColor(cloudInk);
    ctx.strokePath();
    ctx.addPath(path);
    ctx.setFillColor(cloudFill);
    ctx.fillPath();
    // 下半边一层阴影，烟尘看着有体积
    ctx.addPath(path);
    ctx.clip();
    ctx.setFillColor(cloudShade);
    ctx.fillEllipse(Rect{-radius * 1.1f, radius * 0.18f, radius * 2.2f, radius * 1.1f});
    ctx.setStrokeColor(cloudShade.withAlpha(0.9f));
    ctx.setLineWidth(radius * 0.035f);
    ctx.setLineCap(LineCap::Round);
    for (int index = 0; index < 3; ++index) {
        const float swirl = radius * (0.22f + static_cast<float>(index) * 0.12f);
        const float start = motion * 5 + static_cast<float>(index) * 2.1f;
        ctx.addArc(Pt{static_cast<float>(index - 1) * radius * 0.28f, radius * 0.05f}, swirl, start, start + 1.6f,
                   false);
        ctx.strokePath();
    }
    ctx.restoreGState();
}

/// 爪子、尾巴从烟里一伸一缩（先画，烟尘盖住根部）
inline void FightArt::drawPokes(Canvas& ctx, const BrawlFX& brawl, float motion, const BrawlStage& stage) {
    const float radius = stage.radius;
    for (const BrawlFX::Poke& poke : brawl.pokes) {
        const float age = motion - poke.start;
        if (!(age >= 0 && age < 0.26f)) continue;
        // 0.06 秒猛地伸出去，停一下，再缩回去
        const float reach = age < 0.06f ? age / 0.06f : (age < 0.16f ? 1 : std::max(0.0f, 1 - (age - 0.16f) / 0.1f));
        const Fighter& fighter = poke.fighter == 0 ? stage.fighters.first : stage.fighters.second;
        const Pt base{stage.center.x + std::cos(poke.angle) * radius * 0.55f,
                      stage.center.y + std::sin(poke.angle) * radius * 0.4f};
        const float length = radius * (0.25f + 0.85f * reach);
        const Pt tip{base.x + std::cos(poke.angle) * length, base.y + std::sin(poke.angle) * length * 0.85f};
        drawLimb(ctx, base, tip, fighter, radius / 92);
    }
    // 两条尾巴在烟上甩来甩去
    const Fighter* both[2] = {&stage.fighters.first, &stage.fighters.second};
    for (int index = 0; index < 2; ++index) {
        const Fighter& fighter = *both[index];
        const float side = index == 0 ? -1.0f : 1.0f;
        const float whip = std::sin(motion * 9 + static_cast<float>(index) * 2) * 0.5f;
        const Pt start{stage.center.x + side * radius * 0.45f, stage.center.y - radius * 0.35f};
        const Pt end{stage.center.x + side * radius * (0.75f + whip * 0.3f), stage.center.y - radius * 1.2f};
        const Pt control{stage.center.x + side * radius * (1.1f - whip * 0.4f), stage.center.y - radius * 0.7f};
        drawTail(ctx, TailCurve{start, control, end}, fighter, radius / 92);
    }
}

/// 烟里两双生气的眼睛，跟着烟打转；挨打那一下挤成「> <」
inline void FightArt::drawEyes(Canvas& ctx, const BrawlFX& brawl, float time, float motion,
                               const BrawlStage& stage) {
    const bool squeezed = brawl.isFrozen(time);
    const Fighter* both[2] = {&stage.fighters.first, &stage.fighters.second};
    for (int index = 0; index < 2; ++index) {
        const Fighter& fighter = *both[index];
        const float angle = motion * 2.6f + static_cast<float>(index) * kPi;
        const Pt center{stage.center.x + std::cos(angle) * stage.radius * 0.3f,
                        stage.center.y + std::sin(angle) * stage.radius * 0.18f - stage.radius * 0.05f};
        drawAngryEyes(ctx, center, fighter.eye, squeezed, stage.radius / 92);
    }
}

/// 重击：三道爪痕一道接一道划过烟尘，白热，慢慢冷却成橙红再淡掉
inline void FightArt::drawClaws(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage) {
    const float radius = stage.radius;
    for (const BrawlFX::Hit& hit : brawl.hits) {
        if (!hit.heavy) continue;
        const float age = time - hit.time;
        if (!(age >= 0 && age < 0.4f)) continue;
        const float tilt = std::fmod(hit.angle, 0.8f) - 0.4f;
        for (int mark = 0; mark < 3; ++mark) {
            const float markAge = age - static_cast<float>(mark) * 0.04f;
            if (!(markAge > 0)) continue;
            const float draw = std::min(1.0f, markAge / 0.06f);
            const float heat = std::max(0.0f, 1 - markAge / 0.36f);
            const Color color = heat > 0.6f   ? Color{1, 0.98f, 0.85f, 1}
                                : heat > 0.3f ? Color{1, 0.62f, 0.22f, 1}
                                              : Color{0.85f, 0.25f, 0.2f, 1};
            const float offset = static_cast<float>(mark - 1) * radius * 0.22f;
            const Pt start{stage.center.x - radius * 0.55f + offset, stage.center.y - radius * 0.5f};
            const Pt end{stage.center.x + radius * 0.35f + offset, stage.center.y + radius * 0.45f};
            const Pt along{start.x + (end.x - start.x) * draw, start.y + (end.y - start.y) * draw};
            ctx.saveGState();
            ctx.translateBy(stage.center.x, stage.center.y);
            ctx.rotate(tilt);
            ctx.translateBy(-stage.center.x, -stage.center.y);
            ctx.setStrokeColor(color.withAlpha(std::min(1.0f, heat * 2)));
            ctx.setLineWidth(radius * 0.06f * (0.4f + heat * 0.6f));
            ctx.setLineCap(LineCap::Round);
            ctx.move(start);
            ctx.addQuadCurve(along, Pt{(start.x + along.x) / 2 + radius * 0.12f, (start.y + along.y) / 2 - radius * 0.08f});
            ctx.strokePath();
            ctx.restoreGState();
        }
    }
}

/// 「啪！」：爆炸星冲过头再抖两下，边缘一跳一跳，往外甩动作线，最后猛地缩没
inline void FightArt::drawBursts(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage) {
    for (size_t i = 0; i < brawl.hits.size(); ++i) {
        const int index = static_cast<int>(i);
        const BrawlFX::Hit& hit = brawl.hits[i];
        const float age = time - hit.time;
        if (!(age >= 0 && age < BrawlFX::burstLife)) continue;
        float size;
        if (age < 0.05f) {
            size = 0.25f + 0.95f * (1 - std::pow(1 - age / 0.05f, 3.0f));
        } else if (age < 0.3f) {
            size = 1 + 0.18f * std::exp(-(age - 0.05f) * 18) * std::cos((age - 0.05f) * 40);
        } else {
            const float shrink = (age - 0.3f) / (BrawlFX::burstLife - 0.3f);
            size = std::max(0.0f, 1 - shrink * shrink * (2.7f * shrink - 1.7f));
        }
        const float radius = stage.radius * (hit.heavy ? 0.56f : 0.4f) * size;
        const Pt center{stage.center.x + std::cos(hit.angle) * stage.radius * 0.95f,
                        stage.center.y + std::sin(hit.angle) * stage.radius * 0.72f};
        drawActionLines(ctx, center, age, stage.radius * 0.34f, index);
        if (!(radius > 1)) continue;
        drawBurstStar(ctx, center, radius, static_cast<int>(time * 12) + index * 7, index);
        // NSFont.Weight.black = 0.62；ShowcaseArt.text(…) 就是在左上角画一行字
        const Font font{radius * 0.6f, 0.62f};
        const Size box = ctx.measureText(hit.label, font);
        ctx.drawText(hit.label, font, Color{0.55f, 0.12f, 0.05f, 1},
                     Pt{center.x - box.width / 2, center.y - box.height / 2});
    }
}

/// 锯齿爆炸星：描黑边、黄身子、橙色芯，刺的长短每秒变 12 次
inline void FightArt::drawBurstStar(Canvas& ctx, Pt center, float radius, int boil, int seed) {
    const int spikes = 11;
    Path path;
    for (int index = 0; index < spikes * 2; ++index) {
        const float angle = static_cast<float>(index) / static_cast<float>(spikes * 2) * 2 * kPi - kPi / 2;
        const float jitter = 1 + (SplitMix::hash({seed, index, boil}) - 0.5f) * 0.16f;
        const float length = (index % 2 == 0 ? radius : radius * 0.58f) * jitter;
        const Pt point{center.x + std::cos(angle) * length, center.y + std::sin(angle) * length * 0.85f};
        if (index == 0) {
            path.move(point);
        } else {
            path.addLine(point);
        }
    }
    path.closeSubpath();
    ctx.saveGState();
    ctx.addPath(path);
    ctx.setLineWidth(std::max(1.5f, radius * 0.09f));
    ctx.setLineJoin(LineJoin::Round);
    ctx.setStrokeColor(ink);
    ctx.strokePath();
    ctx.addPath(path);
    ctx.setFillColor(Color{1, 0.85f, 0.28f, 1});
    ctx.fillPath();
    ctx.setFillColor(Color{1, 0.55f, 0.18f, 1});
    ctx.fillEllipse(Rect{center.x - radius * 0.42f, center.y - radius * 0.36f, radius * 0.84f, radius * 0.72f});
    ctx.restoreGState();
}

/// 命中处往外甩的动作线：从中心飞出去、越飞越细
inline void FightArt::drawActionLines(Canvas& ctx, Pt center, float age, float radius, int seed) {
    if (!(age < 0.28f)) return;
    const float travel = age / 0.28f;
    ctx.setLineCap(LineCap::Round);
    ctx.setStrokeColor(ink.withAlpha(0.8f * (1 - travel)));
    ctx.setLineWidth(std::max(1.0f, radius * 0.06f * (1 - travel)));
    for (int index = 0; index < 8; ++index) {
        const float angle = (static_cast<float>(index) + SplitMix::hash({seed, index, 9})) / 8 * 2 * kPi;
        const float inner = radius * (0.9f + travel * 1.2f);
        const float outer = inner + radius * 0.5f * (1 - travel * 0.5f);
        ctx.move(Pt{center.x + std::cos(angle) * inner, center.y + std::sin(angle) * inner});
        ctx.addLine(Pt{center.x + std::cos(angle) * outer, center.y + std::sin(angle) * outer});
    }
    ctx.strokePath();
}

/// 火星和毛：每下命中往外喷，带重力落下、转着圈、慢慢淡掉
inline void FightArt::drawDebris(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage) {
    const float scale = stage.radius / 92;
    const float gravity = 900 * scale;
    for (size_t i = 0; i < brawl.hits.size(); ++i) {
        const int index = static_cast<int>(i);
        const BrawlFX::Hit& hit = brawl.hits[i];
        const float age = time - hit.time;
        if (!(age >= 0 && age < 0.9f)) continue;
        const Pt origin{stage.center.x + std::cos(hit.angle) * stage.radius * 0.9f,
                        stage.center.y + std::sin(hit.angle) * stage.radius * 0.7f};
        for (int piece = 0; piece < 12; ++piece) {
            const float spread = hit.angle + (SplitMix::hash({index, piece, 1}) - 0.5f) * 2.2f;
            const float speed = (220 + 260 * SplitMix::hash({index, piece, 2})) * scale;
            const float life = piece < 6 ? 0.4f : 0.85f;
            if (!(age < life)) continue;
            const Pt point{origin.x + std::cos(spread) * speed * age,
                           origin.y + std::sin(spread) * speed * age * 0.8f - 120 * scale * age +
                               0.5f * gravity * age * age};
            const float fade = 1 - age / life;
            if (piece < 6) {
                // 火星：拖一小截尾巴的亮点
                ctx.setStrokeColor(Color{1, 0.8f, 0.3f, fade});
                ctx.setLineWidth(4.5f * scale);
                ctx.setLineCap(LineCap::Round);
                ctx.move(point);
                ctx.addLine(Pt{point.x - std::cos(spread) * 16 * scale, point.y - std::sin(spread) * 13 * scale});
                ctx.strokePath();
            } else {
                const Color& color = piece % 2 == 0 ? stage.fighters.first.fur : stage.fighters.second.fur;
                drawTuft(ctx, point, age * 9 + static_cast<float>(piece), color.withAlpha(fade), scale);
            }
        }
    }
}

/// 地上扬起的小尘团：从烟尘底下往两边滚开、变大、淡掉
inline void FightArt::drawDust(Canvas& ctx, const BrawlFX& /*brawl*/, float time, const BrawlStage& stage) {
    const float ground = stage.center.y + stage.radius * 0.95f;
    const float period = 0.22f;
    const int count = static_cast<int>(time / period) + 1;
    for (int index = std::max(0, count - 4); index < count; ++index) {
        const float age = time - static_cast<float>(index) * period;
        if (!(age >= 0 && age < 0.7f)) continue;
        const float side = index % 2 == 0 ? -1.0f : 1.0f;
        const float travel = age / 0.7f;
        const float size = stage.radius * (0.14f + 0.2f * travel);
        const Pt spot{stage.center.x + side * stage.radius * (0.6f + travel * 0.9f),
                      ground - size * 0.6f - travel * stage.radius * 0.12f};
        ctx.setFillColor(cloudShade.withAlpha(0.85f * (1 - travel)));
        ctx.fillEllipse(Rect{spot.x - size, spot.y - size * 0.8f, size * 2, size * 1.6f});
    }
}

/// 最后「噗」地散开：一圈小星星往外蹦
inline void FightArt::drawPoofStars(Canvas& ctx, float progress, const BrawlStage& stage) {
    const float fade = 1 - progress;
    if (!(fade > 0)) return;
    ctx.saveGState();
    ctx.setAlpha(fade);
    for (int index = 0; index < 10; ++index) {
        const float angle = static_cast<float>(index) / 10 * 2 * kPi + 0.3f;
        const float reach = stage.radius * (0.5f + progress * 1.1f);
        drawStar(ctx, Pt{stage.center.x + std::cos(angle) * reach, stage.center.y + std::sin(angle) * reach * 0.7f},
                 stage.radius * (0.07f + 0.03f * SplitMix::hash({index, 4})));
    }
    ctx.restoreGState();
}

}  // namespace coolcat
