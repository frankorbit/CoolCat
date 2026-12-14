#pragma once
// Sources/VisitBubbleWindow.swift 里和窗口无关的部分：串门时跟在猫头顶上方的带话 / 回话信封气泡的
// 排版（configure）、画（draw）、点到了哪（hit test / hover），以及 VisitBubbleWindow.place 的摆放算术。
// 窗口本身（不抢焦点的透明置顶面板、层级、鼠标事件、显隐、透明度）留给平台外壳：
//   · 外壳收到鼠标进入 / 移动 / 离开 / 按下 / 抬起，换成视图坐标（y 向下）后调 mouseEntered / mouseMoved / …
//   · onCursorChange 回调里切换手形 / 箭头光标；needsDisplay 变 true 时重画
//   · 每次重画前自己把窗口清成全透明（Swift 的 ctx.clear(bounds)）
#include <cmath>
#include <functional>
#include <optional>
#include <string>
#include "CanvasImage.hpp"
#include "VisitArtSupport.hpp"

namespace coolcat {

// MARK: - Bubble Content

enum class VisitBubbleStyle {
    /// 自动翻盖拆开的信封 + 向上探出的信纸气泡
    openedLetter,
    /// 客人猫叼着回信准备离开时的封口小信封卡片
    sealedSending
};

struct VisitBubbleContent {
    std::optional<std::string> header;
    std::string text;
    bool showReplyButton = false;
    bool showDismissButton = false;
    VisitBubbleStyle style = VisitBubbleStyle::openedLetter;
    /// 药丸按钮上的字（回话、开门……）
    std::string replyTitle = "回话";
    /// 带话附的图（画在信纸正文下面，点了放大看）
    std::optional<CanvasImage> image;
    bool isTripReport = false;

    bool operator==(const VisitBubbleContent& other) const {
        const bool sameImage = image.has_value() == other.image.has_value() &&
                               (!image || image->handle == other.image->handle);
        return isTripReport == other.isTripReport && header == other.header && text == other.text && showReplyButton == other.showReplyButton &&
               showDismissButton == other.showDismissButton && style == other.style &&
               replyTitle == other.replyTitle && sameImage;
    }
    bool operator!=(const VisitBubbleContent& other) const { return !(*this == other); }
};

// MARK: - Bubble View

class VisitBubbleView {
public:
    enum class HoveredButton { none, reply, dismiss, image };

    static constexpr float shadowMargin = 8;
    static constexpr float maxTextWidth = 204;
    static constexpr float padX = 11;
    static constexpr float padY = 8;
    static constexpr float paperInsetX = 5;
    static constexpr float flapHeight = 14;
    static constexpr float pocketHeight = 21;
    static constexpr float tailHeight = 7;
    static constexpr float tailHalfWidth = 6;
    static constexpr float cornerRadius = 10;
    static constexpr float dismissSize = 16;
    static constexpr float replyHeight = 20;
    static constexpr Size sealedIconSize{22, 15};
    /// 信纸上的图最多多高（宽度跟正文一样最多 maxTextWidth）
    static constexpr float maxImageHeight = 150;

    // Warm stationery palette (legible on both light and dark desktops)
    static Color shadowColor() { return {38.0f / 255, 26.0f / 255, 14.0f / 255, 0.28f}; }
    static Color paperFill() { return {1.0f, 251.0f / 255, 242.0f / 255, 1}; }
    static Color paperBorder() { return {215.0f / 255, 196.0f / 255, 163.0f / 255, 1}; }
    static Color backFlapFill() { return {239.0f / 255, 225.0f / 255, 196.0f / 255, 1}; }
    static Color pocketFill() { return {244.0f / 255, 231.0f / 255, 206.0f / 255, 1}; }
    static Color sealedFill() { return {246.0f / 255, 234.0f / 255, 210.0f / 255, 1}; }
    static Color envelopeBorder() { return {199.0f / 255, 176.0f / 255, 138.0f / 255, 1}; }
    static Color creaseColor() { return {204.0f / 255, 182.0f / 255, 145.0f / 255, 0.9f}; }
    static Color waxHeartColor() { return {224.0f / 255, 82.0f / 255, 90.0f / 255, 1}; }
    static Color headerColor() { return {196.0f / 255, 77.0f / 255, 66.0f / 255, 1}; }
    static Color bodyColor() { return {46.0f / 255, 38.0f / 255, 32.0f / 255, 1}; }

