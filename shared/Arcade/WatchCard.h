#pragma once
#include <stdio.h>
#include <math.h>

// One coordinate system for the neon arena on both desktops.
enum { CCWatchWidth=384, CCWatchHeight=422, CCWatchRed=0, CCWatchBlue=1,
       CCWatchJoin=2, CCWatchClose=3, CCWatchAmount=4, CCWatchNext=9, CCWatchShop=10,
       CCWatchLeft=17, CCWatchRight=203, CCWatchPanel=164, CCWatchPanelY=176, CCWatchBetY=207,
       CCWatchChipX=147, CCWatchChipY=324, CCWatchChipStep=45, CCWatchJoinY=370 };
// Relative to the bottom-left of the work area on the arena monitor.
// Keep the card still from betting through playback, including on narrow screens.
typedef struct { double left,bottom,scale; } CCWatchPlacement;
static inline CCWatchPlacement ccPlaceWatch(double width,double height,double arenaWidth,double arenaHeight,
                                          double preferred,double gap) {
    const double side=(width-arenaWidth)*.5;
    const double fit=fmin(preferred,fmin(width/CCWatchWidth,height/CCWatchHeight));
    const double beside=(side-2*gap)/CCWatchWidth;
    CCWatchPlacement result;
    result.scale=beside>=fit*.78 ? fmin(fit,beside) : fit;
    const double w=CCWatchWidth*result.scale,h=CCWatchHeight*result.scale;
    result.left=fmax(0,fmin(width-w,fmax(gap,side-gap-w)));
    result.bottom=fmax(0,fmin(height-h,gap));
    if(result.left+w>side && height>=arenaHeight+h+gap)
        result.bottom=arenaHeight+gap;
    return result;
}
typedef struct {
    int seconds, odds, fish, amount, stake, side, watching, pending, multiple;
    int frame, hasSupport, redFans, blueFans, redFish, blueFish, participant;
    int winner, payout, resultFrame; // winner: 0 pending, 1 red, 2 blue
    int paw, reward; // paw: 0 legacy, 1 fish only, 2 eligible
    int watchDraw, watchFish; // -1 pending or ineligible, zero is a real draw
} CCWatchCard;

static inline int ccPawWin(int q) {
    int bonus=8*(10000-q)/10000;
    return 2+(bonus<1?1:bonus>7?7:bonus);
}

static inline int ccWatchSame(CCWatchCard a,CCWatchCard b) {
    return a.watchDraw==b.watchDraw && a.watchFish==b.watchFish && a.paw==b.paw && a.reward==b.reward && a.seconds==b.seconds && a.odds==b.odds && a.fish==b.fish && a.amount==b.amount &&
           a.stake==b.stake && a.side==b.side && a.watching==b.watching && a.pending==b.pending &&
           a.multiple==b.multiple && a.frame==b.frame && a.hasSupport==b.hasSupport &&
           a.redFans==b.redFans && a.blueFans==b.blueFans && a.redFish==b.redFish && a.blueFish==b.blueFish &&
           a.participant==b.participant && a.winner==b.winner && a.payout==b.payout && a.resultFrame==b.resultFrame;
}
static inline int ccWatchResultFrame(double elapsed,int animate) {
    return animate ? (int)fmin(90,fmax(0,elapsed*30)) : 90;
}
static inline int ccWatchFrame(double seconds, int animate) {
    return animate ? (int)(fmod(seconds,2.)*16) : 0;
}
static inline int ccWatchOpen(CCWatchCard c) {
    return !c.participant && !c.winner && c.seconds>0 && !c.pending && !c.stake && c.fish>0;
}
static inline int ccWatchHit(CCWatchCard c, double x, double y) {
    if (c.multiple && x>=126 && x<180 && y>=12 && y<43) return CCWatchNext;
    if (x>=338 && x<373 && y>=10 && y<44) return CCWatchClose;
    if (c.winner || c.participant) return -1;
    if (c.paw && x>=321 && x<368 && y>=137 && y<171) return CCWatchShop;
    if (x>=17 && x<367 && y>=CCWatchJoinY && y<CCWatchJoinY+36 && !c.watching && !c.stake) return CCWatchJoin;
    if (!ccWatchOpen(c)) return -1;
    if (y>=CCWatchChipY && y<CCWatchChipY+35 && x>=CCWatchChipX && x<367) {
        int i=(int)(x-CCWatchChipX)/CCWatchChipStep;
        if (x-CCWatchChipX-i*CCWatchChipStep<40 && i<c.fish) return CCWatchAmount+i;
    }
    if (c.amount>=1 && c.amount<=5 && c.amount<=c.fish && y>=CCWatchBetY && y<CCWatchBetY+33) {
        if (x>=CCWatchLeft+5 && x<CCWatchLeft+CCWatchPanel-5) return CCWatchRed;
        if (x>=CCWatchRight+5 && x<CCWatchRight+CCWatchPanel-5) return CCWatchBlue;
    }
    return -1;
}

