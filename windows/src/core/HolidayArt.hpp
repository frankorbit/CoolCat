#pragma once
// 由 Sources/Holiday.swift 里的 extension CatRenderer 部分逐函数翻译（小雪、圣诞礼物、侧身小猫的圣诞帽）。
// HolidaySeason / Snowfall 在 Holiday.hpp。
// 本文件在 CatRenderer.hpp 里、class CatRenderer 定义之后被 include；成员声明见 CatRendererExtensions.inc。
#include <cmath>
#include <vector>
#include "Canvas.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Holiday.hpp"
#include "Path.hpp"

namespace coolcat {

/// 画小雪：白色小圆点，左右轻轻晃；淡蓝描边让它在浅色桌面上也看得见
inline void CatRenderer::drawSnow(Canvas& ctx, const Snowfall& snow) {
    if (!(snow.amount > 0.01f)) return;
    ctx.saveGState();
    for (const auto& flake : snow.flakes) {
        const float x = flake.x + std::sin(flake.phase * 1.3f) * 6;
        const float r = flake.size;
        const float alpha = 0.85f * snow.amount;
        ctx.setFillColor(rgb(0xB8C7DC, alpha * 0.55f));
        const float halo = r + 0.6f;
        ctx.fillEllipse(Rect{x - halo, flake.y - halo, halo * 2, halo * 2});
        ctx.setFillColor(Color::white(1, alpha));
        ctx.fillEllipse(Rect{x - r, flake.y - r, r * 2, r * 2});
    }
    ctx.restoreGState();
}

// MARK: - Christmas Gifts

/// 圣诞礼盒：红盒子 + 金色丝带十字 + 蝴蝶结
inline void CatRenderer::drawPresent(Canvas& ctx) {
    const Rect box = {-8, -6, 16, 12};
    ctx.setFillColor(rgb(0xD8343C));
    ctx.addPath(Path::roundedRectIn(box, 1.6f, 1.6f));
    ctx.fillPath();
    // 盒盖
    ctx.setFillColor(rgb(0xE9474F));
    const Rect lid = {-9, -8.5f, 18, 4};
    ctx.addPath(Path::roundedRectIn(lid, 1.4f, 1.4f));
    ctx.fillPath();
    // 丝带
    ctx.setFillColor(rgb(0xF2C14E));
    ctx.fill(Rect{-1.4f, -8.5f, 2.8f, 14.5f});
    ctx.fill(Rect{-8, -1, 16, 2.4f});
    // 蝴蝶结
    for (float sign : {-1.0f, 1.0f}) {
        ctx.fillEllipse(Rect{sign > 0 ? 0.5f : -6.5f, -12.5f, 6, 4.6f});
    }
    ctx.setFillColor(rgb(0xC99A2E));
    ctx.fillEllipse(Rect{-1.6f, -11.4f, 3.2f, 3.2f});
}

/// 拐杖糖：红白条纹的弯钩
inline void CatRenderer::drawCandyCane(Canvas& ctx) {
    Path cane;
    cane.move(Pt{-3, 7});
    cane.addLine(Pt{-3, -4});
    cane.addArc(Pt{1.5f, -4}, 4.5f, kPi, 0, false);
    cane.addLine(Pt{6, -1.5f});
    ctx.saveGState();
    ctx.setLineCap(LineCap::Round);
    ctx.setLineWidth(3.6f);
    ctx.setStrokeColor(Color::white(1, 1));
    ctx.addPath(cane);
    ctx.strokePath();
    // 红条纹：沿着糖身画一段段斜线，裁在糖身里
    const Path shape = cane.strokedOutline(StrokeStyle{3.6f, LineCap::Round, LineJoin::Round, 10});
    ctx.addPath(shape);
    ctx.clip();
    ctx.setStrokeColor(rgb(0xD8343C));
    ctx.setLineWidth(1.4f);
    float y = 9;
    while (y > -12) {
        ctx.move(Pt{-8, y});
        ctx.addLine(Pt{8, y - 6});
        y -= 3.2f;
    }
    ctx.strokePath();
    ctx.restoreGState();
    ctx.setStrokeColor(rgb(0xB9B2A8, 0.7f));
    ctx.setLineWidth(0.6f);
    ctx.addPath(shape);
    ctx.strokePath();
}

// MARK: - Walker Santa Hat

/// 侧身小猫的圣诞帽（头的局部坐标，r = 头半径，朝右）：一体化光滑帽身扣在头顶并自然向后垂落，配白毛绒帽檐 + 绒球
inline void CatRenderer::drawSideSantaHat(Canvas& ctx, float r, float time) {
    const float sway = std::sin(time * 2.2f) * 0.05f;
    ctx.saveGState();
    ctx.rotate(-0.16f + sway);
    const float brimY = -r * 0.62f;
    const Pt tip = {-r * 1.06f + std::sin(time * 1.7f) * r * 0.04f, -r * 0.96f};
    const Pt crown = {-r * 0.16f, -r * 1.54f};
    const Pt fold = {-r * 0.72f, -r * 1.04f};

    // 单条连续闭合路径：从右帽檐光滑过渡到帽顶再垂向帽尖，避免拼接断口
    Path body;
    body.move(Pt{r * 0.76f, brimY});
    body.addCurve(crown, Pt{r * 0.72f, -r * 1.34f}, Pt{r * 0.28f, -r * 1.58f});
    body.addCurve(tip, Pt{-r * 0.62f, -r * 1.50f}, Pt{-r * 0.96f, -r * 1.28f});
    body.addQuadCurve(fold, Pt{-r * 0.88f, -r * 0.94f});
    body.addQuadCurve(Pt{-r * 0.80f, brimY}, Pt{-r * 0.84f, -r * 0.84f});
    body.closeSubpath();

    const std::vector<GradientStop> colors = {{0, rgb(0xEC4A52)}, {1, rgb(0xB71C25)}};
    ctx.saveGState();
    ctx.addPath(body);
    ctx.clip();
    {
        const Pt from = {-r * 0.6f, -r * 1.5f}, to = {r * 0.6f, brimY};
        ctx.drawLinearGradient(colors, from, to);
    }
    // 帽尖折向一侧的柔和布褶
    ctx.setStrokeColor(rgb(0x8E141B, 0.42f));
    ctx.setLineWidth(1);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{-r * 0.12f, -r * 1.04f});
    ctx.addQuadCurve(fold, Pt{-r * 0.44f, -r * 0.98f});
    ctx.strokePath();
    ctx.restoreGState();
    // 毛绒帽檐：一串重叠的小圆
    ctx.setFillColor(rgb(0xF5F3EE));
    const int steps = 9;
    for (int i = 0; i <= steps; ++i) {
        const float t = static_cast<float>(i) / static_cast<float>(steps);
        const float x = -r * 0.88f + t * r * 1.68f;
        ctx.fillEllipse(Rect{x - r * 0.16f, brimY - r * 0.17f, r * 0.32f, r * 0.32f});
    }
    // 绒球
    ctx.fillEllipse(Rect{tip.x - r * 0.21f, tip.y - r * 0.21f, r * 0.42f, r * 0.42f});
    ctx.setFillColor(Color::white(1, 0.9f));
    ctx.fillEllipse(Rect{tip.x - r * 0.12f, tip.y - r * 0.14f, r * 0.14f, r * 0.11f});
    ctx.restoreGState();
}

}  // namespace coolcat
