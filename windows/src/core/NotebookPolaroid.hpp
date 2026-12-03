#pragma once
// 小本本里的章和拍立得：Sources/NotebookPolaroid.swift 逐函数翻译（extension NotebookArt + enum ScenePaint）。
// 本文件只由 NotebookArt.hpp 在 struct NotebookArt 定义之后 include（在 NotebookDoodles.hpp 后面，要用 Ink / Polaroid）。
#include <algorithm>
#include <optional>
#include <string>
#include <vector>
#include "Canvas.hpp"
#include "CatRenderer.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"
#include "Platform.hpp"
#include "VisitNotebook.hpp"

namespace coolcat {

/// 照片的底色：上面是墙、下面是地板
struct ScenePaint {
    static void fillPhoto(Canvas& ctx, Rect rect) {
        ctx.setFillColor(CatRenderer::rgb(0xDCEBF5));
        ctx.fill(rect);
        ctx.setFillColor(CatRenderer::rgb(0xE9D7BC));
        ctx.fill(Rect{rect.minX(), rect.maxY() - 14, rect.width, 14});
    }
};

// MARK: - Stamps & Photos

/// 一个斜着盖的圆章
inline void NotebookArt::drawStamp(Canvas& ctx, const std::string& text, Pt center, const Color& color, float angle) {
    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(angle);
    ctx.setStrokeColor(color.withAlpha(0.8f));
    ctx.setLineWidth(2);
    ctx.strokeEllipse(Rect{-22, -22, 44, 44});
    ctx.setLineWidth(0.8f);
    ctx.strokeEllipse(Rect{-18, -18, 36, 36});
    const NotebookPen pen{ctx};
    // 四个字的章（手下败将）排成两行
    const std::vector<std::string> rows = utf8Count(text) > 2
                                              ? std::vector<std::string>{utf8Prefix(text, 2), text.substr(utf8Prefix(text, 2).size())}
                                              : std::vector<std::string>{text};
    const Font font = hand(rows.size() > 1 ? 11 : 13, true);
    const float lineHeight = pen.measure(text, font).height - 1;
    for (size_t index = 0; index < rows.size(); ++index) {
        const Size size = pen.measure(rows[index], font);
        const float top =
            -lineHeight * static_cast<float>(rows.size()) / 2 + static_cast<float>(index) * lineHeight;
        pen.write(rows[index], Pt{-size.width / 2, top}, font, color.withAlpha(0.85f));
    }
    ctx.restoreGState();
}

/// 圆框里的猫头像（只露上半身）；不知道长什么样就画个问号
inline void NotebookArt::drawPortrait(Canvas& ctx, const std::optional<CatProfile>& look, Pt center) {
    const Rect frame{center.x - 22, center.y - 22, 44, 44};
    ctx.saveGState();
    ctx.setFillColor(CatRenderer::rgb(0xF3E6D3));
    ctx.fillEllipse(frame);
    if (look) {
        ctx.addEllipse(frame);
        ctx.clip();
        CatRenderer::WalkerPose pose;
        pose.pose = RoamPose::sit;
        pose.phase = 0;
        pose.facing = 1;
        pose.air = 0;
        pose.time = 0.4f;
        pose.blink = false;
        drawCat(ctx, pose, look, Pt{center.x - 4, center.y + 40}, 0.42f);
    } else {
        const NotebookPen pen{ctx};
        const Font font = hand(22, true);
        const Size size = pen.measure("?", font);
        pen.write("?", Pt{center.x - size.width / 2, center.y - size.height / 2}, font, Ink::faint);
    }
    ctx.restoreGState();
    ctx.saveGState();
    ctx.setStrokeColor(CatRenderer::rgb(0xD9C4A8));
    ctx.setLineWidth(1.5f);
    ctx.strokeEllipse(frame);
    ctx.restoreGState();
}

/// 一张歪歪贴着的拍立得：客人的照片、名字、在我家遭遇了什么，可能还盖个章
inline void NotebookArt::drawPolaroid(const VisitGuestEntry& guest, Pt origin, float tilt, const NotebookPen& pen) {
    Canvas& ctx = pen.ctx;
    const Rect card{0, 0, Polaroid::width, Polaroid::height};
    ctx.saveGState();
    ctx.translateBy(origin.x + card.midX(), origin.y + card.midY());
    ctx.rotate(tilt);
    ctx.translateBy(-card.midX(), -card.midY());
    ctx.saveGState();
    // setShadow(offset: (0, 2), blur: 5, color: 黑 0.22) + fill(card)
    fillWithShadow(ctx, card, 0, Color::white(1), Size{0, 2}, 5, Color::white(0, 0.22f));
    ctx.restoreGState();
    const Rect photo{7, 7, Polaroid::width - 14, Polaroid::photoHeight};
    ctx.saveGState();
    ctx.clipTo(photo);
    ScenePaint::fillPhoto(ctx, photo);
    CatRenderer::WalkerPose pose;
    pose.pose = RoamPose::sit;
    pose.phase = 0;
    pose.facing = 1;
    pose.air = 0;
    pose.time = 0.4f;
    pose.blink = false;
    drawCat(ctx, pose, guest.profile, Pt{photo.midX() - 2, photo.maxY() - 3}, 0.4f);
    ctx.restoreGState();
    const Font nameFont = hand(14, true);
    const Size nameSize = pen.measure(guest.name(), nameFont);
    pen.write(guest.name(), Pt{std::max(4.0f, card.midX() - nameSize.width / 2), photo.maxY() + 4}, nameFont,
              Ink::main, card.width - 8);
    const std::vector<std::string> notes = guest.notes();
    std::string noteText;
    for (size_t index = 0; index < std::min(notes.size(), static_cast<size_t>(3)); ++index) {
        if (index > 0) noteText += "\n";
        noteText += notes[index];
    }
    pen.write(noteText, Pt{8, photo.maxY() + 22}, hand(9.5f), Ink::soft, card.width - 12);
    if (const std::optional<std::string> stamp = guest.stamp()) {
        drawStamp(ctx, *stamp, Pt{photo.maxX() - 14, photo.minY() + 16}, *stamp == "饭友" ? Ink::green : Ink::red,
                  -0.3f);
    }
    ctx.restoreGState();
    // 一小截胶带把照片粘在本子上
    drawTape(ctx, Pt{origin.x + card.midX(), origin.y + 1}, tilt * 3, 44);
}

/// 一张还空着的相框：虚线、问号、「等你来玩」
inline void NotebookArt::drawEmptyPolaroid(Pt origin, float tilt, const NotebookPen& pen) {
    Canvas& ctx = pen.ctx;
    const Rect card{0, 0, Polaroid::width, Polaroid::height - 22};
    ctx.saveGState();
    ctx.translateBy(origin.x + card.midX(), origin.y + card.midY());
    ctx.rotate(tilt);
    ctx.translateBy(-card.midX(), -card.midY());
    ctx.setStrokeColor(Ink::faint);
    ctx.setLineWidth(1.4f);
    // setLineDash(phase: 0, lengths: [5, 4])
    strokeDashed(ctx, cgRoundedRect(card, 4), 0, {5, 4});
    const Font font = hand(28, true);
    const Size size = pen.measure("?", font);
    pen.write("?", Pt{card.midX() - size.width / 2, 22}, font, Ink::faint);
    const std::string caption = "等你来玩";
    const Size captionSize = pen.measure(caption, hand(12));
    pen.write(caption, Pt{card.midX() - captionSize.width / 2, card.maxY() - 26}, hand(12), Ink::faint);
    ctx.restoreGState();
}

}  // namespace coolcat
