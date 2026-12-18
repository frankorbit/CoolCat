#pragma once
// All artwork uses a top-left origin. Native text rendering keeps Chinese readable at any DPI.
#include <stdint.h>
typedef void (*CCFill)(void *, int, int, int, int, uint32_t);
typedef struct { void *context; CCFill fill; } CCInk;
enum { CCKey = 40, CCStride = 44, CCWidth = 284, CCHead = 48, CCRow = 58, CCFoot = 32,
       CCNavy = 0x20134b, CCWhite = 0xffffff, CCMute = 0x554489 };
static inline void ccBox(CCInk p,int x,int y,int w,int h,uint32_t color) {
    p.fill(p.context,x,y,w,h,color);
}
static inline void ccStep(CCInk p,int x,int y,int w,int h,int cut,uint32_t color) {
    int half = cut/2;
    ccBox(p,x+cut,y,w-2*cut,half,color);
    ccBox(p,x+half,y+half,w-2*half,cut-half,color);
    ccBox(p,x,y+cut,w,h-2*cut,color);
    ccBox(p,x+half,y+h-cut,w-2*half,cut-half,color);
    ccBox(p,x+cut,y+h-half,w-2*cut,half,color);
}
static inline void ccSprite(CCInk p,int x,int y,int s,int kind) {
    // 16 x 16 hand-drawn stamps. 0 mail, 1 arena, 2 visit, 3..5 avatar, 6 heart.
    static const char *const mail[] = {
        "................","................","................","..############..",
        ".#WWWWWWWWWWWW#.",".#C##CCCCCC##C#.",".#CCB##CC##BCC#.",".#CCCCB##BCCCC#.",
        ".#CCCCCCCCCCCC#.",".#CCCBBCCBBCCC#.",".#CBBCCCCCCBBC#.",".#BBBBBBBBBBBB#.",
        "..############..","................","................","................"};
    static const char *const glove[] = {
        ".......YY.......","...Y...YY...Y...","....Y......Y....","..####....####..",
        ".#WPPR#..#RPPW#.","#WPPPR#..#RPPPW#","#PPPRPR##RPRPPP#","#PPRRP#..#PRRPP#",
        "#RRRRP#..#PRRRR#",".#RRR#....#RRR#.",".####......####.",".#YYO#....#OYY#.",
        "#YYOO#....#OOYY#","#OO##......##OO#",".##..........##.","................"};
    static const char *const home[] = {
        ".......##.......","......#WW#..##..",".....#WBB#B#B#..","....#WBBBB#BB#..",
        "...#WBBVVBBBB#..","..#WBBV##VBBB#..",".#WBBV#WW#VBBB#.","#BBVV#WWWW#VVBB#",
        ".###WWWWWWWW###.","..#WWWWWWWWWW#..","..#WWYYWW###W#..","..#WWYYWW#O#W#..",
        "..#WWWWWW#O#W#..","..#BBBBBB#O#B#..","..############..","................"};
    static const char *const cat[] = {
        "....#.......#...","...#A#.....#A#..","...#APA###APA#..","...#AAAADAAAA#..",
        "..#AAADADADAAA#.","..#AAAAAAAAAAA#.","..#AAEAAWAAEAA#.","..#AAEWWPWWEAA#.",
        "...#WWWWWWWWW#..",".#..##WWWWW##...","#A#..#AAWWAA#...","#A#.#DAWWWWAA#..",
        "#A###AAW#WWAA#..",".#DA#AWW#WWWA#..","..###WWW#WWWA#..",".....########..."};
    static const char *const heart[] = {
        "................","................","..####....####..",".#PPPP#..#PPPP#.",
        "#PWWPPP##PPPPPP#","#PWPPPPPPPPPPPP#","#PPPPPPPPPPPPPR#","#PPPPPPPPPPPPRR#",
        ".#PPPPPPPPPPRR#.","..#PPPPPPPPRR#..","...#PPPPPPRR#...","....#PPPPRR#....",
        ".....#PPRR#.....","......#RR#......",".......##.......","................"};
    const char *const *art = kind==0?mail:kind==1?glove:kind==2?home:kind==6?heart:cat;
    for(int j=0;j<16;++j) for(int i=0;i<16;) {
        char c=art[j][i]; int end=i+1;
        while(end<16 && art[j][end]==c) ++end;
        uint32_t color=CCNavy;
        switch(c) {
        case 'W':color=kind==4?0x635486:CCWhite;break;
        case 'P':color=0xff388c;break;
        case 'R':color=0xc51159;break;
        case 'Y':color=0xffed79;break;
        case 'O':color=0xf58734;break;
        case 'C':color=0x55edff;break;
        case 'B':color=0x589aff;break;
        case 'V':color=0x5542cd;break;
        case 'A':color=kind==3?0xffad51:kind==4?0x392f56:0xc5c5e7;break;
        case 'D':color=kind==3?0xe06627:kind==4?0x16112d:0x767395;break;
        case 'E':color=kind==4?0xffe455:CCNavy;break;
        }
        if(c!='.')ccBox(p,x+i*s,y+j*s,(end-i)*s,s,color);
        i=end;
    }
}
static inline void ccKey(CCInk p,int y,int kind,int active,int hover,int alert) {
    ccStep(p,0,y+2,40,38,8,CCNavy);
    ccStep(p,0,y,40,38,8,alert?0xffbd3d:CCNavy);
    ccStep(p,2,y+2,36,34,6,active?0x9c207f:0x4835af);
    ccStep(p,3,y+3,34,29,6,active?0xff68c1:hover?0x99eaff:0x9a8fff);
    ccBox(p,9,y+3,22,2,active?0xffc6ed:0xe5e6ff);
    ccSprite(p,4,y+2+active*2,2,kind);
    if(alert) {
        ccStep(p,25,y,17,16,4,CCNavy);
        ccStep(p,27,y+2,13,12,2,kind==2?0x04a762:0xe80954);
    }
}
static inline int ccHeight(int count) {return CCHead+CCRow*count+CCFoot;}
static inline void ccLine(CCInk p,int index,int icon,int focus,int tone) {
    int y=CCHead+index*CCRow;
    ccStep(p,10,y,261,54,4,focus?0x93f5ff:(index%2?0xd8caff:0xefeaff));
    if(focus){
        for(int j=0;j<7;++j)ccBox(p,14,y+20+2*j,2*(j<4?j+1:7-j),2,0xfa1676);
    }
    ccSprite(p,22,y+11,2,icon);
    if(tone){
        ccStep(p,198,y+12,66,33,6,CCNavy);
        ccStep(p,200,y+14,62,28,4,tone==1?0xb30d63:0x30abc4);
        ccStep(p,200,y+14,62,24,4,tone==1?0xf71781:0x50ebfa);
        ccBox(p,205,y+14,52,2,tone==1?0xff9ad3:0xceffff);
    }
}

