#pragma once
// 打架的样子：Sources/FightArt.swift 逐函数翻译（Fighter 来自 FightBrawlArt.swift 的 extension FightArt）。
// 侧身小猫的伤（CatWalkerInjuries）要用这里的纱布色、创可贴；扭打烟尘（FightBrawlArt / FightBrawlParts）的成员
// 照 CatRenderer 的做法在 FightArtBrawl.inc 里声明，定义在 FightBrawlArt.hpp / FightBrawlParts.hpp（struct 之后 include）。
// Swift 的 enum FightArt（没有 case，只当命名空间）→ struct + static 成员，和 HexColor 一样。
#include <cmath>
#include <utility>
#include <unordered_set>
#include "Canvas.hpp"
#include "CatRoam.hpp"
#include "Color.hpp"
#include "FightBrawlFX.hpp"
#include "Geometry.hpp"
#include "Path.hpp"
#include "VisitFight.hpp"

namespace coolcat {

// MARK: - Fight Art

/// 打架的样子：扭打成一团的烟尘、对峙时炸毛和闪电、打输了身上的伤和绷带。
/// 伤画在侧身小猫的画布坐标里（190×190，y 朝下，脚底在 (95, 180)），站姿朝右时的位置，朝左时左右翻
struct FightArt {
    /// 扭打烟尘里伸出来的爪子、尾巴用的颜色（FightBrawlArt.swift）
    struct Fighter {
        Color fur;
        Color dark;
        Color eye;
    };

private:
    /// 站着时身上几个部位在哪（朝右）
    struct Spot {
        static constexpr Pt nearEye{135, 103};
        static constexpr Pt body{86, 138};
        static constexpr Pt frontLeg{113, 166};
    };

public:
    static inline const Color gauze{0.98f, 0.97f, 0.94f, 1};
    static inline const Color gauzeLine{0.78f, 0.75f, 0.70f, 1};

private:
    static inline const Color plaster{0.93f, 0.78f, 0.62f, 1};
    static inline const Color plasterPad{0.98f, 0.90f, 0.80f, 1};

    /// 在画布坐标里画（朝左时整体左右翻：伤跟着猫走）
    template <typename Body>
    static void inCanvas(float facing, Canvas& ctx, Body body) {
        ctx.saveGState();
        if (facing < 0) {
            ctx.translateBy(190, 0);
            ctx.scaleBy(-1, 1);
        }
        body();
        ctx.restoreGState();
    }

public:
    // MARK: Injuries

    /// 画身上的伤（抓痕、站着时拄的拐杖）。脑袋上的伤由 WalkerPose.injuries 画进头里。ctx 已经在侧身小猫的画布坐标里
    static void drawBodyInjuries(Canvas& ctx, const std::unordered_set<FightInjury>& injuries, RoamPose pose,
                                 float facing) {
        // 位置是照站着、走着的身子量的：别的姿势（坐、蜷、爬）不画
        if (!(pose == RoamPose::stand || pose == RoamPose::walk || pose == RoamPose::run)) return;
        inCanvas(facing, ctx, [&] {
            if (injuries.count(FightInjury::bodyWound)) drawBodyWound(ctx);
            if (injuries.count(FightInjury::limp) && pose == RoamPose::stand) drawCrutch(ctx);
        });
    }

private:
    /// 身上三道抓痕，斜贴一大块创可贴
    static void drawBodyWound(Canvas& ctx) {
        ctx.setStrokeColor(Color{0.85f, 0.22f, 0.25f, 0.85f});
        ctx.setLineWidth(1.6f);
        ctx.setLineCap(LineCap::Round);
        for (int index = 0; index < 3; ++index) {
            const float offset = static_cast<float>(index) * 5;
            ctx.move(Pt{Spot::body.x - 14 + offset, Spot::body.y - 10});
            ctx.addLine(Pt{Spot::body.x - 4 + offset, Spot::body.y + 6});
        }
        ctx.strokePath();
        drawPlaster(ctx, Pt{Spot::body.x + 8, Spot::body.y - 4}, 30, 11, -0.35f);
    }

