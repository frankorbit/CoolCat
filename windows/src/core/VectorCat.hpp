#pragma once
#include "AnimationPack.hpp"
#include "CatPhysics.hpp"
#include "VisitFight.hpp"
#include "CatRoam.hpp"
#include "Trinkets.hpp"
#include <array>
#include <limits>

namespace coolcat::animation {
using Wounds=std::unordered_set<FightInjury>;
inline bool vectorPet(const std::string& id) {
#ifdef COOLCAT_VECTOR
    return id=="siamese-v2" || id=="calico-v2" || id=="tiger-v2";
#else
    (void)id;
    return false;
#endif
}

struct VectorFrame {
    Canvas& canvas;
    const CatPhysics* physics=nullptr;
    std::optional<Trinket> item;
    std::optional<Pt> mouth;
    explicit VectorFrame(Canvas& c):canvas(c) {}
#define VC_FIELD(name) double name=0;
#include "VectorFields.inc"
#undef VC_FIELD
    double extra[int(PhysicalKey::f12)+1]={};
    void look(const Wounds& wounds,CatAccessory gear,bool santa) {
        accessory=int(gear);
        for(auto w:wounds) injuries+=1<<int(w);
        santaHat=santa;
    }
#ifdef COOLCAT_VECTOR
    bool render();
#else
    bool render() { return false; }
#endif
};
inline double optionalNumber(std::optional<float> v) {
    return v.value_or(std::numeric_limits<float>::quiet_NaN());
}
inline bool desk(Canvas& c,const CatPhysics& p,const CatSettings& settings) {
    auto id=settings.customPetID.value_or("");
    if(!vectorPet(id)) return false;
    VectorFrame f(c);
    f.physics=&p;
    f.skinIndex=id=="tiger-v2" ? 2 : (id=="calico-v2" ? 1 : 0);
    f.look(MyInjuries::shared().state.current(now()),settings.accessory,p.capIsSanta);
    f.keyboardTheme=int(settings.keyboardTheme);
    f.showKeyLegends=settings.showKeyLegends;
    f.leftKey=int(p.leftTap.key); f.leftTime=p.leftTap.started;
    f.rightKey=int(p.rightTap.key); f.rightTime=p.rightTap.started;
    f.footKey=p.vectorFootKey?int(*p.vectorFootKey):-1;
    f.nuzzle=p.vectorNuzzle();
    f.idle=p.currentIdleAction?int(*p.currentIdleAction):-1;
    f.idleAge=p.currentIdleAction?p.idleProgress()*duration(*p.currentIdleAction):0;
    f.lastBusy=p.siameseLastBusy;
    f.strokeX=p.vectorStroke?p.vectorCursor().x:NAN;
    f.strokeY=p.vectorCursor().y;
    f.isSipping=p.isSipping();
    auto swat=p.swatStreak();
    f.swatX=swat?swat->paw.x:NAN;
    if(swat) { f.swatY=swat->paw.y; f.swatExtension=swat->extension; f.swatLeft=p.vectorSwatLeft(); }
    auto gift=p.giftPoint();
    f.giftX=gift?gift->x:NAN;
    if(gift) { f.giftY=gift->y; f.giftPush=p.giftPush(); }
    f.mouseX=p.mouseOffset.point().x;
    f.mouseY=p.mouseOffset.point().y;
    const auto& o=p.overlay;
    f.leftPawX=o.leftPaw?o.leftPaw->x:NAN;
    if(o.leftPaw) f.leftPawY=o.leftPaw->y;
    f.rightPawX=o.rightPaw?o.rightPaw->x:NAN;
    if(o.rightPaw) f.rightPawY=o.rightPaw->y;
    f.danceOffset=o.headOffsetY;
    f.danceTilt=o.headTilt;
    f.time=p.time;
    f.catAway=p.catAway;
    f.sleepiness=p.sleepiness;
    f.petHeadIntensity=p.petHeadIntensity;
    f.leftPawOnMouse=p.leftPawOnMouse;
    f.isHoldingProp=p.isHoldingProp;
    f.fishBites=p.fishBites;
    f.shushTimer=p.shushTimer;
    f.groomTimer=p.groomTimer;
    f.peaceTimer=p.peaceTimer;
    f.danceAmount=p.danceAmount;
    f.beatPhase=p.beatPhase;
    f.leftPawTyping=p.leftPawTyping;
    f.rightPawTyping=p.rightPawTyping;
    f.playStalk=p.playStalk;
    f.playWiggle=p.playWiggle;
    f.feedAge=optionalNumber(p.feedAge);
    f.feedRefuseAge=optionalNumber(p.feedRefuseAge);
    f.saveStampAge=optionalNumber(p.saveStampAge);
    f.crownPop=p.crownPop.value;
    f.nightCap=p.nightCap.value;
    f.headphonesOn=p.headphonesOn.value;
    f.headTilt=p.headTilt.value;
    f.capSway=p.capSway.value;
    f.hindFootActive=p.hindFootActive.value;
    f.mousePressLeft=p.mousePressLeft.value;
    f.mousePressRight=p.mousePressRight.value;
    f.headOffsetY=p.headOffsetY.value;
    f.bodyShiftX=o.bodyShiftX;
    f.bodyTilt=o.bodyTilt;
    f.headYaw=o.headYaw;
    f.headPitch=o.headPitch;
    f.squash=o.squash;
    f.mouthOpen=o.mouthOpen;
    f.eyeClosure=o.eyeClosure;
    f.tailBoost=o.tailBoost;
    f.leftPawWeight=o.leftPawWeight;
    f.rightPawWeight=o.rightPawWeight;
    for(const auto& key:p.keyGlow) f.extra[int(key.first)]=key.second;
    return f.render();
}

template<class Pose>
bool walker(Canvas& c,const Pose& p,const std::string& id,CatAccessory accessory,bool guest,
            std::optional<Pt>& mouth) {
    auto pack=guest?library.get(1,id):nullptr;
    if(vectorPet(id)) {
        VectorFrame f(c);
        f.mode=pack?3:1;
        f.skinIndex=id=="tiger-v2" ? 2 : (id=="calico-v2" ? 1 : 0);
        f.look(p.injuries,accessory,p.santaHat);
        f.pose=int(p.pose);
        f.peekEdge=p.peekEdge?int(*p.peekEdge):-1;
        f.trinket=p.trinket.has_value();
        f.item=p.trinket;
        f.trickKind=p.trick;
        f.time=p.time;
        f.headphones=p.headphones;
        f.poseAge=p.poseAge;
        f.sitRemaining=optionalNumber(p.sitRemaining);
        f.phase=p.phase;
        f.facing=p.facing;
        f.air=p.air;
        f.blink=p.blink;
        f.peekReveal=p.peekReveal;
        f.sink=p.sink;
        f.curl=p.curl;
        f.hunting=p.hunting;
        f.shake=p.shake;
        f.pawSnow=p.pawSnow;
        f.tap=p.tap;
        f.skidding=p.skidding;
        f.kickTime=p.kickTime;
        f.kickAngle=p.kickAngle;
        f.petting=p.petting;
        f.trickProgress=p.trickProgress;
        f.feedAge=optionalNumber(p.feedAge);
        f.runBlend=optionalNumber(p.runBlend);
        f.moveBlend=optionalNumber(p.moveBlend);
        f.crouchProgress=optionalNumber(p.crouchProgress);
        f.landProgress=optionalNumber(p.landProgress);
        f.turnScale=optionalNumber(p.turnScale);
        f.musicBeat=optionalNumber(p.musicBeat);
        if(f.render()) { mouth=f.mouth; return true; }
    }
    // Only visitors use the network atlas. Prefer the live rig if a clip is absent.
    if(!pack) return false;
    bool left=p.facing<0,loop=false;
    double cycles=p.phase/6.283185307179586, t=0;
    std::string key;
    switch(p.pose) {
        case RoamPose::stand: key="stand"; t=p.time/3.7; loop=true; break;
        case RoamPose::walk: key="walk"; t=cycles*44/pack->walkStride; loop=true; break;
        case RoamPose::run: key="run"; t=cycles*88/pack->runStride; loop=true; break;
        case RoamPose::climb: key="climb"; t=cycles; loop=true; break;
        case RoamPose::sit: key="sit"; t=p.poseAge/3.7; break;
        case RoamPose::peek: key=p.peekEdge==RoamEdge::bottom?"peek":"sidePeek"; t=p.peekReveal; left=p.peekEdge==RoamEdge::left; break;
        case RoamPose::crouch: key="crouch"; t=p.crouchProgress.value_or(0.5f); break;
        case RoamPose::air: key="air"; t=p.air; break;
        case RoamPose::land: key="land"; t=p.landProgress.value_or(0.5f); break;
        case RoamPose::stalk: key="stalk"; t=p.poseAge/3.7; break;
        case RoamPose::wiggle: key="wiggle"; t=p.poseAge/1.6; break;
        case RoamPose::sign: key="sign"; t=p.poseAge/1.5; break;
        case RoamPose::curl: key="curl"; t=p.curl; break;
        case RoamPose::pawShake: key="pawShake"; t=p.shake; break;
        case RoamPose::bodyShake: key="bodyShake"; t=p.shake; break;
        case RoamPose::knockTap: key="tap"; t=p.tap; break;
        case RoamPose::kick: key="kick"; t=p.kickTime/1.5; break;
    }
    auto frame=pack->frame(key,t,loop);
    if(frame) {
        c.saveGState();
        if(p.sink>0) { c.clipTo({0,0,190,180}); c.translateBy(0,p.sink*110); }
        if(left) { c.translateBy(190,0); c.scaleBy(-1,1); }
        bool ok=pack->paint(c,frame,{0,0,190,190});
        c.restoreGState();
        if(ok) return true;
    }
    return vectorPet(id) && walker(c,p,id,accessory,false,mouth);
}
} // namespace coolcat::animation