// A common logical canvas keeps the clickable area identical on both platforms.
// Theme 0 uses stepped pixels. 1 uses sticker outlines and 2 uses layered paper.
typedef void (*CCRound)(void*,int,int,int,int,int,uint32_t,uint32_t,int);
typedef void (*CCPoly)(void*,const int*,int,uint32_t,uint32_t,int);
typedef struct { CCInk ink; CCRound round; CCPoly poly; int theme; } CCSkin;
static inline uint32_t ccText(CCSkin s) { return s.theme==1?0x12131a:s.theme==2?0x593122:CCNavy; }
static inline uint32_t ccSoft(CCSkin s) { return s.theme==1?0x55535c:s.theme==2?0x906047:CCMute; }
static inline void ccRound(CCSkin s,int x,int y,int w,int h,int r,uint32_t color,uint32_t edge,int stroke) {
    if(!s.theme) {
        int cut=(w>=10 && h>=10)?4:(w>=6 && h>=6)?2:0;
        if(cut) ccStep(s.ink,x,y,w,h,cut,stroke?edge:color);
        else ccBox(s.ink,x,y,w,h,stroke?edge:color);
        if(stroke && w>2*stroke && h>2*stroke) {
            if(cut==4) ccStep(s.ink,x+stroke,y+stroke,w-2*stroke,h-2*stroke,2,color);
            else ccBox(s.ink,x+stroke,y+stroke,w-2*stroke,h-2*stroke,color);
        }
    } else s.round(s.ink.context,x,y,w,h,r,color,edge,stroke);
}
static inline void ccTriangle(CCSkin s,int x,int y,int a,int b,int c,int d,uint32_t fill,uint32_t edge,int stroke) {
    int p[]={x,y,a,b,c,d};
    s.poly(s.ink.context,p,3,fill,edge,stroke);
}
static inline void ccIcon(CCSkin s,int x,int y,int kind) {
    if(!s.theme && kind<7) {ccSprite(s.ink,x,y,2,kind);return;}
    const int comic=s.theme==1, n=s.theme==2?1:2;
    const uint32_t line=s.theme==2?0x99512e:ccText(s), mint=comic?0x33f2c4:0xffedc8,
        red=comic?0xff262e:0xef603c, blue=comic?0x14c3ff:0x83b8d9;
#define CC_TILE(a,b,w,h,r,f,k) ccRound(s,x+(a),y+(b),w,h,r,f,line,k)
    if(kind==0) {
        CC_TILE(2,6,28,21,4,mint,n);
        ccTriangle(s,x+3,y+7,x+16,y+18,x+29,y+7,mint,line,n);
        if(!comic) CC_TILE(12,13,8,8,4,red,1);
    } else if(kind==1 || kind==6) {
        for(int i=0;i<2;i++) {
            int dx=i*15;
            CC_TILE(3+dx,20,11,8,3,red,n);
            CC_TILE(2+dx,6,13,17,6,red,n);
            CC_TILE(4+dx,9,5,3,2,0xffb7a0,0);
            CC_TILE(10+i*6,15,6,8,3,red,1);
            CC_TILE(6+dx,24,5,2,1,0xffde71,0);
        }
    } else if(kind==2) {
        CC_TILE(5,13,22,16,3,comic?blue:0xffde94,n);
        ccTriangle(s,x+1,y+15,x+16,y+2,x+31,y+15,comic?blue:red,line,n);
        CC_TILE(13,19,7,10,3,comic?CCWhite:0xb65d32,1);
        CC_TILE(7,18,4,5,1,CCWhite,0);
        CC_TILE(22,18,4,5,1,CCWhite,0);
    } else if(kind<=5) {
        const uint32_t fur=kind==3?0xffaa47:kind==4?0x383141:0xbcd9f3;
        const uint32_t eye=kind==4?0xffe457:0x231721;
        ccTriangle(s,x+3,y+17,x+4,y+2,x+15,y+10,fur,line,n);
        ccTriangle(s,x+17,y+10,x+28,y+2,x+29,y+17,fur,line,n);
        CC_TILE(2,7,28,22,11,fur,n);
        CC_TILE(9,19,14,9,5,kind==4?0x635569:CCWhite,0);
        for(int i=0;i<2;i++) {
            CC_TILE(8+i*13,14,4,6,2,eye,0);
            CC_TILE(9+i*13,15,1,2,1,CCWhite,0);
            CC_TILE(4+i*14,25,10,6,3,CCWhite,1);
        }
        CC_TILE(14,20,4,3,1,0xff6680,0);
    } else {
        const uint32_t paw=comic?0xff3f68:s.theme==2?0xb86c42:0xffcf55;
        CC_TILE(7,14,18,14,7,paw,n);
        for(int i=0;i<4;i++) {
            int y0=(i==0||i==3)?9:3;
            CC_TILE(1+8*i,y0,6,8,3,paw,1);
        }
    }
#undef CC_TILE
}
#include "HomeMarket.h"
static inline void ccDrawKey(CCSkin s,int y,int key,int active,int hover,int badge) {
    if(!s.theme && key<3){ccKey(s.ink,y,key,active,hover,badge);return;}
    const int comic=s.theme==1;
    uint32_t ink=ccText(s);
    ccRound(s,2,y+3,38,37,10,s.theme==2?0xad673c:ink,0,0);
    uint32_t paper=comic?(active?0x36edc7:hover?0xffef77:CCWhite):s.theme==2?
        (active?0xffca78:hover?0xffefd4:0xffe6c1):(active?0xff68c1:hover?0x99eaff:0x9a8fff);
    ccRound(s,1,y+1,37,35,9,paper,s.theme==2?0xfff7de:ink,2);
    if(key==4 || key==5) ccMarketKey(s,4,y+2,key==5);
    else if(key==6) {
        ccRound(s,10,y+9,17,13,4,0x99eee2,ink,2);
        ccRound(s,5,y+16,29,10,4,0xffaa3d,ink,2);
        ccRound(s,25,y+12,10,5,2,0xee6752,ink,1);
        for(int i=0;i<2;i++) {
            ccRound(s,8+i*14,y+21,10,10,5,ink,0,0);
            ccRound(s,11+i*14,y+24,4,4,2,CCWhite,0,0);
        }
    }
    else ccIcon(s,4,y+2,key==3?7:key);
    if(badge) ccRound(s,25,y+1,16,15,7,key==2?0x029651:comic?0xff1226:0xe14f24,CCWhite,1);
}
static inline void ccBackdrop(CCSkin s,int h,int key) {
    int comic=s.theme==1;
    if(!s.theme) {
        ccStep(s.ink,3,4,281,h-4,10,0x211352);
        ccStep(s.ink,0,0,281,h-4,10,CCNavy);
        ccStep(s.ink,3,3,275,h-10,8,0x8b71e8);
        ccStep(s.ink,5,5,271,h-15,6,0xe7ddff);
        ccStep(s.ink,4,4,273,36,6,0x5845dc);
        ccBox(s.ink,4,30,273,11,0x5845dc);
        ccBox(s.ink,11,4,259,2,0xaba3ff);
        ccBox(s.ink,4,40,273,3,CCNavy);
    } else if(comic) {
        ccRound(s,5,6,278,h-7,18,0x101019,0,0);
        ccRound(s,2,2,276,h-7,18,CCWhite,0x101019,3);
        ccRound(s,49,27,107,11,5,0x36efbd,0,0);
        for(int j=0;j<4;j++)for(int i=0;i<8-j;i++)
            ccRound(s,205+i*8+j*4,10+j*7,4,4,2,0x70efdb,0,0);
        ccTriangle(s,173,28,182,6,188,11,0xff3131,0,0);
        ccTriangle(s,184,31,197,16,200,23,0xff3131,0,0);
    } else {
        ccRound(s,1,6,278,h-7,21,0xe4ac79,0xac7044,1);
        ccRound(s,4,1,278,h-6,20,0xffefd8,0xb98256,1);
        ccRound(s,7,4,272,h-12,17,0xffedd3,0xfffbeb,2);
        ccRound(s,15,43,252,1,0,0xe5b987,0,0);
        for(int i=0;i<3;i++)ccRound(s,237+i*10,20,5,5,2,0xecaf79,0,0);
    }
    ccIcon(s,13,7,key==3?7:key==1?6:key);
}
static inline void ccDrawRow(CCSkin s,int i,int icon,int hover,int tone) {
    if(!s.theme){ccLine(s.ink,i,icon,hover,tone);return;}
    int y=CCHead+CCRow*i,comic=s.theme==1;
    if(hover) ccRound(s,11,y,259,54,12,comic?0xc6fff3:0xffdfb0,0,0);
    if(i) {
        if(comic){ for(int k=16;k<266;k+=8) ccRound(s,k,y-2,5,1,0,0x22222a,0,0); }
        else ccRound(s,18,y-2,246,1,0,0xeac79c,0,0);
    }
    if(!comic) ccRound(s,15,y+6,42,42,21,icon==5?0xbadcf0:0xffc18f,0xfff9e7,2);
    ccIcon(s,20,y+10,icon);
    if(!tone)return;
    uint32_t outline=comic?0x11111a:tone==1?0xb04426:0x336b92;
    ccRound(s,200,y+15,65,31,comic?11:15,outline,0,0);
    ccRound(s,198,y+12,65,30,comic?11:15,tone==1?(comic?0xf82328:0xeb5a36):(comic?0x00aee9:0x4d94ca),outline,comic?2:1);
    if(!comic) ccRound(s,211,y+14,39,2,1,tone==1?0xffaa80:0xbbe5ff,0,0);
}
// Tool menu: eight common actions in two columns, then full-width submenus.
static inline int ccToolsHeight(int grid,int count) {return 80+(grid?4:count)*44;}
static inline int ccHitTool(int grid,int count,int x,int y) {
    int col=grid&&x>=142;
    if(x<12+col*132||x>=12+col*132+(grid?126:258)||y<48||(y-48)%44>=39)return -1;
    int i=(y-48)/44*(grid?2:1)+col;
    return i<count?i:-1;
}
static inline void ccToolTile(CCSkin s,int x,int y,int w,int hover,int checked,int enabled) {
    uint32_t c=s.theme==1?0xffffff:s.theme==2?0xfff8e8:0xf6f1ff;
    uint32_t active=s.theme==1?0x62f6ce:s.theme==2?0xffd19a:0x92edff;
    uint32_t edge=s.theme==1?0x15151a:s.theme==2?0xebbe91:0x8775d3;
    if(s.theme!=2)ccRound(s,x+1,y+2,w,37,10,edge,0,0);
    ccRound(s,x,y,w,37,10,(hover&&enabled)||checked?active:c,edge,s.theme==1?2:1);
}
static inline void ccToolIcon(CCSkin s,int x,int y,int i) {
    uint32_t edge=ccText(s),hot=s.theme==2?0xf67f57:0xff496a,cold=s.theme==2?0x89c2da:0x45dcee;
#define TILE(a,b,w,h,r,c,n) ccRound(s,x+(a),y+(b),w,h,r,c,edge,n)
    switch(i) {
    case 0:
        ccTriangle(s,x+22,y+6,x+22,y+20,x+13,y+13,cold,edge,1);
        TILE(1,6,17,14,7,cold,1); TILE(5,10,4,4,2,edge,0); break;
    case 1:
        TILE(2,2,21,21,11,hot,1); TILE(6,6,13,13,7,CCWhite,0); TILE(10,10,5,5,3,hot,0); break;
    case 2:
        TILE(2,5,21,18,9,hot,1); TILE(6,2,13,5,3,0x52d998,1);
        TILE(11,9,2,6,1,CCWhite,0); TILE(11,14,5,2,1,CCWhite,0); break;
    case 3:
        TILE(4,10,17,12,2,cold,1); ccTriangle(s,x+1,y+11,x+13,y+2,x+24,y+11,cold,edge,1);
        TILE(10,15,5,7,2,CCWhite,1);break;
    case 4:
        for(int j=0;j<3;j++){ TILE(1,5+7*j,22,2,1,edge,0); TILE(j==1?13:4,3+7*j,6,6,3,cold,1); }break;
    case 5:
        TILE(2,2,21,21,11,cold,1); TILE(6,6,13,13,7,CCWhite,1);
        TILE(10,10,5,5,2,edge,0);break;
    case 6:
        TILE(1,6,23,14,7,CCWhite,1); TILE(8,8,10,10,5,edge,0);
        for(int j=0;j<8;j++){TILE(3+2*j,19-2*j,4,4,2,hot,0);}break;
    default:
        for(int j=0;j<3;j++){TILE(1+j*8,10,6,6,3,edge,0);}break;
    }
#undef TILE
}
// Horizontal positions in display points, relative to the monitor's work area.
// Prefer the requested side. Flip if the keys would be unreachable, and put
// the panel on the other side of the pet if only the keys fit.
typedef struct { double rail,panel; } CCPlacement;
static inline CCPlacement ccPlacement(double l,double r,double width,double scale,int side,int gap,int hasKeys) {
    double left=l-gap-48*scale,right=r+gap+6*scale;
    double outer=hasKeys?290*scale:242*scale;
    int useLeft=side==1 || (side==0 && (left>=outer || right+outer+42*scale>width));
    if(useLeft && left<0 && right+42*scale<=width) useLeft=0;
    else if(!useLeft && right+42*scale>width && left>=0) useLeft=1;
    double rail=useLeft?left:right;
    if(rail<0)rail=0;
    if(rail+42*scale>width)rail=width-42*scale;
    double panel=useLeft?rail-outer:rail+(hasKeys?48:0)*scale;
    if(panel<0)panel=r+6*scale;
    if(panel+284*scale>width)panel=l-290*scale;
    if(panel<0 || (hasKeys && panel<rail+42*scale && panel+284*scale>rail)) {
        // On a narrow screen both outer edges may lack space. Keep the panel
        // and rail together, shifting them just enough to avoid overlap.
        if(rail<width/2) {
            if(rail>width-332*scale)rail=width-332*scale;
            panel=rail+48*scale;
        } else {
            if(rail<290*scale)rail=290*scale;
            panel=rail-290*scale;
        }
    }
    CCPlacement result={rail,panel};
    return result;
}

