#pragma once
#include "BattleReport.hpp"
#include <cstdio>
#include "../../../shared/Arcade/GloveCue.h"

namespace coolcat {
inline std::string conductReason(const Json& state) {
    auto punches=cloudjson::integer(state,"punchesToday");
    if (cloudjson::integer(state,"abusiveToday")>0) return punches>=2 ? "揍猫和不文明带话" : "不文明带话";
    return "今日揍猫 "+std::to_string(punches)+" 拳";
}

/// UI-thread coordinator. Only authenticated poll responses can initiate ranked playback.
class RankedArena {
    CloudVisitClient& cloud;
    std::set<std::string> observed, watching, requested, betting;
    int64_t accountID=0, lastPenalty=0;
    double receivedAt=0;
    std::function<void(std::string)> notify;
    std::function<void(ranked::Playback,double,bool)> play;

    void read(const std::string& id, bool live) {
        cloud.battleCommand(Json::object().set("op","read").set("id",id),[this,id,live](const Json& data) {
            auto* ticket = data.find("match");
            if (!ticket || cloudjson::text(*ticket,"id")!=id) {
                requested.erase(id);
                if (!live) notify(cloud.status);
                return;
            }
            auto result = ranked::parse(*ticket,cloud.user.id);
            if (!result) { notify("无法读取战报，请检查客户端版本"); return; }
            const double elapsed = live ? ranked::number(data,"now")-result->playAt : 0;
            if (elapsed < result->match.script.playbackDuration())
                play(*result,elapsed,live && ranked::participant(*ticket,cloud.user.id)>=0);
        });
    }

    void observeGlove(const Json& m, double serverTime) {
        using namespace cloudjson;
        if (integer(m,"rulesVersion")!=2 || array(m,"fighters").size()!=2) return;
        const auto phase=text(m,"phase");
        const auto until=ranked::number(m,phase=="done" ? "playAt" : "deadline");
        ccGloveObserve(&glove,cloud.user.id,text(m,"id").c_str(),phase.c_str(),
                       ranked::participant(m,cloud.user.id),until-serverTime,cloudjson::clock());
    }

    void receive(const Json& state) {
        using namespace cloudjson;
        if (accountID!=cloud.user.id) {
            accountID=cloud.user.id;
            lastPenalty=0;
            watching.clear();
            betting.clear();
            observed.clear();
            requested.clear();
        }
        const auto& medals=array(state,"medals");
        if (notify && accountID>0 && !medals.empty()) {
            auto& prefs=Defaults::standard();
            auto key="arena.medalNotice."+std::to_string(accountID);
            auto week=integer(medals.front(),"weekStart");
            if (week>prefs.number(key).value_or(0)) {
                prefs.setNumber(key,double(week));
                notify("周冠军奖章已到账！在八角笼排行榜查看");
            }
        }
        auto penalty=integer(state,"conductPenalty");
        if (notify && penalty>lastPenalty) notify(conductReason(state)+" · 正式赛战力 −"+std::to_string(penalty)+" · 北京时间零点恢复");
        lastPenalty=penalty;
        receivedAt=cloudjson::clock();
        std::set<std::string> seen, ids;
        for (const auto& m:array(state,"matches")) {
            if (integer(m,"rulesVersion")!=2 || array(m,"fighters").size()!=2) continue;
            const auto id=text(m,"id"), phase=text(m,"phase"), key=id+phase;
            const int mine = ranked::participant(m,cloud.user.id);
            if (boolean(m,"watchJoined")) watching.insert(id);
            if (mine>=0) observeGlove(m,ranked::number(state,"now"));
            ids.insert(id);
            if (phase!="sealed" || integer(m,"stake")>0) betting.erase(id);
            seen.insert(key);
            if (!observed.count(key)) {
                if (phase=="invite" && mine==1 && !shortcutVisible) notify("收到正式赛战书，打开串门 → 八角笼应战");
                if (phase=="sealed" && mine>=0) notify("已应战，封盘后自动开播");
            }
            if (phase=="done" && (mine>=0 || watching.count(id) || integer(m,"stake")>0) &&
                requested.insert(id).second) read(id,true);
        }
        observed.swap(seen);
        for (auto* list:{&requested,&watching,&betting}) {
            for (auto it=list->begin(); it!=list->end();) {
                if (!ids.count(*it)) it=list->erase(it);
                else ++it;
            }
        }
    }

public:
    RankedArena(CloudVisitClient& client,std::function<void(std::string)> notice,
                std::function<void(ranked::Playback,double,bool)> start)
        : cloud(client), notify(std::move(notice)), play(std::move(start)) {
        cloud.onBattle = [this](const Json& state){ receive(state); };
    }