typedef void (*CCWatchBackground)(void*,int,int,int,int);
typedef void (*CCWatchLabel)(void*,const char*,int,int,int,int,uint32_t);

static inline uint32_t ccWatchMix(uint32_t a,uint32_t b,double t) {
    uint32_t out=0;
    for(int k=0;k<24;k+=8)
        out|=(uint32_t)(((a>>k)&255)*(1-t)+((b>>k)&255)*t+.5)<<k;
    return out;
}

// Draw the falloff in logical units so the glass tube has the same width at every DPI.
static inline void ccWatchTube(CCSkin s,int x,int y,int w,int h,int r,uint32_t tint,
                               uint32_t fill,int spread,double intensity) {
    for(int i=spread;i>0;--i) {
        double a=1.-(i-1.)/spread;
        ccRound(s,x-i,y-i,w+2*i,h+2*i,r+i,ccWatchMix(0x0b0820,tint,a*a*a*intensity),0,0);
    }
    ccRound(s,x,y,w,h,r,ccWatchMix(fill,tint,.22*intensity),ccWatchMix(tint,CCWhite,.55*intensity),2);
    ccRound(s,x+3,y+3,w-6,h-6,r-3,fill,0,0);
}

static inline void ccWatchSlash(CCSkin s,int x,int y,int w,int h,int skew,uint32_t color) {
    const int pts[]={x+skew,y,x+w+skew,y,x+w,y+h,x,y+h};
    s.poly(s.ink.context,pts,4,color,0,0);
}

static inline void ccWatchVS(CCSkin s) {
    // A split bolt behind italic lettering.
    const int bolt[]={207,49,182,85,193,85,176,124,205,86,193,86};
    s.poly(s.ink.context,bolt,6,0xffcf39,0x8a46f9,2);
    const int ring[]={182,64,202,64,216,78,216,96,202,110,182,110,168,96,168,78};
    s.poly(s.ink.context,ring,8,0x130b29,0x7138c2,4);
    s.poly(s.ink.context,ring,8,0x1c0e37,0xdba2ff,1);
    const int v[]={175,78,181,78,182,90,188,78,194,78,184,97,177,97};
    const int letterS[]={198,78,210,78,209,82,199,82,198,85,207,85,208,87,206,95,203,97,
                         190,97,191,93,201,93,202,90,194,90,193,88,195,81};
    s.poly(s.ink.context,v,7,0xfff1a4,0,0);
    s.poly(s.ink.context,letterS,16,0xffcd41,0,0);
}

