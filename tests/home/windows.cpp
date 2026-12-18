#include "Home.hpp"
#include "HomeLayout.hpp"
#include "CatPhysics.hpp"
#include <cassert>
#include <iostream>
using namespace coolcat;
static void homeWindows() {
    using namespace home;
    for(home::Size screen:{home::Size{800,560},home::Size{1366,728},home::Size{1920,1040},home::Size{2560,1400},home::Size{3840,2080}})
    for(double dpi:{1.,1.25,1.5,1.75,2.}) {
        for(home::Size design:{room,shop}) {
            auto size=clientSize(design,screen,dpi);
            assert(size.width<=screen.width && size.height<=screen.height);
            assert(size.width>0 && size.height>0);
            assert(std::abs(double(size.width)/size.height-double(design.width)/design.height)<.005);
            assert(logical(-1,size.width,design.width)<0);
            assert(logical(size.width,size.width,design.width)==design.width);
        }
        auto size=clientSize(room,screen,dpi);
        auto x=[&](int n){ return logical(int(std::lround(n*size.width/double(room.width))),size.width,room.width); };
        auto y=[&](int n){ return logical(int(std::lround(n*size.height/double(room.height))),size.height,room.height); };
        assert(roomButton(x(390),y(16))==RoomButton::photo);
        assert(roomButton(x(464),y(16))==RoomButton::market);
        assert(roomButton(x(417),y(16))==RoomButton::none);
        assert(roomButton(x(50),y(12))==RoomButton::none);
        assert(roomButton(x(464),y(360))==RoomButton::none);
        for(int i=0;i<12;i++) {
            int cx=x(43+i%6*86),cy=y(185+i/6*90);
            assert(roomButton(cx,cy)==RoomButton::none);
            assert((cy-140)/90*6+cx/86==i);
        }
    }
    auto market=clientSize(shop,{1920,1040},1.);
    assert(market.width>=1030 && market.height>=758);
    assert(clientSize(shop,{2560,1400},1.5).width>market.width);
    std::cout<<"Window layout passed: 25 screen/DPI combinations, 12 slots, room buttons and blank areas\n";
}
static void repeatedMeals() {
    CatPhysics cat;
    ScriptedFrameInput idle{};
    for(int i=1;i<=9;i++){
        cat.feed();
        assert(cat.feedAge && !cat.feedRefuseAge);
        cat.feed();
        for(int frame=0;frame<270;frame++){
            idle.now+=1.0/60;
            cat.step(1.f/60,Rect{},idle);
        }
        assert(!cat.feedAge && cat.mealsToday()==i);
    }
}
int main() {
    homeWindows();
    repeatedMeals();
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
