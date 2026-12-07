#pragma once

// 对应 Sources/FightFlourish.swift：打架的加料特效（普通打架和八角笼共用），只由时间和种子算出来、不存状态。
// 坐标 y 朝下

#include <algorithm>
#include <array>
#include <cmath>
#include <string>

#include "Canvas.hpp"
#include "FightArt.hpp"
#include "FightBrawlFX.hpp"
#include "Path.hpp"

namespace coolcat {

struct FightFlourish {
    static inline const Color ink = Color::white(0.16f);
    static inline const Color gold{1, 0.84f, 0.22f, 1};
    static inline const Color flame{1, 0.42f, 0.16f, 1};
    static inline const Color crimson{0.86f, 0.16f, 0.20f, 1};

    /// 打出去的东西
    enum class Prop { fishbone, yarn, slipper, sock };
    static constexpr int propCount = 4;

    // MARK: Brawl

    /// 重击那一下整个画面抖多少（返回位移，调用方整体平移）
    static Pt shake(const BrawlFX& brawl, float time, float radius) {
        const BrawlFX::Hit* last = nullptr;
        for (const auto& hit : brawl.hits) {
            if (hit.heavy && hit.time <= time) last = &hit;
        }
        if (!last) return {0, 0};
        const float since = time - last->time;
        if (!(since < 0.22f)) return {0, 0};
        const float strength = radius * 0.09f * (1 - since / 0.22f);
        const int frame = static_cast<int>(time * 60);
        return {(SplitMix::hash({frame, 11}) - 0.5f) * 2 * strength, (SplitMix::hash({frame, 12}) - 0.5f) * 2 * strength};
    }

    /// 扭打这一帧的加料：冲击波、飞出去的东西、连击数（画在烟尘上面）
    static void drawBrawlExtras(Canvas& ctx, const BrawlFX& brawl, float time, Pt center, float radius) {
        int landed = 0;
        const BrawlFX::Hit* last = nullptr;
        for (size_t i = 0; i < brawl.hits.size(); ++i) {
            const auto& hit = brawl.hits[i];
            if (!(hit.time <= time)) continue;
            const int index = static_cast<int>(i);
            ++landed;
            last = &hit;
            const float age = time - hit.time;
            const Pt edge{center.x + std::cos(hit.angle) * radius * 0.85f, center.y + std::sin(hit.angle) * radius * 0.7f};
            if (hit.heavy) drawShockwave(ctx, edge, age, radius);
            // 每隔两下飞出去一样东西
            if (index % 3 == 1) {
                drawProp(ctx, static_cast<Prop>(index / 3 % propCount), edge, hit.angle, age, radius, index);
            }
        }
        if (landed < 3 || !last) return;
        drawCombo(ctx, landed, time - last->time, Pt{center.x + radius * 1.25f, center.y - radius * 0.95f},
                  radius * 0.34f);
    }

    /// 重击：一圈白里透橙的冲击波从命中点荡开
    static void drawShockwave(Canvas& ctx, Pt point, float age, float radius) {
        const float life = 0.45f;
        if (!(age < life)) return;
        const float progress = age / life;
        const float ringRadius = radius * (0.15f + 0.75f * easeOut(progress));
        ctx.saveGState();
        const std::array<std::pair<float, Color>, 2> rings = {
            std::pair<float, Color>{radius * 0.09f, flame.withAlpha(0.35f)},
            std::pair<float, Color>{radius * 0.035f, Color::white(1, 0.95f)}};
        for (const auto& [width, color] : rings) {
            ctx.setStrokeColor(color.withAlpha(color.a * (1 - progress)));
            ctx.setLineWidth(width * (1 - progress * 0.6f));
            ctx.strokeEllipse(Rect{point.x - ringRadius, point.y - ringRadius * 0.62f, ringRadius * 2, ringRadius * 1.24f});
        }
        ctx.restoreGState();
    }

    /// 一样东西从烟尘边上打着转飞出去，带重力落下、淡掉
    static void drawProp(Canvas& ctx, Prop prop, Pt origin, float angle, float age, float radius, int seed) {
        const float life = 0.95f;
        if (!(age < life)) return;
        const float speed = radius * (2.2f + SplitMix::hash({seed, 31}));
        const Pt point{origin.x + std::cos(angle) * speed * age,
                       origin.y + std::sin(angle) * speed * age * 0.6f - radius * 1.6f * age + radius * 3.4f * age * age};
        ctx.saveGState();
        ctx.setAlpha(std::min(1.0f, (life - age) / 0.25f));
        ctx.translateBy(point.x, point.y);
        ctx.rotate(age * (SplitMix::hash({seed, 32}) > 0.5f ? 13.0f : -13.0f));
        const float unit = radius * 0.2f;
        ctx.scaleBy(unit / 10, unit / 10);
        switch (prop) {
            case Prop::fishbone: drawFishbone(ctx); break;
            case Prop::yarn: drawYarn(ctx); break;
            case Prop::slipper: drawSlipper(ctx); break;
            case Prop::sock: drawSock(ctx); break;
        }
        ctx.restoreGState();
    }