    static Font headerFont() { return {10, 0.3f}; }
    static Font bodyFont() { return {12, 0.23f}; }

    std::function<void()> onReply;
    std::function<void()> onDismiss;
    std::function<void()> onImageClick;
    /// NSCursor.pointingHand.set()（true）/ NSCursor.arrow.set()（false）
    std::function<void(bool pointingHand)> onCursorChange;
    /// 画出来的样子变了，外壳该重画了（NSView.needsDisplay）；外壳画完自己清掉
    bool needsDisplay = false;
    /// 平台画位图（信纸上附的图）
    DrawCanvasImage drawImage;

    bool isHovered() const { return isHovered_; }
    HoveredButton hoveredButton() const { return hoveredButton_; }
    float openProgress() const { return openProgress_; }
    float tailX() const { return tailX_; }
    const VisitBubbleContent& content() const { return content_; }
    std::optional<Rect> replyRect() const { return replyRect_; }
    std::optional<Rect> dismissRect() const { return dismissRect_; }
    std::optional<Rect> imageRect() const { return imageRect_; }

    void updateTailX(float x) {
        if (!(std::fabs(x - tailX_) > 0.5f)) return;
        tailX_ = x;
        needsDisplay = true;
    }

    void updateOpenProgress(float progress) {
        const float clamped = std::min(std::max(progress, 0.0f), 1.0f);
        if (clamped == openProgress_) return;
        openProgress_ = clamped;
        if (!canInteractWithPaper() && hoveredButton_ != HoveredButton::none) {
            hoveredButton_ = HoveredButton::none;
            setCursor(false);
        }
        needsDisplay = true;
    }