// Official octagon results, at 500 x 156 logical points. The native window is
// transparent to input. A single clock drives the shutters, crown and particles.
#include <math.h>
static inline void ccGoldCrown(CCSkin s,int x,int y,int k) {
    const int crown[]={x-15*k,y-7*k,x-7*k,y-2*k,x,y-12*k,x+7*k,y-2*k,
        x+15*k,y-7*k,x+11*k,y+7*k,x-11*k,y+7*k};
    s.poly(s.ink.context,crown,7,0xffd454,0x9b4c13,k);
    ccTriangle(s,x-12*k,y-4*k,x-7*k,y+5*k,x-2*k,y+5*k,0xffa21d,0,0);
    ccTriangle(s,x+12*k,y-4*k,x+7*k,y+5*k,x+2*k,y+5*k,0xfff6a2,0,0);
    ccRound(s,x-12*k,y+6*k,24*k,4*k,k,0xffee81,0xb56012,1);
    const int gem[]={x,y-4*k,x+3*k,y,x,y+4*k,x-3*k,y};
    s.poly(s.ink.context,gem,4,0xe51a53,0xfffdd8,1);
}
static inline double ccEase(double v) {
    return v<=0?0:v>=1?1:1-pow(1-v,3);
}
// Two 67-point tabs leave the existing return button and arena stamp clear.
static inline int ccStandingHit(double x,double y) {
    return x>=47 && x<181 && y>=6 && y<39 ? (x>=114 ? 1 : 0) : -1;
}
static inline void ccStandingTabs(CCSkin s,int bets) {
    int x=bets?114:47;
    if(!s.theme) {
        ccStep(s.ink,46,7,136,31,6,CCNavy);
        ccStep(s.ink,48,9,132,27,4,0xd9d0ff);
        ccStep(s.ink,x+1,9,65,27,4,0x55efff);
        ccBox(s.ink,x+6,10,55,2,CCWhite);
    } else {
        int comic=s.theme==1;
        ccRound(s,46,7,136,31,comic?9:15,comic?CCWhite:0xfff8eb,comic?ccText(s):0xc38752,comic?2:1);
        ccRound(s,x,8,67,29,comic?8:14,comic?0x52f1c6:0xffc482,comic?ccText(s):0xc38752,comic?2:1);
    }
}
static inline void ccArenaTab(CCSkin s) {
    ccRound(s,190,9,78,27,10,0xffde68,0x7e4415,1);
}

#include "OctagonShow.h"

#include "GloveFlight.h"
#include "WatchCard.h"
