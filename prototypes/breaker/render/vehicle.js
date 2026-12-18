"use strict";
const $=s=>document.getElementById(s),ink="#172e38",milk="#fff4cf",sun="#ffb543",hot="#ed5b3e",aqua="#53c9b0",steel="#b6ced1";
let g;
function ctx(el){g=el.getContext("2d");g.setTransform(1,0,0,1,0,0);g.clearRect(0,0,el.width,el.height);g.lineJoin="round";g.lineCap="round"}
function local(x,y,a=0,sx=1,sy=sx){g.save();g.translate(x,y);g.rotate(a);g.scale(sx,sy)}
function out(){g.restore()}
function paint(fill,stroke,width,p){
 if(fill){g.fillStyle=fill;p?g.fill(p):g.fill()}
 if(stroke&&width){g.lineWidth=width;g.strokeStyle=stroke;p?g.stroke(p):g.stroke()}
}
const paths=new Map();
function path(d,fill=null,stroke=ink,width=3){
 let p=paths.get(d);if(!p){p=new Path2D(d);if(paths.size<230)paths.set(d,p)}
 paint(fill,stroke,width,p)
}
function line(x,y,xx,yy,c=ink,w=3){g.beginPath();g.moveTo(x,y);g.lineTo(xx,yy);paint(null,c,w)}
function rect(x,y,w,h,r,c,s=ink,l=3){g.beginPath();g.roundRect(x,y,w,h,r);paint(c,s,l)}
function oval(x,y,w,h,c,s=null,l=2){g.beginPath();g.ellipse(x,y,w,h,0,0,TAU);paint(c,s,l)}
function dot(x,y,r,c,s=ink,w=3){oval(x,y,r,r,c,s,w)}
function textAt(msg,x,y,size,c=ink,bold=750,align="center"){
 g.font=bold+" "+size+"px -apple-system,BlinkMacSystemFont,'PingFang SC',sans-serif";g.textAlign=align;g.textBaseline="middle";g.fillStyle=c;g.fillText(msg,x,y)
}
function bolt(x,y,r=6){
 dot(x,y,r,steel,ink,2);line(x-r*.47,y+r*.35,x+r*.47,y-r*.35,ink,1.7)
}
function wheel(k,a=0){
 if(parts[k].v3)return wheelV3(k,a);
 if(parts[k].c){customWheel(k,a);return}
 const d=parts[k],c=k==="mini"?hot:k==="big"?aqua:sun;
 local(0,0,a,d.r/36);
 dot(0,0,34,"#334652",ink,4);dot(0,0,28,"#263745",ink,2);
 for(let i=0;i<(k==="mini"?10:14);i++){
  local(0,0,TAU*i/(k==="mini"?10:14));path("M-5 -32L-3 -35H4L6 -31",null,"#546774",3);line(0,-27,2,-23,"#475d67",2.4);out()
 }
 dot(0,0,20,c,ink,3);dot(0,0,15,"#ffefc4",ink,2);
 for(let i=0;i<5;i++){local(0,0,i*TAU/5);dot(0,-11,2.6,ink,null);out()}
 bolt(0,0,6);out()
}
function feline(side,t=0,ouch=false,proud=false){
 const cat=side===1?"#ffad45":"#576d82",pale=side===1?"#fff0cc":"#f4f2dd",shade=side===1?"#c86527":"#32475e",ribbon=side===1?hot:aqua;
 local(-14,-58,ouch?-.07:0);
 local(-31,19,Math.sin(t*3.3)*.09);
 path("M0 8 Q-46 17 -40 -13 C-34 -38 -52 -36 -54 -27",null,ink,19);
 path("M0 8 Q-46 17 -40 -13 C-34 -38 -52 -36 -54 -27",null,cat,12);
 path("M-47 -32Q-53 -33 -54 -27",null,pale,12);line(-45,-16,-35,-13,shade,3.8);out();
 path("M-35 34Q-31 0 0 2T32 34Z",cat);
 path("M-23 12L-58 4L-49 16L-55 23L-19 20Z",ribbon);
 rect(-27,7,56,13,6,ribbon);path("M-38 -22L-37 -53Q-36 -59 -30 -56L-12 -43Q1 -47 12 -43L32 -55Q38 -57 38 -51L38 -21Q47 12 0 12Q-48 12 -38 -22Z",cat,ink,3.6);
 path("M-31 -32L-31 -47L-18 -38M20 -38L32 -47L32 -32","#f08973",null);
 path("M-27 3Q-27 -8 -11 -8Q-1 -7 3 -16Q9 -8 19 -8Q32 -8 32 2Q2 18 -27 3",pale,null);
 path("M-10 -39L-7 -29M0 -42V-30M12 -39L10 -30",null,shade,4);
 for(const x of [-13,20]){
   if(ouch||proud||((t+side*.41+7)%3.3)<.095)path(x<0?"M-18 -13Q-13 -21 -8 -13":"M15 -13Q20 -21 25 -13",null,ink,3.2);
   else{oval(x,-15,4.2,6,side===1?ink:milk);dot(x+1,-17,1.3,side===1?milk:ink,null)}
 }
 path("M1 -7H7L4 -4Z",ink,ink,1.7);path("M-3 -3Q1 2 4 -4Q8 2 12 -3",null,ink,1.9);
 path("M-29 -10H-24M29 -10H33",null,"#ed8763",4);
 path("M-30 -6L-45 -9M-30 -3L-42 0M33 -6L45 -9M34 -3L44 1",null,ink,1.9);
 // 护目镜随猫头转动，瞳孔和表情留在镜片下方。
 path("M-39 -26Q-4 -32 39 -26",null,ink,7);
 for(const x of [-14,15]){
   local(x,-32,x<0?-.08:.08);
   rect(-13,-9,26,18,7,"#57717c",ink,2.7);rect(-9.5,-6,19,12,4,"#98e0df",ink,1.7);
   path("M-6 1L-2 -3M0 2L4 -2",null,"#efffee",2.3);out()
 }
 out()
}
function chassis(b,t,proud){
 const left=b.side===1,c=left?"#ffc152":"#4fc5ad",shade=left?"#dd692b":"#197b7c",shine=left?"#ffe58f":"#94edd2";
 const hurt=t-b.hurt<.125;
 path("M-96 -14L-112 -17L-117 -25H-86",steel,ink,4);
 rect(-101,-14,202,45,12,"#2d4350",ink,4);
 path("M-93 10L-98 -21Q-99 -31 -88 -32H72L98 -12L92 14L76 27H-75Z",hurt?"#ffeacc":c,ink,4);
 path("M-94 -20L-83 5H69L91 -9L87 13L74 22H-74L-91 8Z",shade,null);
 path("M-87 -26H69L79 -18H-85Z",shine,null);
 rect(-55,-36,89,11,4,"#5b7173",ink,2.7);
 for(const x of [-40,-3]){rect(x,-42,18,15,7,milk,ink,2.8);line(x+6,-32,x+6,-28,ink,1.3)}
 for(let i=0;i<3;i++)line(-81+7*i,-14,-75+7*i,-4,ink,3.4);
 rect(-39,-16,73,34,8,"#233b44",ink,2.5);
 path("M-16 0Q-7 -12 8 -2L17 -8V8L8 3Q-4 13 -16 0Z",milk,null);
 dot(-8,-1,1.8,ink,null);line(2,-4,2,4,shade,2.4);
 bolt(-31,1,3.3);bolt(26,1,3.3);
 rect(71,-12,22,12,5,"#fff7cb",ink,2.4);line(76,-8,84,-8,"white",2.6);
 if(b.hp<72)path("M-51 -28L-40 -13L-52 -7L-40 9M47 20L58 10L49 3",null,ink,3);
 if(b.hp<32)path("M27 -27L14 -16L21 -9L9 6L16 13L4 21",null,"#754b31",3.4)
}
function blade(a=0){
 local(0,0,a);
 g.beginPath();
 for(let i=0;i<14;i++){
   const t=TAU*i/14;
   for(const [r,s] of [[32,0],[43,.22],[33,.25]])g.lineTo(r*cos(t+s),r*sin(t+s));
 }
 g.closePath();paint("#daeaeb",ink,2.6);
 dot(0,0,29,"#8baab0",ink,2.4);dot(0,0,23,"#526f78",ink,2);
 for(let i=0;i<7;i++){local(0,0,TAU*i/7);rect(-2.8,-22,5.6,11,2.5,"#e5efee",ink,1.6);out()}
 dot(0,0,12,hot,ink,2.8);bolt(0,0,6);out()
}
function toolHead(k,ext=59,rot=0,loose=false){
 if(parts[k].v3)return toolV3(k,loose?parts[k].len:ext,rot);
 if(parts[k].custom){customHead(k,loose?parts[k].len:ext,rot);return}
 if(k==="saw"){
  if(!loose){rect(-70,-10,73,20,8,"#546b73",ink,3.4);path("M-63 -5H-29L-38 2H-62Z",sun,null)}
  blade(rot);
 }else if(k==="axe"){
  rect(-110,-7,115,14,5,"#91705b",ink,3.4);line(-95,-3,-21,-3,"#e6af6a",3);
  for(let i=0;i<4;i++)line(-76+i*8,-5,-71+i*8,4,"#604640",3);
  path("M-14 -22H13V-3L29 22Q6 42 -30 24L-14 -2Z",hot,ink,3.6);
  path("M-24 15Q1 28 23 14L29 22Q1 43 -30 24Z","#e1eeee",ink,2.6);
  path("M-8 -16H7",null,"#ffb169",3);bolt(0,-1,5.5);
 }else if(k==="fork"){
  path("M-108 -12H-59L8 3L7 9H-107Z",steel,ink,3.6);
  path("M-97 -5H-63L-26 3H-97Z",sun,null);
  rect(-68,-14,18,23,3,"#49626d",ink,2.6);line(-46,-5,4,5,milk,2.5);bolt(-59,-4,4.5);
 }else{
  const len=loose?56:ext;
  line(-len,0,0,0,ink,13);line(-len,0,0,0,steel,7);
  for(let i=0;i<5;i++){const x=-len+(len-19)*i/5;line(x,-9,x+(len-19)/6,9,ink,6);line(x,-8,x+(len-19)/6,8,sun,3)}
  rect(-29,-17,20,34,5,sun,ink,3.5);rect(-17,-25,41,49,12,hot,ink,3.5);
  rect(-24,-6,23,21,8,"#fc8861",ink,2.5);path("M7 -9H21M9 4H21M-6 -17H8",null,ink,2.5)
 }
}
function partArt(p,t=0){
 const d=parts[p.k],q=pose(p);
 if(d.r){
   if(p.y>19){line(p.x,11,p.x,p.y,ink,17);line(p.x,11,p.x,p.y,steel,9)}
   local(p.x,p.y);wheel(p.k,p.rot);out();
 }else{
   local(q.x,q.y,p.angle);
   if((p.k==="boost"||p.k==="ramjet")&&p.glow>t){local(36,0,PI*.5);flame(0,0,t,1.34);out()}
   toolHead(p.k,p.ext,p.k==="mill"?p.rot-p.angle:p.rot);out();
   dot(p.x,p.y,13,hot,ink,3);bolt(p.x,p.y,7)
 }
 if(p.hp<d.hp*.52){
  const r=d.r||14;pathCrack(p.x,p.y,r);
  rect(p.x-14,p.y-r-9,28,5,2,ink,null);rect(p.x-13,p.y-r-8,26*max(0,p.hp)/d.hp,3,1,"#fa6237",null)
 }
}
function pathCrack(x,y,r){
 local(x,y,0,r/25);path("M-16 -14L-7 -9L-12 -5L-7 3",null,"#371e1e",2.3);out()
}
function car(b,t,win=false){
 local(b.x,b.y,b.a);local(-b.cx,-b.cy,0,b.side,1);
 if(!b.broken){
   local(0,34+(frameset[b.type].roof??-frameset[b.type].h));feline(b.side,t,t-b.hurt<.17,win);out();
   if(b.type==="courier")chassis(b,t,win);else garageShell(b.type,b.side,t-b.hurt<.12)
 }
 scorched(b,t);
 if(!b.broken&&b.scars)mountScars(b,t);
 for(const p of b.parts)if(!parts[p.k].r)partArt(p,t);
 for(const p of b.parts)if(parts[p.k].r)partArt(p,t);
 out();out();
}
function debris(b){
 local(b.x,b.y,b.a,b.side,1);
 if(parts[b.key].r)wheel(b.key);else toolHead(b.key,55,0,true);out()
}
function miniPart(el,k){
 ctx(el);
 const d=parts[k],w=el.width,h=el.height;
 if(d.custom){
  const a=k==="wing"?-1.37:k==="mill"?-.3:-.24;
  const l=d.len+20+d.size;
  const scale=min(w/max(75,l),h/max(76,d.size*2+7,d.len*.33+45));
  const delta=(d.len-d.size)/2;
  local(w/2+delta*cos(a)*scale,h/2+delta*sin(a)*scale,a,scale);
  toolHead(k,d.len,0);bolt(-d.len,0,7);out();return
 }
 const scale=min(w/(d.r?90:157),h/(d.r?86:107));
 local(w/2,h/2,0,scale);
 if(d.r){
  local(0,0,0,(k==="mini"?27:k==="tire"?33:38)/d.r);wheel(k,-.3);out();
 }else{
  const a={axe:-.55,fork:-.2,saw:-.35,fist:-.36}[k];
  const x={axe:39,fork:44,saw:15,fist:27}[k];
  local(x,-x*.36,a);toolHead(k,77);bolt(k==="fist"?-75:-d.len,0,9);out();
 }
 out()
}
function drawBadge(){
 ctx($("logo"));local(83,81,-.1,1.02);
 dot(0,0,60,sun,ink,5);local(10,35,0,1.07);feline(1,0);out();
 rect(-54,19,108,22,9,"#25444b",ink,3);for(let x=-37;x<=37;x+=18)line(x,34,x+6,26,sun,5);out()
}
