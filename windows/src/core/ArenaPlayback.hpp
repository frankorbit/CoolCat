#pragma once
#include "ArenaMatch.hpp"
#include <set>
#include "ArenaRise.hpp"
#include "VectorCat.hpp"
#include "FightBrawlFX.hpp"
namespace coolcat { namespace animation {
struct ArenaPlayback {
    using Side=ArenaScript::Side;
    // Order matches the freestanding SiameseArena.Move raw values.
    enum class TigerMove { none, dodge, claws, moon, counter, finale };
    struct Cue {
        Pack::Ptr pack;
        const Skill* skill=nullptr;
        Side side=Side::challenger;
        double start=0,hit=0,end=0;
        int nativeMove=0;
        TigerMove tiger = TigerMove::none;
        bool opening() const {
            return nativeMove==XHStep || tiger==TigerMove::dodge || (skill && skill->slot=="opening");
        }
        std::string title() const {
            if(tiger!=TigerMove::none) {
                static const char* names[]={"","灵巧闪避","幻影连爪","月牙突袭","极限反击","星夜狂舞"};
                return names[int(tiger)];
            }
            return nativeMove ? xhTitle(nativeMove) : skill->title;
        }
    };
    std::vector<Cue> plan;
    std::array<Pack::Ptr,2> packs;
    Json skillPlan() const {
        Json resources=Json::array(),casts=Json::array();
        std::map<std::string,Pack::Ptr> ordered;
        for(auto& pack:packs) if(pack && !pack->sha256.empty()) ordered[pack->id]=pack;
        for(auto& kv:ordered) resources.append(Json::object().set("pet",kv.first)
            .set("revision",kv.second->revision).set("sha256",kv.second->sha256));
        for(auto& q:plan) if(q.skill && q.pack && ordered.count(q.pack->id))
            casts.append(Json::object().set("id",q.skill->id).set("hitMS",int(std::round(q.hit*1000)))
                .set("challenger",q.side==Side::challenger).set("damageWeight",q.skill->damageWeight));
        return Json::object().set("resources",resources).set("casts",casts);
    }

