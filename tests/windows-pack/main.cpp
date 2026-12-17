#define COOLCAT_VECTOR 1
#include "../windows-core/CGCanvas.hpp"
#include "../../windows/src/core/WebPFrames.hpp"
#include "../../windows/src/core/ArenaScene.hpp"
#include <ImageIO/ImageIO.h>
#include "../../windows/src/VectorCanvas.inc"
#include "../../windows/src/core/BuiltInPets.hpp"
#include <fstream>
#include <cassert>
#include <iostream>
#include <set>
using namespace coolcat;
using namespace coolcat::animation;

struct Preview : CGCanvas {
    CGContextRef g;
    int images=0;
    std::vector<const unsigned char*> layers;
    explicit Preview(CGContextRef value):CGCanvas(value,kCGColorSpaceSRGB),g(value){}
    bool drawWebP(const unsigned char* data,size_t n,int w,int h,coolcat::Rect r) override {
        auto pixels=decode(data,n,w,h);
        assert(pixels);
        auto provider=CGDataProviderCreateWithData(nullptr,pixels,4*w*h,nullptr);
        auto space=CGColorSpaceCreateDeviceRGB();
        auto bitmap=CGImageCreate(w,h,8,32,w*4,space,kCGBitmapByteOrder32Little|unsigned(kCGImageAlphaFirst),provider,nullptr,true,kCGRenderingIntentDefault);
        assert(bitmap);
        CGContextSaveGState(g);
        auto m=ctm();
        CGContextConcatCTM(g,CGAffineTransformMake(m.a,m.b,m.c,m.d,m.tx,m.ty));
        CGContextSetAlpha(g,globalAlpha());
        CGContextTranslateCTM(g,r.x,r.y+r.height);
        CGContextScaleCTM(g,1,-1);
        CGContextDrawImage(g,CGRectMake(0,0,r.width,r.height),bitmap);
        CGContextRestoreGState(g);
        CGImageRelease(bitmap); CGDataProviderRelease(provider); CGColorSpaceRelease(space);
        layers.push_back(data);
        ++images;
        return true;
    }
};
static Bytes readAll(std::string path) {
    std::ifstream file(path,std::ios::binary|std::ios::ate);
    assert(file && file.tellg()>0);
    Bytes data(size_t(file.tellg()));
    file.seekg(0); file.read((char*)data.data(),data.size());
    return data;
}
void png(CGContextRef g,const std::string& path) {
    auto image=CGBitmapContextCreateImage(g);
    auto url=CFURLCreateFromFileSystemRepresentation(nullptr,(const UInt8*)path.c_str(),path.size(),false);
    auto dest=CGImageDestinationCreateWithURL(url,CFSTR("public.png"),1,nullptr);
    CGImageDestinationAddImage(dest,image,nullptr);
    assert(CGImageDestinationFinalize(dest));
    CFRelease(dest); CFRelease(url); CGImageRelease(image);
}
int main(int argc,char** argv) {
    assert(argc==5);
    const std::string skin=argv[3];
    if(skin!="tiger-v2") for(int k:{1,2}) {
        auto data=readAll(argv[k]);
        auto pack=Pack::parse(data,k,skin,verify,true);
        assert(pack && library.install(pack) && !library.install(pack));
        assert(!Pack::parse(data,k,"wrong",verify));
        data.pop_back();
        assert(!Pack::parse(std::move(data),k,skin,verify));
        size_t frames=0;
        for(const auto& clip:pack->clips) frames+=clip.second.size();
        std::cout<<"PASS format "<<k<<" frames "<<frames<<" skills "<<pack->skills.size()<<std::endl;
    }
    assert(!library.get(3,skin));
    auto space=CGColorSpaceCreateDeviceRGB();
    auto g=CGBitmapContextCreate(nullptr,900,630,8,0,space,kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(g,0,630); CGContextScaleCTM(g,1.5,-1.5);
    CGColorSpaceRelease(space);
    Preview c(g);
    auto clear=[&](){CGContextClearRect(g,CGRectMake(0,0,600,420)); c.images=0; c.layers.clear();};
    auto fingerprint=[&] {
        auto bytes=static_cast<const uint8_t*>(CGBitmapContextGetData(g));
        size_t count=CGBitmapContextGetBytesPerRow(g)*CGBitmapContextGetHeight(g);
        return std::hash<std::string_view>{}(std::string_view(reinterpret_cast<const char*>(bytes),count));
    };
    auto save=[&](const std::string& name) {png(g,std::string(argv[4])+"/"+name+".png");};
    CatSettings& settings=CatSettings::shared();
    settings.customPetID=skin; settings.coatTheme=skin=="siamese-v2"?CatCoatTheme::siamese:
        skin=="tiger-v2"?CatCoatTheme::shorthair:CatCoatTheme::orangeWhite;
    auto& pets=PetLibrary::shared();
    pets.setBuiltInTexts(builtInPetJSON());
    pets.selection=PetLibrary::settingsSelection<CatSettings>();
    assert(pets.active() && pets.active()->id==skin);
    CatPhysics p;
    clear(); auto blank=fingerprint();
    CatRenderer::draw(c,p,false); assert(!c.images && fingerprint()!=blank && p.vectorState);
    settings.customPetID.reset();
    clear(); CatRenderer::draw(c,p,false); assert(c.images==0);
    settings.customPetID=skin;
    clear(); CatRenderer::draw(c,p,false); assert(c.images==0);
    std::cout<<"PASS settings new -> classic -> new"<<std::endl;
    for(int mode=0;mode<3;mode++) for(int legends=0;legends<=1;legends++) {
        settings.keyboardTheme=KeyboardTheme(mode); settings.showKeyLegends=legends;
        clear(); assert(desk(c,p,settings)); assert(c.images==0);
        if(mode==0&&legends) save("rest");
    }
    settings.keyboardTheme=KeyboardTheme::classicMilk;
    for(int i=0;i<8;i++) {
        clear(); p.currentIdleAction=IdleAction(i);
        assert(desk(c,p,settings));
    }
    p.currentIdleAction.reset();
    for(auto key:PhysicalKeyAllCases()) {
        assert(KeyboardLayout::lookup().count(visualKey(key)));
        p.time+=0.5;
        p.triggerKeyDown(key,p.time);
        p.time+=0.12;
        clear(); assert(desk(c,p,settings) && !c.images);
    }
    // Neither a settings preview nor another skin may advance this cat's gesture.
    CatPhysics first, preview;
    first.time=0.4; first.triggerKeyDown(PhysicalKey::f,0.4); first.time+=0.12;
    clear(); assert(desk(c,first,settings)); auto strike=fingerprint();
    clear(); assert(desk(c,preview,settings)); assert(fingerprint()!=strike);
    assert(first.vectorState!=preview.vectorState);
    clear(); assert(desk(c,first,settings)); assert(fingerprint()==strike);
    for(bool reverse:{false,true}) {
        CatPhysics combo;
        combo.triggerKeyDown(reverse?PhysicalKey::j:PhysicalKey::f,100);
        combo.time+=0.03;
        combo.triggerKeyDown(reverse?PhysicalKey::f:PhysicalKey::j,100.03);
        combo.time+=0.12;
        clear(); assert(desk(c,combo,settings));
        assert(c.images==0);
        combo.time+=.26;
        clear(); assert(desk(c,combo,settings));
        assert(c.images==0);
        combo.time+=.04;
        clear(); assert(desk(c,combo,settings));
        assert(c.images==0);
    }
    int i=0;
    for(auto wound:{FightInjury::bump,FightInjury::swollenFace,FightInjury::blackEye,FightInjury::tornEar,
        FightInjury::bodyWound,FightInjury::headBandage,FightInjury::limp}) {
        MyInjuries::shared().state=InjuryState{};
        MyInjuries::shared().state.add({wound},coolcat::now());
        p.leftTap.started=p.time-0.12; p.keyGlow[PhysicalKey::j]=1;
        clear(); assert(desk(c,p,settings));
        assert(c.images==0);
        save("type-"+std::to_string(i++));
    }
    std::optional<Pt> mouth;
    CatRenderer::WalkerPose pose;
    // Two nearby phases within a single legacy atlas interval must differ.
    pose.pose=RoamPose::walk;
    clear(); assert(walker(c,pose,skin,CatAccessory::none,false,mouth));
    auto gait=fingerprint();
    pose.phase=0.025f;
    clear(); assert(walker(c,pose,skin,CatAccessory::none,false,mouth));
    assert(gait!=blank && gait!=fingerprint() && !c.images);
    pose.phase=0;
    pose.injuries={FightInjury::limp};
    for(int j=0;j<=int(RoamPose::kick);++j) for(int direction:{1,-1}) {
        pose.pose=RoamPose(j); pose.facing=direction;
        clear(); c.saveGState(); c.scaleBy(1.95f,1.95f);
        assert(walker(c,pose,skin,CatAccessory::bell,false,mouth));
        c.restoreGState();
        if(direction==1&&pose.pose==RoamPose::run) save("run");
        if(direction==-1&&pose.pose==RoamPose::walk) save("walk");
    }
    pose={}; pose.pose=RoamPose::walk;
    clear(); assert(walker(c,pose,skin,CatAccessory::none,true,mouth));
    assert(c.images==(skin=="tiger-v2"?0:1));
    pose.feedAge=1.5f;
    clear(); assert(walker(c,pose,skin,CatAccessory::none,true,mouth));
    assert(mouth && !c.images);
    pose={};
    clear(); assert(walker(c,pose,skin,CatAccessory::none,true,mouth));
    assert(!walker(c,pose,"not-installed",CatAccessory::none,true,mouth));
    for(int j=0;j<5;j++){pose.trick=j;pose.trickProgress=.5f;clear();assert(walker(c,pose,skin,CatAccessory::none,false,mouth));assert(c.images==0);}

    for(int j=0;j<5;++j) for(int facing:{1,-1}) for(int step=0;step<42;++step) {
        pose={}; pose.facing=facing; pose.trick=j; pose.trickProgress=step/41.f;
        pose.injuries={FightInjury::tornEar,FightInjury::limp,FightInjury::bodyWound};
        clear(); assert(walker(c,pose,skin,CatAccessory::bell,true,mouth));
        assert(c.images==0);
    }
    pose={}; pose.pose=RoamPose::walk; pose.turnScale=0;
    clear(); assert(walker(c,pose,skin,CatAccessory::none,false,mouth));
    assert(c.images==0);
    pose={}; pose.pose=RoamPose::land; pose.skidding=true; pose.landProgress=.37;
    clear(); assert(walker(c,pose,skin,CatAccessory::none,true,mouth));
    assert(c.images==0);

    assert(CatRenderer::desktopMagnification(skin)==1.65f);
    assert(CatRenderer::desktopMagnification("")==1.f);
    pose={}; pose.pose=RoamPose::run; pose.runBlend=.06584f; pose.moveBlend=1;
    for(bool guest:{true,false}) {
        clear(); assert(walker(c,pose,skin,CatAccessory::none,guest,mouth));
        assert(c.images==0);
    }
    struct Reflex {FightInjury injury; const char* name; double start, duration;};
    for(const auto& r:std::vector<Reflex>{{FightInjury::bump,"touch",1.7,2.55},
        {FightInjury::blackEye,"rub",5.1,2.1},{FightInjury::bodyWound,"lick",8.1,3.8},
        {FightInjury::headBandage,"dizzy",12.8,2.3}}) {
        for(bool layered:{false,true}) {
            auto& state=MyInjuries::shared().state;
            state=InjuryState{}; state.add({r.injury},coolcat::now());
            if(layered) state.add({FightInjury::limp,FightInjury::tornEar},coolcat::now());
            CatPhysics rest;

            for(int cycle:{0,1}) {
                rest.time=16*cycle+r.start+0.37*r.duration;
                clear(); assert(desk(c,rest,settings));
                assert(c.images==0);
                rest.leftTap.started=rest.time-.12; rest.leftTap.key=PhysicalKey::f;
                clear(); assert(desk(c,rest,settings)); assert(c.images==0);
                rest.time=16*cycle+r.start+r.duration+.04;
                clear(); assert(desk(c,rest,settings)); assert(c.images==0);
            }
        }
    }
    MyInjuries::shared().state=InjuryState{};
    std::cout<<"PASS visible keys, independent F/J strikes, live injuries, 5 layered tricks, turn and skid"<<std::endl;
    ArenaMatch m; m.myName="暹罗"; m.script=ArenaScript(52,true);
    m.opponent.name="阿橘"; m.opponent.coat=rawValue(CatCoatTheme::orangeWhite);
    CatProfile hero; hero.petID=skin; hero.coat=rawValue(settings.coatTheme);
    hero.injuries=std::vector<std::string>{"limp","headBandage"}; m.leftCat=hero;
    ArenaPlayback timeline; timeline.prepare(m);
    std::set<std::string> used;
    ArenaRise::load=[] { return readAll("Resources/Rise.ccr"); };
    for(size_t i=0;i<ArenaRise::titles.size();++i)
        ArenaRise::titles[i]=readAll("Resources/ArenaTitles/"+std::to_string(i)+".webp");
    auto checkTitle=[&](const ArenaPlayback::Cue& q) {
        int id=riseTitle(q.title().c_str(),.3,.3,1,1).index;
        assert(id>=0 && std::count(c.layers.begin(),c.layers.end(),ArenaRise::titles[id].data())==1);
    };
    if(skin=="tiger-v2") {
        using T=ArenaPlayback::TigerMove;
        const T expected[]={T::dodge,T::claws,T::moon,T::counter,T::finale};
        assert(!library.get(2,skin) && timeline.plan.size()==5);
        for(bool mirrored:{false,true}) {
            ArenaMatch view=m;
            if(mirrored) {
                view.mySide=ArenaScript::Side::challenged;
                view.leftCat=m.opponent;
                view.opponent=hero;
            }
            ArenaPlayback native;
            native.prepare(view);
            assert(native.plan.size()==5);
            ArenaScene stage;
            for(size_t i=0;i<5;++i) {
                const auto& q=native.plan[i];
                assert(q.tiger==expected[i] && !q.pack && !q.skill);
                assert(q.side==ArenaScript::Side::challenger && q.hit==timeline.plan[i].hit);
                clear();
                assert(ArenaPlayback::draw(c,view,q,q.hit,{300,348},1,false));
                assert(fingerprint()!=blank && c.images==0);
                clear();
                stage.draw(c,view,i==0?10.43:q.hit+ArenaScript::openingEnd-ArenaScript::faceOffEnd);
                checkTitle(q);
                save(std::string(mirrored?"right-":"left-")+std::to_string(i));
            }
        }
        // Ranked attacks must honor the supplied event ID, including misses,
        // and leave ordinary attacks to the default scene.
        m.script.contacts={{7000,1,80}};
        m.script.actions={{4.0,"moon",false},{5.0,"attack",false},{6.0,"attack",true}};
        m.script.strikes.resize(3);
        for(int i=0;i<3;++i) {
            m.script.strikes[i].time=4.3+i;
            m.script.strikes[i].attacker=i==2?ArenaScript::Side::challenged:ArenaScript::Side::challenger;
        }
        timeline.prepare(m);
        assert(timeline.plan.size()==2 && timeline.plan[0].tiger==T::moon && timeline.plan[1].tiger==T::dodge);
        std::cout<<"PASS native tiger without packs, five moves, mirrored stage and ranked events"<<std::endl;
        CGContextRelease(g);
        return 0;
    }
    // Keep unfamiliar downloaded moves clear of a leaping fighter, too.
    auto leftTitle=riseTitle("流星试招",.3,.3,1,1);
    auto rightTitle=riseTitle("流星试招",.3,.3,1,0);
    assert(leftTitle.index==-1 && leftTitle.x+leftTitle.width/2<300);
    assert(leftTitle.x+rightTitle.x==600 && leftTitle.alpha==1);
    assert(riseTitle("大威天龙",.3,0,1,1).alpha==0);
    ArenaScene scene;
    for(const auto& q:timeline.plan) {
        assert(timeline.active(q.hit)==&q);
        used.insert(q.skill->id);
        clear(); scene.draw(c,m,q.skill->slot=="opening"?10.43:q.hit+ArenaScript::openingEnd-ArenaScript::faceOffEnd);
        checkTitle(q);
        save(q.skill->id);
    }
    assert(used.size()==5);
    for(const auto id:{"xiaohei-vector","luo-xiaohei"}) {
        ArenaMatch black=m; black.leftCat->petID=id;
        ArenaPlayback native; native.prepare(black);
        assert(native.plan.size()==5);
        ArenaScene arena;
        for(int j=0;j<5;++j) {
            const auto& q=native.plan[j];
            assert(q.nativeMove==j+1 && q.title()==xhTitle(j+1));
            clear(); arena.draw(c,black,j==0?10.43:q.hit+ArenaScript::openingEnd-ArenaScript::faceOffEnd);
            checkTitle(q);
            png(g,std::string(argv[4])+"/"+id+"-"+std::to_string(j)+".png");
        }
    }
    if(skin=="calico-v2") {
        std::cout<<"PASS calico live desk, walker and arena"<<std::endl;
        CGContextRelease(g);
        return 0;
    }
    auto data=library.get(2)->bytes;
    auto replace=[&](std::string before,std::string after) {
        auto it=std::search(data.begin(),data.end(),before.begin(),before.end());
        assert(it!=data.end() && before.size()==after.size());
        std::copy(after.begin(),after.end(),it);
    };
    auto old=library.get(2);
    auto tag=std::string("\"revision\":");
    auto start=std::search(data.begin(),data.end(),tag.begin(),tag.end());
    assert(start!=data.end());
    start+=tag.size();
    while(*start==' ')++start;
    assert(*start=='2'); *start='3';
    replace("\"id\":\"moon\"","\"id\":\"star\"");
    auto update=Pack::parse(data,2,skin,verify,true);
    assert(update && library.install(update) && !library.install(old));
    ArenaPlayback upgraded;
    upgraded.prepare(m);
    auto has=[](const ArenaPlayback& play,const std::string& name){
        return std::any_of(play.plan.begin(),play.plan.end(),[&](const auto& q){return q.skill->id==name;});
    };
    assert(has(timeline,"moon") && has(upgraded,"star") && !has(upgraded,"moon"));
    std::cout<<"PASS: new skill, revision pinning and rollback prevention"<<std::endl;
    std::cout<<"PASS 79 keys, 6 desk modes, 7 injuries, 17 roaming poses, both directions, 5 contact frames"<<std::endl;
    CGContextRelease(g);
    return 0;
}
