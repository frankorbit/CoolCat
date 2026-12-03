#pragma once
// Sources/VisitNoteOverlay.swift 里和窗口无关的部分：同事的猫带话来了，整块屏幕铺开一张大信纸
// （VisitNoteView 的排版、画、点到了哪、读屏用的整段话和两个按钮）。
// 窗口本身留给平台外壳：铺满整块屏幕（连任务栏一起）、不抢焦点、0.3 秒淡入 / 0.25 秒淡出、
// 一开始收就让点击穿透、出现时让读屏念 accessibilitySummary()、把 accessibilityButtons() 挂成能按的按钮。
#include <functional>
#include <optional>
#include <string>
#include <vector>
#include "CanvasImage.hpp"
#include "VisitArtSupport.hpp"

namespace coolcat {

// MARK: - Note View

/// 压暗的背景 + 正中一张米白信纸：谁的信、那句话（大字）、附的图、两个按钮
class VisitNoteView {
public:
    std::string sender;
    std::string text;
    bool canReply = true;
    std::optional<CanvasImage> image;
    std::function<void()> onAcknowledge;
    std::function<void()> onReply;
    std::function<void()> onImageClick;
    /// 视图大小（铺满的那块屏幕，点）
    Rect bounds;
    /// 平台画位图（信纸上附的图）
    DrawCanvasImage drawImage;

    /// 画出来的按钮（给读屏用：标签 + 视图坐标里的位置 + 按下去做什么）
    struct ButtonElement {
        std::string label;
        Rect frame;
        std::function<void()> press;
    };

    const Rect& replyRect() const { return replyRect_; }
    const Rect& okRect() const { return okRect_; }
    const Rect& imageRect() const { return imageRect_; }

    /// VoiceOver 念的整段话
    std::string accessibilitySummary() const {
        return "「" + sender + "」给你带话：" + text + (image ? "，还附了一张图" : "");
    }

    /// 「回话」「知道了」在读屏里是两个能按的按钮（画出来的，不是真按钮）。draw 之后才有位置
    std::vector<ButtonElement> accessibilityButtons() {
        std::vector<ButtonElement> buttons;
        if (canReply && !isEmpty(replyRect_)) {
            buttons.push_back({"回话", replyRect_, [this] {
                                   if (onReply) onReply();
                               }});
        }
        if (!isEmpty(okRect_)) {
            buttons.push_back({"知道了", okRect_, [this] {
                                   if (onAcknowledge) onAcknowledge();
                               }});
        }
        return buttons;
    }

    /// 外壳转发鼠标按下（视图坐标、y 向下）
    void mouseDown(Pt point) {
        if (canReply && cgRectContains(replyRect_, point)) {
            if (onReply) onReply();
        } else if (onImageClick && cgRectContains(imageRect_, point)) {
            onImageClick();
        } else {
            if (onAcknowledge) onAcknowledge();
        }
    }

    void draw(Canvas& ctx) {
        const Affine viewCTM = ctx.ctm();
        ctx.setFillColor(Color::white(0, 0.42f));
        ctx.fill(bounds);
        const Layout layout = layoutIn(ctx, bounds, text, image);
        drawCard(ctx, layout, viewCTM);
    }

private:
    // MARK: Layout

    struct Layout {
        Rect card;
        Font headerFont;
        Font bodyFont;
        TextLayout body;
        float bodyHeight = 0;
        /// 图的大小（没附图是 nullopt）
        std::optional<Size> imageSize;
    };

    /// 图和上面那句话之间的空
    static constexpr float imageGap = 24;

    /// CGRect.isEmpty：宽或高为 0
    static bool isEmpty(const Rect& r) { return r.width == 0 || r.height == 0; }

    /// 信纸宽度随屏幕走，字号按字数挑：一句话最多 40 个字，短的写得更大
    static Layout layoutIn(Canvas& ctx, const Rect& bounds, const std::string& text,
                           const std::optional<CanvasImage>& image) {
        const float width = std::min(960.0f, bounds.width * 0.72f);
        const int count = std::max(1, graphemeCount(text));
        const float bodySize = count <= 8 ? 76.0f : (count <= 16 ? 60.0f : (count <= 26 ? 48.0f : 38.0f));
        const Font bodyFont{bodySize, 0.4f};
        const Font headerFont{24, 0.3f};
        const TextLayout body = layoutText(ctx, text, bodyFont, width - 120);
        const float bodyHeight = body.size().height;
        // 图最多占屏幕高度的四成，宽度不超过正文
        std::optional<Size> imageSize;
        if (image) {
            imageSize = fittedLetterImageSize(Size{static_cast<float>(image->width), static_cast<float>(image->height)},
                                              Size{width - 120, std::min(440.0f, bounds.height * 0.4f)});
        }
        const float imageBlock = imageSize ? imageSize->height + imageGap : 0;
        const float height = 64 + 34 + 28 + std::ceil(bodyHeight) + imageBlock + 40 + 44 + 52;
        const Rect card{bounds.midX() - width / 2, bounds.midY() - height / 2 - bounds.height * 0.06f, width, height};
        return Layout{card, headerFont, bodyFont, body, std::ceil(bodyHeight), imageSize};
    }