    /// 排版：返回整个视图（窗口内容）的大小。要量字，所以要一块画布（外壳拿窗口的画布或一块离屏的都行）
    Size configure(Canvas& measure, const VisitBubbleContent& content) {
        resetHover();
        content_ = content;
        usesPaper_ = false;
        const float m = shadowMargin;

        if (content.header && !content.header->empty()) {
            headerAttr_ = *content.header;
        } else {
            headerAttr_.reset();
        }
        textLayout_ = layoutText(measure, content.text, bodyFont(), maxTextWidth, 160);

        const Size headerSize = headerAttr_ ? measure.measureText(*headerAttr_, headerFont()) : Size{};
        const Size textBounds = textLayout_.size();
        const float textW = std::ceil(textBounds.width);
        const float textH = std::ceil(textBounds.height);
        std::optional<Size> imageSize;
        if (content.style == VisitBubbleStyle::openedLetter && content.image) {
            imageSize = fittedLetterImageSize(
                Size{static_cast<float>(content.image->width), static_cast<float>(content.image->height)},
                Size{maxTextWidth, maxImageHeight});
        }

        switch (content.style) {
            case VisitBubbleStyle::openedLetter: {
                openProgress_ = 0;
                sealedCardRect_ = Rect{};
                sealedIconRect_ = Rect{};

                const float dismissReserve = content.showDismissButton ? dismissSize + 6 : 0;
                // 药丸跟着字宽走：「回话」两个字 44 点，「开门看信」这种四个字的要更宽
                const float replyLabelWidth = std::ceil(measure.measureText(content.replyTitle, replyLabelFont()).width);
                const float replyWidth = content.showReplyButton ? std::max(44.0f, replyLabelWidth + 18) : 0;
                const float firstLineW = headerAttr_ ? headerSize.width + dismissReserve : textW + dismissReserve;
                const float bodyMinW = std::max({firstLineW, textW, replyWidth, imageSize ? imageSize->width : 0.0f});
                const float paperW = std::max(124.0f, padX * 2 + bodyMinW);
                const float envelopeW = paperW + paperInsetX * 2;

                const float paperTopY = m + flapHeight;
                float innerY = paperTopY + padY;
                if (headerAttr_) {
                    headerRect_ = Rect{m + paperInsetX + padX, innerY, headerSize.width, std::ceil(headerSize.height)};
                    dividerY_ = headerRect_.maxY() + 3.5f;
                    innerY = headerRect_.maxY() + 7;
                } else {
                    headerRect_ = Rect{};
                    dividerY_.reset();
                }

                textRect_ = Rect{m + paperInsetX + padX, innerY, textW, textH};
                innerY = textRect_.maxY();

                if (imageSize) {
                    innerY += 6;
                    // 图在信纸里居中
                    imageRect_ = Rect{m + paperInsetX + (paperW - imageSize->width) / 2, innerY, imageSize->width,
                                      imageSize->height};
                    innerY += imageSize->height;
                } else {
                    imageRect_.reset();
                }

                if (content.showReplyButton) {
                    innerY += 6;
                    replyRect_ = Rect{m + paperInsetX + paperW - padX - replyWidth, innerY, replyWidth, replyHeight};
                    innerY += replyHeight;
                } else {
                    replyRect_.reset();
                }

                const float paperH = (innerY + padY) - paperTopY;
                paperRect_ = Rect{m + paperInsetX, paperTopY, paperW, paperH};
                pocketRect_ = Rect{m, paperRect_.maxY(), envelopeW, pocketHeight};

                if (content.showDismissButton) {
                    dismissRect_ = Rect{paperRect_.maxX() - 7 - dismissSize, paperRect_.minY() + 6, dismissSize,
                                        dismissSize};
                } else {
                    dismissRect_.reset();
                }

                const Size totalSize{envelopeW + m * 2, pocketRect_.maxY() + tailHeight + m};
                bounds_ = Rect{0, 0, totalSize.width, totalSize.height};
                tailX_ = totalSize.width / 2;
                needsDisplay = true;
                return totalSize;
            }

            case VisitBubbleStyle::sealedSending: {
                openProgress_ = 1;
                paperRect_ = Rect{};
                pocketRect_ = Rect{};
                dividerY_.reset();
                replyRect_.reset();
                dismissRect_.reset();
                imageRect_.reset();

                const float iconSpace = sealedIconSize.width + 9;
                const float contentW = std::max(headerSize.width, textW);
                const float cardW = std::max(144.0f, padX * 2 + iconSpace + contentW);
                const float contentX = m + padX + iconSpace;

                float innerY = m + padY;
                if (headerAttr_) {
                    headerRect_ = Rect{contentX, innerY, headerSize.width, std::ceil(headerSize.height)};
                    innerY = headerRect_.maxY() + 3;
                } else {
                    headerRect_ = Rect{};
                }
                textRect_ = Rect{contentX, innerY, textW, textH};
                innerY = textRect_.maxY();

                const float cardH = std::max(36.0f, (innerY + padY) - m);
                sealedCardRect_ = Rect{m, m, cardW, cardH};
                sealedIconRect_ = Rect{m + padX, sealedCardRect_.midY() - sealedIconSize.height / 2,
                                       sealedIconSize.width, sealedIconSize.height};

                const Size totalSize{cardW + m * 2, sealedCardRect_.maxY() + tailHeight + m};
                bounds_ = Rect{0, 0, totalSize.width, totalSize.height};
                tailX_ = totalSize.width / 2;
                needsDisplay = true;
                return totalSize;
            }
        }
        return {};
    }

    // MARK: 鼠标（外壳转发，pt 是视图坐标、y 向下）

    void mouseEntered(Pt pt) {
        isHovered_ = true;
        updateHoverButton(pt);
    }

    void mouseMoved(Pt pt) {
        isHovered_ = true;
        updateHoverButton(pt);
    }

    void resetHover() {
        isHovered_ = false;
        if (hoveredButton_ != HoveredButton::none) {
            hoveredButton_ = HoveredButton::none;
            setCursor(false);
            needsDisplay = true;
        }
    }

    void mouseExited() { resetHover(); }

    void mouseDown(Pt pt) { updateHoverButton(pt); }

    void mouseUp(Pt pt) {
        if (!canInteractWithPaper()) return;
        if (dismissRect_ && cgRectContains(dismissRect_->insetBy(-3, -3), pt)) {
            if (onDismiss) onDismiss();
        } else if (replyRect_ && cgRectContains(replyRect_->insetBy(-3, -3), pt)) {
            if (onReply) onReply();
        } else if (imageRect_ && cgRectContains(*imageRect_, pt)) {
            if (onImageClick) onImageClick();
        }
    }

