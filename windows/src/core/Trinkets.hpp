#pragma once
// 从 Sources/Trinkets.swift 翻译：小猫叼走、推下窗口的小东西（Trinket），和它们掉下去、弹两下、滚一滚的物理（TrinketPhysics）。
// 纯逻辑（屏幕坐标，y 向上）。CGVector 用 CatPhysics.hpp 里的 Vector2。
#include <algorithm>
#include <cmath>
#include <optional>
#include <vector>
#include "CatPhysics.hpp"
#include "CatRoam.hpp"
#include "Geometry.hpp"

namespace coolcat {

// MARK: - Trinket

/// 小猫从你桌上叼走、再推下窗口的小东西
enum class Trinket {
    pen,
    eraser,
    bottleCap,
    paperBall,
    hairTie,
    /// 送信时叼着的信封（不会被推下桌：叼走东西只挑前面 5 样）
    letter,
};

/// Swift 的 Int 原始值
inline int rawValue(Trinket v) { return static_cast<int>(v); }

inline const std::vector<Trinket>& TrinketAllCases() {
    static const std::vector<Trinket> all = {Trinket::pen,       Trinket::eraser,  Trinket::bottleCap,
                                             Trinket::paperBall, Trinket::hairTie, Trinket::letter};
    return all;
}

inline std::optional<Trinket> TrinketFromRaw(int raw) {
    for (auto v : TrinketAllCases()) {
        if (rawValue(v) == raw) return v;
    }
    return std::nullopt;
}

/// 比照猫头放大：一支笔比猫脑袋还宽一点（Swift 的 static let Trinket.artScale）
constexpr float TrinketArtScale = 1.4f;

/// 没放大之前的大小：画法里的细节按这个尺寸来
inline Size baseSize(Trinket trinket) {
    switch (trinket) {
        case Trinket::pen: return Size{26, 4.6f};
        case Trinket::eraser: return Size{13, 7};
        case Trinket::bottleCap: return Size{11, 7};
        case Trinket::paperBall: return Size{12, 11};
        case Trinket::hairTie: return Size{13, 5};
        case Trinket::letter: return Size{15, 10};
    }
    return Size{};
}

/// 画布上的大小（侧身小猫画布单位，和猫一起缩放）
inline Size size(Trinket trinket) {
    const Size base = baseSize(trinket);
    return Size{base.width * TrinketArtScale, base.height * TrinketArtScale};
}

/// 圆的东西落地后还会滚一段
inline bool rolls(Trinket trinket) { return trinket == Trinket::paperBall || trinket == Trinket::bottleCap; }

/// 落地后躺平：笔、橡皮、发圈横着躺（角度回到 0 或 π），圆的随便停在哪个角度
inline bool liesFlat(Trinket trinket) { return !rolls(trinket); }

// MARK: - Physics

/// 被推下去（或者从嘴里掉下来）的小东西：翻着跟头往下掉，落在窗口顶或屏幕底，弹两下、滚一滚，
/// 躺一会儿就淡出。窗口挪走了，躺在上面的东西接着往下掉。
///
/// 纯逻辑（屏幕坐标，y 向上），由调用方每帧喂能落脚的面，便于单测。
struct TrinketPhysics {
    struct Item {
        Trinket kind = Trinket::pen;
        /// 底边中点（落在面上时就是面上的那一点）
        Pt pos;
        Vector2 vel;
        /// 旋转角（弧度）和角速度
        float angle = 0;
        float spin = 0;
        /// 落定了：躺在某个面上
        bool resting = false;
        /// 落定后过了多久（到点淡出）
        float restTime = 0;
        int bounces = 0;

        friend bool operator==(const Item& a, const Item& b) {
            return a.kind == b.kind && a.pos.x == b.pos.x && a.pos.y == b.pos.y && a.vel.dx == b.vel.dx &&
                   a.vel.dy == b.vel.dy && a.angle == b.angle && a.spin == b.spin && a.resting == b.resting &&
                   a.restTime == b.restTime && a.bounces == b.bounces;
        }
        friend bool operator!=(const Item& a, const Item& b) { return !(a == b); }
    };

    static constexpr float gravity = 1500;
    /// 落定后躺多久开始淡出、淡出要多久
    static constexpr float stayTime = 25;
    static constexpr float fadeTime = 1.2f;
    /// 同时最多留几个（多了最早的先消失）
    static constexpr int maxItems = 6;

