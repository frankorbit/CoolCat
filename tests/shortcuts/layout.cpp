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
static void gloveTests() {
    CCGloveCue a{}, b{}, observer{};
    int open=0;
    ccGloveObserve(&a,1,"match","invite",0,30,10);
    ccGloveObserve(&b,2,"match","invite",1,29,11);
    ccGloveObserve(&observer,3,"match","sealed",-1,10,13);
    assert(a.kind==CCGloveSend && b.kind==CCGloveReceive && !observer.active);
    ccGloveObserve(&b,2,"match","invite",1,28,11.5);
    assert(ccGloveStep(&b,11.6,2,"match",1,&open)>0 && !open);
    assert(ccGloveStep(&b,11.65,2,"match",1,&open)<0 && open);
    assert(ccGloveStep(&b,11.8,2,"match",1,&open)<0 && !open);
    assert(ccInviteHit(252,110)==1 && ccInviteHit(388,111)==0);
    assert(ccInviteHit(308,65)<0 && ccInviteHit(322,113)<0);
    assert(ccInviteHit(CCInviteRedX,CCInviteRedY)<0);
    // Command response, repeated polls and eventual settlement give one bump.
    for (auto* cue:{&a,&b}) {
        ccGloveObserve(cue,cue->owner,"match","sealed",0,10,13);
        assert(ccGloveStep(cue,13.04,cue->owner,"match",1,&open)<0 && !open);
        assert(ccGloveStep(cue,13.09,cue->owner,"",1,&open)>0 && !open);
        ccGloveObserve(cue,cue->owner,"match","sealed",0,9,14);
        ccGloveObserve(cue,cue->owner,"match","done",0,1.5,23);
        assert(cue->kind==CCGloveBump && cue->start==13.08);
        assert(ccGloveStep(cue,23,cue->owner,"",1,&open)<0);
    }
    // No spectators: the snapshot skips sealed. Never cover the start of play.
    ccGloveObserve(&a,1,"next","done",0,.48,30);
    assert(a.kind==CCGloveBump && fabs(a.start+a.duration-30.48)<1e-6);
    assert(ccGloveStep(&a,30.5,1,"",1,&open)<0);
    ccGloveObserve(&a,1,"old","done",0,-1,31);
    assert(!a.active);
    for (int reason=0;reason<3;reason++) {
        CCGloveCue c{};
        ccGloveObserve(&c,2,"cancel","invite",1,10,4);
        assert(ccGloveStep(&c,4.6,reason==0?3:2,reason==1?"":"cancel",reason!=2,&open)<0 && !open);
        ccGloveObserve(&c,2,"cancel","invite",1,9,5);
        assert(!c.active);
    }
    for (double x:{80.,1000.}) {
        auto send=ccGloveFrame(CCGloveSend,1,1280,720,x,600);
        auto receive=ccGloveFrame(CCGloveReceive,0,1280,720,x,600);
        assert(send.left+send.x>1280 && receive.left+receive.x<0);
        auto parked=ccGloveFrame(CCGloveReceive,1,1280,720,x,600);
        assert(fabs(parked.left+parked.x-(640-CCInviteWidth/2+CCInviteRedX))<.01);
        assert(fabs(parked.top+parked.y-360)<.01);
    }
    puts("PASS: glove flights, invitation, cancellation and one bump per bout");
}