    /// pt 下面是哪个能点的东西（悬停判定，和 updateHoverButton 同一套规则）
    HoveredButton hitTest(Pt pt) const {
        if (canInteractWithPaper() && dismissRect_ && cgRectContains(dismissRect_->insetBy(-3, -3), pt)) {
            return HoveredButton::dismiss;
        }
        if (canInteractWithPaper() && replyRect_ && cgRectContains(replyRect_->insetBy(-3, -3), pt)) {
            return HoveredButton::reply;
        }
        if (canInteractWithPaper() && onImageClick && imageRect_ && cgRectContains(*imageRect_, pt)) {
            return HoveredButton::image;
        }
        return HoveredButton::none;
    }

    void setPaperControls(std::optional<Rect> image, std::optional<Rect> reply, std::optional<Rect> dismiss) {
        usesPaper_ = true;
        imageRect_ = image;
        replyRect_ = reply;
        dismissRect_ = dismiss;
    }
    void drawControls(Canvas& ctx) {
        if (imageRect_ && content_.image) drawLetterImage(ctx, *content_.image, *imageRect_);
        if (replyRect_) drawReplyButton(ctx, *replyRect_);
        if (dismissRect_) drawDismissButton(ctx, *dismissRect_);
    }

    // MARK: 画

    void draw(Canvas& ctx) {
        // ctx.clear(bounds)：外壳画之前自己清成透明
        const Affine viewCTM = ctx.ctm();
        switch (content_.style) {
            case VisitBubbleStyle::openedLetter: drawOpenedLetter(ctx, viewCTM); break;
            case VisitBubbleStyle::sealedSending: drawSealedSending(ctx, viewCTM); break;
        }
    }

private:
    static Font replyLabelFont() { return {10.5f, 0.3f}; }
    static Color replyLabelColor() { return {184.0f / 255, 56.0f / 255, 64.0f / 255, 1}; }

    bool usesPaper_ = false;
    bool canInteractWithPaper() const {
        return content_.style == VisitBubbleStyle::openedLetter && openProgress_ >= (usesPaper_ ? 0.94f : 0.85f);
    }

    void setCursor(bool pointingHand) {
        if (onCursorChange) onCursorChange(pointingHand);
    }

    void updateHoverButton(Pt pt) {
        const HoveredButton next = hitTest(pt);
        if (next != hoveredButton_) {
            hoveredButton_ = next;
            setCursor(next != HoveredButton::none);
            needsDisplay = true;
        }
    }

    // MARK: - Opened Letter Style