    CCGloveCue glove{};
    bool shortcutVisible = false;

    bool joined(const std::string& id) const { return watching.count(id)>0; }
    bool pending(const std::string& id) const { return betting.count(id)>0; }
    double serverNow() const { return ranked::number(cloud.battle,"now")+cloudjson::clock()-receivedAt; }
    int seconds(const Json& m) const {
        return cloudjson::text(m,"phase")=="sealed" ? std::max(0,int(std::ceil(ranked::number(m,"deadline")-serverNow()))) : 0;
    }
    bool live(const Json& m) const {
        return cloudjson::text(m,"phase")=="done" && ranked::number(m,"endsAt")>serverNow();
    }

    bool showsCard(const Json& m) const {
        return cloudjson::text(m,"phase")=="sealed" || live(m) ||
            (cloudjson::text(m,"phase")=="done" && m.find("support") &&
             ranked::number(m,"endsAt")+10>serverNow());
    }

    std::function<void()> openFish,openMedals;
    void performAction(Json body) {
        const auto op=cloudjson::text(body,"op");
        const auto id=cloudjson::text(body,"id");
        if (op=="medals") { if(openMedals) openMedals(); return; }
        if (op=="pawStore") { if(openFish) openFish(); return; }
        if (op=="watch" || op=="bet") {
            if (!cloud.connected) return;
            const auto& matches=cloudjson::array(cloud.battle,"matches");
            auto m=std::find_if(matches.begin(),matches.end(),[&](const Json& v){return cloudjson::text(v,"id")==id;});
            if (m==matches.end()) return;
            if (op=="watch") {
                if (live(*m)) {
                    watching.insert(id);
                    if (requested.insert(id).second) read(id,true);
                } else if (cloudjson::text(*m,"phase")=="sealed") {
                    cloud.battleCommand(Json::object().set("op","read").set("id",id),[this,id](const Json& data) {
                        if (!data.find("match")) { notify(cloud.status); return; }
                        watching.insert(id);
                        notify("已加入围观");
                    });
                }
                return;
            }
            if (m->find("pawEligible")) body.set("paw",cloudjson::boolean(*m,"pawEligible"));
            if (!seconds(*m) || cloudjson::integer(*m,"stake")>0 || !betting.insert(id).second) return;
        }
        if (op=="read") { read(id,false); return; }
        cloud.battleCommand(body,[this,op,id](const Json& data){
            if (op=="challenge" || op=="accept") {
                if (auto m=data.find("match")) observeGlove(*m,ranked::number(data,"now"));
            }
            if (!data.isObject() || cloudjson::boolean(data,"declined")) {
                if (op=="bet") betting.erase(id);
                notify(cloud.status);
            }
            else if (op=="paw" && data.find("receipt")) notify("购买成功，正式鱼干已到账");
            else if (op=="bet") notify("押注成功");
            else if (op=="challenge") notify("已下战书，等待好友应战");
        });
    }

