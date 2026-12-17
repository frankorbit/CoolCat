#pragma once
#include "GloveCue.h"

// Logical coordinates, y down. The landing point is also the red glove's
// anchor in the interactive card. Only the card receives mouse events.
enum { CCGloveWidth=800, CCGloveHeight=416, CCInviteWidth=500, CCInviteHeight=170,
       CCInviteRedX=98, CCInviteRedY=85, CCNeonPink=0xff007b, CCIce=0x00edff,
       CCVolt=0xf3ff00, CCInkBlack=0x0c0617 };
typedef void (*CCGloveArt)(void *ctx,int blue,double x,double y,double width,double height,double angle);
typedef struct {
    double left, top, x, y, t, opacity;
    CCGloveKind kind;
} CCGloveFrame;

// Both hosts read the same transparent two-cell atlas, in top-left pixels.
enum { CCAtlasRed=62, CCAtlasBlue=1068, CCAtlasY=54, CCAtlasW=968, CCAtlasH=650 };
static inline double ccFlightScale(double w,double h,double requested) {
    return fmin(requested,fmin(w/CCGloveWidth,h/CCGloveHeight));
}
static inline CCGloveFrame ccGloveFrame(CCGloveKind kind,double t,double w,double h,
                                        double homeX,double homeY) {
    double x=w*.5,y=h*.5,alpha=1;
    if(kind==CCGloveSend) {
        double wind=ccRamp(t,0,.26),launch=ccRamp(t,.26,.74);
        double start=fmax(120,fmin(w-215,homeX)),lift=fmax(125,fmin(h-85,homeY));
        x=start-35*sin(wind*1.571)+(w+365-start)*launch*launch;
        y=lift+(h*.28-lift)*launch-54*sin(3.14159*launch);
        alpha=ccEase(t/.14)*ccEase((1-t)/.14);
    } else if(kind==CCGloveReceive) {
        const double u=ccRamp(t,0,.78), settle=ccRamp(t,.54,.46);
        const double end=w*.5-CCInviteWidth*.5+CCInviteRedX;
        x=-132+(end+132)*ccEase(u)+23*sin(6.283*settle)*(1-settle);
        y=h*.5+86*(1-ccEase(u))-28*sin(u*3.14159);
    } else {
        alpha=ccEase(t/.13)*ccEase((1-t)/.2);
    }
    double l=fmax(0,fmin(w-CCGloveWidth,x-CCGloveWidth*.5));
    double u=fmax(0,fmin(h-CCGloveHeight,y-CCGloveHeight*.5));
    CCGloveFrame frame={l,u,x-l,y-u,t,alpha,kind};
    return frame;
}

#define CC_INK(fill,...) do { const int xy_[]={__VA_ARGS__}; \
    ccShape(s,a,xy_,(int)(sizeof(xy_)/sizeof(int)/2),fill,0,0); } while(0)

// Tapered brush strokes and split nibs flicker behind the wrist.
static inline void ccJet(CCSkin s,double x,double y,double angle,int blue,double length,double t) {
    if(length<.025) return;
    int d=blue?-1:1;
    CCActor a=ccActor(x,y,1,angle,d);
    uint32_t hot=blue?CCIce:CCNeonPink, dark=blue?0x2033e8:0xce0038;
    for(int i=-3;i<=3;i++) {
        double wave=sin(32*t+i*9);
        int b=i*10, k=(int)((i==0?200:138+42*wave)*length);
        int m=b+(int)(wave*8), r=(int)(length*(i==0?22:10));
        CC_INK(i%2?dark:hot, 6,b-r,-k/2,m-r,-k/2+8,m-3,-k,m+b/3,-k/3,m+5,4,b+r);
        CC_INK(CCInkBlack,-k/5,b,-k/2,m+4,-k/3,m+1);
        if(i%2) CC_INK(0xfff4cd,2,b-2,-k*2/3,m,1,b+2);
        int z=(int)(length*(50+125*fmod(t*3+.43*(i+4),1)));
        int h=(i<0?-1:1)*(43+4*i);
        CC_INK(hot,-z,h,-z-35,h+5,-z-3,h+3);
    }
}

// Inked octagon, loose brush ring and the two branches of the impact bolt.
static inline void ccShock(CCSkin s,double x,double y,double u) {
    const double out=1-ccRamp(u,.52,.48);
    double size=.78+.22*ccEase(u/.54);
    CCActor a=ccActor(x,y,size,-.035,1);
    for(int i=0;i<8;i++) {
        double angle=(i+.5)*.785398;
        double next=angle+.785398*out;
        int x1=(int)(258*cos(angle)),y1=(int)(151*sin(angle));
        int x2=(int)(258*cos(next)),y2=(int)(151*sin(next));
        const int p[]={x1,y1,x2,y2,x2*95/100,y2*95/100,x1*95/100,y1*95/100};
        ccShape(s,a,p,4,i%2?0x9908bc:0xff00ad,0x571081,2);
    }
    for(int i=0;i<38;i++) {
        double angle=i*.16535+u*.63;
        int r=(int)((100+37*ccEase(u))*(i%3?1:.95));
        a=ccActor(x,y,1,angle,1);
        int thick=(int)((i%3+3)*out);
        if(thick) CC_INK(0xfff3db,r,0,r+thick,0,r-2,32,r,19,r-5,23);
        int dist=(int)((45+u*155)*(1+.19*sin(i*13.5)));
        if(dist<158 || fabs(sin(angle))<.54) {
            int n=(int)((10+i%6*5)*out);
            CC_INK(i%2?CCVolt:CCWhite,dist,1,dist-n,-4,dist-n*2,1,dist-n,0);
        }
    }
}
static inline void ccImpactBolt(CCSkin s,double x,double y,double amount) {
    if(amount<.03) return;
    for(int d=-1;d<=1;d+=2) {
        CCActor a=ccActor(x,y,amount,d<0?3.14159:0,1);
        CC_INK(CCInkBlack,0,5,-58,-104,-30,-85,-104,-174,-40,-144,-46,-167,11,-81,-5,-92,10,-18);
        CC_INK(CCVolt,0,0,-51,-95,-23,-76,-92,-170,-35,-132,-40,-155,7,-78,-15,-96,12,-25);
        CC_INK(CCWhite,0,0,-28,-69,-12,-58,-70,-148,-7,-71,-18,-75,8,-26);
        CC_INK(CCVolt,-40,-55,-88,-103,-68,-73);
        CC_INK(CCWhite,4,-35,21,-122,21,-78,48,-129,18,-59,17,-81);
    }
    ccSpark(s,x,y,amount*40,.57,CCWhite);
    ccSpark(s,x,y,amount*28,-.31,CCWhite);
}

