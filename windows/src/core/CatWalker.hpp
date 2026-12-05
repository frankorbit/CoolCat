#pragma once
// 由 Sources/CatWalker.swift 逐函数翻译（extension CatRenderer）。
// 满屏漫游时的侧身小猫：站、走、跑、蹲、腾空、落地、坐。配色沿用当前选中的猫（经典 4 只 + PetSpec）。
// 画在独立的小画布上（翻转坐标，y 向下），脚底中点固定在 walkerFeet。
// 数值常量、绘制顺序、控制流都和 Swift 一致（要和 Swift 版逐像素对比）。
// 本文件在 CatRenderer.hpp 里、class CatRenderer 定义之后被 include；成员声明见 CatRendererWalker.inc。
#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>
#include <string>
#include <vector>
#include "Canvas.hpp"
#include "CatRoam.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"
#include "Trinkets.hpp"
#include "VisitFight.hpp"

namespace coolcat {

inline bool CatRenderer::drawCharacterSprite(Canvas& ctx,const WalkerPose& pose,float profile) {
    const auto kind=CharacterSprites::kind(pet);
    if(kind==CharacterSprites::Kind::none)return false;
    const bool nailong=kind==CharacterSprites::Kind::nailong;
    const bool mocha=kind==CharacterSprites::Kind::mocha;
    const bool shiro=kind==CharacterSprites::Kind::shiro;
    const bool chi=kind==CharacterSprites::Kind::chi||nailong||mocha||shiro;
    const int phase=int(std::floor(std::max(0.0f,pose.phase)/(3.14159265358979323846f*2)*4))%4;
    int index=0;
    switch(pose.pose){
        case RoamPose::sit:case RoamPose::sign:index=chi?(pose.blink?1:0):8;break;
        case RoamPose::curl:index=pose.curl>.3f||pose.asleep?(chi?12:9):10;break;
        case RoamPose::run:index=chi?std::array<int,4>{8,9,8,9}[phase]:std::array<int,4>{5,6,7,6}[phase];break;
        case RoamPose::walk:case RoamPose::stalk:case RoamPose::climb:index=chi?std::array<int,4>{4,5,6,7}[phase]:std::array<int,4>{1,2,3,4}[phase];break;
        case RoamPose::crouch:case RoamPose::wiggle:case RoamPose::land:index=10;break;
        case RoamPose::air:index=11;break;
        case RoamPose::pawShake:index=chi?13:2;break;
        case RoamPose::knockTap:index=pose.tap>.15f?(chi?2:3):0;break;
        case RoamPose::kick:index=kickBody(pose.kickTime).tilt>.05f?(nailong?14:3):0;break;
        default:index=chi?4:0;break;
    }
    const auto& frames=shiro?CharacterSprites::shiro:(mocha?CharacterSprites::mocha:(nailong?CharacterSprites::nailong:(chi?CharacterSprites::chi:CharacterSprites::cat)));
    const auto& f=frames[index];
    const float k=chi?150.0f/f.image.width:.5f;
    const bool moving=pose.pose==RoamPose::walk||pose.pose==RoamPose::run||pose.pose==RoamPose::stalk||pose.pose==RoamPose::climb;
    const float bounce=moving?std::fabs(std::sin(pose.phase))*1.8f:std::sin(pose.time*2.1f)*.45f;
    const float shake=pose.pose==RoamPose::bodyShake?std::sin(pose.time*32)*3*std::sin(3.14159265358979323846f*pose.shake):0;
    const float air=pose.pose==RoamPose::air?8:(pose.pose==RoamPose::run?std::max(0.0f,std::sin(pose.phase))*3:0);
    if(pose.pose!=RoamPose::climb)drawGroundShadow(ctx,walkerFeet.x,walkerFeet.y,70,air,.12f);
    ctx.saveGState();ctx.translateBy(walkerFeet.x+shake,walkerFeet.y-bounce-air);
    const bool turning=pose.turnScale&&profile<.7f;
    const auto& front=turning?frames[chi?0:8]:f;
    ctx.scaleBy(turning?.94f+profile*.06f:1,1);
    CharacterSprites::drawImage(ctx,front.image,{-front.origin.x*k,-front.origin.y*k,front.image.width*k,front.image.height*k});
    ctx.restoreGState();
    const bool sitting=(chi?index<4:index==8)||turning;
    const Pt head{walkerFeet.x+(sitting?0:(nailong?12:24))+shake,walkerFeet.y-(nailong?(index==12?49:100):(sitting?83:((chi?index==12:index==9)?49:79)))-bounce-air};
    const auto accessory=walkerLook().accessory;
    if(accessory==CatAccessory::bell||accessory==CatAccessory::scarf){
        float y=head.y+33;
        drawWalkerNeckAccessory(ctx,{head.x-14,y},{head.x+13,y},{head.x,y+5},.65f,.22f,
            {head.x-18,y+15},{head.x-20,y+4},pose,pose.runBlend.value_or(0),pose.moveBlend.value_or(0));
    }
    ctx.saveGState();ctx.translateBy(head.x,head.y);
    if(pose.santaHat)drawSideSantaHat(ctx,25,pose.time);
    else if(pose.headphones)drawSideHeadphones(ctx,37,rgb(0xA9CB8A),profile);
    if(accessory==CatAccessory::bow){
        ctx.setFillColor(rgb(0xF27BA5));
        ctx.fillEllipse({-33,-39,16,12});ctx.fillEllipse({-19,-39,16,12});
        ctx.setFillColor(rgb(0xD84D85));ctx.fillEllipse({-22,-37,8,8});
    } else if(accessory==CatAccessory::shades){
        ctx.setFillColor(rgb(0x22252B));ctx.fill({-28,-17,26,21});ctx.fill({4,-17,26,21});
        ctx.setStrokeColor(rgb(0x22252B));ctx.setLineWidth(3);ctx.move({-2,-11});ctx.addLine({4,-11});ctx.strokePath();
    }
    if(!pose.injuries.empty()){
        auto face=Path::ellipseIn({-39,-35,78,72});
        drawInjuryTints(ctx,37,5,pose.injuries);
        drawHeadDressings(ctx,InjuredHead{37,5,profile,pose.injuries},{face},face,rgb(0x4A352B));
    }
    if(pose.trinket){ctx.saveGState();ctx.translateBy(5,27);drawTrinket(ctx,*pose.trinket);ctx.restoreGState();}
    ctx.restoreGState();
    if(pose.pose==RoamPose::sign){
        auto geo=makeSignGeometry(pose,walkerFeet,1,1,0);
        auto pal=walkerPalette(walkerLook().coat,walkerLook().eye);
        auto paint=[&](const Path& p){ctx.setFillColor(pal.paws);ctx.addPath(p);ctx.fillPath();};
        drawSignStick(ctx,geo,pal,1,[&](const Path& p,Pt,Pt){paint(p);},paint);
    }
    return true;
}

inline CatRenderer::WalkerPalette CatRenderer::walkerPalette(CatCoatTheme coat, EyeColorTheme eyeTheme) {
    const Color eye = pet ? pet->eyeColor() : primaryColor(eyeTheme);
    const bool cute = isCute(coat);
    const std::optional<Color> inner =
        cute ? std::optional<Color>(HexColor::mix(rgb(0xF4ABAE), earTailColor(coat), 0.22f)) : std::nullopt;
    WalkerPalette pal;
    switch (coat) {
        case CatCoatTheme::siamese:
            pal.body = siameseCream();
            pal.mask = siamesePoint();
            pal.legs = siamesePoint();
            pal.paws = siamesePoint();
            pal.ears = siamesePoint();
            pal.tail = siamesePoint();
            pal.outline = siameseOutline();
            pal.eye = eye;
            pal.earInner = siameseInnerEar();
            pal.cute = false;
            return pal;
        case CatCoatTheme::shorthair: {
            const Color belly = coatRGB(0xF2EEE4);
            pal.body = bodyColor(coat);
            pal.belly = belly;
            pal.stripe = coatRGB(0x363536, 0.8f);
            pal.legs = bodyColor(coat);
            pal.paws = belly;
            pal.ears = earTailColor(coat);
            pal.tail = earTailColor(coat);
            pal.outline = cuteOutline(coat);
            pal.eye = eye;
            pal.earInner = inner;
            pal.cute = cute;
            pal.tailBand = coatRGB(0x55595A, 0.5f);
            return pal;
        }
        case CatCoatTheme::orangeWhite: {
            const Color patch = limbColor(coat);
            const Color white = bodyColor(coat);
            const Color legs = (pet && pet->whiteLegs == true) ? white : patch;
            pal.body = white;
            pal.back = patch;
            pal.stripe = coatRGB(0xA57543, 0.55f);
            pal.calico = (pet && pet->tricolor == true) ? std::optional<Color>(pet->accentColor()) : std::nullopt;
            pal.legs = legs;
            pal.paws = pawColor(coat);
            pal.ears = earTailColor(coat);
            pal.tail = earTailColor(coat);
            pal.outline = cuteOutline(coat);
            pal.eye = eye;
            pal.earInner = inner;
            pal.cute = cute;
            pal.tailBand = coatRGB(0xA57543, 0.5f);
            return pal;
        }
        case CatCoatTheme::classicBlack:
            if (pet) {
                pal.body = bodyColor(coat);
                pal.legs = bodyColor(coat);
                pal.paws = pawColor(coat);
                pal.ears = earTailColor(coat);
                pal.tail = earTailColor(coat);
                pal.outline = cuteOutline(coat);
                pal.eye = eye;
                pal.earInner = inner;
                pal.cute = cute;
                return pal;
            }
            pal.body = catBlack;
            pal.legs = catBlack;
            pal.paws = catBlack;
            pal.ears = catBlack;
            pal.tail = catBlack;
            pal.outline = contourMint.withAlpha(0.55f);
            pal.eye = eye;
            pal.cute = false;
            return pal;
    }
    return pal;
}

// MARK: Draw

/// 爬窗框时的画布锚点（窗框上爪子贴着的那一点）：小猫转 90 度后横着占画布，锚点挪到靠窗框的那一侧
inline Pt CatRenderer::climbAnchor(bool wallOnRight) { return Pt{wallOnRight ? 182.0f : 8.0f, 92}; }

inline void CatRenderer::drawWalker(Canvas& ctx, const WalkerPose& pose) {
    const WalkerLook look = walkerLook();
    const CatCoatTheme coat = look.coat;
    refreshWalkerPet(coat);
    const WalkerPalette pal = walkerPalette(coat, look.eye);
    if (pose.pose == RoamPose::climb) {
        // 爬窗框：把走路的侧身小猫转 90 度，头朝上、爪子贴着窗框（facing > 0 = 窗框在右边）
        const bool wallRight = pose.facing > 0;
        const Pt anchor = climbAnchor(wallRight);
        ctx.saveGState();
        ctx.translateBy(anchor.x, anchor.y);
        if (wallRight) {
            ctx.rotate(-kPi / 2);
        } else {
            ctx.rotate(kPi / 2);
            ctx.scaleBy(-1, 1);
        }
        ctx.translateBy(-walkerFeet.x, -walkerFeet.y);
        WalkerPose climbing = pose;
        climbing.facing = 1;
        drawMovingWalker(ctx, climbing, pal);
        ctx.restoreGState();
        return;
    }
    if (pose.pose == RoamPose::peek && pose.peekEdge) {
        drawPeek(ctx, *pose.peekEdge, pose.peekReveal, pose, pal);
        return;
    }
    ctx.saveGState();
    // 底边偷看前：整只猫往下沉，屏幕底边以下不画
    if (pose.sink > 0) {
        ctx.clipTo(Rect{0, 0, walkerCanvas.width, walkerFeet.y});
        ctx.translateBy(0, pose.sink * 110);
    }
    switch (pose.pose) {
        case RoamPose::sit: {
            const TurnMetrics turn = turnMetrics(pose);
            const bool isTurning = std::fabs(pose.turnScale.value_or(pose.facing)) < 0.99f;
            ctx.translateBy(walkerFeet.x, 0);
            ctx.scaleBy(isTurning ? turn.bodyDir : (pose.facing < 0 ? -1.0f : 1.0f), 1);
            ctx.translateBy(-walkerFeet.x, 0);
            drawGroundShadow(ctx, walkerFeet.x - 6, walkerFeet.y, 68, 0, 0.14f * std::max(0.0f, 1 - pose.sink));
            drawSittingWalker(ctx, pose, pal, isTurning ? turn.localHeadYaw : 1);
            break;
        }
        case RoamPose::sign:
            if (pose.facing < 0) {
                ctx.translateBy(walkerCanvas.width, 0);
                ctx.scaleBy(-1, 1);
            }
            drawGroundShadow(ctx, walkerFeet.x - 6, walkerFeet.y, 68, 0, 0.14f * std::max(0.0f, 1 - pose.sink));
            drawSittingWalker(ctx, pose, pal);
            break;
        case RoamPose::curl:
            if (pose.facing < 0) {
                ctx.translateBy(walkerCanvas.width, 0);
                ctx.scaleBy(-1, 1);
            }
            drawGroundShadow(ctx, walkerFeet.x - 4, walkerFeet.y, 88, 0, 0.14f * std::max(0.0f, 1 - pose.sink));
            drawCurledWalker(ctx, pose, pal);
            break;
        default: {
            // 2.5D 立体转身：脑袋先转过正面、身子在透视缩短中保持圆润饱满，不再像纸片一样压扁
            const TurnMetrics turn = turnMetrics(pose);
            ctx.translateBy(walkerFeet.x, 0);
            ctx.scaleBy(turn.bodyDir, 1);
            ctx.translateBy(-walkerFeet.x, 0);
            drawMovingWalker(ctx, pose, pal, turn.bodyProfile, turn.localHeadYaw);
            break;
        }
    }
    ctx.restoreGState();
    // 牌子上的字不跟着朝向翻转
    if (pose.pose == RoamPose::sign) {
        drawSignBoard(ctx, pose);
    }
    // 番茄计时器摆在鼻尖前面；不跟着朝向翻转（表盘总是顺时针走）
    if (pose.pose == RoamPose::curl && pose.focusLeft) {
        const float left = *pose.focusLeft;
        const float tomatoX = pose.facing < 0 ? walkerCanvas.width - focusTomatoX : focusTomatoX;
        drawFocusTomato(ctx, tomatoX, walkerFeet.y, left, pose.curl);
    }
    // Zzz 不跟着朝向翻转（字母不能镜像）
    if (pose.pose == RoamPose::curl && pose.asleep) {
        const Pt head = curledHeadCenter(pose.curl);
        const float x = pose.facing < 0 ? walkerCanvas.width - head.x : head.x;
        // 从头顶前上方飘出来，躲开耳朵
        drawSleepZs(ctx, Pt{x + pose.facing * 18, head.y - 44}, pose.facing, pose.time);
    }
    // 小鱼干、碎渣、被摸爱心、听歌音符都不跟着朝向翻转
    if (pose.feedAge && pose.pose != RoamPose::climb && pose.pose != RoamPose::peek) {
        drawVisitorFishOverlay(ctx, pose, *pose.feedAge);
    }
    if (pose.petting > 0.05f && pose.pose != RoamPose::climb && pose.pose != RoamPose::peek) {
        drawVisitorPetHearts(ctx, pose);
    }
    if (pose.musicBeat && pose.musicNotes && (pose.pose == RoamPose::stand || pose.pose == RoamPose::sit)) {
        drawVisitorMusicNotes(ctx, pose, pal.eye);
    }
}

/// 尾巴上两道环纹：和键盘前正脸猫一样落在尾巴一半和四分之三处，沿三次曲线的中线横着画，裁在尾巴里
inline void CatRenderer::drawTailBands(Canvas& ctx, const Path& tail, Pt p0, Pt c1, Pt c2, Pt p3,
                                       const std::optional<Color>& color) {
    if (!color) return;
    ctx.saveGState();
    ctx.addPath(tail);
    ctx.clip();
    ctx.setStrokeColor(*color);
    ctx.setLineWidth(3);
    ctx.setLineCap(LineCap::Butt);
    for (float t : {0.50f, 0.78f}) {
        const float u = 1 - t;
        const Pt p{u * u * u * p0.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p3.x,
                   u * u * u * p0.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p3.y};
        const float dx = 3 * u * u * (c1.x - p0.x) + 6 * u * t * (c2.x - c1.x) + 3 * t * t * (p3.x - c2.x);
        const float dy = 3 * u * u * (c1.y - p0.y) + 6 * u * t * (c2.y - c1.y) + 3 * t * t * (p3.y - c2.y);
        const float len = std::max(0.001f, std::hypot(dx, dy)), nx = -dy / len * 8, ny = dx / len * 8;
        ctx.move(Pt{p.x + nx, p.y + ny});
        ctx.addLine(Pt{p.x - nx, p.y - ny});
    }
    ctx.strokePath();
    ctx.restoreGState();
}

/// 地面接触影：腾空时变窄变淡，增加跃动纵深感
inline void CatRenderer::drawGroundShadow(Canvas& ctx, float centerX, float feetY, float width, float airLift,
                                          float alpha) {
    if (!(alpha > 0.005f)) return;
    const float w = width * std::max(0.45f, 1 - airLift * 0.016f);
    const float h = 9.5f * std::max(0.55f, 1 - airLift * 0.02f);
    const float a = alpha * std::max(0.35f, 1 - airLift * 0.035f);
    ctx.saveGState();
    ctx.setFillColor(Color::white(0, a));
    ctx.fillEllipse(Rect{centerX - w / 2, feetY - h * 0.55f, w, h});
    ctx.restoreGState();
}

/// 算转身朝向：身体以缓动曲线过正面，脑袋比身子先领半步转过去
inline CatRenderer::TurnMetrics CatRenderer::turnMetrics(const WalkerPose& pose) {
    const float rawTurn = std::max(-1.0f, std::min(1.0f, pose.turnScale.value_or(pose.facing)));
    const float u = (rawTurn + 1) * 0.5f;
    const float bodyYaw = (u * u * (3 - 2 * u)) * 2 - 1;
    const float lead = (pose.facing >= 0 ? 0.12f : -0.12f) * std::sin(kPi * u);
    const float hu = std::max(0.0f, std::min(1.0f, u + lead));
    const float headYaw = (hu * hu * (3 - 2 * hu)) * 2 - 1;
    const float bodyDir = bodyYaw >= 0 ? 1.0f : -1.0f;
    return TurnMetrics{bodyDir, std::fabs(bodyYaw), headYaw * bodyDir};
}

inline void CatRenderer::drawMovingWalker(Canvas& ctx, const WalkerPose& pose, const WalkerPalette& pal,
                                          float profile, float headYaw) {
    if (drawCharacterSprite(ctx, pose, profile)) return;
    using catrenderer_detail::kBlack;
    using catrenderer_detail::kWhite;
    const float pTurn = std::max(0.0f, std::min(1.0f, profile));
    const float front = 1 - pTurn;
    const Pt feet = walkerFeet;
    const float ground = feet.y;
    const float widthK = std::sqrt(static_cast<float>(pet ? pet->shape.bodyWidth : 1));
    const float bodyLen = 27.5f * widthK;
    const float baseH = 22.0f;
    const float baseLift = 38.0f;
    const float p = pose.phase;
    const float t = pose.time;

    const bool moving = pose.pose == RoamPose::walk || pose.pose == RoamPose::run || pose.pose == RoamPose::stalk;
    const float rBlend = std::max(0.0f, std::min(1.0f, pose.runBlend.value_or(pose.pose == RoamPose::run ? 1.0f : 0)));
    const float mBlend = std::max(0.0f, std::min(1.0f, pose.moveBlend.value_or(moving ? 1.0f : 0)));
    const float cProg =
        std::max(0.0f, std::min(1.0f, pose.crouchProgress.value_or(pose.pose == RoamPose::crouch ? 1.0f : 0)));
    const float lProg =
        std::max(0.0f, std::min(1.0f, pose.landProgress.value_or(pose.pose == RoamPose::land ? 0.35f : 0)));

    const float cycle = p / (2 * kPi);
    const float u = cycle - std::floor(cycle);

    float lift = baseLift;
    float tilt = 0;
    float scaleX = 1;
    float scaleY = 1;
    float arch = 0;
    float airLift = 0;
    float earPin = 0;

    const float walkLift = baseLift + std::fabs(std::sin(p)) * 2.6f * mBlend;
    const float walkTilt = std::sin(p * 2) * 0.03f * mBlend;
    const float walkSX = 1 - std::cos(p * 2) * 0.02f * mBlend;
    const float walkSY = 1 + std::cos(p * 2) * 0.025f * mBlend;

    const float runAir = std::pow(std::max(0.0f, std::sin(2 * kPi * u + 0.08f)), 1.15f) * 13.5f;
    const float stretchWave = std::cos(2 * kPi * (u - 0.22f));
    const float runSX = 1 + 0.11f * stretchWave;
    const float runSY = 1 - 0.075f * stretchWave;
    const float runTilt = -0.14f * std::cos(2 * kPi * (u - 0.02f));
    const float runArch = std::max(0.0f, -stretchWave) * 5.5f;
    const float runLift = 37.5f + runAir - std::max(0.0f, -stretchWave) * 3.5f;
    switch (pose.pose) {
        case RoamPose::stand:
        case RoamPose::sit:
        case RoamPose::peek:
        case RoamPose::curl:
        case RoamPose::sign: {
            const float breath = std::sin(t * 2.2f);
            lift = baseLift + breath * 0.6f;
            scaleY = 1 + breath * 0.02f;
            scaleX = 1 - breath * 0.015f;
            break;
        }
        case RoamPose::walk:
        case RoamPose::run:
            lift = walkLift + (runLift - walkLift) * rBlend;
            tilt = walkTilt + (runTilt - walkTilt) * rBlend;
            scaleX = walkSX + (runSX - walkSX) * rBlend;
            scaleY = walkSY + (runSY - walkSY) * rBlend;
            arch = runArch * rBlend;
            airLift = runAir * rBlend;
            earPin = (0.26f + 0.06f * stretchWave) * rBlend;
            break;
        case RoamPose::crouch: {
            const float e = cProg * cProg * (3 - 2 * cProg);
            lift = baseLift - 9.0f * e;
            scaleX = 1 + 0.11f * e;
            scaleY = 1 - 0.15f * e;
            tilt = 0.06f * e;
            break;
        }
        case RoamPose::air:
            tilt = (pose.air - 0.45f) * 0.62f;
            scaleX = 1.12f;
            scaleY = 0.90f;
            lift = 42.0f;
            earPin = 0.18f;
            break;
        case RoamPose::land:
            if (pose.skidding) {
                const float e = std::sin(kPi * std::pow(lProg, 0.75f));
                tilt = -0.18f * e;
                lift = baseLift - 6.5f * e;
                scaleX = 1 + 0.08f * e;
                scaleY = 1 - 0.10f * e;
                earPin = 0.22f * e;
            } else {
                const float sq = std::sin(kPi * std::min(1.0f, lProg * 1.45f)) * (1 - lProg * 0.55f);
                lift = baseLift - 7.5f * sq;
                scaleX = 1 + 0.12f * sq;
                scaleY = 1 - 0.13f * sq;
            }
            break;
        case RoamPose::stalk:
            lift = 29.0f + std::sin(p * 2) * 0.7f;
            scaleX = 1.07f;
            scaleY = 0.93f;
            tilt = 0.05f;
            earPin = 0.22f;
            break;
        case RoamPose::wiggle:
            lift = 28.0f;
            scaleX = 1.04f;
            scaleY = 0.95f;
            tilt = 0.09f;
            earPin = 0.24f;
            break;
        case RoamPose::climb:
            lift = 28.0f + std::sin(p * 2) * 1.1f;
            scaleX = 1.08f;
            scaleY = 0.94f;
            break;
        case RoamPose::pawShake:
            tilt = -0.04f * std::sin(kPi * pose.shake);
            break;
        case RoamPose::bodyShake: {
            const float env = std::sin(kPi * pose.shake);
            tilt = std::sin(t * 34) * 0.07f * env;
            lift += std::fabs(std::sin(t * 34)) * 1.6f * env;
            break;
        }
        case RoamPose::knockTap:
            tilt = 0.05f * std::sin(kPi * pose.tap);
            break;
        case RoamPose::kick: {
            const KickBodyPose body = kickBody(pose.kickTime);
            tilt = body.tilt;
            lift = baseLift - body.drop;
            scaleX = 1 - 0.03f * body.drop;
            earPin = 0.15f * body.drop / 3;
            break;
        }
    }
    const bool limping = pose.injuries.count(FightInjury::limp) > 0;
    // 腿瘸了：走起来一颠一颠——轮到伤腿那一步不敢踩实，身子往前一栽、往下一沉
    if (limping && (pose.pose == RoamPose::walk || pose.pose == RoamPose::run)) {
        const float hitch = std::pow(std::max(0.0f, std::sin(p)), 3.0f);
        lift -= hitch * 5 * mBlend;
        tilt += hitch * 0.10f * mBlend;
    }
    if (pose.pose != RoamPose::air && pose.pose != RoamPose::climb) {
        drawGroundShadow(ctx, feet.x - 4 * pTurn, ground, (42 + 22 * pTurn) * widthK * scaleX, airLift,
                         0.15f * std::max(0.0f, 1 - pose.sink));
    }
    drawRunEffects(ctx, feet, ground - lift, u, rBlend, pose.skidding, lProg, pose.pose == RoamPose::climb);

    const float bodyH = baseH * scaleY;
    const float halfLen = bodyLen * scaleX;
    const float torsoHalf = halfLen * pTurn + bodyH * 0.86f * widthK * front;
    const Pt center{feet.x - 4 * pTurn, ground - lift};

    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(tilt * pTurn);

    // 圆润饱满 Q 版豆豆躯干：转身时沿纵轴缩短并保留胸腔宽度，绝不压扁
    Path torso;
    if (arch > 0.1f) {
        Path spine;
        spine.move(Pt{-torsoHalf, 0});
        spine.addCurve(Pt{torsoHalf, 0}, Pt{-torsoHalf, -bodyH * 1.32f - arch}, Pt{torsoHalf, -bodyH * 1.32f - arch});
        spine.addCurve(Pt{-torsoHalf, 0}, Pt{torsoHalf, bodyH * 1.28f - arch * 0.65f},
                       Pt{-torsoHalf, bodyH * 1.28f - arch * 0.65f});
        spine.closeSubpath();
        torso = spine;
    } else {
        torso = Path::roundedRectIn(Rect{-torsoHalf, -bodyH, torsoHalf * 2, bodyH * 2}, std::min(bodyH, torsoHalf),
                                    std::min(bodyH, torsoHalf));
    }
    const float spread = rBlend * stretchWave * 2.5f;
    const float chestW = halfLen * 0.92f * pTurn + bodyH * 1.72f * widthK * front;
    const float chestMidX = (halfLen * 0.70f + spread) * pTurn;
    const Rect chestRect{chestMidX - chestW / 2, -bodyH * 0.94f, chestW, bodyH * 1.88f};
    const Path chest = Path::ellipseIn(chestRect);
    const float wiggleX = pose.pose == RoamPose::wiggle ? std::sin(t * 16) * 3.5f : 0;
    const float wiggleUp = pose.pose == RoamPose::wiggle ? 6.5f : 0;
    const float haunchW = halfLen * 1.02f * pTurn + bodyH * 1.82f * widthK * front;
    const float haunchMidX = (-halfLen * 0.55f - spread + wiggleX) * pTurn;
    const Rect haunchRect{haunchMidX - haunchW / 2, -bodyH * 0.90f - arch * 0.4f - wiggleUp, haunchW, bodyH * 1.94f};
    const Path haunch = Path::ellipseIn(haunchRect);
    const std::vector<Path> bodyParts = {torso, chest, haunch};

    // 关节藏在身体内部，保证接缝自然融合（转身过正面时左右对称撑开）
    const Pt shoulder{chestRect.midX() + 1.5f * pTurn, chestRect.midY() + 3};
    const Pt hip{haunchRect.midX() + 1.5f * pTurn, haunchRect.midY() + 2};
    const float groundY = lift / std::max(0.6f, std::cos(tilt * pTurn));
    const float limb = std::sqrt(static_cast<float>(pet ? pet->shape.limbWidth : 1));

    /// 4 拍不滑步步态：支撑期脚掌贴地从 +amp 线性后推到 -amp，摆动期自然抬起前摆
    auto walkStep = [&](Pt joint, float phaseOffset, bool frontLeg, float strideAmp, float liftH) -> LegEnd {
        const float cyc = (p + phaseOffset) / (2 * kPi);
        const float c = cyc - std::floor(cyc);
        const float baseX = joint.x + (frontLeg ? 2.0f : -1.0f);
        if (c < 0.60f) {
            const float s = c / 0.60f;
            const float dx = strideAmp * (1 - 2 * s);
            return LegEnd{Pt{baseX + dx, groundY}, 0};
        } else {
            const float s = (c - 0.60f) / 0.40f;
            const float dx = -strideAmp + 2 * strideAmp * (0.5f - 0.5f * std::cos(kPi * s));
            const float liftY = std::sin(kPi * s) * liftH;
            return LegEnd{Pt{baseX + dx, groundY - liftY}, std::sin(kPi * s) * 0.45f};
        }
    };

    /// 轻快跃动飞奔腿：前腿往前探再蹬后，后腿往后踢再收回肚子底下，前后分区绝不打结交叉
    auto runStep = [&](Pt joint, bool frontLeg, bool nearLeg) -> LegEnd {
        const float vRaw = u + (nearLeg ? 0 : 0.06f);
        const float v = vRaw - std::floor(vRaw);
        if (frontLeg) {
            float dx;
            float liftY;
            float fold;
            if (v < 0.48f) {
                const float s = v / 0.48f;
                dx = 5 + 12 * std::sin(kPi * std::min(1.0f, s * 0.72f));
                liftY = std::sin(kPi * s) * 14;
                fold = std::sin(kPi * s) * 0.35f;
            } else if (v < 0.84f) {
                const float s = (v - 0.48f) / 0.36f;
                dx = 13 - 16 * s;
                liftY = 0;
                fold = 0;
            } else {
                const float s = (v - 0.84f) / 0.16f;
                dx = -3 + 8 * s;
                liftY = std::sin(kPi * 0.5f * s) * 8;
                fold = 0.5f * s;
            }
            return LegEnd{Pt{joint.x + dx, groundY - liftY}, fold};
        } else {
            float dx;
            float liftY;
            float fold;
            if (v < 0.14f) {
                const float s = v / 0.14f;
                dx = -8 - 9 * s;
                liftY = s * 6;
                fold = 0.1f * s;
            } else if (v < 0.52f) {
                const float s = (v - 0.14f) / 0.38f;
                dx = -17 + 7 * s;
                liftY = 6 + std::sin(kPi * s) * 10;
                fold = 0.25f * std::sin(kPi * s);
            } else if (v < 0.68f) {
                const float s = (v - 0.52f) / 0.16f;
                dx = -10 + 15 * s;
                liftY = 6 * (1 - s);
                fold = 0.55f * (1 - s);
            } else {
                const float s = (v - 0.68f) / 0.32f;
                dx = 5 - 13 * s;
                liftY = 0;
                fold = 0;
            }
            return LegEnd{Pt{joint.x + dx, groundY - liftY}, fold};
        }
    };

    // Swift 里是带 where 的 switch：按 case 的先后顺序写成 if 链
    auto legEndAndFold = [&](Pt joint, float offset, bool frontLeg, bool nearLeg) -> LegEnd {
        const RoamPose kind = pose.pose;
        if (kind == RoamPose::air) {
            const float dx = frontLeg ? (nearLeg ? 14.0f : 10.0f) : (nearLeg ? -14.0f : -10.0f);
            return LegEnd{Pt{joint.x + dx, groundY - 6}, 0.15f};
        }
        if (kind == RoamPose::land && pose.skidding) {
            const float dx = frontLeg ? (nearLeg ? 15.0f : 11.0f) : (nearLeg ? 7.0f : 4.0f);
            return LegEnd{Pt{joint.x + dx, groundY}, frontLeg ? 0.0f : 0.2f};
        }
        if (kind == RoamPose::climb) {
            const float c = std::sin(p + offset);
            if (frontLeg) {
                const float reach = 0.5f + 0.5f * c;
                const float liftUp = std::max(0.0f, std::cos(p + offset)) * 5;
                return LegEnd{Pt{joint.x + 10 + reach * 28, groundY - liftUp}, 0};
            }
            return LegEnd{Pt{joint.x - 2 + c * 9, groundY}, 0.8f};
        }
        if (kind == RoamPose::stalk) {
            const float phaseOff = frontLeg ? (nearLeg ? 0 : kPi) : (nearLeg ? 1.5f * kPi : 0.5f * kPi);
            return walkStep(joint, phaseOff, frontLeg, 5.5f, 3.0f);
        }
        if ((kind == RoamPose::walk || kind == RoamPose::run) && frontLeg && nearLeg && limping) {
            // 伤腿缩着悬在半空跟着晃，每走一步只用脚尖轻轻点一下地
            const float tapDown = std::pow(std::max(0.0f, std::sin(p)), 6.0f);
            return LegEnd{Pt{joint.x + 4 + std::sin(p) * 3, groundY - 9 + tapDown * 7}, 0.55f * (1 - tapDown)};
        }
        if (kind == RoamPose::walk || kind == RoamPose::run) {
            const float phaseOff = frontLeg ? (nearLeg ? 0 : kPi) : (nearLeg ? 1.5f * kPi : 0.5f * kPi);
            const LegEnd w = walkStep(joint, phaseOff, frontLeg, 9.5f * mBlend, 7.5f * mBlend);
            if (rBlend < 0.01f) return w;
            const LegEnd r = runStep(joint, frontLeg, nearLeg);
            const float ex = w.end.x + (r.end.x - w.end.x) * rBlend;
            const float ey = w.end.y + (r.end.y - w.end.y) * rBlend;
            return LegEnd{Pt{ex, ey}, w.fold + (r.fold - w.fold) * rBlend};
        }
        if (kind == RoamPose::stand && frontLeg && nearLeg && limping) {
            // 站着也不敢踩实：伤腿微微抬着
            return LegEnd{Pt{joint.x + 6, groundY - 5}, 0.4f};
        }
        if (kind == RoamPose::kick && frontLeg && nearLeg) {
            return kickLegEnd(joint, groundY, pose.kickTime, pose.kickAngle);
        }
        if (kind == RoamPose::knockTap && frontLeg && nearLeg) {
            const float reach = std::sin(kPi * pose.tap);
            const float raise = std::max(0.0f, std::sin(kPi * std::min(1.0f, pose.tap * 2)));
            return LegEnd{Pt{joint.x + 5 + 32 * reach, groundY - 9 * raise}, 0.5f * raise};
        }
        if (kind == RoamPose::pawShake && frontLeg && nearLeg) {
            const float env = std::sin(kPi * std::min(1.0f, pose.shake * 1.15f));
            const float flick = std::sin(t * 42) * env;
            return LegEnd{Pt{joint.x + 9 + flick * 4, groundY - 20 * env + std::cos(t * 42) * 2 * env}, 0.75f * env};
        }
        const float dx = frontLeg ? (nearLeg ? 3.5f : 0.5f) : (nearLeg ? -1.5f : -4.5f);
        return LegEnd{Pt{joint.x + dx, groundY}, 0};
    };

    /// Q 版圆润小短腿 + 无接缝小面包爪
    auto leg = [&](Pt joint, Pt end, bool isFront, float fold) -> WalkerLimb {
        const Pt mid{(joint.x + end.x) / 2, (joint.y + end.y) / 2};
        const float bend = (isFront ? 2.5f + 8 * fold : -6 - 7 * fold) * pTurn;
        const Pt control{mid.x + bend, mid.y};
        const float w0 = (isFront ? 14.5f : 16.5f) * limb, w1 = 10.2f * limb;
        const Path path = taperedLimb(joint, control, Pt{end.x, end.y - 3.2f}, w0, w1);
        const float pw = 13.0f * limb;
        const Path paw = Path::ellipseIn(Rect{end.x - pw * (0.50f - 0.10f * pTurn), end.y - 7.5f, pw, 8.2f});
        return WalkerLimb{path, paw};
    };

    auto fillLeg = [&](const WalkerLimb& l, float shade) {
        ctx.setFillColor(HexColor::mix(pal.legs, kBlack, shade));
        ctx.addPath(l.limb);
        ctx.fillPath();
        const Color paws = pose.pawSnow > 0.01f ? HexColor::mix(pal.paws, kWhite, pose.pawSnow * 0.75f) : pal.paws;
        ctx.setFillColor(HexColor::mix(paws, kBlack, shade));
        ctx.addPath(l.paw);
        ctx.fillPath();
    };

    auto makeLeg = [&](Pt joint, Pt top, float offset, bool isFront, bool nearLeg, float depthLift) -> WalkerLimb {
        const LegEnd target = legEndAndFold(joint, offset, isFront, nearLeg);
        const float endX = joint.x + (target.end.x - joint.x) * pTurn;
        return leg(top, Pt{endX, target.end.y - depthLift}, isFront, target.fold);
    };
    const Pt nearFrontJoint{shoulder.x * pTurn + 9.5f * widthK * front, shoulder.y};
    const Pt farFrontJoint{(shoulder.x - 4) * pTurn - 9.5f * widthK * front, shoulder.y};
    const Pt nearHindJoint{hip.x * pTurn + 14.0f * widthK * front, hip.y};
    const Pt farHindJoint{(hip.x + 4) * pTurn - 14.0f * widthK * front, hip.y};

    const WalkerLimb farFront =
        makeLeg(farFrontJoint, Pt{farFrontJoint.x, farFrontJoint.y - 2 * pTurn}, kPi, true, false, 0);
    const WalkerLimb farHind =
        makeLeg(farHindJoint, Pt{farHindJoint.x, farHindJoint.y - 2 * pTurn}, 0, false, false, 2.5f * front);
    fillLeg(farHind, 0.16f * pTurn + 0.12f * front);
    strokeOuterOutline(ctx, {farHind.limb, farHind.paw}, pal.outline, 1.4f, bodyParts);
    fillLeg(farFront, 0.16f * pTurn);
    strokeOuterOutline(ctx, {farFront.limb, farFront.paw}, pal.outline, 1.4f, bodyParts);

    // 流动 S 形小尾巴：走路翘起轻摆，跑步往后拉出柔和波浪，转身过正面时对称躲在身后
    const bool hunting = pose.pose == RoamPose::stalk || pose.pose == RoamPose::wiggle;
    const float shakeEnv = pose.pose == RoamPose::bodyShake ? std::sin(kPi * pose.shake) : 0;
    const float sway = hunting ? std::sin(t * 18) * 6.5f
                               : std::sin(t * 3.0f + p * 0.45f) * 5.5f + std::sin(t * 34 - 1.2f) * 8.5f * shakeEnv;
    const Pt tailRoot{(-halfLen * 0.90f + wiggleX) * pTurn, -bodyH * 0.28f - wiggleUp};
    const float tailUp =
        pose.pose == RoamPose::air ? 0.45f : (hunting ? 0.25f : (pose.pose == RoamPose::climb ? 0.1f : 1.0f));
    const float w1 = std::sin(p - 0.5f) * 6.0f;
    const float w2 = std::sin(p - 1.6f) * 8.0f;
    const Pt standTip{(-halfLen - 17) * pTurn + sway * (0.18f + 0.17f * pTurn),
                      -bodyH - (27 + 4 * front) * tailUp + sway * 0.3f};
    const Pt standC1{tailRoot.x - 16 * pTurn, tailRoot.y + 4};
    const Pt standC2{standTip.x - 9 * pTurn + sway * pTurn, standTip.y + 14};
    const Pt runTip{(-halfLen - 34) * pTurn, -bodyH * (0.72f + 0.55f * front) + w2};
    const Pt runC1{tailRoot.x - 13 * pTurn, tailRoot.y - 5 - w1 * 0.5f};
    const Pt runC2{runTip.x + 15 * pTurn, runTip.y - w2 * 0.65f};
    auto lerpPt = [](Pt a, Pt b, float k) { return Pt{a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k}; };
    const Pt tailTip = lerpPt(standTip, runTip, rBlend);
    const Pt tailC1 = lerpPt(standC1, runC1, rBlend), tailC2 = lerpPt(standC2, runC2, rBlend);
    Path tail;
    tail.move(tailRoot);
    tail.addCurve(tailTip, tailC1, tailC2);
    const float tailW = 9.0f * static_cast<float>(pet ? pet->shape.tailWidth : 1);
    const Path tailShape = tail.strokedOutline(StrokeStyle{tailW, LineCap::Round, LineJoin::Round, 10});
    ctx.setFillColor(pal.tail);
    ctx.addPath(tailShape);
    ctx.fillPath();
    drawTailBands(ctx, tailShape, tailRoot, tailC1, tailC2, tailTip, pal.tailBand);

    // 近侧两条腿：先画，身体盖住腿的上端，接缝融进身体
    if (pose.pose == RoamPose::kick) {
        drawKickSwoosh(ctx, shoulder, groundY, pose.kickTime, pose.kickAngle);
    }
    const WalkerLimb nearHind = makeLeg(nearHindJoint, nearHindJoint, kPi, false, true, 2.5f * front);
    const WalkerLimb nearFront = makeLeg(nearFrontJoint, nearFrontJoint, 0, true, true, 3.0f * front);
    fillLeg(nearHind, 0.12f * front);
    fillLeg(nearFront, 0);

    // 身体（三块合起来填色，花纹裁在里面）
    Path body;
    for (const Path& part : bodyParts) body.addPath(part);
    ctx.setFillColor(pal.body);
    ctx.addPath(body);
    ctx.fillPath();
    ctx.saveGState();
    ctx.addPath(body);
    ctx.clip();
    if (pal.back) {
        // 双色：背上一大块，胸口和肚皮留白
        ctx.setFillColor(*pal.back);
        const float backW = halfLen * 2.0f * pTurn + torsoHalf * 2.1f * front;
        const float backMidX = -halfLen * 0.25f * pTurn;
        ctx.fillEllipse(Rect{backMidX - backW / 2, -bodyH * 1.6f, backW, bodyH * 2.15f});
    }
    if (pal.calico) {
        ctx.setFillColor(*pal.calico);
        const float calW = halfLen * 0.8f * pTurn + torsoHalf * 0.72f * front;
        const float calMidX = halfLen * 0.2f * pTurn;
        ctx.fillEllipse(Rect{calMidX - calW / 2, -bodyH * 1.3f, calW, bodyH * 1.2f});
    }
    if (pal.belly) {
        ctx.setFillColor(*pal.belly);
        const float belW = halfLen * 1.9f * pTurn + torsoHalf * 1.55f * front;
        const float belMidX = halfLen * 0.20f * pTurn;
        ctx.fillEllipse(Rect{belMidX - belW / 2, bodyH * 0.15f, belW, bodyH * 1.4f});
        // 胸口白围兜：和下巴的白连成一片，同键盘前正脸猫的奶白胸口
        const float bibW = chestW * 0.78f;
        const float bibMidX = (chestRect.midX() + chestW * 0.30f) * pTurn;
        ctx.fillEllipse(Rect{bibMidX - bibW / 2, -bodyH * 0.70f, bibW, bodyH * 1.9f});
    }
    if (pal.stripe) {
        ctx.setStrokeColor(*pal.stripe);
        ctx.setLineWidth(3);
        ctx.setLineCap(LineCap::Round);
        for (int i = 0; i < 4; ++i) {
            const float sideX = -halfLen * 0.55f + static_cast<float>(i) * halfLen * 0.36f;
            const float frontX = (-0.60f + static_cast<float>(i) * 0.40f) * torsoHalf;
            const float x = sideX * pTurn + frontX * front;
            ctx.move(Pt{x - 2 * pTurn, -bodyH - 1});
            ctx.addQuadCurve(Pt{x + 3 * pTurn, -bodyH * 0.15f}, Pt{x + 4 * pTurn, -bodyH * 0.7f});
        }
        ctx.strokePath();
    }
    if (pet && pet->shape.wavyCoat) {
        ctx.setStrokeColor(pal.outline.withAlpha(0.3f));
        ctx.setLineWidth(1.1f);
        const Pt waves[] = {{-0.5f, -0.3f}, {-0.1f, 0.1f}, {0.3f, -0.4f}, {0.45f, 0.25f}, {-0.4f, 0.35f}};
        for (const Pt& w : waves) {
            const Pt c{w.x * torsoHalf, w.y * bodyH};
            ctx.move(Pt{c.x - 5, c.y});
            ctx.addQuadCurve(c, Pt{c.x - 2.5f, c.y - 2.6f});
            ctx.addQuadCurve(Pt{c.x + 5, c.y}, Pt{c.x + 2.5f, c.y + 2.6f});
        }
        ctx.strokePath();
    }
    ctx.restoreGState();
    // 只描身体 + 近侧腿合起来的外轮廓：腿和身体之间没有接缝线
    std::vector<Path> outer = bodyParts;
    outer.insert(outer.end(), {tailShape, nearHind.limb, nearHind.paw, nearFront.limb, nearFront.paw});
    strokeOuterOutline(ctx, outer, pal.outline, 1.5f);
    // 爪子上的两道趾缝
    ctx.setStrokeColor(pal.outline.withAlpha(0.55f));
    ctx.setLineWidth(0.9f);
    for (const WalkerLimb* l : {&nearHind, &nearFront}) {
        const Rect r = l->paw.bounds();
        for (float dx : {0.38f + 0.02f * front, 0.62f - 0.02f * front}) {
            ctx.move(Pt{r.minX() + r.width * dx + 1 * pTurn, r.maxY() - 0.5f});
            ctx.addLine(Pt{r.minX() + r.width * dx + 1 * pTurn, r.maxY() - 3.5f});
        }
    }
    ctx.strokePath();
    if (limping) drawLegBandage(ctx, nearFront, pal.outline);

    // 头：Q 版 3/4 大头，转身时头领着身子先转过正面
    const float nod = (pose.pose == RoamPose::walk ? -std::sin(p * 2) * 1.1f * mBlend : 0) +
                      rBlend * (-std::sin(2 * kPi * u) * 1.8f);
    Pt baseHeadCenter;
    if (hunting || pose.pose == RoamPose::climb) {
        baseHeadCenter = Pt{halfLen * 0.72f + 12, -bodyH - 8};
    } else {
        const Pt baseHead{halfLen * 0.68f + 8, -bodyH - 16 + nod};
        const Pt runHead{halfLen * 0.74f + 10, -bodyH - 13 - arch * 0.25f + nod};
        baseHeadCenter = lerpPt(baseHead, runHead, rBlend);
    }
    const Pt headCenter{baseHeadCenter.x * pTurn, baseHeadCenter.y - 1.5f * front};
    const float r = walkerHeadRadius();
    const float chinY = headCenter.y + walkerChinDrop(r) + (pose.pose == RoamPose::crouch ? 2.0f : 0);
    const float frontY = std::min(chestRect.maxY() - 9.0f, chinY + 3.5f);
    const float ny = std::max(-0.92f, std::min(0.92f, (frontY - chestRect.midY()) / (chestRect.height * 0.5f)));
    const float frontX = chestRect.midX() + (chestRect.width * 0.5f) * std::sqrt(1 - ny * ny) - 0.5f * pTurn;
    const float backY = frontY - (frontY - std::max(chestRect.minY() + 2.5f, frontY - 12.5f)) * pTurn;
    const Pt neckBack{chestRect.minX() - 0.5f * pTurn, backY};
    const Pt neckFront{frontX, frontY};
    const Pt neckControl{neckBack.x * (0.5f - 0.08f * pTurn) + neckFront.x * (0.5f + 0.08f * pTurn),
                         neckFront.y + 4.5f + 2.5f * front};
    const float flutter = std::sin(t * (5 + rBlend * 8)) * (2 + rBlend * 4);
    const float tailXOffset = (-12 - rBlend * 14) * pTurn;
    const float tailCtrlXOffset = (-6 - rBlend * 5) * pTurn;
    const float tailAnchorX = neckBack.x * pTurn;
    const Pt scarfTailEnd{tailAnchorX + tailXOffset, neckBack.y + 14 - rBlend * 7 + flutter};
    const Pt scarfTailControl{tailAnchorX + tailCtrlXOffset, neckBack.y + 9};
    drawWalkerNeckAccessory(ctx, neckBack, neckFront, neckControl, 0.50f + 0.34f * pTurn, 0.50f - 0.28f * pTurn,
                            scarfTailEnd, scarfTailControl, pose, rBlend, mBlend,
                            pose.pose == RoamPose::climb ? 0.55f : 0);
    const Affine bodyCTM = ctx.ctm();
    const bool isStanding = pose.pose == RoamPose::stand;
    const float danceBob = isStanding ? (pose.musicBeat ? std::fabs(std::sin(*pose.musicBeat)) * 2.2f : 0) : 0;
    const float danceTilt = isStanding ? (pose.musicBeat ? std::sin(*pose.musicBeat) * 0.13f : 0) : 0;
    const float petTilt = isStanding && pose.petting > 0.05f ? std::sin(pose.time * 7) * 0.08f * pose.petting : 0;
    ctx.saveGState();
    ctx.translateBy(headCenter.x, headCenter.y - danceBob);
    const float headCounter = (rBlend > 0.05f || hunting || pose.skidding) ? -tilt * 0.72f * pTurn : 0;
    ctx.rotate(headCounter + std::sin(t * 34 + 0.7f) * 0.28f * shakeEnv + danceTilt + petTilt);
    drawWalkerHead(ctx, Pt{0, 0}, pose, pal, pose.pose == RoamPose::crouch, earPin,
                   pose.skidding || (pose.pose == RoamPose::kick && kickFocused(pose.kickTime)) || pose.petting > 0.1f,
                   headYaw, 0, bodyParts, bodyCTM);
    ctx.restoreGState();
    if (shakeEnv > 0.05f) {
        drawShakeLines(ctx, headCenter, Size{halfLen, bodyH}, shakeEnv, pal.outline);
    }
    if (pose.pose == RoamPose::kick) {
        drawKickImpact(ctx, shoulder, groundY, pose.kickTime, pose.kickAngle);
    }
    ctx.restoreGState();
}

/// 奔跑烟尘、速度微风线与急刹滑行小烟团
inline void CatRenderer::drawRunEffects(Canvas& ctx, Pt feet, float centerY, float u, float runBlend, bool skidding,
                                        float landProgress, bool isClimb) {
    if (isClimb) return;
    ctx.saveGState();
    if (runBlend > 0.35f) {
        const float alpha = std::min(1.0f, (runBlend - 0.35f) / 0.65f);
        for (int i = 0; i < 3; ++i) {
            const float local = std::fmod(u + static_cast<float>(i) * 0.33f, 1.0f);
            const float a = std::sin(local * kPi) * 0.55f * alpha;
            if (!(a > 0.03f)) continue;
            const float x = feet.x - 26 - local * 28;
            const float y = feet.y - 4 - local * 10 - static_cast<float>(i % 2) * 3;
            const float r = 3.2f + local * 3.8f;
            ctx.setFillColor(Color::white(0.99f, a));
            ctx.fillEllipse(Rect{x - r, y - r * 0.85f, r * 2, r * 1.7f});
            ctx.setStrokeColor(rgb(0xB8C0CE, a * 0.45f));
            ctx.setLineWidth(0.9f);
            ctx.strokeEllipse(Rect{x - r, y - r * 0.85f, r * 2, r * 1.7f});
        }
        if (runBlend > 0.60f) {
            const float wAlpha = std::min(1.0f, (runBlend - 0.60f) / 0.40f) * 0.42f;
            ctx.setStrokeColor(Color::white(1, wAlpha));
            ctx.setLineWidth(1.6f);
            ctx.setLineCap(LineCap::Round);
            struct Breeze {
                float dy, len, phaseOff;
            };
            for (const Breeze& b : {Breeze{-34.0f, 22.0f, 0.0f}, Breeze{-14.0f, 17.0f, 0.4f}}) {
                const float s = std::fmod(u + b.phaseOff, 1.0f);
                const float x0 = feet.x - 42 - s * 16;
                const float y0 = centerY + b.dy;
                ctx.move(Pt{x0, y0});
                ctx.addLine(Pt{x0 - b.len, y0});
            }
            ctx.strokePath();
        }
    }
    if (skidding && landProgress > 0.02f) {
        const float fade = std::sin(kPi * std::min(1.0f, landProgress));
        for (int i = 0; i < 4; ++i) {
            const float fi = static_cast<float>(i);
            const float x = feet.x + 20 + fi * 6 + landProgress * (8 + fi * 3);
            const float y = feet.y - 3 - fi * 3.5f - landProgress * 6;
            const float r = (3.5f + fi * 0.8f) * (0.7f + landProgress * 0.7f);
            ctx.setFillColor(Color::white(0.99f, 0.65f * fade));
            ctx.fillEllipse(Rect{x - r, y - r * 0.85f, r * 2, r * 1.7f});
            ctx.setStrokeColor(rgb(0xB8C0CE, 0.35f * fade));
            ctx.setLineWidth(0.9f);
            ctx.strokeEllipse(Rect{x - r, y - r * 0.85f, r * 2, r * 1.7f});
        }
    }
    ctx.restoreGState();
}

/// 甩身子的漫画速度线：头两侧、背上几道短弧，表示甩得很快
/// - body: 半身长 × 身体半高（身体坐标）
inline void CatRenderer::drawShakeLines(Canvas& ctx, Pt head, Size body, float env, const Color& color) {
    ctx.saveGState();
    ctx.setStrokeColor(color.withAlpha(0.6f * env));
    ctx.setLineWidth(1.6f);
    ctx.setLineCap(LineCap::Round);
    auto arc = [&](Pt center, float radius, float lower, float upper) {
        ctx.addArc(center, radius, lower, upper, false);
        ctx.strokePath();
    };
    arc(head, 36, -0.5f, 0.2f);                // 头前面
    arc(head, 43, -0.4f, 0.1f);
    arc(head, 38, kPi + 0.45f, kPi + 0.95f);  // 头后上方
    arc(Pt{-body.width * 0.3f, 0}, body.height + 11, -kPi * 0.74f, -kPi * 0.54f);  // 背上
    ctx.restoreGState();
}

inline float CatRenderer::walkerHeadRadius() {
    const float hs = static_cast<float>(pet ? pet->shape.headSize : 1);
    return 30.5f * hs * std::sqrt(static_cast<float>(pet ? pet->shape.headWidth : 1));
}

/// 宽扁圆头（侧脸的德文楔形头另画）
inline Path CatRenderer::walkerSkullPath(float r) {
    const float w = r * walkerHeadHalfWidth, top = -r * walkerHeadHalfHeight, chin = r * walkerHeadHalfHeight;
    const float cheekY = r * 0.10f;
    Path p;
    p.move(Pt{0, top});
    p.addCurve(Pt{w, cheekY}, Pt{r * 0.66f, top}, Pt{w, -r * 0.46f});
    p.addCurve(Pt{0, chin}, Pt{w, r * 0.52f}, Pt{r * 0.60f, chin});
    p.addCurve(Pt{-w, cheekY}, Pt{-r * 0.60f, chin}, Pt{-w, r * 0.52f});
    p.addCurve(Pt{0, top}, Pt{-w, -r * 0.46f}, Pt{-r * 0.66f, top});
    p.closeSubpath();
    return p;
}

/// 头心到下巴的距离：项圈 / 围巾贴着下巴画
inline float CatRenderer::walkerChinDrop(float r) {
    return r * (pet && pet->shape.headShape == PetSpec::HeadShape::wedge ? 0.94f : walkerHeadHalfHeight);
}

/// 白嘴套：用正脸猫同一块白斑（额头一道细白线往下张开到嘴和下巴），3/4 侧脸时远侧压窄
inline Path CatRenderer::walkerMuzzlePath(float r, float faceX, float yaw) {
    const float k = r * deskToWalkerHead;
    Path p;
    const std::vector<Pt>& mask = pet && pet->whiteFace == true ? whiteFaceMask : cuteMuzzle;
    for (size_t i = 0; i < mask.size(); ++i) {
        const Pt pt = mask[i];
        const float squeeze = pt.x * yaw > 0 ? 1 - 0.25f * std::fabs(yaw) : 1;
        const Pt q{faceX + pt.x * k * squeeze, pt.y * k};
        if (i == 0) {
            p.move(q);
        } else {
            p.addLine(q);
        }
    }
    p.closeSubpath();
    return p;
}

/// 长毛猫两颊的蓬毛（同正脸猫的 drawCheekFluff）：填身体色，并进头的外轮廓一起描边。
/// 楔形头脸颊往下收得急，蓬毛贴不住，不加
inline std::vector<Path> CatRenderer::walkerCheekFluff(float r) {
    if (!(pet && pet->shape.fluffy) || (pet && pet->shape.headShape == PetSpec::HeadShape::wedge)) return {};
    const float k = r * deskToWalkerHead, w = r * walkerHeadHalfWidth, cheekY = r * 0.10f;
    const std::vector<Pt> edge = {Pt{-3, -9}, Pt{6, -3}, Pt{1, 1},  Pt{8, 6},
                                  Pt{1, 9},   Pt{5, 15}, Pt{-5, 16}, Pt{-9, 4}};
    std::vector<Path> out;
    for (float side : {-1.0f, 1.0f}) {
        Path p;
        std::vector<Pt> pts;
        for (const Pt& e : edge) pts.push_back(Pt{side * (w + e.x * k), cheekY + e.y * k});
        p.addLines(pts);
        p.closeSubpath();
        out.push_back(p);
    }
    return out;
}

/// 漫游小猫脖子上的项圈 / 围巾：在身体坐标系下绕过脖子与上胸，画在头之前让圆脸自然压住上沿，铃铛垂在胸前
inline void CatRenderer::drawWalkerNeckAccessory(Canvas& ctx, Pt back, Pt front, Pt control, float bellT, float tailT,
                                                 Pt tailEnd, Pt tailControl, const WalkerPose& pose, float rBlend,
                                                 float mBlend, float bellAngleBias) {
    const CatAccessory accessory = walkerLook().accessory;
    if (!(accessory == CatAccessory::bell || accessory == CatAccessory::scarf)) return;
    const float scale = std::max(0.84f, std::min(1.06f, static_cast<float>(pet ? pet->shape.headSize : 1)));

    auto quadPt = [&](float t) {
        const float u = 1 - t;
        return Pt{u * u * back.x + 2 * u * t * control.x + t * t * front.x,
                  u * u * back.y + 2 * u * t * control.y + t * t * front.y};
    };

    ctx.saveGState();
    ctx.setLineCap(LineCap::Round);

    if (accessory == CatAccessory::scarf) {
        const Pt tailStart = quadPt(tailT);
        ctx.setStrokeColor(rgb(0xA83232));
        ctx.setLineWidth(7.4f * scale);
        ctx.move(tailStart);
        ctx.addQuadCurve(tailEnd, tailControl);
        ctx.strokePath();

        ctx.setStrokeColor(rgb(0xD94848));
        ctx.setLineWidth(6.2f * scale);
        ctx.move(tailStart);
        ctx.addQuadCurve(tailEnd, tailControl);
        ctx.strokePath();

        const float dx = tailEnd.x - tailControl.x;
        const float dy = tailEnd.y - tailControl.y;
        const float len = std::max(0.001f, std::hypot(dx, dy));
        const float tx = dx / len, ty = dy / len;
        const float nx = -ty * 2.4f * scale, ny = tx * 2.4f * scale;
        ctx.setStrokeColor(rgb(0xF6EBDD));
        ctx.setLineWidth(1.9f * scale);
        ctx.setLineCap(LineCap::Butt);
        for (float backOff : {2.5f * scale, 6.0f * scale}) {
            const Pt c{tailEnd.x - tx * backOff, tailEnd.y - ty * backOff};
            ctx.move(Pt{c.x - nx, c.y - ny});
            ctx.addLine(Pt{c.x + nx, c.y + ny});
        }
        ctx.strokePath();
        ctx.setLineCap(LineCap::Round);

        ctx.setStrokeColor(rgb(0xA83232));
        ctx.setLineWidth(7.2f * scale);
        ctx.move(back);
        ctx.addQuadCurve(front, control);
        ctx.strokePath();

        ctx.setStrokeColor(rgb(0xD94848));
        ctx.setLineWidth(5.8f * scale);
        ctx.move(back);
        ctx.addQuadCurve(front, control);
        ctx.strokePath();
    } else {
        ctx.setStrokeColor(rgb(0x8E2333));
        ctx.setLineWidth(4.4f * scale);
        ctx.move(back);
        ctx.addQuadCurve(front, control);
        ctx.strokePath();

        ctx.setStrokeColor(rgb(0xC0394B));
        ctx.setLineWidth(3.2f * scale);
        ctx.move(back);
        ctx.addQuadCurve(front, control);
        ctx.strokePath();

        const Pt anchor = quadPt(bellT);
        const Pt pivot{anchor.x, anchor.y + 1.2f * scale};
        const float walkSwing = std::sin(pose.phase * 2 - 0.5f) * 0.12f * mBlend * (1 - rBlend);
        const float runSwing = (-0.26f + std::sin(pose.phase - 0.4f) * 0.16f) * rBlend;
        const float skidSwing = pose.skidding ? 0.24f : 0;
        const float shakeSwing =
            pose.pose == RoamPose::bodyShake ? std::sin(pose.time * 34) * 0.32f * std::sin(kPi * pose.shake) : 0;
        const float swing =
            std::max(-0.75f, std::min(0.75f, walkSwing + runSwing + skidSwing + shakeSwing + bellAngleBias));

        ctx.translateBy(pivot.x, pivot.y);
        ctx.rotate(swing);

        ctx.setStrokeColor(rgb(0xB7811A));
        ctx.setLineWidth(0.9f * scale);
        ctx.strokeEllipse(Rect{-1.1f * scale, -0.7f * scale, 2.2f * scale, 2.2f * scale});

        const float br = 3.3f * scale;
        const Rect bell{-br, 1.0f * scale, br * 2, br * 2};
        const std::vector<GradientStop> colors = {{0, rgb(0xFFE89A)}, {0.55f, rgb(0xF2B630)}, {1, rgb(0xB7811A)}};
        ctx.saveGState();
        ctx.addEllipse(bell);
        ctx.clip();
        ctx.drawRadialGradient(colors, Pt{-0.35f * br, 1.0f * scale + 0.65f * br}, 0.3f * scale,
                               Pt{0, 1.0f * scale + br}, br + 0.8f * scale);
        ctx.restoreGState();

        ctx.setStrokeColor(rgb(0x8E6312));
        ctx.setLineWidth(0.75f * scale);
        ctx.strokeEllipse(bell);

        const float slitY = 1.0f * scale + br * 1.28f;
        ctx.setStrokeColor(rgb(0x6E4A0C));
        ctx.setLineWidth(0.95f * scale);
        ctx.move(Pt{-1.65f * scale, slitY});
        ctx.addLine(Pt{1.65f * scale, slitY});
        ctx.strokePath();
        ctx.setFillColor(rgb(0x6E4A0C));
        ctx.fillEllipse(Rect{-0.75f * scale, slitY - 0.1f * scale, 1.5f * scale, 1.5f * scale});
    }
    ctx.restoreGState();
}

/// 3/4 视角 Q 版大头：圆润饱满无凸出嘴筒，看得见两只大眼睛、粉鼻子、ω 嘴与两只耳朵
/// - fuse: 头要和哪些身体部件融为一体（在 fuseCTM 那个坐标系下）：头的轮廓线不画在它们上面
inline void CatRenderer::drawWalkerHead(Canvas& ctx, Pt center, const WalkerPose& pose, const WalkerPalette& pal,
                                        bool lookDown, float earPin, bool squint, float yaw, float chewOpen,
                                        const std::vector<Path>& fuse, const Affine& fuseCTM) {
    using catrenderer_detail::kBlack;
    using catrenderer_detail::kWhite;
    const float s = std::max(-1.0f, std::min(1.0f, yaw));
    const float a = std::fabs(s);
    const float r = walkerHeadRadius();
    const float faceX = r * 0.28f * s;
    const float earSize = static_cast<float>(pet ? pet->shape.earSize : 1);
    const float flare = static_cast<float>(pet ? pet->shape.earFlare : 0);
    const PetSpec::EarStyle earStyle = pet ? pet->shape.earStyle : PetSpec::EarStyle::pointed;
    const bool folded = earStyle == PetSpec::EarStyle::folded;
    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(lookDown ? 0.22f : 0);
    // fuseCTM.concatenating(ctx.ctm.inverted())：身体坐标 → 设备 → 头的局部坐标（CGAffineTransform 求不了逆时原样返回）
    Affine inverse = ctx.ctm();
    if (!ctx.ctm().inverted(inverse)) inverse = ctx.ctm();
    const Affine toLocal = Affine::concat(fuseCTM, inverse);
    std::vector<Path> fuseLocal;
    for (const Path& part : fuse) fuseLocal.push_back(part.transformed(toLocal));

    /// 连续 2.5D 耳朵：从正脸对称双耳平滑过渡到 3/4 近大远小双耳
    auto ear = [&](float side) -> Path {
        const float tFar = std::max(0.0f, side * s);
        const float tNear = std::max(0.0f, -side * s);
        const float frontWeight = 1 - a;
        const float frontLen =
            r * 0.85f * earSize * (folded ? 0.45f : (earStyle == PetSpec::EarStyle::round ? 0.78f : 1.0f));
        const float sideLen =
            r * 0.88f * earSize * (folded ? 0.48f : (earStyle == PetSpec::EarStyle::round ? 0.78f : 1.0f));
        const float len = frontLen * frontWeight + sideLen * a;

        const float frontAng = side * (0.40f + flare * 0.80f) + (folded ? side * 0.75f : 0);
        const float farAng = side * (0.28f + flare * 0.55f) - s * earPin * 0.85f + (folded ? side * 0.55f : 0);
        const float nearAng = side * (0.28f + flare * 0.65f) - s * earPin * 0.95f + (folded ? side * 0.55f : 0);
        const float ang = frontAng * frontWeight + farAng * tFar + nearAng * tNear;

        const float swFar = std::sqrt(earSize) * 0.86f;
        const float swNear = std::sqrt(earSize);
        const Pt fb1{side * r * 0.82f, -r * 0.38f};
        const Pt fb2{side * r * 0.20f, -r * 0.79f};
        const Pt farB2{side * r * 0.08f, -r * 0.72f};
        const Pt farB1{farB2.x + side * r * 0.62f * swFar, -r * 0.54f};
        const Pt nearB1{side * r * 0.80f, -r * 0.42f};
        const Pt nearB2{nearB1.x - side * r * 0.66f * swNear, -r * 0.77f};

        const Pt b1{fb1.x * frontWeight + farB1.x * tFar + nearB1.x * tNear,
                    fb1.y * frontWeight + farB1.y * tFar + nearB1.y * tNear};
        const Pt b2{fb2.x * frontWeight + farB2.x * tFar + nearB2.x * tNear,
                    fb2.y * frontWeight + farB2.y * tFar + nearB2.y * tNear};
        const Pt mid{(b1.x + b2.x) / 2, (b1.y + b2.y) / 2};
        const Pt tip{mid.x + std::sin(ang) * len, mid.y - std::cos(ang) * len};
        Path path;
        path.move(b1);
        const float roundness = earStyle == PetSpec::EarStyle::round ? 5.0f : 2.0f;
        path.addQuadCurve(tip, Pt{(b1.x + tip.x) / 2 + roundness * side, (b1.y + tip.y) / 2});
        path.addQuadCurve(b2, Pt{(b2.x + tip.x) / 2 - (roundness + 1) * side, (b2.y + tip.y) / 2});
        path.closeSubpath();
        const float shade = 0.14f * tFar;
        const Color color = shade > 0.005f ? HexColor::mix(pal.ears, kBlack, shade) : pal.ears;
        ctx.setFillColor(color);
        ctx.addPath(path);
        ctx.fillPath();
        if (pal.earInner && !folded) {
            const Color inner = *pal.earInner;
            const Pt i1{b1.x + (tip.x - b1.x) * 0.22f - 2 * side, b1.y + (tip.y - b1.y) * 0.22f};
            const Pt i2{b2.x + (tip.x - b2.x) * 0.22f + 2 * side, b2.y + (tip.y - b2.y) * 0.22f};
            const Pt it{mid.x + (tip.x - mid.x) * 0.78f, mid.y + (tip.y - mid.y) * 0.78f};
            const float innerShade = 0.10f * tFar;
            ctx.setFillColor(innerShade > 0.005f ? HexColor::mix(inner, kBlack, innerShade) : inner);
            ctx.move(i1);
            ctx.addLine(it);
            ctx.addLine(i2);
            ctx.closePath();
            ctx.fillPath();
        }
        return path;
    };
    const Path farEar = ear(s >= 0 ? 1.0f : -1.0f);
    const Path nearEar = ear(s >= 0 ? -1.0f : 1.0f);

    // 脑袋：圆润饱满微扁椭圆（德文微楔形下巴），去掉突兀侧脸嘴筒
    Path skull;
    if (pet && pet->shape.headShape == PetSpec::HeadShape::wedge) {
        Path p;
        const float rightX = r * (1.05f + 0.01f * s);
        const float leftX = -r * (1.05f - 0.01f * s);
        p.move(Pt{0, -r * 0.90f});
        p.addCurve(Pt{rightX, -r * 0.08f}, Pt{r * 0.62f, -r * 0.90f}, Pt{rightX, -r * 0.56f});
        p.addCurve(Pt{faceX * 0.25f, r * 0.94f}, Pt{rightX - r * 0.01f, r * 0.45f},
                   Pt{r * (0.54f + 0.02f * s), r * 0.94f});
        p.addCurve(Pt{leftX, -r * 0.08f}, Pt{-r * (0.54f - 0.02f * s), r * 0.94f}, Pt{leftX, r * 0.45f});
        p.addCurve(Pt{0, -r * 0.90f}, Pt{leftX, -r * 0.56f}, Pt{-r * 0.62f, -r * 0.90f});
        p.closeSubpath();
        skull = p;
    } else {
        skull = walkerSkullPath(r);
    }
    // 打架落下的包、肿脸颊：和脑袋一起填色、一起裁剪、一起描外轮廓
    const std::vector<Path> lobes = injuryLobes(r, faceX, pose.injuries);
    std::vector<Path> headShape = {skull};
    headShape.insert(headShape.end(), lobes.begin(), lobes.end());
    ctx.setFillColor(pal.body);
    for (const Path& part : headShape) ctx.addPath(part);
    ctx.fillPath();
    ctx.saveGState();
    for (const Path& part : headShape) ctx.addPath(part);
    ctx.clip();
    if (pal.back) {
        ctx.setFillColor(*pal.back);
        ctx.fill(Rect{-r * 1.2f, -r * 1.2f, r * 2.4f, r * 2.4f});
        ctx.setFillColor(pal.body);
        if (pet && pet->whiteFace == true) {
            Path m;
            m.move(Pt{faceX, -r * 0.92f});
            m.addLine(Pt{faceX + r * 0.14f, -r * 0.30f});
            m.addQuadCurve(Pt{r * 1.15f, r * 0.46f}, Pt{faceX + r * (0.55f - 0.03f * s), -r * 0.04f});
            m.addLine(Pt{r * 1.15f, r * 1.15f});
            m.addLine(Pt{-r * 1.15f, r * 1.15f});
            m.addLine(Pt{-r * 1.15f, r * 0.46f});
            m.addQuadCurve(Pt{faceX - r * 0.14f, -r * 0.30f}, Pt{faceX - r * (0.55f + 0.03f * s), -r * 0.04f});
            m.closeSubpath();
            ctx.addPath(m);
            ctx.fillPath();
        } else {
            ctx.fillEllipse(Rect{faceX - r * 0.56f, r * 0.04f, r * 1.12f, r * 0.88f});
            ctx.fill(Rect{faceX - r * 0.07f, -r * 0.88f, r * 0.14f, r * 1.0f});
        }
    }
    if (pal.calico) {
        ctx.setFillColor(*pal.calico);
        ctx.fillEllipse(Rect{-r * 0.62f * s - r * 0.525f, -r * 1.1f, r * 1.05f, r * 1.1f});
    }
    if (pal.mask) {
        const Color mask = *pal.mask;
        const std::vector<GradientStop> cols = {{0, mask}, {0.44f, mask.withAlpha(0.78f)}, {1, mask.withAlpha(0)}};
        const Pt c{faceX, r * 0.10f};
        ctx.drawRadialGradient(cols, c, 0, c, r * 0.96f);
    }
    if (pal.stripe && !pal.back) {
        const Color stripe = *pal.stripe;
        ctx.setStrokeColor(stripe);
        ctx.setLineWidth(2.2f);
        ctx.setLineCap(LineCap::Round);
        for (float dx : {-0.26f, 0.0f, 0.26f}) {
            const float x = faceX + dx * r;
            ctx.move(Pt{x, -r * 0.90f});
            ctx.addLine(Pt{x - dx * 0.12f * r, -r * 0.56f});
        }
        ctx.strokePath();
        if (a > 0.15f) {
            ctx.setStrokeColor(stripe.withAlpha(a));
            const float cheekSign = s >= 0 ? -1.0f : 1.0f;
            for (float dy : {0.10f, 0.24f}) {
                ctx.move(Pt{cheekSign * r * 0.86f, r * dy});
                ctx.addLine(Pt{cheekSign * r * 0.52f, r * (dy + 0.04f)});
            }
            ctx.strokePath();
        }
    }
    if (pal.belly) {
        ctx.setFillColor(*pal.belly);
        ctx.addPath(walkerMuzzlePath(r, faceX, s));
        ctx.fillPath();
    }
    drawInjuryTints(ctx, r, faceX, pose.injuries);
    ctx.restoreGState();
    const std::vector<Path> fluff = walkerCheekFluff(r);
    ctx.setFillColor(pal.body);
    for (const Path& tuft : fluff) {
        ctx.addPath(tuft);
        ctx.fillPath();
    }
    {
        std::vector<Path> outline = headShape;
        outline.push_back(nearEar);
        outline.insert(outline.end(), fluff.begin(), fluff.end());
        strokeOuterOutline(ctx, outline, pal.outline, 1.45f, fuseLocal);
        std::vector<Path> outside = headShape;
        outside.push_back(nearEar);
        outside.insert(outside.end(), fuseLocal.begin(), fuseLocal.end());
        strokeOuterOutline(ctx, {farEar}, pal.outline, 1.35f, outside);
    }

    // 两只眼睛：大小、间距、瞳孔和高光按键盘前正脸猫的比例；在正脸对称和 3/4 微透视之间连续插值，
    // 支持鸳鸯眼、眨眼、急刹眯眼 ^ ^。eyeScale 超过 1.3 两眼会叠在一起
    const float es = std::min(static_cast<float>(pet ? pet->shape.eyeScale : 1), 1.3f);
    const float f = r / 20;
    struct WalkerEye {
        Pt c;
        float rx;
        float ry;
        bool isNear;  // Swift 里叫 near（windows.h 把 near 定义成了空宏）
    };
    const WalkerEye eyes[2] = {
        {Pt{faceX - r * (0.40f + 0.03f * s), -r * (0.01f - 0.005f * s)}, r * (0.300f + 0.025f * s) * es,
         r * (0.300f + 0.008f * s) * es, s >= 0},
        {Pt{faceX + r * (0.40f - 0.03f * s), -r * (0.01f + 0.005f * s)}, r * (0.300f - 0.025f * s) * es,
         r * (0.300f - 0.008f * s) * es, s < 0}};
    const bool closedEye = pose.blink || pose.pose == RoamPose::land ||
                           (pose.pose == RoamPose::curl && (pose.asleep || pose.curl > 0.35f));
    const bool dilated = pose.hunting || pose.pose == RoamPose::stalk || pose.pose == RoamPose::wiggle;
    // 熊猫眼：脸朝的那一侧眼睛，淤青垫在眼睛下面
    std::optional<EyeShape> bruisedEye;
    if (pose.injuries.count(FightInjury::blackEye)) {
        const WalkerEye& bruised = eyes[s >= 0 ? 1 : 0];
        bruisedEye = EyeShape{bruised.c, bruised.rx, bruised.ry};
    }
    if (bruisedEye) drawBruise(ctx, *bruisedEye, headShape);
    for (const WalkerEye& e : eyes) {
        if (squint) {
            ctx.setStrokeColor(pal.cute ? HexColor::mix(pal.body, kBlack, 0.65f) : pal.eye);
            ctx.setLineWidth(1.8f);
            ctx.setLineCap(LineCap::Round);
            ctx.move(Pt{e.c.x - e.rx * 0.85f, e.c.y + e.ry * 0.2f});
            ctx.addQuadCurve(Pt{e.c.x + e.rx * 0.85f, e.c.y + e.ry * 0.2f}, Pt{e.c.x, e.c.y - e.ry * 0.85f});
            ctx.strokePath();
            continue;
        }
        if (closedEye) {
            ctx.setStrokeColor(pal.cute ? HexColor::mix(pal.body, kBlack, 0.6f) : pal.eye);
            ctx.setLineWidth(1.6f);
            ctx.setLineCap(LineCap::Round);
            ctx.move(Pt{e.c.x - e.rx * 0.88f, e.c.y + 1});
            ctx.addQuadCurve(Pt{e.c.x + e.rx * 0.88f, e.c.y + 1}, Pt{e.c.x, e.c.y + e.ry * 0.55f});
            ctx.strokePath();
            continue;
        }
        const std::optional<Color> second = e.isNear && pet ? pet->secondEyeColor() : std::nullopt;
        const Color eyeColor = second ? *second : pal.eye;
        ctx.setFillColor(eyeColor);
        ctx.fillEllipse(Rect{e.c.x - e.rx, e.c.y - e.ry, e.rx * 2, e.ry * 2});
        ctx.setFillColor(catBlack);
        const float pw = dilated ? e.rx * 1.32f : (pal.cute ? e.rx * 0.84f : e.rx * 0.42f);
        const float ph = dilated ? e.ry * 1.48f : (pal.cute ? e.ry * 1.07f : e.ry * 1.25f);
        const float px = e.c.x + e.rx * 0.14f * s;
        ctx.fillEllipse(Rect{px - pw * 0.5f, e.c.y - ph * 0.5f, pw, ph});
        ctx.setFillColor(Color::white(1, 0.95f));
        ctx.fillEllipse(Rect{px - e.rx * 0.44f, e.c.y - e.ry * 0.52f, e.rx * 0.41f, e.rx * 0.41f});
        if (pal.cute || dilated) {
            ctx.fillEllipse(Rect{px + e.rx * 0.13f, e.c.y + e.ry * 0.18f, e.rx * 0.19f, e.rx * 0.19f});
        }
    }
    if (bruisedEye && !squint && !closedEye) {
        drawSwollenLid(ctx, *bruisedEye, pal.body, pal.outline);
    }
    // 小粉鼻 + ω 微笑嘴 + 双颊腮红 + 左右胡须
    const Pt nose{faceX, r * 0.23f};
    ctx.setFillColor(rgb(pal.cute || pal.mask ? 0xE9808F : 0x3A2A2C));
    ctx.move(Pt{nose.x - r * (0.08f + 0.005f * s), nose.y - r * 0.045f});
    ctx.addLine(Pt{nose.x + r * (0.08f - 0.005f * s), nose.y - r * 0.045f});
    ctx.addLine(Pt{nose.x, nose.y + r * 0.06f});
    ctx.closePath();
    ctx.fillPath();
    const Color muzzleBase = pal.belly ? *pal.belly : pal.body;
    const Color lineColor = HexColor::luminance(muzzleBase) < 0.3f ? HexColor::mix(pal.body, kWhite, 0.52f)
                                                                   : pal.outline.withAlpha(0.85f);
    ctx.setStrokeColor(lineColor);
    ctx.setLineWidth(1.1f);
    ctx.setLineCap(LineCap::Round);
    const float mouthL = r * (0.13f + 0.02f * s);
    const float mouthR = r * (0.13f - 0.02f * s);
    ctx.move(Pt{nose.x - mouthL, r * 0.36f});
    ctx.addQuadCurve(Pt{nose.x, r * 0.29f}, Pt{nose.x - mouthL * 0.5f, r * 0.42f});
    ctx.addQuadCurve(Pt{nose.x + mouthR, r * 0.36f}, Pt{nose.x + mouthR * 0.5f, r * 0.42f});
    ctx.strokePath();
    if (chewOpen > 0.12f) {
        const float mw = r * (0.14f + 0.06f * chewOpen);
        const float mh = r * (0.07f + 0.10f * chewOpen);
        const Rect mRect{nose.x - mw / 2, r * 0.36f, mw, mh};
        ctx.setFillColor(rgb(0xE87A8E));
        ctx.fillEllipse(mRect);
        ctx.setStrokeColor(lineColor);
        ctx.setLineWidth(0.9f);
        ctx.strokeEllipse(mRect);
    }
    if (pal.cute) {
        ctx.setFillColor(rgb(0xF58C9E, 0.32f));
        const float lw = (6.35f + 0.85f * s) * f;
        const float lh = (3.8f + 0.2f * s) * f;
        const float rw = (6.35f - 0.85f * s) * f;
        const float rh = (3.8f - 0.2f * s) * f;
        ctx.fillEllipse(Rect{faceX - r * (0.44f + 0.14f * s), r * 0.19f, lw, lh});
        ctx.fillEllipse(Rect{faceX + r * (0.44f + 0.14f * s) - rw, r * 0.19f, rw, rh});
    }
    ctx.setStrokeColor(pal.outline.withAlpha(0.7f));
    ctx.setLineWidth(0.9f);
    const bool curly = pet && pet->shape.curlyWhiskers;
    const float sweep = earPin * 3.5f * s;
    for (float dy : {0.24f, 0.36f}) {
        const Pt l0{faceX - r * (0.30f + 0.02f * s), r * dy};
        const Pt l1{faceX - r * (1.00f + 0.08f * s) - sweep, r * (dy + (dy - 0.30f) * 0.8f)};
        ctx.move(l0);
        ctx.addQuadCurve(l1, Pt{(l0.x + l1.x) / 2, l0.y + (curly ? -3.5f : -1.0f)});
        const Pt r0{faceX + r * (0.30f - 0.02f * s), r * dy};
        const Pt r1{faceX + r * (1.00f - 0.08f * s) - sweep, r * (dy + (dy - 0.30f) * 0.8f)};
        ctx.move(r0);
        ctx.addQuadCurve(r1, Pt{(r0.x + r1.x) / 2, r0.y + (curly ? -3.5f : -1.0f)});
    }
    ctx.strokePath();

    // 装扮：蝴蝶结在近侧耳根、墨镜盖住双眼（项圈/围巾画在脖子上）
    switch (walkerLook().accessory) {
        case CatAccessory::bow: {
            ctx.setFillColor(rgb(0xF27BA5));
            const Pt b{-r * 0.42f * s, -r * 0.68f};
            ctx.fillEllipse(Rect{b.x - 7, b.y - 3.5f, 7, 7});
            ctx.fillEllipse(Rect{b.x, b.y - 3.5f, 7, 7});
            ctx.setFillColor(rgb(0xC94C7C));
            ctx.fillEllipse(Rect{b.x - 2, b.y - 2, 4, 4});
            break;
        }
        case CatAccessory::shades: {
            if (a > 0.3f) {
                ctx.setStrokeColor(rgb(0x15161A).withAlpha((a - 0.3f) / 0.7f));
                ctx.setLineWidth(1.6f);
                if (s >= 0) {
                    ctx.move(Pt{eyes[0].c.x - eyes[0].rx, eyes[0].c.y - eyes[0].ry * 0.3f});
                    ctx.addLine(Pt{-r * 0.75f, -r * 0.18f});
                } else {
                    ctx.move(Pt{eyes[1].c.x + eyes[1].rx, eyes[1].c.y - eyes[1].ry * 0.3f});
                    ctx.addLine(Pt{r * 0.75f, -r * 0.18f});
                }
                ctx.strokePath();
            }
            for (const WalkerEye& e : eyes) {
                const float w = e.rx * 2.55f, h = e.ry * 1.95f;
                const Rect rect{e.c.x - w * 0.5f, e.c.y - h * 0.45f, w, h};
                const Path lens = Path::roundedRectIn(rect, 4.5f, 4.5f);
                ctx.setFillColor(rgb(0x15161A));
                ctx.addPath(lens);
                ctx.fillPath();
                ctx.saveGState();
                ctx.addPath(lens);
                ctx.clip();
                ctx.setFillColor(Color::white(1, 0.24f));
                Path g;
                g.move(Pt{rect.minX() + w * 0.15f, rect.maxY()});
                g.addLine(Pt{rect.minX() + w * 0.46f, rect.minY()});
                g.addLine(Pt{rect.minX() + w * 0.64f, rect.minY()});
                g.addLine(Pt{rect.minX() + w * 0.33f, rect.maxY()});
                g.closeSubpath();
                ctx.addPath(g);
                ctx.fillPath();
                ctx.restoreGState();
                ctx.setStrokeColor(pal.outline.withAlpha(0.55f));
                ctx.setLineWidth(1.0f);
                ctx.addPath(lens);
                ctx.strokePath();
            }
            ctx.setStrokeColor(rgb(0x15161A));
            ctx.setLineWidth(1.8f);
            ctx.move(Pt{eyes[0].c.x + eyes[0].rx * 0.9f, eyes[0].c.y - eyes[0].ry * 0.2f});
            ctx.addLine(Pt{eyes[1].c.x - eyes[1].rx * 0.9f, eyes[1].c.y - eyes[1].ry * 0.2f});
            ctx.strokePath();
            break;
        }
        case CatAccessory::none:
        case CatAccessory::bell:
        case CatAccessory::scarf:
            break;
    }
    // 圣诞季：两耳之间斜戴小圣诞帽（跑步时微向后仰）；平时听歌戴小耳机
    if (pose.santaHat) {
        ctx.saveGState();
        ctx.translateBy(0, -r * 0.44f);
        ctx.rotate(-earPin * 0.25f * s);
        drawSideSantaHat(ctx, r * 0.62f, pose.time);
        ctx.restoreGState();
    } else if (pose.headphones) {
        drawSideHeadphones(ctx, r, pal.eye, s);
    }
    // 叼着的东西：横咬在嘴边
    if (pose.trinket) {
        ctx.saveGState();
        ctx.translateBy(faceX + r * 0.24f * s, r * 0.46f);
        ctx.rotate(0.08f * s);
        drawTrinket(ctx, *pose.trinket);
        ctx.restoreGState();
    }
    if (!pose.injuries.empty()) {
        drawHeadDressings(ctx, InjuredHead{r, faceX, s, pose.injuries}, headShape, farEar, pal.outline);
    }
    ctx.restoreGState();
}

// MARK: Peek

/// 扒着屏幕边偷看：正脸大头 + 两只扒边的爪子，身体在屏幕外。锚点（walkerFeet）就是屏幕边上的那一点
inline void CatRenderer::drawPeek(Canvas& ctx, RoamEdge edge, float reveal, const WalkerPose& pose,
                                  const WalkerPalette& pal) {
    const Pt a = walkerFeet;
    const float hs = static_cast<float>(pet ? pet->shape.headSize : 1);
    const float r = 30 * hs * std::sqrt(static_cast<float>(pet ? pet->shape.headWidth : 1));
    const float t = pose.time;
    ctx.saveGState();
    // 屏幕外的部分不画
    switch (edge) {
        case RoamEdge::bottom: ctx.clipTo(Rect{0, 0, walkerCanvas.width, a.y}); break;
        case RoamEdge::right: ctx.clipTo(Rect{0, 0, a.x, walkerCanvas.height}); break;
        case RoamEdge::left: ctx.clipTo(Rect{a.x, 0, walkerCanvas.width - a.x, walkerCanvas.height}); break;
    }

    Pt head;
    float tilt = 0;  // 下面的 switch 覆盖了所有姿势；给个初值免得编译器误报未初始化
    Pt look;
    struct PeekPaw {
        Pt c;
        Size size;
    };
    std::vector<PeekPaw> paws;
    switch (edge) {
        case RoamEdge::bottom: {
            // 从底边冒出来：脑袋露出大半，左右张望
            head = Pt{a.x + std::sin(t * 0.6f) * 4, a.y + r * 0.95f - reveal * r * 1.6f};
            tilt = std::sin(t * 0.8f) * 0.12f;
            look = Pt{std::sin(t * 0.7f) * 0.8f, -0.2f};
            const float pawY = a.y - 3 + (1 - reveal) * r * 0.9f;
            paws = {PeekPaw{Pt{a.x - r * 0.8f, pawY}, Size{r * 0.62f, r * 0.4f}},
                    PeekPaw{Pt{a.x + r * 0.8f, pawY}, Size{r * 0.62f, r * 0.4f}}};
            break;
        }
        case RoamEdge::left:
        case RoamEdge::right: {
            // 从侧边探进来：脑袋歪着，眼睛往屏幕里看
            const float inward = edge == RoamEdge::right ? -1.0f : 1.0f;
            // 完全探出时也只露七成脑袋
            head = Pt{a.x - inward * (r * 0.95f - reveal * r * 1.35f), a.y - 70 + std::sin(t * 0.9f) * 2};
            tilt = -inward * 0.32f + std::sin(t * 0.8f) * 0.06f;
            look = Pt{inward * 0.9f, std::sin(t * 0.6f) * 0.3f};
            // 爪子整只露在屏幕里，贴着屏幕边扒住
            const float pawX = a.x + inward * (reveal * r * 0.24f - r * 0.06f);
            paws = {PeekPaw{Pt{pawX, head.y - r * 0.55f}, Size{r * 0.4f, r * 0.6f}},
                    PeekPaw{Pt{pawX, head.y + r * 0.78f}, Size{r * 0.4f, r * 0.6f}}};
            break;
        }
    }
    const auto character = CharacterSprites::kind(pet);
    if (character != CharacterSprites::Kind::none) {
        ctx.saveGState();ctx.translateBy(head.x,head.y);ctx.rotate(tilt);
        CharacterSprites::drawImage(ctx,character == CharacterSprites::Kind::shiro ? CharacterSprites::shiroHead : character == CharacterSprites::Kind::mocha ? CharacterSprites::mochaHead : (character == CharacterSprites::Kind::nailong ? CharacterSprites::nailongHead : (character == CharacterSprites::Kind::chi ? CharacterSprites::chiHead : CharacterSprites::catHead)),
            {-r*1.25f,-r,r*2.5f,r*1.84f});ctx.restoreGState();
    } else drawFrontHead(ctx, head, r, tilt, look, pose.blink, pal, pose.santaHat);
    // 爪子盖在脑袋前面，扒着屏幕边
    for (const PeekPaw& paw : paws) {
        const Pt c = paw.c;
        const Size size = paw.size;
        const Rect rect{c.x - size.width / 2, c.y - size.height / 2, size.width, size.height};
        ctx.setFillColor(pal.paws);
        ctx.fillEllipse(rect);
        ctx.setStrokeColor(pal.outline);
        ctx.setLineWidth(1.4f);
        ctx.strokeEllipse(rect);
        // 趾缝
        ctx.setStrokeColor(pal.outline.withAlpha(0.6f));
        ctx.setLineWidth(1);
        const bool vertical = size.height > size.width;
        for (float f : {-0.18f, 0.18f}) {
            if (vertical) {
                const float y = c.y + f * size.height;
                const float x0 = edge == RoamEdge::right ? rect.minX() : rect.maxX();
                ctx.move(Pt{x0, y});
                ctx.addLine(Pt{x0 + (edge == RoamEdge::right ? 4.0f : -4.0f), y});
            } else {
                const float x = c.x + f * size.width;
                ctx.move(Pt{x, rect.minY()});
                ctx.addLine(Pt{x, rect.minY() + 4});
            }
        }
        ctx.strokePath();
    }
    ctx.restoreGState();
}

/// 正脸大头：耳朵、花纹、圆眼高光、粉鼻子、ω 嘴、腮红、胡须
inline void CatRenderer::drawFrontHead(Canvas& ctx, Pt center, float r, float tilt, Pt look, bool blink,
                                       const WalkerPalette& pal, bool santaHat) {
    using catrenderer_detail::kBlack;
    using catrenderer_detail::kWhite;
    const float earSize = static_cast<float>(pet ? pet->shape.earSize : 1);
    const float flare = static_cast<float>(pet ? pet->shape.earFlare : 0);
    const bool folded = pet && pet->shape.earStyle == PetSpec::EarStyle::folded;
    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    ctx.rotate(tilt);

    // 耳朵（先画，耳根被脸盖住；描边和脸一起做）
    std::vector<Path> earPaths;
    for (float sign : {-1.0f, 1.0f}) {
        const Pt b1{sign * r * 0.86f, -r * 0.38f};
        const Pt b2{sign * r * 0.20f, -r * 0.79f};
        const float len = r * 0.85f * earSize * (folded ? 0.45f : 1.0f);
        const float ang = sign * (0.42f + flare * 0.9f) + (folded ? sign * 0.8f : 0);
        const Pt mid{(b1.x + b2.x) / 2, (b1.y + b2.y) / 2};
        const Pt tip{mid.x + std::sin(ang) * len, mid.y - std::cos(ang) * len};
        Path ear;
        ear.move(b1);
        ear.addQuadCurve(tip, Pt{(b1.x + tip.x) / 2 + sign * 2, (b1.y + tip.y) / 2});
        ear.addQuadCurve(b2, Pt{(b2.x + tip.x) / 2 - sign * 2, (b2.y + tip.y) / 2});
        ear.closeSubpath();
        ctx.setFillColor(pal.ears);
        ctx.addPath(ear);
        ctx.fillPath();
        earPaths.push_back(ear);
        if (pal.earInner && !folded) {
            const Pt i1{b1.x + (tip.x - b1.x) * 0.22f - sign * 2, b1.y + (tip.y - b1.y) * 0.22f};
            const Pt i2{b2.x + (tip.x - b2.x) * 0.22f + sign * 2, b2.y + (tip.y - b2.y) * 0.22f};
            const Pt it{mid.x + (tip.x - mid.x) * 0.8f, mid.y + (tip.y - mid.y) * 0.8f};
            ctx.setFillColor(*pal.earInner);
            ctx.move(i1);
            ctx.addLine(it);
            ctx.addLine(i2);
            ctx.closePath();
            ctx.fillPath();
        }
    }

    // 脑袋 + 花纹
    const Path face = walkerSkullPath(r);
    ctx.setFillColor(pal.body);
    ctx.addPath(face);
    ctx.fillPath();
    ctx.saveGState();
    ctx.addPath(face);
    ctx.clip();
    if (pal.back) {
        ctx.setFillColor(*pal.back);
        ctx.fill(Rect{-r * 1.2f, -r * 1.2f, r * 2.4f, r * 2.4f});
        ctx.setFillColor(pal.body);
        if (pet && pet->whiteFace == true) {
            // 大白脸：额头一道细线往下张开
            Path m;
            m.move(Pt{0, -r * 0.9f});
            m.addLine(Pt{r * 0.12f, -r * 0.3f});
            m.addQuadCurve(Pt{r * 1.1f, r * 0.5f}, Pt{r * 0.55f, -r * 0.05f});
            m.addLine(Pt{r * 1.1f, r * 1.2f});
            m.addLine(Pt{-r * 1.1f, r * 1.2f});
            m.addLine(Pt{-r * 1.1f, r * 0.5f});
            m.addQuadCurve(Pt{-r * 0.12f, -r * 0.3f}, Pt{-r * 0.55f, -r * 0.05f});
            m.closeSubpath();
            ctx.addPath(m);
            ctx.fillPath();
        } else {
            ctx.fillEllipse(Rect{-r * 0.5f, r * 0.05f, r, r * 0.8f});
            ctx.fill(Rect{-r * 0.07f, -r * 0.85f, r * 0.14f, r});
        }
    }
    if (pal.calico) {
        ctx.setFillColor(*pal.calico);
        ctx.fillEllipse(Rect{-r * 1.2f, -r * 1.0f, r * 0.95f, r * 1.0f});
    }
    if (pal.mask) {
        const Color mask = *pal.mask;
        const std::vector<GradientStop> cols = {{0, mask}, {0.45f, mask.withAlpha(0.8f)}, {1, mask.withAlpha(0)}};
        ctx.drawRadialGradient(cols, Pt{0, r * 0.15f}, 0, Pt{0, r * 0.15f}, r * 0.95f);
    }
    if (pal.stripe && !pal.back) {
        ctx.setStrokeColor(*pal.stripe);
        ctx.setLineWidth(2.4f);
        ctx.setLineCap(LineCap::Round);
        for (float x : {-0.3f, 0.0f, 0.3f}) {
            ctx.move(Pt{x * r, -r * 0.88f});
            ctx.addLine(Pt{x * r * 0.8f, -r * 0.55f});
        }
        ctx.strokePath();
    }
    if (pal.belly) {
        ctx.setFillColor(*pal.belly);
        ctx.addPath(walkerMuzzlePath(r));
        ctx.fillPath();
    }
    ctx.restoreGState();
    const std::vector<Path> fluff = walkerCheekFluff(r);
    ctx.setFillColor(pal.body);
    for (const Path& tuft : fluff) {
        ctx.addPath(tuft);
        ctx.fillPath();
    }
    {
        std::vector<Path> outline = {face};
        outline.insert(outline.end(), earPaths.begin(), earPaths.end());
        outline.insert(outline.end(), fluff.begin(), fluff.end());
        strokeOuterOutline(ctx, outline, pal.outline, 1.5f);
    }

    // 眼睛：大小、瞳孔和高光按键盘前正脸猫的比例，瞳孔往 look 方向看；墨镜按眼睛大小配
    const float es = std::min(static_cast<float>(pet ? pet->shape.eyeScale : 1), 1.3f);
    const float eyeX = r * 0.44f, eyeY = -r * 0.02f, rx = r * 0.31f * es, ry = r * 0.30f * es;
    for (float sign : {-1.0f, 1.0f}) {
        const Pt c{sign * eyeX, eyeY};
        if (blink) {
            ctx.setStrokeColor(HexColor::mix(pal.body, kBlack, 0.6f));
            if (HexColor::luminance(pal.body) < 0.25f) ctx.setStrokeColor(pal.eye);
            ctx.setLineWidth(1.8f);
            ctx.setLineCap(LineCap::Round);
            ctx.move(Pt{c.x - rx, c.y + 1});
            ctx.addQuadCurve(Pt{c.x + rx, c.y + 1}, Pt{c.x, c.y + ry * 0.6f});
            ctx.strokePath();
            continue;
        }
        const std::optional<Color> second = sign < 0 && pet ? pet->secondEyeColor() : std::nullopt;
        const Color eyeColor = second ? *second : pal.eye;
        ctx.setFillColor(eyeColor);
        ctx.fillEllipse(Rect{c.x - rx, c.y - ry, rx * 2, ry * 2});
        const Pt p{c.x + look.x * rx * 0.35f, c.y + look.y * ry * 0.3f};
        ctx.setFillColor(catBlack);
        const float pw = rx * (pal.cute ? 0.84f : 0.42f), ph = ry * (pal.cute ? 1.07f : 1.25f);
        ctx.fillEllipse(Rect{p.x - pw / 2, p.y - ph / 2, pw, ph});
        ctx.setFillColor(Color::white(1, 0.95f));
        ctx.fillEllipse(Rect{p.x - rx * 0.44f, p.y - ry * 0.52f, rx * 0.41f, rx * 0.41f});
        ctx.fillEllipse(Rect{p.x + rx * 0.13f, p.y + ry * 0.18f, rx * 0.19f, rx * 0.19f});
    }
    // 鼻子、嘴、腮红、胡须
    const Pt nose{0, r * 0.26f};
    ctx.setFillColor(rgb(0xE9808F));
    ctx.move(Pt{nose.x - r * 0.09f, nose.y - r * 0.05f});
    ctx.addLine(Pt{nose.x + r * 0.09f, nose.y - r * 0.05f});
    ctx.addLine(Pt{nose.x, nose.y + r * 0.06f});
    ctx.closePath();
    ctx.fillPath();
    const Color muzzle = pal.belly ? *pal.belly : pal.body;
    const Color lineColor = HexColor::luminance(muzzle) < 0.3f ? HexColor::mix(pal.body, kWhite, 0.5f)
                                                               : HexColor::mix(muzzle, kBlack, 0.5f);
    ctx.setStrokeColor(lineColor);
    ctx.setLineWidth(1.1f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{-r * 0.14f, r * 0.4f});
    ctx.addQuadCurve(Pt{0, r * 0.33f}, Pt{-r * 0.07f, r * 0.45f});
    ctx.addQuadCurve(Pt{r * 0.14f, r * 0.4f}, Pt{r * 0.07f, r * 0.45f});
    ctx.strokePath();
    if (pal.cute) {
        ctx.setFillColor(rgb(0xF58C9E, 0.3f));
        for (float sign : {-1.0f, 1.0f}) {
            ctx.fillEllipse(Rect{sign * r * 0.62f - r * 0.14f, r * 0.22f, r * 0.28f, r * 0.15f});
        }
    }
    ctx.setStrokeColor(pal.outline.withAlpha(0.7f));
    ctx.setLineWidth(0.9f);
    const bool curly = pet && pet->shape.curlyWhiskers;
    for (float sign : {-1.0f, 1.0f}) {
        for (float dy : {0.28f, 0.4f}) {
            const Pt from{sign * r * 0.32f, r * dy};
            const Pt to{sign * r * 1.15f, r * (dy + (dy - 0.34f) * 0.8f)};
            ctx.move(from);
            ctx.addQuadCurve(to, Pt{(from.x + to.x) / 2, from.y + (curly ? -4.0f : -1.0f)});
        }
    }
    ctx.strokePath();
    // 装扮：蝴蝶结在耳根，墨镜盖住眼睛
    switch (walkerLook().accessory) {
        case CatAccessory::bow: {
            const Pt b{-r * 0.5f, -r * 0.72f};
            ctx.setFillColor(rgb(0xF27BA5));
            ctx.fillEllipse(Rect{b.x - 8, b.y - 4, 8, 8});
            ctx.fillEllipse(Rect{b.x, b.y - 4, 8, 8});
            ctx.setFillColor(rgb(0xC94C7C));
            ctx.fillEllipse(Rect{b.x - 2.5f, b.y - 2.5f, 5, 5});
            break;
        }
        case CatAccessory::shades: {
            ctx.setFillColor(rgb(0x15161A));
            const float lensW = rx * 2.5f, lensH = ry * 2.15f;
            for (float sign : {-1.0f, 1.0f}) {
                ctx.addPath(Path::roundedRectIn(Rect{sign * eyeX - lensW / 2, eyeY - lensH / 2, lensW, lensH}, 6, 6));
            }
            ctx.fillPath();
            break;
        }
        default:
            break;
    }
    // 圣诞季：正脸两耳之间戴小圣诞帽
    if (santaHat) {
        ctx.saveGState();
        ctx.translateBy(0, -r * 0.44f);
        drawSideSantaHat(ctx, r * 0.65f, 0);
        ctx.restoreGState();
    }
    ctx.restoreGState();
}

/// 几块叠在一起的形状只描外轮廓：每块只描落在其他块外面的那段，重叠处不留线。
/// alsoOutside：只用来裁剪、自己不描的形状（例如远侧腿只描露在身体外面的部分）
inline void CatRenderer::strokeOuterOutline(Canvas& ctx, const std::vector<Path>& shapes, const Color& color,
                                            float width, const std::vector<Path>& alsoOutside) {
    ctx.setStrokeColor(color);
    ctx.setLineWidth(width);
    ctx.setLineJoin(LineJoin::Round);
    for (size_t i = 0; i < shapes.size(); ++i) {
        ctx.saveGState();
        std::vector<const Path*> others;
        for (size_t j = 0; j < shapes.size(); ++j) {
            if (j != i) others.push_back(&shapes[j]);
        }
        for (const Path& extra : alsoOutside) others.push_back(&extra);
        for (const Path* other : others) {
            ctx.addRect(Rect{-2000, -2000, 4000, 4000});
            ctx.addPath(*other);
            ctx.clip(FillRule::EvenOdd);
        }
        ctx.addPath(shapes[i]);
        ctx.strokePath();
        ctx.restoreGState();
    }
}

/// 沿二次曲线的渐细肢体：起点宽、终点窄，两端圆头
inline Path CatRenderer::taperedLimb(Pt start, Pt control, Pt end, float startWidth, float endWidth) {
    const int steps = 12;
    std::vector<Pt> left, right;
    for (int i = 0; i <= steps; ++i) {
        const float t = static_cast<float>(i) / static_cast<float>(steps);
        const float u = 1 - t;
        const Pt p{u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                   u * u * start.y + 2 * u * t * control.y + t * t * end.y};
        const Pt d{2 * u * (control.x - start.x) + 2 * t * (end.x - control.x),
                   2 * u * (control.y - start.y) + 2 * t * (end.y - control.y)};
        const float len = std::max(0.001f, std::hypot(d.x, d.y));
        const Pt n{-d.y / len, d.x / len};
        // 大腿/上臂部分收得慢，到小腿才明显变细
        const float w = (startWidth + (endWidth - startWidth) * std::pow(t, 0.75f)) / 2;
        left.push_back(Pt{p.x + n.x * w, p.y + n.y * w});
        right.push_back(Pt{p.x - n.x * w, p.y - n.y * w});
    }
    Path path;
    path.addLines(left);
    // 末端圆头
    path.addQuadCurve(right[steps], Pt{end.x + (end.x - control.x) * 0.15f, end.y + endWidth * 0.55f});
    for (int i = steps - 1; i >= 0; --i) path.addLine(right[static_cast<size_t>(i)]);
    path.closeSubpath();
    return path;
}

/// 侧身优雅坐姿：流畅水滴形猫背与圆屁股、优雅上扬 S 形尾巴、双前爪并排撑地（举牌时仅留远侧支撑腿）
inline void CatRenderer::drawSittingWalker(Canvas& ctx, const WalkerPose& pose, const WalkerPalette& pal,
                                           float headYaw) {
    if (drawCharacterSprite(ctx, pose, 1)) return;
    using catrenderer_detail::kBlack;
    using catrenderer_detail::kWhite;
    const Pt feet = walkerFeet;
    const float breathe = std::sin(pose.time * 2.1f) * 0.7f;
    const float wk = std::sqrt(static_cast<float>(pet ? pet->shape.bodyWidth : 1));
    const float limb = std::sqrt(static_cast<float>(pet ? pet->shape.limbWidth : 1));

    const Pt nape{feet.x - 16 * wk, feet.y - 68 + breathe};
    const Pt throat{feet.x + 15 * wk, feet.y - 66 + breathe};
    const Pt chestMid{feet.x + 14 * wk, feet.y - 24};
    const Pt frontBase{feet.x + 6 * wk, feet.y - 1};
    const Pt backBase{feet.x - 16 * wk, feet.y};
    const Pt haunchMid{feet.x - 36 * wk, feet.y - 22};

    Path bodyPath;
    bodyPath.move(nape);
    bodyPath.addLine(throat);
    bodyPath.addCurve(chestMid, Pt{feet.x + 18 * wk, feet.y - 50 + breathe}, Pt{feet.x + 17 * wk, feet.y - 36});
    bodyPath.addCurve(frontBase, Pt{feet.x + 13 * wk, feet.y - 12}, Pt{feet.x + 10 * wk, feet.y - 2});
    bodyPath.addLine(backBase);
    bodyPath.addCurve(haunchMid, Pt{feet.x - 29 * wk, feet.y}, Pt{feet.x - 37 * wk, feet.y - 8});
    bodyPath.addCurve(nape, Pt{feet.x - 35 * wk, feet.y - 38}, Pt{feet.x - 22 * wk, feet.y - 52 + breathe});
    bodyPath.closeSubpath();

    auto sitFrontLeg = [&](Pt top, Pt control, Pt end, float w0, float w1, float pw, float ph) -> WalkerLimb {
        const Path path = taperedLimb(top, control, Pt{end.x, end.y - 2.5f}, w0 * limb, w1 * limb);
        const Path paw = Path::ellipseIn(Rect{end.x - pw * limb * 0.36f, feet.y - ph, pw * limb, ph});
        return WalkerLimb{path, paw};
    };

    const WalkerLimb farLeg = sitFrontLeg(Pt{feet.x + 11 * wk, feet.y - 44 + breathe}, Pt{feet.x + 14.5f * wk, feet.y - 23},
                                          Pt{feet.x + 15.5f * wk, feet.y - 1.5f}, 11.5f, 7.4f, 11.5f, 7.0f);
    const bool hasNearLeg = pose.pose != RoamPose::sign;
    const Pt nearTop{feet.x + 0.5f * wk, feet.y - 44 + breathe};
    const WalkerLimb nearLeg = sitFrontLeg(nearTop, Pt{feet.x + 3.5f * wk, feet.y - 23},
                                           Pt{feet.x + 4.0f * wk, feet.y - 0.5f}, 12.0f, 7.8f, 12.2f, 7.4f);
    const std::vector<Path> nearLegPaths =
        hasNearLeg ? std::vector<Path>{nearLeg.limb, nearLeg.paw} : std::vector<Path>{};

    // 1. 优雅 S 形翘尾：从圆屁股后方优雅向左上扬起
    const float sway = std::sin(pose.time * 2.0f) * 5.0f;
    const Pt tailRoot{feet.x - 28 * wk, feet.y - 12};
    const Pt tailTip{feet.x - 51 * wk + sway * 0.45f, feet.y - 45 + sway * 0.3f};
    const Pt tailC1{tailRoot.x - 16, tailRoot.y + 8};
    const Pt tailC2{tailTip.x - 8 + sway * 0.5f, tailTip.y + 18};
    Path tail;
    tail.move(tailRoot);
    tail.addCurve(tailTip, tailC1, tailC2);
    const float tailW = 8.0f * static_cast<float>(pet ? pet->shape.tailWidth : 1);
    const Path tailShape = tail.strokedOutline(StrokeStyle{tailW, LineCap::Round, LineJoin::Round, 10});
    ctx.setFillColor(pal.tail);
    ctx.addPath(tailShape);
    ctx.fillPath();
    drawTailBands(ctx, tailShape, tailRoot, tailC1, tailC2, tailTip, pal.tailBand);
    strokeOuterOutline(ctx, {tailShape}, pal.outline, 1.45f, {bodyPath});

    // 2. 远侧前腿：在身体后面探出前胸与地上
    const Pt farTop{feet.x + 11 * wk, feet.y - 44 + breathe};
    const Pt farEnd{feet.x + 15.5f * wk, feet.y - 1.5f};
    const Pt nearEnd{feet.x + 4.0f * wk, feet.y - 0.5f};
    auto fillSitLimb = [&](const Path& limbPath, Pt start, Pt end, float shade, bool blendShoulder) {
        const Color tip = HexColor::mix(pal.legs, kBlack, shade);
        if (!(pal.mask || blendShoulder)) {
            ctx.setFillColor(tip);
            ctx.addPath(limbPath);
            ctx.fillPath();
            return;
        }
        ctx.saveGState();
        ctx.addPath(limbPath);
        ctx.clip();
        std::vector<GradientStop> colors;
        if (pal.mask) {
            const Color base = HexColor::mix(pal.body, kBlack, shade);
            const Color mid = HexColor::mix(HexColor::mix(pal.body, pal.legs, 0.52f), kBlack, shade);
            if (blendShoulder) {
                colors = {{0.0f, base}, {0.20f, base}, {0.54f, mid}, {0.86f, tip}};
            } else {
                colors = {{0.0f, base}, {0.45f, mid}, {0.82f, tip}};
            }
        } else {
            colors = {{0.0f, tip.withAlpha(0)}, {0.24f, tip}};
        }
        ctx.drawLinearGradient(colors, start, end, GradientExtend{true, true});
        ctx.restoreGState();
    };
    auto fillSitPaw = [&](const Path& pawPath, float shade) {
        const Color snowed = pose.pawSnow > 0.01f ? HexColor::mix(pal.paws, kWhite, pose.pawSnow * 0.75f) : pal.paws;
        ctx.setFillColor(HexColor::mix(snowed, kBlack, shade));
        ctx.addPath(pawPath);
        ctx.fillPath();
    };
    auto drawToeLines = [&](const Path& paw) {
        ctx.setStrokeColor(pal.outline.withAlpha(0.55f));
        ctx.setLineWidth(0.9f);
        const Rect box = paw.bounds();
        for (float dx : {0.42f, 0.66f}) {
            ctx.move(Pt{box.minX() + box.width * dx, box.maxY() - 0.5f});
            ctx.addLine(Pt{box.minX() + box.width * dx, box.maxY() - 3.4f});
        }
        ctx.strokePath();
    };

    fillSitLimb(farLeg.limb, farTop, farEnd, 0.12f, false);
    fillSitPaw(farLeg.paw, 0.12f);
    {
        std::vector<Path> outside = nearLegPaths;
        outside.push_back(bodyPath);
        strokeOuterOutline(ctx, {farLeg.limb, farLeg.paw}, pal.outline, 1.4f, outside);
    }
    drawToeLines(farLeg.paw);

    // 3. 身体主轮廓 + 花纹 + 收拢的大腿柔弧
    ctx.setFillColor(pal.body);
    ctx.addPath(bodyPath);
    ctx.fillPath();
    ctx.saveGState();
    ctx.addPath(bodyPath);
    ctx.clip();
    if (pal.back) {
        ctx.setFillColor(*pal.back);
        const float backW = (pet && pet->whiteLegs == true ? 39.0f : 49.0f) * wk;
        ctx.fillEllipse(Rect{feet.x - 42 * wk, feet.y - 72, backW, 68});
    }
    if (pal.calico) {
        ctx.setFillColor(*pal.calico);
        ctx.fillEllipse(Rect{feet.x - 30 * wk, feet.y - 44, 20 * wk, 18});
    }
    if (pal.belly) {
        ctx.setFillColor(*pal.belly);
        ctx.fillEllipse(Rect{feet.x + 4 * wk, feet.y - 58, 17 * wk, 56});
    }
    if (pal.stripe) {
        ctx.setStrokeColor(*pal.stripe);
        ctx.setLineWidth(3);
        ctx.setLineCap(LineCap::Round);
        for (int i = 0; i < 3; ++i) {
            const float y = feet.y - 36 + static_cast<float>(i) * 9;
            ctx.move(Pt{feet.x - 35 * wk, y});
            ctx.addQuadCurve(Pt{feet.x - 19 * wk, y - 3}, Pt{feet.x - 27 * wk, y + 3});
        }
        ctx.strokePath();
    }
    if (pet && pet->shape.wavyCoat) {
        ctx.setStrokeColor(pal.outline.withAlpha(0.3f));
        ctx.setLineWidth(1.1f);
        const Pt waves[] = {{-24.0f, -24.0f}, {-14.0f, -34.0f}, {-20.0f, -14.0f}};
        for (const Pt& w : waves) {
            const Pt c{feet.x + w.x * wk, feet.y + w.y};
            ctx.move(Pt{c.x - 5, c.y});
            ctx.addQuadCurve(c, Pt{c.x - 2.5f, c.y - 2.6f});
            ctx.addQuadCurve(Pt{c.x + 5, c.y}, Pt{c.x + 2.5f, c.y + 2.6f});
        }
        ctx.strokePath();
    }
    // 收拢的后大腿柔弧
    ctx.setStrokeColor(pal.outline.withAlpha(0.32f));
    ctx.setLineWidth(1.1f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{feet.x - 24 * wk, feet.y - 30});
    ctx.addQuadCurve(Pt{feet.x - 6 * wk, feet.y - 4}, Pt{feet.x - 8 * wk, feet.y - 24});
    ctx.strokePath();
    ctx.restoreGState();

    std::optional<SignArmGeometry> signGeo;
    if (pose.pose == RoamPose::sign) signGeo = makeSignGeometry(pose, feet, wk, limb, breathe);
    const std::vector<Path> signArmPaths = signGeo ? std::vector<Path>{signGeo->arm, signGeo->paw} : std::vector<Path>{};
    strokeOuterOutline(ctx, {bodyPath}, pal.outline, 1.5f, signArmPaths);

    // 4. 举牌时抬起前臂 / 普通坐姿画近侧前腿（都在项圈与脑袋下方，肩部自然融入胸口）
    if (signGeo) {
        drawSignStick(
            ctx, *signGeo, pal, limb,
            [&](const Path& armPath, Pt from, Pt to) { fillSitLimb(armPath, from, to, 0, true); },
            [&](const Path& pawPath) { fillSitPaw(pawPath, 0); });
    } else if (hasNearLeg) {
        fillSitLimb(nearLeg.limb, nearTop, nearEnd, 0, true);
        fillSitPaw(nearLeg.paw, 0);
        const Path shoulderBlend =
            Path::ellipseIn(Rect{nearTop.x - 10 * limb, nearTop.y - 12 * limb, 20 * limb, 18 * limb});
        strokeOuterOutline(ctx, {nearLeg.limb, nearLeg.paw}, pal.outline, 1.45f, {shoulderBlend});
        drawToeLines(nearLeg.paw);
    }

    // 5. 项圈 / 围巾 + 头：在胸口上方，偶尔歪一下（吃鱼、听歌、被摸时跟着动）
    const float chewWave = [&]() -> float {
        if (!pose.feedAge) return 0;
        const float age = *pose.feedAge;
        if (!(age >= 0.45f && age < 2.75f)) return 0;
        return std::sin((age - 0.45f) * 14);
    }();
    const float chewBob = std::fabs(chewWave) * 2.5f;
    const float chewTilt = chewWave * 0.055f;
    const float chewOpen = std::max(0.0f, chewWave);
    const bool sitting = pose.pose == RoamPose::sit;
    const float danceBob = sitting ? (pose.musicBeat ? std::fabs(std::sin(*pose.musicBeat)) * 2.4f : 0) : 0;
    const float danceTilt = sitting ? (pose.musicBeat ? std::sin(*pose.musicBeat) * 0.14f : 0) : 0;
    const float petTilt = pose.petting > 0.05f ? std::sin(pose.time * 7) * 0.08f * pose.petting : 0;
    const bool happySquint = pose.petting > 0.1f || (pose.feedAge && *pose.feedAge >= 0.85f && *pose.feedAge < 3.45f);
    const float tilt = std::sin(pose.time * 0.7f) * 0.055f + danceTilt + petTilt + chewTilt;
    const float headY = feet.y - 80 + breathe + chewBob - danceBob;
    const float headR = walkerHeadRadius();
    const float chinY = headY + walkerChinDrop(headR);
    const Pt neckBack{feet.x - 15 * wk, chinY - 2.5f};
    const Pt neckFront{feet.x + 15 * wk, chinY - 1.0f};
    const Pt neckControl{feet.x + 4 * wk, chinY + 7.5f};
    const Pt scarfTailEnd{neckBack.x - 7 + std::sin(pose.time * 2.5f) * 1.2f, chinY + 14};
    const Pt scarfTailControl{neckBack.x - 3, chinY + 6};
    drawWalkerNeckAccessory(ctx, neckBack, neckFront, neckControl, 0.68f, 0.22f, scarfTailEnd, scarfTailControl, pose,
                            0, 0);
    const Affine bodyCTM = ctx.ctm();
    ctx.saveGState();
    ctx.translateBy(feet.x + 2, headY);
    ctx.rotate(tilt);
    drawWalkerHead(ctx, Pt{0, 0}, pose, pal, pose.feedAge.has_value(), 0, happySquint, headYaw, chewOpen, {bodyPath},
                   bodyCTM);
    ctx.restoreGState();
}

// MARK: Nap

/// 蜷着睡时头的位置：刚趴下时抬着头，睡着后头埋下来、下巴搁在前爪上（下巴高度和头大小无关）
inline Pt CatRenderer::curledHeadCenter(float curl) {
    const Pt feet = walkerFeet;
    const float chinY = feet.y - 26 + curl * 19;
    return Pt{feet.x + 34 - curl * 15, chinY - walkerChinDrop(walkerHeadRadius())};
}

/// 香箱趴着睡：胖乎乎的面包身子，屁股那头高、胸口低，前爪收在胸口底下露出两个爪尖，后腿折在肚子边。
/// curl 从 0（刚趴下、抬着头、尾巴拖在身后）过渡到 1（头埋下来枕在前爪上、背拱起来、尾巴绕到身前盖住爪子），
/// 睡着时身子随呼吸一起一伏。头始终和身子连成一块，不描接缝
inline void CatRenderer::drawCurledWalker(Canvas& ctx, const WalkerPose& pose, const WalkerPalette& pal) {
    if (drawCharacterSprite(ctx, pose)) return;
    using catrenderer_detail::kBlack;
    const Pt feet = walkerFeet;
    const float x0 = feet.x, g = feet.y;
    const float c = std::max(0.0f, std::min(1.0f, pose.curl));
    auto mix = [c](float a, float b) { return a + (b - a) * c; };
    const float breathe = pose.asleep ? std::sin(pose.time * 1.8f) : 0;
    const float k = std::sqrt(static_cast<float>(pet ? pet->shape.bodyWidth : 1));

    // 身子：底边贴地，从胸口往后一路拱到屁股；睡着时背拱得更高、胸口更低
    const float h = mix(44, 50) * k + breathe * 1.4f;
    const Pt shoulder{x0 + mix(24, 20) * k, g - h * mix(0.86f, 0.72f)};
    const Pt backTop{x0 - mix(20, 16) * k, g - h};
    const Pt rear{x0 - 50 * k, g - h * 0.42f};
    Path body;
    body.move(Pt{x0 + 30 * k, g});
    body.addCurve(shoulder, Pt{x0 + 39 * k, g - 1}, Pt{x0 + 38 * k, g - h * 0.72f});
    body.addCurve(backTop, Pt{x0 + 6 * k, g - h}, Pt{backTop.x + 12 * k, g - h});
    body.addCurve(rear, Pt{x0 - 40 * k, g - h}, Pt{x0 - 51 * k, g - h * 0.80f});
    body.addCurve(Pt{x0 - 38 * k, g}, Pt{x0 - 50 * k, g - h * 0.12f}, Pt{x0 - 46 * k, g});
    body.closeSubpath();
    const Rect box = body.bounds();

    // 前腿：从胸口底下往前平伸、爪子搭在地上；睡着时往回收到下巴底下（远侧那条错后一点、颜色暗一点）
    const float limb = std::sqrt(static_cast<float>(pet ? pet->shape.limbWidth : 1));
    const float pawW = 13 * limb;
    auto foreleg = [&](float offset) -> WalkerLimb {
        const Pt top{x0 + (16 + offset) * k, g - 13};
        const Pt end{x0 + (mix(42, 32) + offset) * k, g - 4.5f};
        const Path leg = taperedLimb(top, Pt{(top.x + end.x) / 2, g - 5}, end, 13 * limb, 9 * limb);
        const Path paw = Path::ellipseIn(Rect{end.x - pawW * 0.45f, g - 8, pawW, 8});
        return WalkerLimb{leg, paw};
    };
    const WalkerLimb farLeg = foreleg(7), nearLeg = foreleg(0);
    // 后腿折在肚子边：一道大腿弧线 + 底下露出的后脚
    const Rect hindPaw{x0 - 20 * k, g - 7, pawW * 1.1f, 7.5f};

    // 尾巴从屁股后面长出来：刚趴下时拖在身后、尾尖微翘；蜷到一半顺着屁股垂下来往前收；
    // 睡着时贴着地面绕到身前，尾尖搭在前爪上。尾尖分三段插值，中间往下垂一点，转过来的途中不会打圈；
    // 尾巴下沿不低于地面，不然看着像身子底下的一道边
    const Pt tailRoot{x0 - 46 * k, g - 14};
    const float flick = pose.asleep ? std::sin(pose.time * 0.9f) * 1.5f : std::sin(pose.time * 2.4f) * 3;
    const Pt behind{x0 - 84, g - 14 + flick}, tucked{x0 - 8 * k, g - 6};
    const Pt wrapped{x0 + 31 * k, g - 10 + flick * 0.5f};
    const float half = std::min(1.0f, c * 2), rest = std::max(0.0f, c * 2 - 1);
    const Pt tailEnd = rest > 0 ? Pt{tucked.x + (wrapped.x - tucked.x) * rest, tucked.y + (wrapped.y - tucked.y) * rest}
                                : Pt{behind.x + (tucked.x - behind.x) * half, behind.y + (tucked.y - behind.y) * half};
    const float sag = 8;
    const Pt tailC1{tailRoot.x + (tailEnd.x - tailRoot.x) * 0.3f, tailRoot.y + (tailEnd.y - tailRoot.y) * 0.3f + sag};
    const Pt tailC2{tailRoot.x + (tailEnd.x - tailRoot.x) * 0.7f, tailRoot.y + (tailEnd.y - tailRoot.y) * 0.7f + sag};
    Path tail;
    tail.move(tailRoot);
    tail.addCurve(tailEnd, tailC1, tailC2);
    const Path tailShape = tail.strokedOutline(
        StrokeStyle{9 * static_cast<float>(pet ? pet->shape.tailWidth : 1), LineCap::Round, LineJoin::Round, 10});

    ctx.setFillColor(HexColor::mix(pal.legs, kBlack, 0.16f));
    ctx.addPath(farLeg.limb);
    ctx.fillPath();
    ctx.setFillColor(HexColor::mix(pal.paws, kBlack, 0.16f));
    ctx.addPath(farLeg.paw);
    ctx.fillPath();
    strokeOuterOutline(ctx, {farLeg.limb, farLeg.paw}, pal.outline, 1.2f, {body, nearLeg.limb, nearLeg.paw});

    // 身子 + 花纹
    ctx.setFillColor(pal.body);
    ctx.addPath(body);
    ctx.fillPath();
    ctx.saveGState();
    ctx.addPath(body);
    ctx.clip();
    if (pal.back) {
        // 双色：背上一大块色斑，胸口和肚子是白的
        ctx.setFillColor(*pal.back);
        ctx.fillEllipse(Rect{box.minX() - 8, box.minY() - 10, box.width * 0.9f, h * 0.86f});
    }
    if (pal.calico) {
        ctx.setFillColor(*pal.calico);
        ctx.fillEllipse(Rect{x0 - 16 * k, box.minY() - 2, 22, 17});
    }
    if (pal.belly) {
        ctx.setFillColor(*pal.belly);
        ctx.fillEllipse(Rect{x0 - 8 * k, g - h * 0.46f, 50 * k, h * 0.7f});
    }
    if (pal.stripe) {
        // 背上一道道弧形条纹，跟着身子的弧度
        ctx.setStrokeColor(*pal.stripe);
        ctx.setLineWidth(3);
        ctx.setLineCap(LineCap::Round);
        for (int i = 0; i < 4; ++i) {
            const float x = x0 + (-36 + static_cast<float>(i) * 13) * k;
            ctx.move(Pt{x - 3, g - h - 2});
            ctx.addQuadCurve(Pt{x + 1, g - h * 0.62f}, Pt{x + 4, g - h * 0.86f});
        }
        ctx.strokePath();
    }
    // 折起来的后大腿：一道淡淡的弧线
    ctx.setStrokeColor(pal.outline.withAlpha(0.35f));
    ctx.setLineWidth(1.1f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{x0 - 36 * k, g - h * 0.60f});
    ctx.addQuadCurve(Pt{x0 - 10 * k, g - 2}, Pt{x0 - 12 * k, g - h * 0.66f});
    ctx.strokePath();
    ctx.restoreGState();

    // 后脚、近侧前腿；身子和前腿合起来只描外轮廓，前爪上两道趾缝
    ctx.setFillColor(pal.paws);
    ctx.fillEllipse(hindPaw);
    ctx.setFillColor(pal.legs);
    ctx.addPath(nearLeg.limb);
    ctx.fillPath();
    ctx.setFillColor(pal.paws);
    ctx.addPath(nearLeg.paw);
    ctx.fillPath();
    ctx.setStrokeColor(pal.outline.withAlpha(0.55f));
    ctx.setLineWidth(1.1f);
    ctx.addArc(Pt{hindPaw.midX(), hindPaw.maxY()}, hindPaw.width * 0.5f, kPi * 1.08f, kPi * 1.92f, false);
    ctx.strokePath();
    strokeOuterOutline(ctx, {body, nearLeg.limb, nearLeg.paw}, pal.outline, 1.5f, {tailShape});
    const Rect toes = nearLeg.paw.bounds();
    ctx.setStrokeColor(pal.outline.withAlpha(0.55f));
    ctx.setLineWidth(0.9f);
    for (float dx : {0.45f, 0.7f}) {
        ctx.move(Pt{toes.minX() + toes.width * dx, toes.maxY() - 0.5f});
        ctx.addLine(Pt{toes.minX() + toes.width * dx, toes.maxY() - 3.4f});
    }
    ctx.strokePath();

    // 项圈 / 围巾：从脑后绕到下巴底下，头画在上面压住上沿
    const Pt head = curledHeadCenter(c);
    const float r = walkerHeadRadius();
    const float headY = head.y + breathe * 0.8f;
    const float chinY = headY + walkerChinDrop(r);
    const Pt neckBack{head.x - r * mix(0.80f, 0.72f), chinY - r * mix(0.50f, 0.36f)};
    const Pt neckFront{head.x + r * 0.22f, std::min(g - 9, chinY + 2)};
    const Pt neckControl{(neckBack.x + neckFront.x) / 2, std::min(g - 6, std::max(neckBack.y, neckFront.y) + 5)};
    const Pt scarfTailEnd{neckBack.x - 10, std::min(g - 8, neckBack.y + 13)};
    const Pt scarfTailControl{neckBack.x - 5, neckBack.y + 7};
    drawWalkerNeckAccessory(ctx, neckBack, neckFront, neckControl, 0.82f, 0.22f, scarfTailEnd, scarfTailControl, pose,
                            0, 0);
    const Affine bodyCTM = ctx.ctm();
    ctx.saveGState();
    ctx.translateBy(head.x, headY);
    ctx.rotate(mix(0.04f, 0.16f));
    drawWalkerHead(ctx, Pt{0, 0}, pose, pal, false, 0, false, 1, 0, {body}, bodyCTM);
    ctx.restoreGState();

    // 尾巴最后画：睡着时绕到身前盖住后脚和前爪；尾巴根和身子之间不描线
    ctx.setFillColor(pal.tail);
    ctx.addPath(tailShape);
    ctx.fillPath();
    drawTailBands(ctx, tailShape, tailRoot, tailC1, tailC2, tailEnd, pal.tailBand);
    ctx.saveGState();
    ctx.addRect(Rect{-500, -500, 1200, 1200});
    ctx.addEllipse(Rect{tailRoot.x - 11, tailRoot.y - 11, 22, 22});
    ctx.clip(FillRule::EvenOdd);
    ctx.setStrokeColor(pal.outline);
    ctx.setLineWidth(1.4f);
    ctx.addPath(tailShape);
    ctx.strokePath();
    ctx.restoreGState();
}

/// 睡着时从头顶飘出来的 z：一个接一个往上飘、慢慢变大再淡掉
inline void CatRenderer::drawSleepZs(Canvas& ctx, Pt origin, float facing, float time) {
    ctx.saveGState();
    ctx.setLineCap(LineCap::Round);
    ctx.setLineJoin(LineJoin::Round);
    for (int i = 0; i < 3; ++i) {
        const float phase = std::fmod(time * 0.32f + static_cast<float>(i) / 3, 1.0f);
        const float size = 5 + phase * 6;
        const Pt center{origin.x + facing * (4 + phase * 22), origin.y - phase * 40};
        const float alpha = std::sin(phase * kPi);
        Path z;
        z.move(Pt{center.x - size / 2, center.y - size / 2});
        z.addLine(Pt{center.x + size / 2, center.y - size / 2});
        z.addLine(Pt{center.x - size / 2, center.y + size / 2});
        z.addLine(Pt{center.x + size / 2, center.y + size / 2});
        // 白边 + 蓝灰字：浅色、深色桌面上都看得清
        ctx.setStrokeColor(Color::white(1, 0.85f * alpha));
        ctx.setLineWidth(3.6f);
        ctx.addPath(z);
        ctx.strokePath();
        ctx.setStrokeColor(rgb(0x5B6E93, alpha));
        ctx.setLineWidth(1.7f);
        ctx.addPath(z);
        ctx.strokePath();
    }
    ctx.restoreGState();
}

// MARK: Focus Tomato

/// 番茄形状的厨房计时器：红番茄 + 绿叶蒂，正面一个小表盘，红色扇形是还剩的时间（从 12 点顺时针）。
/// appear 0...1：小猫趴下时番茄从地上「冒」出来（缩放），醒来时收回去
inline void CatRenderer::drawFocusTomato(Canvas& ctx, float centerX, float groundY, float left, float appear) {
    const float grow = std::max(0.0f, std::min(1.0f, appear));
    if (!(grow > 0.02f)) return;
    ctx.saveGState();
    // 以番茄底边中点为原点
    ctx.translateBy(centerX, groundY);
    ctx.scaleBy(grow, grow);
    ctx.setFillColor(Color::white(0, 0.14f));
    ctx.fillEllipse(Rect{-14, -3, 28, 6});
    drawTomatoBody(ctx);
    drawTomatoLeaves(ctx);
    drawTomatoDial(ctx, Pt{0, -11}, 6.4f, left);
    ctx.restoreGState();
}

/// 番茄身子：扁圆，底下暗一点，左上一抹高光
inline void CatRenderer::drawTomatoBody(Canvas& ctx) {
    const Path bodyPath = Path::ellipseIn(Rect{-13, -22, 26, 21});
    ctx.setFillColor(rgb(0xE5483B));
    ctx.addPath(bodyPath);
    ctx.fillPath();
    ctx.saveGState();
    ctx.addPath(bodyPath);
    ctx.clip();
    ctx.setFillColor(rgb(0xB92F25, 0.55f));
    ctx.fillEllipse(Rect{-16, -9, 32, 14});
    ctx.restoreGState();
    ctx.setFillColor(Color::white(1, 0.45f));
    ctx.fillEllipse(Rect{-10, -19, 7, 4});
    ctx.setStrokeColor(rgb(0x8E2A22));
    ctx.setLineWidth(1.1f);
    ctx.addPath(bodyPath);
    ctx.strokePath();
}

/// 叶蒂：五片小叶子 + 一根短梗
inline void CatRenderer::drawTomatoLeaves(Canvas& ctx) {
    ctx.setFillColor(rgb(0x4E9A3A));
    for (int index = 0; index < 5; ++index) {
        const float angle = -kPi / 2 + static_cast<float>(index - 2) * 0.62f;
        const Pt tip{std::cos(angle) * 7, -22 + std::sin(angle) * 3.2f + 2.4f};
        Path leaf;
        leaf.move(Pt{-1.6f, -21.5f});
        leaf.addQuadCurve(tip, Pt{tip.x * 0.4f - 1.5f, tip.y - 2});
        leaf.addQuadCurve(Pt{1.6f, -21.5f}, Pt{tip.x * 0.4f + 1.5f, tip.y + 1});
        ctx.addPath(leaf);
    }
    ctx.fillPath();
    ctx.setStrokeColor(rgb(0x3D7A2C));
    ctx.setLineWidth(1.6f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{0, -22});
    ctx.addLine(Pt{0.8f, -26});
    ctx.strokePath();
}

/// 表盘：米白底 + 红色扇形（还剩多少）
inline void CatRenderer::drawTomatoDial(Canvas& ctx, Pt center, float radius, float left) {
    const Rect face{center.x - radius, center.y - radius, radius * 2, radius * 2};
    ctx.setFillColor(rgb(0xFFF6E8));
    ctx.fillEllipse(face);
    const float fraction = std::max(0.0f, std::min(1.0f, left));
    if (fraction > 0.005f) {
        // 画布 y 向下：从 12 点（-π/2）往顺时针走就是角度增大
        const float start = -kPi / 2;
        ctx.move(center);
        ctx.addArc(center, radius - 1.2f, start, start + fraction * 2 * kPi, false);
        ctx.closePath();
        ctx.setFillColor(rgb(0xF07A6E));
        ctx.fillPath();
    }
    ctx.setStrokeColor(rgb(0x8E2A22));
    ctx.setLineWidth(0.9f);
    ctx.strokeEllipse(face);
}

// MARK: Sign

inline CatRenderer::SignArmGeometry CatRenderer::makeSignGeometry(const WalkerPose& pose, Pt feet, float wk,
                                                                  float limb, float breathe) {
    const float sway = std::sin(pose.time * 3) * 2;
    const float stickBottomY = feet.y - 26;
    const float gripY = feet.y - 49;
    const float gripFrac = (stickBottomY - gripY) / (stickBottomY - signBoardBottom);
    const float gripX = signStickX + sway * gripFrac;
    const Pt armStart{feet.x + 1 * wk, feet.y - 43 + breathe};
    const Pt armControl{feet.x + 15 * wk, feet.y - 31 + breathe * 0.5f};
    const Pt armEnd{gripX - 2.5f * limb, gripY};
    const Path arm = taperedLimb(armStart, armControl, armEnd, 11.5f * limb, 8.0f * limb);
    const float pawW = 12.2f * limb, pawH = 10.2f * limb;
    const Rect pawRect{gripX - pawW * 0.48f, gripY - pawH * 0.50f, pawW, pawH};
    const Path paw = Path::ellipseIn(pawRect);
    return SignArmGeometry{stickBottomY, sway, armStart, armEnd, arm, paw, pawRect};
}

inline void CatRenderer::drawSignStick(Canvas& ctx, const SignArmGeometry& geo, const WalkerPalette& pal, float limb,
                                       const std::function<void(const Path&, Pt, Pt)>& fillLimb,
                                       const std::function<void(const Path&)>& fillPaw) {
    ctx.saveGState();
    ctx.setStrokeColor(rgb(0x8B5A2B));
    ctx.setLineWidth(3.2f);
    ctx.setLineCap(LineCap::Round);
    ctx.move(Pt{signStickX, geo.stickBottomY});
    ctx.addLine(Pt{signStickX + geo.sway, signBoardBottom});
    ctx.strokePath();

    fillLimb(geo.arm, geo.armStart, geo.armEnd);
    fillPaw(geo.paw);
    const Path shoulderBlend =
        Path::ellipseIn(Rect{geo.armStart.x - 10 * limb, geo.armStart.y - 10 * limb, 17 * limb, 17 * limb});
    strokeOuterOutline(ctx, {geo.arm, geo.paw}, pal.outline, 1.4f, {shoulderBlend});
    ctx.setStrokeColor(pal.outline.withAlpha(0.55f));
    ctx.setLineWidth(0.85f);
    ctx.setLineCap(LineCap::Round);
    for (float dy : {0.35f, 0.65f}) {
        const float y = geo.pawRect.minY() + geo.pawRect.height * dy;
        ctx.move(Pt{geo.pawRect.maxX() - 0.5f, y});
        ctx.addQuadCurve(Pt{geo.pawRect.maxX() - 3.6f, y + 0.4f}, Pt{geo.pawRect.maxX() - 2.0f, y - 0.5f});
    }
    ctx.strokePath();
    ctx.restoreGState();
}

/// 牌子：米色小木牌 + 两行字，轻轻晃着引人注意。宽度按字算，不出画布
inline void CatRenderer::drawSignBoard(Canvas& ctx, const WalkerPose& pose) {
    namespace weight = catrenderer_detail::weight;
    if (pose.signLines.empty()) return;
    // 第一行粗体，后面的小字（送信时信的内容占两行）
    const Font fonts[3] = {Font{10.5f, weight::bold}, Font{9, weight::medium}, Font{9, weight::medium}};
    const Color colors[3] = {rgb(0x3A2A1A), rgb(0x7A6A5A), rgb(0x7A6A5A)};
    struct SignLine {
        std::string text;
        Font font;
        Color color;
        Size size;
    };
    std::vector<SignLine> lines;
    for (size_t i = 0; i < pose.signLines.size() && i < 3; ++i) {
        lines.push_back(SignLine{pose.signLines[i], fonts[i], colors[i], ctx.measureText(pose.signLines[i], fonts[i])});
    }
    float widest = 0;
    for (const SignLine& line : lines) widest = std::max(widest, line.size.width);
    const float width = std::min(walkerCanvas.width - 8, widest + 16);
    float height = 8;
    for (const SignLine& line : lines) height += line.size.height;
    const float stickX = pose.facing < 0 ? walkerCanvas.width - signStickX : signStickX;
    const float centerX = std::min(std::max(stickX, width / 2 + 4), walkerCanvas.width - width / 2 - 4);
    // 三行时往上放不下：往下挪，别顶出画布
    const Rect board{centerX - width / 2, std::max(2.0f, signBoardBottom - height), width, height};
    ctx.saveGState();
    // 以木棍顶端为轴轻轻晃
    const Pt pivot{stickX, signBoardBottom};
    ctx.translateBy(pivot.x, pivot.y);
    ctx.rotate(std::sin(pose.time * 3) * 0.04f);
    ctx.translateBy(-pivot.x, -pivot.y);
    const Path path = Path::roundedRectIn(board, 5, 5);
    // ctx.setShadow(offset: (0, 1.5), blur: 3, color: 黑 25%)：画布没有阴影，模拟成往上挪一点、几圈渐淡的描边
    // （CG 的阴影偏移在设备坐标里、y 朝上，2 倍屏上是往上 0.75 个点；模糊半径 3 像素 ≈ 1.5 个点）
    {
        ctx.saveGState();
        ctx.translateBy(0, -0.75f);
        for (float spread : {2.4f, 1.6f, 0.8f}) {
            ctx.setStrokeColor(Color::white(0, 0.04f));
            ctx.setLineWidth(spread);
            ctx.addPath(path);
            ctx.strokePath();
        }
        ctx.restoreGState();
    }
    ctx.setFillColor(rgb(0xFFF6E2));
    ctx.addPath(path);
    ctx.fillPath();
    ctx.setStrokeColor(rgb(0x8B5A2B));
    ctx.setLineWidth(1.6f);
    ctx.addPath(path);
    ctx.strokePath();
    float y = board.minY() + 4;
    for (const SignLine& line : lines) {
        ctx.drawText(line.text, line.font, line.color, Pt{board.midX() - line.size.width / 2, y});
        y += line.size.height;
    }
    ctx.restoreGState();
}

// MARK: Visitor Co-op Overlays

/// 侧身小猫的迷你耳机（随转身朝向连续过渡：正脸时双耳罩，3/4 时弯梁 + 近侧耳罩）
inline void CatRenderer::drawSideHeadphones(Canvas& ctx, float r, const Color& accent, float yaw) {
    const float a = std::fabs(yaw);
    const float dir = yaw >= 0 ? 1.0f : -1.0f;
    ctx.saveGState();
    if (a < 0.65f) {
        // 正脸对称双耳罩 + 头顶弧线
        const float frontAlpha = 1 - a / 0.65f;
        ctx.setAlpha(frontAlpha);
        Path band;
        band.move(Pt{-r * 1.01f, -r * 0.06f});
        band.addQuadCurve(Pt{r * 1.01f, -r * 0.06f}, Pt{0, -r * 1.10f});
        ctx.setStrokeColor(rgb(0x23252C));
        ctx.setLineWidth(3.0f);
        ctx.setLineCap(LineCap::Round);
        ctx.addPath(band);
        ctx.strokePath();
        for (float side : {-1.0f, 1.0f}) {
            const Rect cupRect{side * r * 1.03f - r * 0.17f, -r * 0.24f, r * 0.34f, r * 0.52f};
            const Path cup = Path::roundedRectIn(cupRect, r * 0.16f, r * 0.16f);
            ctx.setFillColor(rgb(0x23252C));
            ctx.addPath(cup);
            ctx.fillPath();
            ctx.setStrokeColor(accent.withAlpha(0.9f));
            ctx.setLineWidth(1.2f);
            ctx.addPath(cup);
            ctx.strokePath();
        }
    }
    if (a > 0.2f) {
        ctx.setAlpha(std::min(1.0f, (a - 0.2f) / 0.5f));
        const float cupX = -r * 0.68f * dir;
        Path band;
        band.move(Pt{cupX, -r * 0.05f});
        band.addQuadCurve(Pt{r * 0.20f * dir, -r * 0.80f}, Pt{-r * 0.42f * dir, -r * 0.98f});
        ctx.setStrokeColor(rgb(0x23252C));
        ctx.setLineWidth(3.2f);
        ctx.setLineCap(LineCap::Round);
        ctx.addPath(band);
        ctx.strokePath();

        const Rect cupRect{cupX - r * 0.21f, -r * 0.24f, r * 0.42f, r * 0.56f};
        const Path cup = Path::roundedRectIn(cupRect, r * 0.21f, r * 0.21f);
        ctx.setFillColor(rgb(0x23252C));
        ctx.addPath(cup);
        ctx.fillPath();
        ctx.setStrokeColor(accent.withAlpha(0.9f));
        ctx.setLineWidth(1.3f);
        ctx.addPath(cup);
        ctx.strokePath();
        ctx.setFillColor(rgb(0x3A3F4B));
        ctx.fillEllipse(cupRect.insetBy(r * 0.09f, r * 0.11f));
    }
    ctx.restoreGState();
}

/// 客人猫吃小鱼干：小鱼干从上方掉进胸前，分三口啃完 + 碎渣 + 满足爱心
inline void CatRenderer::drawVisitorFishOverlay(Canvas& ctx, const WalkerPose& pose, float age) {
    const float localHoldX = walkerFeet.x + 26;
    const float holdX = pose.facing < 0 ? walkerCanvas.width - localHoldX : localHoldX;
    const float holdY = walkerFeet.y - 54;
    const float fall = 0.45f;
    float fishY;
    if (age < fall) {
        const float t = age / fall, c = 1.6f;
        const float e = 1 + (c + 1) * std::pow(t - 1, 3.0f) + c * std::pow(t - 1, 2.0f);
        fishY = 26 + (holdY - 26) * e;
    } else {
        fishY = holdY;
    }
    const int bites = age >= 2.65f ? 3 : (age >= 1.95f ? 2 : (age >= 1.25f ? 1 : 0));
    drawFish(ctx, Pt{holdX, fishY}, bites, 0.92f, pose.facing < 0 ? 0.12f : -0.12f, pose.facing < 0);

    const float biteTimes[3] = {1.25f, 1.95f, 2.65f};
    for (int biteIndex = 0; biteIndex < 3; ++biteIndex) {
        const float dt = age - biteTimes[biteIndex];
        if (!(dt >= 0 && dt < 0.45f)) continue;
        const float alpha = std::max(0.0f, 1 - dt / 0.45f);
        ctx.saveGState();
        ctx.setFillColor(rgb(0xF6C358, alpha));
        for (int j = 0; j < 4; ++j) {
            const float seed = static_cast<float>(biteIndex * 4 + j);
            const float vx = std::cos(seed * 2.1f) * 26;
            const float vy = -16 + std::sin(seed * 1.7f) * 10;
            const float px = holdX + vx * dt;
            const float py = holdY + vy * dt + 180 * dt * dt;
            ctx.fillEllipse(Rect{px - 1.8f, py - 1.8f, 3.6f, 3.6f});
        }
        ctx.restoreGState();
    }

    // VisitorReaction.duration(of: .feed)（VisitInteraction.swift，串门互动第三期才移植）：吃小鱼干演 3.6 秒
    const float total = 3.6f;
    if (age >= 2.70f && age < total) {
        const float p = (age - 2.70f) / std::max(0.1f, total - 2.70f);
        const float alpha = std::sin(std::min(1.0f, p) * kPi);
        const float headX = walkerFeet.x + pose.facing * 24;
        drawSmallHeart(ctx, Pt{headX, 76 - p * 18}, 9, alpha);
    }
}

/// 悬停撸客猫时从头顶飘起的爱心
inline void CatRenderer::drawVisitorPetHearts(Canvas& ctx, const WalkerPose& pose) {
    const float headX = walkerFeet.x + pose.facing * 12;
    const float baseY = pose.pose == RoamPose::curl ? 112.0f : 66.0f;
    for (int i = 0; i < 2; ++i) {
        const float phase = std::fmod(pose.time * 0.75f + static_cast<float>(i) * 0.5f, 1.0f);
        const float x = headX + (i == 0 ? -12.0f : 12.0f) + std::sin(phase * kPi * 2) * 3;
        const float y = baseY - phase * 24;
        const float alpha = std::sin(phase * kPi) * std::min(1.0f, pose.petting);
        drawSmallHeart(ctx, Pt{x, y}, 7.5f + phase * 2, alpha);
    }
}

/// 听歌时从头顶飘起的小音符
inline void CatRenderer::drawVisitorMusicNotes(Canvas& ctx, const WalkerPose& pose, const Color& color) {
    const float headX = walkerFeet.x + pose.facing * 10;
    const char* glyphs[2] = {"♪", "♫"};
    for (int i = 0; i < 2; ++i) {
        const float phase = std::fmod(pose.time * 0.52f + static_cast<float>(i) * 0.5f, 1.0f);
        const float alpha = std::sin(phase * kPi) * 0.9f;
        if (!(alpha > 0.04f)) continue;
        const float x = headX + (i == 0 ? -16.0f : 16.0f) + std::sin(phase * kPi * 2) * 4;
        const float y = 62 - phase * 24;
        ctx.drawText(glyphs[i], Font{11 + phase * 2, catrenderer_detail::weight::bold}, color.withAlpha(alpha),
                     Pt{x, y});
    }
}

inline void CatRenderer::drawSmallHeart(Canvas& ctx, Pt center, float size, float alpha) {
    if (!(alpha > 0.02f)) return;
    ctx.saveGState();
    ctx.translateBy(center.x, center.y);
    const float s = size / 10;
    Path p;
    p.move(Pt{0, 3.5f * s});
    p.addCurve(Pt{-5 * s, -1.5f * s}, Pt{-3.5f * s, 1.5f * s}, Pt{-5 * s, -0.2f * s});
    p.addArc(Pt{-2.5f * s, -2 * s}, 2.5f * s, kPi, 0, false);
    p.addArc(Pt{2.5f * s, -2 * s}, 2.5f * s, kPi, 0, false);
    p.addCurve(Pt{0, 3.5f * s}, Pt{5 * s, -0.2f * s}, Pt{3.5f * s, 1.5f * s});
    p.closeSubpath();
    ctx.setFillColor(rgb(0xFF6B9E, alpha));
    ctx.addPath(p);
    ctx.fillPath();
    ctx.restoreGState();
}

}  // namespace coolcat
