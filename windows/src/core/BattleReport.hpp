#pragma once

#include "ArenaMatch.hpp"
#include "../../../shared/Arcade/XiaoheiArena.h"
#include "CloudVisitClient.hpp"

namespace coolcat::ranked {
using cloudjson::array;
using cloudjson::boolean;
using cloudjson::integer;
using cloudjson::text;

inline double number(const Json& j,const char* key) {
    const auto* v = j.find(key);
    return v ? v->asDouble().value_or(0) : 0;
}
inline CatProfile fighter(const Json& j) {
    CatProfile p;
    p.name = CatProfile::cleanName(text(j,"name"));
    p.breed = text(j,"breed");
    p.coat = text(j,"coat");
    p.eye = text(j,"eye");
    p.accessory = text(j,"accessory");
    if (!text(j,"petID").empty()) p.petID = text(j,"petID");
    if (auto spec=j.find("petSpec")) p.petSpec=PetSpec::decode(*spec);
    if (auto santa=j.find("siameseSanta")) p.siameseSanta=santa->asBool();
    bool ok=true;
    p.injuries=codable::optionalStringArray(j,"injuries",ok);
    if (p.injuries && p.injuries->size()>8) p.injuries->resize(8);
    p.power = static_cast<int>(integer(j,"power"));
    p.stamina = static_cast<int>(integer(j,"stamina"));
    return p;
}

inline int participant(const Json& m,int64_t me) {
    const auto& cards = array(m,"fighters");
    for (int i=0; i<2 && i<static_cast<int>(cards.size()); ++i)
        if (integer(cards[i],"uid")==me) return i;
    return -1;
}

inline std::string label(const Json& e,int damage,bool xiaohei=false) {
    if (boolean(e,"miss")) return "闪避";
    if (boolean(e,"parry")) return "格挡";
    const auto key = text(e,"actionId");
    const int move=xiaohei?xhMove(key.c_str()):0;
    const std::string name = move ? xhTitle(move) : key=="claws" ? "幻影连爪" : key=="moon" ? "月牙突袭" :
        key=="counter" ? "极限反击" : key=="finale" ? "星夜狂舞" : key=="decider" ? "抢先命中" : "";
    return (boolean(e,"crit") ? "暴击 " : "") + name + " −" + std::to_string(damage);
}

struct Playback {
    ArenaMatch match;
    PowerChange stamina;
    double playAt;
};

inline std::optional<Playback> parse(const Json& m,int64_t me) {
    const auto& cards = array(m,"fighters");
    const auto& awards = array(m,"awards");
    const auto* report = m.find("report");
    if (integer(m,"rulesVersion")!=2 || text(m,"phase")!="done" || cards.size()!=2 || awards.size()!=2 ||
        !report || !report->find("winner") || number(m,"playAt")<=0) return std::nullopt;
    const auto& events = array(*report,"events");
    const auto winner = integer(*report,"winner");
    const auto reason = text(*report,"endReason");
    if (events.empty() || events.size()>13 || winner<0 || winner>1 ||
        (reason!="ko" && reason!="points" && reason!="decider")) return std::nullopt;
    Playback result{};
    auto& match = result.match;
    auto& s = match.script;
    s.challengerWins = winner==0;
    s.knockout = reason=="ko";
    std::array<int,2> hp{100,100};
    int last = 4399;
    for (const auto& event:events) {
        const auto actor = integer(event,"actor"), round = integer(event,"round");
        const auto start = integer(event,"startMs"), contact = integer(event,"contactMs");
        const auto& parts = array(event,"parts");
        const auto& after = array(event,"hp");
        if (actor<0 || actor>1 || integer(event,"target")!=1-actor || round<1 || round>6 ||
            integer(event,"seq")!=static_cast<int64_t>(s.strikes.size()) || start<=last ||
            contact<=start || contact>20000 || after.size()!=2 || parts.empty() || parts.size()>3 ||
            hp[0]<=0 || hp[1]<=0) return std::nullopt;
        const int target = 1-static_cast<int>(actor);
        const int before = hp[target];
        last = static_cast<int>(start);
        if (s.roundStarts.empty() || s.roundStarts.back().first!=round)
            s.roundStarts.emplace_back(static_cast<int>(round),last);
        for (const auto& part: parts) {
            const auto ms = integer(part,"ms"), damage = integer(part,"damage");
            if (ms<=last || ms>contact || damage<0 || damage>hp[target]) return std::nullopt;
            hp[target] -= static_cast<int>(damage);
            last = static_cast<int>(ms);
            s.contacts.push_back({last,target,hp[target]});
        }
        const int damage = before-hp[target];
        if (last!=contact || damage!=integer(event,"damage") || (damage==0)!=boolean(event,"miss") ||
            hp[0]!=after[0].asInt() || hp[1]!=after[1].asInt()) return std::nullopt;
        const auto& rage = array(event,"rage");
        if (rage.size()!=2) return std::nullopt;
        std::array<int,2> values{rage[0].asInt().value_or(-1),rage[1].asInt().value_or(-1)};
        for (int v : values) if (v<0 || v>100) return std::nullopt;
        s.rageAfter.push_back(values);
        s.actions.push_back({start/1000.0,text(event,"actionId"),boolean(event,"miss")});
        s.strikes.push_back({contact/1000.0,actor==0 ? ArenaScript::Side::challenger : ArenaScript::Side::challenged,
            damage,boolean(event,"crit") || text(event,"actionId")=="finale",false,label(event,damage,xhPet(text(cards[actor],"petID").c_str())!=0)});
    }
    if (hp[winner]<=hp[1-winner] || (s.knockout && hp[1-winner]!=0)) return std::nullopt;
    const int mine = participant(m,me);
    const int i = std::max(0,mine), j = 1-i;
    const CatProfile left = fighter(cards[i]);
    match.myName = left.displayName();
    match.mySide = i==0 ? ArenaScript::Side::challenger : ArenaScript::Side::challenged;
    match.leftCat = left;
    match.opponent = fighter(cards[j]);
    match.myPower = {*left.power,static_cast<int>(integer(awards[i],"power"))};
    match.theirPower = {*match.opponent.power,static_cast<int>(integer(awards[j],"power"))};
    result.stamina = {*left.stamina,static_cast<int>(integer(awards[i],"stamina"))};
    result.playAt = number(m,"playAt");
    std::string summary = reason=="ko" ? "击倒" : reason=="points" ? "血量判定" : "加赛";
    if (mine>=0) summary += " · 经验 +" + std::to_string(integer(awards[i],"xp")) +
        " · 体力 " + std::to_string(result.stamina.after);
    else summary += " · 押 " + std::to_string(integer(m,"stake")) + " 条 · 返还 " + std::to_string(integer(m,"payout")) + " 条";
    match.spectatorResult = SpectatorResult{fighter(cards[winner]).displayName()+" 胜",
        mine<0 ? integer(m,"stake")==0 || integer(m,"payout")>0 : mine==winner,summary};
    return result;
}
} // namespace coolcat::ranked
