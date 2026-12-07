#pragma once
// 由 Sources/CatProps.swift 逐函数翻译（extension CatRenderer）。
// 生活陪伴的道具：睡帽、手里的咖啡/奶瓶/水杯、电量小图标。单独放一个文件，避免 CatRenderer 继续膨胀。
// 本文件在 CatRenderer.hpp 里、class CatRenderer 定义之后被 include；成员声明见 CatRendererExtensions.inc。
#include <algorithm>
#include <cmath>
#include <optional>
#include <string>
#include <vector>
#include "Canvas.hpp"
#include "CatPhysics.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"

namespace coolcat {

// MARK: - Night Cap

/// 睡帽 / 圣诞帽：按头部椭球做成 3D，小巧地斜戴在两耳之间的头顶，保留完整双耳轮廓。
/// - 帽檐是头顶一圈 3D 点，只画朝前的半圈，转头时跟着弧度绕过去
/// - 帽身从帽檐两端收成圆顶，再拉到垂向一侧的帽尖；帽尖带软弹簧惯性，歪头/跳舞时慢半拍地甩
inline void CatRenderer::drawNightCap(Canvas& ctx, Pt center, const CatPhysics& physics) {
    const float on = physics.nightCap.value;
    if (!(on > 0.02f)) return;
    const float tilt = physics.headTilt.value;
    const float yawRad = physics.headYaw.value * 0.50f;
    const float pitchRad = physics.headPitch.value * 0.36f;
    const float drop = -(1 - std::min(1.0f, on)) * 26;  // 戴上时从上方落下
    const float k = headSize();
    auto P = [&](float x, float y, float z) { return projectHead3D(x, y, z, yawRad, pitchRad); };

    ctx.saveGState();
    ctx.translateBy(center.x, center.y + drop);
    ctx.rotate(tilt);
    ctx.setAlpha(std::min(1.0f, on * 1.4f));

    // 帽檐的一圈：落在两耳之间的头顶，微微斜戴
    const float ringY = -28.0f, rx = 19.0f, rz = 15.0f;
    const int samples = 28;
    std::vector<Pt> frontTop, frontBottom;
    for (int i = 0; i <= samples; ++i) {
        const float theta = kPi * static_cast<float>(i) / static_cast<float>(samples);  // 0 = 右侧，π = 左侧，经过正前方
        const float x = rx * std::cos(theta), z = rz * std::sin(theta);
        const float skewY = x * 0.08f;
        const auto top = P(x, ringY + skewY - 3.5f, z), bottom = P(x, ringY + skewY + 3.0f, z);
        if (!(top.z > -4)) continue;  // 转到脑后的部分被挡住
        frontTop.push_back(top.pt);
        frontBottom.push_back(bottom.pt);
    }
    if (frontTop.empty()) {
        ctx.restoreGState();
        return;
    }
    const Pt rightEdge = frontTop.front(), leftEdge = frontTop.back();

    // 帽尖：垂向右侧、略往后；加上惯性甩动和一点呼吸感
    const float lagX = (physics.capSway.value - tilt) * -42;
    const float lagY = (physics.capBob.value - physics.headOffsetY.value) * -0.8f;
    const float breathe = std::sin(physics.time * 1.6f) * 1.1f;
    const Pt tip = P(26 + lagX + breathe, -44 + lagY, -4).pt;
    const Pt domeLeft = P(-16, -50, 4).pt;
    const Pt domeTop = P(4, -60, 2).pt;
    const Pt shoulder = P(23, -55, -2).pt;

    Path body;
    body.move(leftEdge);
    body.addCurve(domeTop, domeLeft, Pt{domeTop.x - 12 * k, domeTop.y});
    body.addCurve(tip, Pt{domeTop.x + 10 * k, domeTop.y}, shoulder);
    body.addQuadCurve(rightEdge, Pt{(tip.x + rightEdge.x) / 2 + 4 * k, (tip.y + rightEdge.y) / 2});
    for (size_t i = 1; i < frontTop.size(); ++i) body.addLine(frontTop[i]);
    body.closeSubpath();

    // 帽身：左上受光的渐变
    ctx.saveGState();
    ctx.addPath(body);
    ctx.clip();
    // 圣诞季是红色的圣诞帽，平时是深蓝色带星星的睡帽（同一套 3D 形状）
    const bool santa = physics.capIsSanta;
    const std::vector<GradientStop> colors =
        santa ? std::vector<GradientStop>{{0, rgb(0xE9434B)}, {0.55f, rgb(0xC0242D)}, {1, rgb(0x8E141B)}}
              : std::vector<GradientStop>{{0, rgb(0x5162A8)}, {0.55f, rgb(0x2F3B73)}, {1, rgb(0x232C57)}};
    ctx.drawLinearGradient(colors, Pt{leftEdge.x, domeTop.y}, Pt{tip.x, rightEdge.y});
    // 布料褶皱
    ctx.setStrokeColor(Color::white(0, 0.22f));
    ctx.setLineWidth(1.0f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{domeTop.x - 2 * k, domeTop.y + 7 * k});
    ctx.addQuadCurve(Pt{tip.x - 4 * k, tip.y + 2 * k}, Pt{shoulder.x - 5 * k, shoulder.y + 7 * k});
    ctx.strokePath();
    ctx.setStrokeColor(Color::white(1, 0.12f));
    ctx.move(Pt{leftEdge.x + 5 * k, leftEdge.y - 4 * k});
    ctx.addQuadCurve(Pt{domeTop.x - 4 * k, domeTop.y + 4 * k}, Pt{domeLeft.x + 4 * k, domeLeft.y + 3 * k});
    ctx.strokePath();
    // 小星星（贴在帽面上）
    ctx.setFillColor(rgb(0xFFE07A));
    const float starR = 1.15f * k;
    struct StarSpot {
        float x, y, z;
    };
    const std::vector<StarSpot> starSpots =
        santa ? std::vector<StarSpot>{} : std::vector<StarSpot>{{-8.0f, -40.0f, 9.0f}, {2.0f, -50.0f, 7.0f}, {11.0f, -41.0f, 7.0f}};
    for (const StarSpot& spot : starSpots) {
        const auto star = P(spot.x, spot.y, spot.z);
        if (!(star.z > -2)) continue;
        ctx.fillEllipse(Rect{star.pt.x - starR, star.pt.y - starR, starR * 2, starR * 2});
    }
    ctx.restoreGState();

    // 帽檐压在头上的一道淡影
    ctx.setStrokeColor(Color::white(0, 0.16f));
    ctx.setLineWidth(2.6f * k);
    ctx.setLineCap(LineCap::Round);
    ctx.setLineJoin(LineJoin::Round);
    {
        std::vector<Pt> shadow;
        shadow.reserve(frontBottom.size());
        for (const Pt& p : frontBottom) shadow.push_back(Pt{p.x, p.y + 1.6f * k});
        ctx.addLines(shadow);
    }
    ctx.strokePath();
    // 毛绒帽檐：宽带子 + 上下沿密集重叠的小毛球（连成一圈蓬松的边，不是一颗颗珠子）
    Path brim;
    brim.addLines(frontTop);
    for (auto it = frontBottom.rbegin(); it != frontBottom.rend(); ++it) brim.addLine(*it);
    brim.closeSubpath();
    ctx.setFillColor(rgb(0xF5F3EE));
    ctx.addPath(brim);
    ctx.fillPath();
    const float puffTop = 2.4f * k, puffBot = 2.2f * k;
    for (const Pt& pt : frontTop) ctx.fillEllipse(Rect{pt.x - puffTop, pt.y - puffTop, puffTop * 2, puffTop * 2});
    for (const Pt& pt : frontBottom) {
        ctx.fillEllipse(Rect{pt.x - puffBot, pt.y - puffBot * 0.93f, puffBot * 2, puffBot * 1.86f});
    }
    // 帽檐上沿一点高光，下沿一点暗部，做出毛绒的体积感
    ctx.setStrokeColor(Color::white(1, 0.9f));
    ctx.setLineWidth(1.0f);
    {
        std::vector<Pt> highlight;
        highlight.reserve(frontTop.size());
        for (const Pt& p : frontTop) highlight.push_back(Pt{p.x, p.y - 1});
        ctx.addLines(highlight);
    }
    ctx.strokePath();
    ctx.setStrokeColor(rgb(0xD8D2C6, 0.8f));
    ctx.setLineWidth(1.1f);
    {
        std::vector<Pt> shade;
        shade.reserve(frontBottom.size());
        for (const Pt& p : frontBottom) shade.push_back(Pt{p.x, p.y + 1.2f});
        ctx.addLines(shade);
    }
    ctx.strokePath();

    // 帽尖绒球
    const float pomR = 4.8f * k;
    ctx.setFillColor(rgb(0xF5F3EE));
    ctx.fillEllipse(Rect{tip.x - pomR, tip.y - pomR, pomR * 2, pomR * 2});
    ctx.setFillColor(Color::white(1, 0.9f));
    ctx.fillEllipse(Rect{tip.x - 2.8f * k, tip.y - 3.2f * k, 3.2f * k, 2.6f * k});
    ctx.restoreGState();
}

// MARK: - Held Prop

/// 爪子捧着的道具：画在右爪位置上方；抿一口时杯口朝嘴边倾斜
inline void CatRenderer::drawHeldProp(Canvas& ctx, const CatPhysics& physics) {
    if (!physics.isHoldingProp || !physics.heldProp) return;
    const CatPhysics::HeldProp prop = *physics.heldProp;
    const Pt paw = physics.rightPaw.point();
    const float tilt = physics.isSipping() ? -0.55f : -0.08f;
    ctx.saveGState();
    ctx.translateBy(paw.x - 1, paw.y - 9);
    ctx.rotate(tilt);
    switch (prop) {
        case CatPhysics::HeldProp::coffee: {
            // 奶白马克杯 + 深咖啡液面 + 把手 + 两缕热气
            const Path body = Path::roundedRectIn(Rect{-7, -8, 14, 15}, 3, 3);
            ctx.setLineWidth(2);
            ctx.setStrokeColor(rgb(0xE9DCC8));
            ctx.addEllipse(Rect{5, -4, 7, 7});
            ctx.strokePath();
            ctx.setFillColor(rgb(0xF6EFE3));
            ctx.addPath(body);
            ctx.fillPath();
            ctx.setStrokeColor(rgb(0xC9B79C));
            ctx.setLineWidth(0.8f);
            ctx.addPath(body);
            ctx.strokePath();
            ctx.setFillColor(rgb(0x6B4226));
            ctx.fillEllipse(Rect{-6, -9, 12, 3.5f});
            // 小爱心杯标
            ctx.setFillColor(rgb(0xE8828F));
            ctx.fillEllipse(Rect{-2.4f, -1.5f, 2.6f, 2.6f});
            ctx.fillEllipse(Rect{-0.2f, -1.5f, 2.6f, 2.6f});
            if (!physics.isSipping()) {
                ctx.setStrokeColor(Color::white(1, 0.65f));
                ctx.setLineWidth(1.1f);
                ctx.setLineCap(LineCap::Round);
                const float steamXs[] = {-2.5f, 2.5f};
                for (int i = 0; i < 2; ++i) {
                    const float x = steamXs[i];
                    const float wobble = std::sin(physics.time * 3 + static_cast<float>(i) * 1.7f) * 1.5f;
                    ctx.move(Pt{x, -11});
                    ctx.addCurve(Pt{x + wobble, -21}, Pt{x + 2.5f, -14}, Pt{x - 2.5f, -18});
                    ctx.strokePath();
                }
            }
            break;
        }
        case CatPhysics::HeldProp::milk: {
            // 奶瓶：白瓶身 + 刻度 + 橙色瓶盖 + 奶嘴
            const Path body = Path::roundedRectIn(Rect{-5, -7, 10, 16}, 3.5f, 3.5f);
            ctx.setFillColor(Color::white(1, 0.96f));
            ctx.addPath(body);
            ctx.fillPath();
            ctx.setStrokeColor(rgb(0x9CC9E8));
            ctx.setLineWidth(0.8f);
            for (float y : {-1.0f, 2.0f, 5.0f}) {
                ctx.move(Pt{-4, y});
                ctx.addLine(Pt{-1.5f, y});
            }
            ctx.strokePath();
            ctx.setFillColor(rgb(0xF4A247));
            ctx.fill(Rect{-5.5f, -10, 11, 3.5f});
            ctx.setFillColor(rgb(0xF2C9A0));
            ctx.fillEllipse(Rect{-2.5f, -15, 5, 6});
            break;
        }
        case CatPhysics::HeldProp::water: {
            // 透明水杯：杯身、水面、高光
            Path glass;
            glass.move(Pt{-6.5f, -9});
            glass.addLine(Pt{6.5f, -9});
            glass.addLine(Pt{5, 8});
            glass.addLine(Pt{-5, 8});
            glass.closeSubpath();
            ctx.setFillColor(rgb(0xDDF1FF, 0.55f));
            ctx.addPath(glass);
            ctx.fillPath();
            Path water;
            water.move(Pt{-6, -3});
            water.addLine(Pt{6, -3});
            water.addLine(Pt{5, 8});
            water.addLine(Pt{-5, 8});
            water.closeSubpath();
            ctx.setFillColor(rgb(0x6EC3F2, 0.75f));
            ctx.addPath(water);
            ctx.fillPath();
            ctx.setStrokeColor(rgb(0x7FB5D6));
            ctx.setLineWidth(0.9f);
            ctx.addPath(glass);
            ctx.strokePath();
            ctx.setStrokeColor(Color::white(1, 0.8f));
            ctx.setLineWidth(1);
            ctx.move(Pt{-3.5f, -6});
            ctx.addLine(Pt{-2.8f, 5});
            ctx.strokePath();
            break;
        }
    }
    ctx.restoreGState();
}

// MARK: - Fish Treat & Swat

/// 小鱼干：金黄鱼身 + 条纹 + 尾鳍 + 鱼眼；被咬掉的一端是一排圆弧缺口
inline void CatRenderer::drawFishTreat(Canvas& ctx, const CatPhysics& physics) {
    const std::optional<Pt> center = physics.fishPoint();
    if (!center) return;
    drawFish(ctx, *center, physics.fishBites);
}

inline void CatRenderer::drawFish(Canvas& ctx, Pt center, int bites, float scale, float angle, bool flipX) {
    const float eaten = static_cast<float>(bites) / 3;  // 0..1 从鱼头一侧往后啃
    if (!(eaten < 0.99f)) return;
    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(angle);
    if (flipX || scale != 1) {
        ctx.scaleBy(flipX ? -scale : scale, scale);
    }
    const float length = 30, height = 12;
    // 只保留没被吃掉的部分：左边界是三个向右鼓的咬痕
    if (eaten > 0) {
        const float cut = -length / 2 + length * eaten * 0.8f;
        Path clip;
        clip.move(Pt{cut, -height});
        const float r = height * 2 / 6;
        for (int i = 0; i < 3; ++i) {
            const float cy = -height + r + static_cast<float>(i) * 2 * r;
            clip.addArc(Pt{cut, cy}, r, -kPi / 2, kPi / 2, false);
        }
        clip.addLine(Pt{length, height});
        clip.addLine(Pt{length, -height});
        clip.closeSubpath();
        ctx.addPath(clip);
        ctx.clip();
    }
    // 尾鳍
    Path tail;
    tail.move(Pt{length / 2 - 3, 0});
    tail.addLine(Pt{length / 2 + 7, -7});
    tail.addQuadCurve(Pt{length / 2 + 7, 7}, Pt{length / 2 + 3, 0});
    tail.closeSubpath();
    ctx.setFillColor(rgb(0xE08A2E));
    ctx.addPath(tail);
    ctx.fillPath();
    // 鱼身
    Path body;
    body.move(Pt{-length / 2, 0});
    body.addQuadCurve(Pt{length / 2 - 2, 0}, Pt{0, -height});
    body.addQuadCurve(Pt{-length / 2, 0}, Pt{0, height});
    body.closeSubpath();
    ctx.saveGState();
    ctx.addPath(body);
    ctx.clip();
    const std::vector<GradientStop> colors = {{0, rgb(0xFFD27A)}, {0.5f, rgb(0xF2A93B)}, {1, rgb(0xC97A22)}};
    ctx.drawLinearGradient(colors, Pt{0, -height / 2}, Pt{0, height / 2});
    ctx.setStrokeColor(rgb(0xB8681C, 0.55f));
    ctx.setLineWidth(1);
    for (float x : {-3.0f, 2.0f, 7.0f}) {
        ctx.move(Pt{x, -5});
        ctx.addQuadCurve(Pt{x, 5}, Pt{x + 2.5f, 0});
    }
    ctx.strokePath();
    ctx.restoreGState();
    // 鱼眼
    ctx.setFillColor(Color::white(1, 0.95f));
    ctx.fillEllipse(Rect{-length / 2 + 4, -2.6f, 4, 4});
    ctx.setFillColor(rgb(0x2A1C10));
    ctx.fillEllipse(Rect{-length / 2 + 5, -1.8f, 2.2f, 2.2f});
    ctx.restoreGState();
}

/// 出爪：爪尖后面两道速度线（黑猫的黑爪子拍出去也看得清）
inline void CatRenderer::drawSwatStreak(Canvas& ctx, const CatPhysics& physics) {
    const auto streak = physics.swatStreak();
    if (!streak || !(streak->extension > 0.35f)) return;
    const Pt paw = streak->paw;
    const float shoulderX =
        CatPhysics::seatAnchor.x + physics.bodyShiftX.value + (paw.x < CatPhysics::seatAnchor.x ? -20.0f : 20.0f);
    const Pt dir = {paw.x - shoulderX, paw.y - 182};
    const float len = std::max(1.0f, std::hypot(dir.x, dir.y));
    const Pt back = {-dir.x / len, -dir.y / len};
    const Pt normal = {-back.y, back.x};
    ctx.saveGState();
    ctx.setStrokeColor(Color::white(1, 0.75f * streak->extension));
    ctx.setLineWidth(1.6f);
    ctx.setLineCap(LineCap::Round);
    for (float offset : {-6.0f, 0.0f, 6.0f}) {
        const Pt start = {paw.x + back.x * 9 + normal.x * offset, paw.y + back.y * 9 + normal.y * offset};
        const Pt end = {start.x + back.x * 14, start.y + back.y * 14};
        ctx.move(start);
        ctx.addLine(end);
    }
    ctx.strokePath();
    ctx.restoreGState();
}

// MARK: - Battery Badge

/// 身体左下方的电量小图标：低电量红色、充电绿色带闪电
inline void CatRenderer::drawBatteryBadge(Canvas& ctx, const CatPhysics& physics) {
    if (!physics.batteryBadge) return;
    const auto& battery = *physics.batteryBadge;
    // 放在身体左下外侧，宽身材的皮肤也压不到肩膀
    const Pt origin = {84, 208};
    const bool low = !battery.onAC && battery.percent <= 20;
    const Color color = battery.onAC ? rgb(0x4CC46A) : (low ? rgb(0xE5484D) : rgb(0xF2B63D));
    ctx.saveGState();
    // 低电量时一闪一闪
    if (low) ctx.setAlpha(0.65f + 0.35f * std::fabs(std::sin(physics.time * 2.5f)));
    const Path pill = Path::roundedRectIn(Rect{origin.x - 4, origin.y - 3, 48, 16}, 8, 8);
    ctx.setFillColor(Color{0.11f, 0.11f, 0.13f, 0.85f});
    ctx.addPath(pill);
    ctx.fillPath();
    const Rect shell = {origin.x, origin.y + 1, 16, 8};
    ctx.setStrokeColor(Color::white(0.95f, 1));
    ctx.setLineWidth(1);
    ctx.stroke(shell);
    ctx.setFillColor(Color::white(0.95f, 1));
    ctx.fill(Rect{shell.maxX(), shell.midY() - 1.5f, 1.6f, 3});
    const float level = std::max(0.08f, static_cast<float>(battery.percent) / 100);
    ctx.setFillColor(color);
    ctx.fill(Rect{shell.minX() + 1.2f, shell.minY() + 1.2f, (shell.width - 2.4f) * level, shell.height - 2.4f});
    const std::string text = std::string(battery.onAC ? "\xE2\x9A\xA1" : "") + std::to_string(battery.percent) + "%";
    ctx.drawText(text, Font{8.5f, 0.4f}, Color::white(0.97f, 1), Pt{shell.maxX() + 4, origin.y - 0.5f});
    ctx.restoreGState();
}

// MARK: - Combat Badge

/// 战斗力小条的排版：贴在键盘底边下面、居中（键盘底边往右下斜，取中间那段的高度）
struct CombatBadgeLayout {
    static constexpr float height = 15;
    static constexpr float padding = 7;
    static constexpr float gap = 8;
    static constexpr float barGap = 4;
    static constexpr float barWidth = 22;
    static constexpr float barHeight = 5;
    /// 键盘底边（含机身厚度）中间那一点下面留的空
    static constexpr float top = 300;
    static constexpr float centerX = 194;