    void drawOpenedLetter(Canvas& ctx, const Affine& viewCTM) {
        if (!(pocketRect_.width > 0)) return;

        const float flapRaw = std::min(1.0f, std::max(0.0f, openProgress_ / 0.45f));
        const float flapT = easeOutCubic(flapRaw);
        const float slideRaw = std::min(1.0f, std::max(0.0f, (openProgress_ - 0.20f) / 0.80f));
        const float slideT = easeOutCubic(slideRaw);

        const float backTopY = pocketRect_.minY() - (pocketRect_.minY() - paperRect_.minY()) * slideT;
        const Rect envelopeBackRect{pocketRect_.minX(), backTopY, pocketRect_.width, pocketRect_.maxY() - backTopY};

        float tipY;
        if (flapT < 0.5f) {
            const float downFraction = 1 - flapT * 2;
            tipY = backTopY + (pocketHeight * 0.68f) * downFraction;
        } else {
            const float upFraction = (flapT - 0.5f) * 2;
            tipY = backTopY - flapHeight * upFraction;
        }

        // 1. Unified shadow silhouette for the envelope (back + upward flap if open + pocket with pointer tail)
        Path shadowPath;
        shadowPath.addPath(bottomTailCardPath(pocketRect_, false));
        if (slideT > 0.01f) {
            shadowPath.addRoundedRect(envelopeBackRect, 4, 4);
        }
        if (flapT >= 0.5f) {
            shadowPath.addPath(flapPath(pocketRect_.minX(), pocketRect_.maxX(), backTopY, tipY));
        }
        ctx.saveGState();
        fillPathWithShadow(ctx, shadowPath, pocketFill(), ShadowSpec{Size{0, 2.5f}, 6, shadowColor()}, viewCTM);
        ctx.restoreGState();

        // Envelope back wall + opened top flap (behind the emerging letter paper)
        if (slideT > 0.01f) {
            const Path backPath = Path::roundedRectIn(envelopeBackRect, 4, 4);
            ctx.saveGState();
            ctx.setFillColor(backFlapFill());
            ctx.addPath(backPath);
            ctx.fillPath();
            ctx.setStrokeColor(envelopeBorder());
            ctx.setLineWidth(1);
            ctx.addPath(backPath);
            ctx.strokePath();
            ctx.restoreGState();
        }
        if (flapT >= 0.5f) {
            const Path openFlap = flapPath(pocketRect_.minX(), pocketRect_.maxX(), backTopY, tipY);
            ctx.saveGState();
            ctx.setFillColor(backFlapFill());
            ctx.addPath(openFlap);
            ctx.fillPath();
            ctx.setStrokeColor(envelopeBorder());
            ctx.setLineWidth(1);
            ctx.setLineJoin(LineJoin::Round);
            ctx.addPath(openFlap);
            ctx.strokePath();
            ctx.restoreGState();
        }

        // 2. Emerging cream letter paper (clipped at pocket mouth so it slides out from inside)
        if (slideT > 0.01f) {
            const float offsetY = paperRect_.height * 0.72f * (1 - slideT);
            const float paperAlpha = std::min(1.0f, slideT * 1.8f);
            ctx.saveGState();
            ctx.clipTo(Rect{bounds_.minX(), bounds_.minY(), bounds_.width, pocketRect_.minY() + 4});
            ctx.setAlpha(paperAlpha);
            ctx.translateBy(0, offsetY);

            const Rect paperDrawRect{paperRect_.minX(), paperRect_.minY(), paperRect_.width, paperRect_.height + 6};
            const Path paperPath = Path::roundedRectIn(paperDrawRect, 6, 6);
            ctx.setFillColor(paperFill());
            ctx.addPath(paperPath);
            ctx.fillPath();
            ctx.setStrokeColor(paperBorder());
            ctx.setLineWidth(1);
            ctx.addPath(paperPath);
            ctx.strokePath();

            if (headerAttr_) {
                ctx.drawText(*headerAttr_, headerFont(), headerColor(), Pt{headerRect_.minX(), headerRect_.minY()});
            }
            if (dividerY_) {
                ctx.saveGState();
                ctx.setStrokeColor(paperBorder());
                ctx.setAlpha(paperAlpha * 0.55f);
                ctx.setLineWidth(0.75f);
                ctx.move(Pt{paperRect_.minX() + padX, *dividerY_});
                ctx.addLine(Pt{paperRect_.maxX() - padX, *dividerY_});
                ctx.strokePath();
                ctx.restoreGState();
            }
            drawTextLayout(ctx, textLayout_, bodyFont(), bodyColor(), textRect_);

            if (imageRect_ && content_.image) {
                drawLetterImage(ctx, *content_.image, *imageRect_);
            }

            if (replyRect_) {
                drawReplyButton(ctx, *replyRect_);
            }
            if (dismissRect_) {
                drawDismissButton(ctx, *dismissRect_);
            }
            ctx.restoreGState();
        }

        // 3. Front envelope pocket + bottom tail + V-fold creases + centered red heart seal
        const Path pocketPath = bottomTailCardPath(pocketRect_, false);
        ctx.saveGState();
        ctx.setFillColor(pocketFill());
        ctx.addPath(pocketPath);
        ctx.fillPath();

        ctx.saveGState();
        ctx.addPath(pocketPath);
        ctx.clip();
        ctx.setStrokeColor(creaseColor());
        ctx.setLineWidth(0.85f);
        ctx.move(Pt{pocketRect_.minX() + 4, pocketRect_.maxY() - 2});
        ctx.addLine(Pt{pocketRect_.midX(), pocketRect_.minY() + 7});
        ctx.addLine(Pt{pocketRect_.maxX() - 4, pocketRect_.maxY() - 2});
        ctx.strokePath();
        ctx.restoreGState();

        ctx.setStrokeColor(envelopeBorder());
        ctx.setLineWidth(1);
        ctx.addPath(pocketPath);
        ctx.strokePath();
        ctx.restoreGState();

        const float sealY = flapT < 0.5f ? std::max(pocketRect_.minY() + 7, tipY) : pocketRect_.minY() + 9;
        if (flapT >= 0.5f) {
            drawHeartSeal(ctx, Pt{pocketRect_.midX(), sealY}, 1.0f);
        }

        // 4. Closed flap in front of the pocket before it flips open
        if (flapT < 0.5f) {
            const Path closedFlap = flapPath(pocketRect_.minX(), pocketRect_.maxX(), backTopY, tipY);
            ctx.saveGState();
            ctx.setFillColor(backFlapFill());
            ctx.addPath(closedFlap);
            ctx.fillPath();
            ctx.setStrokeColor(envelopeBorder());
            ctx.setLineWidth(1);
            ctx.setLineJoin(LineJoin::Round);
            ctx.addPath(closedFlap);
            ctx.strokePath();
            ctx.restoreGState();
            drawHeartSeal(ctx, Pt{pocketRect_.midX(), sealY}, 1.0f);
        }
    }