// The split represents fish, not the probability printed on the two tickets.
static inline int ccWatchPercent(int red,int blue) {
    double total=(double)red+blue;
    return total>0 ? (int)(100.*red/total+.5) : 0;
}
static inline void ccWatchSupport(CCSkin s,CCWatchCard c,void* ctx,CCWatchLabel label) {
    const int active=c.redFish || c.blueFish;
    const int pct=ccWatchPercent(c.redFish,c.blueFish);
    const uint32_t pink=0xff789d, ice=0x5beaff;
    char buf[96];
    if(!c.hasSupport) {
        label(ctx,"等待全场押注统计",17,284,350,14,0xa69bc7);
        return;
    }
    for(int i=0;i<2;i++) {
        int fans=i?c.blueFans:c.redFans, fish=i?c.blueFish:c.redFish;
        snprintf(buf,sizeof buf,"%d 人 · %d 条",fans,fish);
        label(ctx,buf,i?228:16,266,140,fish>9999?11:14,i?ice:pink);
    }
    label(ctx,active?"鱼干占比":"暂无押注",146,266,92,12,0xc6bde7);
    ccRound(s,18,280,348,12,6,0x2c234c,0,0);
    if(!active) {
        label(ctx,c.seconds>0?"等第一位观众押注":"本场无人押注",17,305,350,12,0xaca1cd);
        return;
    }
    const int split=!c.redFish?0:!c.blueFish?344:(int)fmax(6,fmin(338,round(344.*c.redFish/((double)c.redFish+c.blueFish))));
    for(int i=0;i<2;i++) {
        int w=i?344-split:split, x=i?20+split:20;
        if(w) {
            ccRound(s,x,282,w,8,4,i?0x0097fb:0xfe145a,0,0);
            ccRound(s,x+2,283,w-4,3,1,i?ice:pink,0,0);
        }
        snprintf(buf,sizeof buf,i?"蓝方   %d%%":"红方   %d%%",i?100-pct:pct);
        label(ctx,buf,i?273:13,305,98,13,i?ice:pink);
    }
    if(split>0 && split<344) ccWatchSlash(s,15+split,278,4,16,6,CCWhite);
    snprintf(buf,sizeof buf,"共 %d 人 · %d 条",c.redFans+c.blueFans,c.redFish+c.blueFish);
    label(ctx,buf,99,305,186,13,0xe6defa);
}

static inline void ccWatchFish(CCSkin s,int x,int y,int k,uint32_t tint) {
    ccTriangle(s,x-3*k,y,x-8*k,y-4*k,x-8*k,y+4*k,tint,0x7d3625,1);
    ccRound(s,x-4*k,y-3*k,10*k,6*k,3*k,tint,0x7d3625,1);
    ccRound(s,x-2*k,y-2*k,4*k,k,1,0xfffbd0,0,0);
    ccRound(s,x+2*k,y-k,2*k,2*k,k,0x44182b,0,0);
}

