#pragma once
#include <functional>
#include <array>
#include "../../../shared/Arcade/XiaoheiArena.h"
#include "ArenaMatch.hpp"
#include "CatRenderer.hpp"
#include "ArenaArt.hpp"

namespace coolcat {

// Populated lazily by the Windows resource loader. Core rendering stays
// independent of Win32, so the same scene can be exercised on a test canvas.
class ArenaRise {
    static inline std::vector<uint8_t> bytes;
    static bool layer(Canvas& c, int i) {
        const auto start = riseOffset(bytes.data(), i);
        return c.drawWebP(bytes.data()+start, riseOffset(bytes.data(),i+1)-start,
                          riseWidth,riseHeight,Rect{0,0,1280,720});
    }

public:
    static bool isXiaohei(const std::optional<CatProfile>& card) {
        return card && xhPet((card->petSpec ? card->petSpec->id : card->petID.value_or("")).c_str());
    }
    static void stance(Canvas& c,double t,double facing,double air,double crouch,double shake,double tap) {
        Paint ink{c};
        c.saveGState();
        c.translateBy(CatRenderer::walkerFeet.x,CatRenderer::walkerFeet.y);
        xhStance(ink.brush(),t,facing,air,crouch,shake,tap);
        c.restoreGState();
    }
private:
    static void fighter(Canvas& c, const std::optional<CatProfile>& profile, std::string name, int side, double t, bool hideBody) {
        const auto p = riseActor(t,side);
        if (p.age < -0.76) return;
        if(!hideBody) {
            CatRenderer::WalkerPose pose;
            pose.pose = p.age<0 ? RoamPose::air : p.land<1 ? RoamPose::land :
                        p.tap>0 && p.tap<1 ? RoamPose::knockTap : RoamPose::stand;
            pose.poseAge = float(std::max(0.,p.age));
            pose.facing = float(-side);
            pose.time = float(t);
            pose.phase = float(t*8);
            pose.air = float(p.air);
            pose.tap = float(p.tap);
            pose.landProgress = float(p.land);
            if (profile) {
                if (profile->injuries) for (const auto& name : *profile->injuries)
                    if (auto injury=FightInjuryFromRaw(name)) pose.injuries.insert(*injury);
                pose.santaHat = profile->siameseSanta.value_or(false);
            }
            const float scale = float(riseScale(t,profile && (profile->petID=="siamese-v2" || profile->petID=="calico-v2" || profile->petID=="tiger-v2")));
            c.saveGState();
            c.setFillColor(Color::hex(0x090622,0.56f*float(riseEase((p.age+.41)/.41))));
            c.fillEllipse(Rect{float(p.x-124),465,248,44});
            c.translateBy(float(p.x),float(p.y));
            c.scaleBy(scale,scale);
            c.translateBy(-CatRenderer::walkerFeet.x,-CatRenderer::walkerFeet.y);
            if(isXiaohei(profile)) stance(c,t,-side,p.age<0,0,0,p.tap);
            else CatRenderer::drawing(profile,[&]{ CatRenderer::drawWalker(c,pose); });
            c.restoreGState();
        }

        if (p.age >= 0.04) {
            Font font{30,0.56f};
            const float width = c.measureText(name,font).width;
            if (width > 180) font.size = std::max(18.f,5400.f/width);
            std::string label = name;
            while (!name.empty() && c.measureText(label,font).width > 180) {
                size_t i=name.size()-1;
                while (i && (name[i]&0xc0)==0x80) --i;
                name.resize(i);
                label=name+"…";
            }
            auto size = c.measureText(label,font);
            c.drawText(label,font,Color::white(1,float(riseEase((p.age-.04)/.18))),Pt{float(p.tagX)-size.width/2,98-size.height/2});
        }
    }
public:
    static inline std::function<std::vector<uint8_t>()> load;
    static bool available() {
        if (load) {
            auto frames=load();
            load=nullptr;
            if (riseValid(frames.data(),frames.size())) bytes=std::move(frames);
        }
        return !bytes.empty();
    }
    static bool draw(Canvas& c,const ArenaMatch& m,double t,int dodge=0,
                     const std::function<void(double)>& nativeDodge={}) {
        if (!available()) return false;
        const auto camera=riseCamera(t);
        c.saveGState();
        const float scale=ArenaArt::canvas.width/1280;
        c.scaleBy(scale,scale);
        c.translateBy(0,176);
        c.clipTo(Rect{0,0,1280,720});
        if (camera.opacity<1) {
            c.setAlpha(float(camera.opacity));
            c.beginTransparencyLayer();
        }
        c.translateBy(float(camera.x),float(camera.y));
        c.scaleBy(float(camera.zoom),float(camera.zoom));
        c.translateBy(-640,-360);
        bool ok=layer(c,camera.frame);
        if (ok) {
            const bool step=dodge && t>=9.92 && t<10.94;
            fighter(c,m.homeCard(),m.myName,-1,t,step && dodge>0);
            fighter(c,m.opponent,m.opponent.displayName(),1,t,step && dodge<0);
            if(step && nativeDodge) {
                nativeDodge((t-10.43)/.51);
            } else if(step) {
                Paint paint{c};
                const double u=(t-10.43)/.51;
                c.saveGState();
                c.translateBy(640,486);
                c.scaleBy(dodge*2.2f,2.2f);
                c.translateBy(float(-39*u*u),0);
                for(int layer=0;layer<2;++layer) xhDraw(paint.brush(),XHStep,u,t-10.43,1,layer);
                c.restoreGState();
            }
            if (camera.frame>=riseFront) layer(c,camera.frame+riseFrames-riseFront);
        }
        if (camera.opacity<1) c.endTransparencyLayer();
        c.restoreGState();
        return ok;
    }

