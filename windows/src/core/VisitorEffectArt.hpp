#pragma once
// 客人猫身上的互动特效：Sources/VisitorEffectArt.swift 逐函数翻译。
//   · extension CatRenderer.WalkerPose { apply } → CatRenderer::apply(pose, look)（声明在 CatRendererVisits.inc）
//   · extension RoamView { drawEffects … } → struct VisitorEffectArt 的 static 函数：RoamView 是 macOS 的 NSView，
//     这里把它用到的两个属性（pose、effects）作为参数传进来；RoamView 本身（窗口、名字牌、点击）归 Windows 外壳
//   · VisitorLookPreview（`--render-visitor-looks` 调试出图）不移植
// 本文件在 CatRenderer.hpp 里、class CatRenderer 定义之后被 include。
#include <cmath>
#include <string>
#include <vector>
#include "Canvas.hpp"
#include "Color.hpp"
#include "FightArt.hpp"
#include "Geometry.hpp"
#include "VisitInteraction.hpp"

namespace coolcat {

// MARK: - Look → Pose

inline void CatRenderer::apply(WalkerPose& pose, const VisitorLook& look) {
    pose.pose = look.pose;
    pose.facing = look.facing;
    pose.phase = look.phase;
    pose.air = look.air;
    pose.shake = look.shake;
    pose.crouchProgress = look.crouch;
    pose.runBlend = 0.0f;
    pose.moveBlend = look.pose == RoamPose::walk ? 1.0f : 0.0f;
    pose.landProgress = 0.0f;
    pose.skidding = false;
    pose.turnScale = std::nullopt;
    pose.peekEdge = std::nullopt;
    pose.peekReveal = 0;
    pose.sink = 0;
    pose.curl = 0;
    pose.asleep = false;
    pose.hunting = false;
    pose.tap = 0;
    pose.signLines = {};
    pose.feedAge = look.feedAge;
}

// MARK: - Effects

/// extension RoamView 的画特效部分（pose = RoamView.pose，effects = RoamView.effects）
struct VisitorEffectArt {
    /// 头大概在哪（画布坐标，y 朝下）：站着 / 走着头在前上方，坐着头在脚正上方，趴扁了头更低
    static Pt headPoint(const CatRenderer::WalkerPose& pose) {
        const Pt feet = CatRenderer::walkerFeet;
        switch (pose.pose) {
            case RoamPose::sit: return Pt{feet.x + pose.facing * 2, feet.y - 80};
            case RoamPose::stalk:
            case RoamPose::crouch: return Pt{feet.x + pose.facing * 27, feet.y - 60};
            default: return Pt{feet.x + pose.facing * 27, feet.y - 68};
        }
    }

    /// 画互动特效。front = false 画在猫后面（木桩），true 画在猫前面（绳子、金星、怒气、小鱼干）
    static void drawEffects(Canvas& ctx, const CatRenderer::WalkerPose& pose, const std::vector<VisitorEffect>& effects,
                            bool front) {
        // 打架落下的身上的伤（抓痕、站着时拄的拐杖）：脑袋上的伤已经画进头里了
        if (front && !pose.injuries.empty()) {
            FightArt::drawBodyInjuries(ctx, pose.injuries, pose.pose, pose.facing);
        }
        for (const VisitorEffect& effect : effects) {
            if (front && drawFightEffect(ctx, pose, effect)) continue;
            switch (effect.kind) {
                case VisitorEffect::Kind::leash:
                    if (front) {
                        drawRope(ctx, pose, CatRenderer::walkerFeet.x + effect.stakeOffset, effect.taut);
                    } else {
                        drawStake(ctx, CatRenderer::walkerFeet.x + effect.stakeOffset);
                    }
                    break;
                case VisitorEffect::Kind::stars:
                    if (front) drawStars(ctx, pose, effect.progress);
                    break;
                case VisitorEffect::Kind::anger:
                    if (front) {
                        const float bob = std::sin(effect.progress * kPi * 6) * 1.5f;
                        const Pt head = headPoint(pose);
                        drawEmoji(ctx, "💢", 17, Pt{head.x + pose.facing * 26, head.y - 40 + bob});
                    }
                    break;
                default: break;
            }
        }
    }

