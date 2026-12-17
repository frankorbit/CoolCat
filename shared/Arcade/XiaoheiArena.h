#pragma once
#include "ArenaRise.h"

// All coordinates are mat units, relative to centre, facing right. The caller
// mirrors the entire performance once, never the HUD. No mutable frame state.
enum { XHStep=1, XHShadows, XHPalm, XHBell, XHDragon };
static inline int xhPet(const char *id) {
    return !strcmp(id,"xiaohei-vector") || !strcmp(id,"luo-xiaohei");
}
static inline int xhMove(const char *id) {
    return !strcmp(id,"dodge") ? XHStep : !strcmp(id,"claws") ? XHShadows :
           !strcmp(id,"moon") ? XHPalm : !strcmp(id,"counter") ? XHBell :
           !strcmp(id,"finale") ? XHDragon : 0;
}
static inline const char *xhTitle(int move) {
    switch(move) {
        case XHStep: return "凌波微步";
        case XHShadows: return "影分身";
        case XHPalm: return "如来神掌";
        case XHBell: return "金刚不坏";
        case XHDragon: return "大威天龙";
        default: return "";
    }
}
enum { XHGold=0xffb329, XHLit=0xffed9e, XHWhite=0xfff8da, XHBlue=0x6dfff6 };
typedef struct {
    RiseBrush b;
    double x,y,sx,sy,opacity;
} XHInk;
static inline XHInk xhLocal(XHInk p,double x,double y,double sx,double sy,double a) {
    p.x+=x*p.sx; p.y+=y*p.sy; p.sx*=sx; p.sy*=sy; p.opacity*=a;
    return p;
}
static inline void xhFill(XHInk p,double *xy,int n,uint32_t color,double alpha) {
    alpha*=p.opacity;
    if(alpha<.003)return;
    for(int i=0;i<n;i++) {
        xy[i*2]=p.x+xy[i*2]*p.sx;
        xy[i*2+1]=p.y+xy[i*2+1]*p.sy;
    }
    p.b.polygon(p.b.ctx,xy,n,color,riseUnit(alpha));
}
#define XH_POLY(p,c,a,...) do {double xy_[]={__VA_ARGS__}; xhFill(p,xy_,(int)(sizeof xy_/sizeof(double)/2),c,a);} while(0)
static inline void xhOval(XHInk p,double x,double y,double w,double h,uint32_t c,double a) {
    double xy[80];
    for(int i=0;i<40;i++){
        double t=i*.15707963267949;
        xy[2*i]=x+w*cos(t); xy[2*i+1]=y+h*sin(t);
    }
    xhFill(p,xy,40,c,a);
}
static inline void xhGlow(XHInk p,double x,double y,double w,double h,uint32_t c,double a) {
    for(int i=1;i<=6;i++)xhOval(p,x,y,w*i/6,h*i/6,c,.12*a);
}
static inline void xhRing(XHInk p,double x,double y,double w,double h,double d,uint32_t c,double a) {
    double xy[196];
    for(int i=0;i<=48;i++) {
        double t=i*.130899693899575;
        xy[2*i]=x+w*cos(t); xy[2*i+1]=y+h*sin(t);
        xy[194-2*i]=x+(w-d)*cos(t); xy[195-2*i]=y+(h-d)*sin(t);
    }
    xhFill(p,xy,98,c,a);
}
// Tapered quadratic stroke. Each sample offsets along the curve normal.
static inline void xhArc(XHInk p,double x,double y,double cx,double cy,double ex,double ey,
                         double w,double end,uint32_t c,double a) {
    double xy[68];
    for(int i=0;i<=16;i++){
        double t=i/16.,s=1-t, px=x*s*s+2*cx*t*s+ex*t*t, py=y*s*s+2*cy*t*s+ey*t*t;
        double dx=(cx-x)*s+(ex-cx)*t,dy=(cy-y)*s+(ey-cy)*t;
        double r=(w*s+end*t)*.5/fmax(.001,hypot(dx,dy));
        xy[i*2]=px-dy*r; xy[i*2+1]=py+dx*r;
        xy[66-2*i]=px+dy*r; xy[67-2*i]=py-dx*r;
    }
    xhFill(p,xy,34,c,a);
}
static inline void xhPaw(XHInk p,uint32_t c,double a) {
    for(int i=-3;i<=3;i+=2)xhOval(p,i*12,-(i==-1||i==1?36:19),10,14,c,a);
    xhOval(p,0,7,19,20,c,a);
    for(int s=-1;s<=1;s+=2)xhOval(p,s*12,18,16,12,c,a);
}
static inline void xhBurst(XHInk p,double x,double y,double t,uint32_t c) {
    if(t<0 || t>=1)return;
    double v=1-t;
    xhGlow(p,x,y,66*v,51*v,c,v);
    for(int i=0;i<22;i++){
        double angle=i*2.4,dx=cos(angle),dy=sin(angle)*.72;
        double r=(15+78*t)*(1+.33*cos(71*i)),k=36*v+3;
        double px=x+r*dx,py=y+r*dy;
        XH_POLY(p,i%3?c:XHWhite,v,px-dy*3*v,py+dx*3*v,px+dx*k,py+dy*k,px+dy*3*v,py-dx*3*v);
    }
}

