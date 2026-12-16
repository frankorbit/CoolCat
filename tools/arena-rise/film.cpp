#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <CoreFoundation/CoreFoundation.h>
#include <cmath>
#include <cstdio>
#include <vector>
#include <map>
#include <string>
#include <array>
#include <algorithm>
#include <cstdint>
using namespace std;
using C=unsigned; using P=CGPoint;
const double pi=M_PI, tau=pi*2;
const C ink=0x0a0a21,night=0x161231,cream=0xfff5cb,red=0xff3d52,sky=0x26e6ff,gold=0xffbc39,white=0xffffff;
CGContextRef g;CGColorSpaceRef cs;
int W,H;double t;
double rnd(uint32_t x){x+=17875;x^=x>>16;x*=0x7feb352d;x^=x>>15;x*=0x846ca68b;x^=x>>16;return x/4294967296.;}
double clamp1(double x){return max(0.,min(1.,x));}
double f(double a,double b,double x=t){return clamp1((x-a)/(b-a));}
double e(double a,double b,double x=t){double z=f(a,b,x);return z*z*(3-2*z);}
double out(double a,double b,double x=t){return 1-pow(1-f(a,b,x),3);}
double pop(double a,double b,double x=t){double u=f(a,b,x)-1;return 1+u*u*(2.54*u+1.54);}
double kickAt(double l,double x=t){return x<l?0:exp(-9*(x-l));}
double beat(double offset=0){return exp(-10*fmod(t+100+offset,.5));}
void save(){CGContextSaveGState(g);}void restore(){CGContextRestoreGState(g);}
void tr(double x,double y){CGContextTranslateCTM(g,x,y);}
void sc(double x,double y){CGContextScaleCTM(g,x,y);}void scale(double s){sc(s,s);}
void rot(double x){CGContextRotateCTM(g,x);}
void skew(double x){CGContextConcatCTM(g,CGAffineTransformMake(1,0,x,1,0,0));}
void add(){CGContextSetBlendMode(g,kCGBlendModePlusLighter);}
void alpha(double x){CGContextSetAlpha(g,clamp1(x));}
#define rgb(c) (((c)>>16)&255)/255.,(((c)>>8)&255)/255.,((c)&255)/255.
void fc(C c,double a=1){CGContextSetRGBFillColor(g,rgb(c),clamp1(a));}
void st(C c,double w,double a=1){CGContextSetRGBStrokeColor(g,rgb(c),clamp1(a));CGContextSetLineWidth(g,w);}
void m(double x,double y){CGContextBeginPath(g);CGContextMoveToPoint(g,x,y);}
void l(double x,double y){CGContextAddLineToPoint(g,x,y);}
void b(double a,double z,double c,double d,double x,double y){CGContextAddCurveToPoint(g,a,z,c,d,x,y);}
void q(double a,double z,double x,double y){CGContextAddQuadCurveToPoint(g,a,z,x,y);}
void closep(){CGContextClosePath(g);}
void fill(C c,double a=1){fc(c,a);CGContextFillPath(g);}
void line(C c,double w,double a=1){st(c,w,a);CGContextStrokePath(g);}
void both(C c,C s=ink,double w=4,double a=1){closep();fc(c,a);st(s,w,a);CGContextDrawPath(g,kCGPathFillStroke);}
void clip(){CGContextClip(g);}
void path(initializer_list<P> pts){bool first=1;for(P p:pts){if(first)m(p.x,p.y);else l(p.x,p.y);first=false;}closep();}
void poly(initializer_list<P> pts,C c,double a=1){path(pts);fill(c,a);}
void seg(double x,double y,double X,double Y,C c,double w,double a=1){m(x,y);l(X,Y);line(c,w,a);}
CGRect box(double x,double y,double a,double b){return CGRectMake(x,y,a,b);}
void rectangle(double x,double y,double a,double b,C c,double op=1){fc(c,op);CGContextFillRect(g,box(x,y,a,b));}
void ep(double x,double y,double a,double z){CGContextBeginPath(g);CGContextAddEllipseInRect(g,box(x-a,y-z,2*a,2*z));}
void oval(double x,double y,double a,double z,C c,double op=1){fc(c,op);CGContextFillEllipseInRect(g,box(x-a,y-z,2*a,2*z));}
void circ(double x,double y,double a,C c,double op=1){oval(x,y,a,a,c,op);}
void rp(double x,double y,double a,double z,double r){auto p=CGPathCreateWithRoundedRect(box(x,y,a,z),r,r,nullptr);CGContextBeginPath(g);CGContextAddPath(g,p);CGPathRelease(p);}
void grad(C a,C z,double x,double y,double X,double Y,double o=1,double p=1){
 double v[]={rgb(a),o,rgb(z),p};auto k=CGGradientCreateWithColorComponents(cs,v,nullptr,2);CGContextDrawLinearGradient(g,k,P{x,y},P{X,Y},3);CGGradientRelease(k);
}
void shade(C a,C z,double y,double Y,double w=0,C edge=ink){
 auto p=w?CGContextCopyPath(g):nullptr;save();clip();grad(a,z,0,y,0,Y);restore();if(w){CGContextAddPath(g,p);line(edge,w);CGPathRelease(p);}
}
void glow(double x,double y,double r,C c,double a=1,double sy=1){
 if(a<=0||r<=0)return;save();add();tr(x,y);sc(1,sy);double v[]={rgb(c),clamp1(a),rgb(c),clamp1(a*.36),rgb(c),0};double loc[]={0,.35,1};auto gr=CGGradientCreateWithColorComponents(cs,v,loc,3);CGContextDrawRadialGradient(g,gr,{0,0},0,{0,0},r,0);CGGradientRelease(gr);restore();
}
void spark(double x,double y,double r,C c=cream,double a=1){
 save();tr(x,y);m(0,-r);q(r*.12,-r*.12,r*.75,0);q(r*.12,r*.12,0,r);q(-r*.12,r*.12,-r*.75,0);q(-r*.12,-r*.12,0,-r);fill(c,a);restore();
}
void paw(double x,double y,double s,C c,double a=1){
 save();tr(x,y);scale(s);m(-12,6);b(-13,11,-8,13,-3,11);q(0,10,4,11);b(11,14,16,8,10,3);q(0,-12,-10,3);fill(c,a);
 for(int i:{-1,1}){oval(i*4,-8,3.2,4.4,c,a);save();tr(11*i,-3);rot(i*.42);oval(0,0,3,4,c,a);restore();}restore();
}
map<string,CGPathRef> words;
void type(string txt,double x,double y,double size,C color,double w=0,C border=ink,double italic=0,const char* font="AvenirNext-Heavy",double stretch=1){
 string key=string(font)+txt;auto& p=words[key];
 if(!p){
 auto name=CFStringCreateWithCString(0,font,kCFStringEncodingUTF8);auto face=CTFontCreateWithName(name,100,0);CFRelease(name);auto str=CFStringCreateWithCString(0,txt.c_str(),kCFStringEncodingUTF8);int n=CFStringGetLength(str);vector<UniChar> codes(n);CFStringGetCharacters(str,CFRangeMake(0,n),codes.data());vector<CGGlyph> glyph(n);CTFontGetGlyphsForCharacters(face,codes.data(),glyph.data(),n);vector<CGSize> adv(n);CTFontGetAdvancesForGlyphs(face,kCTFontOrientationHorizontal,glyph.data(),adv.data(),n);double dx=0;auto result=CGPathCreateMutable();
 for(int j=0;j<n;j++){auto a=CGAffineTransformMakeTranslation(dx,0);auto f=CTFontCreatePathForGlyph(face,glyph[j],&a);if(f){CGPathAddPath(result,0,f);CGPathRelease(f);}dx+=adv[j].width;}
 CFRelease(str);CFRelease(face);p=result;}
 auto bb=CGPathGetPathBoundingBox(p);save();tr(x,y);skew(-italic);sc(size/100*stretch,-size/100);tr(-CGRectGetMidX(bb),-CGRectGetMidY(bb));CGContextBeginPath(g);CGContextAddPath(g,p);if(w){st(border,200*w/size);fc(color);CGContextDrawPath(g,kCGPathFillStroke);}else fill(color);restore();
}
void star(double x,double y,double r,C c){for(int j=0;j<10;j++){double a=tau*j/10-pi/2,rr=j%2?.46*r:r;if(j==0)m(x,y-rr);else l(x+rr*cos(a),y+rr*sin(a));}fill(c);}

