#pragma once
// 小本本的纸、线圈、胶带和小涂鸦：Sources/NotebookDoodles.swift 逐函数翻译（extension NotebookArt）。
// 本文件只由 NotebookArt.hpp 在 struct NotebookArt 定义之后 include；成员声明在 struct NotebookArt 里。
// 另外放了 Canvas 没有的两样（setShadow、setLineDash）的模拟：fillWithShadow、strokeDashed。
#include <algorithm>
#include <cmath>
#include <vector>
#include "Canvas.hpp"
#include "CatRenderer.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"
#include "VisitNotebook.hpp"

namespace coolcat {

// MARK: - Ink

/// 本子上的几种颜色
struct Ink {
    static inline const Color paper = CatRenderer::rgb(0xFFF9EC);
    static inline const Color rule = CatRenderer::rgb(0xD7E6F2);
    static inline const Color margin = CatRenderer::rgb(0xF4BDB4);
    static inline const Color main = CatRenderer::rgb(0x4B3A2C);
    static inline const Color soft = CatRenderer::rgb(0x8C7866);
    static inline const Color faint = CatRenderer::rgb(0xB3A392);
    static inline const Color red = CatRenderer::rgb(0xD9534F);
    static inline const Color green = CatRenderer::rgb(0x4E9A5C);
    static inline const Color marker = CatRenderer::rgb(0xFFB36B, 0.55f);
    static inline const Color highlight = CatRenderer::rgb(0xFFE36E, 0.7f);
    static inline const Color fish = CatRenderer::rgb(0x6FA8DC);
    static inline const Color paw = CatRenderer::rgb(0xF29BB0);
};

/// 拍立得照片的大小
struct Polaroid {
    static constexpr float width = 92;
    static constexpr float height = 132;
    static constexpr float photoHeight = 74;
};

// MARK: - Paper

/// 两页纸：奶白色、横格线、左边一道红色页边线，带一点阴影
inline void NotebookArt::drawPaper(Canvas& ctx, Size size) {
    const Rect paper{margin, margin, pageWidth * 2, size.height - margin * 2};
    ctx.saveGState();
    fillWithShadow(ctx, paper, 14, Ink::paper, Size{0, 6}, 16, Color::white(0, 0.28f));
    ctx.restoreGState();

    ctx.saveGState();
    ctx.addPath(Path::roundedRectIn(paper, 14, 14));
    ctx.clip();
    // 横格线
    ctx.setStrokeColor(Ink::rule);
    ctx.setLineWidth(0.8f);
    float lineY = paper.minY() + 56;
    while (lineY < paper.maxY() - 8) {
        ctx.move(Pt{paper.minX(), lineY});
        ctx.addLine(Pt{paper.maxX(), lineY});
        lineY += 26;
    }
    ctx.strokePath();
    // 两页各一道页边线
    ctx.setStrokeColor(Ink::margin);
    ctx.setLineWidth(1);
    for (float pageX : {paper.minX() + 18, paper.midX() + 22}) {
        ctx.move(Pt{pageX, paper.minY()});
        ctx.addLine(Pt{pageX, paper.maxY()});
    }
    ctx.strokePath();
    // 中缝的一点阴影：像本子摊开
    const Rect fold{paper.midX() - 18, paper.minY(), 36, paper.height};
    const std::vector<GradientStop> colors = {
        {0, Color::white(0, 0)}, {0.5f, Color::white(0, 0.08f)}, {1, Color::white(0, 0)}};
    ctx.drawLinearGradient(colors, Pt{fold.minX(), 0}, Pt{fold.maxX(), 0}, GradientExtend{});
    ctx.restoreGState();
}

/// 中缝的一排线圈
inline void NotebookArt::drawRings(Canvas& ctx, Size size) {
    const float centerX = margin + pageWidth;
    float ringY = margin + 26;
    ctx.saveGState();
    while (ringY < size.height - margin - 16) {
        ctx.setFillColor(CatRenderer::rgb(0x5E5248, 0.75f));
        ctx.fillEllipse(Rect{centerX - 13, ringY - 3, 6, 6});
        ctx.fillEllipse(Rect{centerX + 7, ringY - 3, 6, 6});
        ctx.setStrokeColor(CatRenderer::rgb(0x9AA3AD));
        ctx.setLineWidth(2.6f);
        ctx.addArc(Pt{centerX, ringY}, 11, kPi * 1.08f, kPi * 1.92f, false);
        ctx.strokePath();
        ctx.setStrokeColor(Color::white(1, 0.7f));
        ctx.setLineWidth(0.9f);
        ctx.addArc(Pt{centerX, ringY - 0.8f}, 11, kPi * 1.3f, kPi * 1.6f, false);
        ctx.strokePath();
        ringY += 24;
    }
    ctx.restoreGState();
}

/// 一截半透明的和纸胶带
inline void NotebookArt::drawTape(Canvas& ctx, Pt center, float angle, float length) {
    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(angle);
    const Rect rect{-length / 2, -length * 0.12f, length, length * 0.24f};
    ctx.setFillColor(CatRenderer::rgb(0xF7A8B8, 0.72f));
    ctx.fill(rect);
    ctx.clipTo(rect);
    ctx.setStrokeColor(Color::white(1, 0.45f));
    ctx.setLineWidth(4);
    float stripe = rect.minX() - 20;
    while (stripe < rect.maxX()) {
        ctx.move(Pt{stripe, rect.maxY()});
        ctx.addLine(Pt{stripe + 20, rect.minY()});
        stripe += 11;
    }
    ctx.strokePath();
    ctx.restoreGState();
}

inline void NotebookArt::drawClose(Canvas& ctx, Rect rect, bool hovered) {
    ctx.saveGState();
    ctx.setFillColor(hovered ? CatRenderer::rgb(0xF2D9C4) : CatRenderer::rgb(0xF6EBDD));
    ctx.fillEllipse(rect);
    ctx.setStrokeColor(Ink::soft);
    ctx.setLineWidth(1.8f);
    ctx.setLineCap(LineCap::Round);
    const Rect inset = rect.insetBy(7, 7);
    ctx.move(Pt{inset.minX(), inset.minY()});
    ctx.addLine(Pt{inset.maxX(), inset.maxY()});
    ctx.move(Pt{inset.maxX(), inset.minY()});
    ctx.addLine(Pt{inset.minX(), inset.maxY()});
    ctx.strokePath();
    ctx.restoreGState();
}

/// 荧光笔 / 马克笔划的一道：两头圆、边上不太齐
inline void NotebookArt::drawMarker(Canvas& ctx, Rect rect, const Color& color) {
    ctx.saveGState();
    ctx.setFillColor(color);
    Path path;
    path.move(Pt{rect.minX() + 3, rect.minY() + 1});
    path.addQuadCurve(Pt{rect.maxX(), rect.minY() - 1}, Pt{rect.midX(), rect.minY() + 2});
    path.addQuadCurve(Pt{rect.maxX() - 2, rect.maxY()}, Pt{rect.maxX() + 3, rect.midY()});
    path.addQuadCurve(Pt{rect.minX(), rect.maxY() + 1}, Pt{rect.midX(), rect.maxY() - 2});
    path.closeSubpath();
    ctx.addPath(path);
    ctx.fillPath();
    ctx.restoreGState();
}

// MARK: - Doodles

/// 一条蓝色小鱼（朝右）
inline void NotebookArt::drawFish(Canvas& ctx, Pt center, float size) {
    ctx.saveGState();
    ctx.setFillColor(Ink::fish);
    const Rect body{center.x - size * 0.5f, center.y - size * 0.24f, size * 0.72f, size * 0.48f};
    ctx.fillEllipse(body);
    ctx.move(Pt{body.maxX() - 2, center.y});
    ctx.addLine(Pt{center.x + size * 0.5f, center.y - size * 0.24f});
    ctx.addLine(Pt{center.x + size * 0.5f, center.y + size * 0.24f});
    ctx.closePath();
    ctx.fillPath();
    ctx.setFillColor(Color::white(1));
    ctx.fillEllipse(Rect{body.minX() + size * 0.12f, center.y - size * 0.1f, size * 0.12f, size * 0.12f});
    ctx.restoreGState();
}

/// 一个粉色爪印
inline void NotebookArt::drawPaw(Canvas& ctx, Pt center, float size, float alpha) {
    ctx.saveGState();
    ctx.setFillColor(Ink::paw.withAlpha(alpha));
    ctx.fillEllipse(Rect{center.x - size * 0.42f, center.y - size * 0.1f, size * 0.84f, size * 0.66f});
    const Pt toes[] = {{-0.46f, -0.3f}, {-0.16f, -0.52f}, {0.16f, -0.52f}, {0.46f, -0.3f}};
    for (const Pt& offset : toes) {
        const float toe = size * 0.28f;
        ctx.fillEllipse(Rect{center.x + offset.x * size - toe / 2, center.y + offset.y * size - toe / 2, toe, toe});
    }
    ctx.restoreGState();
}

inline void NotebookArt::drawHeart(Canvas& ctx, Pt center, float size) {
    ctx.saveGState();
    ctx.setFillColor(Ink::paw);
    Path path;
    path.move(Pt{center.x, center.y + size * 0.8f});
    path.addCurve(Pt{center.x, center.y - size * 0.25f}, Pt{center.x - size * 1.3f, center.y},
                  Pt{center.x - size * 0.5f, center.y - size * 1.1f});
    path.addCurve(Pt{center.x, center.y + size * 0.8f}, Pt{center.x + size * 0.5f, center.y - size * 1.1f},
                  Pt{center.x + size * 1.3f, center.y});
    ctx.addPath(path);
    ctx.fillPath();
    ctx.restoreGState();
}

/// 漫画里的生气青筋「💢」：四段红色弯角
inline void NotebookArt::drawAngerMark(Canvas& ctx, Pt center) {
    ctx.saveGState();
    ctx.setStrokeColor(Ink::red);
    ctx.setLineWidth(2.2f);
    ctx.setLineCap(LineCap::Round);
    for (int quarter = 0; quarter < 4; ++quarter) {
        const float angle = static_cast<float>(quarter) * kPi / 2 + kPi / 4;
        const Pt corner{center.x + std::cos(angle) * 5.5f, center.y + std::sin(angle) * 5.5f};
        const Pt armA{corner.x + std::cos(angle + 0.9f) * 4.5f, corner.y + std::sin(angle + 0.9f) * 4.5f};
        const Pt armB{corner.x + std::cos(angle - 0.9f) * 4.5f, corner.y + std::sin(angle - 0.9f) * 4.5f};
        ctx.move(armA);
        ctx.addQuadCurve(armB, Pt{corner.x - std::cos(angle) * 2.5f, corner.y - std::sin(angle) * 2.5f});
    }
    ctx.strokePath();
    ctx.restoreGState();
}

/// 记仇的导火索：还没烧的一截是麻绳，烧过的是灰，烧到的地方冒火星（满长度 = 一小时）
inline void NotebookArt::drawFuse(Canvas& ctx, float fraction, Pt start, float length) {
    const float burnX = start.x + length * std::min(1.0f, std::max(0.0f, fraction));
    ctx.saveGState();
    ctx.setLineCap(LineCap::Round);
    ctx.setStrokeColor(Ink::faint.withAlpha(0.6f));
    ctx.setLineWidth(1.4f);
    // setLineDash(phase: 0, lengths: [2, 3]) 描这一截，描完 setLineDash(phase: 0, lengths: []) 换回实线
    Path ash;
    ash.move(Pt{burnX, start.y});
    ash.addLine(Pt{start.x + length, start.y});
    strokeDashed(ctx, ash, 0, {2, 3});
    ctx.setStrokeColor(CatRenderer::rgb(0xC8955A));
    ctx.setLineWidth(3.4f);
    ctx.move(start);
    ctx.addLine(Pt{burnX, start.y});
    ctx.strokePath();
    ctx.setStrokeColor(CatRenderer::rgb(0x9C6B3A));
    ctx.setLineWidth(1);
    float twist = start.x + 3;
    while (twist < burnX - 2) {
        ctx.move(Pt{twist, start.y + 1.6f});
        ctx.addLine(Pt{twist + 3, start.y - 1.6f});
        twist += 5;
    }
    ctx.strokePath();
    // 火星：橙色小星 + 黄心
    drawSpark(ctx, Pt{burnX, start.y});
    ctx.restoreGState();
}

inline void NotebookArt::drawSpark(Canvas& ctx, Pt center) {
    Path path;
    for (int point = 0; point < 16; ++point) {
        const float angle = static_cast<float>(point) * kPi / 8 - kPi / 2;
        const float radius = point % 2 == 0 ? 8.0f : 3.4f;
        const Pt spot{center.x + std::cos(angle) * radius, center.y + std::sin(angle) * radius};
        if (point == 0) {
            path.move(spot);
        } else {
            path.addLine(spot);
        }
    }
    path.closeSubpath();
    ctx.setFillColor(CatRenderer::rgb(0xFF8A3D));
    ctx.addPath(path);
    ctx.fillPath();
    ctx.setFillColor(CatRenderer::rgb(0xFFE066));
    ctx.fillEllipse(Rect{center.x - 2.6f, center.y - 2.6f, 5.2f, 5.2f});
}

/// 写「正」字计数：每 5 次一个整字，剩下的按笔顺写几笔（横、竖、短横、左竖、底横）
inline void NotebookArt::drawTally(Canvas& ctx, int count, Pt origin, const Color& color) {
    const TallyMarks::Groups groups = TallyMarks::groups(count);
    const float box = 18;
    ctx.saveGState();
    ctx.setStrokeColor(color);
    ctx.setLineWidth(2);
    ctx.setLineCap(LineCap::Round);
    const int total = groups.full + (groups.strokes > 0 ? 1 : 0);
    struct Segment {
        Pt start;
        Pt end;
    };
    const Segment segments[] = {{{0, 0}, {1, 0}},
                                {{0.5f, 0}, {0.5f, 1}},
                                {{0.5f, 0.5f}, {0.88f, 0.5f}},
                                {{0.14f, 0.42f}, {0.14f, 1}},
                                {{-0.05f, 1}, {1.05f, 1}}};
    for (int index = 0; index < total; ++index) {
        const float left = origin.x + static_cast<float>(index) * (box + 8);
        const int strokes = index < groups.full ? 5 : groups.strokes;
        for (int stroke = 0; stroke < strokes; ++stroke) {
            const Segment& segment = segments[stroke];
            ctx.move(Pt{left + segment.start.x * box, origin.y + segment.start.y * box});
            ctx.addLine(Pt{left + segment.end.x * box, origin.y + segment.end.y * box});
        }
    }
    ctx.strokePath();
    ctx.restoreGState();
}

// MARK: - Canvas 没有的：阴影、虚线

inline void NotebookArt::fillWithShadow(Canvas& ctx, Rect rect, float cornerRadius, const Color& fill, Size offset,
                                        float blur, const Color& shadow) {
    Affine inverse;
    if (ctx.ctm().inverted(inverse)) {
        // CG 的阴影不跟着 CTM 走：在窗口里的翻转视图上，偏移和模糊都按视图的点算，y 朝下（实测）。
        // 画布的设备坐标就是视图坐标：按当前 CTM 的逆把偏移、模糊换回用户坐标
        const float dx = offset.width;
        const float dy = offset.height;
        const Pt shift{inverse.a * dx + inverse.c * dy, inverse.b * dx + inverse.d * dy};
        const float userScale = std::sqrt(std::fabs(inverse.determinant()));
        // 实测 CG 的模糊大约是 σ ≈ 0.46 × blur 的高斯
        const float sigma = std::max(0.05f, blur * 0.46f * userScale);
        const float reach = sigma * 3;
        const float step = sigma / 3;
        const Rect base{rect.x + shift.x, rect.y + shift.y, rect.width, rect.height};
        // 离阴影边 d（往外为正）处的不透明度 A·Φ(−d/σ)；一圈圈从外往里叠，叠到第 j 圈时正好是那一圈中间的值
        auto target = [&](float d) { return shadow.a * 0.5f * std::erfc(d / (sigma * std::sqrt(2.0f))); };
        float covered = 0;
        for (float outset = reach; outset > -reach; outset -= step) {
            const Rect ring{base.x - outset, base.y - outset, base.width + outset * 2, base.height + outset * 2};
            if (ring.width <= 0 || ring.height <= 0) break;
            const float wanted = target(outset - step / 2);
            const float alpha = 1 - (1 - wanted) / (1 - covered);
            covered = wanted;
            if (alpha <= 0) continue;
            const float radius = std::max(0.0f, cornerRadius + outset);
            ctx.addPath(Path::roundedRectIn(ring, radius, radius));
            ctx.setFillColor(shadow.withAlpha(alpha));
            ctx.fillPath();
        }
    }
    ctx.addPath(Path::roundedRectIn(rect, cornerRadius, cornerRadius));
    ctx.setFillColor(fill);
    ctx.fillPath();
}

inline Path NotebookArt::cgRoundedRect(Rect rect, float corner) {
    const float r = std::min(std::max(corner, 0.0f), std::min(rect.width, rect.height) / 2);
    const float k = r * (1 - 0.5522847498f);
    Path path;
    path.move(Pt{rect.maxX(), rect.midY()});
    path.addLine(Pt{rect.maxX(), rect.maxY() - r});
    path.addCurve(Pt{rect.maxX() - r, rect.maxY()}, Pt{rect.maxX(), rect.maxY() - k}, Pt{rect.maxX() - k, rect.maxY()});
    path.addLine(Pt{rect.minX() + r, rect.maxY()});
    path.addCurve(Pt{rect.minX(), rect.maxY() - r}, Pt{rect.minX() + k, rect.maxY()}, Pt{rect.minX(), rect.maxY() - k});
    path.addLine(Pt{rect.minX(), rect.minY() + r});
    path.addCurve(Pt{rect.minX() + r, rect.minY()}, Pt{rect.minX(), rect.minY() + k}, Pt{rect.minX() + k, rect.minY()});
    path.addLine(Pt{rect.maxX() - r, rect.minY()});
    path.addCurve(Pt{rect.maxX(), rect.minY() + r}, Pt{rect.maxX() - k, rect.minY()}, Pt{rect.maxX(), rect.minY() + k});
    path.closeSubpath();
    return path;
}

inline void NotebookArt::strokeDashed(Canvas& ctx, const Path& path, float phase, const std::vector<float>& lengths) {
    float total = 0;
    for (float length : lengths) total += length;
    if (lengths.empty() || !(total > 0)) {
        ctx.addPath(path);
        ctx.strokePath();
        return;
    }
    // 先把每段子路径摊成折线（曲线切细），CG 的虚线每段子路径从 phase 重新数起
    std::vector<std::vector<Pt>> polylines;
    Pt current{};
    Pt start{};
    auto flattenCubic = [&](Pt p0, Pt c1, Pt c2, Pt p3) {
        const int pieces = 16;
        for (int i = 1; i <= pieces; ++i) {
            const float t = static_cast<float>(i) / pieces;
            const float u = 1 - t;
            polylines.back().push_back(Pt{u * u * u * p0.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p3.x,
                                          u * u * u * p0.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p3.y});
        }
    };
    for (const Path::Segment& s : path.segments()) {
        switch (s.op) {
            case Path::Op::Move:
                polylines.push_back({s.p1});
                current = start = s.p1;
                break;
            case Path::Op::Line:
                if (polylines.empty()) polylines.push_back({current});
                polylines.back().push_back(s.p1);
                current = s.p1;
                break;
            case Path::Op::Quad: {
                if (polylines.empty()) polylines.push_back({current});
                const Pt c1 = current + (s.p1 - current) * (2.0f / 3);
                const Pt c2 = s.p2 + (s.p1 - s.p2) * (2.0f / 3);
                flattenCubic(current, c1, c2, s.p2);
                current = s.p2;
                break;
            }
            case Path::Op::Cubic:
                if (polylines.empty()) polylines.push_back({current});
                flattenCubic(current, s.p1, s.p2, s.p3);
                current = s.p3;
                break;
            case Path::Op::Close:
                if (!polylines.empty()) polylines.back().push_back(start);
                current = start;
                break;
        }
    }
    Path dashes;
    for (const std::vector<Pt>& line : polylines) {
        // 从 phase 处开始数虚线：index 是第几段，left 是这一段还剩多长，奇数段是空白
        size_t index = 0;
        float left = lengths[0];
        float skip = std::fmod(phase, total);
        while (skip > 0) {
            if (skip >= left) {
                skip -= left;
                index = (index + 1) % lengths.size();
                left = lengths[index];
            } else {
                left -= skip;
                skip = 0;
            }
        }
        bool drawing = false;
        for (size_t i = 1; i < line.size(); ++i) {
            Pt from = line[i - 1];
            const Pt to = line[i];
            float span = hypotPt(to - from);
            while (span > 0) {
                const bool on = index % 2 == 0;
                const float take = std::min(left, span);
                const Pt next = from + (to - from) * (take / span);
                if (on) {
                    if (!drawing) dashes.move(from);
                    dashes.addLine(next);
                    drawing = true;
                } else {
                    drawing = false;
                }
                left -= take;
                span -= take;
                from = next;
                if (left <= 1e-6f) {
                    index = (index + 1) % lengths.size();
                    left = lengths[index];
                    if (index % 2 == 1) drawing = false;
                }
            }
        }
    }
    ctx.addPath(dashes);
    ctx.strokePath();
}

}  // namespace coolcat
