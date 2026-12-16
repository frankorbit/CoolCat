#include <cmath>
#include <cstring>
#include <algorithm>
#include <cstdio>
#include <random>
using namespace std;
const int R=48000,N=R*49.1;
double out[2][N],tau=6.283185307;
mt19937 rng(322312);
double randn(){return (double)rng()/2147483648.-1;}
double clamp1(double t){return max(0.,min(1.,t));}
double tone(double hz,double t){return sin(tau*t*hz);}
double freq(double note){return 440*pow(2.,(note-69)/12);}
template<class Func> void event(double at,double dur,double level,double pan,Func func){
 double l=sqrt(1.-pan),r=sqrt(1.+pan);
 for(int j=0;j<dur*R;j++){int i=j+int(at*R);if(i<0||i>=N)continue;double t=double(j)/R;double v=func(t)*level*clamp1((dur-t)*180)*clamp1(t*1250);out[0][i]+=l*v;out[1][i]+=r*v;}
}
void boom(double at,double level){
 double n=0;
 event(at,1.2,level,0,[&](double u){n=.973*n+.027*randn();return n*exp(-6*u)*1.8+exp(-6*u)*.78*sin(tau*(46*u+2.5*(1-exp(-65*u))))+.46*randn()*exp(-95*u);});}
void sweep(double at,double d,double level,double pan,double end){
 double lp=0,lp2=0;
 event(at,d,level,pan,[&](double t){double x=t/d;double k=.04+.42*x*x;lp+=k*(randn()-lp);lp2+=.04*(lp-lp2);
 return pow(sin(x*3.14159),1.55)*(.21*sin(tau*(70+end*x*.5)*t)+(lp-lp2));});}
void bell(double at,double hz,double vol){
 for(double k:{1.,1.524,2.13,3.86,5.37})
 event(at,1.9,vol/sqrt(k),.18*randn(),[=](double t){return exp(-2.5*t*sqrt(k))*tone(k*hz,t)*(1+.23*sin(t*25));});}
void crack(double t,double vol){
 double h=0;
 event(t,.29,vol,randn()*.25,[&](double u){double x=randn();h+=.17*(x-h);return exp(-17*u)*(.9*(x-h)+h*2+.55*tone(174,u)*exp(-8*u));});
}
void synth(double at,double note,double dur,double vol,double pan){
 double hz=freq(note);
 event(at,dur+.18,vol,pan,[&](double u){double p=tau*hz*u+.5*(1-exp(-95*u));double y=0;
 for(int i=1;i<9;i++)y+=sin(p*i)*exp(-u*i*1.9)/i;
 return tanh(1.45*y)*clamp1(u*65)*exp(-max(0.,u-dur)*30);});}
