#pragma once
#include "CloudVisitClient.hpp"

namespace coolcat {
// The server owns the draw, wallet and read receipts. Only a lost purchase
// acknowledgement needs durable local state. Never resubmit it on a timer.
class Lottery {
    DefaultsStore& prefs;
    std::string key(const std::string& field) const {
        return "CoolCat.Lottery."+field+"."+std::to_string(owner);
    }
    double latest=-1;
public:
    explicit Lottery(DefaultsStore& store=Defaults::standard()):prefs(store) {}
    int64_t owner=0;
    Json state;
    int fish=0;
    bool busy=false, checking=false;
    std::string message;
    static bool valid(const std::string& s) {
        return s.size()==3 && s.find_first_not_of("0123456789")==std::string::npos;
    }
    static std::string date(int day) {
        std::time_t t=static_cast<std::time_t>(day)*86400;
        char buf[24]{};
        if(auto tm=std::gmtime(&t)) std::strftime(buf,sizeof buf,"%Y.%m.%d",tm);
        return buf;
    }
    void reset(int64_t uid) {
        owner=uid;
        latest=-1;
        state={};
        fish=0;
        busy=checking=false;
        message.clear();
    }
    int day() const { return int(cloudjson::integer(state,"day")); }
    Json order() const {
        return Json::parse(prefs.string(key("order")).value_or("")).value_or(Json{});
    }
    // Accept only newer snapshots. A poll dispatched before a purchase can
    // arrive after its receipt. A rollover never carries a draft into a new day.
    bool apply(const Json& data) {
        using namespace cloudjson;
        auto now=data.find("now"), next=data.find("lottery");
        if (!owner || !next || !next->isObject() || !now || !data.find("fish")) return false;
        double ts=now->asDouble().value_or(-1);
        if (ts<=latest || integer(*next,"day")<=0) return false;
        latest=ts;
        if (day()!=integer(*next,"day")) message.clear();
        state=*next;
        fish=int(integer(data,"fish"));
        auto pending=order();
        if (!text(state,"ticket").empty() || (pending.isObject() && integer(pending,"day")!=day())) {
            prefs.remove(key("order"));
            message.clear();
        }
        if (checking) {
            checking=false;
            message=order().isObject()?"尚未查到订单，可重新确认":"";
        }
        return true;
    }
    bool shouldNotify() {
        for (auto& letter:cloudjson::array(state,"letters")) {
            const auto n=cloudjson::integer(letter,"day");
            if (cloudjson::integer(letter,"seen")==0 && n>prefs.number(key("notified")).value_or(0)) {
                prefs.setNumber(key("notified"),double(n));
                return prefs.boolean("CoolCat.Lottery.alert").value_or(true);
            }
        }
        return false;
    }
    std::optional<Json> command(const Json& request) {
        using namespace cloudjson;
        if (!owner || !state.isObject() || busy || checking) return {};
        auto action=text(request,"action");
        Json body=Json::object().set("op","lottery").set("action",action);
        const auto n=integer(request,"day");
        if (action=="buy") {
            const auto number=text(request,"number");
            if (!valid(number) || n!=day() || !boolean(state,"sales") || fish<1 || !text(state,"ticket").empty()) return {};
            Json saved=order();
            if (integer(saved,"day")!=n || text(saved,"number")!=number || text(saved,"event").size()!=32) {
                saved=Json::object().set("number",number).set("day",n).set("event",uuid());
                prefs.setString(key("order"),*saved.dump());
            }
            body.set("day",n).set("number",number).set("event",text(saved,"event"));
        } else if (action=="history") {
            const auto before=integer(request,"before");
            if (before<=0 || before>=day()) return {};
            body.set("before",before);
        } else if (action=="read" && n>0 && n<day()) body.set("day",n);
        else return {};
        busy=true;
        message.clear();
        return body;
    }
    void completed(const std::string& op,const Json& result,const std::string& error) {
        busy=false;
        if (result.find("lottery")) { apply(result); return; }
        if (op=="history" && result.find("letters")) return;
        checking=op=="buy" && !cloudjson::boolean(result,"declined");
        message=checking?"正在核对订单，请稍候":error;
    }
};
}
