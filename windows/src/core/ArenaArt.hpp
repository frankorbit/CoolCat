#pragma once

// 对应 Sources/ArenaArt.swift：八角笼的画法（y 朝下）。笼子分前后两层画（猫夹在中间），血条、回合牌、结果牌画在最上面。
// 尺寸都按 unit（和桌面上的侧身小猫同一个比例）算，整块画布 600×420 个 unit

#include <algorithm>
#include <array>
#include <cmath>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "Canvas.hpp"
#include "FightFlourish.hpp"
#include "Geometry.hpp"
#include "Path.hpp"

namespace coolcat {

struct ArenaArt {
    static constexpr Size canvas{600, 420};

    /// 笼子摆在哪：地面中心、地面半宽 / 半深、笼壁高
    struct Layout {
        float unit = 1;
        Pt center;

        Layout(float unitValue, Size size) : unit(unitValue), center{size.width / 2, size.height - 72 * unitValue} {}

        float halfWidth() const { return 250 * unit; }
        float halfDepth() const { return 50 * unit; }
        float fenceHeight() const { return 150 * unit; }

        /// 八个角（地面上），从右边开始顺时针
        std::array<Pt, 8> corners() const {
            std::array<Pt, 8> out{};
            for (int index = 0; index < 8; ++index) {
                const float angle = (static_cast<float>(index) + 0.5f) / 8 * 2 * kPi;
                out[static_cast<size_t>(index)] = Pt{center.x + std::cos(angle) * halfWidth() * 1.04f,
                                                     center.y + std::sin(angle) * halfDepth() * 1.04f};
            }
            return out;
        }

        /// 剧本里的 x、lift 换成画布上的脚底位置
        Pt feet(float x, float lift) const { return Pt{center.x + x * halfWidth(), center.y - lift * halfWidth()}; }
    };

    /// 血条上显示的一只猫
    struct Plate {
        std::string name;
        int power = 0;
        double health = 100;
        /// 掉血时白色残影拖在后面
        double trailing = 100;
        bool red = false;
        int rage = 0;
    };

    static inline const Color mat{0.17f, 0.19f, 0.24f, 1};
    static inline const Color matRing{0.27f, 0.30f, 0.37f, 1};
    static inline const Color steel{0.13f, 0.14f, 0.17f, 1};
    static inline const Color mesh = Color::white(0.85f, 0.28f);
    static inline const Color red{0.86f, 0.18f, 0.22f, 1};
    static inline const Color blue{0.20f, 0.45f, 0.92f, 1};

    // MARK: Cage

    /// 后半圈：聚光灯、地垫、后面几面笼壁
    static void drawBack(Canvas& ctx, const Layout& layout) {
        const auto corners = layout.corners();
        drawSpotlights(ctx, layout);
        // 地垫（Canvas 没有阴影：往下错开一点垫一层半透明黑当影子）
        auto floorPath = [&](float dy) {
            ctx.beginPath();
            ctx.move(Pt{corners[0].x, corners[0].y + dy});
            for (size_t i = 1; i < corners.size(); ++i) ctx.addLine(Pt{corners[i].x, corners[i].y + dy});
            ctx.closePath();
        };
        floorPath(6 * layout.unit);
        ctx.setFillColor(Color::white(0, 0.22f));
        ctx.fillPath();
        floorPath(0);
        ctx.setFillColor(mat);
        ctx.fillPath();
        const Rect ring{layout.center.x - layout.halfWidth() * 0.45f, layout.center.y - layout.halfDepth() * 0.45f,
                        layout.halfWidth() * 0.9f, layout.halfDepth() * 0.9f};
        ctx.setStrokeColor(matRing);
        ctx.setLineWidth(3 * layout.unit);
        ctx.strokeEllipse(ring);
        FightFlourish::drawOutlined(ctx, "COOLCAT", layout.center, 20 * layout.unit, matRing, mat, 0);
        // 后面的笼壁（中点在地面中线后面或正好在中线上的那几面，左右两侧也算后面）
        for (size_t index = 0; index < 8; ++index) {
            if (!isFront(index, corners, layout)) drawPanel(ctx, corners[index], corners[(index + 1) % 8], layout, 0.7f);
        }
        for (const Pt& corner : corners) {
            if (corner.y < layout.center.y) drawPost(ctx, corner, layout, std::nullopt);
        }
    }

