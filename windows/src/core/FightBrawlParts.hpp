#pragma once
// 打架动画的零件：Sources/FightBrawlParts.swift 逐函数翻译（extension FightArt）。
// 伸出烟尘的爪子和尾巴、烟里的眼睛、飞出去的毛、对峙的闪电、散场的尘团、小星星。
// 本文件在 FightArt.hpp 里、struct FightArt 定义之后被 include；成员声明见 FightArtBrawl.inc。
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

// MARK: - Brawl Parts

inline void FightArt::drawLimb(Canvas& ctx, Pt base, Pt tip, const Fighter& fighter, float scale) {
    ctx.setLineCap(LineCap::Round);
    const std::pair<float, Color> strokes[] = {{14 * scale, ink.withAlpha(0.75f)}, {11 * scale, fighter.fur}};
    for (const auto& [width, color] : strokes) {
        ctx.setStrokeColor(color);
        ctx.setLineWidth(width);
        ctx.move(base);
        ctx.addLine(tip);
        ctx.strokePath();
    }
    const Rect paw{tip.x - 9 * scale, tip.y - 8 * scale, 18 * scale, 16 * scale};
    ctx.setFillColor(fighter.dark);
    ctx.fillEllipse(paw);
    ctx.setStrokeColor(ink.withAlpha(0.75f));
    ctx.setLineWidth(1.5f * scale);
    ctx.strokeEllipse(paw);
    // 粉色肉垫
    ctx.setFillColor(Color{1, 0.72f, 0.76f, 1});
    ctx.fillEllipse(Rect{tip.x - 3.5f * scale, tip.y - 1 * scale, 7 * scale, 6 * scale});
    for (float toe : {-5.0f, 0.0f, 5.0f}) {
        ctx.fillEllipse(Rect{tip.x + (toe - 1.8f) * scale, tip.y - 6 * scale, 3.6f * scale, 3.6f * scale});
    }
}

inline void FightArt::drawTail(Canvas& ctx, const TailCurve& curve, const Fighter& fighter, float scale) {
    const Pt start = curve.start, control = curve.control, end = curve.end;
    ctx.setLineCap(LineCap::Round);
    const std::pair<float, Color> strokes[] = {{13 * scale, ink.withAlpha(0.75f)}, {10 * scale, fighter.fur}};
    for (const auto& [width, color] : strokes) {
        ctx.setStrokeColor(color);
        ctx.setLineWidth(width);
        ctx.move(start);
        ctx.addQuadCurve(end, control);
        ctx.strokePath();
    }
    // 炸毛的尾巴尖
    ctx.setFillColor(fighter.dark);
    ctx.fillEllipse(Rect{end.x - 7 * scale, end.y - 7 * scale, 14 * scale, 14 * scale});
}

inline void FightArt::drawAngryEyes(Canvas& ctx, Pt center, const Color& color, bool squeezed, float scale) {
    ctx.setLineCap(LineCap::Round);
    for (float side : {-1.0f, 1.0f}) {
        const Pt eyeCenter{center.x + side * 11 * scale, center.y};
        if (squeezed) {
            // 「> <」
            ctx.setStrokeColor(ink);
            ctx.setLineWidth(2.6f * scale);
            ctx.move(Pt{eyeCenter.x - side * 6 * scale, eyeCenter.y - 5 * scale});
            ctx.addLine(Pt{eyeCenter.x + side * 4 * scale, eyeCenter.y});
            ctx.addLine(Pt{eyeCenter.x - side * 6 * scale, eyeCenter.y + 5 * scale});
            ctx.strokePath();
            continue;
        }
        const Rect eye{eyeCenter.x - 7 * scale, eyeCenter.y - 7 * scale, 14 * scale, 15 * scale};
        ctx.setFillColor(Color::white(1));
        ctx.fillEllipse(eye);
        ctx.setStrokeColor(ink);
        ctx.setLineWidth(1.5f * scale);
        ctx.strokeEllipse(eye);
        ctx.setFillColor(color);
        ctx.fillEllipse(Rect{eye.midX() - 4 * scale, eye.midY() - 3 * scale, 8 * scale, 9 * scale});
        ctx.setFillColor(Color::white(0));
        ctx.fillEllipse(Rect{eye.midX() - 1.5f * scale, eye.midY() - 1 * scale, 3 * scale, 6 * scale});
        // 眉毛往中间压
        ctx.setStrokeColor(ink);
        ctx.setLineWidth(3 * scale);
        ctx.move(Pt{center.x + side * 20 * scale, center.y - 12 * scale});
        ctx.addLine(Pt{center.x + side * 5 * scale, center.y - 7 * scale});
        ctx.strokePath();
    }
}

