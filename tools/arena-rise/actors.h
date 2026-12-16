void fans(){
 if(t<1.12)return;
 for(int j=0;j<2;j++)for(int i=-2;i<25;i++){
 int z=51*j+i+106;double x=i*61+(j?12:42)+16*rnd(z),phase=t*(6.+rnd(z)*2.4)+68*rnd(z+10);int s=x<640?-1:1;
 double vol=pyro()+.64*e(4.5,6.4);double y=677-26*pow((x-640)/600,2)+50*j-20*rnd(z+1)-(9+vol*11)*sin(phase);
 C rim=s<0?0x953055:0x29569d,c1=j?0x09081c:0x22173c,lit=rnd(z+12)<.25?gold:side(s);
 if(abs(x-640)>512)continue;
 double start=1.12+.42*abs(x-640)/512+.25*rnd(z)+.16*j;
 save();tr(x,y+195*(1-e(start,start+.84)));double d=(i%2==0)?1:-1;
 if(j==0&&((abs(x-640)>202)||i%3==0)){
 save();tr(d*22,39);rot(.42*sin(phase+.91)+.29*d);double len=(38+rnd(z+11)*58)+17*vol;
 seg(0,0,0,-len,rim,22);seg(0,0,0,-len,c1,18);
 if(i%3==0){
 rp(-11,-len-11,24,24,8);both(c1,rim,2);
 for(int k=-1;k<=1;k++)seg(k*6,-len-7,k*6,-len-12-(k==0?2:0),c1,6);
 }else{
 seg(0,-len-37,0,-len,lit,10);seg(0,-len-36,0,-len,white,4);
 glow(0,-len-21,44,lit,.45);rp(-10,-len,20,22,6);both(c1,rim,2);
 }restore();}
 save();rot(.15*sin(phase));
 bool cat=(i+j*2)%3!=1;
 oval(0,53,48,39,c1);
 if(cat){
 m(-30,0);l(-34,-36);q(-34,-43,-13,-25);q(1,-29,15,-24);q(35,-44,34,-35);l(30,1);b(32,43,-30,41,-30,0);both(c1,rim,2.3);
 }else{
 ep(0,0,28,31);both(c1,rim,2.4);
 for(int k=-2;k<=2;k++)circ(k*10,-22+abs(k)*4,10,c1);
 for(int h:{-1,1}){oval(h*27,2,6,9,c1);if(i%2)oval(h*24,15,10,15,c1);}
 if(!j){m(-28,-5);q(-5,-11,29,-7);line(lit,5);m(-27,-5);q(-43,-3,-49,-15+sin(phase)*8);line(lit,5);}
 }
 restore();restore();}
 for(int s:{-1,1}){
 double wave=sin(5*t+s*3.7);
 save();tr(640+s*464+wave*12,596+11*wave+210*(1-e(1.72,2.54))-14*pyro());scale(.91);rot(s*.105+.095*sin(6*t+s));
 for(int d:{-1,1}){seg(44*d,109,31*d,28,ink,16);seg(44*d,109,31*d,28,0x332440,10);}
 rp(-75,-33,150,66,12);both(0x10102b,ink,6);
 rp(-72,-30,144,60,10);line(side(s),4);
 for(int i:{-1,1})for(int j:{-1,1})circ(i*63,j*21,2.4,white);
 paw(-42,0,1.27,side(s));
 type(s<0?"必胜":"加油",16,-1,33,white,0,ink,.13,"PingFangSC-Semibold");
 for(int i:{-1,1}){rp(47*i-11,25,22,16,6);both(0x211432,ink,3);}
 restore();}
}
void bursts(){
 // Firework peonies travel under gravity, with delayed secondaries
 for(int s:{-1,1})for(int k=0;k<4;k++){
 double u=t-3.59-k*.22-(s>0?.09:0);if(k>1)u=t-8.94-(k-2)*.43-(s>0?.18:0);if(u<0||u>1.24)continue;
 double x=640+s*(k%2==0?448:258),y=(k%2==0?160:104);
 save();add();glow(x,y,216,0xff8742,.6*exp(-5*u));
 for(int j=0;j<80;j++){
 double ang=j*2.399,vel=95+125*rnd(j+40*k);
 double f1=vel*(1-exp(-2.35*u)),f2=vel*(1-exp(-2.35*max(0.,u-.105)));
 double dx=cos(ang),dy=sin(ang);
 double X=x+dx*f1,Y=y+dy*f1+126*u*u;
 double a=1-e(.48+rnd(j)*.3,1.22,u);
 C c=j%5==1?side(s):j%2?0xff9747:0xffdf83;
 seg(x+dx*f2,y+dy*f2+126*pow(max(0.,u-.105),2),X,Y,c,2,a*.8);
 circ(X,Y,1.6,cream,a);if(j%11==0)spark(X,Y,7,cream,a);}
 restore();}
}
void jets(){
 for(int s:{-1,1})for(int j=0;j<2;j++){
 save();double X=640+s*(j==0?535:352),Y=floorY()+(j==0?17:-51);
 tr(X,Y);sc(s,1);rot(.12);
 if(t<3.48 || (t>5.16 && t<8.98) || t>10.6){restore();continue;}
 for(double at:{3.48,8.98}){
 double age=t-at-.08*j; if(age<0||age>2.18)continue;
 save();add();
 double heat=out(.0,.12,age)*(1-e(.7,1.15,age));
 glow(0,-43,98,0xff8516,heat*(.75+.15*sin(45*t)),1.81);
 for(int ray=0;ray<12;ray++){
 double tip=40+(115+66*sin(31*t+ray))*heat;
 m(-11,-12);q(-16,-56,27*cos(21*t+ray),-tip);q(-4,-39,11,-12);fill(0xff7215,.14*heat);
 }
 for(int i=0;i<300;i++){
 int h=i+340*j+450*s;double u=age-rnd(h)*1.04;if(u<0||u>1.13)continue;
 double v=(380+568*rnd(3909+h))*(j?.9:1),a=(rnd(h+2164)-.52)*.76;
 double vx=sin(a)*v,vy=-cos(a)*v;
 double x=vx*u,y=-15+vy*u+640*u*u;if(y>0)continue;
 double energy=(1-e(.3,1.0,u))*(1-e(.85,1.05,age-u))*(.63+.37*sin(19*u+i));
 double d=.012+rnd(i)*.025;
 C c=i%4==0?0xffb117:0xfe5a12;
 seg(x,y,x-vx*d,y-(vy+1280*u)*d,c,3,energy);
 seg(x,y,x-vx*d*.77,y-(vy+1280*u)*d*.77,cream,1.4,energy);
 if(i%5==0)spark(x,y,5.5,0xffd375,energy);
 }
 glow(0,-18,78,0xffb529,heat,1.7);
 glow(0,-18,260,0xffaa40,heat*.38,.075);restore();
 }
 restore();
 }
}
void confetti(){
 for(int i=0;i<173;i++){
 double u=t-3.7-2.3*rnd(i+1433);if(u<0)continue;
 double y=-40+u*(100+rnd(i+824)*132);
 if(y>600)continue;
 double x=rnd(i+15)*1360-40+35*sin(t*2+i);
 if(x>214&&x<1066&&y>154&&y<490)continue;
 save();tr(x,y);rot(i+3*t);sc(sin(7*t+i),1);rectangle(-4,-7,8,14,i%3==0?gold:side(i%2?1:-1),.82);restore();
 }
}
void hud(int s,bool live=false){
 double age=t-(s<0?5.22:6.22);if(age<0)return;
 double u=out(0,.48,age);
 save();if(u<=0)return;
 tr(640+s*389,109);sc(-s*u,u);
 path({{-190,-34},{194,-34},{161,34},{-190,34}});both(0x100e26,ink,5);
 poly({{-187,-32},{192,-32},{171,9},{-188,9}},cool(s),.54);
 m(-189,-32);l(192,-32);l(160,32);l(-190,32);line(side(s),3);
 for(int i=0;i<4;i++)poly({{119.+i*16,-28},{127.+i*16,-28},{111.+i*16,3},{103.+i*16,3}},side(s),.32+.40*sin(t*7+i));
 double n=live?0:out(.2,.92,age);
 for(int i=0;i<27;i++){
 double x=-122+10*i;
 poly({{x,16},{x+9,16},{x+5,26},{x-4,26}},i<27*n?side(s):0x39354d);
 }
 if(!live)for(int i=0;i<3;i++)star(57+i*19,-12,7,gold);
 save();tr(-160,0);rot(pi/8);m(39,0);for(int i=1;i<8;i++)l(39*cos(i*pi/4),39*sin(i*pi/4));both(0x141329,side(s),5);restore();
 sc(-s,1);
 type(s<0?"P1":"P2",160*s,1,24,white,0,ink,.18);
 restore();
}


