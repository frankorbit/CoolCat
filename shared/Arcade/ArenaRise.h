#pragma once
#include <stdint.h>
#include <math.h>
#include <string.h>

// Both clients composite in a 1280 x 720, y-down coordinate system.
// Frames are independently seekable (spectators may join in mid-intro).
enum { riseWidth=768, riseHeight=432, riseFrames=276, riseFront=162,
       riseLive=riseFrames*2-riseFront, riseLoop=96, riseHUD=riseLive+riseLoop,
       riseCount=riseHUD+1, riseTable=4+4*(riseCount+1) };

static inline uint32_t riseOffset(const uint8_t *data, int i) {
    const uint8_t *p=data+4+4*i;
    return p[0] | (uint32_t)p[1]<<8 | (uint32_t)p[2]<<16 | (uint32_t)p[3]<<24;
}
static inline int riseValid(const uint8_t *data, size_t size) {
    if(size<riseTable || memcmp(data,"CCR2",4) || riseOffset(data,0)!=riseTable ||
       riseOffset(data,riseCount)!=size) return 0;
    for(int i=0;i<riseCount;i++){
        uint32_t a=riseOffset(data,i), b=riseOffset(data,i+1);
        if(b>size || b<=a || b-a<12 || memcmp(data+a,"RIFF",4) || memcmp(data+a+8,"WEBP",4)) return 0;
    }
    return 1;
}
static inline double riseUnit(double x) { return fmax(0,fmin(1,x)); }
static inline double riseEase(double x) { double u=riseUnit(x); return u*u*(3-2*u); }
// Titles live in the unmirrored 600 x 420 ring, independent of camera zoom.
enum { riseTitleCount=10, riseTitleWidth=800, riseTitleHeight=220 };
typedef struct { int index; double x,y,width,height,alpha; } RiseTitle;
static inline RiseTitle riseTitle(const char *name,double age,double remaining,int live,int left) {
    static const char *const names[riseTitleCount]={
        "凌波微步","影分身","如来神掌","金刚不坏","大威天龙",
        "灵巧闪避","幻影连爪","月牙突袭","极限反击","星夜狂舞"
    };
    int index=-1;
    for(int i=0;i<riseTitleCount;i++) if(!strcmp(name,names[i])) { index=i; break; }
    double enter=riseEase(age/.095), settle=riseEase((age-.095)/.13);
    // Airborne attacks cross the centre. Leave room for the real cat and its doubles.
    int sideTitle=index<0 || index>=6;
    double anchor=index==1?464:index==4?166:sideTitle?131:300;
    double width=(index==4?218:sideTitle?188:202)*(.78+.26*enter-.04*settle);
    double x=left?anchor:600-anchor;
    RiseTitle result={index,x,live?175.:113.,width,width*riseTitleHeight/riseTitleWidth,
                      riseEase(age/.055)*riseEase(remaining/.095)};
    return result;
}
// Reserve the gap below both fighters while the tiger crosses the top rail.
static inline RiseTitle riseTigerFinaleTitle(RiseTitle title) {
    title.x=300;
    title.y=334;
    title.width*=.83;
    title.height*=.83;
    return title;
}
static inline double riseKick(double x) { return x<0 ? 0 : exp(-9*x); }

typedef struct { double x,y,zoom,opacity; int frame; } RiseCamera;
static inline RiseCamera riseCamera(double t) {
    double k=riseKick(t-1.27)+riseKick(t-2.62)+riseKick(t-3.46)+riseKick(t-5.32)
             +riseKick(t-6.32)+riseKick(t-7.12)+riseKick(t-9)+.66*riseKick(t-10.4);
    double z=1.035-.035*riseEase(t/3.55)+.034*riseEase((t-4)/2.7)+.023*riseKick(t-7.12)
             +.055*riseKick(t-9)+.028*riseKick(t-10.4);
    RiseCamera c={640+k*6*sin(135*t),360+k*9*sin(105*t),z,
                  riseEase(t/.22),(int)fmin(275,fmax(0,t*24))};
    return c;
}
typedef struct { double age,x,y,scale,air,tap,land,tagX; } RiseActor;
static inline RiseActor riseActor(double t, int side) {
    double age=t-(side<0?5.32:6.32);
    // Rise from the apron, not from the invisible left/right window boundaries.
    double move=1-riseEase((age+.76)/.80);
    double climb=1-riseEase((age+.76)/.53);
    double air=riseUnit((age+.68)/.68);
    double jab=riseEase((t-10.09)/.33)*(1-riseEase((t-10.45)/.49));
    double tap=riseUnit((t-10.04)/.86);
    if(age<1) tap=riseUnit((age-.24)/.72);
    RiseActor p={age,640+side*(316+62*move-154*jab+3*sin(5*age)),
                 486+536*climb-114*sin(3.141592653589793*air)-14*sin(3.141592653589793*jab),2.20,air,tap,riseUnit(age/.26),
                 640.+side*429};
    // Settle into the scripted stance before the first combat frame.
    p.x-=side*99*riseEase((t-10.91)/.59);
    return p;
}
static inline double riseScale(double t,int siamese) {
    double scale=siamese?2.73:2.20;
    return scale+(1280./(600*1.034)-scale)*riseEase((t-10.91)/.59);
}

