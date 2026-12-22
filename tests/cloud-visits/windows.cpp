// Exercises the same portable C++ client and protocol used by the Win32 application.
// curl replaces only WinHTTP for macOS-hosted integration tests. No production credentials.
#include "CloudVisitClient.hpp"
#include "RankedArena.hpp"
#include "Home.hpp"
#include "Lottery.hpp"
#include "VisitProtocol.hpp"
#include <curl/curl.h>
#include <atomic>
#include <iostream>
#include <cstdlib>
using namespace coolcat;
static void check(bool condition, const std::string& message) {
    if (!condition) {
        std::cerr << "FAIL: " << message << std::endl;
        std::exit(1);
    }
}
static size_t writeBody(char* p, size_t a, size_t b, void* out) {
    static_cast<std::string*>(out)->append(p, a * b);
    return a * b;
}
static CloudVisitClient::HTTP transport(const std::string& base) {
    return [base](const std::string& path, const std::string& body, const std::string& token) {
        CloudVisitClient::Response out;
        auto c = curl_easy_init();
        check(c, "curl init");
        auto url = base + "/api/cat/" + path;
        curl_slist* headers = nullptr;
        headers = curl_slist_append(headers, "Content-Type: application/json");
        headers = curl_slist_append(headers, "X-Chat-Request: 1");
        if (!token.empty()) headers = curl_slist_append(headers, ("Authorization: Bearer " + token).c_str());
        curl_easy_setopt(c, CURLOPT_URL, url.c_str());
        curl_easy_setopt(c, CURLOPT_HTTPHEADER, headers);
        curl_easy_setopt(c, CURLOPT_POSTFIELDS, body.data());
        curl_easy_setopt(c, CURLOPT_POSTFIELDSIZE, long(body.size()));
        curl_easy_setopt(c, CURLOPT_TIMEOUT, 8L);
        curl_easy_setopt(c, CURLOPT_NOPROXY, "*");
        curl_easy_setopt(c, CURLOPT_WRITEFUNCTION, writeBody);
        curl_easy_setopt(c, CURLOPT_WRITEDATA, &out.body);
        auto rc = curl_easy_perform(c);
        long code = 0;
        curl_easy_getinfo(c, CURLINFO_RESPONSE_CODE, &code);
        out.code = int(code);
        if (rc != CURLE_OK) out.error = curl_easy_strerror(rc);
        curl_slist_free_all(headers);
        curl_easy_cleanup(c);
        return out;
    };
}
static void waitFor(const std::string& label, std::initializer_list<CloudVisitClient*> clients,
                    std::function<bool()> condition, double seconds = 15) {
    const auto end = cloudjson::clock() + seconds;
    while (!condition() && cloudjson::clock() < end) {
        for (auto c : clients) c->pump();
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    if (!condition()) {
        for (auto c : clients) std::cerr << c->status << " ";
        std::cerr << std::endl;
    }
    check(condition(), label);
}
static void rankedMenuTests(const std::string& base) {
    struct Menu {
        std::vector<std::string> items;
        int submenu(int, const std::string&) { return 1; }
        void add(int, const std::string& title, bool, std::function<void()> = {}, bool = false) {
            items.push_back(title);
        }
    };
    CloudVisitClient client(transport(base));
    RankedArena arena(client, {}, {});
    auto menu = [&] { Menu builder; arena.append(0, builder); return builder.items; };
    using Titles = std::vector<std::string>;
    check(menu() == Titles{"请到「设置 → 公网社交」登录小聚账号"}, "signed out");
    client.restore("local-test-token");
    check(menu() == Titles{"暂未连上小聚，正在自动重试…"}, "restoring session");
    client.connected = true;
    client.user.id = 1;
    check(menu() == Titles{"已连接小聚，服务器暂未返回正式赛数据"}, "missing battle");
    client.battle = Json::object().set("power", 10);
    check(menu().size() > 1, "ranked ready");
    client.battle.set("weekStart",1797782400);
    client.battle.set("randomStyles",true).set("punchesToday",1).set("conductPenalty",0);
    client.battle.set("wallet",Json::object().set("balance",15).set("bets",1));
    auto current=menu();
    check(std::find(current.begin(),current.end(),"爪币 15 · 今日奖励 1/2 场 · 购买小鱼干…")!=current.end(),"wallet rewards");
    check(std::find(current.begin(),current.end(),"应战后双方独立随机流派 · 每场重抽")!=current.end() &&
        std::none_of(current.begin(),current.end(),[](const auto& label){return label.find("被均衡克制")!=std::string::npos;}),"no style controls");
    auto warning=menu();
    check(std::find(warning.begin(),warning.end(),"今日已揍 1 拳，再揍会降低今天的正式赛胜率")!=warning.end(),"first punch warning");
    client.battle.set("abusiveToday",1).set("conductPenalty",12);
    auto penalty=menu();
    check(std::find(penalty.begin(),penalty.end(),"不文明带话 · 正式赛战力 −12 · 北京时间零点恢复")!=penalty.end(),"private penalty reason");
    Json ticket=Json::object().set("rulesVersion",2).set("phase","invite").set("odds",5586)
        .set("fighters",Json::array().append(Json::object().set("uid",1)).append(Json::object().set("uid",2)));
    client.battle.set("matches",Json::array().append(ticket));
    auto invite=menu();
    check(std::any_of(invite.begin(),invite.end(),[](const std::string& t) {
        return t.find("55.86% / 44.14%")!=std::string::npos;
    }),"complementary public odds");
    client.connected = false;
    check(menu() == Titles{"暂未连上小聚，正在自动重试…"}, "stale battle while offline");
    std::cout << "PASS: ranked menu states and stale battle" << std::endl;
}
// Use a separate disposable server: dropping the ACK still spends one fish.
static void lotteryTests(const std::string& base) {
    using namespace cloudjson;
    check(base.find("http://127.0.0.1:")==0,"local test server");
    MemoryDefaults store;
    Lottery model(store);
    auto http=transport(base);
    std::atomic<int> orders{0};
    CloudVisitClient client([&](const auto& path,const auto& body,const auto& token) {
        auto reply=http(path,body,token);
        if(path=="battle" && body.find("buy")!=std::string::npos && ++orders==1) {
            check(reply.code==200,"server accepted the order");
            return CloudVisitClient::Response{0,"","lost receipt"};
        }
        return reply;
    });
    client.battleCard=[](Json& body){body.set("battleVersion",2).set("lotteryVersion",1);};
    client.onBattle=[&](const Json& state){
        if(model.owner!=client.user.id) model.reset(client.user.id);
        model.apply(state);
    };
    client.configure(true,"device-cpp-lotto","小白","open",7);
    client.login("alice","local-test-password");
    waitFor("lottery state",{&client},[&]{return model.day()>0;});
    const auto day=model.day();
    const auto original=client.battle;
    check(model.fish==5 && boolean(model.state,"sales"),"server balance");
    for(auto s:{"","1","12","1234"," 12","１２３","2a0"}) check(!Lottery::valid(s),"reject invalid number");
    auto req=Json::object().set("action","buy").set("day",day).set("number","007");
    auto body=model.command(req);
    check(body && !model.command(req) && text(*body,"event").size()==32,"single pending order");
    Lottery restored(store);
    restored.reset(model.owner);restored.apply(original);
    check(text(*restored.command(req),"event")==text(*body,"event"),"order id survives restart");
    bool lost=false;
    client.battleCommand(*body,[&](const Json& result){
        model.completed("buy",result,client.status);
        lost=model.checking && !model.command(req);
    });
    waitFor("poll recovers lost purchase",{&client},[&]{return lost && text(model.state,"ticket")=="007";});
    check(!model.checking && model.fish==4 && !model.command(req) && !model.order().isObject() && orders==1,"single charge");
    check(!model.apply(original) && model.fish==4,"ignore stale poll");
    std::cout<<"ROLLOVER "<<day<<std::endl;
    client.refresh();
    waitFor("rollover",{&client},[&]{if(!integer(model.state,"unread")) client.refresh();return integer(model.state,"unread")==1;});
    check(model.fish==7 && model.shouldNotify() && !model.shouldNotify(),"one award and one alert");
    auto letter=array(model.state,"letters").at(0);
    check(text(letter,"number")=="007" && text(letter,"draw")=="070" && integer(letter,"prize")==2,"hit and prize");
    auto read=model.command(Json::object().set("action","read").set("day",day-1));
    check(bool(read),"read command");
    client.battleCommand(*read,[&](const Json& result){ model.completed("read",result,client.status); });
    waitFor("receipt",{&client},[&]{return !model.busy && integer(model.state,"unread")==0;});
    check(model.fish==7,"read does not credit a second time");
    auto history=model.command(Json::object().set("action","history").set("before",day-1));
    check(bool(history),"request older tickets");
    client.battleCommand(*history,[&](const Json& result){
        check(result.find("letters") && array(result,"letters").empty(),"history pagination");
        model.completed("history",result,client.status);
    });
    waitFor("history",{&client},[&]{return !model.busy;});
    model.reset(2);
    check(!model.state.isObject() && !model.order().isObject(),"switch account");
    std::cout<<"PASS: Windows lottery + PHP, lost ACK, receipt, draw, notification, read and history"<<std::endl;
}
static void accountTests(const std::string& base) {
    rankedMenuTests(base);
    MemoryDefaults store;
    AccountCombat stats(store);
    std::atomic<int> attempts{0};
    auto flaky = [http = transport(base), &attempts](const auto& path, const auto& body, const auto& token) {
        auto response = http(path, body, token);
        if (path == "poll" && body.find("\"efforts\"") != std::string::npos && response.code == 200 && ++attempts == 1)
            return CloudVisitClient::Response{0, "", "lost acknowledgement"};
        return response;
    };
    CloudVisitClient a(flaky), b(transport(base));
    a.combat = &stats;
    a.battleCard = [](Json& body) { body.set("battleVersion", 2).set("pawVersion",1); };
    a.arenaPower = [] { return 79; };
    std::string saved;
    int saves = 0;
    a.saveToken = [&](const std::string& token) {
        saved = token;
        ++saves;
        return true;
    };
    a.configure(true, "device-cpp-alice", "阿橘", "open", 7);
    b.configure(true, "device-cpp-bobby", "小白", "open", 7);
    a.login("alice", "wrong-password");
    waitFor("bad login completes", {&a}, [&] { return !a.busy; });
    check(!a.loggedIn && saved.empty(), "wrong password cannot authenticate");
    a.login("alice", "local-test-password");
    b.login("bobby", "local-test-password");
    waitFor("C++ account login", {&a, &b}, [&] { return a.connected && b.connected; });
    stats.spend(CombatPower::Bout::casual, true);
    waitFor("lost poll response retried", {&a, &b}, [&] { return stats.pending().empty(); });
    check(attempts >= 2 && stats.power() == 10 && stats.stamina() == 90, "lost ack charged exactly once");
    home::State house(a.user.id);
    auto now=std::time(nullptr);
    auto submit=[&](const Json& command){
        Json response;
        bool done=false;
        a.battleCommand(command,[&](const Json& j){ response=j; done=true; });
        waitFor("Windows home command",{&a,&b},[&]{ return done; });
        return response;
    };
    auto flush=[&] {
        auto command=house.queue().front();
        auto result=submit(command);
        check(house.settle(cloudjson::text(command,"event"),result,now),"wallet ack");
        return command;
    };
    house.activity("open",now);
    flush();
    check(house.n("balance")>=12,"home open");
    house.stock("board");
    auto before=house.n("balance");
    check(house.order("use","paper",now),"paper recipe");
    auto paper=flush();
    auto retry=submit(paper);
    check(retry.find("wallet") && cloudjson::integer(*retry.find("wallet"),"balance")==before-3 &&
          house.n("balance")==before-3 && house.n("paper")==1,"paper charged once");
    paper.set("item","bubbles");
    check(cloudjson::boolean(submit(paper),"declined"),"decline vs network error");
    auto coins=house.n("balance");
    check(house.order("fish","1",now),"order from standalone shop");
    auto fishCommand=flush();
    auto replay=submit(fishCommand);
    check(house.n("balance")==coins-8 && house.n("bought")==1 && replay.find("wallet") &&
          cloudjson::integer(*replay.find("wallet"),"bought")==1,"purchase charged once at 8:1");
    std::cout<<"PASS: C++ home wallet, recipe and HTTP replay"<<std::endl;
    check(!saved.empty() && saves == 1, "only token passed to credential storage");
    check(a.visibility == "private" && a.directory.empty(), "private by default");
    a.setVisibility("public");
    b.setVisibility("public");
    waitFor("C++ public discovery", {&a, &b},
            [&] { return a.directory.size() == 1 && b.directory.size() == 1 && !a.busy && !b.busy; });
    b.setVisibility("private");
    waitFor("C++ private hidden", {&a, &b},
            [&] { return b.visibility == "private" && a.directory.empty() && b.directory.empty() && !b.busy; });
    a.requestFriend("bobby");
    waitFor("friend request", {&a, &b}, [&] { return !b.friends.empty() && !a.busy; });
    check(b.friends[0].incoming && !b.friends[0].online, "pending is not an online peer");
    b.updateFriend(b.friends[0].id, "remove");
    waitFor("reject request", {&a, &b}, [&] { return a.friends.empty() && b.friends.empty() && !b.busy; });
    a.requestFriend("bobby");
    waitFor("request again", {&a, &b}, [&] { return !b.friends.empty() && !a.busy; });
    b.updateFriend(b.friends[0].id, "accept");
    waitFor("mutual friendship", {&a, &b}, [&] { return !a.friends.empty() && a.friends[0].online && !b.busy; });
    // Same account is deliberately restored to a second client, then a fresh login revokes both old tokens.
    CloudVisitClient restored(transport(base));
    restored.restore(saved);
    restored.configure(false, "restored-device", "阿橘", "closed", 7);
    waitFor("saved token restored", {&restored, &b},
            [&] { return restored.connected && restored.user.username == "alice"; });
    check(restored.visibility == "public" && restored.friends[0].status == "accepted",
          "account privacy/friends persisted across client restart");
    CloudVisitClient replacement(transport(base));
    replacement.configure(false, "replacement-device", "阿橘", "closed", 7);
    replacement.login("alice", "local-test-password");
    waitFor("replacement login invalidates saved token", {&a, &b, &restored, &replacement},
            [&] { return replacement.connected && !a.loggedIn && !restored.loggedIn; });
    check(saved.empty(), "401 deletes old credentials");
    check(!stats.active(), "401 clears combat cache selection");
    replacement.updateFriend(replacement.friends[0].id, "remove");
    waitFor("remove friend", {&replacement, &b},
            [&] { return replacement.friends.empty() && b.friends.empty() && !replacement.busy; });
    replacement.setVisibility("private");
    waitFor("restore default", {&replacement},
            [&] { return replacement.visibility == "private" && !replacement.busy; });
    replacement.logout();
    b.logout();
    check(!replacement.loggedIn && !b.loggedIn, "logout clears local state");
    waitFor("flush logout", {&replacement, &b}, [] {
        static auto start = cloudjson::clock();
        return cloudjson::clock() - start > .3;
    });
    std::cout << "PASS: C++ login errors, saved-token restore, replacement login/401 cleanup, privacy persistence, "
                 "discovery, request/reject/accept/remove, logout"
              << std::endl;
}
static void interoperability(const std::string& base) {
    MemoryDefaults store;
    AccountCombat stats(store);
    CloudVisitClient c(transport(base));
    c.combat = &stats;
    c.configure(true, "device-cpp-bobby", "小白", "open", 7);
    c.battleCard = [](Json& body){
        body.set("battleVersion",2).set("pawVersion",1).set("breakerVersion",1).set("card",Json::object().set("petID","siamese-v2")
            .set("siameseSanta",true).set("coat","siamese").set("accessory","none"));
    };
    c.arenaPower = [] { return 33; };
    c.reportsClaw = true;
    c.login("bobby", "local-test-password");
    waitFor("C++ login", {&c}, [&] { return c.connected; });
    check(stats.ready() && stats.power() == 10 && stats.stamina() == 100, "server ignores local 33");
    stats.spend(CombatPower::Bout::friendly, true);
    stats.recordDirectLetter("妈妈的 USB 接口，我操作一下！");
    stats.recordDirectLetter("ＦＵＣＫ！");
    check(stats.pending().size()==2,"C++ LAN dictionary");
    waitFor("C++ claw stamina ack", {&c}, [&] { return stats.pending().empty(); });
    check(stats.power() == 10 && stats.stamina() == 90, "C++ server claw cost only");
    check(cloudjson::integer(c.battle,"conductPenalty")==12,"C++ penalty visible");
    c.setVisibility("public");
    bool accepted = false, hostDone = false, guestDone = false, revoked = false, welcome = false;
    bool challengedBySwift = false, dueled = false, arenaClosed = false;
    bool grabbedBySwift = false, swiftGrabbed = false;
    int guestMessages = 0;
    std::string guest, active, arena, claw;
    auto send = [&](const std::string& id, const VisitMessage& message, bool closing = false) {
        auto line = message.encodedLine();
        check(bool(line), "C++ message encoding");
        c.send(id, *line, closing);
    };
    c.onMessage = [&](const std::string& id, const std::string& line, bool closing) {
        auto json = Json::parse(line);
        auto decoded = json ? VisitMessage::decode(*json) : std::nullopt;
        check(bool(decoded), "Swift message decodes in C++");
        auto m = *decoded;
        if (id == guest) {
            ++guestMessages;
            if (m.kind == VisitMessage::Kind::welcome) send(id, VisitMessage::enter());
            if (m.kind == VisitMessage::Kind::fought)
                check(m.won && m.injuries == std::optional<std::vector<std::string>>({"scratch"}),
                      "fight payload Swift to C++");
            if (m.kind == VisitMessage::Kind::bye) {
                check(m.reply == "好呀！" && closing, "Swift final reply delivered before closure");
                guestDone = true;
            }
        } else if (id == active) {
            if (m.kind == VisitMessage::Kind::welcome) welcome = true;
        } else if (id == arena) {
            if (m.kind == VisitMessage::Kind::duel) {
                check(m.profile.name == "阿橘" && m.seed == 77 && m.challengerWins && closing, "Swift duel reaches C++");
                dueled = true;
            }
        } else if (id == claw) {
            if (m.kind == VisitMessage::Kind::grabbed) {
                check(m.profile.name == "阿橘", "Swift grabbed reaches C++");
                swiftGrabbed = true;
                send(id, VisitMessage::fought(false, std::vector<std::string>{"bump"}));
                send(id, VisitMessage::bye(std::nullopt), true);
            }
        } else if (m.kind == VisitMessage::Kind::grab) {
            // Swift 放飞爪来抓：拎走后回 grabbed，之后由 Swift 那边当主人家关掉
            check(m.profile.name == "阿橘" && m.from == std::optional<std::string>("device-swift-alice"),
                  "Swift grab reaches C++");
            CatProfile mine{"小白", "大橘", "orange", "amber", std::nullopt, "none"};
            send(id, VisitMessage::grabbed(mine, 8));
            grabbedBySwift = true;
        } else if (m.kind == VisitMessage::Kind::challenge) {
            // Swift 下的战书：应战，回 duel 后关
            check(m.profile.name == "阿橘" && m.from == std::optional<std::string>("device-swift-alice"),
                  "Swift challenge reaches C++");
            CatProfile mine{"小白", "大橘", "orange", "amber", std::nullopt, "none"};
            send(id, VisitMessage::duel(mine, 99, false, std::vector<std::string>{"scratch"}), true);
            challengedBySwift = true;
        } else if (m.kind == VisitMessage::Kind::knock) {
            check(m.profile.name == "阿橘" && m.letter == "下午一起喝咖啡吗？" && m.image && m.image->size() == 400000,
                  "Swift 400 KB attachment and Chinese profile");
            send(id, VisitMessage::answering());
            send(id, VisitMessage::welcome());
        } else if (m.kind == VisitMessage::Kind::enter) {
            send(id, VisitMessage::read());
            send(id, VisitMessage::happened("fed"));
            send(id, VisitMessage::fought(true, std::vector<std::string>{"scratch"}));
            send(id, VisitMessage::bye("好呀！"), true);
            hostDone = true;
        }
    };
    c.onClosed = [&](const std::string& id) {
        if (id == active) revoked = true;
        if (id == arena) arenaClosed = true;
    };
    waitFor(
        "accept Swift friend", {&c},
        [&] {
            if (!accepted && !c.busy && !c.friends.empty() && c.friends[0].status == "pending" &&
                c.friends[0].incoming) {
                accepted = true;
                c.updateFriend(c.friends[0].id, "accept");
            }
            return !c.friends.empty() && c.friends[0].online && !c.busy;
        },
        25);
    waitFor("ranked invitation",{&c},[&]{ return !cloudjson::array(c.battle,"matches").empty(); });
    auto id = cloudjson::text(cloudjson::array(c.battle,"matches").front(),"id");
    bool replayed=false;
    c.battleCommand(Json::object().set("op","accept").set("id",id),[&](const Json& reply){
        check(reply.find("match")!=nullptr,"accepted random bout");
        const auto& fighters=cloudjson::array(*reply.find("match"),"fighters");
        auto own=cloudjson::integer(fighters[1],"style");
        check(cloudjson::integer(fighters[0],"style")==-1 && own>=0 && own<4,"Swift style concealed");
    });
    waitFor("both locked",{&c},[&]{return cloudjson::text(c.battle,"last")==id;});
    c.battleCommand(Json::object().set("op","read").set("id",id),[&](const Json& reply){
        check(reply.find("match")!=nullptr,"server returned report");
        auto result=ranked::parse(*reply.find("match"),c.user.id);
        check(result && result->match.mySide==ArenaScript::Side::challenged,"C++ mirrored report");
        const auto& opponent=result->match.opponent;
        check(opponent.petSpec && opponent.petSpec->id=="custom-apricot" && opponent.accessory=="bow"
            && opponent.injuries && opponent.injuries->at(0)=="scratch","Swift custom appearance");
        check(result->match.homeCard()->siameseSanta.value_or(false),"C++ Santa snapshot");
        const auto& s=result->match.script;
        std::cout<<"official "<<id;
        for (auto part:s.contacts) {
            const double t=s.playbackTime(part.ms/1000.0+7.1+1e-8);
            std::cout<<" "<<part.ms<<"-"<<s.health(ArenaScript::Side::challenger,t)
                     <<"-"<<s.health(ArenaScript::Side::challenged,t);
        }
        std::cout<<" end-"<<std::llround(s.playbackDuration()*1000)<<std::endl;
        replayed=true;
    });
    waitFor("C++ report playback",{&c},[&]{ return replayed; });
    std::string race;
    waitFor("Swift invites Windows to race",{&c},[&]{
        auto state=c.battle.find("breaker");
        if(!state) return false;
        for(auto& m:cloudjson::array(*state,"matches"))
            if(cloudjson::text(m,"phase")=="carInvite" && cloudjson::integer(m,"mine")==1)
                race=cloudjson::text(m,"id");
        return !race.empty();
    });
    auto car=Json::parse(R"({"hull":"courier","kit":[{"k":"tire","x":-72,"y":36,"a":0},{"k":"tire","x":64,"y":36,"a":0},{"k":"saw","x":89,"y":20,"a":0},{"k":"axe","x":57,"y":-28,"a":-7},{"k":"pin","x":49,"y":3,"a":0}]})");
    bool racing=false;
    c.battleCommand(Json::object().set("op","breaker").set("action","accept").set("id",race).set("car",*car),
        [&](const Json& reply){ racing=cloudjson::text(reply,"id")==race; });
    waitFor("C++ accepts race",{&c},[&]{ return racing; });
    std::cout<<"PASS: C++ accepted Swift's Breaker invitation"<<std::endl;
    waitFor("Swift visits C++", {&c}, [&] { return hostDone; }, 25);
    CatProfile profile{"小白", "大橘", "orange", "amber", std::nullopt, "none"};
    guest = c.connect(c.friends[0].id);
    send(guest, VisitMessage::knock(profile, 7, "Windows 来串门", std::nullopt, std::string(400000, 'b')));
    waitFor("C++ visits Swift", {&c}, [&] { return guestDone; }, 25);
    check(guestMessages == 6, "Swift message ordering and delivery count");
    check(c.friends[0].arena && c.friends[0].power.has_value(), "Swift arena capability synced to C++");
    waitFor("Swift challenges C++", {&c}, [&] { return challengedBySwift; }, 25);
    arena = c.connect(c.friends[0].id);
    send(arena, VisitMessage::challenge(profile, std::string("device-cpp-bobby")));
    waitFor("C++ challenges Swift", {&c}, [&] { return dueled && arenaClosed; }, 25);
    check(c.friends[0].claw, "Swift claw capability synced to C++");
    waitFor("Swift grabs C++", {&c}, [&] { return grabbedBySwift; }, 25);
    claw = c.connect(c.friends[0].id);
    send(claw, VisitMessage::grab(profile, std::string("device-cpp-bobby")));
    waitFor("C++ grabs Swift", {&c}, [&] { return swiftGrabbed; }, 25);
    active = c.connect(c.friends[0].id);
    send(active, VisitMessage::knock(profile));
    waitFor("friend removal closes C++ channel", {&c}, [&] { return welcome && revoked && c.friends.empty(); }, 25);
    c.logout();
    waitFor("flush logout", {&c}, [] {
        static auto start = cloudjson::clock();
        return cloudjson::clock() - start > .3;
    });
    std::cout << "PASS: real C++ ↔ Swift clients, mutual visits, 400 KB attachments each way, Chinese letters, "
                 "answering/welcome/enter/read/actions/fights/final replies, arena challenges and claw grabs both ways, "
                 "active friendship revocation"
              << std::endl;
}
int main(int argc, char** argv) {
    check(argc == 3, "usage: check URL accounts|interop|lottery");
    check(CloudVisitClient::cooldown({429,"busy","",17},3600)==17,"edge retry delay");
    check(CloudVisitClient::cooldown({429,"busy",""},3600)==60,"fallback retry delay");
    check(CloudVisitClient::cooldown({429,"error code: 1027",""},3600)==82800,"UTC day limit");
    check(CloudVisitClient::cooldown({429,"<title>Error 1027</title>","",5},3600)==82800,"edge HTML");
    check(CloudVisitClient::cooldown({429,"error code: 10270","",33},3600)==33,"unrelated status");
    curl_global_init(CURL_GLOBAL_DEFAULT);
    if (std::string(argv[2])=="lottery") lotteryTests(argv[1]);
    else if (std::string(argv[2]) == "accounts")
        accountTests(argv[1]);
    else
        interoperability(argv[1]);
}
