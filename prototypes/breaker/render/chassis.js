"use strict";
function garageShell(type,side,hurt){
 if(frameset[type].profile)return shellV3(type,side,hurt);
 const d=frameset[type],w=d.w,h=d.h,c=hurt?milk:side===1?d.c:"#47bfae";
 if(type==="wedge"){
   path("M-115 -22Q-116 -33 -101 -33H24L119 16L118 33H-104Z",c,ink,4);
   path("M-110 14H111L117 28H-107Z","#526878",ink,2);
   path("M25 -33L120 16",null,steel,5);
   for(let i=0;i<6;i++)line(-84+29*i,18,-78+29*i,24,sun,4);
 }else if(type==="kettle"){
   path("M-87 -46H87L81 17Q77 47 41 47H-40Q-77 47 -80 15Z",c,ink,4);
   rect(-88,-51,176,15,6,steel,ink,4);
   for(let s of [-1,1]){local(0,0,0,s,1);rect(68,-29,25,12,4,"#684744");line(63,-11,59,17,milk,4);out()}
   path("M-47 31Q0 43 47 31",null,"#304656",5)
 }else if(type==="skate"){
   path("M-129 -18Q-103 -16 -79 -20H90Q116 -14 129 -23L125 8L96 19H-95L-127 8Z",c,ink,4);
   path("M-118 3H119L95 15H-95Z","#91614e",null);
   line(-119,-9,117,-9,milk,3);for(let x of [-97,97])bolt(x,1)
 }else if(type==="can"){
   rect(-59,-38,118,77,26,c,ink,4);rect(-65,-36,16,72,7,steel);rect(49,-36,16,72,7,steel);
   path("M-44 23L18 -32H39L-10 32H-33Z","#ffe7b9",null);line(-44,-24,-44,17,milk,3)
 }else{
   rect(-w,-h,w*2,h*2,10,c,ink,4);
   rect(-w+4,9,2*w-8,29,3,"#617584",ink,3);
   for(let i=-1;i<=1;i++){rect(i*73-34,12,68,22,3,c,ink,2);rect(i*73-14,13,28,6,2,ink,null)}
   for(let x of [-w+8,w-8]){rect(x-7,-h,14,2*h,5,"#495966");bolt(x,0,4)}
   line(-w+20,-h+8,w-20,-h+8,milk,3)
 }
 local(0,-h+34);
 rect(-55,-36,89,11,4,"#5b7173",ink,2.7);
 for(const x of [-40,-3]){rect(x,-42,18,15,7,milk,ink,2.8);line(x+6,-32,x+6,-28,ink,1.3)}
 out();
 local(0,type==="cargo"?-12:0,0,type==="skate"?.68:1);
 rect(-32,-13,64,26,7,ink,null);
 path("M-17 0Q-8 -13 7 -2L17 -8V8L7 2Q-5 12 -17 0",milk,null);dot(-9,-1,1.7,ink,null);out()
}
function customWheel(k,a){
 const d=parts[k],c=d.c;
 local(0,0,a,d.r/36);
 dot(0,0,34,k==="jump"?c:"#2b4254",ink,4);
 if(k==="jump"){path("M-27 15Q-3 -10 26 -15M-15 -27Q0 0 13 29",null,milk,4);path("M-26 -6Q-24 -19 -11 -24",null,"white",3)}
 if(k==="nail")for(let i=0;i<12;i++){local(0,0,TAU*i/12);path("M-6 -27L0 -38L6 -27Z",steel,ink,2);out()}
 if(k==="clamp")for(let i=0;i<10;i++){local(0,0,TAU*i/10);rect(-7,-36,14,11,3,"#455c60",ink,2);line(-4,-31,3,-31,c,2);out()}
 if(k==="puck"){dot(0,0,27,c,ink,2);path("M-22 -9Q-17 -21 2 -23",null,"white",4)}
 if(k==="turbo"){
   dot(0,0,29,"#524665",ink,3);
   for(let i=0;i<7;i++){local(0,0,i*TAU/7);path("M0 -6Q-11 -18 4 -28L14 -24Q0 -23 0 -6Z",c,ink,1.4);out()}
 }else if(k!=="jump"){
   dot(0,0,21,c,ink,2);for(let i=0;i<6;i++){local(0,0,TAU*i/6);dot(0,-15,3,ink,null);out()}
 }
 bolt(0,0,9);out()
}
function gunArt(k,d){
 const c=d.c,l=d.len;
 rect(-l,-10,l,20,5,"#8ba4ab");
 rect(-l-5,-17,l*.54+6,33,7,c);
 for(let j=0;j<3;j++)line(-l+7+j*6,-10,-l+4+j*6,-1,ink,2.5);
 if(k==="cap"){rect(-22,-15,25,30,5,c);line(-13,-10,-13,10,milk,4)}
 if(k==="lob"||k==="bomb"){
  path("M-39 -12L-4 -23V23L-39 12Z",c);rect(-8,-25,12,50,4,"#364954");
  if(k==="bomb"){dot(-30,0,13,milk);path("M-30 -7V0L-25 3",null,ink,2)}else{dot(-28,0,9,"#564879",null);dot(-24,-4,2.4,milk,null)}
 }
 if(k==="pepper"||k==="hail"){
   for(let j=-1;j<=1;j++){
     local(-31,0,k==="pepper"?j*.25:0);rect(0,j*10-5,34,10,4,j?steel:c,ink,2.5);rect(24,j*10-5,7,10,2,ink,null);out()
   }
 }
 if(k==="dart"){
   path("M-19 -33Q-42 0 -19 33L-55 0Z",null,ink,3);path("M-20 -33Q4 0 -20 33",null,c,5);path("M-52 -1H-7",null,milk,3);path("M-11 -9L7 0L-11 9Z",c)
 }
 if(k==="coil"||k==="laser"||k==="ice"){
   for(let i=0;i<3;i++)rect(-35+i*9,-16+i,8,32-i*2,3,c,ink,2.5);
   if(k==="ice")path("M-10 0L-7 -19L7 -11L11 2L-4 18Z","#c0f6ff");
   if(k==="laser"){oval(-3,0,10,17,c,ink,3);line(-1,-9,-1,4,milk,3)}
   if(k==="coil"){dot(0,0,12,c);path("M-2 -8L-7 1H0L-3 9L7 -2H0Z",milk,ink,1.7)}
 }
 if(k==="spark"){path("M-25 -7L1 -20V20L-25 7Z",c);rect(-46,-25,17,43,7,hot);path("M-4 1L1 -6L12 0L2 6Z",sun,ink,1.6)}
 if(k==="magnet"){
   dot(-37,0,17,c);dot(-37,0,10,steel);bolt(-37,0);
   path("M-13 -20L5 0L-13 20L-7 0Z",c);
 }
}
function deviceArt(k,d){
 const c=d.c;
 if(k==="shield"){
  path("M-22 -35Q24 -29 9 15Q4 34 -22 37Q-4 3 -22 -35Z",c);
  path("M-13 -25Q11 -12 3 10",null,milk,4);bolt(6,0,6)
 }else if(k==="spring"){
  for(let i=-2;i<=0;i++)line(15*i-16,-13,15*i-2,13,ink,7);
  for(let i=-2;i<=0;i++)line(15*i-16,-13,15*i-2,13,c,3);
  rect(-6,-25,15,50,5,c)
 }else if(k==="thorn"){
  rect(-14,-29,15,58,5,steel);for(let i=-1;i<=1;i++){local(0,i*18);path("M-4 -8L16 0L-4 8Z",c);out()}
 }else if(k==="weight"){
  dot(0,-13,12,steel);dot(0,-13,6,ink);path("M-15 -7H15L23 19H-23Z",c);textAt("kg",0,6,15)
 }else if(k==="boost"||k==="pulse"){
  path("M-25 -12L12 -24V24L-25 12Z",c);rect(-33,-16,17,32,3,steel);oval(10,0,7,24,ink);
  if(k==="pulse")oval(10,0,4,13,c);
  else path("M8 -13L26 -18L21 -6L39 0L16 11L22 15L8 12Z",sun,ink,2)
 }else if(k==="wing"){
  oval(0,0,30,23,c,ink,3);path("M-16 -12Q-6 -19 10 -15",null,milk,4);path("M-29 0L-36 -6V6Z",hot)
 }else if(k==="cooler"||k==="gyro"){
  dot(0,0,21,c);
  if(k==="cooler"){for(let i=0;i<4;i++){local(0,0,PI/2*i);path("M0 0Q-15 -13 -3 -16Q6 -14 0 0Z",ink,null);out()}bolt(0,0,4)}
  else {oval(0,0,8,18,null,ink,2);oval(0,0,18,8,null,ink,2);dot(0,0,5,hot)}
 }else{
  rect(-20,-17,40,34,6,c);
  if(k==="repair")path("M0 -10V10M-10 0H10",null,milk,7);
  if(k==="jack")path("M-9 -10L0 0L-9 10M2 -10L11 0L2 10",null,ink,4);
  if(k==="battery"){rect(19,-7,6,14,2,steel);path("M4 -13L-8 2H0L-3 13L10 -3H2Z",sun,ink,2)}
 }
}
function customHead(k,ext,rot){
 const d=parts[k],c=d.c;
 if(d.group===FAR){gunArt(k,d);return}
 if(d.len>24){line(-ext,0,0,0,ink,13);line(-ext,0,0,0,steel,7)}
 if(d.group===MOD){deviceArt(k,d);return}
 if(k==="mallet"){
   rect(-21,-32,42,64,8,c);rect(-22,-27,44,8,2,steel);rect(-22,19,44,8,2,steel);bolt(0,0,8);
 }else if(k==="mill"){
   local(0,0,rot);for(const s of [1,-1]){local(0,0,0,s,s);path("M0 -8L33 -11L55 -3L45 12L19 7L0 9Z",c);path("M40 -7L49 -3L43 6",null,milk,3);out()}bolt(0,0,11);out()
 }else if(k==="scoop"){
  path("M-25 0Q5 8 -5 -40Q21 -30 10 6Q-5 20 -25 10Z",c)
 }else if(k==="pike"){
  rect(-ext,-12,52,24,4,"#977652");rect(-ext+43,-14,10,28,4,c);path("M-26 -14L14 0L-26 14L-18 0Z",c)
 }else if(k==="drill"){
  path("M-78 -22L14 0L-78 22Z",c);
  for(let j=0;j<5;j++){const x=-74+16*j+(rot*6%16+16)%16,r=max(3,-x*.22);line(x-6,-r,x+5,r,"#305b68",4)}
  rect(-85,-21,15,42,4,steel);
 }else if(k==="mace"){
  for(let i=0;i<9;i++){local(0,0,i*TAU/9);path("M-9 -15L0 -30L9 -15Z",steel);out()}dot(0,0,21,c);bolt(0,0,8)
 }
}