    // MARK: - Sealed Sending Style

    void drawSealedSending(Canvas& ctx, const Affine& viewCTM) {
        if (!(sealedCardRect_.width > 0)) return;
        const Path path = bottomTailCardPath(sealedCardRect_, true);

        ctx.saveGState();
        fillPathWithShadow(ctx, path, sealedFill(), ShadowSpec{Size{0, 2.5f}, 6, shadowColor()}, viewCTM);
        ctx.restoreGState();

        ctx.saveGState();
        ctx.setStrokeColor(envelopeBorder());
        ctx.setLineWidth(1);
        ctx.addPath(path);
        ctx.strokePath();
        ctx.restoreGState();

        drawMiniSealedEnvelope(ctx, sealedIconRect_);

        if (headerAttr_) {
            ctx.drawText(*headerAttr_, headerFont(), headerColor(), Pt{headerRect_.minX(), headerRect_.minY()});
        }
        drawTextLayout(ctx, textLayout_, bodyFont(), bodyColor(), textRect_);
    }

    // MARK: - Controls & Motifs

    void drawReplyButton(Canvas& ctx, const Rect& rect) {
        const bool hovered = hoveredButton_ == HoveredButton::reply;
        const Path pill = Path::roundedRectIn(rect, rect.height / 2, rect.height / 2);
        ctx.saveGState();
        ctx.addPath(pill);
        ctx.setFillColor(Color{224.0f / 255, 82.0f / 255, 90.0f / 255, hovered ? 0.26f : 0.14f});
        ctx.fillPath();
        ctx.addPath(pill);
        ctx.setStrokeColor(Color{224.0f / 255, 82.0f / 255, 90.0f / 255, hovered ? 0.80f : 0.48f});
        ctx.setLineWidth(0.9f);
        ctx.strokePath();
        ctx.restoreGState();

        const Size ls = ctx.measureText(content_.replyTitle, replyLabelFont());
        ctx.drawText(content_.replyTitle, replyLabelFont(), replyLabelColor(),
                     Pt{rect.midX() - ls.width / 2, rect.midY() - ls.height / 2});
    }

    /// 信纸上的图：圆角、细边，悬停时边框加深提示能点
    void drawLetterImage(Canvas& ctx, const CanvasImage& image, const Rect& rect) {
        const Path clip = Path::roundedRectIn(rect, 5, 5);
        ctx.saveGState();
        ctx.addPath(clip);
        ctx.clip();
        // 视图是翻转坐标：NSImage 按 respectFlipped 画才不会上下颠倒（drawImage 约定 y 向下、图的第一行在上）
        if (drawImage) drawImage(ctx, image, rect);
        ctx.restoreGState();
        ctx.saveGState();
        ctx.addPath(clip);
        ctx.setStrokeColor(hoveredButton_ == HoveredButton::image ? envelopeBorder() : paperBorder());
        ctx.setLineWidth(hoveredButton_ == HoveredButton::image ? 1.5f : 1);
        ctx.strokePath();
        ctx.restoreGState();
    }

