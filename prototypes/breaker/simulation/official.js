"use strict";
// Local training keeps the V5 starting positions. Official races share a
// small, symmetric grid offset that stays private until betting closes.
function officialRound(cars,grid) {
 const [a,b]=cars;
 const race=new Round(a.kit,b.kit,a.hull,b.hull,true);
 for(const body of race.cars) body.x+=body.side*grid;
 return race;
}