C side(int i){return i<0?0xff4739:0x20ceff;}
C cool(int i){return i<0?0xff165a:0x3058ff;}
double rise(){return e(1.18,2.64)+.021*sin(tau*f(2.64,3.04));}
double floorY(){return 579-128*rise();}
double pyro(){return e(3.44,3.64)*(1-e(4.34,5.19))+.86*e(8.91,9.08)*(1-e(9.56,10.26));}
// The lift starts below the desktop edge. The rear truss travels behind
// the deck on two telescopic uprights; its lamps turn on after it clears it.
void backdrop(){
 double lift=e(1.16,3.16);
 if(lift<=0)return;
 double y=548-446*lift+5*sin(tau*f(3.16,3.54));
 double light=e(2.15,3.38);
 save();
 // A little haze inside the mesh leaves the desktop visible outside the rig.
 for(int s:{-1,1}){
    save();tr(640,0);sc(s,1);
    glow(342,365,282,cool(s),.25*light,.76);
    double foot=floorY()+7;
    for(double x:{470.,501.}){
       seg(x,y+58,x,foot,ink,13); seg(x,y+58,x,foot,0x696489,6);
       seg(x+2,y+58,x+2,foot,side(s),2);
    }
    for(double v=y+66;v+30<foot;v+=32){
       seg(470,v,501,v+30,ink,7);seg(470,v,501,v+30,0x887ca6,3);
    }
    // Sloping wings, with a lit underside instead of a straight top edge.
    save();tr(0,y);
    for(int k:{-1,1}){
       seg(103,-18+k*10,514,57+k*10,ink,11);
       seg(103,-18+k*10,514,57+k*10,k==1?side(s):0x7771a1,3);
    }
    for(int j=0;j<10;j++){
       double x=104+j*40,h=-18+j*7.3;
       seg(x,h+10,x+20,h-6,0x373154,6);seg(x+20,h-6,x+40,h+17,0x332d50,6);
       circ(x,h+10,3,cream,.35+.65*light);
    }
    restore();restore();
 }
 save();tr(640,y);
 for(int s:{-1,1}){
 save();sc(s,1);
 poly({{38,-42},{240,-42},{202,4},{95,4}},0x19112e);
 for(int i=0;i<6;i++){double x=94+i*23;poly({{x,-38},{x+17,-38},{x-13,1},{x-30,1}},side(s),.23+.65*pow(cos(4.5*t-i*.46),4));}
 seg(80,6,201,6,side(s),3,.7);restore();
 }
 path({{-166,-58},{166,-58},{134,6},{66,17},{0,52},{-66,17},{-134,6}});shade(0x43346b,0x0c0a22,-58,18,5,0x070918);
 path({{-153,-50},{153,-50},{124,1},{53,9},{0,42},{-53,9},{-124,1}});both(0x0a0b22,0x837eb3,1.6);
 for(int j=-12;j<=12;j++){circ(j*11,-44,1.7,cream,.4+.56*pow(cos(t*4+j*.3),4));}
 type("COOLCAT",0,-20,42,0xffefbc,0,ink,.15,"AvenirNext-Heavy",1.04);
 for(int s:{-1,1}){star(42*s,10,5,gold);star(25*s,17,4,gold);}
 paw(0,15,1.04,gold);restore();
 for(int s:{-1,1})for(int i=0;i<4;i++){
    double x=640+s*(191+102*i),h=y+14+18.6*i;
    double angle=s*(.18+.093*i+.26*sin(1.92*t+i*.85+s*.2)+.08*cos(3.9*t+i));
    double energy=e(2.20+.19*i,2.46+.19*i)*(.34+.52*pow(cos(pi*t+.8*i),4)+.23*beat(i*.08)+.43*pyro());
    C c=i%2?0xc8dfff:(s<0?0xff9566:0x42ceff);
    save();tr(x,h);rot(angle);
    rp(-23,-22,46,37,8);both(0x292941,ink,4);rectangle(-25,-6,50,10,ink);
    save();path({{-18,10},{18,10},{133,436},{-133,436}});clip();grad(c,c,0,10,0,411,.40*energy,0);restore();
    save();path({{-9,10},{9,10},{54,380},{-54,380}});clip();grad(c,c,0,10,0,340,.24*energy,0);restore();
    oval(0,11,21,6,0x58516a);oval(0,11,21,6,c,energy);oval(0,11,17,4,white,energy*1.5);
    restore();
    glow(x,h+11,76,c,.6*energy);glow(x,h+11,69,c,.48*energy,.08);
 }
 restore();
}
const P rim[8]={{-219,-94},{219,-94},{523,-39},{523,39},{219,94},{-219,94},{-523,39},{-523,-39}};
void oct(double s,double y=0){
 m(-219*s,-94*s+y);for(int i=1;i<8;i++)l(rim[i].x*s,rim[i].y*s+y);closep();
}
void fence(){
 for(int j:{6,7,0,1,2}){
 int k=(j+1)%8;auto a=rim[j],z=rim[k];double h=177*e(2.41+.065*abs(j-3),3.27+.05*abs(j-3));if(h<1)continue;
 save();path({a,z,{z.x,z.y-h},{a.x,a.y-h}});clip();rectangle(-550,-310,1100,395,0x080f2e,.36);
 for(int i=-44;i<=44;i++){double x=i*20.;if(x<min(a.x,z.x)-265||x>max(a.x,z.x)+265)continue;for(int s:{-1,1}){
 seg(x,a.y+12,x+240*s,a.y-285,0x050818,2.6,.77);
 seg(x+1.2,a.y+12,x+1.2+240*s,a.y-285,0xb0b9ee,.85,.4);}}
 restore();
 seg(a.x,a.y-h,z.x,z.y-h,ink,10);seg(a.x,a.y-h-2,z.x,z.y-h-2,0x827eb4,2.5);
 seg(a.x,a.y-h+3,z.x,z.y-h+3,j==0?0xf8cd89:side(j>=6?-1:1),2,.88);
 }
 for(int j:{6,7,0,1,2,3}){
 auto p=rim[j];int s=p.x<0?-1:1;C c=side(s);double h=188*pop(2.25+(abs(p.x)>300?.17:0)+(p.y>0?.12:0),3.45);if(h<2)continue;
 save();tr(p.x,p.y);double w=p.y>0?30:24;
 rp(-w/2,-h,w,h+7,6);shade(0x413c69,0x17152e,-h,-8,4);
 seg(3*s,-h+8,3*s,-8,c,4);seg(-6*s,-h+8,-6*s,-8,0xa49fca,1.8,.76);
 for(double y=-30;y>-h+18;y-=60){rp(-w*.61,y,w*1.22,14,2);both(0x171430,ink,2);}
 if(h>56){rp(-w*.67,-h+2,w*1.34,26,5);both(c,ink,3);paw(0,-h+15,.68,cream);}
 glow(0,-h,48,c,.6);restore();
 }
}
void stage(){
 // Contact light spreads along the edge before the platform breaks the surface.
 double grow=.035+.965*e(.12,1.23), Y=floorY();
 double pulse=e(0,.24)*(1-e(.62,1.32));
 double w=544*out(0,1.09);
 if(pulse>0){
    glow(640,699,w,0x775aff,.78*pulse,.105);
    for(int s:{-1,1}){
       seg(640,700,640+s*w,700,side(s),6,pulse);
       seg(640,700,640+s*w,700,white,2,pulse);
       spark(640+s*w,700,16*pulse,cream);
    }
 }
 if(t<=.12)return;
 save();tr(0,161*(1-e(.12,1.24)));

 oval(640,613,571*grow,102*grow,ink,.75);
 glow(640,595,600*grow,0x6534fe,.57,.18);
 save();tr(640,583);sc(grow,grow);
 oct(1.06,26);both(ink,0x08091b,12);oct(1.06,16);shade(0x66618e,0x2a2750,-20,108,4);
 oct(1.045,7);both(0x100f27,0x787696,3);
 oct(1.012,11);line(0x7b69ff,4);
 for(int s:{-1,1}){
 save();sc(s,1);for(int j=0;j<3;j++){
 double x=175+j*132,y=40-17*j,h=583-Y;
 seg(x-40,y,x+53,y-h-14,ink,29);seg(x-40,y,x+53,y-h-14,0x65627d,17);seg(x-40,y,x+53,y-h-14,0xc7c8d7,6);
 seg(x+46,y,x-46,y-h-14,ink,32);seg(x+46,y,x-46,y-h-14,0x423e54,22);seg(x+46,y,x-46,y-h-14,side(s),5);
 circ(x,y-h/2,14,ink);circ(x,y-h/2,9,0x8387a4);
 }restore();}
 restore();
 save();tr(640,Y);sc(grow,grow);
 for(int j=2;j<=6;j++){
 auto a=rim[j],z=rim[(j+1)%8];double h=69;
 path({a,z,{z.x,z.y+h},{a.x,a.y+h}});shade(0x302c53,0x0d0b28,a.y,a.y+62,4);
 if(j==3||j==5){
 int s=j==3?1:-1;save();sc(s,1);tr(219,94);CGContextConcatCTM(g,CGAffineTransformMake(1,-55./304,0,1,0,0));
 rectangle(3,12,298,45,ink);rectangle(3,14,298,40,cool(s),.25);
 for(int k=0;k<15;k++){double x=k*19+11;poly({{x+9,17},{x,35},{x+9,51},{x+15,51},{x+6,35},{x+15,17}},side(s),.22+.78*pow(cos(t*7+k*.37),6));}
 rectangle(4,60,296,3,side(s));rectangle(4,7,296,2,0x8c83b1);
 for(double x:{4.,300.})for(double y:{10.,55.})circ(x,y,2.6,0x9897ad);
 restore();}
 }
 oct(1.014,6);both(ink,0x090920,5);oct(1.014);shade(0x4d486f,0x232041,-94,92,4,0x8e8caf);
 oct(.967);shade(0x19182f,0x38375a,-91,86,3,ink);
 for(int s:{-1,1}){
 save();sc(s,1);
 m(0,-92);l(215,-92);l(511,-38);l(511,38);l(215,92);l(0,92);line(side(s),4);
 save();oct(.958);clip();glow(390,0,446,cool(s),.37,.37);
 for(int i=0;i<11;i++){double y=9.*i;seg(448-i*26,y,364-i*26,y,white,1,.17);}
 restore();
 m(35,-68);l(151,-68);l(353,-28);l(353,28);l(151,68);l(35,68);line(side(s),2,.43);
 restore();}
 save();sc(1,.30);oct(.23);line(0xb3b2d6,4,.28);paw(0,3,3.75,0xb3b2d6,.22);restore();
 path({{-225,102},{225,102},{201,161},{-201,161}});both(0x14102c,ink,5);
 for(int s:{-1,1}){seg(82*s,113,201*s,113,side(s),2);seg(82*s,149,187*s,149,side(s),2);star(s*145,131,10,gold);star(s*170,131,6,gold);star(s*120,131,6,gold);}
 type("八 角 笼",0,132,32,cream,0,ink,.13,"PingFangSC-Semibold",1.26);
 if(t>2.25)fence();
 restore();
 for(int s:{-1,1})glow(640+s*523*grow,Y+42,126,side(s),.35+.27*beat(),.27);
 glow(640,586,556*grow*(1-e(.9,1.37)),0xc5acff,1-e(.48,1.4),.06);
 restore();
}


