#pragma once
#include "AnimationPack.hpp"
#include "CatPhysics.hpp"
#include "VisitFight.hpp"
#include "CatRoam.hpp"

namespace coolcat { namespace animation {
using Wounds=std::unordered_set<FightInjury>;
constexpr Rect screen{0,0,360,320};
inline void dress(Canvas& c,const Pack& local,const Frame& frame,bool side,const Wounds& wounds,
                  CatAccessory accessory,bool cap=false,bool santa=false,bool crown=false,bool headphones=false) {
    auto place=[&](const std::string& node,const std::string& name) {
        auto anchor=frame.marks.find(node); if(anchor==frame.marks.end()) return;
        auto f=local.frame((side?"side-":"face-")+name); if(!f) return;
        c.saveGState();
        c.concatCTM(anchor->second);
        if(name=="bump" && (cap||crown||wounds.count(FightInjury::headBandage))) c.translateBy(-13,7);
        if(name=="headBandage" && (cap||crown)) c.translateBy(0,5);
        local.paint(c,f,{-90,-80,180,160});
        c.restoreGState();
    };
    if(accessory!=CatAccessory::none)
        place(accessory==CatAccessory::scarf||accessory==CatAccessory::bell?"neck":"head",rawValue(accessory));
    if(headphones) place("head","headphones");
    for(auto wound:{FightInjury::blackEye,FightInjury::swollenFace,FightInjury::bodyWound,FightInjury::tornEar,
                    FightInjury::headBandage,FightInjury::bump,FightInjury::limp}) {
        if(wounds.count(wound)) place(wound==FightInjury::bodyWound?"hip":wound==FightInjury::limp?"wrist":"head",rawValue(wound));
    }
    if(crown) place("head","crown");
    else if(cap) place("head",santa?"santa":"cap");
}
inline bool desk(Canvas& c,const CatPhysics& p,const CatSettings& settings) {
    auto local=library.get(3); if(!local) return false;
    auto keys=local->frame("desk-"+std::to_string(int(settings.keyboardTheme))+"-"+(settings.showKeyLegends?"1":"0"));
    if(!keys) return false;
    auto keyboard=[&](){
        if(!local->paint(c,keys,screen)) return false;
        for(const auto& pair:p.keyGlow) {
            auto& table=KeyboardLayout::lookup();
            auto it=table.find(visualKey(pair.first));
            if(it==table.end()||pair.second<0.01f) continue;
            Pt pt=it->second.normalizedCenter();
            float u=1-pt.x,v=1-pt.y;
            float x=42+(244+720*u+v*(26+78*u))*276/1254;
            float y=23+(1021-34*u+v*(146-17*u))*276/1254;
            c.setFillColor({1,0.72f,0.18f,pair.second*0.72f});
            c.fillEllipse({x-5,y-3.5f,10,7});
        }
        return true;
    };
    if(p.catAway) return keyboard();
    auto wounds=MyInjuries::shared().state.current(now());
    const std::string prefix=wounds.count(FightInjury::limp)?"hurt-":"";
    std::string name="rest";
    double t=p.time/8;
    const double tap=p.time-p.lastDeskTap;
    bool loop=false;
    if(tap>=0 && tap<0.4) { name=std::string("key-")+rawValue(p.deskKey); t=tap/0.4; }
    else if(p.feedAge) { name="eat"; t=*p.feedAge/4.1; }
    else if(p.mouseReach>0.01f) { name="mouse"; t=p.mouseReach; }
    else if(p.heldProp && p.isHoldingProp) {
        name=*p.heldProp==CatPhysics::HeldProp::milk?"drink-milk":*p.heldProp==CatPhysics::HeldProp::water?"drink-water":"drink-coffee";
        t=std::fmod(p.propAge,6.0)/6;
    } else if(p.petHeadIntensity>0.04f || p.petBodyIntensity>0.04f) {
        name="pet"; t=std::max(p.petHeadIntensity,p.petBodyIntensity);
    } else if(p.time-p.nuzzleStart<6.28) { name="nuzzle"; t=(p.time-p.nuzzleStart)/6.28; }
    else if(p.currentIdleAction) { name="idle-"+std::to_string(int(*p.currentIdleAction)); t=p.idleProgress(); }
    else {loop=true; if(p.sleepiness>0.5f) name="sleep";}
    auto fg=local->frame(prefix+name,t,loop);
    auto bg=local->frame(prefix+(name.rfind("key-",0)==0?"key-j":name)+"-body",t,loop);
    if(!bg||!fg||!local->paint(c,bg,screen)) return false;
    dress(c,*local,*bg,false,wounds,settings.accessory,p.nightCap.value>0.3f,p.capIsSanta,p.crownPop.value>0.3f,p.headphonesOn.value>0.3f);
    return keyboard()&&local->paint(c,fg,screen);
}
template<class Pose>
bool walker(Canvas& c,const Pose& p,const std::string& id,CatAccessory accessory,bool guest) {
    const auto local=id=="siamese-v2"?library.get(3):nullptr;
    auto pack=library.get(1,id);
    const bool limp=p.injuries.count(FightInjury::limp)>0;
    const bool dressed=!p.injuries.empty()||p.santaHat||p.headphones||accessory!=CatAccessory::none;
    bool useLocal=local && (!guest||dressed||p.feedAge||!pack);
    if(!useLocal&&!pack) return false;
    bool left=p.facing<0,loop=false;
    double cycles=p.phase/6.283185307179586, t=0;
    std::string key;
    switch(p.pose) {
        case RoamPose::stand: key="stand"; t=p.time/3.7; loop=true; break;
        case RoamPose::walk: key="walk"; t=cycles*44/(useLocal?59.28:pack->walkStride); loop=true; break;
        case RoamPose::run: key="run"; t=cycles*88/(useLocal?163.8:pack->runStride); loop=true; break;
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
    if(p.trick>=0 && p.trick<5 && pack && !dressed) {
        static constexpr const char* names[]={"backflip","wave","doubleHop","arch","butterfly"};
        if(pack->clips.count(names[p.trick])) {
            key=names[p.trick]; useLocal=false; t=p.trickProgress; loop=false;
        }
    }
    if(p.feedAge && local) { useLocal=true; key="feed"; t=*p.feedAge/4.1; loop=false; }
    if(useLocal) { pack=local; key=(limp?"hurt-roam-":"roam-")+key; }
    auto f=pack->frame(key,t,loop); if(!f) return false;
    c.saveGState();
    if(p.sink>0) {c.clipTo({0,0,190,180}); c.translateBy(0,p.sink*110);}
    if(left) { c.translateBy(190,0); c.scaleBy(-1,1); }
    bool ok=pack->paint(c,f,useLocal?screen:Rect{0,0,190,190});
    if(ok&&useLocal&&dressed) dress(c,*local,*f,true,p.injuries,accessory,p.santaHat,p.santaHat,false,p.headphones);
    c.restoreGState();
    return ok;
}
} }
