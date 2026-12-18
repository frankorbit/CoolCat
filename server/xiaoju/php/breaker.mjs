// Private CLI only. Load precisely the same physics scripts as the two webviews.
import {readFileSync,existsSync} from 'node:fs';
import {runInContext,createContext} from 'node:vm';
import {randomInt} from 'node:crypto';
const installed=new URL('./breaker/',import.meta.url);
const root=existsSync(installed)?installed:new URL('../../../prototypes/breaker/',import.meta.url);
const context=createContext();
for(const [,path] of readFileSync(new URL('index.html',root),'utf8').matchAll(/<script src="(simulation\/[^"]+)">/g))
  runInContext(readFileSync(new URL(path,root),'utf8'),context,{filename:path});
const {eligibility,officialRound,parts,frameset,LIMIT,fit}=runInContext('({eligibility,officialRound,parts,frameset,LIMIT,fit})',context);
function validate({kit,hull}) {
 if(typeof hull!=='string'||!Object.hasOwn(frameset,hull)||!Array.isArray(kit)||!kit.length||kit.length>LIMIT) throw Error();
 const items=kit.map(({k,x,y,a})=>{
   if(typeof k!=='string'||!Object.hasOwn(parts,k)||![x,y,a].every(Number.isInteger)||Math.abs(a)>180) throw Error();
   const placed=fit({x,y},hull);
   if(x!==placed.x||y!==placed.y) throw Error();
   return {k,x,y,a};
 });
 if(!eligibility(items,hull).ok) throw Error();
 return {kit:items,hull};
}
try {
 const cars=JSON.parse(readFileSync(0,'utf8')).map(validate);
 const out={cars};
 if(cars.length===2) {
   const grid=randomInt(0,12001)/1000;
   const race=officialRound(cars,grid);
   while(!race.done && race.step<3500) race.update();
   if(!race.done||!race.cars.every(b=>Number.isFinite(b.hp))) throw Error();
   out.result={grid,win:race.winner,reason:race.reason,seconds:race.t};
 }
 process.stdout.write(JSON.stringify(out));
} catch { process.stdout.write('{"invalid":true}'); }