    /// 前半圈：前面几面笼壁和柱子（挡在猫前面，网眼是半透明的）
    static void drawFront(Canvas& ctx, const Layout& layout) {
        const auto corners = layout.corners();
        for (size_t index = 0; index < 8; ++index) {
            if (isFront(index, corners, layout)) drawPanel(ctx, corners[index], corners[(index + 1) % 8], layout, 1);
        }
        for (size_t index = 0; index < 8; ++index) {
            if (!(corners[index].y >= layout.center.y)) continue;
            // 左右两根角柱包红、蓝护垫（发起方红角，被挑战方蓝角）
            std::optional<Color> pad;
            if (index == 3) pad = red;
            if (index == 0) pad = blue;
            drawPost(ctx, corners[index], layout, pad);
        }
        // 笼顶一圈横杆
        ctx.beginPath();
        ctx.move(Pt{corners[0].x, corners[0].y - layout.fenceHeight()});
        for (size_t i = 1; i < corners.size(); ++i) ctx.addLine(Pt{corners[i].x, corners[i].y - layout.fenceHeight()});
        ctx.closePath();
        ctx.setStrokeColor(steel);
        ctx.setLineWidth(4 * layout.unit);
        ctx.strokePath();
    }

    // MARK: HUD

    /// 顶上两块血条：左边是你家猫，右边是对手
    static void drawPlates(Canvas& ctx, const std::pair<Plate, Plate>& plates, const Layout& layout, float alpha) {
        if (!(alpha > 0)) return;
        ctx.saveGState();
        ctx.setAlpha(alpha);
        const float unit = layout.unit;
        const float width = 230 * unit, top = 14 * unit;
        const std::array<const Plate*, 2> both = {&plates.first, &plates.second};
        for (size_t index = 0; index < 2; ++index) {
            const Plate& plate = *both[index];
            const float left = index == 0 ? 18 * unit : layout.center.x * 2 - 18 * unit - width;
            const Rect card{left, top, width, 46 * unit};
            fillRounded(ctx, card, 10 * unit, Color::white(0.08f, 0.82f));
            ctx.setFillColor(plate.red ? red : blue);
            ctx.fill(Rect{index == 0 ? card.minX() : card.maxX() - 5 * unit, card.minY() + 8 * unit, 5 * unit,
                          card.height - 16 * unit});
            const std::string title = plate.name + "  ⚔️ " + std::to_string(plate.power);
            const Font font{13 * unit, 0.56f};
            const Size box = ctx.measureText(title, font);
            const float textX = index == 0 ? card.minX() + 14 * unit : card.maxX() - 14 * unit - box.width;
            ctx.drawText(title, font, Color::white(1), Pt{textX, card.minY() + 5 * unit});
            const Rect bar{card.minX() + 12 * unit, card.minY() + 28 * unit, width - 24 * unit, 10 * unit};
            ctx.setFillColor(Color::white(1, 0.15f));
            ctx.fill(bar);
            // 掉血从靠中间那头往外掉（左边条从右往左缩，右边条从左往右缩）
            auto segment = [&](double fraction) {
                const float length = bar.width * static_cast<float>(std::max(0.0, std::min(1.0, fraction / 100)));
                return Rect{index == 0 ? bar.minX() : bar.maxX() - length, bar.minY(), length, bar.height};
            };
            ctx.setFillColor(Color::white(1, 0.85f));
            ctx.fill(segment(plate.trailing));
            ctx.setFillColor(healthColor(plate.health));
            ctx.fill(segment(plate.health));
            if (plate.rage>0) {
                const auto strip = segment(plate.rage);
                ctx.setFillColor(Color{1,0.77f,0.25f,1});
                ctx.fill(Rect{strip.minX(),bar.maxY()+2*unit,strip.width,3*unit});
            }
        }
        ctx.restoreGState();
    }