// Map the tiger's combat pose into the opening shot on both platforms.
// Compensate for the cinematic zoom and keep the vault below the scoreboard.
typedef struct { double scale,x,lift; } RiseTigerDodge;
static inline RiseTigerDodge riseTigerDodge(double t,double u,int facing) {
    double focus=riseEase((u+1)/.62)*(1-riseEase((u-.32)/.68));
    double jump=riseEase((u+.81)/.79)*(1-riseEase((u-.04)/.84));
    double scale=riseScale(t,1)/(1+.88*focus);
    RiseActor actor=riseActor(t,-facing);
    // During the wind-up the tail extends 300 model units behind the hip.
    double lead=riseEase((u+1)/.35)*(1-riseEase((u+.22)/.35));
    RiseTigerDodge pose={scale,actor.x+facing*(105*scale-144*focus+136*lead),85*jump*scale};
    return pose;
}

// Combat continues on the opening mat. These are independent of playback
// duration, so a late spectator and a replay show the exact same light cues.
enum { riseFloor=312 };
static inline int riseStageFrame(double t, double exitAge) {
    if (exitAge>0) return (int)(83*(1-riseEase(exitAge/.8)));
    return riseLive+(int)fmod(fmax(0,t)*24,riseLoop);
}
static inline double riseExitY(double age) {
    double t=riseStageFrame(0,age)/24.;
    return age<=0 ? 0 : 62*(1-riseEase((t-1.18)/1.46));
}
// A 32-second music bed, with independent knockout and award markers.
static inline double riseSoundPosition(double elapsed,double script,double fightEnd,double verdict) {
    if (script>=verdict) return 45.1+script-verdict;
    if (script>=fightEnd) return 43.5+script-fightEnd;
    return elapsed<43.5 ? elapsed : 11.5+fmod(elapsed-11.5,32.);
}

// Wide action clips were authored for a taller 600x420 canvas. Pull back
// around the mat (never the UI) to keep airborne cats inside the live shot.
static inline double riseActionScale(double u,int finale) {
    double focus=riseEase((u+1)/.48)*(1-riseEase((u-.32)/.68));
    double wind=finale?riseEase((u+1)/.45)*(1-riseEase((u+.25)/.3)):0;
    return 1-(finale?.28:.21)*focus-.10*wind;
}