    /// 站着时拄一根小拐杖（伤腿的绷带画在腿上，跟着腿走）
    static void drawCrutch(Canvas& ctx) {
        const Pt leg = Spot::frontLeg;
        // 小拐杖：从地上斜撑到胸口
        const Color wood{0.62f, 0.43f, 0.26f, 1};
        ctx.setStrokeColor(wood);
        ctx.setLineCap(LineCap::Round);
        ctx.setLineWidth(4.5f);
        ctx.move(Pt{leg.x + 18, 180});
        ctx.addLine(Pt{leg.x + 10, 136});
        ctx.strokePath();
        ctx.setLineWidth(6);
        ctx.move(Pt{leg.x + 3, 134});
        ctx.addLine(Pt{leg.x + 17, 137});
        ctx.strokePath();
        ctx.setLineWidth(2.5f);
        ctx.move(Pt{leg.x + 12, 158});
        ctx.addLine(Pt{leg.x + 19, 159});
        ctx.strokePath();
    }

public:
    /// 一条创可贴：浅褐色带子，中间一块浅色纱布垫，两头一排小透气孔
    static void drawPlaster(Canvas& ctx, Pt center, float length, float width, float angle) {
        ctx.saveGState();
        ctx.translateBy(center.x, center.y);
        ctx.rotate(angle);
        const Rect strip{-length / 2, -width / 2, length, width};
        ctx.addPath(Path::roundedRectIn(strip, width / 2, width / 2));
        ctx.setFillColor(plaster);
        ctx.fillPath();
        ctx.setFillColor(plasterPad);
        ctx.fill(Rect{-length * 0.18f, -width / 2 + 1, length * 0.36f, width - 2});
        ctx.setFillColor(Color{0.75f, 0.58f, 0.42f, 1});
        for (float side : {-1.0f, 1.0f}) {
            for (int dot = 0; dot < 2; ++dot) {
                const float dotX = side * (length * 0.3f + static_cast<float>(dot) * 3);
                ctx.fillEllipse(Rect{dotX - 0.6f, -0.6f, 1.2f, 1.2f});
            }
        }
        ctx.addPath(Path::roundedRectIn(strip, width / 2, width / 2));
        ctx.setStrokeColor(Color{0.70f, 0.53f, 0.38f, 1});
        ctx.setLineWidth(0.8f);
        ctx.strokePath();
        ctx.restoreGState();
    }

    /// 打输了：眼角挂一滴泪
    static void drawTear(Canvas& ctx, float facing) {
        inCanvas(facing, ctx, [&] {
            Path drop;
            const Pt top{Spot::nearEye.x + 4, Spot::nearEye.y + 9};
            drop.move(top);
            drop.addQuadCurve(Pt{top.x, top.y + 11}, Pt{top.x + 7, top.y + 9});
            drop.addQuadCurve(top, Pt{top.x - 7, top.y + 9});
            ctx.addPath(drop);
            ctx.setFillColor(Color{0.55f, 0.80f, 1, 0.9f});
            ctx.fillPath();
        });
    }

    /// 对峙：背上的毛一根根竖起来
    static void drawHackles(Canvas& ctx, float facing) {
        inCanvas(facing, ctx, [&] {
            ctx.setStrokeColor(Color::white(0.25f, 0.55f));
            ctx.setLineWidth(1.6f);
            ctx.setLineCap(LineCap::Round);
            for (int index = 0; index < 6; ++index) {
                const float baseX = 58 + static_cast<float>(index) * 8;
                const float baseY = 122 - std::sin(static_cast<float>(index) / 5 * kPi) * 6;
                ctx.move(Pt{baseX, baseY});
                ctx.addLine(Pt{baseX - 2, baseY - 9 - static_cast<float>(index % 2) * 3});
            }
            ctx.strokePath();
        });
    }

#include "FightArtBrawl.inc"
};

}  // namespace coolcat

#include "FightBrawlArt.hpp"
#include "FightBrawlParts.hpp"