// Forepaws follow independent shoulder arcs. Hind feet trail the body in
// flight and plant before the head settles. Only the two doubles use blue ink.
static inline void xhCat(XHInk p,int move,double u,double f,int copy) {
    uint32_t body=copy?0x212257:0x130f10, edge=copy?0xb9adff:0xffdb94;
    uint32_t line=copy?0x857cec:0x654331;
    double flight=(move==XHStep || move==XHShadows)?f:0;
    double press=move==XHPalm ? riseEase((u+.46)/.48)*f:0;
    double tail=sin(4*u+.25)*10;
    double hx=5+flight*12+press*9,hy=-53+flight*7+press*12;
    for(int i=0;i<2;i++){
        double d=i?0:2;
        uint32_t c=i?body:edge;
        xhArc(p,-11,-17,-50,-4,-52-12*flight,-35+tail+flight*23,9+d,12+d,c,1);
        xhOval(p,-52-12*flight,-35+tail+flight*23,6+d*.5,6+d*.5,c,1);
        xhOval(p,-3,-21+press*5,22+flight*9+d*.5,20-flight*4-press*4+d*.5,c,1);
    }
    for(int s=-1;s<=1;s+=2) {
        double x=-13+s*7-flight*(20+s*3),y=-5-flight*(8+s*5);
        xhArc(p,-11,-21,-23,-8,x,y,15,9,body,1);
        xhOval(p,x,y,8,5,line,1); xhOval(p,x,y-.6,7.5,4.5,body,1);
    }
    XHInk h=xhLocal(p,hx,hy,1,1-.07*press,1);
    for(int s=-1;s<=1;s+=2){
        XHInk ear=xhLocal(h,0,0,s,1,1);
        XH_POLY(ear,edge,1,13,-22,26,-34,30,-33,32,-24,31,0);
        XH_POLY(ear,body,1,11,-18,26,-33,29,-32,31,-24,30,0);
        XH_POLY(ear,copy?line:0xb2cb88,1,16,-18,27,-30,29,-25,29,-5);
    }
    xhOval(h,0,0,32,29,edge,1); xhOval(h,0,0,31,28,body,1);
    double blink=move==XHDragon?1-.96*riseEase((u+.37)/.12)*(1-riseEase((u+.22)/.16)):1;
    for(int s=-1;s<=1;s+=2){
        double x=3+s*13.4;
        xhOval(h,x,-4,13,19*blink,copy?0xccc9ff:0xfff3df,1);
        xhOval(h,x+1.7,-5,9.5,14.9*blink,body,1);
    }
    for(int s=1;s>=-1;s-=2) {
        double x=7+9*s,y=-5;
        if(move==XHBell){ x-=s*19*f; y-=(13+s*4)*f; }
        if(move==XHStep || move==XHShadows){ x+=f*(32-6*s); y-=f*(7+4*s); }
        if(move==XHDragon && s==1){ x+=f*17; y-=f*26; }
        if(move==XHPalm && s==1){ x+=28*f; y-=f*29*(1-press); }
        for(int i=0;i<2;i++){
            uint32_t c=i?body:line;
            xhArc(p,7+7*s,-21,5+10*s,y-4,x,y,i?9:11,i?8:10,c,1);
            xhOval(p,x,y,i?5.4:6.3,i?4.2:5,c,1);
        }
    }
}

