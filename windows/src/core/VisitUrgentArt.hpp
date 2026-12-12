#pragma once
// Sources/VisitUrgentOverlay.swift 里和窗口无关的部分：加急带话在屏幕上陆续弹出一大片加急气泡 + 底部操作条
// （VisitUrgentView 的随时间变化、画、点到了哪、悬停）。
// 窗口本身留给平台外壳：铺满整块屏幕、不抢焦点、出现时让读屏念「「谁」发来加急带话：…」、
// 每帧调 update(age:) 后重画、0.22 秒淡出（一开始收就让点击穿透）、按 onCursorChange 切光标。
#include <cmath>
#include <functional>
#include <string>
#include <utility>
#include <vector>
#include "VisitArtSupport.hpp"

namespace coolcat {

// MARK: - Urgent View

class VisitUrgentView {
public:
    /// 悬停在哪：没有、「马上回话」、「知道了」、第 index 个气泡的小叉
    struct HoveredControl {
        enum class Kind { none, reply, acknowledge, bubbleDismiss };
        Kind kind = Kind::none;
        int index = 0;

        bool operator==(const HoveredControl& other) const {
            return kind == other.kind && (kind != Kind::bubbleDismiss || index == other.index);
        }
        bool operator!=(const HoveredControl& other) const { return !(*this == other); }
    };

    static constexpr int bubbleCount = 14;
    static constexpr double spawnInterval = 0.18;
    static constexpr double popDuration = 0.28;

    std::string sender;
    std::string text;
    bool canReply = true;
    std::function<void()> onAcknowledge;
    std::function<void()> onReply;
    /// NSCursor.pointingHand.set()（true）/ NSCursor.arrow.set()（false）
    std::function<void(bool pointingHand)> onCursorChange;
    /// 画出来的样子变了，外壳该重画了（NSView.needsDisplay）；外壳画完自己清掉
    bool needsDisplay = false;
    /// 视图大小（铺满的那块屏幕，点）
    Rect bounds;

    bool isControlHovered() const { return isControlHovered_; }
    HoveredControl hovered() const { return hovered_; }
    double age() const { return age_; }
    const Rect& barRect() const { return barRect_; }
    const Rect& replyRect() const { return replyRect_; }
    const Rect& ackRect() const { return ackRect_; }
    /// 每个气泡小叉在视图坐标里的点按区域（draw 时算出来的；第几个气泡 + 区域）
    const std::vector<std::pair<int, Rect>>& dismissHits() const { return dismissHits_; }

    /// 读屏念的那句（VisitUrgentOverlay.present 里发的通知）
    std::string accessibilityAnnouncement() const { return "「" + sender + "」发来加急带话：" + text; }

    void update(double age) {
        age_ = age;
        needsDisplay = true;
    }

    // MARK: 鼠标（外壳转发，pt 是视图坐标、y 向下）

    void mouseEntered(Pt pt) { updateHover(pt); }
    void mouseMoved(Pt pt) { updateHover(pt); }

    void mouseExited() {
        isControlHovered_ = false;
        if (hovered_.kind != HoveredControl::Kind::none) {
            hovered_ = HoveredControl{};
            setCursor(false);
            needsDisplay = true;
        }
    }

    void mouseDown(Pt pt) {
        if (canReply && cgRectContains(replyRect_, pt)) {
            if (onReply) onReply();
        } else if (cgRectContains(ackRect_, pt)) {
            if (onAcknowledge) onAcknowledge();
        } else {
            for (const auto& hit : dismissHits_) {
                if (cgRectContains(hit.second.insetBy(-4, -4), pt)) {
                    if (onAcknowledge) onAcknowledge();
                    break;
                }
            }
        }
    }

    // MARK: 画

    void draw(Canvas& ctx) {
        if (!(bounds.width > 0)) return;
        // ctx.clear(bounds)：外壳画之前自己清成透明
        const Affine viewCTM = ctx.ctm();

        const float scrimAlpha = static_cast<float>(std::min(1.0, age_ / 1.2) * 0.24);
        ctx.setFillColor(Color{36.0f / 255, 8.0f / 255, 6.0f / 255, scrimAlpha});
        ctx.fill(bounds);

        dismissHits_.clear();
        for (int index = 0; index < static_cast<int>(slots().size()); ++index) {
            const Slot& slot = slots()[static_cast<size_t>(index)];
            const double localAge = age_ - static_cast<double>(index) * spawnInterval;
            if (!(localAge > 0)) continue;
            const float popT = static_cast<float>(std::min(1.0, localAge / popDuration));
            const float scale = std::max(0.05f, easeOutBack(popT));
            const float bob = static_cast<float>(std::sin(age_ * 4.5 + static_cast<double>(index) * 1.1)) * 1.6f;
            const float alpha = static_cast<float>(std::min(1.0, localAge / 0.12));
            drawUrgentBubble(ctx, index, slot, scale, bob, alpha, viewCTM);
        }

        drawActionBar(ctx, viewCTM);
    }

private:
    struct Slot {
        float nx;
        float ny;
        float angleDeg;
        bool isHero;
        int palette;
    };

