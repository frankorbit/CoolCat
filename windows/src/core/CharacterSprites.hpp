#pragma once
// Bundled character atlases; shared animation/crop rules, platform-specific PNG decoding.
#include "CanvasImage.hpp"
#include "PetSpec.hpp"
#include "CatPhysics.hpp"
#include <array>
#include <vector>
namespace coolcat {
struct CharacterSprites {
    enum class Kind { none, chi, xiaohei, nailong, mocha, shiro };
    struct Frame { CanvasImage image; Pt origin; };
    using Load = std::function<CanvasImage(const std::string&, bool)>;
    using Crop = std::function<CanvasImage(const CanvasImage&, Rect)>;
    static inline Load load;
    static inline Crop crop;
    static inline DrawCanvasImage drawImage;
    static inline std::vector<Frame> chi, cat, human, nailong, mocha, shiro;
    static inline CanvasImage chiHead, catHead, nailongHead, mochaHead, shiroHead;
    static inline bool attempted = false;
    static Kind kind(const std::optional<PetSpec>& spec) {
        if (!spec) return Kind::none;
        Kind result = spec->id == "shiro" ? Kind::shiro : spec->id == "siamese-mocha" ? Kind::mocha : spec->id == "nailong" ? Kind::nailong : spec->id == "chi" ? Kind::chi :
            (spec->seatedForm == "xiaoheiHuman" || spec->id == "luo-xiaohei" ? Kind::xiaohei : Kind::none);
        if (result == Kind::none || !load || !crop || !drawImage) return Kind::none;
        ensureLoaded();
        if (result == Kind::shiro && shiro.size() == 16 && shiroHead.handle) return result;
        if (result == Kind::mocha && mocha.size() == 16 && mochaHead.handle) return result;
        if (result == Kind::nailong && nailong.size() == 16 && nailongHead.handle) return result;
        if (result == Kind::chi && chi.size() == 16 && chiHead.handle) return result;
        if (result == Kind::xiaohei && cat.size() == 12 && human.size() == 6 && catHead.handle) return result;
        return Kind::none; // Missing/corrupt art falls back to the normal PetSpec renderer.
    }
    static void reset() { chi.clear();cat.clear();human.clear();nailong.clear();mocha.clear();mochaHead={};shiro.clear();shiroHead={};chiHead={};catHead={};nailongHead={};attempted=false; }
    static void ensureLoaded() {
        if (attempted) return;
        attempted=true;
        const auto dog = load("shiro-atlas.png",false);
        if (dog.handle && dog.width == dog.height && dog.width >= 4) {
            const float baselines[] = {.93f,.93f,.93f,.93f,.88f,.88f,.88f,.88f,.80f,.83f,.85f,.77f,.90f,.93f,.93f,.93f};
            for(int i=0;i<16;++i) {
                int x=i%4*dog.width/4,y=i/4*dog.height/4;
                int w=(i%4+1)*dog.width/4-x,h=(i/4+1)*dog.height/4-y;
                auto cell=crop(dog,Rect{float(x),float(y),float(w),float(h)});
                if(!cell.handle){shiro.clear();break;}
                shiro.push_back({cell,{w*.5f,h*baselines[i]}});
            }
            if(shiro.size()==16){float s=float(shiro[0].image.width);shiroHead=crop(shiro[0].image,{s*.03f,s*.14f,s*.94f,s*.50f});}
        }
        const auto siamese = load("siamese-mocha-atlas.png",false);
        if (siamese.handle && siamese.width == siamese.height && siamese.width >= 4) {
            const float baselines[] = {.98f,.98f,.98f,.98f,.92f,.92f,.92f,.92f,.80f,.80f,.83f,.90f,.81f,.98f,.96f,.98f};
            for(int i=0;i<16;++i) {
                int x=i%4*siamese.width/4,y=i/4*siamese.height/4;
                int w=(i%4+1)*siamese.width/4-x,h=(i/4+1)*siamese.height/4-y;
                auto cell=crop(siamese,Rect{float(x),float(y),float(w),float(h)});
                if(!cell.handle){mocha.clear();break;}
                mocha.push_back({cell,{w*.5f,h*baselines[i]}});
            }
            if(mocha.size()==16){float s=float(mocha[0].image.width);mochaHead=crop(mocha[0].image,{s*.18f,s*.04f,s*.64f,s*.58f});}
        }
        const auto dragon = load("nailong-atlas.png",true);
        if (dragon.handle && dragon.width == dragon.height && dragon.width >= 4) {
            const float baselines[] = {.95f,.95f,.95f,.95f,.93f,.93f,.93f,.93f,.91f,.89f,.92f,.85f,.89f,.90f,.90f,.90f};
            for(int i=0;i<16;++i) {
                int x=i%4*dragon.width/4,y=i/4*dragon.height/4;
                int w=(i%4+1)*dragon.width/4-x,h=(i/4+1)*dragon.height/4-y;
                auto cell=crop(dragon,Rect{float(x),float(y),float(w),float(h)});
                if(!cell.handle){nailong.clear();break;}
                nailong.push_back({cell,{w*.5f,h*baselines[i]}});
            }
            if(nailong.size()==16){float s=float(nailong[0].image.width);nailongHead=crop(nailong[0].image,{s*.24f,s*.04f,s*.52f,s*.48f});}
        }
        const auto atlas = load("chi-atlas.png",true);
        if (atlas.handle && atlas.width == atlas.height && atlas.width >= 4) {
            const float baselines[] = {.94f,.94f,.94f,.94f,.91f,.91f,.91f,.91f,.82f,.87f,.84f,.72f,.90f,.94f,.93f,.94f};
            for(int i=0;i<16;++i) {
                int x=i%4*atlas.width/4,y=i/4*atlas.height/4;
                int w=(i%4+1)*atlas.width/4-x,h=(i/4+1)*atlas.height/4-y;
                auto cell=crop(atlas,Rect{float(x),float(y),float(w),float(h)});
                if(!cell.handle){chi.clear();break;}
                chi.push_back({cell,{w*.5f,h*baselines[i]}});
            }
            if(chi.size()==16){float side=float(chi[0].image.width);chiHead=crop(chi[0].image,{side*.18f,side*.04f,side*.64f,side*.58f});}
        }
        const std::vector<Rect> catRects={{13,100,295,239},{324,102,296,237},{637,103,294,237},{950,104,297,240},
            {11,525,294,236},{324,530,295,221},{638,525,293,210},{950,534,296,223},
            {37,931,247,250},{322,993,273,189},{635,986,288,193},{950,923,296,225}};
        const std::vector<Pt> origins={{145,237},{148,235},{148,235},{148,238},{147,234},{148,219},
            {147,208},{148,221},{121,248},{150,187},{150,191},{148,223}};
        cat=frames(load("xiaohei-cat-v2.png",false),catRects,origins);
        human=frames(load("xiaohei-human-v2.png",false),{{146,17,268,484},{627,20,267,480},{1108,21,266,480},
            {147,532,267,481},{627,532,267,481},{1107,528,268,485}},std::vector<Pt>(6));
        if(cat.size()==12)catHead=crop(cat[8].image,{0,0,247,182});
    }
    static std::vector<Frame> frames(const CanvasImage& atlas,const std::vector<Rect>& rects,const std::vector<Pt>& origins){
        std::vector<Frame> result;
        if(!atlas.handle)return result;
        for(size_t i=0;i<rects.size();++i){auto cell=crop(atlas,rects[i]);if(!cell.handle)return {};result.push_back({cell,origins[i]});}
        return result;
    }
    static int seatedFrame(Kind kind,const CatPhysics& p) {
        if(p.effectiveEyeClosure()>.7f)return kind!=Kind::xiaohei?1:4;
        if(p.leftPawTyping||p.rightPawTyping){
            if(kind!=Kind::xiaohei)return std::array<int,4>{0,2,0,3}[int(p.time*10)%4];
            return std::array<int,6>{0,1,0,2,3,0}[int(p.time*12)%6];
        }
        if(kind==Kind::xiaohei){
            if(std::hypot(p.leftPaw.point().x-CatPhysics::leftPawRest.x,p.leftPaw.point().y-CatPhysics::leftPawRest.y)>8&&!p.leftPawOnMouse)return 3;
            if(p.headYaw.value<-.4f)return 5;
        }
        return 0;
    }
    static void seated(Canvas& ctx,Kind kind,float seatX,const CatPhysics& p){
        const auto& frame=(kind==Kind::shiro?shiro:(kind==Kind::mocha?mocha:(kind==Kind::nailong?nailong:(kind==Kind::chi?chi:human))))[seatedFrame(kind,p)];
        if(kind!=Kind::xiaohei){float size=kind==Kind::nailong?200:215;drawImage(ctx,frame.image,{seatX-size/2+p.headYaw.value*2,
            260-size*(kind==Kind::shiro?.93f:(kind==Kind::mocha?.98f:(kind==Kind::nailong?.95f:.94f)))+p.headOffsetY.value*.18f+float(std::sin(p.time*2.1f))*.6f,size,size});}
        else {float w=frame.image.width*.44f,h=frame.image.height*.44f;ctx.saveGState();ctx.clipTo({0,0,360,288});
            drawImage(ctx,frame.image,{seatX-w/2,288-h+p.headOffsetY.value*.18f+float(std::sin(p.time*2.1f))*.5f,w,h});ctx.restoreGState();}
    }
};
} // namespace coolcat