    /// 「第 1 回合」：从左边飞进来，停一下，往右飞走
    static void drawRoundBanner(Canvas& ctx, const std::string& text, double age, const Layout& layout) {
        const double life = 0.9;
        if (!(age >= 0) || !(age < life)) return;
        const float slideIn = static_cast<float>(std::min(1.0, age / 0.15));
        const float slideOut = static_cast<float>(std::max(0.0, (age - 0.65) / 0.25));
        const float x = layout.center.x - (1 - slideIn) * 260 * layout.unit + slideOut * 260 * layout.unit;
        const Pt point{x, layout.center.y - 205 * layout.unit};
        ctx.saveGState();
        ctx.setAlpha(1 - slideOut);
        ctx.setFillColor(Color::white(0, 0.45f));
        ctx.fill(Rect{layout.center.x - 300 * layout.unit, point.y - 22 * layout.unit, 600 * layout.unit,
                      44 * layout.unit});
        FightFlourish::drawOutlined(ctx, text, point, 30 * layout.unit, Color::white(1), red, 0);
        ctx.restoreGState();
    }

    /// 准备时间：血条下面一块倒数牌（大数字 + 一行说明），最后 3 秒数字变红
    static void drawPrep(Canvas& ctx, double seconds, const std::string& caption, const Layout& layout) {
        const float unit = layout.unit;
        const int count = std::max(1, static_cast<int>(std::ceil(seconds)));
        // 每跳一个数字放大一下再缩回去
        const float beat = static_cast<float>(seconds - std::floor(seconds));
        const float pop = 1 + 0.25f * std::max(0.0f, beat - 0.75f) / 0.25f;
        const Rect card{layout.center.x - 110 * unit, 70 * unit, 220 * unit, 64 * unit};
        ctx.saveGState();
        fillRounded(ctx, card, 12 * unit, Color::white(0.06f, 0.78f));
        const Color fill = count <= 3 ? red : Color{1, 0.84f, 0.22f, 1};
        FightFlourish::drawOutlined(ctx, std::to_string(count), Pt{card.midX(), card.minY() + 24 * unit},
                                    30 * unit * pop, fill, Color::white(0), 0);
        const Font font{12 * unit, 0.3f};
        const std::string text = "⏱ " + caption;
        const Size box = ctx.measureText(text, font);
        ctx.drawText(text, font, Color::white(0.92f), Pt{card.midX() - box.width / 2, card.minY() + 43 * unit});
        ctx.restoreGState();
    }

    /// 结果牌：标题（「你赢了！」「「阿橘」赢了！」）和两边战斗力的涨跌（围观时多一行押注输赢）
    static void drawResult(Canvas& ctx, const std::string& title, bool won, const std::vector<std::string>& lines,
                           double age, const Layout& layout) {
        if (!(age >= 0)) return;
        const float unit = layout.unit;
        const float drop = FightFlourish::easeOut(static_cast<float>(age / 0.35));
        const Rect card{layout.center.x - 160 * unit, 70 * unit - (1 - drop) * 90 * unit, 320 * unit,
                        (62 + static_cast<float>(lines.size()) * 20) * unit};
        ctx.saveGState();
        ctx.setAlpha(drop);
        fillRounded(ctx, card, 14 * unit, Color::white(0.06f, 0.88f));
        Path border;
        border.roundedRect(card, 14 * unit, 14 * unit);
        ctx.beginPath();
        ctx.addPath(border);
        ctx.setStrokeColor(won ? Color{1, 0.8f, 0.2f, 1} : red);
        ctx.setLineWidth(2.5f * unit);
        ctx.strokePath();
        FightFlourish::drawOutlined(ctx, title, Pt{card.midX(), card.minY() + 28 * unit},
                                    26 * unit, won ? Color{1, 0.84f, 0.22f, 1} : Color::white(0.9f),
                                    Color::white(0), 0);
        const Font font{13 * unit, 0.3f};
        for (size_t index = 0; index < lines.size(); ++index) {
            const Size box = ctx.measureText(lines[index], font);
            ctx.drawText(lines[index], font, Color::white(1),
                         Pt{card.midX() - box.width / 2, card.minY() + (52 + static_cast<float>(index) * 20) * unit});
        }
        ctx.restoreGState();
    }

private:
    /// 第 index 面笼壁（index 和下一个角之间）在不在前面
    static bool isFront(size_t index, const std::array<Pt, 8>& corners, const Layout& layout) {
        return (corners[index].y + corners[(index + 1) % 8].y) / 2 > layout.center.y + 1;
    }