    /// Swift 是 private(set)：外部只读
    std::vector<Item> items;

    bool isEmpty() const { return items.empty(); }

    /// 0…1：快消失时淡出
    static float opacity(const Item& item) {
        if (!item.resting) return 1;
        return std::max(0.0f, std::min(1.0f, (stayTime + fadeTime - item.restTime) / fadeTime));
    }

    /// 放手：从 at 开始，带着横向速度往下掉（推下去的有速度，从嘴里掉下来的没有）
    void release(Trinket kind, Pt pos, float vx, float spin) {
        Item item;
        item.kind = kind;
        item.pos = pos;
        item.vel = Vector2{vx, 40};
        item.angle = 0;
        item.spin = spin;
        items.push_back(item);
        if (static_cast<int>(items.size()) > maxItems) {
            items.erase(items.begin(), items.begin() + (static_cast<int>(items.size()) - maxItems));
        }
    }

    /// - surfaces: 能落脚的面（屏幕底部 + 窗口上沿）
    /// - walls: 屏幕左右边：东西不会滚出屏幕
    void update(float dt, const std::vector<RoamSurface>& surfaces, ClosedRangeF walls) {
        for (auto& item : items) {
            if (item.resting) {
                stepResting(item, dt, surfaces);
            } else {
                stepFalling(item, dt, surfaces);
            }
            // 屏幕两边：碰到就弹回来
            if (item.pos.x < walls.lowerBound || item.pos.x > walls.upperBound) {
                item.pos.x = std::min(std::max(item.pos.x, walls.lowerBound), walls.upperBound);
                item.vel.dx = -item.vel.dx * 0.4f;
            }
        }
        items.erase(std::remove_if(items.begin(), items.end(),
                                   [](const Item& i) { return i.resting && i.restTime >= stayTime + fadeTime; }),
                    items.end());
    }

private:
    void stepFalling(Item& item, float dt, const std::vector<RoamSurface>& surfaces) const {
        item.vel.dy -= gravity * dt;
        const float oldY = item.pos.y;
        const float newY = oldY + item.vel.dy * dt;
        item.pos.x += item.vel.dx * dt;
        item.angle += item.spin * dt;
        // 落到脚下最高的那个面
        std::optional<RoamSurface> below;
        for (const auto& s : surfaces) {
            if (s.contains(item.pos.x) && s.y <= oldY + 0.5f && s.y >= newY) {
                if (!below || below->y < s.y) below = s;
            }
        }
        if (!below) {
            item.pos.y = newY;
            return;
        }
        const RoamSurface landing = *below;
        item.pos.y = landing.y;
        if (-item.vel.dy > 160 && item.bounces < 3) {
            // 弹起来：一次比一次低，转得也慢下来
            item.vel.dy = -item.vel.dy * 0.32f;
            item.vel.dx *= rolls(item.kind) ? 0.8f : 0.5f;
            item.spin *= 0.45f;
            item.bounces += 1;
        } else {
            item.vel.dy = 0;
            item.resting = true;
            item.restTime = 0;
        }
    }

    void stepResting(Item& item, float dt, const std::vector<RoamSurface>& surfaces) const {
        // 脚下的面没了（窗口关了、挪走了）：接着往下掉
        const bool supported = std::any_of(surfaces.begin(), surfaces.end(), [&](const RoamSurface& s) {
            return s.contains(item.pos.x) && std::fabs(s.y - item.pos.y) < 1.5f;
        });
        if (!supported) {
            item.resting = false;
            item.vel = Vector2{item.vel.dx * 0.5f, 0};
            return;
        }
        // 滑 / 滚一段停下；滚出了面的边就掉下去（上面那个 guard 下一帧接手）
        const float friction = rolls(item.kind) ? 1.6f : 7.0f;
        item.pos.x += item.vel.dx * dt;
        item.vel.dx *= std::max(0.0f, 1 - friction * dt);
        if (std::fabs(item.vel.dx) < 2) item.vel.dx = 0;
        if (rolls(item.kind)) {
            // 滚：转动和移动对得上
            item.angle += item.vel.dx * dt / std::max(1.0f, size(item.kind).height / 2);
        } else {
            // 躺平：转到最近的平躺角度
            const float flat = std::round(item.angle / kPi) * kPi;
            item.angle += (flat - item.angle) * std::min(1.0f, dt * 12);
        }
        item.spin = 0;
        item.restTime += dt;
    }
};

}  // namespace coolcat