    static Color bodyColor() { return {0.23f, 0.16f, 0.10f, 1}; }

    void drawCard(Canvas& ctx, const Layout& layout, const Affine& viewCTM) {
        const Rect card = layout.card;
        const Path paper = Path::roundedRectIn(card, 28, 28);
        ctx.saveGState();
        const Color shadow = Color::white(0, 0.35f);
        fillPathWithShadow(ctx, paper, Color{1.0f, 0.97f, 0.90f, 1}, ShadowSpec{Size{0, 10}, 40, shadow}, viewCTM);
        ctx.restoreGState();
        // 信纸顶上一颗红心火漆，和叼着的信封一样
        drawCentered(ctx, "❤️", Font{34, 0}, card.minY() + 20);
        const std::string header = "✉️ 「" + sender + "」给你带话来啦";
        drawCentered(ctx, header, layout.headerFont, card.minY() + 64, Color{0.48f, 0.38f, 0.29f, 1});
        const Rect bodyRect{card.minX() + 60, card.minY() + 64 + 34 + 28, card.width - 120, layout.bodyHeight};
        drawTextLayout(ctx, layout.body, layout.bodyFont, bodyColor(), bodyRect, TextAlignment::center);
        if (image && layout.imageSize) {
            const Size size = *layout.imageSize;
            imageRect_ = Rect{card.midX() - size.width / 2, bodyRect.maxY() + imageGap, size.width, size.height};
            drawImageIn(ctx, *image, imageRect_);
        } else {
            imageRect_ = Rect{};
        }
        drawButtons(ctx, card);
        drawCentered(ctx, "点任意处或者继续打字，就算看到啦", Font{13, 0}, card.maxY() + 18, Color::white(1, 0.85f));
    }

    void drawImageIn(Canvas& ctx, const CanvasImage& img, const Rect& rect) {
        const Path clip = Path::roundedRectIn(rect, 12, 12);
        ctx.saveGState();
        ctx.addPath(clip);
        ctx.clip();
        // 翻转坐标里画 NSImage 要 respectFlipped，不然上下颠倒（drawImage 约定 y 向下、图的第一行在上）
        if (drawImage) drawImage(ctx, img, rect);
        ctx.restoreGState();
        ctx.addPath(clip);
        ctx.setStrokeColor(Color{0.84f, 0.77f, 0.64f, 1});
        ctx.setLineWidth(1.5f);
        ctx.strokePath();
    }

    void drawButtons(Canvas& ctx, const Rect& card) {
        const float height = 44;
        const float width = 150;
        const float gap = 18;
        const float top = card.maxY() - 40 - height;
        const float total = canReply ? width * 2 + gap : width;
        const float startX = card.midX() - total / 2;
        replyRect_ = canReply ? Rect{startX, top, width, height} : Rect{};
        okRect_ = Rect{startX + (canReply ? width + gap : 0), top, width, height};
        if (canReply) {
            drawPill(ctx, replyRect_, "💬 回话", false);
        }
        drawPill(ctx, okRect_, "知道了", true);
    }

    void drawPill(Canvas& ctx, const Rect& rect, const std::string& title, bool filled) {
        const Color accent{0.86f, 0.36f, 0.30f, 1};
        const float radius = rect.height / 2;
        const Path pill = Path::roundedRectIn(rect, radius, radius);
        ctx.addPath(pill);
        ctx.setFillColor(filled ? accent : Color::white(1));
        ctx.fillPath();
        if (!filled) {
            ctx.addPath(pill);
            ctx.setStrokeColor(accent);
            ctx.setLineWidth(1.5f);
            ctx.strokePath();
        }
        const Font font{16, 0.3f};
        const Color color = filled ? Color::white(1) : accent;
        const Size size = ctx.measureText(title, font);
        ctx.drawText(title, font, color, Pt{rect.midX() - size.width / 2, rect.midY() - size.height / 2});
    }

    void drawCentered(Canvas& ctx, const std::string& string, const Font& font, float top,
                      const Color& color = Color::white(0)) {
        const Size size = ctx.measureText(string, font);
        ctx.drawText(string, font, color, Pt{bounds.midX() - size.width / 2, top});
    }

    Rect replyRect_;
    Rect okRect_;
    Rect imageRect_;
};

}  // namespace coolcat