typedef struct {
    void *ctx;
    void (*polygon)(void *,const double *,int,uint32_t,double);
    void (*label)(void *,int,double,double,double,double,uint32_t,double);
} RiseBrush;
typedef struct {
    double time, hitAge, roundAge, koAge, resultAge, exitAge;
    int heavy, skill, winner, rows, combo;
} RiseBeat;
#define RISE_POLY(c,a,...) do { const double xy[]={__VA_ARGS__};     if((a)>.001) b.polygon(b.ctx,xy,(int)(sizeof(xy)/sizeof(double)/2),c,a); } while(0)
static inline void riseDiamond(RiseBrush b,double x,double y,double r,uint32_t color,double alpha) {
    RISE_POLY(color,alpha,x,y-r,x+r*.34,y,x,y+r,x-r*.34,y);
}
static inline void riseRibbon(RiseBrush b,double x,double y,double w,double h,uint32_t c,double a) {
    double l=x-w/2,r=x+w/2,top=y-h/2,bot=y+h/2;
    RISE_POLY(c,a,l+14,top,r,top,r-14,bot,l,bot);
    RISE_POLY(0x100e29,a,l+16,top+3,r-4,top+3,r-16,bot-3,l+4,bot-3);
    for(int i=0;i<3;i++){
        double u=l-13*i-4;
        RISE_POLY(c,a*(1-.24*i),u,top,u+8,top,u-6,bot,u-14,bot);
        u=r+13*i+4;
        RISE_POLY(c,a*(1-.24*i),u,top,u+14,top,u,bot,u-14,bot);
    }
}
// Beams pulse on the real hits, not on a prerecorded combat sequence.
static inline void riseLights(RiseBrush b, RiseBeat f) {
    if(f.exitAge>0)return;
    double hit=riseKick(f.hitAge)*(f.heavy?1:.52);
    double ko=riseKick(f.koAge);
    int win=f.resultAge>=0;
    double power=hit+.85*ko+(f.skill?.34:0)+(win?.43:0);
    // Localised impact light. Never flash the transparent desktop rectangle.
    if(ko>.001) for(int k=0;k<12;k++){
        double w=496-27*k,h=w*.42;
        RISE_POLY(0xfff8dc,.058*ko,640-w,383,640-w*.65,383-h*.77,640,383-h,
            640+w*.65,383-h*.77,640+w,383,640+w*.65,383+h*.77,640,383+h,640-w*.65,383+h*.77);
    }
    for(int s=-1;s<=1;s+=2){
        uint32_t color=win?0xffd354:(s<0?0xff4563:0x46e7ff);
        double x=640+s*395, aim=640+s*(win?f.winner*s*235:260+75*sin(f.time*5.2));
        RISE_POLY(color,.21*power,x-18,163,x+18,163,aim+169,488,aim-169,488);
        RISE_POLY(0xfff5cf,.17*power,x-8,163,x+8,163,aim+49,488,aim-49,488);
        double burst=f.resultAge>=0?f.resultAge:f.koAge;
        if(burst>=0){
            // Floor fountains stay outside the landing zones. Each shower
            // swells on its own beat, with a shorter white-hot core.
            double jet=riseEase(burst/.13)*(.52+.48*pow(cos(burst*4.7),2));
            double base=640+523*s;
            for(int j=0;j<10;j++){
                double w=52-j*4.8,h=(205-14*j)*jet;
                RISE_POLY(0xff902b,.068,base-w,490,base-w*.5,490-h,base+w*.5,490-h,base+w,490);
                riseDiamond(b,base,481,w*1.1,0xffda58,.18);
            }
            for(int i=0;i<18;i++){
                double dx=sin(23.57*i)*47, h=(120+91*cos(i*6.81+burst*31))*jet;
                RISE_POLY(i%3?0xffb620:0xfffadc,.83,base-5,490,base+dx,490-h,base+4,490);
            }
            for(int i=0;i<60;i++){
                double u=fmod(burst+i*.041,1.2)/1.2;
                double px=640+s*(515+u*75*sin(i*48.19));
                double y=485-(265+110*sin(i*83.2))*(2*u-u*u)+160*u*u;
                riseDiamond(b,px,y,(7+6*sin(i*33.))* (1-u)+2,i%3?0xffbe32:0xfffbd4,1-u*u);
            }
            if(win) for(int i=0;i<32;i++){
                double u=fmod(burst*.49+i*.097,1.);
                double px=640+s*(88+465*fabs(sin(i*6.81))+32*cos(i+burst*4));
                double y=626*u+45,w=7*cos(i+u*18);
                RISE_POLY(i%2?color:0xfff5bd,.85*riseEase(u*8),px-w,y-6,px+w,y-2,px+w,y+7,px-w,y+2);
            }
        }
    }
}
static inline void risePlate(RiseBrush b,int side,double hp,double trail,double rage) {
    double cx=640+side*389;
    uint32_t c=side<0?0xff4739:0x20ceff;
    for(int i=0;i<27;i++){
        double x=cx-side*(-122+i*10);
        if(i*100>=27*fmax(hp,trail)) break;
        RISE_POLY(i*100<27*hp?c:0xffdd99,1,x,125,x-side*9,125,x-side*5,135,x+side*4,135);
    }
    if(rage>0){
        double x=cx+side*125,end=x-side*2.7*rage;
        RISE_POLY(0xffd85d,1,x,146,end,146,end,151,x,151);
    }
    int id=side<0?0:2;
    b.label(b.ctx,id,cx+side*42,98,166,30,0xffffff,1);
    b.label(b.ctx,id+1,cx-side*83,98,78,21,0xffdc72,1);
}
static inline void riseTitles(RiseBrush b,RiseBeat f) {
    if(f.exitAge>0)return;
    if(f.resultAge>=0) {
        double a=riseEase(f.resultAge/.21),y=91-42*(1-a);
        uint32_t gold=0xffce53;
        double bot=y+52+35*f.rows;
        RISE_POLY(0x0c0a24,.95*a,249,y,1031,y,990,bot,290,bot);
        RISE_POLY(gold,a,290,bot,990,bot,984,bot+4,296,bot+4);
        riseRibbon(b,640,y,646,84,gold,a);
        b.label(b.ctx,6,640,y,576,46,0xffe593,a);
        for(int i=0;i<f.rows;i++) b.label(b.ctx,7+i,640,y+64+i*35,678,26,0xfff8ef,a);
        for(int j=-1;j<=1;j+=2)riseDiamond(b,640+j*391,y,25+7*sin(f.time*8),gold,a);
        return;
    }
    if(!f.skill && f.roundAge>=0 && f.roundAge<.65) {
        double a=riseEase(f.roundAge/.14)*(1-riseEase((f.roundAge-.41)/.24));
        double y=171-29*(1-a);
        riseRibbon(b,640,y,302,68,0xffcb49,a);
        b.label(b.ctx,5,640,y,258,39,0xfff4d6,a);
    }else if(!f.skill && f.combo>=3 && f.hitAge>=0 && f.hitAge<.55 && f.koAge<0){
        double a=1-riseEase((f.hitAge-.32)/.23);
        riseRibbon(b,640,161,218,49,0xff9235,a);
        b.label(b.ctx,10,640,161,193,29,0xffdf62,a);
    }
}
#undef RISE_POLY