    static const std::vector<Slot>& slots() {
        static const std::vector<Slot> table = {
            {0.50f, 0.27f, -1.5f, true, 2},  {0.21f, 0.19f, 4.0f, false, 0},  {0.79f, 0.20f, -4.4f, false, 1},
            {0.16f, 0.44f, -3.2f, false, 1}, {0.84f, 0.42f, 3.8f, false, 0},  {0.36f, 0.15f, 2.4f, false, 1},
            {0.65f, 0.16f, -2.8f, false, 0}, {0.30f, 0.56f, 4.5f, false, 0},  {0.70f, 0.55f, -4.2f, false, 1},
            {0.18f, 0.66f, 2.6f, false, 1},  {0.81f, 0.65f, -3.0f, false, 0}, {0.49f, 0.63f, 1.8f, false, 1},
            {0.34f, 0.37f, -3.5f, false, 0}, {0.52f, 0.43f, 0.8f, true, 2}};
        return table;
    }


    void setCursor(bool pointingHand) {
        if (onCursorChange) onCursorChange(pointingHand);
    }

    void updateHover(Pt pt) {
        isControlHovered_ = cgRectContains(barRect_, pt);
        HoveredControl next;
        if (canReply && cgRectContains(replyRect_, pt)) {
            next.kind = HoveredControl::Kind::reply;
        } else if (cgRectContains(ackRect_, pt)) {
            next.kind = HoveredControl::Kind::acknowledge;
        } else {
            // 后画的在上面：倒着找
            for (auto it = dismissHits_.rbegin(); it != dismissHits_.rend(); ++it) {
                if (cgRectContains(it->second.insetBy(-4, -4), pt)) {
                    next.kind = HoveredControl::Kind::bubbleDismiss;
                    next.index = it->first;
                    break;
                }
            }
        }
        if (next != hovered_) {
            hovered_ = next;
            setCursor(next.kind != HoveredControl::Kind::none);
            needsDisplay = true;
        }
    }

