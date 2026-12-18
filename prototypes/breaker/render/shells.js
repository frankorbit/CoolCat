"use strict";
function starBadge(x,y,r,c=milk){
 local(x,y,0,r/20);path("M0 -21L6 -7L21 -6L10 4L13 19L0 12L-13 19L-10 4L-21 -6L-6 -7Z",c,ink,2.7);out()
}
function hullOutline(d){
 g.beginPath();
 for(const [x,y] of d.profile)g.lineTo(x,y);
 for(let i=d.profile.length-1;i>=0;i--){const [x,,y]=d.profile[i];g.lineTo(x,y)}
 g.closePath()
}
function shellV3(type,side,hurt){
 const d=frameset[type],w=d.w,h=d.h,c=d.c;
 local(0,0);hullOutline(d);paint(c,null,0);g.clip();
 const glass=(x,y,r=13)=>{dot(x,y,r,milk);dot(x,y,.72*r,"#579cab",ink,2);line(x-4,y,x,y-4,"#c6f8eb",2.6)};
 const pane=(x,y,l,z)=>{rect(x,y,l,z,5,"#365466");rect(x+3,y+3,l-6,z-7,3,"#89c8d5",null);line(x+7,y+z*.48,x+z*.4,y+6,milk,2.6)};
 switch(type){
 case "orca":
   path("M-131 9Q-58 34 -12 18T140 -3V60H-137Z","#d7f8ef",ink,2.6);
   path("M-65 -12Q-46 -25 -27 -16Q-32 -8 -65 -12M31 -11Q56 -29 72 -15Q38 2 31 -11",milk,null);
   path("M-29 6Q-45 20 -55 19Q-44 31 -6 11","#365a79",ink,2);
   dot(86,-10,6,ink);dot(88,-12,2,milk,null);path("M95 -1Q100 7 137 0",null,ink,3);break;
 case "rail":
   rect(-124,-50,45,51,4,"#bd6d46");pane(-118,-44,32,32);
   rect(52,-63,39,12,3,sun);rect(-75,-20,169,44,12,"#527777");
   for(const x of [-62,-52,28,38,87])rect(x,-23,7,48,3,sun,ink,2);
   rect(-146,21,282,13,2,hot);dot(7,1,16,sun);starBadge(7,1,11);glass(107,-5,11);break;
 case "saucer":
   oval(-6,-17,57,30,"#82dbeb",ink,3);
   path("M-46 -25L-32 -36M30 -27L21 -19",null,milk,4);
   oval(0,10,134,23,"#605891",ink,3);line(-133,6,133,6,"#372c65",15);
   for(let i=-4;i<=4;i++)dot(i*27,6,6,i%2?aqua:"#ffda6d",ink,1.9);break;
 case "fort":
   for(let j=-3;j<3;j++)for(let i=-5;i<=4;i++)rect(29*i+j%2*14,17*j,29,17,3,(i+j)%3?"#adbbcd":"#cdd8de","#6c8495",1.7);
   for(let x of [-96,78]){rect(x-27,-65,53,16,2,hot);rect(x-6,-38,12,25,6,ink);rect(x-26,-5,53,9,3,steel)}
   rect(-23,-8,46,64,21,"#834739");for(let x=-15;x<20;x+=10)line(x,2,x,45,ink,2);line(-21,22,21,22,sun,5);break;
 case "racer":
   path("M-150 -31L-88 14L-50 -21H20L-2 13H163V31H-135Z",milk,ink,2);
   path("M-113 21L-45 -27H-26L-98 22Z",sun,null);
   for(let j=0;j<2;j++)for(let i=0;i<10;i++)if((i+j)%2)rect(26+i*10,6+j*9,10,9,0,ink,null);
   textAt("07",-15,1,32,ink,950);break;
 case "sail":
   for(let j=-3;j<=2;j++)line(-135,j*18,136,j*18,"#875333",2.5);
   path("M-137 -40Q-20 -12 130 -41",null,milk,19);path("M-137 -40Q-20 -12 130 -41",null,hot,8);
   for(let i=-2;i<=2;i++)glass(i*34,7,13);break;
 case "shoe":
   rect(-112,18,228,39,9,milk);
   for(let x=-99;x<104;x+=14)line(x,34,x+5,42,ink,3);
   path("M-117 -36H-66L-24 11H-57Z",milk,ink,2.3);
   for(let i=0;i<4;i++)line(-57+13*i,-35+i*8,-43+i*13,-44+i*8,milk,5);
   path("M37 17Q64 -30 110 8V18Z",milk);starBadge(-78,-11,16,sun);break;
 case "crab":
   for(const s of [-1,1]){
     local(0,0,0,s,1);path("M67 -45Q91 0 65 26L128 -2V-46Z","#db4840");dot(33,-16,10,milk);dot(36,-16,4,ink,null);
     for(let i=0;i<3;i++)dot(44+7*i,4-3*i,2,milk,null);out()
   }
   oval(-4,32,51,23,"#ffc698",ink);path("M-12 -5Q0 8 13 -5",null,ink,4);break;
 case "arcade":
   rect(-69,-65,34,13,5,sun);rect(-63,-40,92,57,7,"#34445f");
   for(let i=0;i<5;i++)for(let j=0;j<3;j++)rect(-54+i*14,-29+j*9,11,7,1,[hot,sun,aqua][j],null);
   line(-39,8,-14,8,milk,4);dot(1,3,4,milk,null);line(51,16,51,-5,ink,7);dot(51,-7,10,hot);rect(-59,24,113,19,4,"#614784");textAt("1 UP",0,34,15,sun);break;
 case "sub":
   rect(-126,9,249,42,3,"#e18c37",ink,2);for(let i=-1;i<=1;i++)glass(43*i,-2,18);
   for(let i=0;i<4;i++)line(-90+i*6,-9,-90+i*6,7,ink,3);
   path("M-53 -33H42M69 -31Q96 -20 98 -11",null,milk,4);break;
 case "rocket":
   path("M68 -40Q89 0 68 40H160V-40ZM-89 -55V55H-152V-55Z",hot);
   rect(-115,-36,12,72,4,sun);path("M-62 -10L-45 0L-62 10M-43 -10L-26 0L-43 10",null,hot,5);
   glass(8,1,21);starBadge(49,1,13,sun);break;
 case "toast":
   rect(-79,-42,158,24,8,"#984f4a");rect(-74,-22,147,73,16,"#fdbfaa");line(-58,-14,30,-14,milk,4);
   rect(-31,-5,54,36,8,milk);path("M-20 23V10Q-28 -3 -5 1Q19 -3 11 10V23Z",sun,ink,2);
   line(52,-8,52,32,ink,5);rect(40,6,24,9,3,hot);break;
 case "keys":
   rect(-155,6,310,23,4,"#486678");for(let i=0;i<12;i++){
    const x=-149+i*25,y=sectionAt(d,x+12)[0];
    rect(x,y,24,21,4,i===0?hot:i===11?sun:milk,ink,2.6);line(x+7,y+8,x+15,y+8,ink,2.4)
   }rect(-53,5,106,13,5,aqua);break;
 case "melon":
   oval(0,-43,121,77,milk,ink,1.6);oval(0,-43,113,70,"#ff685e");
   for(let i=-4;i<=4;i++)oval(i*20,-10+(i%2?0:14)-i*i*.8,3,5,ink);break;
 case "safe":
   rect(-78,-46,156,92,11,"#536a79");rect(-69,-39,138,78,7,"#859aaa");
   for(let s of [-1,1])rect(-81,21*s-9,21,17,4,steel);
   dot(-7,0,32,ink);dot(-7,0,27,steel);
   for(let i=0;i<12;i++){local(-7,0,TAU*i/12);line(0,18,0,23,ink,2);out()}
   dot(-7,0,13,sun);rect(42,-22,11,44,5,milk);break;
 case "noodle":
   rect(-109,-36,214,17,3,milk);rect(-98,-13,196,21,3,"#bb4937");
   for(let i=-5;i<=5;i++)rect(i*18-7,-9,14,13,1,null,milk,2);
   path("M-37 44H37",null,milk,8);oval(0,3,29,28,milk,ink,2);oval(-1,3,15,15,sun,ink,2);break;
 case "bat":
   for(let s of [-1,1]){local(0,0,0,s,1);path("M0 10L144 -49L99 14L71 -9L43 -21Z","#4f487a");line(50,-13,98,18,ink,2.5);path("M12 -10L33 -16L24 -6Z",sun);out()}
   path("M-14 -2H14L8 9L5 1H-5L-9 9Z",milk,ink,1.8);break;
 case "bus":
   for(let x=-130;x<115;x+=33)pane(x,-40,29,32);
   rect(-147,1,295,13,0,milk,ink,2);rect(-31,-39,48,78,4,"#587781");
   pane(-27,-34,18,57);pane(-5,-34,18,57);rect(91,18,34,9,3,ink);textAt("03",56,29,19,ink);break;
 }
 const grad=g.createLinearGradient(0,-d.high,0,h);
 grad.addColorStop(0,"#ffffff3b");grad.addColorStop(.47,"#ffffff00");grad.addColorStop(1,"#1c31422e");g.fillStyle=hurt?"#fff4cfd4":grad;g.fillRect(-w,-d.high,2*w,d.high+h);
 out();hullOutline(d);paint(null,ink,4);
 local(-13,d.roof);
 rect(-37,-3,74,8,4,side===1?hot:aqua,ink,2.4);
 for(const x of [-18,18]){rect(x-8,-9,17,14,6,milk,ink,2.5);line(x,-1,x,4,ink,1.3)}out()
}