int main(){
 // Stadium room tone with formant-filtered swells
 for(int ch:{-1,1}){
  for(double center:{460.,730.,1045.,1690.,2450.,3230.}){
   double h1=0,h2=0;double bw=.991-center*.000008;
   event(0,11.5,.0043,ch*.92,[&](double t){
    double a=randn()+2*bw*cos(tau*center/R)*h1-bw*bw*h2;h2=h1;h1=a;
    double energy=.07+.30*clamp1(t*.5);
    for(double v:{3.61,5.57,6.57,7.32,9.18,10.44})energy+=.66*exp(-pow((t-v-.28)/.42,2));
    return a*energy*(.76+.14*sin(t*18+center))*(center/1500.);
   });
  }
  for(int i=0;i<86;i++){
   double at=3.48+7.7*(randn()+1)/2;double hz=263+57*randn();double d=.31+.2*randn();
   event(at,d,.004,ch*.9,[=](double t){return sin(t*3.14159/d)*(tone(hz,t)+tone(hz*2.01,t)+.76*tone(hz*3.05,t));});
  }
 }
 for(int i=0;i<22;i++){
  double t=i*.5;
  if(i==17||i==21)continue;
  if(i%2==0)boom(t,.47);else {crack(t,.16);crack(t+.018,.073);crack(t+.038,.063);}
  if(i>=2){
   for(int j=0;j<2;j++){double last=0;
    event(t+j*.25,.14,.045+j*.025,j?.4:-.4,[&](double u){double noise=randn();double x=noise-last;last=noise;return x*exp(-u*(j?28:46));});}
  }
  int n=i<4?38:i<8?34:i<12?36:i<16?38:i==16?33:38;
  double hz=freq(n);
  event(t+.014,.46,.165,0,[&](double u){return tanh(tone(hz,u)*1.9+.35*tone(2*hz,u))*(.94+.06*tone(8,u))*clamp1((.46-u)*10)*clamp1(u*53);});
  synth(t+.23,n+12,.13,.09,-.2);
  if(i>=5&&i<17){
   int note[]={62,69,65,72,62,69,65,74};
   synth(t+.25,note[i%8],.16,.066,.51);
   synth(t+.375,note[(i+1)%8]-12,.083,.046,-.51);
  }
 }
 for(double t:{.02,2.,3.5,5.5,6.5,7.12,9.,9.75,10.4}){
  double h=t<1?50:t<3?46:t<5?48:50;
  for(int i:{0,7,12,15,19})synth(t,h+i,t==9?.58:.26,.061,randn()*.66);
 }
 sweep(0,1.27,.18,0,410);sweep(1.23,1.51,.22,0,138);
 for(int i=0;i<14;i++){double start=1.35+i*.091;event(start,.045,.087,0,[&](double u){return exp(-98*u)*(randn()+tone(110+i*13,u));});}
 for(double t:{1.24,2.61,3.21,3.46,5.32,6.32,7.12,9.,10.40}){
 boom(t,.54);crack(t,.25);}
 for(double t:{2.56,2.84,3.11}){sweep(t,.32,.35,0,540);bell(t+.29,312,.026);}
 for(double t:{3.48,8.98}){
  double h=0;
  event(t,1.47,.25,0,[&](double u){h+=.16*(randn()-h);return (h+.23*randn())*clamp1(u*35)*clamp1((1.47-u)*1.7);});
  for(int j=0;j<226;j++){double at=t+(.5+.5*randn())*1.29;
  event(at,.035,.067*abs(randn()),.87*randn(),[](double u){return randn()*exp(-u*166);});}
 }
 for(double t:{4.53,5.53}){sweep(t,.78,.34,t<5?-.57:.57,420);bell(t+.84,782,.063);bell(t+.94,978,.034);}
 sweep(6.71,.46,.46,-.4,716);sweep(6.82,.37,.46,.4,537);bell(7.12,641,.107);
 sweep(8.02,.98,.38,0,755);sweep(8.66,.42,.47,0,1145);
 bell(9,833,.145);bell(9.16,833,.1);sweep(10.04,.34,.35,0,220);bell(10.4,1072,.083);
 // 32 seconds of fight music, followed by separately seekable KO and
 // verdict cues. Runtime jumps to the corresponding marker on either ending.
 for(int i=0;i<64;i++){
    double at=11.5+i*.5;
    int chord[]={38,34,36,33};
    int n=chord[(i/4)%4];
    if(i%2==0) boom(at,.35); else crack(at,.12);
    for(int j=0;j<2;j++)
        event(at+j*.25,.13,.032,.35,[](double u){return randn()*exp(-39*u);});
    synth(at,n,.32,.12,0);
    synth(at+.25,n+12,.095,.068,-.3);
    if(i%4!=2)synth(at+.125,n+24+(i%3==0?7:0),.14,.046,.35);
 }
 boom(43.5,.74);crack(43.5,.31);bell(43.56,527,.14);
 sweep(44.45,.63,.33,0,514);
 for(int j=0;j<3;j++){
    double at=45.1+j*.38;
    boom(at,.32);
    for(int n:{50,57,62,66})synth(at,n+j*2,j==2?1.6:.32,.084,randn()*.6);
 }
 bell(45.86,932,.087);
 for(int ch:{-1,1}){
    for(double center:{520.,750.,1480.,2240.}){
        double a=0,b=0;
        event(11.5,37.6,.0028,ch*.92,[&](double u){
            double y=randn()+1.945*cos(tau*center/R)*a-.946*b;b=a;a=y;
            return y*(.35+.09*cos(5*u)+1.7*exp(-pow((u-34)/1.5,2)))*(center/1500.);
        });
    }
 }
 for(int i=0;i<N;i++){
 for(int ch=0;ch<2;ch++){
 double x=out[ch][i];
 for(int d:{6279,10248,17521})if(i>d)x+=out[1-ch][i-d]*.114;
 double t=(double)i/R;
 float y=.86*tanh(x*1.1)*clamp1(t*90)*clamp1((49.1-t)*1.95);
 fwrite(&y,4,1,stdout);
 }}
}
