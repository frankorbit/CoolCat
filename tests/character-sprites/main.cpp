// Exercises the Windows C++ renderer using the project's CoreGraphics test backend.
#include <cassert>
#include <fstream>
#include <filesystem>
#include <iostream>
#include <set>
#include <ImageIO/ImageIO.h>
#include "../windows-core/CGCanvas.hpp"
#include "../../windows/src/core/Core.hpp"
using namespace coolcat;
static CGContextRef current=nullptr;
static int spriteDraws=0;
static CanvasImage wrap(CGImageRef image){
    if(!image)return {};
    return {int(CGImageGetWidth(image)),int(CGImageGetHeight(image)),std::shared_ptr<const void>(image,[](const void* p){CGImageRelease((CGImageRef)p);})};
}
static CGContextRef bitmap(int width,int height){
    auto space=CGColorSpaceCreateDeviceRGB();
    auto ctx=CGBitmapContextCreate(nullptr,width,height,8,width*4,space,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);assert(ctx);return ctx;
}
static void save(CGContextRef ctx,const std::string& path){
    auto image=CGBitmapContextCreateImage(ctx);
    auto url=CFURLCreateFromFileSystemRepresentation(nullptr,(const UInt8*)path.data(),path.size(),false);
    auto dest=CGImageDestinationCreateWithURL(url,CFSTR("public.png"),1,nullptr);
    assert(dest);CGImageDestinationAddImage(dest,image,nullptr);assert(CGImageDestinationFinalize(dest));
    CFRelease(dest);CFRelease(url);CGImageRelease(image);
}
static void install(const std::string& root){
    CharacterSprites::load=[root](const std::string& name,bool keyed){
        auto path=root+"/Resources/characters/"+name;
        auto url=CFURLCreateFromFileSystemRepresentation(nullptr,(const UInt8*)path.data(),path.size(),false);
        auto src=CGImageSourceCreateWithURL(url,nullptr);CFRelease(url);if(!src)return CanvasImage{};
        auto image=CGImageSourceCreateImageAtIndex(src,0,nullptr);CFRelease(src);if(!image)return CanvasImage{};
        if(keyed){
            int w=int(CGImageGetWidth(image)),h=int(CGImageGetHeight(image));auto ctx=bitmap(w,h);
            CGContextDrawImage(ctx,CGRectMake(0,0,w,h),image);CGImageRelease(image);
            auto p=(unsigned char*)CGBitmapContextGetData(ctx);
            for(int i=0;i<w*h*4;i+=4)if(name=="nailong-atlas.png" ? (int(p[i])>int(p[i+1])+40&&int(p[i+2])>int(p[i+1])+30) : (int(p[i+1])>int(p[i])+30&&int(p[i+1])>int(p[i+2])+30))p[i]=p[i+1]=p[i+2]=p[i+3]=0;
            assert(p[3]==0); // Color key really becomes transparency.
            image=CGBitmapContextCreateImage(ctx);CGContextRelease(ctx);
        }
        return wrap(image);
    };
    CharacterSprites::crop=[](const CanvasImage& image,coolcat::Rect r){
        return wrap(CGImageCreateWithImageInRect((CGImageRef)image.handle.get(),CGRectMake(int(r.x),int(r.y),int(r.width),int(r.height))));
    };
    CharacterSprites::drawImage=[](Canvas& canvas,const CanvasImage& image,coolcat::Rect r){
        ++spriteDraws;assert(image.handle&&current);auto t=canvas.ctm();CGContextSaveGState(current);
        CGContextConcatCTM(current,CGAffineTransformMake(t.a,t.b,t.c,t.d,t.tx,t.ty));
        CGContextTranslateCTM(current,r.x,r.y+r.height);CGContextScaleCTM(current,1,-1);
        CGContextDrawImage(current,CGRectMake(0,0,r.width,r.height),(CGImageRef)image.handle.get());CGContextRestoreGState(current);
    };
}
int main(int argc,char** argv){
    assert(argc==3);std::string root=argv[1],out=argv[2];std::filesystem::create_directories(out);
    bootstrapCore();CatSettings::shared().persistChanges=false;install(root);
    for(const auto& id:{"chi","luo-xiaohei","nailong","siamese-mocha","shiro"}){
        auto spec=PetLibrary::shared().pet(id);assert(spec);
        auto decoded=PetSpec::decode(spec->encode());assert(decoded&&*decoded==*spec);
        if(std::string(id)=="luo-xiaohei")assert(decoded->seatedForm=="xiaoheiHuman");
        CatProfile profile;profile.name=id;profile.breed=spec->name;profile.petID=id;profile.petSpec=spec;
        profile.coat=baseCoatRawValue(spec->style);profile.eye=rawValue(EyeColorTheme::referenceHazel);profile.accessory="none";
        auto received=CatProfile::decode(profile.encode());assert(received&&received->petSpec==spec);
        std::ofstream(out+"/"+id+"-wire.json")<<spec->encode().dump().value();
        PetLibrary::shared().setPreviewOverride(spec);CatSettings::shared().coatTheme=baseCoat(spec->style);CatSettings::shared().accessory=CatAccessory::none;
        auto kind=CharacterSprites::kind(spec);assert(kind!=CharacterSprites::Kind::none);
        assert(CharacterSprites::chi.size()==16&&CharacterSprites::cat.size()==12&&CharacterSprites::human.size()==6&&CharacterSprites::nailong.size()==16&&CharacterSprites::mocha.size()==16&&CharacterSprites::shiro.size()==16);
        std::set<int> typing;CatPhysics p;
        for(int i=0;i<120;++i){
            ScriptedFrameInput input;input.now=100+i/30.0;input.mouseScreenPos={180,180};input.lastKeyActivityTime=input.now;
            if(i<36||i>=84){input.activeKeys={PhysicalKey::a,PhysicalKey::j};input.orderedKeys={PhysicalKey::a,PhysicalKey::j};}
            if(i==36)p.catAway=true;if(i==84)p.landBackInSeat();
            p.step(1.f/30,{0,0,360,320},input);typing.insert(CharacterSprites::seatedFrame(kind,p));
            auto ctx=bitmap(720,640);current=ctx;CGContextTranslateCTM(ctx,0,640);CGContextScaleCTM(ctx,2,-2);
            {CGCanvas canvas(ctx);canvas.setFillColor(Color::white(.80f,1));canvas.fill({0,0,360,320});
             CatRenderer::draw(canvas,p,false);
             if(p.catAway){canvas.saveGState();canvas.translateBy(130,90);CatRenderer::WalkerPose pose;pose.pose=i<60?RoamPose::run:RoamPose::walk;
                pose.phase=i*.6f;pose.time=i/30.f;pose.facing=i<60?1:-1;
                const int before=spriteDraws;CatRenderer::drawing(received,[&]{CatRenderer::drawWalker(canvas,pose);});assert(spriteDraws>before);canvas.restoreGState();}
            }
            char name[80];snprintf(name,sizeof(name),"/%s-%03d.png",id,i);save(ctx,out+name);CGContextRelease(ctx);
        }
        assert(typing.size()>=3);
        auto ctx=bitmap(1440,880);current=ctx;CGContextTranslateCTM(ctx,0,880);CGContextScaleCTM(ctx,1,-1);
        {CGCanvas canvas(ctx);std::vector<RoamPose> poses={RoamPose::sit,RoamPose::walk,RoamPose::run,RoamPose::curl,RoamPose::crouch,RoamPose::air,RoamPose::climb,RoamPose::peek};
         for(int i=0;i<16;++i){canvas.saveGState();canvas.translateBy(float(i%6*240),float(i/6*290));
            canvas.setFillColor(Color::white(i%2?.25f:1,1));canvas.fill({0,0,240,290});canvas.translateBy(15,40);
            CatRenderer::WalkerPose pose;pose.pose=poses[i/2];pose.phase=1.2f;pose.time=1;pose.facing=i%2?-1:1;
            pose.curl=1;pose.asleep=pose.pose==RoamPose::curl;pose.peekEdge=i%2?RoamEdge::left:RoamEdge::right;pose.peekReveal=1;
            const int before=spriteDraws;CatRenderer::drawing(received,[&]{CatRenderer::drawWalker(canvas,pose);});assert(spriteDraws>before);canvas.restoreGState();}
        }
        save(ctx,out+"/"+id+"-poses.png");CGContextRelease(ctx);
        std::cout<<"PASS "<<id<<": built-in, wire roundtrip, "<<typing.size()<<" seated frames, 120 animation frames, 16 visitor poses\n";
    }
    CharacterSprites::reset();CharacterSprites::load=[](const std::string&,bool){return CanvasImage{};};
    assert(CharacterSprites::kind(PetLibrary::shared().pet("chi"))==CharacterSprites::Kind::none);
    assert(CharacterSprites::kind(PetLibrary::shared().pet("luo-xiaohei"))==CharacterSprites::Kind::none);
    assert(CharacterSprites::kind(PetLibrary::shared().pet("nailong"))==CharacterSprites::Kind::none);
    assert(CharacterSprites::kind(PetLibrary::shared().pet("siamese-mocha"))==CharacterSprites::Kind::none);
    assert(CharacterSprites::kind(PetLibrary::shared().pet("shiro"))==CharacterSprites::Kind::none);
    std::cout<<"PASS missing sprites safely use PetSpec fallback\n";
}