    // Only the animation of the local health bars is weighted. Contacts in
    // a ranked report are authoritative. Never modify the original script.
    static ArenaScript healthScript(const ArenaScript& script,const Json& skills) {
        const auto* resources=field(skills,"resources").asArray();
        const auto* casts=field(skills,"casts").asArray();
        if(script.ranked() || !resources || resources->size()>2 || !casts || casts->size()>7) return script;
        auto out=script;
        std::vector<int> weights(script.strikes.size(),100);
        std::set<int> seen;
        for(auto& cast:*casts) {
            int at=num(cast,"hitMS",-1),weight=num(cast,"damageWeight");
            auto red=field(cast,"challenger").asBool();
            if(!red || !seen.insert(at).second || weight<25 || weight>400) return script;
            if(at==int(std::round(1000*(ArenaScript::introEnd+.5)))) continue;
            auto hit=std::find_if(script.strikes.begin(),script.strikes.end(),[&](const auto& s){
                return !s.inCloud && (s.attacker==Side::challenger)==*red && std::round(1000*s.time)==at;
            });
            if(hit==script.strikes.end()) return script;
            weights[hit-script.strikes.begin()]=weight;
        }
        for(auto side:{Side::challenger,Side::challenged}) {
            int64_t budget=0,total=0,acc=0,given=0;
            for(size_t i=0;i<out.strikes.size();++i) {
                const auto& hit=script.strikes[i];
                if(hit.attacker==side) {budget+=hit.damage;total+=hit.damage*weights[i];}
            }
            if(!total) continue;
            for(size_t i=0;i<out.strikes.size();++i) {
                auto& hit=out.strikes[i];
                if(hit.attacker!=side) continue;
                acc+=hit.damage*weights[i];
                hit.damage=int(budget*acc/total-given);
                given+=hit.damage;
            }
        }
        return out;
    }
    void prepare(const ArenaMatch& m) {
        plan.clear();
        auto identify=[](const CatProfile& p){return p.petSpec?p.petSpec->id:p.petID.value_or("");};
        std::array<std::string,2> pets;
        pets[int(m.mySide)]=m.homeCard()?identify(*m.homeCard()):CatSettings::shared().customPetID.value_or("");
        pets[1-int(m.mySide)]=identify(m.opponent);
        for(int i=0;i<2;++i) packs[i]=library.get(2,pets[i]);
        const auto& script=m.script;
        if(!script.ranked() && m.skills.isObject()) {
            const auto* refs=field(m.skills,"resources").asArray();
            for(auto& pack:packs) if(pack) {
                if(!refs || refs->size()>2 || std::none_of(refs->begin(),refs->end(),[&](const Json& ref){
                    return str(ref,"pet")==pack->id && num(ref,"revision")==pack->revision &&
                        str(ref,"sha256")==pack->sha256;
                })) pack.reset();
            }
        }
        auto cue=[&](Side side,double a,double hit,double b,const std::string& slot,size_t index,const std::string& id="") {
            auto pack=packs[int(side)];
            if(a>=hit||b<=hit) return;
            if(xhPet(pets[int(side)].c_str())) {
                const int rotation[]={XHShadows,XHPalm,XHBell};
                int move=script.ranked()?xhMove(id.c_str()):slot=="opening"?XHStep:
                         slot=="finish"?XHDragon:rotation[index%3];
                if(!move)return;
                if(!plan.empty())plan.back().end=std::min(plan.back().end,a);
                plan.push_back({{},nullptr,side,a,hit,b,move});
                return;
            }
            if(!pack && pets[int(side)]=="tiger-v2" && vectorPet(pets[int(side)])) {
                using T=TigerMove;
                constexpr T rotation[]={T::claws,T::moon,T::counter};
                T move=T::none;
                if(script.ranked()) {
                    if(id=="dodge") move=T::dodge;
                    else if(id=="claws") move=T::claws;
                    else if(id=="moon") move=T::moon;
                    else if(id=="counter") move=T::counter;
                    else if(id=="finale") move=T::finale;
                    else return;
                } else move=slot=="opening"?T::dodge:slot=="finish"?T::finale:rotation[index%3];
                if(!plan.empty()) plan.back().end=std::min(plan.back().end,a);
                plan.push_back({{},nullptr,side,a,hit,b,0,move});
                return;
            }
            if(!pack) return;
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
    static void applyLook(VectorFrame& frame,const ArenaMatch& m,const Cue& q) {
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
        frame.look(wounds,accessory,profile && profile->siameseSanta.value_or(false));
    }
    static void gear(Canvas& c,const ArenaMatch& m,const Cue& q,size_t idx,double t) {
        if(!vectorPet(q.pack->id) || idx>=q.skill->anchors.size()) return;
        auto& v=q.skill->anchors[idx];
        VectorFrame frame(c);
        frame.mode=2; frame.time=t;
        applyLook(frame,m,q);
        std::copy(v.begin(),v.end(),frame.extra);
        frame.render();
    }
    static bool draw(Canvas& c,const ArenaMatch& m,const Cue& q,double t,Pt center,float unit,bool back) {
        if(q.tiger!=TigerMove::none) {
            VectorFrame f(c);
            f.mode=4; f.skinIndex=2; f.time=t; f.facing=q.side==m.mySide?1:-1;
            f.extra[0]=int(q.tiger); f.extra[1]=q.start; f.extra[2]=q.hit;
            f.extra[3]=q.end; f.extra[4]=back;
            applyLook(f,m,q);
            c.saveGState();
            c.translateBy(center.x,center.y);
            c.scaleBy(unit,unit);
            const bool ok=f.render();
            c.restoreGState();
            return ok;
        }
        if(q.nativeMove) {
            const double age=t-q.hit,u=age/(age<0?q.hit-q.start:q.end-q.hit);
            const auto& parts=m.script.contacts;
            int count=int(std::count_if(parts.begin(),parts.end(),[&](const auto& part){
                return part.ms/1000.>q.start && part.ms/1000.<=q.hit;
            }));
            ArenaRise::Paint paint{c};
            c.saveGState();
            c.translateBy(center.x,center.y);
            c.scaleBy(q.side==m.mySide?unit:-unit,unit);
            xhDraw(paint.brush(),q.nativeMove,u,age,count,!back);
            c.restoreGState();
            return true;
        }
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
        if(!back&&ok) gear(c,m,q,size_t(std::round(progress*n)),t);
        c.restoreGState();
        return ok;
    }
};
} }