static void watchPlacementTests() {
    for(double width:{640.,1024.,1280.,1366.,1440.,1920.,2560.,3840.})
    for(double dpi:{1.,1.25,1.5,2.}) for(double pet:{.5,1.,1.5}) {
        double height=width*9/16, arena=750*pet*dpi;
        auto p=ccPlaceWatch(width,height,arena,arena*.7,dpi,12*dpi);
        assert(p.left>=0 && p.bottom>=0 && p.scale>0);
        assert(p.left+CCWatchWidth*p.scale<=width+.01);
        assert(p.bottom+CCWatchHeight*p.scale<=height+.01);
        if((width-arena)*.5>=(CCWatchWidth+24)*dpi)
            assert(p.left+CCWatchWidth*p.scale<=(width-arena)*.5-12*dpi+.01);
    }
    auto p=ccPlaceWatch(1920,1040,750,525,1,12);
    assert(p.left==189 && p.bottom==12 && p.scale==1);
}
int main(int argc,char**) {
    watchPlacementTests();
    gloveTests();
    assert(ccStandingHit(47,22)==0 && ccStandingHit(113,22)==0 && ccStandingHit(114,22)==1);
    assert(ccStandingHit(180,38)==1 && ccStandingHit(190,22)==-1 && ccStandingHit(150,48)==-1);
    CCWatchCard card{8,4673,3,2,0,0,0,0,0,0};
    assert(ccWatchPercent(0,0)==0 && ccWatchPercent(0,7)==0 && ccWatchPercent(4,0)==100);
    assert(ccWatchPercent(12,8)==60 && ccWatchPercent(2,4)==33);
    assert(ccWatchResultFrame(0,1)==0 && ccWatchResultFrame(1,1)==30 && ccWatchResultFrame(4,1)==90);
    assert(ccWatchResultFrame(0,0)==90);
    auto updated=card;
    updated.blueFish++;
    assert(!ccWatchSame(card,updated));
    assert(ccWatchHit(card,257,275)==-1 && ccWatchHit(card,192,305)==-1);
    assert(ccWatchFrame(1.0,0)==0 && ccWatchFrame(1.0,1)==16 && ccWatchFrame(2.0,1)==0);
    assert(ccWatchHit(card,45,223)==CCWatchRed && ccWatchHit(card,277,223)==CCWatchBlue);
    assert(ccWatchHit(card,45,120)==-1 && ccWatchHit(card,277,120)==-1);
    assert(ccWatchHit(card,45,60)==-1 && ccWatchHit(card,192,223)==-1);
    assert(ccWatchHit(card,257,341)==CCWatchAmount+2 && ccWatchHit(card,302,341)==-1);
    assert(ccWatchHit(card,192,388)==CCWatchJoin && ccWatchHit(card,354,20)==CCWatchClose);
    assert(ccWatchHit(card,154,20)==-1);
    assert(ccPawWin(1000)==9 && ccPawWin(2500)==8 && ccPawWin(5000)==6 && ccPawWin(9900)==3);
    card.paw=2;
    assert(ccWatchHit(card,344,151)==CCWatchShop);
    card.paw=0;
    card.multiple=1;
    assert(ccWatchHit(card,154,20)==CCWatchNext);
    card.watching=1;
    assert(ccWatchHit(card,192,388)==-1 && ccWatchHit(card,45,223)==CCWatchRed);
    card.watching=0;
    for (int state=0;state<6;state++) {
        auto c=card;
        if (state==0) c.seconds=0;
        if (state==1) c.fish=0;
        if (state==2) c.pending=1;
        if (state==3) c.stake=2;
        if (state==4) c.participant=1;
        if (state==5) c.winner=2;
        assert(ccWatchHit(c,354,20)==CCWatchClose && ccWatchHit(c,154,20)==CCWatchNext);
        assert(ccWatchHit(c,45,223)==-1 && ccWatchHit(c,277,223)==-1 && ccWatchHit(c,155,341)==-1);
        assert(ccWatchHit(c,192,388)==(state>=3?-1:CCWatchJoin));
    }
    auto& prefs=Defaults::standard();
    if(argc>1) {prefs.setNumber("CoolCat.ShortcutSize",180);prefs.setNumber("CoolCat.ShortcutLift",-50);prefs.setBool("CoolCat.ShowToolsShortcut",false);}
    if(argc>1) prefs.setBool("CoolCat.ArenaGloveEffects",false);
    auto& s=CatSettings::shared();
    assert(s.arenaGloveEffects==(argc==1));
    assert(s.showNestShortcut && s.showShopShortcut);
    assert(s.showBreakerShortcut);
    s.setShowBreakerShortcut(false);
    assert(!s.showBreakerShortcut && prefs.boolean("CoolCat.ShowBreakerShortcut")==false);
    s.setShowNestShortcut(false);
    assert(!s.showNestShortcut && s.showShopShortcut && prefs.boolean("CoolCat.ShowNestShortcut")==false);
    s.setShowShopShortcut(false);
    assert(prefs.boolean("CoolCat.ShowShopShortcut")==false);
    s.setArenaGloveEffects(false);
    assert(prefs.boolean("CoolCat.ArenaGloveEffects")==false);
    assert(s.showToolsShortcut==(argc==1) && s.shortcutTheme==0 && s.shortcutSize==(argc>1?150:100) && s.shortcutLift==(argc>1?-50:0));
    s.setShortcutTheme(2); s.setShortcutSide(2); s.setShortcutGap(16); s.setShortcutLift(-10); s.setShowToolsShortcut(true);
    assert(prefs.number("CoolCat.ShortcutTheme")==2 && prefs.number("CoolCat.ShortcutGap")==16 && prefs.number("CoolCat.ShortcutLift")==-10 && prefs.number("CoolCat.ShortcutSide")==2 && prefs.boolean("CoolCat.ShowToolsShortcut")==true);
    int bounds[4]={0,0,284,256};
    for(int theme=0;theme<3;theme++){
        CCSkin skin{{bounds,box},[](void* p,int x,int y,int w,int h,int,uint32_t c,uint32_t,int){box(p,x,y,w,h,c);},
            [](void* p,const int* pts,int n,uint32_t c,uint32_t,int){for(int i=0;i<n;i++)box(p,pts[2*i],pts[2*i+1],1,1,c);},theme};
        bounds[2]=CCWidth;bounds[3]=CCHead;
        ccStandingTabs(skin,0);
        ccStandingTabs(skin,1);
        bounds[2]=CCWatchWidth;bounds[3]=CCWatchHeight;
        for(int reward=-2;reward<=2;reward++) for(int side=-1;side<2;side++) for(int winner=0;winner<=2;winner++) for(int frame=0;frame<=90;frame++) {
            auto sample=card;
            sample.watchDraw=reward!=-2;
            sample.watchFish=reward;
            sample.stake=side<0?0:2;
            sample.side=side;
            sample.frame=frame%32;
            sample.winner=winner;
            sample.payout=side>=0 && winner==side+1 ? 4 : 0;
            sample.resultFrame=frame;
            sample.hasSupport=frame!=0;
            sample.redFish=frame%5 ? 500 : 0;
            sample.blueFish=frame%3 ? 1 : 0;
            ccDrawWatch(skin,sample,-1,"red","blue",
                        [](void* p,int x,int y,int w,int h){box(p,x,y,w,h,0);},[](void*,int,double,double,double,double,double){},
                        bounds,[](void* p,const char*,int x,int y,int w,int h,uint32_t c){box(p,x,y-h/2,w,h,c);});
        }
        for(int i=0;i<8;i++){
            int x=12+i%2*132,y=48+i/2*44;
            assert(ccHitTool(1,8,x+65,y+18)==i);
            assert(ccHitTool(1,8,x+65,y+42)==-1);
            bounds[0]=x;bounds[1]=y;bounds[2]=x+126;bounds[3]=y+39;
            ccToolIcon(skin,x+8,y+6,i);
        }
        bounds[0]=0;bounds[1]=0;bounds[2]=42;bounds[3]=304;
        for(int i=0;i<7;i++) ccDrawKey(skin,i*44,i,i%2,1,1);
        bounds[2]=764;bounds[3]=562;
        ccMarketPanel(skin,764,562,0);
        ccMarketHeader(skin,24,4);
        bounds[2]=284;bounds[3]=286;
        ccMarketPanel(skin,284,286,1);
        bounds[2]=72;bounds[3]=62;
        for(int i=0;i<=14;i++) ccMarketProduct(skin,0,0,i);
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
