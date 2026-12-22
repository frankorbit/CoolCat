#include "DesktopState.hpp"
#include "QuickMenu.hpp"
#include "ArenaScene.hpp"
#include "RankedArena.hpp"
#include "WebPFrames.hpp"
#include <cassert>
#include <fstream>
#include <iostream>
using namespace coolcat;
using namespace coolcat::animation;

static void desktop() {
    MemoryDefaults prefs;
    DailyKeys keys(prefs,"2026-12-31");
    for(int i=0;i<14;++i) keys.pressed("2026-12-31");
    assert(prefs.number("CoolCat.TodayKeys")==10);
    keys.save();
    DailyKeys restored(prefs,"2026-12-31");
    assert(restored.total("2026-12-31")==14);
    assert(restored.total("2027-01-01")==0);
    restored.pressed("2027-01-01");
    assert(restored.total("2027-01-01")==1);
    MeetingSignal mic,cam;
    assert(!mic.update(true,0,2,4) && !mic.update(false,1,2,4));
    assert(!mic.update(true,3,2,4) && mic.update(true,5,2,4));
    assert(!mic.update(false,6,2,4) && !mic.update(true,8,2,4));
    assert(!mic.update(false,10,2,4) && mic.update(false,14,2,4) && !mic.active);
    assert(!cam.update(true,1,1,3) && cam.update(true,2,1,3));
    assert(!cam.update(false,3,1,3) && cam.update(false,6,1,3));
    for(int mask=0;mask<32;++mask) {
        QuickLayout menu(mask&1,mask&2,mask&4,mask&8,mask&16);
        assert(menu.tiles.size()==size_t(4+__builtin_popcount(mask)));
        assert(menu.height<=312);
        for(const auto& t:menu.tiles) {
            assert(t.x>=0 && t.y>=51 && t.x+t.w<=284 && t.y+t.h<=menu.height);
            for(int y=t.y;y<t.y+t.h;++y)
                for(int x=t.x;x<t.x+t.w;++x) assert(menu.hit(x,y)==t.slot);
            assert(menu.hit(t.x+t.w,t.y)!=t.slot);
        }
    }
    CloudVisitClient cloud({});
    int alerts=0;
    RankedArena arena(cloud,[&](std::string s){ if(s.find("周冠军奖章")!=std::string::npos) ++alerts; },{});
    Json state=Json::object();
    auto poll=[&](int uid,int week){
        cloud.user.id=uid;
        state.set("medals",Json::array().append(Json::object().set("weekStart",week)));
        cloud.onBattle(state);
    };
    poll(1,100);poll(1,100);poll(2,100);poll(1,100);poll(1,200);poll(1,100);
    assert(alerts==3);
    std::cout<<"PASS: daily keys, meeting debounce, 32 quick menus, medal per week/account\n";
}
static std::string read(const std::string& path) {
    std::ifstream stream(path,std::ios::binary);
    assert(stream.good());
    return {std::istreambuf_iterator<char>(stream),{}};
}
static void effects(const std::string& fixture) {
    auto blob=read(fixture);
    auto pack=Pack::parse(Bytes(blob.begin(),blob.end()),2,"siamese-v2",verify,true,std::string(64,'a'));
    assert(pack && library.install(pack));
    auto& skill=pack->skills.at(1);
    assert(skill.pcm.size()==3200 && !skill.icon.empty() && skill.damageWeight==170);
    assert(skill.title=="流星试招" && verify(skill.icon.data(),skill.icon.size(),64,64,true));
    Bytes invalid;
    assert(!skillData(Json::object().set("pcm","A==="),"pcm",16000,invalid));
    ArenaMatch match;
    match.script=ArenaScript(52,true);
    match.localCard=CatProfile{};
    match.localCard->petID="siamese-v2";
    ArenaPlayback player;
    player.prepare(match);
    const auto plan=player.skillPlan();
    auto duel=VisitMessage::duel(CatProfile{},52,true);
    duel.skills=plan;
    auto decoded=VisitMessage::decode(duel.encode());
    assert(decoded && decoded->skills==plan);
    auto script=ArenaPlayback::healthScript(match.script,plan);
    assert(script.winner()==match.script.winner() && script.strikes!=match.script.strikes);
    for(auto side:{ArenaScript::Side::challenger,ArenaScript::Side::challenged})
        assert(script.health(side,100)==match.script.health(side,100));
    auto bad=plan;
    auto casts=*bad.find("casts");
    casts.asArray()->front().set("damageWeight",999);
    bad.set("casts",casts);
    assert(ArenaPlayback::healthScript(match.script,bad)==match.script);
    match.script.contacts.push_back({5000,1,77});
    assert(ArenaPlayback::healthScript(match.script,plan)==match.script);
    std::cout<<"PASS: custom clip, WebP badge, PCM, plan round trip, health budgets, ranked immunity\n";
}
int main(int argc,char** argv) {
    assert(argc>=2);
    desktop();
    effects(argv[1]);
    for(int i=2;i<argc;i++) {
        auto j=Json::parse(read(argv[i]));
        assert(j);
        auto message=VisitMessage::decode(*j);
        assert(message && message->skills.isObject() && VisitMessage::decode(message->encode())==message);
        if(message->kind==VisitMessage::Kind::ringside) assert(!message->encode().find("ringside")->find("skills"));
        std::cout<<"PASS: Mac skill plan "<<argv[i]<<"\n";
    }
}
