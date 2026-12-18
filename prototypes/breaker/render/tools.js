"use strict";
function wheelV3(k,a){
 const d=parts[k],c=d.c;
 local(0,0,a,d.r/36);dot(0,0,34,k==="coin"?sun:"#314855",ink,4);
 if(k==="coin"){
  dot(0,0,26,c,ink,2);starBadge(0,0,21,milk);
  for(let i=0;i<16;i++){local(0,0,i*TAU/16);line(0,-28,0,-31,milk,2);out()}
  out();return;
 }
 for(let i=0;i<12;i++){
   local(0,0,TAU*i/12);
   if(k==="snow")path("M-8 -34L0 -22L8 -34",null,milk,3.1);
   else if(k==="thornRoll")path("M-8 -24L-4 -38L8 -25Z",c,ink,2);
   else if(k==="drum")rect(-7,-36,14,12,3,"#78615a",ink,2.4);
   else line(-2,-29,1,-31,c,2.6);
   out()
 }
 dot(0,0,23,c,ink,3);
 if(k==="shielded"){path("M-16 -12L0 -16L16 -12Q17 7 0 18Q-17 7 -16 -12Z","#597285");path("M0 -11V13",null,milk,2.8)}
 if(k==="brake"){dot(0,0,18,steel,ink,2);rect(4,-15,14,30,5,hot);line(-8,-11,-8,10,ink,4)}
 if(k==="rescue")path("M-6 -15H6V-6H15V6H6V15H-6V6H-15V-6H-6Z",milk,ink,2.4);
 if(k==="drum"){dot(0,0,15,"#98513b");for(let i=0;i<6;i++){local(0,0,TAU*i/6);dot(0,18,2,milk,null);out()}}
 if(k==="flywheel"||k==="snow")for(let i=0;i<6;i++){local(0,0,TAU*i/6);path(k==="snow"?"M0 0V-18M-5 -13L0 -9L5 -13":"M-6 -3Q-18 -12 -7 -20L0 -21L0 -3Z",k==="snow"?null:ink,ink,2.4);out()}
 if(!["rescue","shielded","brake"].includes(k))bolt(0,0,7);
 out()
}
function toolV3(k,l,z){
 const d=parts[k],c=d.c,grey="#4b6772";
 const tip=k==="claw"?-30:0;
 line(-l,0,tip,0,ink,15);line(-l,0,tip,0,steel,8);
 if(d.group===FAR){
   rect(-l-3,-16,l*.63,32,9,c);
   rect(-l+9,-10,l*.56,20,4,grey,ink,2.5);
   for(let i=0;i<3;i++)line(-l+11+i*6,6,-l+14+i*6,-5,milk,2);
   switch(k){
    case "fish":path("M-44 0Q-24 -24 -3 -13L3 0L-3 13Q-24 24 -44 0Z",c);dot(-13,-7,4,milk);line(-6,3,1,3,ink,3);path("M-34 -9L-43 -21L-16 -15Z",sun);break;
    case "fan":path("M-31 0L-3 -25Q16 0 -3 25Z",c);for(let i=-1;i<=1;i++)line(-30,0,1,i*13,milk,2.7);break;
    case "split":rect(-36,-14,37,28,3,hot);for(let x=-30;x<-3;x+=11)line(x,-11,x+7,11,sun,5);path("M-2 -17L12 0L-2 17Z",sun);break;
    case "boomer":path("M-22 -22L-9 -20L6 0L-9 20L-22 22L-12 0Z",c);line(-13,-15,-7,-9,milk,3);line(-13,15,-7,9,milk,3);break;
    case "tar":rect(-42,-19,31,38,8,"#d6d2ff");rect(-38,-14,21,28,5,c,null);path("M-10 -9L6 0L-10 9Z",milk);rect(-16,-13,8,26,3,hot);break;
    case "water":rect(-34,-9,36,18,4,c);rect(-12,-16,12,32,4,steel);line(-28,-3,-18,-3,milk,3);break;
    case "rock":path("M-44 -17L-15 -20L1 -13V14L-21 20L-44 12Z",c);path("M-32 -17L-17 -4L-25 18M-17 -4L-1 2",null,grey,3);break;
    case "siphon":rect(-54,-12,40,24,3,"#dbf6f4");rect(-50,-8,24,16,2,c,null);line(-14,0,4,0,milk,3);rect(-20,-15,7,30,2,c);break;
    case "echo":path("M-32 -8Q-17 -8 0 -24V24Q-17 8 -32 8Z",c);oval(-1,0,7,23,grey,ink,3);oval(1,0,3,13,milk);break;
    case "ember":for(let i of [-1,1,0]){local(i?-9:-1,12*i);rect(-31,-7,32,14,4,c);rect(-7,-8,8,16,2,sun,ink,2);out()}break;
    case "pin":rect(-53,-9,53,18,5,c);rect(-12,-11,14,22,3,grey);path("M-54 -11V-17H-21V-11",null,ink,4);for(let i of [-1,1])line(-46,i*17,-31,i*17,hot,4);break;
    case "gust":for(let i=0;i<3;i++){const a=11+i*5;rect(-35+i*12,-a,11,a*2,5,c);line(-30+i*12,-a+4,-30+i*12,-a+10,milk,2)}break;
   }
   return
 }
 switch(k){
 case "claw":
  for(const s of [1,-1]){local(-30,0,(-.62+z*.42)*s,1,s);path("M-8 3Q8 -34 52 4L42 10L36 3L26 9L26 2Q15 2 0 11Z",c);path("M5 -5Q13 -12 28 -6",null,milk,3);out()}
  bolt(-32,0,10);break;
 case "hammer":rect(-l,-14,32,28,5,grey);rect(-17,-12,20,24,4,sun);rect(-6,-23,20,46,4,c);for(let i=-1;i<=1;i++)line(-2,i*13+3,9,i*13-3,ink,4);break;
 case "flail":for(let i=-l+12;i<-14;i+=14)oval(i,0,8,5,grey,ink,2);
  dot(0,0,21,c);for(let i=0;i<6;i++){local(0,0,i*TAU/6);path("M-6 -17L0 -27L6 -17Z",milk,ink,2);out()}bolt(0,0,9);break;
 case "buzz":
  rect(-l,-14,l+11,28,14,c,ink,5);rect(-l+10,-7,l-8,14,7,steel);
  for(let s of [-1,1])for(let i=0;i<9;i++){local(-l+9+i*11+sin(z)*s*4,13*s,0,s,s);path("M-4 0L-1 6L6 0Z",milk,ink,2);out()}
  bolt(-7,0);break;
 case "whisk":rect(-l,-11,38,22,6,c);
  for(let i=0;i<3;i++)oval(-11,0,31,3+abs(cos(z+i*PI/3))*17,null,i?ink:c,3);break;
 case "shovel":path("M-24 -28H-9L20 26H-12L-4 14Z",c);path("M-10 16L13 15L20 26H-12Z",milk);bolt(-11,-12);break;
 case "scythe":path("M-17 -12Q39 -7 -29 42Q-7 16 -19 5Z",c);path("M-16 -5Q12 -1 -8 21",null,milk,3);bolt(-13,0);break;
 case "prod":rect(-34,-15,21,30,4,c);for(const s of [-1,1]){line(-14,10*s,5,10*s,ink,7);dot(6,10*s,5,sun,ink,2)}path("M4 -9L11 -2L2 1L7 11",null,c,4);break;
 case "stamp":rect(-19,-22,36,34,13,c);rect(-28,0,56,16,5,hot);rect(-27,11,54,9,2,milk);dot(-1,-10,5,sun);break;
 case "meteor":path("M-19 -4L-40 -22L-12 -18L-20 -33L9 -23L19 -8L-26 17L-38 9Z",hot);dot(0,0,23,c);starBadge(0,0,16,sun);break;
 case "prop":
  for(let s of [-1,1]){local(0,0,0,1,s);oval(0,16*abs(cos(z))+5,6,16*abs(cos(z))+3,c,ink,3);out()}
  rect(-21,-12,24,24,8,grey);bolt(0,0,9);break;
 case "anchor":path("M-19 -4H9L-1 -17L-9 -12L-6 -28L11 -24L4 -21Q32 0 4 21L11 24L-6 28L-9 12L-1 17L9 4H-19Z",c);bolt(-19,0,8);break;
 case "reflect":path("M-15 -27L9 -20L16 0L9 20L-15 27Z",milk);path("M-9 -20L4 -15L10 0L4 15L-9 20Z",c,ink,2);path("M-6 8L6 -4M-6 -1L3 -10",null,"white",2.6);break;
 case "radar":path("M5 -26V26Q-34 0 5 -26Z",c);line(-12,0,13,0,ink,4);dot(14,0,6,sun);path("M19 -14Q32 0 19 14",null,grey,3);break;
 case "spray":rect(-16,-20,29,40,9,c);rect(-16,-10,29,17,1,milk);path("M1 9Q-8 6 -1 -5L1 0L5 -6Q13 6 1 9Z",hot,null);path("M-6 21H10L16 12",null,ink,5);break;
 case "stitch":rect(-22,11,44,8,2,c);path("M-20 10V-15Q-20 -21 -11 -21H17V-4H4V-10H-5V10Z",c);line(11,-4,11,9,ink,2);bolt(-13,-12,5);break;
 case "ramjet":rect(-34,-14,40,28,9,c);rect(-4,-19,12,38,3,grey);path("M-22 -8L-13 0L-22 8",null,milk,4);break;
 case "shock":rect(-18,-16,9,32,2,grey);rect(10,-16,9,32,2,grey);for(let i=0;i<3;i++)line(-10+7*i,-13,-5+7*i,13,c,4);break;
 case "winch":dot(0,0,21,c);dot(0,0,13,grey);path("M-1 0Q-15 -9 1 -11T15 0V21",null,milk,3);bolt(0,0,5);break;
 case "parasol":
  path("M-51 0L-1 -30M-51 0L-1 30",null,ink,2);path("M-6 -31Q32 0 -6 31Q-13 19 -6 11Q-13 0 -6 -11Q-13 -19 -6 -31Z",c);
  path("M-6 -11Q25 0 -6 11Q-13 0 -6 -11Z",milk,ink,2);break;
 case "charger":rect(-19,-18,36,36,7,c);for(let i=0;i<2;i++)path(i===0?"M-9 -7L0 0L-9 7":"M1 -7L10 0L1 7",null,ink,4);break;
 case "fuse":rect(-19,-16,37,32,6,c);rect(17,-6,6,12,2,steel);path("M0 -10Q-10 -20 -11 -4L0 10L11 -4Q10 -20 0 -10Z",hot,ink,2);break;
 }
}
function shotV3(s){
 const k=s.k,c=parts[k].c;
 line(-24,0,-3,0,c+"9c",6);
 if(k==="fish"){path("M-8 -3L-17 -10V10L-8 3Q4 17 16 0Q4 -17 -8 -3Z",c,ink,2);dot(5,-2,2,ink,null)}
 else if(k==="boomer"){local(0,0,s.life*20);path("M-9 -15L-2 -16L11 0L-2 16L-9 15L1 0Z",c,ink,2);out()}
 else if(k==="pin"||k==="siphon"){line(-18,0,8,0,ink,5);line(-18,0,8,0,c,2);rect(-18,-6,6,12,2,c,ink,2)}
 else if(k==="echo"||k==="gust"){local(0,0,k==="gust"?s.life*25:0);for(let i=0;i<3;i++){g.beginPath();g.arc(-5*i,0,s.r-i*2,-1.5,1.5);paint(null,c,3)}out()}
 else if(k==="ember") {path("M-23 -6L-9 -4L-13 -10Q20 0 0 8L-23 4L-12 1Z",hot,ink,1.7);dot(0,0,5,sun,null)}
 else if(k==="rock"){local(0,0,s.life*7);path("M-16 1L-9 -14L5 -17L16 -3L11 15L-8 15Z",c);line(-8,-7,2,-11,milk,3);out()}
 else if(k==="split")starBadge(0,0,s.r,c);
 else {dot(0,0,s.r,c,ink,2);dot(2,-2,2,milk,null)}
}
