"use strict";
const LIMIT=12, FRIEND=-1;
const frameset={
 courier:{n:"快递箱",m:11,hp:130,w:98,h:34,c:"#f6af43",tip:"标准底盘 · 轻巧"},
 skate:{n:"长板车",m:9,hp:108,w:129,h:22,c:"#ef8154",tip:"长轴低台 · 抗掀翻"},
 kettle:{n:"珐琅锅",m:16,hp:186,w:85,h:49,c:"#8db9e6",tip:"厚壁短车 · 耐冲撞"},
 wedge:{n:"斜角尺",m:12,hp:135,w:117,h:35,c:"#91ce76",tip:"低鼻斜坡 · 挑车"},
 can:{n:"汽水罐",m:7,hp:88,w:65,h:39,c:"#ef6c7c",tip:"超轻短轴 · 易起跳"},
 cargo:{n:"工具柜",m:19,hp:214,w:124,h:45,c:"#a399eb",tip:"宽体重装 · 高耐久"}
};
const WHEELS="车轮",EDGE="近战",FAR="远程",MOD="装置",HULL="车身";
for(const [k,d] of Object.entries(parts))d.group=d.r?WHEELS:EDGE;
for(const [k,n,tip,r,m,hp,speed,grip,c] of [
 ["puck","滑冰轮","低摩擦 · 漂移",20,.88,31,638,.28,"#92ebff"],
 ["clamp","磁胶轮","咬地 · 高扭矩",31,2.4,68,236,2.35,"#96e278"],
 ["jump","弹力球","落地强回弹",40,1.55,53,311,.84,"#ec8fcb"],
 ["nail","钉盘轮","接触扎伤",44,2.9,62,304,1.27,"#fb8863"],
 ["turbo","涡轮圈","周期加速",33,1.8,47,382,1.22,"#ab94fd"]
])parts[k]={group:WHEELS,n,tip,r,m,hp,speed,grip,c};
for(const [k,n,tip,m,hp,len,size,c] of [
 ["mallet","木槌","慢蓄力 · 重砸",4.3,80,87,28,"#de9058"],
 ["drill","螺旋钻","前刺 · 破甲",2.7,60,99,14,"#67c9db"],
 ["mace","星头棒","整圈抡击",3.6,66,91,26,"#a898ed"],
 ["pike","伸缩矛","长距突刺",2.3,46,98,12,"#fac960"],
 ["scoop","反勾爪","上勾 · 拉回",2.4,60,88,27,"#65ceb0"],
 ["mill","风车刃","双头反转",3.5,64,64,54,"#ff816b"]
])parts[k]={group:EDGE,n,tip,m,hp,len,size,c,custom:true};
for(const [k,n,tip,c,cool,vel,gravity,damage,push,radius,len] of [
 ["cap","瓶盖炮","直射连发","#ee8746",.52,850,32,10,630,8,65],
 ["lob","墨水弹","抛射 · 溅射","#b49df0",1.68,510,588,26,1400,14,63],
 ["pepper","豆豆散射","近距扇射","#f5bf55",1.03,678,120,6,390,6,54],
 ["skip","跳跳糖","触地弹跳","#eb82b2",1.18,640,590,19,1230,12,54],
 ["dart","长尾箭","重创配件","#9dd776",1.36,1160,64,24,450,6,84],
 ["coil","电弧笔","近距停机","#7fd7f2",1.78,1100,0,12,150,6,57],
 ["ice","冰棒枪","冻结驱动","#a3ecff",1.6,660,44,9,480,11,62],
 ["laser","聚光镜","充能光束","#ff7275",1.96,1,0,34,1410,5,59],
 ["spark","喷火嘴","持续灼烧","#ff9a42",.23,600,-58,4,90,14,49],
 ["magnet","回收绳","命中拖拽","#51c8a1",1.65,905,82,14,-3740,9,72],
 ["bomb","闹钟雷","落地延时炸","#e6ad63",2.19,376,535,34,2200,15,47],
 ["hail","三连珠","三发点射","#88aaf9",1.45,818,45,9,540,7,68]
])parts[k]={group:FAR,n,tip,c,cool,vel,gravity,damage,push,radius,len,custom:true,size:17,hp:42+Math.round(cool*6),m:1.32+len/77};
for(const [k,n,tip,c,m,hp,len,size] of [
 ["shield","锅盖盾","阻挡 · 减震","#87bfd6",3.3,123,37,33],
 ["spring","弹簧垫","接触反弹","#f7c04c",1.9,61,56,24],
 ["thorn","刺猬板","反伤外壳","#ed805c",2.6,92,36,26],
 ["weight","砝码","加重压舱","#96a7b4",7.8,108,20,22],
 ["boost","吹风机","脉冲推力","#f98453",2.3,51,34,22],
 ["wing","氦气囊","持续升力","#f697af",.7,28,54,26],
 ["gyro","陀螺仪","抑制翻滚","#86d4ba",2.6,56,18,19],
 ["repair","补丁盒","修补车身","#8cd79d",2.2,43,24,20],
 ["pulse","低音喇叭","震退近敌","#bf9ce7",2.6,57,42,25],
 ["cooler","风冷机","缩短装填","#89e1e9",2.1,51,17,20],
 ["jack","弹射座","倒地自救","#ffcd66",2.2,62,28,18],
 ["battery","蓄电池","超频车轮","#a8e369",2.1,51,21,19]
])parts[k]={group:MOD,n,tip,c,m,hp,len,size,custom:true};
for(const [k,d] of Object.entries(parts)){
 d.size??=d.r||({saw:43,axe:35,fist:25,fork:11})[k];
 d.rest=({axe:-.98,fork:.155,mallet:-1.05,scoop:.16})[k]||0;
 d.defaultA=({wing:-90,boost:180,lob:-31,bomb:-26,skip:12,jack:90})[k]||0;
}
blueprints.push(
 {name:"墨迹空投",body:"skate",tip:"长板承载抛射墨水弹。尝试用矮底盘冲到炮口下方。",kit:[["clamp",-95,25],["mini",88,31],["lob",57,-20,-33],["cap",108,0],["boost",-107,-7,180]]},
 {name:"回旋茶壶",body:"kettle",tip:"掀开外侧盾牌，它的铁锤就失去了掩护。",kit:[["big",-57,46],["tire",52,53],["mallet",63,-39],["shield",79,12],["repair",-64,-31,180]]},
 {name:"碎冰快艇",body:"wedge",tip:"冰弹拖慢车轮，伸缩矛负责近身。",kit:[["turbo",-90,38],["puck",82,39],["ice",40,-19],["pike",94,16],["gyro",-65,-21,180]]},
 {name:"气球邮差",body:"can",tip:"靠气囊卸载重量，落地后会反弹。",kit:[["jump",-40,39],["jump",42,39],["wing",-58,-34,-114],["hail",55,-10],["jack",-4,35,90]]},
 {name:"重工要塞",body:"cargo",tip:"重型车柜能吸收正面撞击，当心它的蓄力光束。",kit:[["clamp",-97,47],["nail",89,45],["laser",73,-35],["spring",114,9],["cooler",-54,0,175],["weight",-31,34,70]]},
 {name:"废铁回收站",body:"courier",tip:"先用回收绳拉近，再用弹簧拳打退。",kit:[["tire",-78,38],["clamp",59,38],["fist",86,12],["magnet",63,-28],["thorn",-88,-15,180]]},
 {name:"风车马戏团",body:"skate",tip:"风车刃开路，摆斧跟进。先打掉它的前轮。",kit:[["big",-96,22],["big",94,25],["mill",116,-12],["axe",-103,-15,0],["boost",-46,8,175]]},
 {name:"舞台音响",body:"cargo",tip:"喇叭推开近敌，电弧笔干扰电机。",kit:[["nail",-90,46],["turbo",84,46],["pulse",115,10],["coil",85,-34],["pepper",43,-41,-14],["battery",-94,-21,180]]},
 {name:"烤栗子摊",body:"kettle",tip:"定时雷和短焰封住车头，绕到身后试试。",kit:[["clamp",-53,50],["big",56,43],["spark",75,-5],["bomb",44,-40,-24],["scoop",76,37]]},
 {name:"反弹狙击手",body:"wedge",tip:"一个瞄准轮子，一个瞄准武器。",kit:[["turbo",-85,36],["tire",67,34],["skip",82,11,10],["dart",47,-17,1],["jack",-38,29,90]]}
);
for(const b of blueprints)b.body??="courier";
function limits(type,x){
 const h=frameset[type];
 if(h.profile){const [a,b]=sectionAt(h,x);return {top:Math.round(a)-4,bottom:Math.round(b)+10}}
 let top=-h.h-4;
 if(type==="wedge"&&x>28)top+=Math.round(46*clamp((x-28)/(h.w-28),0,1));
 return {top,bottom:h.h+10};
}
function fit(p,type){
 const w=frameset[type].w,x=clamp(Math.round(p.x),-w,w),l=limits(type,x);
 return {...p,x:x+0,y:clamp(Math.round(p.y),l.top,l.bottom)+0}
}