    // Shared arena art calls back into the native canvas for paths and text.
    struct Paint {
        Canvas& c;
        std::array<std::string,11> labels{};
        RiseBrush brush() {
            return {this, [](void* p,const double* v,int n,uint32_t rgb,double alpha){
                auto& g=static_cast<Paint*>(p)->c;
                g.setFillColor(Color::hex(rgb,float(alpha)));
                g.beginPath();
                g.move(Pt{float(v[0]),float(v[1])});
                for(int i=1;i<n;i++)g.addLine(Pt{float(v[i*2]),float(v[i*2+1])});
                g.closePath();
                g.fillPath();
            }, [](void* p,int id,double x,double y,double width,double size,uint32_t rgb,double alpha){
                auto& paint=*static_cast<Paint*>(p);
                auto& g=paint.c;
                std::string name=paint.labels[id],label=name;
                Font font{float(size),.56f};
                auto measured=g.measureText(name,font);
                if(measured.width>width)font.size*=float(std::max(.68,width/measured.width));
                while(!name.empty() && g.measureText(label,font).width>width){
                    size_t i=name.size()-1;
                    while(i && (name[i]&0xc0)==0x80)--i;
                    name.resize(i);
                    label=name+"…";
                }
                measured=g.measureText(label,font);
                g.drawText(label,font,Color::hex(rgb,float(alpha)),Pt{float(x)-measured.width/2,float(y)-measured.height/2});
            }};
        }
    };

    static inline std::array<std::vector<uint8_t>,riseTitleCount> titles;
    static void drawTitle(Canvas& c,const std::string& name,double age,double remaining,bool left,bool tigerFinale=false,const std::vector<uint8_t>* icon=nullptr) {
        if(age<=0 || remaining<=0) return;
        const auto title=riseTitle(name.c_str(),age,remaining,available(),left);
        const auto p=tigerFinale && available()?riseTigerFinaleTitle(title):title;
        c.saveGState();
        c.setAlpha(float(p.alpha));
        const Rect bounds{float(p.x-p.width/2),float(p.y-p.height/2),float(p.width),float(p.height)};
        bool drawn=false;
        if(icon && !icon->empty()) c.drawWebP(icon->data(),icon->size(),64,64,
            Rect{bounds.x-38,float(p.y-17),34,34});
        if(p.index>=0) {
            const auto& data=titles[p.index];
            drawn=!data.empty() && c.drawWebP(data.data(),data.size(),riseTitleWidth,riseTitleHeight,bounds);
        }
        if(!drawn) {
            Paint paint{c};
            paint.labels[0]=name;
            auto b=paint.brush();
            b.label(b.ctx,0,p.x,p.y+2,p.width,35,0x200d03,1);
            b.label(b.ctx,0,p.x,p.y,p.width,35,0xffda61,1);
        }
        c.restoreGState();
    }

    static void live(Canvas& c,const ArenaMatch& m,double t,const std::string& skill,
                     const std::pair<ArenaArt::Plate,ArenaArt::Plate>* plates=nullptr) {
        const auto& s=m.script;
        auto round=s.round(t);
        auto last=std::find_if(s.strikes.rbegin(),s.strikes.rend(),[t](const auto& strike){return strike.time<=t;});
        bool hit=last!=s.strikes.rend();
        const auto lines=m.resultLines();
        RiseBeat beat{t,hit?t-last->time:-1,round?round->age:-1,s.knockout?t-s.fightEnd():-1,
            t-s.verdictEnd(),t-s.awardEnd(),hit && last->heavy,!skill.empty(),m.iWon()?-1:1,int(lines.size()),s.cloudTime(t)?0:s.strikeCount(t)};
        Paint ink{c};
        auto brush=ink.brush();
        c.saveGState();
        c.scaleBy(600.f/1280,600.f/1280);
        c.translateBy(0,176);
        c.clipTo(Rect{0,0,1280,720});
        c.translateBy(640,360);
        c.scaleBy(1.034f,1.034f);
        c.translateBy(-640,-360);
        if(!plates){
            layer(c,riseStageFrame(t-ArenaScript::faceOffEnd,beat.exitAge));
            riseLights(brush,beat);
        } else if(beat.exitAge<0) {
            int index=round?round->index:0;
            const auto& a=plates->first;
            const auto& b=plates->second;
            ink.labels={a.name,"战力 "+std::to_string(a.power),b.name,"战力 "+std::to_string(b.power),skill,
                !s.ranked() && index==2?"决胜回合":index==5?"加赛":"第 "+std::to_string(index+1)+" 回合",
                m.spectatorResult?m.spectatorResult->title:m.iWon()?"你赢了！":"你输了",
                lines[0],lines[1],lines.size()>2?lines[2]:"",std::to_string(beat.combo)+" 连击"};
            if(beat.resultAge<0 && beat.koAge<0){
                layer(c,riseHUD);
                risePlate(brush,-1,a.health,a.trailing,a.rage);
                risePlate(brush,1,b.health,b.trailing,b.rage);
            }
            riseTitles(brush,beat);
        }
        c.restoreGState();
    }
};
} // namespace coolcat