    /// 打架的特效：对峙炸毛、打输掉眼泪、打赢冒小星星。画了返回 true
    static bool drawFightEffect(Canvas& ctx, const CatRenderer::WalkerPose& pose, const VisitorEffect& effect) {
        switch (effect.kind) {
            case VisitorEffect::Kind::hackles: FightArt::drawHackles(ctx, pose.facing); break;
            case VisitorEffect::Kind::tear: FightArt::drawTear(ctx, pose.facing); break;
            case VisitorEffect::Kind::victory: {
                const float bob = std::sin(pose.time * 5) * 2;
                const Pt head = headPoint(pose);
                FightArt::drawStar(ctx, Pt{head.x - pose.facing * 34, head.y - 34 + bob}, 6);
                FightArt::drawStar(ctx, Pt{head.x + pose.facing * 30, head.y - 46 - bob}, 4.5f);
                break;
            }
            default: return false;
        }
        return true;
    }

    /// 钉在地上的小木桩
    static void drawStake(Canvas& ctx, float centerX) {
        const float ground = CatRenderer::walkerFeet.y;
        const Rect post{centerX - 3, ground - 18, 6, 19};
        ctx.saveGState();
        ctx.setFillColor(Color{0.55f, 0.38f, 0.22f, 1});
        ctx.fill(post);
        ctx.setFillColor(Color{0.40f, 0.27f, 0.15f, 1});
        ctx.fill(Rect{post.minX(), post.minY(), post.width, 3});
        ctx.setStrokeColor(Color::white(0.2f, 0.6f));
        ctx.setLineWidth(0.8f);
        ctx.stroke(post);
        ctx.restoreGState();
    }

    /// 木桩顶到脖子的绳子：拽紧了是直的，松着往下垂
    static void drawRope(Canvas& ctx, const CatRenderer::WalkerPose& pose, float stakeX, bool taut) {
        const float ground = CatRenderer::walkerFeet.y;
        const Pt head = headPoint(pose);
        const Pt from{stakeX, ground - 16};
        const Pt neck{head.x - pose.facing * 10, head.y + 26};
        const float sag = taut ? 0.0f : 14.0f;
        const Pt control{(from.x + neck.x) / 2, std::max(from.y, neck.y) + sag};
        ctx.saveGState();
        ctx.setLineCap(LineCap::Round);
        ctx.setStrokeColor(Color{0.80f, 0.25f, 0.22f, 1});
        ctx.setLineWidth(2.2f);
        ctx.move(from);
        ctx.addQuadCurve(neck, control);
        ctx.strokePath();
        // 脖子上的绳圈
        ctx.setLineWidth(2.6f);
        ctx.strokeEllipse(Rect{neck.x - 4, neck.y - 3, 8, 6});
        ctx.restoreGState();
    }

    /// 头顶上绕圈的三颗小星星，快缓过来时淡掉
    static void drawStars(Canvas& ctx, const CatRenderer::WalkerPose& pose, float progress) {
        const Pt head = headPoint(pose);
        const Pt center{head.x, head.y - 38};
        const float fade = progress > 0.8f ? (1 - progress) / 0.2f : 1;
        for (int index = 0; index < 3; ++index) {
            const float angle = progress * kPi * 5 + static_cast<float>(index) * 2 * kPi / 3;
            const Pt point{center.x + std::cos(angle) * 20, center.y + std::sin(angle) * 6};
            drawEmoji(ctx, "⭐️", 10 + std::sin(angle) * 2, point, fade);
        }
    }

    /// emoji 字：彩色字形不吃前景色，淡出靠整体 alpha（和 Swift 一样两样都设）
    static void drawEmoji(Canvas& ctx, const std::string& emoji, float size, Pt center, float alpha = 1) {
        const Font font{size, 0};
        const Size box = ctx.measureText(emoji, font);
        ctx.setAlpha(alpha);
        ctx.drawText(emoji, font, Color::white(0, alpha), Pt{center.x - box.width / 2, center.y - box.height / 2});
        ctx.setAlpha(1);
    }
};

}  // namespace coolcat