// Ripples expand from fixed contact points, not from the moving paws.
static inline void xhWater(XHInk p,double u) {
    for(int i=0;i<3;i++){
        double t=(u+.94-i*.30)/1.22;
        if(t<=0 || t>=1)continue;
        double x=-52-i*58,y=4+sin(i*3.8)*8,a=sin(t*3.14159);
        double w=12+40*sqrt(t);
        xhGlow(p,x,y,w,11,XHBlue,a);
        xhRing(p,x,y,w,w*.23,1.2,XHBlue,a);
        xhRing(p,x,y,w*.72,w*.14,1.1,XHWhite,a);
        xhPaw(xhLocal(p,x,y,.15,.09,a),XHLit,1);
        for(int s=-1;s<=1;s+=2){
            double dx=s*34*t,dy=-116*t*(1-t);
            xhArc(p,x,y,x+dx*.38,y+dy,x+dx,y+dy*.74,4,0,XHBlue,a);
            xhOval(p,x+dx*1.4,y+dy-3,1.6,3,0xd6fffb,a);
        }
        if(i<2) {
            xhArc(p,x,y,x-29,y-95,x-54,y,2,5,XHBlue,a*.64);
            xhArc(p,x,y,x-29,y-99,x-54,y,.5,1,XHWhite,a);
        }
    }
}

static inline void xhPalm(XHInk p,double u,int front) {
    double fall=riseEase((u+.52)/.52), rebound=riseEase(u/.8);
    if(front){
        if(u>=0){
            xhRing(p,94,2,54+99*rebound,9+19*rebound,3-2*rebound,XHLit,1-rebound);
            xhBurst(p,62,-5,u*1.4,XHLit);
        }
        return;
    }
    XHInk hand=xhLocal(p,66-53*fall,-98+61*fall-47*rebound,1.22,1.2,1-rebound);
    for(int i=-6;i<=6;i++){
        double x=i*8;
        XH_POLY(hand,XHGold,.12,x-4,-16,x+4,-16,x+2,-66+8*sin(8*i),x-1,-69+8*sin(8*i));
    }
    xhGlow(hand,0,0,87,82,XHGold,.9);
    xhPaw(hand,XHGold,.9);
    for(int i=-3;i<=3;i+=2) {
        double y=(i==-1||i==1)?-36:-19;
        xhGlow(hand,i*12,y,18,21,XHLit,.92);
        xhRing(hand,i*12,y,10.5,14.5,1.6,XHWhite,1);
    }
    for(int i=-1;i<=1;i+=2){
        XHInk q=xhLocal(hand,0,0,i,1,1);
        xhArc(q,0,-14,12,-16,26,9,1.6,2,XHWhite,1);
        xhArc(q,26,9,35,37,0,27,2,1.5,XHWhite,1);
    }
}

static inline void xhBell(XHInk p,double u,int front) {
    double snap=riseEase((u+.46)/.46),ring=sin(24*u)*exp(-5*fabs(u));
    XHInk bell=xhLocal(p,-105,0,1+.05*ring-.12*(1-snap),1.15-.05*ring,1-riseEase(u/.78));
    if(!front){
        xhGlow(bell,0,-47,85,83,XHGold,.45);
        XH_POLY(bell,XHGold,.25,-70,0,-56,-22,-49,-83,-39,-102,-20,-111,
                20,-111,39,-102,49,-83,56,-22,70,0);
        xhRing(bell,0,-111,13,15,5,XHGold,1);
        xhRing(bell,0,-111,13,15,1.3,XHWhite,1);
        return;
    }
    for(int i=-1;i<=1;i+=2){
        XHInk q=xhLocal(bell,0,0,i,1,1);
        for(int j=0;j<2;j++){
            uint32_t c=j?XHWhite:XHGold;
            xhArc(q,0,-111,46,-115,49,-76,j?1.4:6,j?2:6,c,j?1:.78);
            xhArc(q,49,-76,51,-17,70,0,j?2:6,j?1:6,c,j?1:.78);
        }
        xhArc(q,45,-83,46,-42,53,-23,4,.5,XHLit,.6);
        for(int j=0;j<3;j++){
            double x=12+16*j,y=-14-j*j;
            xhArc(q,x-10,y,x+10,y-10,x+4,y+1,1.3,1.9,XHLit,1);
            xhArc(q,x+4,y+1,x+2,y+4,x,y,1.9,.4,XHLit,1);
        }
    }
    xhRing(bell,0,-98,39,6,2,XHLit,1);
    xhRing(bell,0,-91,44,6,1.4,XHLit,1);
    xhRing(bell,0,-25,56,5,1.8,XHGold,1);
    xhRing(bell,0,0,71,7,4,XHGold,1);
    xhRing(bell,0,0,71,7,1.5,XHWhite,1);
    double wave=riseEase((u+.44)/.83);
    xhRing(p,-105+98*wave,0,62+113*wave,10+20*wave,2,XHLit,1-wave);
    if(u>=-.4){
        double x=-49+141*riseEase((u+.4)/.4)+88*riseEase(u/.8);
        xhRing(p,x,-39,13,55,3,XHLit,1-riseEase(u/.7));
        xhBurst(p,91,-40,1.5*u,XHGold);
    }
}

