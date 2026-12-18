// The real C++ scheduler and worker, with an in-memory server. No user accounts.
#include "CloudVisitClient.hpp"
#include <cassert>
#include <iostream>
using namespace coolcat;

int main() {
    std::atomic<int> polls{0};
    std::atomic<bool> limited{false};
    std::string phase;
    CloudVisitClient client([&](auto path,auto body,auto) {
        using R = CloudVisitClient::Response;
        assert(path=="poll");
        ++polls;
        if (limited) return R{429,"error code: 1027",""};
        const auto request=Json::parse(body).value();
        Json match=Json::object().set("phase",phase);
        Json state=Json::object().set("now",1000+polls.load()).set("matches",Json::Array{match});
        if (phase=="carOpen")
            state.set("breaker",Json::object().set("matches",Json::Array{match}));
        if (request.find("standingsSince")) state.set("reuseStandings",true);
        else state.set("leaders",Json::Array{Json::object().set("name","猫")});
        auto data=Json::object().set("battle",state).set("events",Json::Array{})
            .set("user",Json::object().set("id",1)).set("peopleStamp","same");
        if (cloudjson::text(request,"peopleStamp")=="same") data.set("reusePeople",true);
        else data.set("friends",Json::Array{Json::object().set("id",2).set("status","accepted").set("online",true)});
        return R{200,data.dump().value(),""};
    });
    client.battleCard=[](Json& j){j.set("battleVersion",2);};
    auto run=[&](double duration) {
        auto end=cloudjson::clock()+duration;
        do {
            client.pump();
            std::this_thread::sleep_for(std::chrono::milliseconds(10));
        } while(cloudjson::clock()<end);
    };
    run(0.1);
    assert(polls==0);
    client.restore("test");
    client.configure(true,"test-device","猫","open",7);
    run(4.0);
    assert(polls==1 && client.connected);
    for (auto p:{"invite","sealed","carOpen","idle"}) {
        phase=p;
        const int start=polls;
        client.refresh();
        run(2.4);
        const int expected=phase=="invite" ? 2 : phase=="idle" ? 1 : 3;
        std::cout << phase << " polls in 2.4s including immediate refresh: " << polls-start << std::endl;
        assert(polls-start==expected);
        assert(client.friends.size()==1 && cloudjson::array(client.battle,"leaders").size()==1);
    }
    auto link=client.connect(2);
    int start=polls;
    run(1.5);
    assert(polls-start==2);
    limited=true;
    client.refresh();
    run(0.3);
    assert(!client.connected && client.loggedIn);
    start=polls;
    client.refreshSocial();
    run(1.2);
    assert(polls==start);
    std::cout << "PASS: relay accelerates and daily quota suppresses even urgent polls" << std::endl;
}
