#pragma once
// 由 Sources/TrinketArt.swift 逐函数翻译（extension CatRenderer）：小猫叼着、推下桌的小东西怎么画。
// 本文件在 CatRenderer.hpp 里、class CatRenderer 定义之后被 include；成员声明见 CatRendererWalker.inc。
// trinketImage（建 CGImage 位图给覆盖层的 CALayer 用）是平台相关的，不在公共层：Windows 那边用位图画布 + drawTrinket。
#include <cmath>
#include "Canvas.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"
#include "Trinkets.hpp"

namespace coolcat {

// MARK: - Trinket Art

/// 画一个小东西：以它的中心为原点，画布 y 向下，单位和侧身小猫画布一样
inline void CatRenderer::drawTrinket(Canvas& ctx, Trinket kind) {
    const Size size = baseSize(kind);
    const Rect rect{-size.width / 2, -size.height / 2, size.width, size.height};
    const Color outline = rgb(0x4A4650, 0.55f);
    ctx.saveGState();
    ctx.scaleBy(TrinketArtScale, TrinketArtScale);
    ctx.setLineWidth(0.8f);
    ctx.setStrokeColor(outline);
    switch (kind) {
        case Trinket::pen: drawPen(ctx, rect, outline); break;
        case Trinket::eraser: drawEraser(ctx, rect, outline); break;
        case Trinket::bottleCap: drawBottleCap(ctx, rect, outline); break;
        case Trinket::paperBall: drawPaperBall(ctx, rect, outline); break;
        case Trinket::hairTie: drawHairTie(ctx, rect, outline); break;
        case Trinket::letter: drawLetter(ctx, rect, outline); break;
    }
    ctx.restoreGState();
}

inline void CatRenderer::drawPen(Canvas& ctx, const Rect& rect, const Color& /*outline*/) {
    // 笔身 + 笔帽（带夹子）+ 削尖的笔头
    const Path body = Path::roundedRectIn(rect.insetBy(0, 0), 2, 2);
    ctx.setFillColor(rgb(0x3E72DA));
    ctx.addPath(body);
    ctx.fillPath();
    ctx.setFillColor(rgb(0x2A4FA3));
    ctx.fill(Rect{rect.minX(), rect.minY(), 8, rect.height});
    ctx.setFillColor(rgb(0xC9CDD6));
    ctx.fill(Rect{rect.minX() + 2, rect.minY() - 0.6f, 7, 1.2f});
    Path tip;
    tip.move(Pt{rect.maxX() - 5, rect.minY()});
    tip.addLine(Pt{rect.maxX() + 3, 0});
    tip.addLine(Pt{rect.maxX() - 5, rect.maxY()});
    tip.closeSubpath();
    ctx.setFillColor(rgb(0xEBDCB8));
    ctx.addPath(tip);
    ctx.fillPath();
    ctx.setFillColor(rgb(0x2B2B33));
    ctx.fillEllipse(Rect{rect.maxX() + 0.6f, -0.9f, 2.2f, 1.8f});
    ctx.addPath(body);
    ctx.strokePath();
}

inline void CatRenderer::drawEraser(Canvas& ctx, const Rect& rect, const Color& /*outline*/) {
    // 粉色橡皮，一半套着蓝色纸套
    const Path body = Path::roundedRectIn(rect, 1.8f, 1.8f);
    ctx.setFillColor(rgb(0xF4A3B5));
    ctx.addPath(body);
    ctx.fillPath();
    ctx.saveGState();
    ctx.addPath(body);
    ctx.clip();
    ctx.setFillColor(rgb(0x4C7FD4));
    ctx.fill(Rect{rect.minX() + rect.width * 0.42f, rect.minY(), rect.width, rect.height});
    ctx.setFillColor(catrenderer_detail::kWhite.withAlpha(0.8f));
    ctx.fill(Rect{rect.minX() + rect.width * 0.42f, -0.6f, rect.width, 1.2f});
    ctx.restoreGState();
    ctx.addPath(body);
    ctx.strokePath();
}

inline void CatRenderer::drawBottleCap(Canvas& ctx, const Rect& rect, const Color& outline) {
    // 侧面看的红瓶盖：一道道竖纹，顶上一圈亮边
    const Path body = Path::roundedRectIn(rect, 1.4f, 1.4f);
    ctx.setFillColor(rgb(0xD8343C));
    ctx.addPath(body);
    ctx.fillPath();
    ctx.setStrokeColor(rgb(0x9E1E25, 0.7f));
    ctx.setLineWidth(0.7f);
    float x = rect.minX() + 1.8f;
    while (x < rect.maxX() - 1) {
        ctx.move(Pt{x, rect.minY() + 1.8f});
        ctx.addLine(Pt{x, rect.maxY() - 0.6f});
        x += 1.8f;
    }
    ctx.strokePath();
    ctx.setFillColor(rgb(0xF0676D));
    ctx.fill(Rect{rect.minX() + 0.6f, rect.minY() + 0.4f, rect.width - 1.2f, 1.3f});
    ctx.setStrokeColor(outline);
    ctx.setLineWidth(0.8f);
    ctx.addPath(body);
    ctx.strokePath();
}

inline void CatRenderer::drawPaperBall(Canvas& ctx, const Rect& rect, const Color& outline) {
    // 揉皱的纸团：米白小球 + 几道折痕
    const Path ball = Path::ellipseIn(rect);
    ctx.setFillColor(rgb(0xF6F3EA));
    ctx.addPath(ball);
    ctx.fillPath();
    ctx.setStrokeColor(rgb(0xB7B1A3, 0.9f));
    ctx.setLineWidth(0.7f);
    ctx.move(Pt{-3.5f, -2});
    ctx.addLine(Pt{0, 0.5f});
    ctx.addLine(Pt{3, -2.5f});
    ctx.move(Pt{0, 0.5f});
    ctx.addLine(Pt{0.8f, 4});
    ctx.move(Pt{-4, 2});
    ctx.addLine(Pt{-1.5f, 3});
    ctx.strokePath();
    ctx.setStrokeColor(outline);
    ctx.setLineWidth(0.8f);
    ctx.addPath(ball);
    ctx.strokePath();
}

inline void CatRenderer::drawHairTie(Canvas& ctx, const Rect& rect, const Color& /*outline*/) {
    // 紫色发圈：侧面看是一个扁扁的圈
    ctx.setStrokeColor(rgb(0x9B6BD6));
    ctx.setLineWidth(2.4f);
    ctx.strokeEllipse(rect.insetBy(1.2f, 1.2f));
    ctx.setStrokeColor(rgb(0xC9A9F0, 0.8f));
    ctx.setLineWidth(0.8f);
    ctx.strokeEllipse(rect.insetBy(1.6f, 1.4f));
}

inline void CatRenderer::drawLetter(Canvas& ctx, const Rect& rect, const Color& outline) {
    // 米白信封：两道折痕，正中一颗红心封口
    const Path body = Path::roundedRectIn(rect, 1.2f, 1.2f);
    ctx.setFillColor(rgb(0xFFF8EC));
    ctx.addPath(body);
    ctx.fillPath();
    ctx.setStrokeColor(outline);
    ctx.addPath(body);
    ctx.strokePath();
    ctx.setStrokeColor(rgb(0xC9B79A));
    ctx.setLineWidth(0.7f);
    ctx.move(Pt{rect.minX() + 0.6f, rect.minY() + 0.6f});
    ctx.addLine(Pt{rect.midX(), rect.midY() + 0.8f});
    ctx.addLine(Pt{rect.maxX() - 0.6f, rect.minY() + 0.6f});
    ctx.strokePath();
    Path heart;
    const Pt center{rect.midX(), rect.midY() + 0.6f};
    heart.move(Pt{center.x, center.y + 1.8f});
    heart.addCurve(Pt{center.x - 1.9f, center.y - 0.6f}, Pt{center.x - 1.2f, center.y + 1.1f},
                   Pt{center.x - 2.2f, center.y + 0.4f});
    heart.addArc(Pt{center.x - 0.95f, center.y - 0.9f}, 0.95f, kPi, 0, false);
    heart.addArc(Pt{center.x + 0.95f, center.y - 0.9f}, 0.95f, kPi, 0, false);
    heart.addCurve(Pt{center.x, center.y + 1.8f}, Pt{center.x + 2.2f, center.y + 0.4f},
                   Pt{center.x + 1.2f, center.y + 1.1f});
    ctx.setFillColor(rgb(0xE0525A));
    ctx.addPath(heart);
    ctx.fillPath();
}

/// 位图对应的大小（屏幕点，含四周留白）
inline Size CatRenderer::trinketImageSize(Trinket kind, float pointsPerUnit) {
    const Size s = size(kind);
    return Size{(s.width + 12) * pointsPerUnit, (s.height + 12) * pointsPerUnit};
}

}  // namespace coolcat
