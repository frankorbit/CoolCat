#include "Home.hpp"
#include <cassert>
#include <iostream>
using namespace coolcat;
int main() {
    int64_t t=1790000000;
    home::State guest;
    for(int d=0;d<120;d++,t+=86400) {
        for(auto k:{"open","care","care","play","tend","caught","catch","catch"}) guest.activity(k,t);
        assert(guest.n("earned")==24);
    }
    assert(guest.n("balance")==3372 && !guest.n("stamps"));
    for(auto& g:home::catalog) {
        if(g.price && g.id!="shelf") assert(guest.order("buy",g.id,t));
        if(g.upgrade) assert(guest.order("buy","up."+g.id,t));
    }
    assert(guest.n("balance")==84 && !guest.order("buy","up.tank",t));
    for(int i=0;i<7;i++) guest.landFish(1,t);
    assert(cloudjson::array(guest.data,"tank").size()==5 && guest.n("spares")==2);
    assert(guest.convertFish() && guest.convertFish() && !guest.convertFish());
    assert(guest.trip(t-700,"board") && guest.trip(t) && guest.fold(t));
    assert(guest.order("use","bubbles",t) && guest.order("use","bubbles",t));
    assert(guest.n("bubbles")==t+3600);
    assert(guest.trip(t) && !guest.trip(t+599) && guest.trip(t+600));
    assert(guest.order("use","bouquet",t));
    auto photo=cloudjson::uuid();
    guest.data.set("photos",Json::Array{photo});
    assert(guest.order("print",photo,t) && !guest.order("print",photo,t));
    home::State user(1), restored(1);
    assert(guest.price("fish","1")==-1 && user.price("fish","4")==-1);
    user.data.set("bought",2);
    assert(user.price("fish","1")==8 && user.price("fish","2")==-1);
    user.stock("board");
    user.data.set("balance",12).set("craftVersion",1);
    assert(user.order("use","paper",t) && user.n("board")==1);
    assert(restored.restore(*user.data.dump()) && !guest.restore(*user.data.dump()));
    auto id=cloudjson::text(restored.queue().front(),"event");
    assert(!restored.settle(id,Json{},t));
    auto reply=Json::object().set("receipt",Json::object()).set("wallet",Json::object().set("items",Json::array()).set("balance",9).set("seq",1));
    assert(restored.settle(id,reply,t) && !restored.settle(id,reply,t));
    assert(restored.n("balance")==9 && restored.n("paper") && restored.n("board")==0);
    assert(user.settle(id,Json::object().set("declined",true),t) && user.n("board")==1);
    assert(!guest.restore("invalid"));
    std::cout<<"Windows home passed: growth, materials, ownership, snapshots and durable orders\n";
}
