#include "../windows-core/CGCanvas.hpp"
#include "../../windows/src/core/WebPFrames.hpp"
#include "../../windows/src/core/ArenaScene.hpp"
#include <ImageIO/ImageIO.h>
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
    explicit Preview(CGContextRef value):CGCanvas(value),g(value){}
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
    for(int k:{1,2,3}) {
        auto data=readAll(argv[k]);
        auto pack=Pack::parse(data,k,"siamese-v2",verify,true);
        assert(pack && library.install(pack) && !library.install(pack));
        assert(!Pack::parse(data,k,"wrong",verify));
        data.pop_back();
        assert(!Pack::parse(std::move(data),k,"siamese-v2",verify));
        size_t frames=0;
        for(const auto& clip:pack->clips) frames+=clip.second.size();
        std::cout<<"PASS format "<<k<<" frames "<<frames<<" skills "<<pack->skills.size()<<std::endl;
    }
    auto local=library.get(3);
    for(auto key:PhysicalKeyAllCases()) for(auto pre:{"key-","hurt-key-"})
        assert(local->frame(std::string(pre)+rawValue(key),.31));
    auto space=CGColorSpaceCreateDeviceRGB();
    auto g=CGBitmapContextCreate(nullptr,900,630,8,0,space,kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(g,0,630); CGContextScaleCTM(g,1.5,-1.5);
    CGColorSpaceRelease(space);
    Preview c(g);
    auto clear=[&](){CGContextClearRect(g,CGRectMake(0,0,600,420)); c.images=0;};
    auto save=[&](const std::string& name) {assert(c.images>0);png(g,std::string(argv[4])+"/"+name+".png");};
    CatSettings& settings=CatSettings::shared();
    settings.customPetID="siamese-v2"; settings.coatTheme=CatCoatTheme::siamese;
    auto& pets=PetLibrary::shared();
    pets.setBuiltInTexts(builtInPetJSON());
    pets.selection=PetLibrary::settingsSelection<CatSettings>();
    assert(pets.active() && pets.active()->id=="siamese-v2");
    CatPhysics p;
    clear(); CatRenderer::draw(c,p,false); assert(c.images==3);
    settings.customPetID.reset();
    clear(); CatRenderer::draw(c,p,false); assert(c.images==0);
    settings.customPetID="siamese-v2";
    clear(); CatRenderer::draw(c,p,false); assert(c.images==3);
    std::cout<<"PASS settings new -> classic -> new"<<std::endl;
    for(int mode=0;mode<3;mode++) for(int legends=0;legends<=1;legends++) {
        settings.keyboardTheme=KeyboardTheme(mode); settings.showKeyLegends=legends;
        clear(); assert(desk(c,p,settings)); assert(c.images==3);
        if(mode==0&&legends) save("rest");
    }
    settings.keyboardTheme=KeyboardTheme::classicMilk;
    for(int i=0;i<8;i++) {
        clear(); p.currentIdleAction=IdleAction(i);
        assert(desk(c,p,settings));
    }
    p.currentIdleAction.reset();
    int i=0;
    for(auto wound:{FightInjury::bump,FightInjury::swollenFace,FightInjury::blackEye,FightInjury::tornEar,
        FightInjury::bodyWound,FightInjury::headBandage,FightInjury::limp}) {
        MyInjuries::shared().state=InjuryState{};
        MyInjuries::shared().state.add({wound},coolcat::now());
        p.lastDeskTap=p.time-0.12; p.deskKey=PhysicalKey::j; p.keyGlow[p.deskKey]=1;
        clear(); assert(desk(c,p,settings));
        assert(c.images==(wound==FightInjury::limp?3:4));
        save("type-"+std::to_string(i++));
    }
    CatRenderer::WalkerPose pose;
    pose.injuries={FightInjury::limp};
    for(int j=0;j<=int(RoamPose::kick);++j) for(int direction:{1,-1}) {
        pose.pose=RoamPose(j); pose.facing=direction;
        clear(); c.saveGState(); c.scaleBy(1.95f,1.95f);
        assert(walker(c,pose,"siamese-v2",CatAccessory::bell,false));
        c.restoreGState();
        if(direction==1&&pose.pose==RoamPose::run) save("run");
        if(direction==-1&&pose.pose==RoamPose::walk) save("walk");
    }
    pose.injuries.clear();
    clear(); assert(walker(c,pose,"siamese-v2",CatAccessory::none,true));
    assert(!walker(c,pose,"not-installed",CatAccessory::none,true));
    for(int j=0;j<5;j++){pose.trick=j;pose.trickProgress=.5f;clear();assert(walker(c,pose,"siamese-v2",CatAccessory::none,false));assert(c.images==1);}
    ArenaMatch m; m.myName="暹罗"; m.script=ArenaScript(52,true);
    m.opponent.name="阿橘"; m.opponent.coat=rawValue(CatCoatTheme::orangeWhite);
    CatProfile hero; hero.petID="siamese-v2"; hero.coat=rawValue(CatCoatTheme::siamese);
    hero.injuries=std::vector<std::string>{"limp","headBandage"}; m.leftCat=hero;
    ArenaPlayback timeline; timeline.prepare(m);
    std::set<std::string> used;
    ArenaScene scene;
    for(const auto& q:timeline.plan) {
        assert(timeline.active(q.hit)==&q);
        used.insert(q.skill->id);
        clear(); scene.draw(c,m,q.hit);
        save(q.skill->id);
    }
    assert(used.size()==5);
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
    auto update=Pack::parse(data,2,"siamese-v2",verify,true);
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
}
