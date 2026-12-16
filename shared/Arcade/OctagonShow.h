#pragma once
// Shared 500 x 156 broadcast stage. Coordinates are in points, time in seconds.
// The hosts typeset names separately so Chinese glyphs use native fallback fonts.
enum { CCShowSeconds=6, CCOutline=0x100c2b, CCSaffron=0xffd246 };
typedef struct { int versus, left, right, result, caption, score, belt, rise; } CCShowLabels;
static inline double ccBannerAlpha(double t) {
    return ccEase(t/0.12)*ccEase((CCShowSeconds-t)/0.22);
}
static inline double ccRamp(double t,double start,double duration) {
    double x=(t-start)/duration;
    return x<0?0:x>1?1:x;
}
static inline double ccPop(double x) {
    double u=1-ccRamp(x,0,1);
    return 1+u*u*(1.75-2.75*u);
}
// A local transform per moving part lets the guard, punch and recoil share a rig.
typedef struct { double x,y,c,s; int facing; } CCActor;
static inline CCActor ccActor(double x,double y,double size,double angle,int facing) {
    CCActor a={x,y,size*cos(angle),size*sin(angle),facing};
    return a;
}
static inline void ccShape(CCSkin skin,CCActor a,const int *p,int n,uint32_t fill,uint32_t edge,int width) {
    int xy[64];
    if(n>32)return;
    for(int i=0;i<n;i++){
        double x=p[2*i]*a.facing, y=p[2*i+1];
        xy[2*i]=(int)lround(a.x+x*a.c-y*a.s);
        xy[2*i+1]=(int)lround(a.y+x*a.s+y*a.c);
    }
    skin.poly(skin.ink.context,xy,n,fill,edge,width);
}
#define CC_SHAPE(fill,edge,width,...) do {const int xy_[]={__VA_ARGS__}; \
    ccShape(s,a,xy_,(int)(sizeof(xy_)/sizeof(int)/2),fill,edge,width);} while(0)