    void drawDismissButton(Canvas& ctx, const Rect& rect) {
        const bool hovered = hoveredButton_ == HoveredButton::dismiss;
        const Path circle = Path::ellipseIn(rect);
        ctx.saveGState();
        ctx.addPath(circle);
        if (usesPaper_) {
            ctx.setFillColor(Color{0.92f,0.67f,0.38f,hovered ? 0.46f : 0.22f});
            ctx.fillPath();
            ctx.addPath(circle);
            ctx.setStrokeColor(Color{0.75f,0.49f,0.28f,0.45f});
            ctx.setLineWidth(0.45f);
            ctx.strokePath();
            ctx.setStrokeColor(Color{0.55f,0.34f,0.20f,1});
            ctx.setLineWidth(1.8f);
        } else {
            ctx.setFillColor(Color{46.0f / 255, 38.0f / 255, 32.0f / 255, hovered ? 0.18f : 0.08f});
            ctx.fillPath();
            ctx.setStrokeColor(hovered ? Color{46.0f / 255, 38.0f / 255, 32.0f / 255, 1}
                                       : Color{110.0f / 255, 94.0f / 255, 79.0f / 255, 0.9f});
            ctx.setLineWidth(1.3f);
        }
        ctx.setLineCap(LineCap::Round);
        const float inset = 4.8f;
        ctx.move(Pt{rect.minX() + inset, rect.minY() + inset});
        ctx.addLine(Pt{rect.maxX() - inset, rect.maxY() - inset});
        ctx.move(Pt{rect.maxX() - inset, rect.minY() + inset});
        ctx.addLine(Pt{rect.minX() + inset, rect.maxY() - inset});
        ctx.strokePath();
        ctx.restoreGState();
    }

    void drawMiniSealedEnvelope(Canvas& ctx, const Rect& rect) {
        const Path body = Path::roundedRectIn(rect, 2, 2);
        ctx.saveGState();
        ctx.setFillColor(paperFill());
        ctx.addPath(body);
        ctx.fillPath();
        ctx.setStrokeColor(envelopeBorder());
        ctx.setLineWidth(1);
        ctx.addPath(body);
        ctx.strokePath();

        ctx.setStrokeColor(creaseColor());
        ctx.setLineWidth(0.9f);
        ctx.move(Pt{rect.minX() + 1.2f, rect.minY() + 1.2f});
        ctx.addLine(Pt{rect.midX(), rect.midY() + 1.5f});
        ctx.addLine(Pt{rect.maxX() - 1.2f, rect.minY() + 1.2f});
        ctx.strokePath();
        ctx.restoreGState();

        drawHeartSeal(ctx, Pt{rect.midX(), rect.midY() + 1}, 0.72f);
    }

    void drawHeartSeal(Canvas& ctx, Pt center, float scale) {
        constexpr float pi = 3.14159265358979f;
        ctx.saveGState();
        ctx.translateBy(center.x, center.y);
        ctx.scaleBy(scale, scale);
        Path heart;
        heart.move(Pt{0, 3.4f});
        heart.addCurve(Pt{-3.8f, -1.1f}, Pt{-2.4f, 2.1f}, Pt{-4.4f, 0.7f});
        heart.addArc(Pt{-1.9f, -1.7f}, 1.9f, pi, 0, false);
        heart.addArc(Pt{1.9f, -1.7f}, 1.9f, pi, 0, false);
        heart.addCurve(Pt{0, 3.4f}, Pt{4.4f, 0.7f}, Pt{2.4f, 2.1f});
        ctx.setFillColor(waxHeartColor());
        ctx.addPath(heart);
        ctx.fillPath();
        ctx.restoreGState();
    }

    // MARK: - Paths & Easing

    Path flapPath(float leftX, float rightX, float hingeY, float tipY) const {
        Path p;
        p.move(Pt{leftX, hingeY});
        p.addLine(Pt{(leftX + rightX) / 2, tipY});
        p.addLine(Pt{rightX, hingeY});
        p.closeSubpath();
        return p;
    }

