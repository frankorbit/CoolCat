#pragma once
// 由 Sources/CatWalkerInjuries.swift 逐函数翻译（extension CatRenderer）。
// 打输了脑袋上的伤直接画进侧身小猫的头里：头上的包、肿起来的脸颊是脑袋轮廓的一部分（同色填充、同一条外轮廓线），
// 熊猫眼的淤青在眼睛下层、眼皮肿得耷拉下来，纱布和创可贴最后叠上去。坐标都是 drawWalkerHead 里的头部局部坐标
// （头心在原点，rad 是头的半径，faceX 是脸的中线，yaw 是转身朝向 -1...1）
// 本文件在 CatRenderer.hpp 里、class CatRenderer 定义之后被 include；成员声明见 CatRendererWalker.inc。
#include <algorithm>
#include <cmath>
#include <optional>
#include <unordered_set>
#include <vector>
#include "Canvas.hpp"
#include "Color.hpp"
#include "FightArt.hpp"
#include "Geometry.hpp"
#include "Path.hpp"
#include "VisitFight.hpp"
#include "VisitProtocol.hpp"

namespace coolcat {

/// 头上的包：两只耳朵中间、头顶往上鼓
inline Rect CatRenderer::bumpRect(float rad, float faceX) {
    return Rect{faceX * 0.3f - rad * 0.40f, -rad * 1.30f, rad * 0.80f, rad * 0.70f};
}

/// 肿起来的脸颊：脸朝的那一侧、嘴边往外鼓出脑袋的轮廓
inline Rect CatRenderer::cheekRect(float rad, float faceX) {
    return Rect{faceX + rad * 0.58f - rad * 0.42f, rad * 0.36f - rad * 0.38f, rad * 0.84f, rad * 0.74f};
}

/// 让脑袋轮廓鼓出来的部分：和脑袋一起填色、一起描外轮廓
inline std::vector<Path> CatRenderer::injuryLobes(float rad, float faceX,
                                                  const std::unordered_set<FightInjury>& injuries) {
    std::vector<Path> lobes;
    if (injuries.count(FightInjury::bump)) {
        lobes.push_back(Path::ellipseIn(bumpRect(rad, faceX)));
    }
    if (injuries.count(FightInjury::swollenFace)) {
        lobes.push_back(Path::ellipseIn(cheekRect(rad, faceX)));
    }
    return lobes;
}

/// 鼓包里透出来的红（在脑袋的裁剪区里画，花纹、嘴套之后）
inline void CatRenderer::drawInjuryTints(Canvas& ctx, float rad, float faceX,
                                         const std::unordered_set<FightInjury>& injuries) {
    if (injuries.count(FightInjury::bump)) {
        const Rect rect = bumpRect(rad, faceX);
        fillGlow(ctx, Pt{rect.midX(), rect.minY() + rect.height * 0.3f}, rect.width * 0.6f, swellRed.withAlpha(0.9f));
    }
    if (injuries.count(FightInjury::swollenFace)) {
        const Rect rect = cheekRect(rad, faceX);
        fillGlow(ctx, Pt{rect.midX() + rad * 0.06f, rect.midY()}, rect.width * 0.6f, swellRed.withAlpha(0.7f));
    }
}

/// 熊猫眼的淤青：眼睛外面一圈青紫，往外慢慢淡掉；画在眼睛下层，不挡眼睛
inline void CatRenderer::drawBruise(Canvas& ctx, const EyeShape& eye, const std::vector<Path>& clip) {
    const Pt center = eye.center;
    ctx.saveGState();
    for (const Path& part : clip) ctx.addPath(part);
    ctx.clip();
    // 压扁一点：淤青比眼睛略宽、往下多淤一些
    ctx.translateBy(center.x, center.y + eye.radiusY * 0.18f);
    ctx.scaleBy(1.12f, 1);
    const std::vector<GradientStop> colors = {
        {0, bruiseColor.withAlpha(0.85f)}, {0.45f, bruiseColor.withAlpha(0.35f)}, {1, bruiseColor.withAlpha(0)}};
    const float size = std::max(eye.radiusX, eye.radiusY);
    ctx.drawRadialGradient(colors, Pt{0, 0}, size * 0.9f, Pt{0, 0}, size * 1.7f, GradientExtend{true, false});
    ctx.restoreGState();
}

/// 被打的那只眼睛肿得眯起来：上眼皮（淤青色）盖下来三分之一
inline void CatRenderer::drawSwollenLid(Canvas& ctx, const EyeShape& eye, const Color& fur, const Color& outline) {
    const Pt center = eye.center;
    const Color lidColor = HexColor::mix(fur, bruiseColor, 0.55f);
    Path lid;
    const float edgeY = center.y - eye.radiusY * 0.22f;
    lid.move(Pt{center.x - eye.radiusX * 1.15f, edgeY});
    lid.addQuadCurve(Pt{center.x + eye.radiusX * 1.15f, edgeY}, Pt{center.x, edgeY + eye.radiusY * 0.38f});
    lid.addLine(Pt{center.x + eye.radiusX * 1.15f, center.y - eye.radiusY * 1.25f});
    lid.addLine(Pt{center.x - eye.radiusX * 1.15f, center.y - eye.radiusY * 1.25f});
    lid.closeSubpath();
    ctx.saveGState();
    ctx.addEllipse(Rect{center.x - eye.radiusX * 1.05f, center.y - eye.radiusY * 1.05f, eye.radiusX * 2.1f,
                        eye.radiusY * 2.1f});
    ctx.clip();
    ctx.setFillColor(lidColor);
    ctx.addPath(lid);
    ctx.fillPath();
    ctx.restoreGState();
    ctx.setStrokeColor(outline.withAlpha(0.85f));
    ctx.setLineWidth(1.2f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{center.x - eye.radiusX * 0.95f, edgeY + eye.radiusY * 0.02f});
    ctx.addQuadCurve(Pt{center.x + eye.radiusX * 0.95f, edgeY + eye.radiusY * 0.02f},
                     Pt{center.x, edgeY + eye.radiusY * 0.36f});
    ctx.strokePath();
}

/// 纱布、创可贴、包上的高光和「一跳一跳疼」的短线：叠在最上层
inline void CatRenderer::drawHeadDressings(Canvas& ctx, const InjuredHead& injured, const std::vector<Path>& head,
                                           const Path& farEar, const Color& outline) {
    const float rad = injured.rad, faceX = injured.faceX, yaw = injured.yaw;
    const std::unordered_set<FightInjury>& injuries = injured.injuries;
    if (injuries.count(FightInjury::bump)) {
        const Rect rect = bumpRect(rad, faceX);
        ctx.setFillColor(Color::white(1, 0.8f));
        ctx.fillEllipse(Rect{rect.minX() + rect.width * 0.22f, rect.minY() + rect.height * 0.16f, rect.width * 0.26f,
                             rect.height * 0.18f});
        drawThrobs(ctx, Pt{rect.midX(), rect.minY() + rect.height * 0.35f}, rect.width * 0.62f, outline);
    }
    if (injuries.count(FightInjury::swollenFace)) {
        const Rect rect = cheekRect(rad, faceX);
        FightArt::drawPlaster(ctx, Pt{rect.midX() + rad * 0.1f, rect.midY() + rad * 0.02f}, rad * 0.5f, rad * 0.17f,
                              -0.6f * (yaw >= 0 ? 1.0f : -1.0f));
    }
    if (injuries.count(FightInjury::tornEar)) {
        drawEarBandage(ctx, farEar, rad);
    }
    if (injuries.count(FightInjury::headBandage)) {
        drawHeadBand(ctx, rad, yaw, head);
    }
}

/// 头上缠一圈纱布：贴着脑门绕过去（裁在脑袋里），后脑勺露出一个结
inline void CatRenderer::drawHeadBand(Canvas& ctx, float rad, float yaw, const std::vector<Path>& head) {
    Path band;
    band.move(Pt{-rad * 1.3f, -rad * 0.62f});
    band.addQuadCurve(Pt{rad * 1.3f, -rad * 0.62f}, Pt{0, -rad * 0.86f});
    band.addLine(Pt{rad * 1.3f, -rad * 0.30f});
    band.addQuadCurve(Pt{-rad * 1.3f, -rad * 0.30f}, Pt{0, -rad * 0.54f});
    band.closeSubpath();
    ctx.saveGState();
    for (const Path& part : head) ctx.addPath(part);
    ctx.clip();
    ctx.setFillColor(FightArt::gauze);
    ctx.addPath(band);
    ctx.fillPath();
    // 纱布的纹路：几道斜线
    ctx.addPath(band);
    ctx.clip();
    ctx.setStrokeColor(FightArt::gauzeLine.withAlpha(0.7f));
    ctx.setLineWidth(0.7f);
    float stripeX = -rad * 1.3f;
    while (stripeX < rad * 1.3f) {
        ctx.move(Pt{stripeX, -rad * 0.3f});
        ctx.addLine(Pt{stripeX + rad * 0.25f, -rad * 0.9f});
        stripeX += rad * 0.2f;
    }
    ctx.strokePath();
    ctx.restoreGState();
    ctx.saveGState();
    for (const Path& part : head) ctx.addPath(part);
    ctx.clip();
    ctx.setStrokeColor(FightArt::gauzeLine);
    ctx.setLineWidth(1);
    ctx.addPath(band);
    ctx.strokePath();
    ctx.restoreGState();
    drawBandageKnot(ctx, rad, yaw);
}

/// 后脑勺的结：两条小尾巴
inline void CatRenderer::drawBandageKnot(Canvas& ctx, float rad, float yaw) {
    const Pt knot{-rad * 1.0f * (yaw >= 0 ? 1.0f : -1.0f), -rad * 0.48f};
    for (float angle : {-0.6f, 0.45f}) {
        ctx.saveGState();
        ctx.translateBy(knot.x, knot.y);
        ctx.rotate((yaw >= 0 ? kPi : 0) + angle);
        const Path tail =
            Path::roundedRectIn(Rect{0, -rad * 0.07f, rad * 0.42f, rad * 0.14f}, rad * 0.06f, rad * 0.06f);
        ctx.setFillColor(FightArt::gauze);
        ctx.addPath(tail);
        ctx.fillPath();
        ctx.setStrokeColor(FightArt::gauzeLine);
        ctx.setLineWidth(0.9f);
        ctx.addPath(tail);
        ctx.strokePath();
        ctx.restoreGState();
    }
}

/// 耳朵尖缠一圈纱布（裁在耳朵里，跟着耳朵的形状），渗一点红
inline void CatRenderer::drawEarBandage(Canvas& ctx, const Path& ear, float rad) {
    const Rect box = ear.bounds();
    const Rect wrap{box.minX() - 2, box.minY() + box.height * 0.18f, box.width + 4, box.height * 0.36f};
    ctx.saveGState();
    ctx.addPath(ear);
    ctx.clip();
    ctx.setFillColor(FightArt::gauze);
    ctx.fill(wrap);
    ctx.setStrokeColor(FightArt::gauzeLine);
    ctx.setLineWidth(0.8f);
    for (int step = 1; step < 4; ++step) {
        const float lineY = wrap.minY() + wrap.height * static_cast<float>(step) / 4;
        ctx.move(Pt{wrap.minX(), lineY + 1.5f});
        ctx.addLine(Pt{wrap.maxX(), lineY - 1.5f});
    }
    ctx.strokePath();
    ctx.setFillColor(swellRed.withAlpha(0.75f));
    ctx.fillEllipse(Rect{wrap.midX() - rad * 0.05f, wrap.midY() - rad * 0.06f, rad * 0.12f, rad * 0.1f});
    ctx.restoreGState();
}

/// 包上冒的「一跳一跳疼」：三道往外放的短弧线
inline void CatRenderer::drawThrobs(Canvas& ctx, Pt center, float radius, const Color& color) {
    ctx.setStrokeColor(color.withAlpha(0.9f));
    ctx.setLineWidth(1.4f);
    ctx.setLineCap(LineCap::Round);
    for (float angle : {-2.3f, -1.57f, -0.84f}) {
        const Pt inner{center.x + std::cos(angle) * radius, center.y + std::sin(angle) * radius};
        const Pt outer{center.x + std::cos(angle) * radius * 1.45f, center.y + std::sin(angle) * radius * 1.45f};
        ctx.move(inner);
        ctx.addLine(outer);
    }
    ctx.strokePath();
}

/// 一团往外淡掉的颜色
inline void CatRenderer::fillGlow(Canvas& ctx, Pt center, float radius, const Color& color) {
    const std::vector<GradientStop> colors = {{0, color}, {1, color.withAlpha(0)}};
    ctx.drawRadialGradient(colors, center, 0, center, radius);
}

/// 伤腿缠三圈绷带：裁在腿里、紧挨着爪子往上缠，腿抬起来绷带跟着走
inline void CatRenderer::drawLegBandage(Canvas& ctx, const WalkerLimb& leg, const Color& outline) {
    const Rect paw = leg.paw.bounds();
    const Rect wrap{paw.minX() - 4, paw.minY() - 13, paw.width + 8, 14};
    ctx.saveGState();
    ctx.addPath(leg.limb);
    ctx.addPath(leg.paw);
    ctx.clip();
    ctx.setFillColor(FightArt::gauze);
    ctx.fill(wrap);
    ctx.setStrokeColor(FightArt::gauzeLine);
    ctx.setLineWidth(0.9f);
    for (int step = 1; step < 4; ++step) {
        const float lineY = wrap.minY() + wrap.height * static_cast<float>(step) / 4;
        ctx.move(Pt{wrap.minX(), lineY + 1.2f});
        ctx.addLine(Pt{wrap.maxX(), lineY - 1.2f});
    }
    ctx.strokePath();
    ctx.restoreGState();
    ctx.saveGState();
    ctx.addPath(leg.limb);
    ctx.addPath(leg.paw);
    ctx.clip();
    ctx.setStrokeColor(outline.withAlpha(0.6f));
    ctx.setLineWidth(1);
    ctx.stroke(wrap);
    ctx.restoreGState();
}

/// 打架烟尘里伸出来的爪子、尾巴用哪只猫的颜色（profile 为 nil = 你自己的猫）
inline FightArt::Fighter CatRenderer::fighterColors(const std::optional<CatProfile>& profile) {
    // NSColor.white / .gray / .black
    FightArt::Fighter colors{catrenderer_detail::kWhite, Color::white(0.5f), catrenderer_detail::kBlack};
    drawing(profile, [&] {
        const WalkerLook look = walkerLook();
        refreshWalkerPet(look.coat);
        const WalkerPalette pal = walkerPalette(look.coat, look.eye);
        colors = FightArt::Fighter{pal.legs, pal.paws, pal.eye};
    });
    return colors;
}

}  // namespace coolcat
