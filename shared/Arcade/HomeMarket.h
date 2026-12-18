#pragma once
// Shared shopfront. Draw in logical points with the same CCSkin as the shortcut rail.
typedef struct {
    uint32_t ink,soft,edge,base,rail,card,band,awning,trim,button,buttonInk,well,coin,shadow;
} CCMarketColors;
static inline CCMarketColors ccMarketColors(int theme) {
    const CCMarketColors p[]={
        {CCNavy,0x635697,0x271753,0xe7e3ff,0xd4ccff,0xfffcff,0x5540bf,0x9577ff,0x83f6ff,
         0x6344dc,CCWhite,0x37258a,0xffdc56,0xb8a5f1},
        {0x171524,0x615567,0x171524,0xfff6d5,0xffe589,CCWhite,0xffdd38,0xff485b,CCWhite,
         0x43eac6,0x171524,0xfff8d4,0xffc02d,0x1d1b2a},
        {0x5e3529,0x885c48,0xaf6741,0xfff5e4,0xffe7c7,0xfffcf4,0xffe4b2,0xfa926d,0xfff4d3,
         0x9f482e,CCWhite,0xfff7e3,0xffbd44,0xf1c99c}
    };
    return p[theme==1?1:theme==2?2:0];
}
static inline void ccMarketStar(CCSkin s,int x,int y,int n,uint32_t c) {
    if(!s.theme){
        ccBox(s.ink,x-n,y-1,2*n,2,c);ccBox(s.ink,x-1,y-n,2,2*n,c);
        ccBox(s.ink,x-2,y-2,4,4,c);
    } else {
        int p[]={x,y-n,x+2,y-2,x+n,y,x+2,y+2,x,y+n,x-2,y+2,x-n,y,x-2,y-2};
        s.poly(s.ink.context,p,8,c,0,0);
    }
}
static inline void ccMarketPaw(CCSkin s,int x,int y,uint32_t c) {
    ccRound(s,x+3,y+6,9,7,4,c,0,0);
    ccRound(s,x,y+4,3,4,2,c,0,0);ccRound(s,x+12,y+4,3,4,2,c,0,0);
    ccRound(s,x+4,y,3,5,2,c,0,0);ccRound(s,x+8,y,3,5,2,c,0,0);
}
static inline void ccMarketCoin(CCSkin s,int x,int y) {
    CCMarketColors p=ccMarketColors(s.theme);
    ccRound(s,x,y+2,26,26,13,0xe78632,p.ink,2);
    ccRound(s,x,y,26,25,13,p.coin,p.ink,2);
    ccRound(s,x+3,y+3,20,19,10,0xffdd66,0xfff6ae,1);
    ccMarketPaw(s,x+6,y+6,0xad5224);
}
// A sleepy tabby in a cushion and a striped storefront. The visiting-house glyph stays distinct.
static inline void ccMarketKey(CCSkin s,int x,int y,int shop) {
    CCMarketColors p=ccMarketColors(s.theme);
    int n=s.theme==2?1:2;
    uint32_t cat=0xffb549,white=0xfff8de,red=s.theme==2?0xf48661:0xff5573;
#define MK(a,b,w,h,r,c,k) ccRound(s,x+(a),y+(b),w,h,r,c,p.ink,k)
    if(shop) {
        MK(5,9,22,20,3,white,n);MK(9,17,6,7,1,0x6ee4df,1);MK(18,17,6,12,2,0xc46d43,1);
        MK(2,4,28,10,3,red,n);
        for(int i=0;i<5;i++) MK(3+i*5,5,6,9,2,(i%2)?white:red,0);
        MK(3,28,26,3,1,p.coin,1);
    } else {
        ccTriangle(s,x+5,y+14,x+6,y+4,x+15,y+10,cat,p.ink,n);
        ccTriangle(s,x+16,y+10,x+25,y+4,x+26,y+14,cat,p.ink,n);
        MK(5,9,21,14,7,cat,n);MK(9,15,4,2,1,p.ink,0);MK(18,15,4,2,1,p.ink,0);
        MK(14,17,3,2,1,p.ink,0);
        MK(2,20,28,10,5,s.theme==2?0xe89171:0x4ae3cb,n);
        MK(7,19,7,5,3,white,1);MK(18,19,7,5,3,white,1);
    }
#undef MK
}
static inline void ccMarketCat(CCSkin s,int x,int y,int asleep) {
    CCMarketColors p=ccMarketColors(s.theme);
    uint32_t fur=0xffb952,milk=0xfff8df,rose=0xff927c,line=p.ink;
    int n=s.theme==2?2:3;
#define CAT(a,b,w,h,r,c,k) ccRound(s,x+(a),y+(b),w,h,r,c,line,k)
    if(s.theme) {
        ccTriangle(s,x+9,y+26,x+11,y+3,x+32,y+17,fur,line,n);
        ccTriangle(s,x+37,y+17,x+58,y+3,x+60,y+26,fur,line,n);
        ccTriangle(s,x+14,y+21,x+15,y+10,x+27,y+19,rose,line,0);
        ccTriangle(s,x+42,y+19,x+54,y+10,x+55,y+21,rose,line,0);
    } else for(int i=0;i<2;i++){
        CAT(10+38*i,3,11,21,0,fur,2);CAT(15+28*i,9,11,12,0,fur,2);
    }
    CAT(7,14,55,38,18,fur,n);
    for(int i=0;i<3;i++) CAT(26+7*i,15,4,i==1?9:6,2,0xe58332,0);
    CAT(23,34,23,16,8,milk,0);
    for(int i=0;i<2;i++) {
        CAT(13+35*i,36,8,4,2,rose,0);
        if(asleep) CAT(18+26*i,31,8,3,2,line,0);
        else {CAT(19+26*i,27,6,9,3,line,0);CAT(20+26*i,28,2,3,1,CCWhite,0);}
    }
    CAT(32,35,5,4,2,line,0);CAT(29,39,4,2,1,line,0);CAT(36,39,4,2,1,line,0);
    CAT(0,45,69,13,6,s.theme==2?0xf89775:0x46d9c1,n);
    for(int i=0;i<2;i++) CAT(12+32*i,43,13,10,5,milk,2);
#undef CAT
}
static inline void ccMarketBanner(CCSkin s,int w,int nest) {
    CCMarketColors p=ccMarketColors(s.theme);
    ccRound(s,3,3,w-6,96,16,p.band,p.edge,s.theme==2?1:3);
    ccBox(s.ink,4,74,w-8,26,p.band);
    if(s.theme==1) {
        for(int i=10;i<w-10;i+=9) for(int j=25;j<96;j+=9)
            if(i<84 || i>w-90) ccRound(s,i+(j%2)*3,j,3,3,2,0xffb529,0,0);
    } else if(!s.theme) {
        for(int i=12;i<w-12;i+=24) ccBox(s.ink,i,94,12,3,0x8161e2);
    }
    int count=nest?9:23;
    for(int i=0;i<count;i++){
        int left=5+(w-10)*i/count,right=5+(w-10)*(i+1)/count;
        uint32_t cloth=(i%2)?p.trim:p.awning;
        ccRound(s,left,6,right-left,19,8,cloth,p.edge,s.theme==2?1:2);
        ccBox(s.ink,left+1,6,right-left-2,10,cloth);
    }
    ccBox(s.ink,4,99,w-8,s.theme==2?1:3,p.edge);
    ccMarketCat(s,24,36,nest);
    ccMarketStar(s,18,40,6,s.theme?p.ink:p.coin);
    ccMarketStar(s,97,58,5,s.theme?0xfa7244:p.trim);
}
static inline void ccMarketPanel(CCSkin s,int w,int h,int nest) {
    CCMarketColors p=ccMarketColors(s.theme);
    ccRound(s,2,3,w-5,h-5,18,p.base,p.edge,s.theme==2?2:3);
    ccMarketBanner(s,w,nest);
    if(!nest) {
        ccRound(s,12,113,135,h-128,15,p.rail,0,0);
        ccMarketStar(s,80,h-42,8,p.awning);
        for(int i=0;i<2;i++) ccBox(s.ink,33+61*i,h-43,31,2,p.shadow);
    }
}
static inline void ccMarketTile(CCSkin s,int x,int y,int w,int h,int active,int hover,int disabled) {
    CCMarketColors p=ccMarketColors(s.theme);
    int comic=s.theme==1;
    uint32_t c=disabled?p.rail:hover?(s.theme==2?0xffcd84:comic?0xffe040:0x91ecff):active?p.button:p.card;
    ccRound(s,x+(comic?2:0),y+3,w,h,12,comic?p.ink:p.shadow,0,0);
    ccRound(s,x,y,w,h,12,c,s.theme==2?(active?p.edge:0xe2b381):p.ink,s.theme==2?1:2);
}
static inline void ccMarketHeader(CCSkin s,int earned,int stamps) {
    CCMarketColors p=ccMarketColors(s.theme);
    ccRound(s,324,42,130,41,20,p.well,p.edge,2);
    ccMarketCoin(s,332,48);
    ccRound(s,477,72,92,9,5,p.well,p.edge,1);
    if(earned>0) ccRound(s,479,74,4+84*(earned>24?24:earned)/24,5,3,s.theme?0x2ea084:0x60efd2,0,0);
    for(int i=0;i<5;i++) ccMarketPaw(s,591+20*i,69,i<stamps?(s.theme?0xb84f21:p.coin):(s.theme?0xe0a46c:0x9581e7));
}