    void drawUrgentBubble(Canvas& ctx, int index, const Slot& slot, float scale, float bobY, float alpha,
                          const Affine& viewCTM) {
        const float maxTextW = slot.isHero ? 300 : 230;
        const float padX = slot.isHero ? 18 : 13;
        const float padY = slot.isHero ? 14 : 10;
        const float tailH = 8;
        const float dismissSize = 16;

        const std::string badgeText = slot.palette == 2 ? "🚨 加急带话" : (slot.palette == 0 ? "🚨 加急" : "⚡ 急事");
        const std::string senderText = "来自「" + sender + "」";

        Color fillColor;
        Color borderColor;
        Color badgeBg;
        Color badgeFg;
        Color senderFg;
        Color bodyFg;

        switch (slot.palette) {
            case 2:
                fillColor = Color{217.0f / 255, 56.0f / 255, 50.0f / 255, 1};
                borderColor = Color{255.0f / 255, 218.0f / 255, 150.0f / 255, 0.92f};
                badgeBg = Color{1, 230.0f / 255, 145.0f / 255, 1};
                badgeFg = Color{165.0f / 255, 30.0f / 255, 26.0f / 255, 1};
                senderFg = Color{1, 236.0f / 255, 205.0f / 255, 1};
                bodyFg = Color::white(1);
                break;
            case 1:
                fillColor = Color{1, 249.0f / 255, 236.0f / 255, 1};
                borderColor = Color{232.0f / 255, 136.0f / 255, 36.0f / 255, 1};
                badgeBg = Color{232.0f / 255, 136.0f / 255, 36.0f / 255, 0.16f};
                badgeFg = Color{194.0f / 255, 96.0f / 255, 12.0f / 255, 1};
                senderFg = Color{145.0f / 255, 92.0f / 255, 42.0f / 255, 1};
                bodyFg = Color{46.0f / 255, 30.0f / 255, 18.0f / 255, 1};
                break;
            default:
                fillColor = Color{1, 246.0f / 255, 244.0f / 255, 1};
                borderColor = Color{224.0f / 255, 72.0f / 255, 62.0f / 255, 1};
                badgeBg = Color{224.0f / 255, 72.0f / 255, 62.0f / 255, 0.15f};
                badgeFg = Color{198.0f / 255, 42.0f / 255, 36.0f / 255, 1};
                senderFg = Color{140.0f / 255, 70.0f / 255, 64.0f / 255, 1};
                bodyFg = Color{46.0f / 255, 26.0f / 255, 24.0f / 255, 1};
                break;
        }

        const Font badgeFont{slot.isHero ? 11.5f : 10, 0.4f};
        const Font senderFont{slot.isHero ? 12 : 10.5f, 0.3f};
        const Font bodyFont{slot.isHero ? 18 : 13.5f, 0.4f};

        const Size badgeSize = ctx.measureText(badgeText, badgeFont);
        const float badgePillW = std::ceil(badgeSize.width) + 12;
        const float badgePillH = std::ceil(badgeSize.height) + 4;
        const Size senderSize = ctx.measureText(senderText, senderFont);
        const TextLayout body = layoutText(ctx, text, bodyFont, maxTextW, 180);
        const Size bodyBounds = body.size();
        const float headerRowW = badgePillW + 6 + std::ceil(senderSize.width) + dismissSize + 10;
        const float cardW =
            std::max(slot.isHero ? 260.0f : 196.0f, padX * 2 + std::max(headerRowW, std::ceil(bodyBounds.width)));
        const float cardH = padY + badgePillH + 7 + std::ceil(bodyBounds.height) + padY;

        const float cx = bounds.width * slot.nx;
        const float cy = bounds.height * slot.ny + bobY;
        const Rect card{-cardW / 2, -cardH / 2, cardW, cardH};
        const float rad = slot.angleDeg * 3.14159265358979f / 180;

        ctx.saveGState();
        ctx.translateBy(cx, cy);
        ctx.rotate(rad);
        ctx.scaleBy(scale, scale);
        ctx.setAlpha(alpha);

        const Path path = bubblePath(card, tailH);
        ctx.saveGState();
        fillPathWithShadow(ctx, path, fillColor,
                           ShadowSpec{Size{0, 5}, 14, Color::white(0, slot.isHero ? 0.34f : 0.22f)}, viewCTM);
        ctx.restoreGState();

        ctx.setStrokeColor(borderColor);
        ctx.setLineWidth(slot.isHero ? 2.2f : 1.6f);
        ctx.addPath(path);
        ctx.strokePath();

        const Rect pillRect{card.minX() + padX, card.minY() + padY, badgePillW, badgePillH};
        const Path pillPath = Path::roundedRectIn(pillRect, badgePillH / 2, badgePillH / 2);
        ctx.setFillColor(badgeBg);
        ctx.addPath(pillPath);
        ctx.fillPath();
        ctx.drawText(badgeText, badgeFont, badgeFg, Pt{pillRect.minX() + 6, pillRect.minY() + 2});
        ctx.drawText(senderText, senderFont, senderFg, Pt{pillRect.maxX() + 6, pillRect.midY() - senderSize.height / 2});

        const Rect dismissLocal{card.maxX() - 9 - dismissSize, card.minY() + 8, dismissSize, dismissSize};
        const bool dismissHovered =
            hovered_.kind == HoveredControl::Kind::bubbleDismiss && hovered_.index == index;
        const Path circle = Path::ellipseIn(dismissLocal);
        ctx.setFillColor(slot.palette == 2 ? Color::white(1, dismissHovered ? 0.28f : 0.16f)
                                           : Color::white(0, dismissHovered ? 0.16f : 0.07f));
        ctx.addPath(circle);
        ctx.fillPath();
        ctx.setStrokeColor(slot.palette == 2 ? Color::white(1, 0.92f) : Color::white(0.25f, 0.8f));
        ctx.setLineWidth(1.3f);
        ctx.setLineCap(LineCap::Round);
        const float dInset = 4.6f;
        ctx.move(Pt{dismissLocal.minX() + dInset, dismissLocal.minY() + dInset});
        ctx.addLine(Pt{dismissLocal.maxX() - dInset, dismissLocal.maxY() - dInset});
        ctx.move(Pt{dismissLocal.maxX() - dInset, dismissLocal.minY() + dInset});
        ctx.addLine(Pt{dismissLocal.minX() + dInset, dismissLocal.maxY() - dInset});
        ctx.strokePath();

        const Rect textRect{card.minX() + padX, pillRect.maxY() + 7, cardW - padX * 2,
                            std::ceil(bodyBounds.height) + 4};
        drawTextLayout(ctx, body, bodyFont, bodyFg, textRect);

        // Convert close button center to view coordinates for hit-testing
        const Pt hitCenter{cx + (dismissLocal.midX() * std::cos(rad) - dismissLocal.midY() * std::sin(rad)) * scale,
                           cy + (dismissLocal.midX() * std::sin(rad) + dismissLocal.midY() * std::cos(rad)) * scale};
        const float hitSize = dismissSize * scale;
        dismissHits_.emplace_back(
            index, Rect{hitCenter.x - hitSize / 2, hitCenter.y - hitSize / 2, hitSize, hitSize});
        ctx.restoreGState();
    }