    /// 连击数：「4 连击！」每多一下就弹一下
    static void drawCombo(Canvas& ctx, int count, float age, Pt point, float size) {
        const float pop = 1 + 0.45f * std::exp(-age * 12);
        drawOutlined(ctx, std::to_string(count) + " 连击！", point, size * pop, gold, crimson, -0.12f);
    }

    // MARK: Face-off

    /// 对峙：「VS」从天而降砸在两只猫中间，砸下来那一下迸一圈火星
    static void drawVersus(Canvas& ctx, float time, Pt point, float size) {
        const float start = 0.2f;
        if (!(time > start)) return;
        const float age = time - start;
        const float drop = std::max(0.0f, 1 - age / 0.16f);
        const float settle = std::max(0.0f, age - 0.16f);
        const float scale = 1 + drop * 1.6f + 0.12f * std::exp(-settle * 10) * std::sin(settle * 40);
        const Pt center{point.x, point.y - drop * size * 1.2f};
        if (age > 0.16f && age < 0.6f) {
            const float burst = (age - 0.16f) / 0.44f;
            for (int index = 0; index < 8; ++index) {
                const float angle = static_cast<float>(index) / 8 * 2 * kPi + 0.3f;
                const float reach = size * (0.5f + burst * 0.9f);
                FightArt::drawStar(ctx, Pt{point.x + std::cos(angle) * reach, point.y + std::sin(angle) * reach * 0.7f},
                                   size * 0.12f * (1 - burst));
            }
        }
        drawOutlined(ctx, "VS", center, size * scale, gold, crimson, -0.08f);
    }

    // MARK: Knockout & Celebration

    /// 结果：输的那只头顶「K.O.!」盖章、小鸟星星绕头转；赢的那只撒彩纸。time 从分出胜负开始算
    static void drawKnockout(Canvas& ctx, float time, Pt loserHead, Pt winnerHead, float size) {
        drawConfetti(ctx, time, winnerHead, size);
        drawDizzy(ctx, time, Pt{loserHead.x, loserHead.y - size * 0.15f}, size);
        drawStamp(ctx, "K.O.!", time, Pt{loserHead.x, loserHead.y - size * 0.95f}, size * 0.62f);
    }

    /// 大印章：从大到小砸下来、带点歪，砸实了抖一下，最后淡掉
    static void drawStamp(Canvas& ctx, const std::string& text, float time, Pt point, float size, float life = 2.2f) {
        if (!(time >= 0) || !(time < life)) return;
        const float slam = std::min(1.0f, time / 0.14f);
        const float wobble = time > 0.14f ? 0.06f * std::exp(-(time - 0.14f) * 9) * std::sin((time - 0.14f) * 45) : 0;
        const float scale = 2.4f - 1.4f * easeOut(slam) + wobble;
        ctx.saveGState();
        ctx.setAlpha(std::min(1.0f, (life - time) / 0.35f) * std::min(1.0f, slam * 2));
        drawOutlined(ctx, text, point, size * scale, crimson, Color::white(1), -0.14f);
        ctx.restoreGState();
    }

    /// 被打晕：三颗星星和两只小黄鸟绕着脑袋转
    static void drawDizzy(Canvas& ctx, float time, Pt head, float size) {
        ctx.saveGState();
        ctx.setAlpha(std::min(1.0f, time / 0.3f));
        for (int index = 0; index < 5; ++index) {
            const float angle = time * 4.2f + static_cast<float>(index) / 5 * 2 * kPi;
            const Pt point{head.x + std::cos(angle) * size * 0.55f, head.y + std::sin(angle) * size * 0.16f};
            // 转到后面去的小一点、淡一点（有点立体感）
            const float depth = 0.75f + 0.25f * std::sin(angle);
            if (index % 2 == 0) {
                FightArt::drawStar(ctx, point, size * 0.11f * depth);
            } else {
                drawBird(ctx, point, size * 0.16f * depth, time * 18 + static_cast<float>(index),
                         std::cos(angle + kPi / 2));
            }
        }
        ctx.restoreGState();
    }