    template<class Menu, class Builder>
    void append(Menu parent, Builder& builder) {
        using namespace cloudjson;
        const auto root = builder.submenu(parent,"八角笼 · 正式赛");
        const auto& state = cloud.battle;
        auto info = [&](const std::string& s){ builder.add(root,s,false); };
        if (!cloud.loggedIn) {
            info("请到「设置 → 公网社交」登录小聚账号");
            return;
        }
        if (!cloud.connected || cloud.user.id <= 0) {
            info("暂未连上小聚，正在自动重试…");
            return;
        }
        if (!state.isObject()) {
            info("已连接小聚，服务器暂未返回正式赛数据");
            return;
        }
        auto action = [&](Menu list,std::string title,Json body,bool checked=false) {
            builder.add(list,title,true,[this,body]{ performAction(body); },checked);
        };
        auto value = [&](const char* key){ return std::to_string(integer(state,key)); };
        info("战力 "+value("power")+" · 经验 "+value("xp")+"/"+value("need")+" · 体力 "+value("stamina"));
        info(value("wins")+" 胜 "+value("losses")+" 负 · 正式鱼干罐 "+value("fish")+" 条");
        if (state.find("medals")) action(root,"周冠军奖章 · "+std::to_string(array(state,"medals").size())+" 枚…",Json::object().set("op","medals"));
        if (state.find("weekStart")) {
            info("体力满 15 可参赛，体力不影响胜负");
            if (integer(state,"conductPenalty")>0) {
                info(conductReason(state)+" · 正式赛战力 −"+value("conductPenalty")+" · 北京时间零点恢复");
            } else if (integer(state,"punchesToday")==1) info("今日已揍 1 拳，再揍会降低今天的正式赛胜率");
            if(boolean(state,"randomStyles")) info("对手流派保密 · 胜率已计入随机克制");
        }
        if (auto w=state.find("wallet"); w && w->isObject())
            action(root,"爪币 "+std::to_string(integer(*w,"balance"))+" · 今日奖励 "+std::to_string(integer(*w,"bets"))+"/2 场 · 购买小鱼干…",Json::object().set("op","pawStore"));
        char stats[96];
        std::snprintf(stats,sizeof stats,"攻 %.1f · 防 %.1f",integer(state,"atk200")/200.,integer(state,"def200")/200.);
        info(std::string(stats)+" · 速度 "+value("speed")+" · 暴击 "+value("crit")+"% · 闪避 "+value("evade")+"%");
        bool busy=false;
        for (const auto& m:array(state,"matches")) {
            const auto& cards = array(m,"fighters");
            const auto phase=text(m,"phase"), id=text(m,"id");
            if (integer(m,"rulesVersion")!=2 || cards.size()!=2 || phase=="done") continue;
            const int mine = ranked::participant(m,cloud.user.id);
            const auto left = std::max(0,static_cast<int>(std::ceil(ranked::number(m,"deadline")-ranked::number(state,"now"))));
            const auto odds = integer(m,"odds");
            char estimate[64];
            std::snprintf(estimate,sizeof estimate,"%.2f%% / %.2f%%",odds/100.,(10000-odds)/100.);
            info(text(cards[0],"name")+" vs "+text(cards[1],"name")+" · "+std::to_string(left)+" 秒 · "+estimate);
            auto command = [&](const char* op){ return Json::object().set("op",op).set("id",id); };
            if (mine>=0) {
                busy=true;
                info("预计经验 · 胜 +"+std::to_string(integer(cards[mine],"winXP"))+
                    " / 负 +"+std::to_string(integer(cards[mine],"loseXP")));
                if (phase=="invite") {
                    if (mine==1) action(root,"应战",command("accept"));
                    action(root,mine==0?"撤回战书":"拒绝",command("decline"));
                }
            } else if (phase=="sealed") {
                action(root,watching.count(id)?"已加入围观":"围观",command("watch"));
                if (integer(m,"stake")>0) info("已押 "+std::to_string(integer(m,"stake"))+" 条");
                else if (integer(state,"fish")>0) for (int i=0;i<2;i++) {
                    const auto sub=builder.submenu(root,"押 "+text(cards[i],"name"));
                    for (int n=1;n<=5 && n<=integer(state,"fish");n++)
                        action(sub,std::to_string(n)+" 条",command("bet").set("side",i).set("stake",n));
                }
            }
        }
        if (!busy) {
            info(boolean(state,"randomStyles")?"应战后双方独立随机流派 · 每场重抽":"等待小聚升级随机流派规则");
            bool any=false;
            for (const auto& f:cloud.friends) if (f.online && f.ranked) {
                action(root,"挑战 "+f.name+" · @"+f.username,Json::object().set("op","challenge").set("peer",f.id));
                any=true;
            }
            if (!any) info("暂无支持正式赛的在线好友");
        }
        auto last = text(state,"last");
        if (!last.empty()) builder.add(root,"回放最近一场",true,[this,last]{ read(last,false); });
    }
};
} // namespace coolcat