    void drawActionBar(Canvas& ctx, const Affine& viewCTM) {
        const float btnH = 36;
        const float replyW = 112;
        const float ackW = 166;
        const float gap = 12;
        const float padX = 14;
        const float padY = 9;
        const float innerW = canReply ? replyW + gap + ackW : ackW;
        const float barW = innerW + padX * 2;
        const float barH = btnH + padY * 2;
        const float barY = std::max(40.0f, bounds.height - 140);
        barRect_ = Rect{bounds.midX() - barW / 2, barY, barW, barH};

        const Path capsule = Path::roundedRectIn(barRect_, barH / 2, barH / 2);
        ctx.saveGState();
        fillPathWithShadow(ctx, capsule, Color{28.0f / 255, 22.0f / 255, 20.0f / 255, 0.90f},
                           ShadowSpec{Size{0, 6}, 18, Color::white(0, 0.35f)}, viewCTM);
        ctx.restoreGState();

        ctx.saveGState();
        ctx.setStrokeColor(Color{242.0f / 255, 120.0f / 255, 92.0f / 255, 0.55f});
        ctx.setLineWidth(1.2f);
        ctx.addPath(capsule);
        ctx.strokePath();
        ctx.restoreGState();

        float cursorX = barRect_.minX() + padX;
        const float btnY = barRect_.minY() + padY;
        if (canReply) {
            replyRect_ = Rect{cursorX, btnY, replyW, btnH};
            const bool isHov = hovered_.kind == HoveredControl::Kind::reply;
            const Path pill = Path::roundedRectIn(replyRect_, btnH / 2, btnH / 2);
            ctx.setFillColor(Color::white(1, isHov ? 0.22f : 0.12f));
            ctx.addPath(pill);
            ctx.fillPath();
            ctx.setStrokeColor(Color::white(1, isHov ? 0.65f : 0.35f));
            ctx.setLineWidth(1);
            ctx.addPath(pill);
            ctx.strokePath();
            drawBarLabel(ctx, "💬 马上回话", replyRect_, Color::white(1));
            cursorX += replyW + gap;
        } else {
            replyRect_ = Rect{};
        }

        ackRect_ = Rect{cursorX, btnY, ackW, btnH};
        const bool isHov = hovered_.kind == HoveredControl::Kind::acknowledge;
        const Path ackPill = Path::roundedRectIn(ackRect_, btnH / 2, btnH / 2);
        ctx.setFillColor(Color{isHov ? 236.0f / 255 : 217.0f / 255, 62.0f / 255, 54.0f / 255, 1});
        ctx.addPath(ackPill);
        ctx.fillPath();
        drawBarLabel(ctx, "👌 知道了（全部收起）", ackRect_, Color::white(1));
    }

    void drawBarLabel(Canvas& ctx, const std::string& label, const Rect& rect, const Color& color) {
        const Font font{13, 0.3f};
        const Size size = ctx.measureText(label, font);
        ctx.drawText(label, font, color, Pt{rect.midX() - size.width / 2, rect.midY() - size.height / 2});
    }

    Path bubblePath(const Rect& card, float tailH) const {
        const float r = 14;
        const float x0 = card.minX(), x1 = card.maxX(), y0 = card.minY(), y1 = card.maxY();
        const float tx = card.midX();
        Path p;
        p.move(Pt{x0 + r, y0});
        p.addLine(Pt{x1 - r, y0});
        p.addArc(Pt{x1, y0}, Pt{x1, y0 + r}, r);
        p.addLine(Pt{x1, y1 - r});
        p.addArc(Pt{x1, y1}, Pt{x1 - r, y1}, r);
        p.addLine(Pt{tx + 7, y1});
        p.addLine(Pt{tx, y1 + tailH});
        p.addLine(Pt{tx - 7, y1});
        p.addLine(Pt{x0 + r, y1});
        p.addArc(Pt{x0, y1}, Pt{x0, y1 - r}, r);
        p.addLine(Pt{x0, y0 + r});
        p.addArc(Pt{x0, y0}, Pt{x0 + r, y0}, r);
        p.closeSubpath();
        return p;
    }

    static float easeOutBack(float t) {
        const float c1 = 1.70158f;
        const float c3 = c1 + 1;
        const float u = std::min(std::max(t, 0.0f), 1.0f) - 1;
        return 1 + c3 * u * u * u + c1 * u * u;
    }

    bool isControlHovered_ = false;
    double age_ = 0;
    Rect barRect_;
    Rect replyRect_;
    Rect ackRect_;
    std::vector<std::pair<int, Rect>> dismissHits_;
    HoveredControl hovered_;
};

}  // namespace coolcat
