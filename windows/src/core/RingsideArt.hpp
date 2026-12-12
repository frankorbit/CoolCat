#pragma once

// 对应 Sources/RingsideWindow.swift 的 RingsideBar / RingsideArt：围观小笼子下面的押注栏。
// 两个筹码（押红方 / 押蓝方，写着赔率）、中间鱼干罐、底下一行状态和关掉的叉；坐标 y 朝下，整条 600×92 个 unit

#include <optional>
#include <string>
#include <utility>

#include "ArenaScript.hpp"
#include "Canvas.hpp"
#include "FishJar.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Ringside Bar

struct RingsideBar {
    /// 发起方（红，左）、被挑战方（蓝，右）的名字
    std::pair<std::string, std::string> names;
    /// 两边的胜率
    std::pair<double, double> chances{0.5, 0.5};
    int jar = 0;
    /// 押了哪边、几条（stake 0 = 没押）
    ArenaScript::Side betSide = ArenaScript::Side::challenger;
    int stake = 0;
    /// 还能押
    bool open = false;
    std::string status;

    bool hasBet() const { return stake > 0; }

    /// 这个筹码现在点得动：还能押、罐里有鱼干、没押另一边、没押满
    bool canBet(ArenaScript::Side side) const {
        if (!open || jar <= 0) return false;
        if (!hasBet()) return true;
        return betSide == side && stake < Wager::maxStake;
    }

    bool operator==(const RingsideBar& o) const {
        return names == o.names && chances == o.chances && jar == o.jar && betSide == o.betSide &&
               stake == o.stake && open == o.open && status == o.status;
    }
    bool operator!=(const RingsideBar& o) const { return !(*this == o); }
};

// MARK: - Ringside Art

struct RingsideArt {
    static constexpr Size size{600, 92};

    struct Target {
        enum class Kind { chip, dismiss };
        Kind kind = Kind::dismiss;
        ArenaScript::Side side = ArenaScript::Side::challenger;
    };

    static Rect chipRect(ArenaScript::Side side, float unit) {
        const float width = 214 * unit, height = 44 * unit, top = 8 * unit;
        const float left = side == ArenaScript::Side::challenger ? 10 * unit : (size.width - 10) * unit - width;
        return Rect{left, top, width, height};
    }

    static Rect dismissRect(float unit) { return Rect{(size.width - 36) * unit, 58 * unit, 26 * unit, 26 * unit}; }

    /// 点到哪儿了（y 朝下）
    static std::optional<Target> hit(Pt point, const RingsideBar& bar, float unit) {
        const Rect dismiss = dismissRect(unit);
        const float pad = 4 * unit;
        if (point.x >= dismiss.minX() - pad && point.x <= dismiss.maxX() + pad && point.y >= dismiss.minY() - pad &&
            point.y <= dismiss.maxY() + pad) {
            return Target{Target::Kind::dismiss, ArenaScript::Side::challenger};
        }
        for (ArenaScript::Side side : {ArenaScript::Side::challenger, ArenaScript::Side::challenged}) {
            const Rect chip = chipRect(side, unit);
            if (point.x >= chip.minX() && point.x <= chip.maxX() && point.y >= chip.minY() && point.y <= chip.maxY() &&
                bar.canBet(side)) {
                return Target{Target::Kind::chip, side};
            }
        }
        return std::nullopt;
    }