static inline void ccSpark(CCSkin s,double x,double y,double size,double spin,uint32_t color) {
    if(size<1)return;
    CCActor a=ccActor(x,y,size/10,spin,1);
    CC_SHAPE(color,0,0, 0,-12, 3,-3, 10,0, 3,3, 0,12, -3,3, -10,0, -3,-3);
}
static inline void ccMitt(CCSkin s, CCActor a,int blue) {
    uint32_t base=blue?0x258bff:0xff2557,shade=blue?0x3a35c3:0xb20a43;
    CC_SHAPE(shade,CCOutline,3, -18,2,-18,-10,-10,-18,6,-19,16,-14,19,-2,16,8,10,13,9,20,-11,20,-13,12,-20,9,-22,2);
    CC_SHAPE(base,0,0, -16,-8,-9,-16,6,-17,14,-12,16,-3,10,4,-6,6,-9,-2,-16,-1);
    CC_SHAPE(blue?0x75edff:0xff9393,0,0, -13,-8,-8,-14,5,-15,10,-11,-4,-11,-10,-6);
    CC_SHAPE(CCWhite,0,0, -10,-11,-7,-14,0,-14,-3,-11);
    CC_SHAPE(base,CCOutline,2, -19,7,-21,1,-16,-4,-10,-4,-6,1,-9,7,-12,10);
    CC_SHAPE(CCSaffron,CCOutline,2, -13,11,10,11,10,20,-12,20);
    CC_SHAPE(0xfff8c0,0,0, -10,13,6,13,7,15,-10,15);
}
// The two corner mascots are symbolic. No user avatar or private breed is needed.
static inline void ccBoxer(CCSkin s,CCActor a,int blue,int face) {
    uint32_t fur=blue?0x443c71:0xff9a30,lit=blue?0x6b63aa:0xffd872;
    uint32_t shadow=blue?0x262141:0xd3561d, bib=blue?0xd2ceef:0xfff2d2;
    CC_SHAPE(shadow,CCOutline,4, -40,-4,-41,-39,-36,-44,-13,-29,10,-29,34,-43,38,-40,36,-8,43,3,38,5,45,12,36,15,31,24,16,31,-14,31,-32,26,-41,15,-48,13,-42,7,-47,5);
    CC_SHAPE(fur,0,0, -38,-5,-39,-38,-35,-41,-13,-26,11,-27,34,-40,36,-38,34,-6,40,3,34,4,41,11,32,13,22,23,-19,22,-35,15,-43,12,-38,7,-44,5);
    CC_SHAPE(lit,0,0, -38,-12,-38,-38,-35,-41,-13,-26,12,-27,34,-40,35,-34,13,-20,-16,-19);
    CC_SHAPE(shadow,0,0, -33,-33,-17,-22,-32,-12);
    CC_SHAPE(0xff88a0,0,0, -31,-29,-21,-22,-31,-16);
    CC_SHAPE(shadow,0,0, 18,-22,32,-33,30,-14);
    CC_SHAPE(0xff88a0,0,0, 22,-22,30,-29,29,-18);
    CC_SHAPE(shadow,0,0, -10,-26,-5,-26,-4,-15, 1,-27,8,-27,6,-12,12,-26,17,-24,12,-15,6,-12,-4,-15);
    CC_SHAPE(shadow,0,0, -39,-4,-26,1,-41,2);
    CC_SHAPE(shadow,0,0, 35,-5,26,0,37,-1);
    CC_SHAPE(bib,0,0, -34,12,-20,14,-9,10,3,6,12,7,23,13,34,11,29,21,15,28,-11,28,-24,24);
    if(face==0) {
        // Low angled brows with a small catch light in the pupil.
        CC_SHAPE(CCWhite,CCOutline,2, -26,-8,-6,0,-9,7,-18,8,-24,3);
        CC_SHAPE(CCWhite,CCOutline,2, 12,0,30,-9,29,2,24,7,16,7);
        CC_SHAPE(CCOutline,0,0, -18,-5,-7,-1,-9,6,-15,6,-18,3);
        CC_SHAPE(CCOutline,0,0, 17,-2,26,-7,26,3,23,6,18,6);
        CC_SHAPE(CCOutline,0,0, -29,-13,-4,-2,-4,2,-24,-6);
        CC_SHAPE(CCOutline,0,0, 11,-2,32,-14,29,-7,11,2);
        CC_SHAPE(CCWhite,0,0, -14,0,-11,0,-11,3,-14,3);
        CC_SHAPE(CCWhite,0,0, 21,-1,24,-1,24,2,21,2);
        CC_SHAPE(CCOutline,0,0, -5,17,2,14,4,11,8,15,14,15,11,18,5,17,3,15,0,18);
    } else if(face==1) {
        CC_SHAPE(CCOutline,0,0, -26,4,-21,-5,-15,-7,-8,-4,-6,3,-16,-2);
        CC_SHAPE(CCOutline,0,0, 11,3,13,-4,20,-7,25,-5,29,4,20,-2);
        CC_SHAPE(0x5f1930,CCOutline,2, -6,12,3,14,13,11,11,19,7,23,0,23,-4,19);
        CC_SHAPE(0xff7397,0,0, -2,18,5,16,10,18,6,22,1,22);
        CC_SHAPE(CCWhite,0,0, -5,13,0,14,-3,17);
    } else {
        for(int i=-1;i<=1;i+=2) {
            int x=3+i*18;
            CC_SHAPE(CCOutline,0,0, x-8,-6,x-5,-8,x+8,4,x+5,7);
            CC_SHAPE(CCOutline,0,0, x+5,-8,x+8,-6,x-5,7,x-8,4);
        }
        CC_SHAPE(0xf16b82,CCOutline,2, -3,17,3,13,9,16,7,23,0,23);
    }
    CC_SHAPE(CCOutline,0,0, -1,8,8,8,4,13);
    CC_SHAPE(0xff7891,0,0, -26,8,-16,10,-22,12,-28,11);
    CC_SHAPE(0xff7891,0,0, 22,9,31,7,30,10,24,11);
}
// Cut-out letters with a dark extrusion and a warm bevel.
static inline void ccFightWord(CCSkin s,int x,int y,double scale,int word) {
    if(scale<=0.04)return;
    for(int layer=0;layer<3;layer++){
        int depth=layer==0?5:layer==1?3:0;
        CCActor a=ccActor(x-depth*0.55,y+depth,scale,-0.105,1);
        uint32_t fill=layer==0?CCOutline:layer==1?0xef3b16:0xffdd35;
        int w=layer==0?8:layer==1?4:1;
        uint32_t edge=layer==0?CCOutline:layer==1?0xb7262d:0xfff4ae;
        if(word==0) {
            CC_SHAPE(fill,edge,w, -43,-24,-29,-24,-26,8,-10,-24,5,-24,-22,23,-36,23);
            CC_SHAPE(fill,edge,w, 42,-24,39,-13,16,-13,14,-7,36,-2,39,4,34,17,26,23,-10,23,-6,12,22,12,24,6,3,1,0,-5,4,-18,12,-24);
        } else if(word==1) {
            CC_SHAPE(fill,edge,w, -55,-24,-41,-24,-45,-7,-26,-24,-8,-24,-36,-1,-20,23,-38,23,-49,5,-53,23,-67,23);
            CC_SHAPE(fill,edge,w, -13,23,-10,11,2,11,-1,23);
            CC_SHAPE(fill,edge,w, 3,16,12,-17,20,-24,46,-24,52,-16,44,16,35,23,10,23);
            CC_SHAPE(fill,edge,w, 49,23,52,11,64,11,61,23);
            if(layer==2) CC_SHAPE(CCOutline,0,0,18,11,24,-12,37,-12,31,11);
        } else {
            CC_SHAPE(fill,edge,w,-71,-24,-59,-24,-61,7,-45,-19,-34,-19,-35,7,-21,-24,-7,-24,-31,23,-46,23,-45,1,-58,23,-73,23);
            CC_SHAPE(fill,edge,w,-5,-24,8,-24,-5,23,-18,23);
            CC_SHAPE(fill,edge,w,14,-24,28,-24,35,1,42,-24,55,-24,42,23,29,23,22,-2,15,23,1,23);
            CC_SHAPE(fill,edge,w,61,-24,78,-24,64,6,54,6);
            CC_SHAPE(fill,edge,w,53,11,65,11,61,23,50,23);
        }
    }
}
// An expanding ring of speed lines. Leave the center clear for the word mark.
static inline void ccBurst(CCSkin s,double t,int x,int y,double range,uint32_t hue) {
    if(t<0||t>=1)return;
    for(int i=0;i<36;i++){
        double angle=i*2.39996,c=cos(angle),d=sin(angle);
        double end=(0.42+(i*29%43)*0.015)*range;
        double r=ccEase(t/0.74)*end, back=ccEase(t*t)*end;
        double thick=(i%3==0?7:3)*(1-t);
        if(r-back<1)continue;
        ccTriangle(s,x+(int)(c*r),y+(int)(d*r*0.59),
            x+(int)(c*back-d*thick),y+(int)(d*back*0.59+c*thick),
            x+(int)(c*back+d*thick),y+(int)(d*back*0.59-c*thick),i%3?hue:CCWhite,0,0);
    }
}
static inline void ccCorner(CCSkin s,double t,int side,int x,int y,double fly) {
    const int blue=side<0;
    CCActor a=ccActor(x,0,1,0,side);
    uint32_t neon=blue?0x53eaff:0xff516a,deep=blue?0x16257d:0x93124d;
    CC_SHAPE(deep,CCOutline,5,-104,24,125,24,97,133,-82,133,-109,103,-96,64,-118,64);
    CC_SHAPE(deep,neon,2,-104,24,125,24,97,133,-82,133,-109,103,-96,64,-118,64);
    CC_SHAPE(blue?0x1558ce:0xe32958,0,0,-102,32,118,32,106,74,-97,98,-86,58,-111,58);
    CC_SHAPE(neon,0,0,-104,22,-17,22,-33,29,-111,29);
    for(int i=0;i<12;i++){
        int p=(int)fmod(i*39+t*(195+(i%4)*80),153)-126;
        int h=32+i*7;
        CC_SHAPE(i%3?neon:CCWhite,0,0, p,h,p+57,h,p+7,h+1+i%3);
    }
    double wind=ccRamp(t,0.84,0.25),punch=ccRamp(t,1.09,0.16),recoil=ccEase((t-1.42)/0.53);
    // Accelerate into contact, hold the gloves together for the impact frame.
    punch*=punch;
    double lean=13*wind-53*punch+38*recoil;
    double fall=blue?fly:0;
    double cx=x-side*(lean+fall*240),cy=y+sin(t*13+side)*3+6*wind-11*punch-39*sin(fall*3.14);
    double theta=side*(-0.07-0.14*wind+0.34*punch-0.21*recoil-3.7*fall);
    double size=1-0.34*fall;
    // Arm trails between the body and leading mitt throughout extension.
    double reach=44+18*punch-21*recoil;
    double gx=cx+side*reach,gy=cy+24-20*punch+14*recoil;
    a=ccActor(cx,cy,1,0,side);
    CC_SHAPE(blue?0x434271:0xffb347,CCOutline,3, -27,34,19,17,(int)reach, (int)(gy-cy)-10,(int)reach,(int)(gy-cy)+11,26,41,-20,42);
    ccBoxer(s,ccActor(cx,cy,size,theta,side),blue,fall>0?2:0);
    ccMitt(s,ccActor(cx-side*30,cy+28+sin(11*t)*3,0.85,side*-0.38,side),blue);
    ccMitt(s,ccActor(gx,gy,1+0.29*(punch-recoil),side*(0.22+punch*0.7-recoil*0.67),side),blue);
    a=ccActor(x,0,1,0,side);
    CC_SHAPE(CCOutline,neon,2, -87,108,89,108,74,139,-101,139);
    CC_SHAPE(neon,0,0,-82,112,-77,112,-88,135,-93,135);
    CC_SHAPE(neon,0,0,64,112,70,112,59,135,53,135);
}
static inline void ccClash(CCSkin s,double t,int ko,CCShowLabels *labels) {
    double slide=1-ccPop((t-0.04)/0.58);
    int drift=(int)(slide*243);
    double shake=1-ccRamp(t,1.28,0.36);
    int dx=t<1.28?0:(int)(shake*7*sin((t-1.28)*102));
    int dy=t<1.28?0:(int)(shake*5*cos((t-1.28)*86));
    int l=126-drift+dx,r=374+drift+dx;
    double fly=ccRamp(t,1.36,0.48);
    for(int side=1;side>=-1;side-=2)ccCorner(s,t,side,side>0?l:r,71+dy,fly);
    ccBurst(s,(t-0.27)/0.44,250,68,108,0xffdd42);
    if(t<1.19) {
        CCActor a=ccActor(250+dx,0,ccPop((t-0.21)/0.30)*(1-ccRamp(t,1.05,0.14)),0,1);
        if(t>0.21) {
            CC_SHAPE(0xff902b,CCOutline,3,5,3,38,3,9,56,31,56,-33,151,-9,86,-33,86);
            CC_SHAPE(0xfffcaf,0,0,9,5,31,5,0,61,21,61,-23,130,-3,81,-23,81);
        }
        ccFightWord(s,250,72+dy,ccPop((t-0.26)/0.29)*(1-ccRamp(t,1.04,0.14)),0);
    }

    if(t>=1.26) {
        double hit=t-1.26;
        if(hit<0.16) {
            double scale=sin(3.14159*hit/0.16);
            CCActor a=ccActor(250+dx,70+dy,scale,0.04,1);
            CC_SHAPE(0xffde35,0xff681d,4,-173,2,-47,-9,-110,-58,-26,-26,1,-68,16,-20,82,-62,36,-8,181,-4,33,15,74,60,9,31,-18,77,-25,22,-102,60,-49,9);
            CC_SHAPE(CCWhite,0,0,-125,2,-23,-6,-65,-34,-11,-16,0,-48,12,-7,83,-34,24,1,111,-2,18,8,45,38,1,20,-16,55,-17,11,-73,39,-29,7);
        }
        ccBurst(s,hit/0.67,252+dx,74+dy,286,0xffcb29);
        ccFightWord(s,253+dx,71+dy,(ko?1.12:0.95)*ccPop((hit-0.09)/0.24),ko?1:2);
        for(int i=0;i<7;i++) {
            double u=ccRamp(t,1.4+0.03*i,0.55);
            if(u<=0)continue;
            ccSpark(s,330+u*(90+i*13),77+sin(0.6+i*4.2)*u*71,(1-u)*11,u*4,0xffffb0);
        }
    }
    labels->versus=t<1.98;
    labels->left=l-5;
    labels->right=r+5;
}
static inline void ccPodiumShow(CCSkin s,double t,int fresh,CCShowLabels *labels) {
    double out=ccRamp(t,5.48,0.52);
    int exit=(int)(550*out*out);
    double drop=ccRamp(t,2.54,0.47);
    double since=t-3.01;
    double bounce=since>0?sin(19*since)*exp(-6*since):0;
    double beat=sin(5*t);
    int x=250+exit+(int)(435*(1-ccEase((t-2.03)/0.42)));
    int y=77;
    const uint32_t bright=fresh?0xffdf60:0x70faff, shade=fresh?0xc55613:0x1458ca;
    CCActor a=ccActor(x,y,1,0,1);
    // A lit, stepped bezel, with parallel lines running away from the winner.
    for(int i=0;i<5;i++){
        int j=(int)fmod(83*t+17*i,35);
        int h=-44+i*22;
        CC_SHAPE(i%2?shade:bright,0,0,174,h,227+j,h-15,203,h,186,h+5);
        CC_SHAPE(i%2?bright:shade,0,0,-161,h,-221-j,h-14,-192,h+9);
    }
    CC_SHAPE(0x22163c,CCOutline,6,-200,-53,181,-53,211,-21,196,31,169,56,-194,56,-216,20);
    CC_SHAPE(0x151032,bright,3,-200,-53,181,-53,211,-21,196,31,169,56,-194,56,-216,20);
    CC_SHAPE(0x382052,0,0,-199,-50,-67,-50,-116,52,-193,52,-212,19);
    CC_SHAPE(0x261946,0,0,-45,-49,176,-49,204,-20,197,2,108,2,135,-37,-54,-37);
    for(int i=0;i<11;i++) {
        int k=81+i*8;
        CC_SHAPE(0x594078,0,0,k,-48,k+5,-48,k-4,-38,k-9,-38);
    }
    // Moving chase lights and a diagonal satin highlight on the nameplate.
    for(int i=0;i<3;i++){
        int k=(int)fmod(t*94+i*97,295)-163;
        CC_SHAPE(CCWhite,0,0,k,-55,k+46,-55,k+11,-52,k-4,-52);
    }
    int head=(int)(54*(1-ccEase((t-2.12)/0.33)));
    int line=(int)(22*(1-ccEase((t-2.29)/0.38)));
    int strap=(int)(222*(1-ccEase((t-2.27)/0.43)));
    a.x=x+head;
    CC_SHAPE(fresh?0xf42963:0x4459ea,CCOutline,2,-78,-62,108,-62,92,-33,-93,-33);
    CC_SHAPE(0xffffff,0,0,-76,-60,104,-60,93,-58,-77,-58);
    a.x=x+strap;
    CC_SHAPE(shade,CCOutline,3,-92,23,204,23,181,66,-116,66);
    CC_SHAPE(bright,0,0,-92,21,204,21,181,60,-114,60);
    CC_SHAPE(fresh?0xfff4a5:0xcfffff,0,0,-92,21,204,21,190,25,-94,25);
    int sheen=(int)(fmod(182*t,255))-91;
    CC_SHAPE(fresh?0xfff294:0xbbffff,0,0,sheen,25,sheen+36,25,sheen+17,59,sheen-19,59);
    CC_SHAPE(CCWhite,0,0,sheen-4,25,sheen-1,25,sheen-20,59,sheen-23,59);
    // The winner rises in front of a spinning star, then reacts to the landing.
    double enter=ccPop((t-2.11)/0.54);
    double cheer=sin(3.14159*ccRamp(t,3.85,0.74));
    int hx=x-137,hy=85+(int)((1-enter)*106+9*bounce+beat*2-5*cheer);
    if(enter>0) {
        double turn=(t-2.1)*0.31;
        for(int i=0;i<12;i++) {
            a=ccActor(hx,hy,enter,turn+0.523599*i,1);
            CC_SHAPE(i%2?bright:shade,0,0,-19,-18,0,-70,19,-18);
        }
        double wave=sin((t-2.2)*8);
        ccBoxer(s,ccActor(hx,hy,1.09,-0.10+0.06*wave,1),0,1);
        ccMitt(s,ccActor(hx-41-6*wave,hy+(fresh?26:-8)+(fresh?6:14)*wave-(fresh?49:12)*cheer,0.97,-0.55+0.19*wave-0.52*cheer,1),0);
        ccMitt(s,ccActor(hx+42,hy+26-7*wave-31*cheer,0.86,0.48+0.42*cheer,1),0);
        if(fresh) {
            int cy=hy-48-(int)((1-drop*drop)*108+23*bounce);
            ccGoldCrown(s,hx,cy,2);
            ccSpark(s,hx+24,cy-11,7+6*cos(t*9),0.13,CCWhite);
            ccBurst(s,since/0.48,hx,cy+10,102,0xffdf5a);
        }
        ccSpark(s,hx-45,hy-45,7+5*sin(t*8),turn,CCWhite);
        ccSpark(s,hx+51,hy-35,6+5*cos(t*6),-turn,bright);
        ccSpark(s,x+179,y-27,7+6*sin(t*7),-turn,CCWhite);
    }
    if(fresh && since>=0)for(int i=0;i<48;i++){
        double u=(since-0.014*i)/(1.15+0.033*(i%13));
        if(u<0||u>1)continue;
        double px=hx+(i%5==0?-1:1)*(60+(31*i)%366)*ccEase(u);
        double py=49+u*u*292-u*(190+17*(i%8));
        if(px>185 && px<445 && py>10 && py<148)continue;
        a=ccActor(px,py,1,i+u*11,1);
        CC_SHAPE(i%3==0?CCWhite:i%3==1?0xff4782:CCSaffron,0,0,-2,-4,2,-4,2,4,-2,4);
    }
    labels->result=t>=2.32;
    labels->rise=(int)(8*(1-ccEase((t-2.32)/0.28)));
    labels->caption=x+head+8;
    labels->score=x+line+52;
    labels->belt=x+strap+45;
}
static inline CCShowLabels ccBroadcast(CCSkin s,double t,int fresh,int ko) {
    CCShowLabels labels={0,0,0,0,0,0,0,0};
    if(t<0||t>=CCShowSeconds)return labels;
    if(t<2.12) ccClash(s,t,ko,&labels);
    else ccPodiumShow(s,t,fresh,&labels);
    // Sweep the paw emblem across the cut. Keep the edge ribbons moving.
    if(t>1.89&&t<2.35){
        double u=ccRamp(t,1.89,0.46);
        double sweep=(u-0.5)*2;
        int extent=(int)(282*(1-fabs(sweep)));
        CCActor a=ccActor(250+sweep*470,78,1,0,1);
        CC_SHAPE(0xee425c,0,0,-46-extent,-78,155+extent,-78,46+extent,78,-166-extent,78);
        CC_SHAPE(CCSaffron,0,0,-94-extent,-78,133+extent,-78,24+extent,78,-203-extent,78);
        CC_SHAPE(0xffe783,0,0,-53-extent,-78,92+extent,-78,-17+extent,78,-162-extent,78);
        CC_SHAPE(0x221037,0,0,-42-extent,-78,78+extent,-78,-31+extent,78,-151-extent,78);
        for(int i=0;i<11;i++) {
            int h=i*14-70;
            int shift=4-h*7/10;
            int length=extent*(6+(i*3)%5)/10;
            CC_SHAPE(i%2?0x6a2a55:0x46245c,0,0,shift-length,h+6,shift+length,h-5,shift-length/2,h);
        }
        CC_SHAPE(0x502155,0,0,-8,-78,125,-78,16,78,-117,78);
        CC_SHAPE(0xff4772,0,0,88,-78,103,-78,-6,78,-21,78);
        CC_SHAPE(CCSaffron,0,0,112,-78,117,-78,8,78,3,78);
        CC_SHAPE(0xfff3af,0,0,176+extent,-78,199+extent,-78,90+extent,78,67+extent,78);
        // Four toe beans and a center pad, spun in as a single ink stamp.
        a=ccActor(250+sweep*269,78,1.05-0.65*fabs(sweep),sweep*0.9-0.15,1);
        CC_SHAPE(CCSaffron,CCOutline,4,-31,18,-12,-8,0,-12,11,-9,31,17,29,29,20,35,0,31,-20,35,-29,30);
        for(int i=-1;i<=1;i+=2) {
            int b=i*14;
            CC_SHAPE(CCSaffron,CCOutline,3,b-10,-22,b-11,-35,b-6,-43,b+5,-43,b+11,-36,b+11,-24,b+5,-16,b-4,-16);
            b=i*36;
            CC_SHAPE(CCSaffron,CCOutline,3,b-10,-6,b-9,-18,b-4,-24,b+5,-23,b+10,-16,b+10,-5,b+3,1,b-4,1);
        }
    }
    return labels;
}
#undef CC_SHAPE