/// 一撮毛：三根往外撇的小弧线
inline void FightArt::drawTuft(Canvas& ctx, Pt point, float angle, const Color& color, float scale) {
    ctx.saveGState();
    ctx.translateBy(point.x, point.y);
    ctx.rotate(angle);
    ctx.setStrokeColor(color);
    ctx.setLineWidth(3.2f * scale);
    ctx.setLineCap(LineCap::Round);
    for (float spread : {-0.45f, 0.0f, 0.45f}) {
        ctx.move(Pt{0, 0});
        ctx.addQuadCurve(Pt{std::cos(spread) * 15 * scale, std::sin(spread) * 15 * scale},
                         Pt{std::cos(spread) * 7 * scale, std::sin(spread) * 7 * scale - 4 * scale});
    }
    ctx.strokePath();
    ctx.restoreGState();
}

// MARK: Face-off & Aftermath

/// 对峙：两只猫脑袋之间一道噼啪乱跳的闪电（每秒换 12 次形状、偶尔闪一下灭掉），中间迸几颗火星
inline void FightArt::drawTension(Canvas& ctx, float time, Pt start, Pt end) {
    const int frame = static_cast<int>(time * 12);
    if (!(SplitMix::hash({frame, 5}) > 0.18f)) return;
    std::vector<Pt> points = {start};
    const int segments = 6;
    for (int index = 1; index < segments; ++index) {
        const float along = static_cast<float>(index) / static_cast<float>(segments);
        const float jitter = (SplitMix::hash({frame, index, 2}) - 0.5f) * 22;
        points.push_back(Pt{start.x + (end.x - start.x) * along, start.y + (end.y - start.y) * along + jitter});
    }
    points.push_back(end);
    ctx.setLineJoin(LineJoin::Round);
    ctx.setLineCap(LineCap::Round);
    const std::pair<float, Color> strokes[] = {
        {8, Color{1, 0.6f, 0.05f, 0.5f}}, {4.5f, Color{1, 0.88f, 0.3f, 1}}, {1.6f, Color::white(1)}};
    for (const auto& [width, color] : strokes) {
        ctx.setStrokeColor(color);
        ctx.setLineWidth(width);
        ctx.addLines(points);
        ctx.strokePath();
    }
    const Pt mid{(start.x + end.x) / 2, (start.y + end.y) / 2};
    for (int spark = 0; spark < 3; ++spark) {
        const float angle = SplitMix::hash({frame, spark, 7}) * 2 * kPi;
        const float reach = 8 + 10 * SplitMix::hash({frame, spark, 8});
        drawStar(ctx, Pt{mid.x + std::cos(angle) * reach, mid.y + std::sin(angle) * reach}, 3.5f);
    }
}

/// 打完：烟尘散成几小团往外飘、淡掉
inline void FightArt::drawSettling(Canvas& ctx, float progress, const BrawlStage& stage) {
    if (!(progress < 1)) return;
    for (int index = 0; index < 7; ++index) {
        const float angle = static_cast<float>(index) / 7 * 2 * kPi + 0.4f;
        const float reach = stage.radius * (0.4f + progress * 0.9f);
        const float size = stage.radius * (0.22f + 0.1f * SplitMix::hash({index, 6})) * (1 - progress * 0.4f);
        const Pt spot{stage.center.x + std::cos(angle) * reach,
                      stage.center.y + std::sin(angle) * reach * 0.5f + stage.radius * 0.3f};
        ctx.setFillColor(cloudShade.withAlpha(0.8f * (1 - progress)));
        ctx.fillEllipse(Rect{spot.x - size, spot.y - size, size * 2, size * 2});
    }
}

/// 一颗五角小黄星
inline void FightArt::drawStar(Canvas& ctx, Pt center, float radius) {
    Path path;
    for (int index = 0; index < 10; ++index) {
        const float angle = static_cast<float>(index) / 10 * 2 * kPi - kPi / 2;
        const float length = index % 2 == 0 ? radius : radius * 0.45f;
        const Pt point{center.x + std::cos(angle) * length, center.y + std::sin(angle) * length};
        if (index == 0) {
            path.move(point);
        } else {
            path.addLine(point);
        }
    }
    path.closeSubpath();
    ctx.addPath(path);
    ctx.setFillColor(Color{1, 0.86f, 0.25f, 1});
    ctx.fillPath();
    ctx.addPath(path);
    ctx.setStrokeColor(Color{0.85f, 0.55f, 0.1f, 1});
    ctx.setLineWidth(std::max(0.8f, radius * 0.15f));
    ctx.strokePath();
}

}  // namespace coolcat