// Furniture indices follow the shop catalog. Also used when the desktop room is closed.
static inline void ccMarketProduct(CCSkin s,int x,int y,int item) {
    CCMarketColors p=ccMarketColors(s.theme);
    const uint32_t ink=s.theme==2?0x713d2a:p.ink, milk=0xfff5d9, brown=0xc87a46, gold=0xffc45c,
        pink=0xff738b,blue=0x67c9f8,mint=0x50d6b1;
#define OBJ(a,b,w,h,r,c,k) ccRound(s,x+(a),y+(b),w,h,r,c,ink,k)
    switch(item) {
    case 0:
        OBJ(6,8,60,49,22,blue,2);OBJ(9,5,54,7,3,milk,2);OBJ(16,19,5,9,2,CCWhite,0);
        for(int i=0;i<3;i++) {
            int u=18+i*11,v=i==1?18:35;
            OBJ(u,v,13,8,4,i==1?gold:pink,1);OBJ(u+2,v+2,2,2,1,ink,0);
            ccTriangle(s,x+u+12,y+v+4,x+u+17,y+v,x+u+17,y+v+8,gold,ink,1);
        } break;
    case 1:
        OBJ(10,19,52,38,3,gold,2);OBJ(28,20,14,36,1,brown,0);OBJ(5,13,62,11,2,0xffda9b,2);
        ccMarketPaw(s,x+16,y+32,ink);break;
    case 2: ccMarketCat(s,x+1,y,1);break;
    case 3:
        OBJ(9,31,54,20,8,pink,2);OBJ(6,24,60,12,5,milk,2);OBJ(14,25,44,8,4,brown,1);
        ccMarketPaw(s,x+28,y+37,milk);break;
    case 4:
        if(s.theme) OBJ(9,5,49,49,25,pink,2);
        else {
            const int inset[]={16,11,8,6,4,2,2,0,0,0,0,0,0,0,0,0,0,2,2,4,6,8,11,16};
            for(int i=0;i<24;i++){
                int d=inset[i];
                ccBox(s.ink,x+9+d,y+5+2*i,48-d*2,2,ink);
                if(i>0 && i<23) {
                    int inside=inset[i<12?i-1:i+1]+2;
                    ccBox(s.ink,x+9+inside,y+5+2*i,48-inside*2,2,pink);
                }
            }
        }
        for(int i=0;i<4;i++){
            int a=14+7*i,b=29-6*i;
            int q[]={x+a,y+b,x+a+3,y+b-2,x+a+22,y+b+15,x+a+18,y+b+18};
            if(s.theme) s.poly(s.ink.context,q,4,0xffbdb4,0,0);
            else for(int j=0;j<7;j++) ccBox(s.ink,x+a+3*j,y+b+j*2,4,4,0xffbdb4);
        }
        OBJ(33,51,32,5,3,pink,1);OBJ(63,45,4,10,2,pink,1);break;
    case 5:
        OBJ(33,20,5,26,2,mint,1);OBJ(17,23,18,9,5,mint,1);OBJ(37,20,15,10,5,mint,1);
        for(int i=0;i<5;i++){
            int dx[]={0,9,6,-6,-9},dy[]={-7,-2,7,7,-2};
            OBJ(29+dx[i],8+dy[i],13,13,7,pink,1);
        }
        OBJ(30,9,11,11,6,gold,1);OBJ(19,36,34,21,5,brown,2);OBJ(15,33,42,8,3,gold,2);break;
    case 6: case 11:
        OBJ(8,49,56,8,4,brown,2);OBJ(26,9,16,42,3,gold,2);
        for(int i=0;i<6;i++) OBJ(28,15+i*5,12,2,1,brown,0);
        OBJ(13,5,44,9,4,item==6?pink:mint,2);
        if(item==11){ OBJ(35,25,28,8,3,mint,2);OBJ(50,33,6,15,1,gold,1); }
        else {OBJ(52,14,2,13,1,ink,0);OBJ(47,24,12,12,6,pink,2);}break;
    case 7:
        OBJ(9,31,54,23,8,mint,2);OBJ(6,24,60,14,7,milk,2);OBJ(11,27,50,6,3,blue,0);
        OBJ(24,9,24,17,9,blue,2);OBJ(28,14,16,16,6,milk,1);OBJ(32,9,6,15,3,0xc6f9ff,0);break;
    case 8:
        OBJ(9,13,54,43,12,milk,2);OBJ(20,19,32,34,14,ink,2);OBJ(6,40,60,16,6,blue,2);
        OBJ(30,46,12,4,2,milk,0);break;
    case 9:
        for(int i=0;i<23;i++) ccBox(s.ink,x+10+i,y+51-2*i,6,6,brown);
        OBJ(9,38,10,19,4,pink,2);OBJ(35,6,23,3,1,ink,0);OBJ(55,7,2,19,1,ink,0);
        OBJ(48,21,16,17,8,gold,2);OBJ(43,36,13,19,6,pink,1);OBJ(56,36,10,14,5,mint,1);break;
    case 10:
        OBJ(8,13,59,40,18,blue,2);
        for(int i=0;i<2;i++) OBJ(35+i*14,15,6,36,3,milk,1);
        OBJ(4,13,33,40,17,gold,2);OBJ(10,19,21,28,11,ink,0);break;
    case 12:
        OBJ(4,46,64,9,3,brown,2);OBJ(24,34,22,9,2,gold,2);
        OBJ(11,9,48,18,8,gold,2);OBJ(19,5,32,30,11,gold,2);ccMarketPaw(s,x+28,y+12,brown);break;
    case 13:
        OBJ(9,19,42,22,12,gold,2);
        ccTriangle(s,x+50,y+30,x+64,y+18,x+64,y+43,pink,ink,2);
        OBJ(17,25,5,5,3,ink,0);OBJ(30,23,3,13,2,milk,0);OBJ(38,23,3,13,2,milk,0);break;
    case 14:
        OBJ(5,12,61,40,6,mint,2);OBJ(17,6,19,8,3,gold,2);OBJ(22,17,29,29,15,milk,2);
        OBJ(28,23,17,17,9,blue,2);OBJ(31,25,6,6,3,CCWhite,0);OBJ(53,18,7,5,2,milk,0);break;
    default: ccMarketKey(s,x+19,y+13,1);break;
    }
#undef OBJ
}

static inline void ccMarketWell(CCSkin s,int x,int y,int column) {
    const uint32_t wells[3][3]={{0xeee9ff,0xe0f8ff,0xffe7f2},{0xffe577,0xc2f7ee,0xffdae7},{0xffe9d6,0xe2f4e5,0xffefd0}};
    ccRound(s,x,y,167,75,10,wells[s.theme][column],0,0);
    if(s.theme==1) for(int k=0;k<5;k++) for(int j=0;j<=k;j++) ccRound(s,x+5+6*j,y+6+6*k,3,3,1,CCWhite,0,0);
    CCMarketColors p=ccMarketColors(s.theme);
    ccMarketStar(s,x+25,y+46,5,p.awning);
    ccMarketStar(s,x+133,y+54,4,p.awning);
}