static inline void ccDrawGloves(CCSkin s,CCGloveFrame f,CCGloveArt draw) {
    double x=f.x,y=f.y,t=f.t;
    if(f.kind!=CCGloveBump) {
        int send=f.kind==CCGloveSend;
        double speed=send?ccRamp(t,.24,.33):1-ccRamp(t,.18,.73);
        double width=send?174*ccPop(t/.32):172+20*sin(3.14159*ccRamp(t,.27,.67));
        double tilt=send?.09-.42*ccEase(t/.53):-.26+.14*ccEase(t/.95);
        ccJet(s,x-width*.40*cos(tilt),y-width*.40*sin(tilt)+7,tilt,0,speed,t);
        draw(s.ink.context,0,x,y,width,width*.671,tilt);
        return;
    }
    // Pull back, accelerate, compress at contact, hold for three frames, then scatter.
    double wind=ccRamp(t,.13,.17),hit=ccRamp(t,.30,.17),spring=ccRamp(t,.59,.41);
    double force=hit*hit,burst=ccRamp(t,.47,.48);
    double gap=145+37*wind-185*force+153*ccEase(spring);
    double tilt=-.12-.22*force+.13*spring;
    double squeeze=sin(3.14159*ccRamp(t,.47,.16));
    double width=172+55*force-24*squeeze-97*spring;
    double height=(172+55*force+15*squeeze-97*spring)*.671;
    double shake=sin(39*burst)*5*(1-burst)*(1-burst);
    x+=shake; y-=shake*.66;
    if(burst>0 && burst<1) ccShock(s,x,y,burst);
    for(int blue=0;blue<=1;blue++) {
        int dir=blue?1:-1;
        double distance=gap+width*.5+(blue?53:17)*(1-ccEase(t/.22));
        double cx=x+dir*distance*cos(tilt),cy=y+dir*distance*sin(tilt);
        double wrist=distance+width*.40;
        double tail=fmin(.27+.73*hit,(CCGloveWidth*.5-wrist-45)/200);
        ccJet(s,x+dir*wrist*cos(tilt),y+dir*wrist*sin(tilt)+7,
              tilt,blue,tail*(1-ccRamp(t,.47,.22)),t);
        draw(s.ink.context,blue,cx,cy,width,height,tilt);
    }
    if(t>=.47) ccImpactBolt(s,x,y,1-ccRamp(t,.59,.24));
}

// Same button geometry for the native hosts and their hit testing.
// Row zero is accept, row one decline, matching RankedArena actions.
static inline int ccInviteHit(double x,double y) {
    if(y<92 || y>=136) return -1;
    x+=(y-114)*.18;
    if(x>=327 && x<448 && x<438+(y-92)*.90) return 0;
    if(x>=198 && x<314) return 1;
    return -1;
}
static inline void ccDrawInvite(CCSkin s,int hover,CCGloveArt draw) {
    CCActor a=ccActor(0,0,1,0,1);
    CC_INK(0x230446,100,60,239,14,201,32,486,12,466,48,499,33,458,145,291,154,194,165,214,146,65,155);
    CC_INK(CCNeonPink,14,144,141,87,55,87,212,14,198,33,312,14,283,26,483,6,423,37,437,145,283,163,315,145,111,166,139,143);
    CC_INK(CCWhite,128,47,241,9,219,27,469,15,457,34,492,18,449,141,282,147,183,160,210,143,96,151);
    CC_INK(CCInkBlack,121,58,221,23,208,31,460,21,448,43,483,26,445,137,206,141,123,148);
    CC_INK(0x310959,143,80,262,38,234,61,355,40,181,118,214,82);
    for(int i=0;i<10;i++) for(int j=0;j<5;j++) {
        int r=3-i/4;
        ccBox(s.ink,158+i*8,108+j*7-i*3,r,r,0x821072);
    }
    CC_INK(0xff137c,379,29,490,2,451,22,489,12,433,40,456,23);
    CC_INK(CCWhite,94,167,174,127,158,143,230,128,158,159,172,145);
    CC_INK(CCWhite,202,92,318,92,309,136,194,136);
    CC_INK(hover==1?0x842252:0x201330,204,94,315,94,307,134,197,134);
    CC_INK(hover==0?CCWhite:CCVolt,331,92,444,92,454,106,441,136,323,136);
    if(hover==0) {
        CC_INK(CCVolt,444,85,452,68,457,70,449,86);
        CC_INK(CCVolt,453,90,469,76,472,81,457,92);
    }
    ccJet(s,78,96,-.22,0,.20,.6);
    draw(s.ink.context,0,CCInviteRedX,CCInviteRedY,172,115.4,-.12);
}
#undef CC_INK