// After the winner lands, unfold a gift in the former live support strip.
// Only published server amounts animate. Rendering never changes a balance.
static inline void ccWatchGift(CCSkin s,CCWatchCard c,void* ctx,CCWatchLabel label) {
    const int f=c.resultFrame-12, amount=c.watchFish;
    const uint32_t gold=0xffdc72, mint=0x61ffdc;
    int x=140, y=287;
    const double lift=ccEase((f-6)/8.);
    const double settle=ccEase((f-14)/11.);
    const int shake=f<8?(f%4<2?-2:2):0;
    const int lidY=y-9-(int)(lift*13-settle*5);
    const int lidX=x+shake-(int)(10*settle);
    ccRound(s,17,255,350,60,13,0x20153c,ccWatchMix(0x604580,amount?gold:mint,lift*.7),1);
    ccRound(s,110,262,60,46,11,0x332053,0,0);
    ccRound(s,x-15,y-6,30,20,5,0xe74b79,0xffb88a,1);
    ccBox(s.ink,x-3,y-6,6,20,gold);
    ccRound(s,x-13,y-6,26,3,1,0x65184a,0,0);
    ccRound(s,lidX-18,lidY,36,8,3,0xff6486,0xffc69d,1);
    ccBox(s.ink,lidX-3,lidY,6,8,gold);
    for(int dir=-1;dir<=1;dir+=2)
        ccRound(s,lidX+dir*5-5,lidY-5,10,6,3,0x75315b,gold,2);
    const int end=amount==2?53:44;
    label(ctx,"围观礼",28,276,72,16,0xffefd1);
    label(ctx,amount && f>=end?"已入鱼干罐":f<end?"正在拆礼物":"下次再来呀",25,297,78,11,0xc5bee5);
    ccRound(s,251,268,102,34,12,amount?0x482539:0x17334a,amount?gold:mint,1);
    int landed=0;
    for(int i=0;i<amount;i++) {
        int t=f-11-9*i;
        if(t<0) continue;
        if(t>=33) ++landed;
        if(t<33) {
            for(int k=3;k>=0;k--) {
                if(t<k*2) continue;
                double u=(t-k*2)/33.;
                int px=146+(int)(118*u), py=281+(int)(4*u-53*u*(1-u));
                if(k) ccRound(s,px-2,py-2,5-k,5-k,1,ccWatchMix(gold,0x20153c,k*.24),0,0);
                else ccWatchFish(s,px,py,2,gold);
            }
        }
        if(t>=33 && t<45) {
            for(int j=0;j<8;j++) {
                double angle=j*.785398;
                int px=302+(int)((45+t-33)*cos(angle)),py=285+(int)((14+(t-33)*.72)*sin(angle));
                int r=t<39?3:2;
                const int star[]={px-r,py,px,py-r-1,px+r,py,px,py+r+1};
                s.poly(s.ink.context,star,4,j%2?gold:CCWhite,0,0);
            }
        }
    }
    if(!amount && f>=12) {
        // Empty gift: a little paw stamp instead of a winning burst.
        const int k=209, h=289-(int)(6*ccEase((f-12)/14.));
        ccRound(s,k-8,h,17,11,5,0x9b87c2,0,0);
        for(int j=0;j<4;j++) ccRound(s,k-13+7*j,h-(j==1||j==2?9:5),5,6,2,0x9b87c2,0,0);
    }
    char text[48];
    if(landed) snprintf(text,sizeof text,"+%d 条",landed);
    else snprintf(text,sizeof text,"%s",f>=end?"0 条":"···");
    label(ctx,text,251,285,102,landed?21:17,amount?gold:mint);
}

