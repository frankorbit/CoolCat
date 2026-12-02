#pragma once
// 由 Sources/CatAccessories.swift 逐函数翻译（extension CatRenderer）。
// 亲密度解锁的装扮（项圈 / 围巾 / 蝴蝶结 / 墨镜）和小猫送的礼物。
// 本文件在 CatRenderer.hpp 里、class CatRenderer 定义之后被 include；成员声明见 CatRendererExtensions.inc。
#include <algorithm>
#include <cmath>
#include <limits>
#include <vector>
#include "Canvas.hpp"
#include "CatBond.hpp"
#include "CatPhysics.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"

namespace coolcat {

// MARK: - Neck: Bell Collar & Scarf

/// 脖子上的项圈或围巾：按实际脖子左右轮廓贴合，自然环绕在脖子外侧
inline void CatRenderer::drawNeckAccessory(Canvas& ctx, Pt center, const NeckSilhouette& neck,
                                           const CatPhysics& physics) {
    const CatAccessory accessory = CatSettings::shared().accessory;
    if (!(accessory == CatAccessory::bell || accessory == CatAccessory::scarf)) return;
    const bool isScarf = accessory == CatAccessory::scarf;
    const float neckTilt = physics.headTilt.value * 0.5f;
    const float cN = std::cos(neckTilt), sN = std::sin(neckTilt);
    const float yawShift = physics.headYaw.value * 4;
    const float thickness = isScarf ? 11.0f : 5.2f;
    const float edgeY = neck.isWedge ? (isScarf ? 32.0f : 31.5f) : (isScarf ? 25.5f : 23.5f);

    // curve 是四个控制点（Swift 里的四元组）；结构化绑定对 std::array / std::tuple / 四个字段的 struct 都适用
    auto sampleNeckX = [&](const auto& curve) -> float {
        const auto& [p0, p1, p2, p3] = curve;
        float prevX = 0, prevY = 0;
        float bestX = 0, bestDiff = std::numeric_limits<float>::max();
        const int steps = 32;
        for (int i = 0; i <= steps; ++i) {
            const float t = 0.78f * static_cast<float>(i) / static_cast<float>(steps);
            const float u = 1 - t;
            const float wx = u * u * u * p0.x + 3 * u * u * t * p1.x + 3 * u * t * t * p2.x + t * t * t * p3.x;
            const float wy = u * u * u * p0.y + 3 * u * u * t * p1.y + 3 * u * t * t * p2.y + t * t * t * p3.y;
            const float dx = (wx - center.x) / headSize();
            const float dy = (wy - center.y) / headSize();
            const float lx = dx * cN + dy * sN;
            const float ly = -dx * sN + dy * cN;
            const float diff = std::fabs(ly - edgeY);
            if (diff < bestDiff) {
                bestDiff = diff;
                bestX = lx;
            }
            if (i > 0 && (prevY - edgeY) * (ly - edgeY) <= 0) {
                const float denom = ly - prevY;
                const float frac = std::fabs(denom) > 0.0001f ? (edgeY - prevY) / denom : 0;
                return prevX + (lx - prevX) * frac;
            }
            prevX = lx;
            prevY = ly;
        }
        return bestX;
    };

    const float leftX = sampleNeckX(neck.leftCurve);
    const float rightX = sampleNeckX(neck.rightCurve);
    const float midX = (leftX + rightX) * 0.5f;
    const float halfW = std::max(14.0f, (rightX - leftX) * 0.5f);
    const float dip = std::max(6.0f, halfW * (isScarf ? 0.18f : 0.23f));
    const float spanHalfW = halfW + (isScarf ? 1.5f : 0.9f);

    std::vector<Pt> top, bottom;
    const int samples = 24;
    for (int i = 0; i <= samples; ++i) {
        const float theta = kPi * static_cast<float>(i) / static_cast<float>(samples);
        const float sinT = std::sin(theta);
        const float x = midX + spanHalfW * std::cos(theta) + yawShift * sinT;
        const float mid = edgeY + dip * sinT;
        const float w = thickness * ((isScarf ? 0.68f : 0.48f) + (isScarf ? 0.32f : 0.52f) * sinT);
        top.push_back(Pt{x, mid - w / 2});
        bottom.push_back(Pt{x, mid + w / 2});
    }
    Path band;
    band.addLines(top);
    for (auto it = bottom.rbegin(); it != bottom.rend(); ++it) band.addLine(*it);
    band.closeSubpath();

    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(neckTilt);
    ctx.scaleBy(headSize(), headSize());

    if (isScarf) {
        drawScarf(ctx, band, top, bottom, midX, spanHalfW, edgeY, dip, yawShift, physics);
    } else {
        ctx.saveGState();
        ctx.addPath(band);
        ctx.clip();
        const float hiLoc = std::min(0.75f, std::max(0.25f, 0.5f + physics.headYaw.value * 0.14f));
        const std::vector<GradientStop> collarColors = {
            {0.0f, rgb(0x8E2232)},
            {0.22f, rgb(0xC43B4E)},
            {hiLoc, rgb(0xD84E60)},
            {0.78f, rgb(0xC43B4E)},
            {1.0f, rgb(0x8E2232)},
        };
        ctx.drawLinearGradient(collarColors, Pt{midX - spanHalfW, edgeY}, Pt{midX + spanHalfW, edgeY},
                               GradientExtend{true, true});
        ctx.restoreGState();

        ctx.setLineCap(LineCap::Round);
        ctx.setLineJoin(LineJoin::Round);
        ctx.setStrokeColor(Color::white(1, 0.22f));
        ctx.setLineWidth(0.8f);
        ctx.addLines(std::vector<Pt>(top.begin() + 3, top.begin() + (samples - 3) + 1));
        ctx.strokePath();

        ctx.setStrokeColor(rgb(0x7F1E2D));
        ctx.setLineWidth(0.85f);
        ctx.addPath(band);
        ctx.strokePath();

        drawBell(ctx, Pt{midX + yawShift, edgeY + dip + thickness * 0.5f}, physics);
    }
    ctx.restoreGState();
}

inline void CatRenderer::drawBell(Canvas& ctx, Pt hang, const CatPhysics& physics) {
    // 铃铛：挂在正前方，跟着身体晃（跳舞、打字时叮当晃）
    const float swing = std::sin(physics.time * 5.5f) * 0.12f * physics.musicVibe -
                        physics.bodyShiftX.velocity * 0.004f + physics.headTilt.value * -0.4f;
    ctx.saveGState();
    ctx.translateBy(hang.x, hang.y);
    ctx.rotate(std::max(-0.5f, std::min(0.5f, swing)));
    const float r = 5.2f;
    const Rect bell = {-r, 1.5f, r * 2, r * 2};
    const std::vector<GradientStop> colors = {{0, rgb(0xFFE89A)}, {0.55f, rgb(0xF2B630)}, {1, rgb(0xB7811A)}};
    ctx.saveGState();
    ctx.addEllipse(bell);
    ctx.clip();
    ctx.drawRadialGradient(colors, Pt{-1.8f, 3.8f}, 0.5f, Pt{0, 1.5f + r}, r + 1);
    ctx.restoreGState();
    // 铃铛上的环和开口
    ctx.setStrokeColor(rgb(0xB7811A));
    ctx.setLineWidth(1.1f);
    ctx.strokeEllipse(Rect{-1.6f, -1, 3.2f, 3});
    ctx.setStrokeColor(rgb(0x6E4A0C));
    ctx.setLineWidth(1.2f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{-2.6f, 1.5f + r * 1.25f});
    ctx.addLine(Pt{2.6f, 1.5f + r * 1.25f});
    ctx.strokePath();
    ctx.setFillColor(rgb(0x6E4A0C));
    ctx.fillEllipse(Rect{-1.1f, 1.5f + r * 1.25f, 2.2f, 2.2f});
    ctx.restoreGState();
}

inline void CatRenderer::drawScarf(Canvas& ctx, const Path& band, const std::vector<Pt>& top,
                                   const std::vector<Pt>& bottom, float midX, float halfW, float baseRingY,
                                   float dip, float yawShift, const CatPhysics& physics) {
    const Color red = rgb(0xD94848), dark = rgb(0xA83232), cream = rgb(0xF6EBDD);

    // 垂下来的围巾尾巴（先画，压在脖子那圈下面）：跟着身体晃
    const float sway = -physics.bodyShiftX.velocity * 0.02f + std::sin(physics.time * 1.7f) * 1.2f;
    const Pt root = {midX + halfW * 0.38f + yawShift * 0.5f, baseRingY + dip + 1.5f};
    const Pt endPt = {root.x + 5 + sway, root.y + 33};
    const float ctrlY = (root.y + endPt.y) * 0.5f;
    Path tail;
    tail.move(Pt{root.x - 6, root.y});
    tail.addQuadCurve(Pt{endPt.x - 6, endPt.y}, Pt{root.x - 4 + sway * 0.4f, ctrlY});
    tail.addLine(Pt{endPt.x + 6, endPt.y + 1});
    tail.addQuadCurve(Pt{root.x + 6, root.y}, Pt{root.x + 8 + sway * 0.4f, ctrlY});
    tail.closeSubpath();
    ctx.saveGState();
    ctx.addPath(tail);
    ctx.clip();
    ctx.setFillColor(red);
    ctx.fill(Rect{root.x - 30, root.y - 2, 60, 40});
    // 两道奶白条纹
    ctx.setFillColor(cream);
    for (float y : {root.y + 11, root.y + 19}) {
        ctx.fill(Rect{root.x - 30, y, 60, 3.2f});
    }
    ctx.restoreGState();
    // 流苏
    ctx.setStrokeColor(dark);
    ctx.setLineWidth(1.4f);
    ctx.setLineCap(LineCap::Round);
    for (int i = 0; i < 5; ++i) {
        const float x = endPt.x - 5 + static_cast<float>(i) * 2.5f;
        ctx.move(Pt{x, endPt.y + 0.5f});
        ctx.addLine(Pt{x + sway * 0.15f, endPt.y + 5});
    }
    ctx.strokePath();

    // 绕脖子的一圈：红色毛线 + 竖向罗纹
    ctx.saveGState();
    ctx.addPath(band);
    ctx.clip();
    ctx.setFillColor(red);
    ctx.fill(Rect{midX - halfW - 10, 0, (halfW + 10) * 2, baseRingY + 35});
    ctx.setStrokeColor(dark.withAlpha(0.55f));
    ctx.setLineWidth(1);
    const size_t ribCount = std::min(top.size(), bottom.size());
    for (size_t i = 0; i < ribCount; i += 2) {
        ctx.move(top[i]);
        ctx.addLine(bottom[i]);
    }
    ctx.strokePath();
    // 下沿暗一点，做出厚度
    ctx.setStrokeColor(dark);
    ctx.setLineWidth(2.4f);
    ctx.addLines(bottom);
    ctx.strokePath();
    ctx.restoreGState();
    ctx.setStrokeColor(Color::white(1, 0.35f));
    ctx.setLineWidth(1);
    std::vector<Pt> topShifted;
    topShifted.reserve(top.size());
    for (const Pt& p : top) topShifted.push_back(Pt{p.x, p.y + 1});
    ctx.addLines(topShifted);
    ctx.strokePath();
}

// MARK: - Bow

/// 蝴蝶结：别在左耳根前面，跟着头 3D 转
inline void CatRenderer::drawBow(Canvas& ctx, Pt center, const CatPhysics& physics) {
    if (!(CatSettings::shared().accessory == CatAccessory::bow && physics.nightCap.value < 0.4f)) return;
    const float yawRad = physics.headYaw.value * 0.50f;
    const float pitchRad = physics.headPitch.value * 0.36f;
    const auto anchor = projectHead3D(-24, -21, 17, yawRad, pitchRad);
    if (!(anchor.z > -2)) return;
    const float squeeze = std::max(0.45f, std::cos(yawRad + 0.6f));  // 转向另一侧时变窄

    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(physics.headTilt.value);
    ctx.translateBy(anchor.pt.x, anchor.pt.y);
    ctx.rotate(-0.35f);
    ctx.scaleBy(squeeze, 1);

    const Color pink = rgb(0xF27BA5), deep = rgb(0xC94C7C);
    for (float sign : {-1.0f, 1.0f}) {
        Path loop;
        loop.move(Pt{0, 0});
        loop.addCurve(Pt{sign * 11, -6}, Pt{sign * 4, -9}, Pt{sign * 9, -10});
        loop.addCurve(Pt{0, 0}, Pt{sign * 13, 1}, Pt{sign * 5, 5});
        ctx.setFillColor(pink);
        ctx.addPath(loop);
        ctx.fillPath();
        ctx.setStrokeColor(deep);
        ctx.setLineWidth(1);
        ctx.addPath(loop);
        ctx.strokePath();
        // 蝴蝶结垂下来的两条小飘带
        Path ribbon;
        ribbon.move(Pt{sign * 1, 1});
        ribbon.addLine(Pt{sign * 5, 9});
        ribbon.addLine(Pt{sign * 2.5f, 8});
        ribbon.addLine(Pt{sign * 1.5f, 10});
        ribbon.addLine(Pt{-sign * 0.5f, 2});
        ribbon.closeSubpath();
        ctx.setFillColor(deep);
        ctx.addPath(ribbon);
        ctx.fillPath();
    }
    // 白色波点 + 中间的结
    ctx.setFillColor(Color::white(1, 0.85f));
    for (const Pt& d : {Pt{-7.0f, -5.0f}, Pt{7.5f, -4.0f}, Pt{-5.0f, -1.0f}}) {
        ctx.fillEllipse(Rect{d.x - 1, d.y - 1, 2, 2});
    }
    ctx.setFillColor(deep);
    ctx.fillEllipse(Rect{-3, -3, 6, 6});
    ctx.restoreGState();
}

// MARK: - Shades

/// 墨镜：镜片贴在两只眼睛上；犯困时推到额头上
inline void CatRenderer::drawShades(Canvas& ctx, Pt center, const CatPhysics& physics) {
    if (!(CatSettings::shared().accessory == CatAccessory::shades)) return;
    const float yawRad = physics.headYaw.value * 0.50f;
    const float pitchRad = physics.headPitch.value * 0.36f;
    const float lift = -16 * std::min(1.0f, physics.sleepiness * 1.4f);
    auto P = [&](float x, float y, float z) { return projectHead3D(x, y + lift, z, yawRad, pitchRad); };

    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(physics.headTilt.value);

    // 镜腿：从镜框外侧伸到耳朵方向
    ctx.setStrokeColor(rgb(0x15161A));
    ctx.setLineWidth(2);
    ctx.setLineCap(LineCap::Round);
    for (float sign : {-1.0f, 1.0f}) {
        const auto a = P(sign * 28, -3, 22), b = P(sign * 38, -6, 4);
        if (!(a.z > -4)) continue;
        ctx.move(a.pt);
        ctx.addLine(b.pt);
    }
    ctx.strokePath();

    std::vector<Pt> lensCenters;
    for (float sign : {-1.0f, 1.0f}) {
        const auto c = P(sign * 17.2f, -2, 28.5f);
        lensCenters.push_back(c.pt);
        if (!(c.z > -2)) continue;
        const float facing = std::max(0.35f, std::cos(yawRad + sign * 0.34f));  // 侧过去的镜片变窄
        const float w = 25 * facing, h = 19;
        const Path lens = Path::roundedRectIn(Rect{c.pt.x - w / 2, c.pt.y - h / 2 + 1, w, h}, std::min(w / 2, 8.5f), 8.5f);
        ctx.saveGState();
        ctx.addPath(lens);
        ctx.clip();
        const std::vector<GradientStop> colors = {{0, rgb(0x3A3F4F)}, {1, rgb(0x121318)}};
        ctx.drawLinearGradient(colors, Pt{c.pt.x, c.pt.y - h / 2}, Pt{c.pt.x, c.pt.y + h / 2});
        // 斜向反光
        ctx.setFillColor(Color::white(1, 0.22f));
        Path glare;
        glare.move(Pt{c.pt.x - w * 0.35f, c.pt.y + h * 0.1f});
        glare.addLine(Pt{c.pt.x - w * 0.05f, c.pt.y - h * 0.5f});
        glare.addLine(Pt{c.pt.x + w * 0.12f, c.pt.y - h * 0.5f});
        glare.addLine(Pt{c.pt.x - w * 0.18f, c.pt.y + h * 0.1f});
        glare.closeSubpath();
        ctx.addPath(glare);
        ctx.fillPath();
        ctx.restoreGState();
        ctx.setStrokeColor(rgb(0x0B0B0E));
        ctx.setLineWidth(1.6f);
        ctx.addPath(lens);
        ctx.strokePath();
    }
    // 鼻梁
    if (lensCenters.size() == 2) {
        const Pt mid = P(0, -4, 30).pt;
        ctx.setStrokeColor(rgb(0x0B0B0E));
        ctx.setLineWidth(1.8f);
        ctx.move(Pt{lensCenters[0].x + 9, lensCenters[0].y - 4});
        ctx.addQuadCurve(Pt{lensCenters[1].x - 9, lensCenters[1].y - 4}, Pt{mid.x, mid.y - 3});
        ctx.strokePath();
    }
    ctx.restoreGState();
}

// MARK: - Gift

/// 小猫推到桌上的礼物；收下后变小淡出，放太久也会淡出
inline void CatRenderer::drawGift(Canvas& ctx, const CatPhysics& physics) {
    if (!physics.gift) return;
    const std::optional<Pt> giftPoint = physics.giftPoint();
    if (!giftPoint) return;
    const auto& gift = *physics.gift;
    const Pt p = *giftPoint;
    float alpha = 1;
    float scale = 1;
    if (gift.acceptedAge) {
        const float a = *gift.acceptedAge;
        alpha = std::max(0.0f, 1 - a / 0.6f);
        scale = 1 + a * 0.8f;
    } else {
        alpha = std::min(1.0f, std::max(0.0f, (CatPhysics::giftLifetime - gift.age) / 2));
    }
    // 停下后轻轻弹两下，引人注意
    const float settle = gift.age > 0.7f ? std::fabs(std::sin((gift.age - 0.7f) * 5)) *
                                               std::max(0.0f, 1 - (gift.age - 0.7f) / 1.6f) * 4
                                         : 0;

    ctx.saveGState();
    ctx.setAlpha(alpha);
    ctx.translateBy(p.x, p.y - settle);
    // 礼物画大一点，桌面上一眼能看到
    ctx.scaleBy(scale * 1.45f, scale * 1.45f);
    // 桌面阴影
    ctx.setFillColor(Color::white(0, 0.16f));
    ctx.fillEllipse(Rect{-10, 6 + settle, 20, 4});
    switch (gift.kind) {
        case CatPhysics::Gift::Kind::mouseToy: drawToyMouse(ctx); break;
        case CatPhysics::Gift::Kind::yarn: drawYarn(ctx); break;
        case CatPhysics::Gift::Kind::flower: drawFlower(ctx); break;
        case CatPhysics::Gift::Kind::feather: drawFeather(ctx); break;
        case CatPhysics::Gift::Kind::present: drawPresent(ctx); break;
        case CatPhysics::Gift::Kind::candyCane: drawCandyCane(ctx); break;
    }
    ctx.restoreGState();

    // 没收下时，旁边一闪一闪的小星
    if (!gift.acceptedAge && gift.age > 1) {
        const float tw = (std::sin(physics.time * 4) + 1) / 2;
        ctx.setFillColor(Color{1, 0.9f, 0.5f, 0.4f + 0.6f * tw});
        const Pt s = {p.x + 16, p.y - 15};
        const float r = 2 + tw * 1.5f;
        Path star;
        star.move(Pt{s.x, s.y - r * 1.8f});
        star.addLine(Pt{s.x + r * 0.5f, s.y});
        star.addLine(Pt{s.x, s.y + r * 1.8f});
        star.addLine(Pt{s.x - r * 0.5f, s.y});
        star.closeSubpath();
        star.move(Pt{s.x - r * 1.8f, s.y});
        star.addLine(Pt{s.x, s.y - r * 0.5f});
        star.addLine(Pt{s.x + r * 1.8f, s.y});
        star.addLine(Pt{s.x, s.y + r * 0.5f});
        star.closeSubpath();
        ctx.addPath(star);
        ctx.fillPath();
    }
}

inline void CatRenderer::drawToyMouse(Canvas& ctx) {
    // 尾巴
    ctx.setStrokeColor(rgb(0xE79AAE));
    ctx.setLineWidth(1.4f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{8, 3});
    ctx.addCurve(Pt{15, -2}, Pt{13, 6}, Pt{16, 3});
    ctx.strokePath();
    // 身体（朝左的水滴）
    Path body;
    body.move(Pt{-11, 3});
    body.addCurve(Pt{9, 4}, Pt{-6, -9}, Pt{9, -8});
    body.addLine(Pt{-11, 4.5f});
    body.closeSubpath();
    ctx.setFillColor(rgb(0xB9BCC4));
    ctx.addPath(body);
    ctx.fillPath();
    ctx.setFillColor(Color::white(1, 0.35f));
    ctx.fillEllipse(Rect{-3, -4, 7, 3});
    // 耳朵、眼睛、鼻子
    ctx.setFillColor(rgb(0xA4A7B0));
    ctx.fillEllipse(Rect{-7, -6, 6, 6});
    ctx.setFillColor(rgb(0xF2A7BA));
    ctx.fillEllipse(Rect{-5.8f, -4.8f, 3.6f, 3.6f});
    ctx.fillEllipse(Rect{-12.5f, 1.6f, 2.6f, 2.2f});
    ctx.setFillColor(rgb(0x222226));
    ctx.fillEllipse(Rect{-8.6f, -0.6f, 1.8f, 1.8f});
}

inline void CatRenderer::drawYarn(Canvas& ctx) {
    // 松开的一截毛线
    ctx.setStrokeColor(rgb(0x7FB6E8));
    ctx.setLineWidth(1.3f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{5, 5});
    ctx.addCurve(Pt{18, 6}, Pt{9, 10}, Pt{14, 1});
    ctx.strokePath();
    ctx.setFillColor(rgb(0x7FB6E8));
    ctx.fillEllipse(Rect{-7.5f, -8, 15, 15});
    ctx.saveGState();
    ctx.addEllipse(Rect{-7.5f, -8, 15, 15});
    ctx.clip();
    ctx.setStrokeColor(rgb(0x4E86BF));
    ctx.setLineWidth(1);
    for (int i = 0; i < 4; ++i) {
        const float o = static_cast<float>(i) * 4 - 6;
        ctx.move(Pt{-9, o - 3});
        ctx.addQuadCurve(Pt{9, o + 3}, Pt{0, o - 6});
    }
    ctx.move(Pt{-3, -9});
    ctx.addQuadCurve(Pt{-2, 8}, Pt{4, 0});
    ctx.strokePath();
    ctx.restoreGState();
}

inline void CatRenderer::drawFlower(Canvas& ctx) {
    ctx.setStrokeColor(rgb(0x5FA35A));
    ctx.setLineWidth(1.6f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{0, -2});
    ctx.addQuadCurve(Pt{10, 5}, Pt{2, 5});
    ctx.strokePath();
    ctx.setFillColor(rgb(0x6DB866));
    ctx.fillEllipse(Rect{4, 0, 6, 3.5f});
    ctx.setFillColor(rgb(0xFFF4F7));
    for (int i = 0; i < 5; ++i) {
        const float a = static_cast<float>(i) / 5 * kPi * 2 - kPi / 2;
        ctx.fillEllipse(Rect{std::cos(a) * 4.6f - 3.4f, -4 + std::sin(a) * 4.6f - 3.4f, 6.8f, 6.8f});
    }
    ctx.setFillColor(rgb(0xF6C343));
    ctx.fillEllipse(Rect{-2.6f, -6.6f, 5.2f, 5.2f});
}

inline void CatRenderer::drawFeather(Canvas& ctx) {
    Path shaft;
    shaft.move(Pt{-13, 4});
    shaft.addQuadCurve(Pt{13, -6}, Pt{0, 3});
    // 羽片：沿着羽轴两侧铺开
    Path vane;
    vane.move(Pt{-8, 3});
    vane.addQuadCurve(Pt{13, -6}, Pt{2, -9});
    vane.addQuadCurve(Pt{-8, 3}, Pt{5, 7});
    ctx.setFillColor(rgb(0x4FC1B5));
    ctx.addPath(vane);
    ctx.fillPath();
    ctx.saveGState();
    ctx.addPath(vane);
    ctx.clip();
    ctx.setStrokeColor(rgb(0x2E8F86));
    ctx.setLineWidth(0.8f);
    for (int i = 0; i < 7; ++i) {
        const float fi = static_cast<float>(i);
        const float x = -6 + fi * 3;
        ctx.move(Pt{x, 2 - fi * 1.1f});
        ctx.addLine(Pt{x + 3, -6 - fi * 0.6f});
        ctx.move(Pt{x, 2 - fi * 1.1f});
        ctx.addLine(Pt{x + 3, 6 - fi * 1.2f});
    }
    ctx.strokePath();
    ctx.restoreGState();
    ctx.setFillColor(rgb(0xF0B44C));
    ctx.fillEllipse(Rect{9, -9, 6, 6});
    ctx.setStrokeColor(rgb(0xF5F0E6));
    ctx.setLineWidth(1.2f);
    ctx.setLineCap(LineCap::Round);
    ctx.addPath(shaft);
    ctx.strokePath();
}

}  // namespace coolcat