// Dragon's spine grows along a moving arc, with a delayed wave propagating
// back from the head. The horns, eyes and whiskers share the head transform.
static inline void xhDragonHead(XHInk p,double u){
    xhGlow(p,0,1,56,42,XHGold,.5);
    for(int s=-1;s<=1;s+=2){
        XHInk q=xhLocal(p,0,0,s,1,1);
        for(int j=0;j<6;j++){
            double k=sin(u*11+j*7);
            double y=-42+9*j+4*k,x=40+j*4;
            xhArc(q,16,j*5-19,x,y+14,x+5,y,17,0,XHGold,.94);
            xhArc(q,16,j*5-19,x-4,y+16,x+5,y,12,0,0x4b2917,1);
            xhArc(q,16,j*5-19,x-5,y+18,x+5,y,3,.3,XHWhite,1);
        }
        xhArc(q,12,-16,38,-40,26,-59,9,.3,XHLit,1);
        xhArc(q,27,-37,39,-36,44,-52,4,0,XHLit,1);
        xhArc(q,23,-31,16,-44,20,-49,4,.2,XHLit,1);
    }
    XH_POLY(p,XHLit,1,-30,-25,0,-33,30,-25,24,2,13,21,0,27,-13,21,-24,2);
    XH_POLY(p,0x201b24,1,-28,-24,0,-31,28,-24,22,1,11,20,0,25,-11,20,-22,1);
    for(int i=-1;i<=1;i+=2) {
        XHInk q=xhLocal(p,0,0,i,1,1);
        XH_POLY(q,XHGold,1,1,-6,12,-27,21,-38,17,-22,37,-24,20,-12);
        XH_POLY(q,0x533724,1,4,-8,19,-29,14,-18,29,-21,19,-14);
        XH_POLY(q,XHWhite,1,5,2,20,-8,16,1,10,4);
        xhGlow(q,12,-1,18,12,XHGold,.9);
        xhArc(q,21,1,13,1,10,17,2,1,XHLit,1);
        xhArc(q,10,19,42,39+sin(u*10)*13,78,-1,2.6,.1,XHLit,1);
        xhArc(q,8,21,25,23,11,39,6,0,XHGold,1);
        xhArc(q,7,18,6,13,2,17,3,1,XHGold,1);
    }
    XH_POLY(p,XHLit,1,0,-3,-5,-13,0,-25,5,-13);
    xhArc(p,-12,22,0,32,12,22,2,2,XHLit,1);
}
static inline void xhDragon(XHInk p,double u,int front){
    double show=riseEase((u+1)/.65),dive=riseEase((u+.29)/.34),fade=1-riseEase(u/.59);
    if(front){
        xhBurst(p,89,-46,2*u,XHLit);
        return;
    }
    p.opacity*=fade;
    xhRing(p,0,3,182,26,2,XHGold,.87*show);
    for(int i=0;i<8;i++){
        double a=riseEase((u+1-.055*i)/.14),theta=.785398*(i+.5);
        double x=181*cos(theta),y=3+26*sin(theta);
        xhGlow(p,x,y,25,10,XHGold,a);
        xhPaw(xhLocal(p,x,y,.23,.14,a),XHWhite,1);
    }
    double hx=130-116*dive,hy=-97+37*dive;
    // Two strokes form the silhouette. Scales follow the local tangent,
    // so the coil reads as a continuous animal even on a small spectator mat.
    double spine[65][2],normal[65][2];
    int n=(int)(64*show);
    for(int i=0;i<=64;i++){
        double t=i/64.;
        spine[i][0]=-147+(hx+147)*t-54*sin(6.283*t);
        spine[i][1]=-21+(hy+21)*t-(61+14*dive)*sin(3.14159*t)
                    +sin(10*t-4*u)*21*sin(3.14159*t);
    }
    for(int i=0;i<=n;i++){
        int k=i?i-1:i,j=i<64?i+1:i;
        double dx=spine[j][0]-spine[k][0],dy=spine[j][1]-spine[k][1];
        double d=fmax(.01,hypot(dx,dy));
        normal[i][0]=dy/d; normal[i][1]=-dx/d;
        if(i%2==0){
            double x=spine[i][0],y=spine[i][1],r=7+i*.2;
            xhArc(p,x,y,x+r*dy/d,y-r*dx/d,x+(1.6*dy-dx)*r/d,y-(1.6*dx+dy)*r/d,12,.2,XHGold,.97);
        }
    }
    if(n>1)for(int band=0;band<4;band++){
        double xy[260];
        for(int i=0;i<=n;i++){
            double r=5+i*.22;
            double a=band==0?r+1.4:band==1?r:band==2?-r*.62:r*.93;
            double b=band==0?-r-1.4:band==1?-r:band==2?-r:r*.72;
            for(int j=0;j<2;j++){
                xy[2*i+j]=spine[i][j]+a*normal[i][j];
                xy[2*(2*n+1-i)+j]=spine[i][j]+b*normal[i][j];
            }
        }
        xhFill(p,xy,2*n+2,band==0?XHLit:band==1?0x211820:band==2?0xeaaa43:0x9b6126,1);
    }
    for(int i=2;i<n;i+=2) {
        double r=5+i*.22,x=spine[i][0],y=spine[i][1],dx=normal[i][0],dy=normal[i][1];
        for(int k=-1;k<=1;k++){
            double q=r*(k*.56+.05);
            xhArc(p,x+dx*(q-r*.31),y+dy*(q-r*.31),x+dx*q+dy*8,y+dy*q-dx*8,
                  x+dx*(q+r*.31),y+dy*(q+r*.31),.65,1,XHLit,.83);
        }
    }
    xhDragonHead(xhLocal(p,hx,hy,.92+.13*dive,.92+.13*dive,riseEase((show-.71)/.29)),u);
}

