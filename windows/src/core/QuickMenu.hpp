#pragma once
#include <array>
#include <vector>
namespace coolcat {
// Same logical coordinates and ordering as QuickMenu in ArcadeDock.swift.
// Hit testing and painting deliberately use the same rectangles.
struct QuickLayout {
    enum Slot { feed,focus,timer,go,settings,room,store,garage,ticket };
    struct Tile { int slot,x,y,w,h; };
    std::vector<Tile> tiles;
    int height;
    QuickLayout(bool lottery,bool visit,bool nest,bool shop,bool breaker) {
        int y=51;
        if(lottery) { tiles.push_back({ticket,13,y,256,56}); y+=65; }
        std::vector<int> keys;
        if(visit) keys.push_back(go);
        if(nest) keys.push_back(room);
        if(shop) keys.push_back(store);
        if(breaker) keys.push_back(garage);
        int count=int(keys.size());
        for(int i=0;i<count;++i)
            tiles.push_back({keys[i],13+132*(i%2),y+i/2*45,i==count-1 && i%2==0?256:124,37});
        y+=(count+1)/2*45+(count?6:0);
        tiles.push_back({feed,13,y,93,37});
        tiles.push_back({focus,114,y,108,37});
        tiles.push_back({timer,226,y,43,37});
        tiles.push_back({settings,13,y+45,256,37});
        height=y+100;
    }
    int hit(float x,float y) const {
        for(auto& t:tiles) if(x>=t.x && x<t.x+t.w && y>=t.y && y<t.y+t.h) return t.slot;
        return -1;
    }
};
}
