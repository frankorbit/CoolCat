// Run from the repository root. Defaults uses in-memory storage in this standalone test.
// clang++ -std=c++17 -I windows/src/core -I shared/Arcade tests/shortcuts/layout.cpp -o /tmp/coolcat-layout
// /tmp/coolcat-layout && /tmp/coolcat-layout seeded
#include <cassert>
#include <cstdio>
#include "ArcadeArt.h"
#include "CatPhysics.hpp"
using namespace coolcat;
static void box(void* ctx,int x,int y,int w,int h,uint32_t) {
    auto rect=static_cast<int*>(ctx);
    if(x<rect[0] || y<rect[1] || w<=0 || h<=0 || x+w>rect[2] || y+h>rect[3]) {
        printf("out of bounds (%d,%d) %dx%d in %d,%d,%d,%d\n",x,y,w,h,rect[0],rect[1],rect[2],rect[3]);
        fflush(stdout);assert(false);
    }
}
int main(int argc,char**) {
    auto& prefs=Defaults::standard();
    if(argc>1) {prefs.setNumber("CoolCat.ShortcutSize",180);prefs.setNumber("CoolCat.ShortcutLift",-50);prefs.setBool("CoolCat.ShowToolsShortcut",false);}
    auto& s=CatSettings::shared();
    assert(s.showToolsShortcut==(argc==1) && s.shortcutTheme==0 && s.shortcutSize==(argc>1?150:100) && s.shortcutLift==(argc>1?-50:0));
    s.setShortcutTheme(2); s.setShortcutSide(2); s.setShortcutGap(16); s.setShortcutLift(-10); s.setShowToolsShortcut(true);
    assert(prefs.number("CoolCat.ShortcutTheme")==2 && prefs.number("CoolCat.ShortcutGap")==16 && prefs.number("CoolCat.ShortcutLift")==-10 && prefs.number("CoolCat.ShortcutSide")==2 && prefs.boolean("CoolCat.ShowToolsShortcut")==true);
    int bounds[4]={0,0,284,256};
    for(int theme=0;theme<3;theme++){
        CCSkin skin{{bounds,box},[](void* p,int x,int y,int w,int h,int,uint32_t c,uint32_t,int){box(p,x,y,w,h,c);},
            [](void* p,const int* pts,int n,uint32_t c,uint32_t,int){for(int i=0;i<n;i++)box(p,pts[2*i],pts[2*i+1],1,1,c);},theme};
        for(int i=0;i<8;i++){
            int x=12+i%2*132,y=48+i/2*44;
            assert(ccHitTool(1,8,x+65,y+18)==i);
            assert(ccHitTool(1,8,x+65,y+42)==-1);
            bounds[0]=x;bounds[1]=y;bounds[2]=x+126;bounds[3]=y+39;
            ccToolIcon(skin,x+8,y+6,i);
        }
        bounds[0]=0;bounds[1]=0;bounds[2]=42;bounds[3]=172;
        for(int i=0;i<4;i++) ccDrawKey(skin,i*44,i,i%2,1,1);
    }
    int scenarios=0;
    for(int width:{640,1024,1440,1920})for(int x=-80;x<width-200;x+=30)
    for(int side=0;side<3;side++)for(int gap:{-24,0,180})for(double scale:{0.75,1.0,1.5}) {
        auto pos=ccPlacement(x,x+282,width,scale,side,gap,1);
        assert(pos.rail>=0 && pos.rail+42*scale<=width && pos.panel>=0 && pos.panel+284*scale<=width);
        assert(pos.rail+42*scale<=pos.panel || pos.panel+284*scale<=pos.rail);
        ++scenarios;
    }
    printf("PASS: %d placements, all 3 skins and preference round-trip\n",scenarios);
}