    /// 撒彩纸：从赢家头顶往上一喷，飘着落下来
    static void drawConfetti(Canvas& ctx, float time, Pt origin, float size) {
        const float life = 1.8f;
        if (!(time < life)) return;
        const std::array<Color, 5> colors = {gold, flame, crimson, Color{0.30f, 0.70f, 1, 1}, Color{0.45f, 0.85f, 0.45f, 1}};
        ctx.saveGState();
        ctx.setAlpha(std::min(1.0f, (life - time) / 0.4f));
        for (int index = 0; index < 16; ++index) {
            const float spread = (SplitMix::hash({index, 41}) - 0.5f) * 1.8f;
            const float lift = size * (1.6f + SplitMix::hash({index, 42}) * 1.2f);
            const float fall = std::max(0.0f, time - 0.33f);
            const float x = origin.x + spread * size * 1.3f * std::min(1.0f, time * 2.2f) +
                            std::sin(time * 6 + static_cast<float>(index)) * size * 0.08f;
            const float y = origin.y - lift * std::min(1.0f, time * 3) + size * 1.1f * fall * fall * 2.2f;
            ctx.saveGState();
            ctx.translateBy(x, y);
            ctx.rotate(time * (4 + static_cast<float>(index % 5)) + static_cast<float>(index));
            ctx.setFillColor(colors[static_cast<size_t>(index) % colors.size()]);
            const float flutter = std::fabs(std::cos(time * 9 + static_cast<float>(index)));
            ctx.fill(Rect{-size * 0.05f, -size * 0.03f * flutter, size * 0.1f, size * 0.06f * flutter});
            ctx.restoreGState();
        }
        ctx.restoreGState();
    }

    // MARK: Strike

    /// 一记命中（八角笼里一拳一拳打的时候）：漫画爆炸星 + 「啪！」，重击再加冲击波
    static void drawImpact(Canvas& ctx, Pt point, float age, float size, bool heavy, const std::string& label) {
        const float life = 0.42f;
        if (!(age >= 0) || !(age < life)) return;
        if (heavy) drawShockwave(ctx, point, age, size * 1.6f);
        const float grow = age < 0.08f ? age / 0.08f * 1.25f : 1.25f - 0.25f * std::min(1.0f, (age - 0.08f) / 0.1f);
        const float radius =
            size * (heavy ? 0.62f : 0.46f) * grow * (1 - std::max(0.0f, age - 0.28f) / 0.14f * 0.8f);
        Path path;
        const int spikes = 12;
        for (int index = 0; index < spikes * 2; ++index) {
            const float angle = static_cast<float>(index) / static_cast<float>(spikes * 2) * 2 * kPi;
            const float jag = SplitMix::hash({index, static_cast<int>(point.x), 51}) * 0.25f;
            const float length = index % 2 == 0 ? radius * (1 - jag) : radius * 0.55f;
            const Pt spot{point.x + std::cos(angle) * length, point.y + std::sin(angle) * length};
            if (index == 0) {
                path.move(spot);
            } else {
                path.line(spot);
            }
        }
        path.close();
        ctx.saveGState();
        ctx.beginPath();
        ctx.addPath(path);
        ctx.setFillColor(heavy ? flame : gold);
        ctx.fillPath();
        ctx.beginPath();
        ctx.addPath(path);
        ctx.setStrokeColor(ink);
        ctx.setLineWidth(std::max(1.0f, size * 0.04f));
        ctx.strokePath();
        ctx.restoreGState();
        drawOutlined(ctx, label, point, radius * 0.75f, Color::white(1), ink, -0.1f);
    }

    // MARK: Helpers

    static float easeOut(float value) {
        const float clamped = std::min(1.0f, std::max(0.0f, value));
        return 1 - (1 - clamped) * (1 - clamped);
    }

    /// 描边粗体字（漫画字）：绕 point 居中、可以歪一点。Mac 用 CoreText 的 strokeWidth 描边；
    /// Canvas 没有文字描边，就在一圈 12 个方向各垫一层描边色，再盖上填充色
    static void drawOutlined(Canvas& ctx, const std::string& text, Pt point, float size, const Color& fill,
                             const Color& stroke, float angle) {
        if (!(size > 1)) return;
        const Font font{size, 0.62f};
        const Size box = ctx.measureText(text, font);
        ctx.saveGState();
        ctx.translateBy(point.x, point.y);
        ctx.rotate(angle);
        const Pt topLeft{-box.width / 2, -box.height / 2};
        const float outline = size * 0.09f;
        for (int index = 0; index < 12; ++index) {
            const float around = static_cast<float>(index) / 12 * 2 * kPi;
            ctx.drawText(text, font, stroke,
                         Pt{topLeft.x + std::cos(around) * outline, topLeft.y + std::sin(around) * outline});
        }
        ctx.drawText(text, font, fill, topLeft);
        ctx.restoreGState();
    }

private:
    /// 小黄鸟（晕头转向那种）：圆身子、小三角嘴、一扇一扇的翅膀
    static void drawBird(Canvas& ctx, Pt point, float size, float flap, float facing) {
        ctx.saveGState();
        ctx.translateBy(point.x, point.y);
        ctx.scaleBy(facing >= 0 ? 1.0f : -1.0f, 1);
        ctx.setFillColor(gold);
        ctx.fillEllipse(Rect{-size * 0.5f, -size * 0.4f, size, size * 0.8f});
        ctx.setFillColor(flame);
        ctx.beginPath();
        ctx.move(Pt{size * 0.45f, -size * 0.08f});
        ctx.addLine(Pt{size * 0.75f, 0});
        ctx.addLine(Pt{size * 0.45f, size * 0.1f});
        ctx.fillPath();
        ctx.setFillColor(ink);
        ctx.fillEllipse(Rect{size * 0.15f, -size * 0.18f, size * 0.12f, size * 0.12f});
        const float wing = std::sin(flap) * size * 0.35f;
        ctx.setFillColor(Color{0.95f, 0.72f, 0.12f, 1});
        ctx.beginPath();
        ctx.move(Pt{-size * 0.25f, -size * 0.05f});
        ctx.addLine(Pt{-size * 0.05f, -size * 0.05f - wing});
        ctx.addLine(Pt{size * 0.1f, -size * 0.02f});
        ctx.fillPath();
        ctx.restoreGState();
    }

