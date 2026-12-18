"use strict";
function scorched(b,t){
 const {w,h}=frameset[b.type],ratio=b.hp/b.maxHP;
 if(b.broken){
  local(0,0,0,w/98,h/34);
  path("M-98 3L-87 -22L-53 -4L-28 -15L-15 6L-2 -9L16 1L31 -24L59 1L76 -9L93 10L80 30H-83Z","#4b4d50",ink,4);
  path("M-83 9H-36L-22 19L3 5L21 15L57 12L83 18",null,"#c2643b",4);bolt(-63,17);bolt(66,20);out()
 }else if(ratio<.74){
  local(0,0);if(frameset[b.type].profile){hullOutline(frameset[b.type]);g.clip()}
  local(0,0,0,w/98,h/34);
  path("M-64 -31L-48 -16L-64 -3L-48 7L-51 23M-60 -3L-79 -7",null,"#592e21",3.6);
  path("M-62 -32L-46 -16L-61 -3",null,milk,1.6);
  if(ratio<.45){
   path("M18 30L29 13L17 4L32 -11L37 -21M28 14L45 9L56 16L72 3",null,"#402d31",4);
   path("M-29 -14H-11L-14 -4L-4 2L-23 13L-39 6Z","#3f4245",ink,2.2);
   line(-30,0,-20,4,"#f87936",3)
  }
  out();out()
 }
 if(t<b.glued){for(const p of b.parts)if(parts[p.k].r)oval(p.x,p.y,parts[p.k].r,parts[p.k].r,"#8a79d982",milk,2)}
 if(t<b.freeze){for(let x=-w+12;x<w-10;x+=23){local(x,-h,0,.8);path("M-15 7L-3 -24L13 -8L10 8Z","#b0f5ffc4","#479bb8",2);out()}}
 if(t<b.stun){local(32,-h-17);path("M-36 0L-13 -16L-18 2L8 -12L2 6L26 -11",null,"#e3feff",6);out()}
}
function flame(x,y,t,s){
 local(x,y,0,s);
 for(let i=0;i<5;i++){
  const k=(t*2.8+.22*i)%1;
  oval(13*sin(i*4+k),-k*42,11*(1-k)+1,17*(1-k)+1,i%2?"#fc6523e8":"#ffb331df")
 }
 path("M-9 -1Q-3 -6 -2 -22Q12 -6 6 0Z","#ffec9c",null);out()
}
function shotArt(s){
 const c=parts[s.k].c,k=s.k;
 local(s.x,s.y,Math.atan2(s.vy,s.vx));
 if(parts[k].v3){shotV3(s);out();return}
 if(k==="spark"){local(0,0,-PI/2);flame(0,0,s.life,1);out()}
 else if(k==="dart"||k==="magnet"){
   line(-28,0,1,0,ink,6);line(-28,0,1,0,c,3);path("M-5 -7L9 0L-5 7L-1 0Z",c,ink,2)
 }else{
   line(-s.r*2,0,-s.r*.5,0,c+"96",s.r);
   dot(0,0,s.r,k==="bomb"?"#313846":c,ink,2);dot(-1,-s.r*.4,s.r*.28,milk,null);
   if(k==="bomb"){line(0,-10,-6,-19,ink,4);dot(-6,-19,4,sun,null)}
 }
 out()
}
// 根据碰撞事件的时间重绘特效，倒放和跳帧时碎片轨迹仍然一致。
function impactArt(e,age){
 const k=e.kind,c=parts[e.k]?.c||sun;
 if(k==="beam"||k==="rope"){
  if(age>.19)return;
  local(0,0);g.globalAlpha=1-age/.19;line(e.x,e.y,e.ex,e.ey,c,k==="beam"?17:7);
  if(k==="rope")g.setLineDash([4,7]);line(e.x,e.y,e.ex,e.ey,"#fffef4",4);out();return
 }
 if(k==="wave"||k==="blast"||k==="ko"){
   if(age<.44){local(e.x,e.y);g.globalAlpha=1-age/.44;dot(0,0,15+age*380,null,k==="wave"?c:"#fff5b6",8*(1-age/.44));out()}
   if(k!=="wave"&&age<1.1){
    local(e.x,e.y);g.globalAlpha=clamp(1.4-age*1.25,0,1);
    for(let i=0;i<10;i++){
      const x=cos(i*4.9)*(25+age*61),y=sin(i*4.9)*(22+age*53)-age*61;
      dot(x,y,(18+22*age)*(k==="ko"?1.16:.77),age<.19?(i%2?"#ffe057":"#ff7542"):i%2?"#42474de0":"#60616adc",null)
    }
    out()
   }
 }
 if(k==="fix"&&age<.66){textAt("+7",e.x,e.y-35-57*age,24,"#086747")}
 if((k==="muzzle"||k==="splash")&&age<.12){
   local(e.x,e.y,age*19,1-age/.12);path("M0 -25L6 -7L24 0L8 7L0 25L-6 7L-24 0L-7 -6Z",c,milk,3);out()
 }
 if(k==="ko"){
   const t=min(1.32,age),x=clamp(e.x+e.side*(112*t+sin(t*5)*26),78,W-78),y=clamp(e.y-400*t+178*t*t,102,F-57);
   local(x,y,sin(5*t)*.12,.84,.84);dot(0,0,65,"#defeff92","#fffbdc",4);local(10,42,0,.81);feline(e.side,age,false);out();
   path("M-47 -28Q-34 -53 -18 -51",null,"#ffffff",6);out()
 }
 if(!["weapon","wheel","module","chips","ko","blast"].includes(k)||age>1.25)return;
 const seed=e.x*.137+e.y*.29;
 const n=k==="ko"?22:k==="chips"?5:11;
 for(let i=0;i<n;i++){
   let u=sin(seed+i*2.4),v=abs(cos(i*1.7+seed));
   const big=k==="ko"&&i<6;
   const speed=213+360*v;
   const floor=F-(big?10:4);
   let x=e.x+u*(big?360:224)*age;
   const impact=(speed+Math.sqrt(speed*speed+1550*max(0,floor-e.y)))/775;
   let y=e.y-age*speed+387.5*age*age;
   if(age>impact){let t=age-impact;y=floor+min(0,-113*t+390*t*t)}
   local(x,min(floor,y),u*age*14);g.globalAlpha=clamp((1.25-age)*3,0,1);
   if(big){path("M-22 -6L1 -10L19 1L8 13L-15 10Z",e.side===1?sun:aqua);bolt(-8,1,4)}
   else if(i%3===0)bolt(0,0,5);
   else if(i%3===1)path("M-7 -5L9 1L-4 6Z",steel,ink,1.7);
   else {rect(-5,-3,12,6,2,"#687f8a",ink,1.5);line(-6,-4,-6,4,ink,3)}
   out()
 }
}
function aftermath(s,events){
 for(const b of s.bodies){
  if(b.scrap)continue;
  if(b.burn>s.t||b.broken||b.hp/b.maxHP<.2)flame(b.x-29*b.side,b.y-18,s.t,b.broken?1.57:.85)
 }
 for(const sh of s.shots)shotArt(sh);
 for(const e of events)impactArt(e,s.t-e.t)
}