void blast(double time,double x,double y,double r){
 double u=t-time;if(u<0||u>1)return;
 double a=out(0,.95,u);
 save();tr(x,y);add();
 glow(0,0,366,0xff7914,.89*exp(-5*u));
 glow(0,0,580,0xffcb62,.86*exp(-5*u),.045+.15*u);
 ep(0,0,(r+190)*a,(r+190)*a);line(cream,5*(1-a),1-a);
 for(int i=0;i<98;i++){
  save();rot(i*2.4);double R=(r+130+414*rnd(i))*a;
  double len=(1-a)*R*.87;
  poly({{R,0},{R-len,-3},{R-len*.7,0},{R-len,3}},i%4?gold:white,.76*(1-a));
  circ(R,0,1.8,cream,(1-a)*1.6);restore();
 }restore();
}
void titleFX(){
 if(t<6.8)return;
 double d=1-e(8.27,8.72);double p=pop(6.83,7.22);
 if(d>.001&&p>.001){
 save();tr(640,323);scale(.91*d*p);rot(-.136+.021*sin(t*7));
 for(int s:{-1,1}){
 save();sc(.81*s,1);tr(5,0);
 poly({{0,-22},{187,-34},{83,-12},{154,-6},{66,10},{115,18},{16,27}},cool(s));
 poly({{0,-26},{176,-31},{62,-8},{118,-5},{30,21},{8,16}},side(s));
 restore();}
 glow(0,-3,186,0xff6514,.66);
 save();rot(.09*sin(20*t));
 path({{61,-143},{-50,3},{0,0},{-53,144},{50,-22},{12,-15}});both(0xffb526,ink,7);
 poly({{48,-117},{-34,-4},{8,-5},{-40,116},{39,-16},{6,-11}},0xfffaad);
 restore();
 for(int s:{-1,1}){
 save();tr(s*(43+476*pow(1-f(6.83,7.12),2)),s*2);
 string a=s<0?"V":"S";
 type(a,0,10,123,ink,9,ink,.18);
 type(a,0,7,123,0xbe2e13,5,0x902011,.18);
 type(a,0,0,123,0xffb510,3.1,0xfffbd1,.18);
 save();CGContextClipToRect(g,box(-100,-68,200,65));type(a,0,0,123,0xffe774,0,ink,.18);restore();
 restore();}
 for(int j=0;j<5;j++)spark(100*cos(j*2.51+2.6),77*sin(j*2.51+2.6),10+7*sin(9*t+j),white);
 restore();
 }
 if(t>=8.76&&t<10.17){
 double v=e(8.77,9.02),r=1-e(9.68,10.17);
 save();tr(640,329);rot(-.083);sc(1,r);
 for(int i:{-1,1}){
 save();sc(i,1);tr((1-v)*1300,0);
 poly({{-60,-66},{530,-56},{431,-34},{695,-25},{390,-9},{590,1},{378,12},{650,36},{253,39},{460,68},{-60,72}},0x08081c,.85);
 for(int j=0;j<16;j++){double x=290+rnd(j)*320,y=30+54*rnd(j+41);if(j%2)y=-y;poly({{x,y},{x-140,y-2},{x-129,y+4}},side(i));}
 restore();}
 if(v>.015){
 double z=(1.0+kickAt(9)*.20)*(1+1.5*(1-v));
 save();scale(z);alpha(v);
 type("FIGHT!",0,12,150,ink,9,ink,.18,"AvenirNext-Heavy",.91);
 type("FIGHT!",0,9,150,0xe62c1a,4,0xd83620,.18,"AvenirNext-Heavy",.91);
 type("FIGHT!",0,0,150,0xffb014,3,cream,.18,"AvenirNext-Heavy",.91);
 save();CGContextClipToRect(g,box(-360,-78,720,73));type("FIGHT!",0,0,150,0xffefab,0,ink,.18,"AvenirNext-Heavy",.91);restore();
 restore();}
 restore();
 }
 blast(10.4,640,455,47); if(t>10.36 && t<10.83){double flash=out(10.36,10.43)*(1-e(10.45,10.83));spark(640,455,81*flash,0xffbd2d);spark(640,455,53*flash,0xfffcee);}
 blast(7.12,640,324,95);blast(9,640,321,206);
}
void focusFX(){
 for(int s:{-1,1}){
 double age=t-(s<0?4.46:5.46);if(age<0||age>1.6)continue;
 double x=640+s*(316+300*(1-out(0,.88,age))),strength=e(0,.28,age)*(1-e(.96,1.56,age));
 save();add();path({{640.+s*380,158},{640.+s*412,158},{x+126,488},{x-126,488}});clip();grad(side(s),cream,x,0,x,488,.1*strength,.31*strength);restore();
 oval(x,486,125,30,side(s),.51*strength);glow(x,486,191,side(s),.68*strength,.43);
 }
}
