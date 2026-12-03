#pragma once
// 由 Sources/CatWalkerKick.swift 逐函数翻译（extension CatRenderer）。
// 侧身小猫踢文件的那一脚：瞄准 → 身子后仰、近侧前腿往后上方收 → 一甩踢出去（腿停在多高，文件就往多高飞）→ 收回来。
// 时间轴和 RoamDirector.Kick 对齐；都画在身体变换里（y 向下，朝右）
// 本文件在 CatRenderer.hpp 里、class CatRenderer 定义之后被 include；成员声明见 CatRendererWalker.inc。
#include <algorithm>
#include <cmath>
#include "Canvas.hpp"
#include "CatRoam.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"

namespace coolcat {

inline float CatRenderer::smoothStep(float value) {
    const float clamped = std::max(0.0f, std::min(1.0f, value));
    return clamped * clamped * (3 - 2 * clamped);
}

inline float CatRenderer::mix(float from, float target, float amount) { return from + (target - from) * amount; }

/// 0...1 的缓出（甩腿：一开始最快）
inline float CatRenderer::easeOut(float value) { return 1 - (1 - value) * (1 - value); }

/// 某一段里走了多少（0...1）
inline float CatRenderer::progress(float time, float start, float end) {
    return std::max(0.0f, std::min(1.0f, (time - start) / (end - start)));
}

/// 踢到最高时腿的方向：仰角越大腿抬得越高（压缩一点，不至于竖成一根棍）
inline float CatRenderer::kickTopAlpha(float angle) { return 1.25f + angle * 0.85f; }

/// 身子：蓄力时后仰下沉，踢出去时往前一送，再慢慢回正
inline CatRenderer::KickBodyPose CatRenderer::kickBody(float time) {
    if (time < KickTiming::aimEnd) return KickBodyPose{0, 0};
    if (time < KickTiming::windupEnd) {
        const float windup = smoothStep(progress(time, KickTiming::aimEnd, KickTiming::windupEnd));
        return KickBodyPose{-0.16f * windup, 4 * windup};
    }
    if (time < KickTiming::strikeEnd) {
        const float strike = easeOut(progress(time, KickTiming::windupEnd, KickTiming::strikeEnd));
        return KickBodyPose{-0.16f + 0.28f * strike, 4 - 3 * strike};
    }
    if (time < KickTiming::holdEnd) {
        const float hold = progress(time, KickTiming::strikeEnd, KickTiming::holdEnd);
        return KickBodyPose{0.12f - 0.05f * hold, 1};
    }
    const float recover = smoothStep(progress(time, KickTiming::holdEnd, KickTiming::total));
    return KickBodyPose{0.07f * (1 - recover), 1 - recover};
}

/// 蓄力到踢出去这段眯着眼（使劲）
inline bool CatRenderer::kickFocused(float time) {
    return time >= KickTiming::aimEnd * 0.6f && time < KickTiming::strikeEnd + 0.05f;
}

inline CatRenderer::KickLeg CatRenderer::kickLeg(float time, float angle, float rest) {
    const float top = kickTopAlpha(angle);
    if (time < KickTiming::aimEnd) return KickLeg{kickStandAlpha, rest, 0};
    if (time < KickTiming::windupEnd) {
        // 爪子往后上方收起来（离地），看得出在蓄力
        const float windup = smoothStep(progress(time, KickTiming::aimEnd, KickTiming::windupEnd));
        return KickLeg{mix(kickStandAlpha, kickBackAlpha, windup), mix(rest, kickWindupLength, windup), windup};
    }
    if (time < KickTiming::strikeEnd) {
        const float strike = easeOut(progress(time, KickTiming::windupEnd, KickTiming::strikeEnd));
        return KickLeg{mix(kickBackAlpha, top, strike), mix(kickWindupLength, kickReachLength, strike),
                       0.9f * (1 - strike)};
    }
    if (time < KickTiming::holdEnd) {
        // 腿停在半空，微微往回落一点
        const float hold = progress(time, KickTiming::strikeEnd, KickTiming::holdEnd);
        return KickLeg{top - 0.08f * hold, kickReachLength, 0};
    }
    const float recover = smoothStep(progress(time, KickTiming::holdEnd, KickTiming::total));
    return KickLeg{mix(top - 0.08f, kickStandAlpha, recover), mix(kickReachLength, rest, recover),
                   0.35f * std::sin(kPi * recover)};
}

/// 近侧前腿的爪子落在哪、弯多少（给走路那套画腿的代码用）
inline CatRenderer::LegEnd CatRenderer::kickLegEnd(Pt joint, float groundY, float time, float angle) {
    const float rest = (groundY - joint.y) / std::cos(kickStandAlpha);
    const KickLeg leg = kickLeg(time, angle, rest);
    const Pt end{joint.x + leg.length * std::sin(leg.alpha), joint.y + leg.length * std::cos(leg.alpha)};
    return LegEnd{end, leg.fold};
}

/// 踢出去时爪子划过的两道弧线（深色描边 + 白芯：深色、浅色背景上都看得见）
inline void CatRenderer::drawKickSwoosh(Canvas& ctx, Pt shoulder, float groundY, float time, float angle) {
    const float fadeEnd = KickTiming::holdEnd + 0.1f;
    if (!(time > KickTiming::windupEnd + 0.02f && time < fadeEnd)) return;
    const float fade = time < KickTiming::strikeEnd ? 1 : 1 - progress(time, KickTiming::strikeEnd, fadeEnd);
    const float rest = (groundY - shoulder.y) / std::cos(kickStandAlpha);
    const float current = kickLeg(std::min(time, KickTiming::strikeEnd), angle, rest).alpha;
    // 只画往前甩的那一段：弧线不要扫到地面以下
    const float start = std::max(0.55f, current - 1.3f);
    const float finish = current - 0.12f;
    if (!(finish > start + 0.05f)) return;
    ctx.saveGState();
    ctx.setLineCap(LineCap::Round);
    struct Stroke {
        float radius;
        float width;
    };
    for (const Stroke& arc : {Stroke{kickReachLength + 7, 2.2f}, Stroke{kickReachLength - 5, 1.6f}}) {
        Path path;
        const int steps = 14;
        for (int step = 0; step <= steps; ++step) {
            const float along = start + (finish - start) * static_cast<float>(step) / static_cast<float>(steps);
            const Pt point{shoulder.x + arc.radius * std::sin(along), shoulder.y + arc.radius * std::cos(along)};
            if (step == 0) {
                path.move(point);
            } else {
                path.addLine(point);
            }
        }
        ctx.addPath(path);
        ctx.setStrokeColor(Color::white(0, 0.28f * fade));
        ctx.setLineWidth(arc.width + 1.6f);
        ctx.strokePath();
        ctx.addPath(path);
        ctx.setStrokeColor(Color::white(1, 0.9f * fade));
        ctx.setLineWidth(arc.width);
        ctx.strokePath();
    }
    ctx.restoreGState();
}

/// 踢中那一下：爪尖前面炸开一颗黄色的「砰」星，带几道放射线
inline void CatRenderer::drawKickImpact(Canvas& ctx, Pt shoulder, float groundY, float time, float angle) {
    const float duration = 0.24f;
    if (!(time >= KickTiming::contact && time < KickTiming::contact + duration)) return;
    const float burst = (time - KickTiming::contact) / duration;
    const Pt paw = kickLegEnd(shoulder, groundY, KickTiming::contact, angle).end;
    const Pt center{paw.x + 9, paw.y - 2};
    const float outer = 7 + 10 * burst;
    const float inner = outer * 0.45f;
    const float alpha = 1 - burst * burst;
    Path star;
    const int spikes = 8;
    for (int corner = 0; corner < spikes * 2; ++corner) {
        const float radius = corner % 2 == 0 ? outer : inner;
        const float direction = static_cast<float>(corner) * kPi / static_cast<float>(spikes) + 0.2f;
        const Pt point{center.x + radius * std::cos(direction), center.y + radius * std::sin(direction)};
        if (corner == 0) {
            star.move(point);
        } else {
            star.addLine(point);
        }
    }
    star.closeSubpath();
    ctx.saveGState();
    ctx.addPath(star);
    ctx.setFillColor(rgb(0xFFD84D, alpha));
    ctx.fillPath();
    ctx.addPath(star);
    ctx.setStrokeColor(rgb(0x5A3A10, 0.8f * alpha));
    ctx.setLineWidth(1.2f);
    ctx.strokePath();
    // 放射线
    ctx.setStrokeColor(rgb(0xFFF3C4, 0.9f * alpha));
    ctx.setLineWidth(1.6f);
    ctx.setLineCap(LineCap::Round);
    for (int ray = 0; ray < 5; ++ray) {
        const float direction = -0.9f + static_cast<float>(ray) * 0.45f;
        const float nearR = outer + 2;
        const float farR = outer + 6 + 6 * burst;
        ctx.move(Pt{center.x + nearR * std::cos(direction), center.y + nearR * std::sin(direction)});
        ctx.addLine(Pt{center.x + farR * std::cos(direction), center.y + farR * std::sin(direction)});
    }
    ctx.strokePath();
    ctx.restoreGState();
}

}  // namespace coolcat