    Path bottomTailCardPath(const Rect& rect, bool topRounded) const {
        const float r = cornerRadius;
        const float x0 = rect.minX();
        const float x1 = rect.maxX();
        const float y0 = rect.minY();
        const float y1 = rect.maxY();
        const float tx = std::min(std::max(tailX_, x0 + r + tailHalfWidth + 2), x1 - r - tailHalfWidth - 2);
        const float tipY = y1 + tailHeight;

        Path p;
        if (topRounded) {
            p.move(Pt{x0 + r, y0});
            p.addLine(Pt{x1 - r, y0});
            p.addArc(Pt{x1, y0}, Pt{x1, y0 + r}, r);
        } else {
            p.move(Pt{x0, y0});
            p.addLine(Pt{x1, y0});
        }
        p.addLine(Pt{x1, y1 - r});
        p.addArc(Pt{x1, y1}, Pt{x1 - r, y1}, r);
        p.addLine(Pt{tx + tailHalfWidth, y1});
        p.addLine(Pt{tx, tipY});
        p.addLine(Pt{tx - tailHalfWidth, y1});
        p.addLine(Pt{x0 + r, y1});
        p.addArc(Pt{x0, y1}, Pt{x0, y1 - r}, r);
        if (topRounded) {
            p.addLine(Pt{x0, y0 + r});
            p.addArc(Pt{x0, y0}, Pt{x0 + r, y0}, r);
        } else {
            p.addLine(Pt{x0, y0});
        }
        p.closeSubpath();
        return p;
    }

    static float easeOutCubic(float t) {
        const float u = 1 - std::min(std::max(t, 0.0f), 1.0f);
        return 1 - u * u * u;
    }

    bool isHovered_ = false;
    HoveredButton hoveredButton_ = HoveredButton::none;

    VisitBubbleContent content_;
    float openProgress_ = 1;
    std::optional<std::string> headerAttr_;
    TextLayout textLayout_;
    Rect bounds_;
    Rect headerRect_;
    std::optional<float> dividerY_;
    Rect textRect_;
    Rect paperRect_;
    Rect pocketRect_;
    Rect sealedCardRect_;
    Rect sealedIconRect_;
    std::optional<Rect> replyRect_;
    std::optional<Rect> dismissRect_;
    std::optional<Rect> imageRect_;
    float tailX_ = 60;
};

// MARK: - Bubble Window（摆放）

/// VisitBubbleWindow.place(aboveHead:in:alpha:) 算出来的东西
struct VisitBubblePlacement {
    /// false：太透明或还没排版，窗口该收起（orderOut）
    bool visible = false;
    /// 窗口左下角（Mac 屏幕坐标，y 朝上；Windows 外壳自己换成 y 向下）
    Pt origin;
    /// 交给 VisitBubbleView::updateTailX
    float tailX = 0;
};

/// 把气泡尾巴尖摆在 screenPoint（猫头 / 名字牌上方），不超出所在屏幕可见区域。
/// currentSize 是 configure 返回的大小。窗口挪位置、改透明度、显隐的去重（lastOrigin / lastAlpha）留给外壳
inline VisitBubblePlacement placeVisitBubble(Pt screenPoint, const Rect& screenBounds, float alpha, Size currentSize) {
    VisitBubblePlacement placement;
    if (!(alpha > 0.01f && currentSize.width > 0 && currentSize.height > 0)) return placement;
    const float margin = VisitBubbleView::shadowMargin;
    const float minX = screenBounds.minX() + 8;
    const float maxX = std::max(minX, screenBounds.maxX() - currentSize.width - 8);
    const float minY = screenBounds.minY() + 8;
    const float maxY = std::max(minY, screenBounds.maxY() - currentSize.height - 8);

    const float rawX = screenPoint.x - currentSize.width / 2;
    const float rawY = screenPoint.y - margin;
    placement.origin = Pt{std::round(std::min(std::max(rawX, minX), maxX)),
                          std::round(std::min(std::max(rawY, minY), maxY))};
    placement.tailX = std::min(std::max(screenPoint.x - placement.origin.x, 22.0f), currentSize.width - 22);
    placement.visible = true;
    return placement;
}

}  // namespace coolcat