#include "actors.h"
#include <webp/encode.h>

#include "../../shared/Arcade/ArenaRise.h"

// CCR2: absolute little-endian byte offsets followed by independent WebP
// frames. Leave the fighters and their name tags to the native renderers.
int main(){
 constexpr int frames=riseFrames, frontStart=riseFront, count=riseCount;
 W=riseWidth;H=riseHeight;cs=CGColorSpaceCreateDeviceRGB();
 vector<unsigned char>img(W*H*4);
 g=CGBitmapContextCreate(img.data(),W,H,8,4*W,cs,kCGImageAlphaPremultipliedFirst|kCGBitmapByteOrder32Little);
 tr(0,H);sc(W/1280.,-H/720.);CGContextSetLineJoin(g,kCGLineJoinRound);CGContextSetLineCap(g,kCGLineCapRound);
 vector<uint32_t> offsets(count+1);
 fwrite("CCR2",1,4,stdout);
 fwrite(offsets.data(),4,count+1,stdout);
 for(int i=0;i<count;++i){
    bool front=(i>=frames && i<riseLive) || i==riseHUD;
    t=(front?i-frames+frontStart:i)/24.;
    if(i==riseHUD){
       CGContextClearRect(g,box(0,0,1280,720));
       hud(-1,true);hud(1,true);
    }else if(i>=riseLive){
       // Crossfade only the moving lights and crowd at the loop seam. No
       // fighters, opening titles, health values or fireworks in this layer.
       t=11.5+(i-riseLive)/24.;
       CGContextClearRect(g,box(0,0,1280,720));
       backdrop();stage();fans();
       if(t>15){
           double mix=e(15,15.5);
           CGContextFlush(g);
           auto first=img;
           t-=4;
           CGContextClearRect(g,box(0,0,1280,720));
           backdrop();stage();fans();
           CGContextFlush(g);
           for(size_t j=0;j<img.size();++j)img[j]=lround(first[j]*(1-mix)+img[j]*mix);
       }
    }else if(front){
       CGContextClearRect(g,box(0,0,1280,720));
       titleFX();
    }else{
       CGContextClearRect(g,box(0,0,1280,720));
       backdrop();stage();bursts();jets();focusFX();confetti();hud(-1);hud(1);fans();
    }
    CGContextFlush(g);
    // Blend in premultiplied space, then supply straight alpha to WebP.
    // Taper stray sparks and haze before camera shake reaches the crop.
    for(int j=0;j<W*H*4;j+=4){
       int a=img[j+3];
       if(!a)continue;
       double x=(j/4%W+.5)*1280/W,y=(j/4/W+.5)*720/H;
       int coverage=lround(a*e(34,86,min(x,1280-x))*e(16,44,y));
       img[j+3]=min(255,((coverage+2)/4)*4);
       if(a>0&&a<255)for(int c=0;c<3;c++)img[j+c]=min(255,img[j+c]*255/a);
    }
    uint8_t *bytes=nullptr;
    size_t n=WebPEncodeBGRA(img.data(),W,H,W*4,front?87:68,&bytes);
    offsets[i]=ftell(stdout);
    if(!n||fwrite(bytes,1,n,stdout)!=n)return 1;
    WebPFree(bytes);
 }
 offsets[count]=ftell(stdout);
 if(fseek(stdout,4,SEEK_SET))return 1;
 return fwrite(offsets.data(),4,count+1,stdout)!=count+1;
}