// A bounded, deterministic 3-second burst. Rendering the last frame skips all motion.
static inline void ccWatchResult(CCSkin s,CCWatchCard c,const char* red,const char* blue,void* ctx,CCWatchLabel label) {
    const int f=c.resultFrame, blueWon=c.winner==2, lost=c.stake && c.side!=blueWon;
    const int net=c.payout-c.stake;
    const uint32_t tint=lost?0xff255a:0xffb329, bright=lost?0xff9aa8:0xffed96, ink=lost?0x360924:0x281434;
    const double burst=ccEase(f/14.), fade=ccEase(f/66.);
    char buf[96];
    for(int j=0;j<2;j++) {
        int dir=j?1:-1;
        for(int k=0;k<13;k++) {
            int dy=(k-6)*9, reach=138+(k*37%38);
            int x=192+dir*(int)(55+burst*(reach-55)), y=106+(int)(dy*burst);
            int base=192+dir*(int)(40+fade*75);
            uint32_t col=ccWatchMix(tint,0x341548,fade*.65);
            ccTriangle(s,base,106+dy/2,x,y,x-dir*(k%3+2),y+3,k%4?col:bright,0,0);
        }
        for(int k=0;k<15;k++) {
            int step=f-((k*17+j*7)%48);
            if(step<0 || step>=40) continue;
            int x=192+dir*(int)((97+(k*23+j*17)%66)*ccEase(step/12.));
            int y=lost?104+(int)((k%2?1:-1)*(step*(1.2+k%4*.55))):53+step*step/10;
            if(y<55 || y>158) continue;
            if(!lost && k%3==0) ccWatchFish(s,x,y,k%2+1,0xffcc38);
            else if(lost && step<12) ccWatchFish(s,x,y,1,bright);
            else {
                int size=lost?1+(40-step)/3:4;
                ccTriangle(s,x-dir*size,y-3,x+dir*size,y+4,x,y+size,k%2?bright:tint,0,0);
            }
        }
    }
    int offset=lost && f<12?(f%2?-1:1)*(12-f)/2:0;
    int w=(int)(64+42*burst), cx=192+offset;
    const int plate[]={cx-w+12,66,cx+w-12,66,cx+w,80,cx+w-9,136,cx+w-24,150,
                       cx-w+24,150,cx-w+9,136,cx-w,80};
    s.poly(s.ink.context,plate,8,ink,ccWatchMix(tint,0x5c1c5a,.64),7);
    s.poly(s.ink.context,plate,8,ink,bright,2);
    if(lost) {
        for(int d=-1;d<=1;d+=2) {
            int x=cx+d*w;
            const int crack[]={x-2*d,88,x-22*d,100,x-16*d,104,x-31*d,123,x-11*d,105,x-16*d,101};
            s.poly(s.ink.context,crack,6,tint,0,0);
        }
    } else {
        ccGoldCrown(s,cx,62,1);
        for(int j=0;j<6;j++) {
            int t=f-8-j*11;
            if(t<0 || t>16) continue;
            int r=t<=8?t:16-t, u=cx+(j%2?1:-1)*(w-13), v=84+21*(j%3);
            if(r<2) continue;
            const int star[]={u,v-r-3,u+2,v-2,u+r,v,u+2,v+2,u,v+r+3,u-2,v+2,u-r,v,u-2,v-2};
            s.poly(s.ink.context,star,8,CCWhite,0,0);
        }
    }
    label(ctx,c.stake?(lost?"未押中":"押中了！"):"比赛结束",cx-78,91,156,17,bright);
    if(c.stake) snprintf(buf,sizeof buf,"%+d 条",(int)round(net*ccEase(f/46.)));
    else snprintf(buf,sizeof buf,"%s方获胜",blueWon?"蓝":"红");
    label(ctx,buf,cx-85,123,170,25+(int)(7*burst),lost?0xff748a:0xffe481);

    for(int i=0;i<2;i++) {
        int x=i?CCWatchRight:CCWatchLeft, won=i==blueWon;
        uint32_t neon=i?0x11ddff:0xff2466;
        ccWatchTube(s,x,176,CCWatchPanel,70,13,won?neon:0x463c60,won?(i?0x082650:0x440b30):0x16132c,7,won?.95:.23);
        label(ctx,i?blue:red,x+8,196,148,17,won?CCWhite:0xafa8c9);
        snprintf(buf,sizeof buf,"%s方 · %s",i?"蓝":"红",won?"获胜":"落败");
        if(won) ccRound(s,x+18,211,128,24,8,0xffde75,0,0);
        label(ctx,buf,x+10,223,144,14,won?0x251337:0x938aae);
    }
    int gift=c.watchDraw && !c.participant && c.watchFish>=0 && c.watchFish<=2;
    int drawing=gift && f<(c.watchFish==2?65:56);
    if(gift && f>=12) ccWatchGift(s,c,ctx,label);
    else ccWatchSupport(s,c,ctx,label);
    ccRound(s,17,324,350,82,12,0x181431,0x59467f,1);
    if(!c.stake) {
        label(ctx,blueWon?blue:red,28,350,328,21,bright);
        if(drawing) snprintf(buf,sizeof buf,"本场胜者 · 免费围观");
        else if(gift) snprintf(buf,sizeof buf,"本场胜者 · 免费围观   |   余额 %d 条",c.fish);
        else snprintf(buf,sizeof buf,"%s",c.participant?"本场胜者 · 参赛席":"本场胜者 · 免费围观");
        label(ctx,buf,26,383,332,14,0xcac1e8);
        return;
    }
    const char* titles[]={c.side?"押蓝方":"押红方","实际返还",gift?"押注净收益":"净收益","余额"};
    const int values[]={c.stake,c.payout,net,c.fish};
    for(int i=0;i<4;i++) {
        int x=20+i*86;
        if(i) ccBox(s.ink,x,344,1,42,0x483760);
        label(ctx,titles[i],x,347,86,13,i?0xcac1e8:c.side?0x5beaff:0xff789d);
        snprintf(buf,sizeof buf,i==2?"%+d 条":"%d 条",values[i]);
        if(drawing && i==3) snprintf(buf,sizeof buf,"···");
        label(ctx,buf,x,378,86,values[i]>9999?13:18,i==2?bright:CCWhite);
    }
}