    static void draw(Canvas& ctx, const RingsideBar& bar, float unit) {
        const Rect panel{0, 0, size.width * unit, size.height * unit};
        fillRounded(ctx, panel, 14 * unit, Color::white(0.07f, 0.9f));
        for (ArenaScript::Side side : {ArenaScript::Side::challenger, ArenaScript::Side::challenged}) {
            drawChip(ctx, side, bar, unit);
        }
        // 中间：鱼干罐
        drawCentered(ctx, "🐟 " + std::to_string(bar.jar), Pt{panel.midX(), 22 * unit}, Font{18 * unit, 0.56f},
                     Color::white(1));
        drawCentered(ctx, "鱼干罐", Pt{panel.midX(), 42 * unit}, Font{10 * unit, 0.23f}, Color::white(0.7f));
        // 底下一行状态
        const Font statusFont{12.5f * unit, 0.3f};
        const Size box = ctx.measureText(bar.status, statusFont);
        ctx.drawText(bar.status, statusFont, Color::white(1), Pt{16 * unit, 71 * unit - box.height / 2});
        // 叉
        const Rect dismiss = dismissRect(unit);
        ctx.setFillColor(Color::white(1, 0.14f));
        ctx.fillEllipse(dismiss);
        const float inset = 8.5f * unit;
        ctx.saveGState();
        ctx.setStrokeColor(Color::white(0.9f));
        ctx.setLineWidth(2 * unit);
        ctx.setLineCap(LineCap::Round);
        ctx.beginPath();
        ctx.move(Pt{dismiss.minX() + inset, dismiss.minY() + inset});
        ctx.addLine(Pt{dismiss.maxX() - inset, dismiss.maxY() - inset});
        ctx.move(Pt{dismiss.maxX() - inset, dismiss.minY() + inset});
        ctx.addLine(Pt{dismiss.minX() + inset, dismiss.maxY() - inset});
        ctx.strokePath();
        ctx.restoreGState();
    }

private:
    static inline const Color red{0.86f, 0.18f, 0.22f, 1};
    static inline const Color blue{0.20f, 0.45f, 0.92f, 1};
    static inline const Color gold{1, 0.84f, 0.22f, 1};

    /// 一个筹码：「押「阿橘」 ×1.9」，下面一行写押了几条 / 押中能拿回几条；押了的那边描金边，点不动的变暗
    static void drawChip(Canvas& ctx, ArenaScript::Side side, const RingsideBar& bar, float unit) {
        const Rect rect = chipRect(side, unit);
        const bool chosen = bar.hasBet() && bar.betSide == side;
        const bool active = bar.canBet(side) || chosen;
        const Color base = side == ArenaScript::Side::challenger ? red : blue;
        ctx.saveGState();
        ctx.setAlpha(active ? 1 : 0.38f);
        fillRounded(ctx, rect, 10 * unit, base.withAlpha(chosen ? 0.95f : 0.72f));
        if (chosen) {
            Path border;
            border.roundedRect(rect, 10 * unit, 10 * unit);
            ctx.beginPath();
            ctx.addPath(border);
            ctx.setStrokeColor(gold);
            ctx.setLineWidth(2.5f * unit);
            ctx.strokePath();
        }
        const std::string& name = side == ArenaScript::Side::challenger ? bar.names.first : bar.names.second;
        const double chance = side == ArenaScript::Side::challenger ? bar.chances.first : bar.chances.second;
        drawCentered(ctx, "押「" + clip(name) + "」 " + Wager::describe(chance),
                     Pt{rect.midX(), rect.minY() + 15 * unit}, Font{14 * unit, 0.56f}, Color::white(1));
        const std::string sub =
            chosen ? "已押 " + std::to_string(bar.stake) + " 条 · 押中拿回 " +
                         std::to_string(Wager::payout(bar.stake, chance)) + " 条"
                   : "胜率 " + std::to_string(static_cast<int>(std::lround(chance * 100))) + "% · 点一下押 1 条";
        drawCentered(ctx, sub, Pt{rect.midX(), rect.minY() + 33 * unit}, Font{10.5f * unit, 0.23f},
                     Color::white(1, 0.88f));
        ctx.restoreGState();
    }

    /// 名字太长截成 6 个字
    static std::string clip(const std::string& name) {
        return utf8Count(name) > 6 ? utf8Prefix(name, 5) + "…" : name;
    }

    static void drawCentered(Canvas& ctx, const std::string& text, Pt center, const Font& font, const Color& color) {
        const Size box = ctx.measureText(text, font);
        ctx.drawText(text, font, color, Pt{center.x - box.width / 2, center.y - box.height / 2});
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