    Rect pill;
    Rect bar;
    float powerX = 0;
    float staminaX = 0;
    float textY = 0;

    CombatBadgeLayout(float powerWidth, float staminaWidth) {
        const float width = padding * 2 + powerWidth + gap + staminaWidth + barGap + barWidth;
        pill = Rect{std::round(centerX - width / 2), top, std::round(width), height};
        powerX = pill.minX() + padding;
        staminaX = powerX + powerWidth + gap;
        textY = pill.minY() + 1.5f;
        bar = Rect{staminaX + staminaWidth + barGap, pill.midY() - barHeight / 2, barWidth, barHeight};
    }
};

/// 键盘下面常驻的小条：「⚔️ 17  ⚡ 83 ▮▮▮▯」，体力条够用绿、偏低黄、累趴了红色一闪一闪
inline void CatRenderer::drawCombatBadge(Canvas& ctx, const CatPhysics& physics) {
    if (!physics.combatBadge) return;
    const CombatBadge badge = *physics.combatBadge;
    // 和电量小图标一样的字号、粗细（0.4 = bold）
    const Font font{8.5f, 0.4f};
    const Color textColor = Color::white(0.97f, 1);
    const std::string power = "\xE2\x9A\x94\xEF\xB8\x8F " + std::to_string(badge.power);
    const std::string stamina = "\xE2\x9A\xA1 " + std::to_string(badge.stamina);
    const bool tired = Stamina::isTired(badge.stamina);
    const Color color = tired ? rgb(0xE5484D) : (badge.stamina < 50 ? rgb(0xF2B63D) : rgb(0x4CC46A));
    const CombatBadgeLayout layout(ctx.measureText(power, font).width, ctx.measureText(stamina, font).width);
    ctx.saveGState();
    if (tired) ctx.setAlpha(0.65f + 0.35f * std::fabs(std::sin(physics.time * 2.5f)));
    ctx.setFillColor(Color{0.11f, 0.11f, 0.13f, 0.85f});
    ctx.addPath(Path::roundedRectIn(layout.pill, layout.pill.height / 2, layout.pill.height / 2));
    ctx.fillPath();
    ctx.setFillColor(Color::white(1, 0.18f));
    ctx.addPath(Path::roundedRectIn(layout.bar, 2, 2));
    ctx.fillPath();
    const float level =
        std::max(0.08f, static_cast<float>(Stamina::clamp(badge.stamina)) / static_cast<float>(Stamina::maximum));
    ctx.setFillColor(color);
    ctx.addPath(Path::roundedRectIn(Rect{layout.bar.minX(), layout.bar.minY(), layout.bar.width * level,
                                         layout.bar.height}, 2, 2));
    ctx.fillPath();
    ctx.drawText(power, font, textColor, Pt{layout.powerX, layout.textY});
    ctx.drawText(stamina, font, textColor, Pt{layout.staminaX, layout.textY});
    ctx.restoreGState();
}

}  // namespace coolcat