static inline void ccDrawWatch(CCSkin s,CCWatchCard c,int hover,const char* red,const char* blue,
                               CCWatchBackground stadium,CCGloveArt glove,void* ctx,CCWatchLabel label) {
    if(c.odds<=0 || c.odds>=10000) return;
    const int open=ccWatchOpen(c), joined=c.watching || c.stake || c.participant;
    const double pulse=.5+.5*cos(c.frame*6.28318530718/32);
    const uint32_t gold=0xffe279, soft=0xc5bee5;
    char buf[96];
    s.theme=1; // Smooth neon tubes in all desktop themes.
    ccWatchTube(s,6,6,372,CCWatchHeight-12,21,0x7230f9,0x0b0820,5,.52);
    stadium(s.ink.context,9,44,366,159);
    ccBox(s.ink,9,43,366,1,0x9665ff);
    // Each bank of fans has a different set of lights; the mat stays clear.
    const int lights[][2]={{36,101},{128,112},{51,126},{341,109},{246,114},{355,92}};
    for(int k=0;k<6;k++) {
        int phase=(c.frame+k*11)%32;
        if(phase>=8) continue;
        int x=lights[k][0], y=lights[k][1], r=phase<4?phase+1:9-phase;
        ccRound(s,x-r,y-1,2*r,2,1,k<3?0xffb7dd:0x9efaff,0,0);
        ccRound(s,x-1,y-r,2,2*r,1,CCWhite,0,0);
    }
    if(!c.winner) for(int i=0;i<2;++i) {
        const int chosen=c.stake>0 && c.side==i;
        const int size=chosen?84:c.stake?48:open && hover==i?76:68;
        const int gx=i?293:91;
        const double y=chosen?98-4*pulse:97+(i?1:-1)*(4*pulse-2);
        glove(s.ink.context,i,gx,y,size,size*.67,i?.25:-.25);
    }
    for(int j=0;j<3;j++) ccWatchSlash(s,19+j*6,19,4,17,5,j==0?0xff286f:j==1?0xa65aff:0x29dbff);
    label(ctx,"小猫擂台",42,27,80,18,CCWhite);
    if(c.multiple) {
        ccRound(s,127,15,52,25,8,hover==CCWatchNext?0x6436a9:0x281848,0x8e68d4,1);
        label(ctx,"换场",127,27,52,13,0xe3d7ff);
    }
    const int urgent=c.seconds>0 && c.seconds<=3;
    uint32_t clockColor=urgent?0xff627f:c.seconds?gold:0x61ffdc;
    if(c.winner) snprintf(buf,sizeof buf,"本场已结算");
    else if(c.seconds>0) snprintf(buf,sizeof buf,"%d 秒后封盘",c.seconds);
    else snprintf(buf,sizeof buf,"直播中 · 已封盘");
    ccRound(s,205,15,126,25,12,urgent?0x450e2d:0x221b37,0,0);
    ccRound(s,215,24,7,7,3,clockColor,0,0);
    label(ctx,buf,224,27,103,14,clockColor);
    label(ctx,"×",338,26,34,22,hover==CCWatchClose?CCWhite:0xaca1cd);

    if(c.winner) {
        ccWatchResult(s,c,red,blue,ctx,label);
        if(c.reward>0) {
            snprintf(buf,sizeof buf,"爪币 +%d",c.reward);
            ccRound(s,144,144,96,23,10,0x391c40,0xffd270,1);
            label(ctx,buf,144,155,96,14,gold);
        }
        return;
    }
    for(int i=0;i<2;i++) {
        const int x=i?CCWatchRight:CCWatchLeft, odds=i?10000-c.odds:c.odds;
        const int chosen=c.stake>0 && c.side==i, dim=c.stake>0 && !chosen, hot=open && hover==i;
        const uint32_t neon=i?0x00caff:0xff155c, tint=i?0x79edff:0xff91af;
        const uint32_t bg=i?0x071d40:0x340d2b;
        const int y=CCWatchPanelY, h=CCWatchBetY+39-y;
        if(dim) ccRound(s,x,y,CCWatchPanel,h,13,0x131329,0x383650,1);
        else {
            double power=chosen?.72+.28*pulse:hot?.94:.60;
            ccWatchTube(s,x,y,CCWatchPanel,h,13,neon,
                ccWatchMix(bg,neon,chosen?.16+.1*pulse:hot?.14:0),chosen?10:7,power);
            int sweep=(int)(94*(1-pulse));
            int shine=x+13+(chosen?sweep:i?83:8);
            ccRound(s,shine,y-1,38,2,1,CCWhite,0,0);
            if(chosen) {
                ccRound(s,x+5,y+5,CCWatchPanel-10,h-10,9,ccWatchMix(bg,neon,.15+.08*pulse),tint,1);
                ccRound(s,x+114-sweep,y+h-1,36,2,1,CCWhite,0,0);
                const int u=shine+19;
                const int glint[]={u,y-8,u+2,y-2,u+11,y,u+2,y+2,u,y+8,u-2,y+2,u-11,y,u-2,y-2};
                s.poly(s.ink.context,glint,8,CCWhite,0,0);
            }
        }
        label(ctx,i?blue:red,x+8,y+16,77,16,dim?0xa19bb8:CCWhite);
        snprintf(buf,sizeof buf,"预估%.2f%%",odds/100.);
        label(ctx,buf,x+85,y+16,73,11,dim?0x8f8ba5:chosen?CCWhite:tint);
        if(open || chosen) {
            uint32_t button=chosen?gold:i?0x39e5ff:0xff417a;
            ccRound(s,x+7,CCWatchBetY,150,32,7,hot?CCWhite:button,0,0);
            ccRound(s,x+15,CCWatchBetY,134,1,0,ccWatchMix(button,CCWhite,.75),0,0);
            if(chosen) {
                const int t=CCWatchBetY+16;
                const int tick[]={x+18,t,x+21,t-3,x+25,t+1,x+32,t-7,x+35,t-4,x+25,t+7};
                s.poly(s.ink.context,tick,6,0x261232,0,0);
                snprintf(buf,sizeof buf,"已押%s方 %d 条",i?"蓝":"红",c.stake);
            } else {
                const int payout=10000*c.amount/odds;
                // Keep the full payout visible even at the 1% limit (×100, 500 fish).
                if(10000%odds==0) snprintf(buf,sizeof buf,"押%s方 ×%d · 返%d条",i?"蓝":"红",10000/odds,payout);
                else snprintf(buf,sizeof buf,odds<=1000?"押%s方 ×%.2f·返%d条":"押%s方 ×%.2f · 返%d条",
                              i?"蓝":"红",10000./odds,payout);
            }
            label(ctx,buf,x+(chosen?31:7),CCWatchBetY+16,chosen?121:150,chosen?14:odds<=1000?12:13,0x100822);
        } else {
            snprintf(buf,sizeof buf,"%s方   ×%.2f",i?"蓝":"红",10000./odds);
            label(ctx,buf,x+7,CCWatchBetY+16,150,14,dim?0x88829e:tint);
        }
    }
    ccWatchVS(s);
    if (c.paw && !c.participant) {
        if(c.paw==1) snprintf(buf,sizeof buf,"本场仅结算鱼干");
        else if(c.stake) snprintf(buf,sizeof buf,"爪币  猜中 +%d  ·  未中 +2",ccPawWin(c.side?10000-c.odds:c.odds));
        else snprintf(buf,sizeof buf,"爪币  红中 +%d  ·  蓝中 +%d  ·  未中 +2",ccPawWin(c.odds),ccPawWin(10000-c.odds));
        ccRound(s,18,140,300,26,10,0x1e163b,0x59467f,1);
        label(ctx,buf,20,153,296,13,gold);
        ccRound(s,323,140,43,26,10,0x392145,0xffd270,1);
        label(ctx,"鱼+",324,153,41,14,gold);
    }
    ccWatchSupport(s,c,ctx,label);
    const int cy=CCWatchChipY+17, jy=CCWatchJoinY+18;
    if(open) {
        ccRound(s,22,cy-6,21,13,7,gold,0,0);
        ccTriangle(s,21,cy+1,15,cy-6,15,cy+8,gold,0,0);
        ccRound(s,35,cy-2,3,3,1,0x341b37,0,0);
        snprintf(buf,sizeof buf,"余额 %d 条",c.fish);
        label(ctx,buf,44,cy,98,14,gold);
        for(int i=0;i<5;i++) {
            int x=CCWatchChipX+i*CCWatchChipStep, active=c.amount==i+1, hot=hover==CCWatchAmount+i;
            if(active) ccWatchTube(s,x,CCWatchChipY,40,35,10,0xffbd23,gold,5,.52);
            else ccRound(s,x,CCWatchChipY,40,35,10,hot?0x452779:0x1b1635,i>=c.fish?0x25213d:hot?0xddadff:0x534673,1);
            snprintf(buf,sizeof buf,"%d",i+1);
            label(ctx,buf,x,cy,40,17,active?0x251337:i<c.fish?CCWhite:0x655f7e);
        }
    } else {
        if(c.stake) {
            int odds=c.side?10000-c.odds:c.odds;
            int gross=10000*c.stake/odds;
            if(gross==c.stake) snprintf(buf,sizeof buf,"若押中，返还本金 %d 条",gross);
            else snprintf(buf,sizeof buf,"若押中，返还 %d 条   ·   净赚 +%d 条",gross,gross-c.stake);
        } else snprintf(buf,sizeof buf,"%s",c.participant?"参赛双方不能押注":c.pending?"正在提交押注…":c.seconds<=0?"押注已结束，仍可加入围观":"鱼干不足，仍可免费围观");
        label(ctx,buf,16,cy,352,14,c.stake?gold:soft);
    }
    if(joined) ccRound(s,17,CCWatchJoinY,350,36,10,0x19142f,0x494064,1);
    else ccWatchTube(s,17,CCWatchJoinY,350,36,10,0x9a4cff,hover==CCWatchJoin?0x7841ea:0x48209a,6,.85);
    for(int i=0;i<3;i++) {
        uint32_t color=joined?0x564976:ccWatchMix(0x6732ce,0xe8c7ff,i*.5);
        ccWatchSlash(s,32+i*9,jy-7,5,14,5,color);
        ccWatchSlash(s,347-i*9,jy-7,5,14,5,color);
    }
    if(c.watchDraw && !c.participant) {
        ccWatchFish(s,80,jy+(joined?(int)(4*pulse-2):0),1,gold);
        const char* action=joined?(c.seconds>0?"已入场 · 开赛自动播放":"围观中 · 赛后开奖"):
                                  (c.seconds>0?"免费围观":"加入围观");
        snprintf(buf,sizeof buf,"%s   |   鱼干 0～2 条",action);
        label(ctx,buf,89,jy,242,14,joined?gold:CCWhite);
        return;
    }
    if(!joined) ccTriangle(s,142,jy-7,142,jy+7,153,jy,CCWhite,0,0);
    label(ctx,c.participant?"参赛席":joined?(c.seconds>0?"已围观 · 开赛自动播放":"已加入围观"):
              (c.seconds>0?"免费围观":"加入围观"),joined?84:96,jy,216,16,joined?soft:CCWhite);
}
