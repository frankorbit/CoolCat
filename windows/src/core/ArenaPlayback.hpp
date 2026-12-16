#pragma once
#include "ArenaMatch.hpp"
#include "ArenaRise.hpp"
#include "SiamesePlayback.hpp"
#include "FightBrawlFX.hpp"
namespace coolcat { namespace animation {
struct ArenaPlayback {
    using Side=ArenaScript::Side;
    struct Cue {
        Pack::Ptr pack;
        const Skill* skill=nullptr;
        Side side=Side::challenger;
        double start=0,hit=0,end=0;
    };
    std::vector<Cue> plan;
    std::array<Pack::Ptr,2> packs;
    void prepare(const ArenaMatch& m) {
        plan.clear();
        auto identify=[](const CatProfile& p){return p.petSpec?p.petSpec->id:p.petID.value_or("");};
        packs[int(m.mySide)]=library.get(2,m.homeCard()?identify(*m.homeCard()):CatSettings::shared().customPetID.value_or(""));
        packs[1-int(m.mySide)]=library.get(2,identify(m.opponent));
        const auto& script=m.script;
        auto cue=[&](Side side,double a,double hit,double b,const std::string& slot,size_t index,const std::string& id="") {
            auto pack=packs[int(side)];
            if(!pack||a>=hit||b<=hit) return;
            std::vector<const Skill*> pool;
            for(const auto& s:pack->skills)
                if(id.empty()?s.slot==slot:s.id==id) pool.push_back(&s);
            if(pool.empty()) return;
            size_t start=pool.size()>(slot=="attack"?3u:1u)?uint64_t(script.seed)%pool.size():0;
            auto skill=pool[(start+index)%pool.size()];
            if(id.empty()&&skill->chance<100&&SplitMix::hash({int(script.seed),int(hit*1000),int(side)})*100>=skill->chance) return;
            if(!plan.empty()) plan.back().end=std::min(plan.back().end,a);
            plan.push_back({pack,skill,side,a,hit,b});
        };
        if(script.ranked()) {
            for(size_t i=0;i<script.actions.size()&&i<script.strikes.size();++i) {
                const auto& event=script.actions[i];
                const auto& s=script.strikes[i];
                double next=i+1<script.actions.size()?script.actions[i+1].start:script.fightEnd();
                cue(event.miss?ArenaScript::other(s.attacker):s.attacker,event.start,s.time,
                    std::min(next,s.time+0.35),"",0,event.miss?"dodge":event.id);
            }
            return;
        }
        for(auto side:{Side::challenger,Side::challenged}) {
            cue(side,ArenaScript::introEnd,ArenaScript::introEnd+0.5,ArenaScript::faceOffEnd,"opening",0);
            if(!plan.empty()) break;
        }
        std::vector<ArenaScript::Strike> visible;
        for(const auto& s:script.strikes) if(!s.inCloud) visible.push_back(s);
        size_t count[2]={};
        for(size_t i=0;i<visible.size();++i) {
            auto& s=visible[i]; bool last=i+1==visible.size();
            double a=i?std::max(s.time-(last?0.46:0.34),visible[i-1].time+0.22):s.time-0.36;
            double b=last?ArenaScript::knockoutEnd:std::min(s.time+0.34,visible[i+1].time-0.30);
            cue(s.attacker,a,s.time,b,last?"finish":"attack",count[int(s.attacker)]++);
        }
    }
    const Cue* active(double t) const {
        for(const auto& q:plan) if(t>=q.start&&t<q.end) return &q;
        return nullptr;
    }
    static void gear(Canvas& c,const ArenaMatch& m,const Cue& q,size_t idx) {
        auto local=library.get(3);
        if(!local || q.pack->id!="siamese-v2" || idx>=q.skill->anchors.size()) return;
        const CatProfile* profile=q.side==m.mySide?(m.homeCard()?&*m.homeCard():nullptr):&m.opponent;
        Wounds wounds;
        CatAccessory accessory=CatAccessory::none;
        if(profile) {
            if(profile->injuries) for(const auto& name:*profile->injuries)
                if(auto w=FightInjuryFromRaw(name)) wounds.insert(*w);
            accessory=CatAccessoryFromRaw(profile->accessory).value_or(CatAccessory::none);
        } else {
            wounds=MyInjuries::shared().state.current(now()); accessory=CatSettings::shared().accessory;
        }
        auto& v=q.skill->anchors[idx];
        float k=v[8]/1000.f;
        auto rig=Affine{}.translated(v[0]/10.f,v[1]/10.f).scaled(-k,k).rotated(v[9]/1000.f).scaled(.5f,.5f).translated(-397,-374);
        Frame pose;
        pose.marks["head"]=rig.translated(366,283).scaled(-4.1f,4.1f);
        pose.marks["neck"]=rig.translated(405,399).rotated(-.27f).scaled(-4.1f,4.1f);
        pose.marks["hip"]=Affine{}.translated(v[2]/10.f,v[3]/10.f).scaled(.66f*k,.66f*k);
        pose.marks["wrist"]=Affine{}.translated(v[4]/10.f,v[5]/10.f).rotated(std::atan2(float(v[6]-v[4]),float(v[5]-v[7]))).scaled(k,k);
        bool santa=profile && profile->siameseSanta.value_or(false);
        dress(c,*local,pose,true,wounds,accessory,santa,santa);
    }
    static bool draw(Canvas& c,const ArenaMatch& m,const Cue& q,double t,Pt center,float unit,bool back) {
        auto& skill=*q.skill;
        const auto& name=back?skill.back:skill.front;
        if(name.empty()) return false;
        const auto n=q.pack->clips.at(name).size()-1;
        const double contact=double(skill.contact)/n;
        double progress=t<=q.hit ? contact*(t-q.start)/(q.hit-q.start)
                                : contact+(1-contact)*(t-q.hit)/(q.end-q.hit);
        c.saveGState();
        c.translateBy(center.x,center.y);
        c.scaleBy((q.side==m.mySide?1:-1)*unit,unit);
        bool ok=q.pack->paint(c,q.pack->frame(name,progress),{-300,-348,600,420});
        if(!back&&ok) gear(c,m,q,size_t(std::round(progress*n)));
        c.restoreGState();
        if(!back&&ok&&!ArenaRise::available()) {
            const Font font{14,0.6f};
            auto label=c.measureText(skill.title,font);
            c.drawText(skill.title,font,{1,.9f,.54f,1},{center.x-label.width/2,center.y-251});
        }
        return ok;
    }
};
} }
