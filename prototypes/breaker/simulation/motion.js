"use strict";
function shellShapes(type,put){
 const {h,w}=frameset[type];
 if(frameset[type].profile){const d=frameset[type];for(const s of d.dots)put(...s);put(-13,d.roof-26,38);return}
 if(type==="courier"){
   for(let i=-2;i<=2;i++)put(31*i,0,34);
   put(-81,19,15);put(81,19,15);put(-81,-19,15);put(81,-19,15);
 }else{
   const r=min(19,h-2);
   for(let i=0,n=Math.ceil((2*w-2*r)/21);i<=n;i++){
     let x=-w+r+i*(2*w-2*r)/n,top=limits(type,x).top+4;
     const z=min(r,(h-top)/2);
     put(x,h-z,z);put(x,top+z,z);
     if(h-top>z*3)put(x,(h+top)/2,z)
   }
 }
 put(-13,-h-26,38);
}
function makePart(p,id=0){
 const d=parts[p.k];
 return {...p,id,angle:p.a*rad+d.rest,ext:p.k==="fist"?59:d.len||0,rot:0,omega:0,rate:0,slide:0,hp:d.hp,hurt:-4,last:-5,phase:-1,next:(p.k==="laser"?.72:.24),burst:0};
}
function travel(b,k){return b.parts.some(p=>p.k===k)}
function customDrive(p,b,enemy,t,dx){
 const k=p.k;
 if(parts[k].v3)return specialDrive(p,b,t,dx);
 if(k==="mill"||k==="drill"){
  p.omega=k==="mill"?14:25;p.rot+=dt*p.omega;return
 }
 if(k==="mace"){p.rate=-7.6;p.angle+=p.rate*dt;return}
 if(!["mallet","pike","scoop"].includes(k))return;
 const cd={mallet:1.53,pike:1.12,scoop:1.24}[k];
 if(dx<(k==="pike"?440:345)&&t-p.last>cd)p.last=t;
 const phase=t-p.last;
 if(k==="pike"){
   const target=phase>=.10&&phase<=.29?168:98;
   p.slide=clamp((target-p.ext)/dt,-242,1230);p.ext+=p.slide*dt;
 }else{
   const target=(k==="mallet"?(phase<.16?-1.69:phase<.44?.51:-1.05):(phase<.11?.16:phase<.34?-1.49:.16))+p.a*rad;
   p.rate=clamp((target-p.angle)/dt,-(k==="mallet"?2.8:9.6),k==="mallet"?8.8:3.8);
   p.angle+=p.rate*dt
 }
}
function extraShapes(p,put){
 const k=p.k,d=parts[k],a=p.angle,u=cos(a),v=sin(a),l=p.ext;
 function arm(r,y,size,power=0){
   const dx=u*r-v*y,dy=v*r+u*y;
   put(p.x+dx,p.y+dy,size,p,-dy*p.rate+u*p.slide,dx*p.rate+v*p.slide,p.rate,power)
 }
 if(d.group===FAR){
   arm(16,0,16);arm(l*.59,0,13);arm(l-6,0,12);return
 }
 if(d.group===MOD){
   if(k==="shield"||k==="thorn"||k==="spring"){
     for(let i=-1;i<=1;i++)arm(l-abs(i)*(k==="shield"?8:0),i*(d.size-12),13,k==="thorn"?.94:0);
     arm(11,0,10)
   }else{arm(l,0,d.size);if(k==="wing")arm(l-14,0,20)}
   return
 }
 if(d.v3)return edgeShape(p,arm);
 arm(14,0,10);
 for(let i=34;i<l-9;i+=19)arm(i,0,k==="drill"?(.20*(108-i)+6):8,k==="drill"?.92:.09);
 if(k==="mill"){
   for(let i=-2;i<=2;i++){
     const rx=cos(p.rot)*i*22,ry=sin(p.rot)*i*22;
     put(p.x+u*l+rx,p.y+v*l+ry,12,p,-ry*p.omega,rx*p.omega,p.omega,1.05);
   }
 }else if(k==="mallet"){
   for(let i=-1;i<=1;i++)arm(l,i*16,19,p.rate>0?1.82:.28)
 }else if(k==="scoop"){
   arm(l,-2,12,.41);arm(l+4,-17,11,.86);arm(l-2,-32,8,1.06)
 }else arm(l,0,d.size,k==="mace"?1.05:k==="pike"?(p.slide>0?1.65:.3):1.38)
}
function scrapShapes(k,put){
 const d=parts[k];
 if(k==="mill"){for(let i=-2;i<=2;i++)put(i*21,0,12);return}
 put(0,0,min(d.size,29));if(k==="scoop")put(1,-24,11);
 for(let j=18;j<d.len;j+=20)put(-j,0,d.group===FAR?13:9)
}
