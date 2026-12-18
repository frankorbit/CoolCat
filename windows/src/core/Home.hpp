#pragma once
#include "CloudVisitClient.hpp"
#include <ctime>

namespace coolcat::home {
using namespace cloudjson;
using std::string;
struct Good { string id, name; int price, upgrade; };
inline const std::vector<Good> catalog = {
    {"tank","鱼缸",0,120},{"box","纸箱",0,60},{"bed","猫窝",0,60},{"dish","猫碗",0,60},
    {"yarn","毛线球",24,60},{"garden","花盆",48,90},{"scratch","猫抓板",72,60},
    {"fountain","饮水机",96,90},{"litter","猫砂盆",120,60},{"wand","逗猫棒",144,90},
    {"tunnel","猫隧道",168,90},{"tree","猫爬架",216,120},{"shelf","奖杯架",60,0},
    {"theme.cream","奶油午后",360,0},{"theme.forest","森林小屋",480,0},{"theme.night","星夜观赛",600,0}
};
struct Recipe { string id, name, stock, material; int price; };
inline const std::vector<Recipe> recipes = {
    {"paper","彩色纸球","board","纸板",3},{"bubbles","鱼缸泡泡 30 分钟","feed","鱼料",4},
    {"bouquet","蝴蝶花束","grass","猫草",6}
};
inline bool contains(const Json& j,const char* k,const string& id) {
    for(const auto& v:array(j,k)) if(v.asString() && *v.asString()==id) return true;
    return false;
}
inline bool validID(const string& id) {
    return id.size()==32 && id.find_first_not_of("0123456789abcdef")==string::npos;
}

// One local save per account. A cloud debit and its local effect share one durable
// request id. Never mint online currency or spend material before an acknowledgement.
struct State {
    Json data=Json::object();
    int64_t uid=0;
    explicit State(int64_t owner=0):uid(owner) { data.set("version",1).set("uid",owner); }
    int64_t n(const string& k) const { return integer(data,k.c_str()); }
    string str(const string& k) const { return text(data,k.c_str()); }
    bool restore(const string& bytes) {
        auto j=Json::parse(bytes);
        if(!j || integer(*j,"version")!=1 || integer(*j,"uid")!=uid || integer(*j,"balance")<0 ||
           array(*j,"photos").size()>100 || array(*j,"queue").size()>80) return false;
        for(const auto& v:array(*j,"photos")) if(!v.asString() || !validID(*v.asString())) return false;
        for(const auto& v:array(*j,"queue")) if(!validID(text(v,"event")) || text(v,"op")!="paw") return false;
        data=*j;
        return true;
    }
    bool owns(const string& id) const {
        return id=="tank" || id=="box" || id=="bed" || id=="dish" || contains(data,"items",id);
    }
    bool visible(const string& id) const { return owns(id) && !n("hide."+id); }
    bool sync(const Json& w) {
        if(!uid || !w.find("items") || integer(w,"seq")<n("seq") ||
           (integer(w,"seq")==n("seq") && integer(w,"day")<=n("serverDay") && data.find("items"))) return false;
        for(auto key:{"seq","balance","earned","stamps","items","craftVersion","bets","bought"})
            if(auto v=w.find(key)) data.set(key,*v);
        data.set("serverDay",integer(w,"day"));
        if(owns(str("wish"))) data.set("wish","");
        return true;
    }
    const Json::Array& queue() const { return array(data,"queue"); }
    void enqueue(const string& kind,const string& item) {
        auto q=queue();
        q.push_back(Json::object().set("op","paw").set("event",uuid()).set("kind",kind).set("item",item));
        data.set("queue",q);
    }
    void post(const string& item,int delta) {
        data.set("balance",n("balance")+delta);
        auto entries=array(data,"entries");
        entries.insert(entries.begin(),Json::object().set("item",item).set("delta",delta).set("balance",n("balance")));
        if(entries.size()>100) entries.resize(100);
        data.set("entries",entries);
    }
    bool activity(string key,int64_t now) {
        const auto day=(now+28800)/86400;
        if(!data.find("counts") || day>n("day")) {
            data.set("day",day).set("counts",Json::object());
            if(!uid) data.set("earned",0);
        }
        if(key=="open") {
            if(n("opened")) return false;
            data.set("opened",1);
            if(uid) enqueue("activity",key); else post(key,12);
            return true;
        }
        if(!n("opened")) return false;
        if(key=="caught") activity("mouse",now);
        auto counts=*data.find("counts");
        int count=int(integer(counts,key.c_str()));
        if(count>=(key=="catch"?2:1) || (uid && queue().size()>=80)) return false;
        int reward=key=="care"?6:key=="catch"?(count?2:6):key=="caught"?2:
            (key=="mouse"||key=="play"||key=="tend"||key=="trip")?4:0;
        if(!reward) return false;
        data.set("counts",counts.set(key,count+1));
        if(uid) { enqueue("activity",key); return true; }
        int earned=int(n("earned"));
        int award=std::min(reward,24-earned);
        if(award>0) {
            post(key,award);
            data.set("earned",earned+award);
            if(earned<10 && earned+award>=10) {
                data.set("stamps",(n("stamps")+1)%5);
                if(!n("stamps")) post("stamp",20);
            }
        }
        return true;
    }
    void stock(const string& k) { if(n(k)<6) data.set(k,n(k)+1); }
    void landFish(int species,int64_t now) {
        auto fish=array(data,"tank");
        fish.emplace_back(species);
        if(fish.size()>(owns("up.tank")?5u:3u)) {
            auto oldest=fish.front().asInt64().value_or(0);
            auto s=std::to_string(oldest);
            fish.erase(fish.begin());
            if(n("fish."+s)>1 || species==oldest) data.set("spares",n("spares")+1);
        }
        string key="fish."+std::to_string(species);
        data.set(key,n(key)+1).set("tank",fish);
        activity("catch",now);
    }
    bool convertFish() {
        if(n("spares")<=0 || n("feed")>=6) return false;
        data.set("spares",n("spares")-1);
        stock("feed");
        return true;
    }
    bool fold(int64_t now) {
        if(!queue().empty() || !n("board")) return false;
        data.set("board",n("board")-1);
        activity("play",now);
        return true;
    }
    bool trip(int64_t now,string target="grass") {
        if(!n("due")) {
            if(target!="grass" && target!="board") return false;
            data.set("due",now+600).set("reward",target);
            return true;
        }
        target=str("reward")=="board"?"board":"grass";
        if(now<n("due") || n(target)>=6) return false;
        data.set("due",0);
        stock(target);
        activity("trip",now);
        return true;
    }
    int price(const string& kind,const string& id) const {
        if(uid && kind=="fish" && (id=="1" || id=="2" || id=="3")) {
            int count=id[0]-'0';
            if(n("bought")+count<=3) return 8*count;
        }
        if(kind=="buy") for(auto& g:catalog) {
            if(owns(id)) return -1;
            if(id==g.id && g.price) return g.price;
            if(id=="up."+g.id && g.upgrade && owns(g.id)) return g.upgrade;
        }
        if(kind=="use") for(auto& r:recipes) if(id==r.id && n(r.stock)>0 &&
            (id!="bouquet" || owns("garden")) && (id=="bubbles" || !n(id))) return r.price;
        if(kind=="print" && contains(data,"photos",id) && !n("print."+id)) return 12;
        if(uid && validID(id) && (kind=="frame" || kind=="collect")) return kind=="collect"?0:12;
        return -1;
    }
    void deliver(const string& kind,const string& id,int64_t now) {
        if(kind=="use") for(auto& r:recipes) if(id==r.id) {
            data.set(r.stock,std::max<int64_t>(0,n(r.stock)-1));
            data.set(id,id=="bubbles"?std::max(now,n(id))+1800:1);
        }
        if(kind=="print") data.set("print."+id,1);
        if(kind=="buy" && str("wish")==id) data.set("wish","");
    }
    bool order(string kind,string id,int64_t now) {
        int cost=price(kind,id);
        if(cost<0 || cost>n("balance") || !queue().empty()) return false;
        if(uid) {
            if((kind=="print" || kind=="use") && !n("craftVersion")) return false;
            enqueue(kind,id);
        } else {
            post(kind=="print"?"print":id,-cost);
            if(kind=="buy") { auto v=array(data,"items"); v.emplace_back(id); data.set("items",v); }
            deliver(kind,id,now);
        }
        return true;
    }
    bool settle(const string& event,const Json& reply,int64_t now) {
        auto q=queue();
        if(q.empty() || text(q.front(),"event")!=event) return false;
        auto kind=text(q.front(),"kind"), id=text(q.front(),"item");
        if(auto w=reply.find("wallet"); w && reply.find("receipt")) {
            sync(*w);
            deliver(kind,id,now);
        } else if(!boolean(reply,"declined")) return false;
        q.erase(q.begin());
        data.set("queue",q);
        return true;
    }
    void exhibit(string id) {
        auto v=array(data,"display");
        v.erase(std::remove_if(v.begin(),v.end(),[&](const Json& j){return j.asString() && *j.asString()==id;}),v.end());
        if(id.empty()) v.clear(); else v.insert(v.begin(),id);
        if(v.size()>(owns("shelf")?3u:1u)) v.resize(owns("shelf")?3:1);
        data.set("display",v);
    }
};
} // namespace coolcat::home