    /// 一面笼壁：上下两道横杆，中间斜着交叉的铁丝网
    static void drawPanel(Canvas& ctx, Pt start, Pt end, const Layout& layout, float alpha) {
        const float height = layout.fenceHeight();
        ctx.saveGState();
        ctx.setAlpha(alpha);
        ctx.beginPath();
        ctx.move(start);
        ctx.addLine(end);
        ctx.addLine(Pt{end.x, end.y - height});
        ctx.addLine(Pt{start.x, start.y - height});
        ctx.closePath();
        ctx.clip();
        ctx.setStrokeColor(mesh);
        ctx.setLineWidth(1 * layout.unit);
        const float span = std::fabs(end.x - start.x) + height;
        const float step = 11 * layout.unit;
        const float minX = std::min(start.x, end.x) - height, top = std::min(start.y, end.y) - height;
        ctx.beginPath();
        for (float offset = 0; offset < span * 2; offset += step) {
            ctx.move(Pt{minX + offset, top});
            ctx.addLine(Pt{minX + offset + height * 1.4f, top + height * 1.4f});
            ctx.move(Pt{minX + offset + height * 1.4f, top});
            ctx.addLine(Pt{minX + offset, top + height * 1.4f});
        }
        ctx.strokePath();
        ctx.restoreGState();
        ctx.saveGState();
        ctx.setAlpha(alpha);
        ctx.setStrokeColor(steel);
        ctx.setLineWidth(2.5f * layout.unit);
        ctx.beginPath();
        ctx.move(Pt{start.x, start.y - height * 0.04f});
        ctx.addLine(Pt{end.x, end.y - height * 0.04f});
        ctx.move(Pt{start.x, start.y - height * 0.55f});
        ctx.addLine(Pt{end.x, end.y - height * 0.55f});
        ctx.strokePath();
        ctx.restoreGState();
    }

    /// 一根柱子（顶上一个圆头，护垫包一段）
    static void drawPost(Canvas& ctx, Pt base, const Layout& layout, const std::optional<Color>& pad) {
        const float unit = layout.unit;
        const float height = layout.fenceHeight();
        ctx.setFillColor(steel);
        ctx.fill(Rect{base.x - 3.5f * unit, base.y - height, 7 * unit, height});
        ctx.fillEllipse(Rect{base.x - 6 * unit, base.y - height - 6 * unit, 12 * unit, 12 * unit});
        if (!pad) return;
        fillRounded(ctx, Rect{base.x - 8 * unit, base.y - height * 0.8f, 16 * unit, height * 0.55f}, 5 * unit, *pad);
    }

    /// 两束从顶上斜打下来的聚光灯
    static void drawSpotlights(Canvas& ctx, const Layout& layout) {
        for (const float side : {-1.0f, 1.0f}) {
            const Pt top{layout.center.x + side * layout.halfWidth() * 1.1f, layout.center.y - 330 * layout.unit};
            ctx.beginPath();
            ctx.move(Pt{top.x - 10 * layout.unit, top.y});
            ctx.addLine(Pt{top.x + 10 * layout.unit, top.y});
            ctx.addLine(Pt{layout.center.x - side * layout.halfWidth() * 0.1f, layout.center.y});
            ctx.addLine(Pt{layout.center.x + side * layout.halfWidth() * 0.5f, layout.center.y});
            ctx.closePath();
            ctx.setFillColor(Color{1, 0.95f, 0.75f, 0.14f});
            ctx.fillPath();
        }
    }

    /// 血多绿、过半黄、见底红
    static Color healthColor(double health) {
        if (health > 55) return Color{0.35f, 0.85f, 0.40f, 1};
        if (health > 25) return Color{1, 0.80f, 0.20f, 1};
        return red;
    }

    static void fillRounded(Canvas& ctx, const Rect& rect, float radius, const Color& color) {
        Path path;
        path.roundedRect(rect, radius, radius);
        ctx.beginPath();
        ctx.addPath(path);
        ctx.setFillColor(color);
        ctx.fillPath();
    }
};

}  // namespace coolcat