    /// 以下几样东西都画在 20×20 的格子里（中心是原点）
    static void drawFishbone(Canvas& ctx) {
        ctx.setLineCap(LineCap::Round);
        // 先描一道深色边，浅色桌面上也看得见
        const std::array<std::pair<float, Color>, 2> passes = {std::pair<float, Color>{3.8f, ink},
                                                               std::pair<float, Color>{2.2f, Color::white(0.97f)}};
        for (const auto& [width, color] : passes) {
            ctx.setStrokeColor(color);
            ctx.setLineWidth(width);
            ctx.beginPath();
            ctx.move(Pt{-8, 0});
            ctx.addLine(Pt{6, 0});
            for (int rib = 0; rib < 3; ++rib) {
                const float x = -4 + static_cast<float>(rib) * 3.5f;
                ctx.move(Pt{x, -4});
                ctx.addLine(Pt{x + 1.5f, 4});
            }
            ctx.strokePath();
        }
        ctx.setFillColor(Color::white(0.97f));
        ctx.fillEllipse(Rect{4, -3.5f, 7, 7});
        ctx.beginPath();
        ctx.move(Pt{-8, 0});
        ctx.addLine(Pt{-12, -4});
        ctx.addLine(Pt{-12, 4});
        ctx.fillPath();
        ctx.setFillColor(ink);
        ctx.fillEllipse(Rect{7.5f, -1.5f, 1.8f, 1.8f});
    }

    static void drawYarn(Canvas& ctx) {
        const Color pink{0.95f, 0.45f, 0.62f, 1};
        ctx.setFillColor(pink);
        ctx.fillEllipse(Rect{-7, -7, 14, 14});
        ctx.setStrokeColor(Color{0.78f, 0.28f, 0.45f, 1});
        ctx.setLineWidth(1.1f);
        for (const float offset : {-3.0f, 0.0f, 3.0f}) {
            ctx.beginPath();
            ctx.addArc(Pt{offset - 6, offset}, 9, -0.6f, 0.7f, false);
            ctx.strokePath();
        }
        ctx.setStrokeColor(pink);
        ctx.setLineWidth(1.4f);
        ctx.beginPath();
        ctx.move(Pt{6, 4});
        ctx.addCurve(Pt{14, 8}, Pt{9, 9}, Pt{11, 2});
        ctx.strokePath();
    }

    static void drawSlipper(Canvas& ctx) {
        Path sole;
        sole.roundedRect(Rect{-10, -4.5f, 20, 9}, 4.5f, 4.5f);
        ctx.setFillColor(Color{0.35f, 0.62f, 0.95f, 1});
        ctx.beginPath();
        ctx.addPath(sole);
        ctx.fillPath();
        Path strap;
        strap.roundedRect(Rect{1, -6, 8, 12}, 3, 3);
        ctx.setFillColor(Color{0.95f, 0.95f, 1, 1});
        ctx.beginPath();
        ctx.addPath(strap);
        ctx.fillPath();
    }

    static void drawSock(Canvas& ctx) {
        ctx.beginPath();
        ctx.move(Pt{-4, -9});
        ctx.addLine(Pt{3, -9});
        ctx.addLine(Pt{3, 2});
        ctx.addQuadCurve(Pt{-1, 9}, Pt{10, 9});
        ctx.addLine(Pt{-7, 9});
        ctx.addQuadCurve(Pt{-4, 3}, Pt{-9, 5});
        ctx.closePath();
        ctx.setFillColor(Color{0.98f, 0.96f, 0.90f, 1});
        ctx.fillPath();
        ctx.setFillColor(crimson);
        ctx.fill(Rect{-4, -9, 7, 3});
        ctx.fill(Rect{-4, -4, 7, 1.6f});
    }
};

}  // namespace coolcat