// u is -1 at windup, 0 at contact, 1 at recovery. Extra sparks correspond
// only to the actual earlier damage parts of a ranked three-hit attack.
static inline void xhDraw(RiseBrush b,int move,double u,double age,int parts,int front) {
    double f=riseEase((u+1)/.49)*(1-riseEase((u-.29)/.71));
    double fx=riseEase((u+1)/.3)*(1-riseEase((u-.45)/.55));
    XHInk root={b,0,0,1,1,1},p=xhLocal(root,0,0,1,1,fx);
    double x=-105,y=0;
    if(move==XHStep) {
        x-=43*f; y=-40*f;
        if(!front)xhWater(p,u);
    } else if(move==XHShadows) {
        x+=114*riseEase((u+.46)/.46)*(1-riseEase(u/.9));
        y=-20*f-33*sin(3.14159*riseUnit((u+.7)/.98));
        for(int i=1;i<=2;i++){
            double s=i==1?-1:1,t=riseEase((u+1)/.94);
            double offset=age+i*.09;
            if(!front){
                double l=riseEase((u+1)/.8),yy=-64;
                for(int j=0;j<6;j++) {
                    double d=9*sin(11.3*j+u*3),h=65*s;
                    xhArc(p,-222+18*cos(j*4),yy-h+d, -68,yy+d*2, -130+227*l+9*sin(j*3.),yy+h*l+d,
                          j?0:3,j?2:16,j%2?0xa899ff:0x5a5acf,.67);
                }
                double rush=riseEase((offset+.1)/.1)*(1-riseEase(offset/.09));
                double px=-94+t*5+s*42,py=-46+s*47;
                px+=(32-px)*rush; py+=(-39-py)*rush;
                xhGlow(p,px,py-29,52,49,0x7067ff,.82);
                xhCat(xhLocal(p,px,py,.82,.82,1-riseEase((u-.05)/.55)),move,u,f,1);
            } else if(parts>i) xhBurst(p,77,-51,offset/.1,0xb8a7ff);
        }
        if(front)xhBurst(p,79,-50,age/.22,0xb8a7ff);
    } else if(move==XHPalm) {
        x-=19*f;
        xhPalm(p,u,front);
    } else if(move==XHBell) {
        xhBell(p,u,front);
    } else if(move==XHDragon) {
        x-=27*f;
        xhDragon(p,u,front);
    }
    if(!front) {
        xhOval(root,x,1,46+y*.3,7,0x100b25,.52+y*.006);
    } else {
        double scale=1+.32*f;
        xhCat(xhLocal(root,x,y,scale,scale,1),move,u,f,0);
    }
}
#undef XH_POLY

// Stay on the same model throughout a bout; desktop and visits keep their rigs.
static inline void xhStance(RiseBrush b,double t,double facing,double lift,double crouch,double shake,double tap) {
    double squash=.16*riseUnit(crouch)+.018*sin(6*t);
    XHInk p={b,shake*4*sin(78*t),0,facing*(1+.38*squash),1-squash,1};
    xhCat(p,tap>0?XHDragon:XHStep,t*.83,tap>0?sin(3.14159*tap):riseUnit(lift),0);
}
