// tests/windows-core/visits 的 C++ 那一半：和 main.swift 跑一模一样的调用、打印一模一样格式的结果，run.sh 逐行比。
#include <cstdint>
#include <cstdio>
#include <optional>
#include <string>
#include <utility>
#include <vector>
#include "Core.hpp"
#include "CatProfileMine.hpp"
#include "FightBrawlFX.hpp"
#include "VisitInteraction.hpp"
#include "VisitNotebook.hpp"
#include "VisitTripLog.hpp"

using namespace coolcat;

namespace {

std::string f(double value) {
    char text[64];
    std::snprintf(text, sizeof(text), "%.4f", value);
    return text;
}
std::string d(double value) { return f(value); }
std::string opt(const std::optional<float>& value) { return value ? f(*value) : "nil"; }
std::string opt(const std::optional<double>& value) { return value ? d(*value) : "nil"; }
std::string opt(const std::optional<int>& value) { return value ? std::to_string(*value) : "nil"; }
std::string opt(const std::optional<std::string>& value) { return value ? *value : "nil"; }
std::string flag(bool value) { return value ? "1" : "0"; }

/// Swift 的 print(a, b, c)：空格隔开
void say(const std::vector<std::string>& parts) {
    std::string line;
    for (size_t i = 0; i < parts.size(); ++i) {
        if (i > 0) line += " ";
        line += parts[i];
    }
    std::printf("%s\n", line.c_str());
}

const Date t0 = 1800000000;
Date at(double seconds) { return t0 + seconds; }

const char* poseName(RoamPose pose) {
    switch (pose) {
        case RoamPose::stand: return "stand";
        case RoamPose::walk: return "walk";
        case RoamPose::run: return "run";
        case RoamPose::crouch: return "crouch";
        case RoamPose::air: return "air";
        case RoamPose::land: return "land";
        case RoamPose::sit: return "sit";
        case RoamPose::peek: return "peek";
        case RoamPose::stalk: return "stalk";
        case RoamPose::wiggle: return "wiggle";
        case RoamPose::climb: return "climb";
        case RoamPose::sign: return "sign";
        case RoamPose::curl: return "curl";
        case RoamPose::pawShake: return "pawShake";
        case RoamPose::bodyShake: return "bodyShake";
        case RoamPose::knockTap: return "knockTap";
        case RoamPose::kick: return "kick";
    }
    return "?";
}

std::string describe(const std::optional<VisitorLook>& look) {
    if (!look) return "nil";
    std::string effects;
    for (size_t i = 0; i < look->effects.size(); ++i) {
        if (i > 0) effects += ",";
        const VisitorEffect& effect = look->effects[i];
        switch (effect.kind) {
            case VisitorEffect::Kind::stars: effects += "stars(" + f(effect.progress) + ")"; break;
            case VisitorEffect::Kind::anger: effects += "anger(" + f(effect.progress) + ")"; break;
            case VisitorEffect::Kind::leash:
                effects += "leash(" + f(effect.stakeOffset) + "," + flag(effect.taut) + ")";
                break;
            case VisitorEffect::Kind::hackles: effects += "hackles"; break;
            case VisitorEffect::Kind::tear: effects += "tear"; break;
            case VisitorEffect::Kind::victory: effects += "victory"; break;
        }
    }
    return std::string(poseName(look->pose)) + " " + f(look->facing) + " " + f(look->offset.x) + " " +
           f(look->offset.y) + " " + f(look->phase) + " " + f(look->air) + " " + f(look->shake) + " " +
           f(look->crouch) + " " + opt(look->feedAge) + " [" + effects + "] " + flag(look->hidden);
}

void dump(const VisitTripLog& log, const std::string& tag) {
    std::string injuries;
    for (size_t i = 0; i < log.injuries.size(); ++i) {
        if (i > 0) injuries += ",";
        injuries += rawValue(log.injuries[i]);
    }
    say({tag, flag(log.isEmpty()), flag(log.gotHurt()), std::to_string(log.hits), std::to_string(log.bullies),
         std::to_string(log.fish), log.leashedAt ? d(*log.leashedAt - t0) : "nil", d(log.leashSpan), opt(log.leashHeld),
         flag(log.brokeFree), log.fightWon ? flag(*log.fightWon) : "nil", injuries});
    for (const std::string& line : log.lines()) say({"  line", line});
}

CatProfile cat(const std::string& name, const std::string& breed = "", CatCoatTheme coat = CatCoatTheme::orangeWhite) {
    CatProfile profile;
    profile.name = name;
    profile.breed = breed;
    profile.coat = rawValue(coat);
    profile.eye = rawValue(EyeColorTheme::warmAmber);
    profile.accessory = rawValue(CatAccessory::none);
    return profile;
}

void dumpBook(const VisitNotebook& book, const std::string& tag) {
    say({tag, std::to_string(book.guests.size()), std::to_string(book.fightsWon), std::to_string(book.fightsLost)});
    for (const VisitGuestEntry& guest : book.recentGuests()) {
        std::string notes;
        const std::vector<std::string> lines = guest.notes();
        for (size_t i = 0; i < lines.size(); ++i) {
            if (i > 0) notes += "/";
            notes += lines[i];
        }
        say({"  guest", guest.name(), guest.profile.coat, std::to_string(guest.visits), std::to_string(guest.hits),
             std::to_string(guest.bullies), std::to_string(guest.fish), std::to_string(guest.leashes),
             std::to_string(guest.beaten), std::to_string(guest.beatUs), d(guest.lastSeen - t0), notes,
             opt(guest.stamp())});
    }
}

}  // namespace

int main() {
    // MARK: - VisitEvent

    say({"# VisitEvent"});
    for (VisitEvent event : VisitEventAllCases()) {
        say({rawValue(event), flag(isReaction(event)), menuTitle(event), "|", guestNotice(event, "小王"), "|",
             VisitEventHomecoming(event, "小王"), "|", d(VisitorReaction::duration(event))});
    }
    {
        const std::optional<VisitEvent> feed = VisitEventFromRaw("feed");
        const std::optional<VisitEvent> nope = VisitEventFromRaw("nope");
        say({"fromRaw", feed ? rawValue(*feed) : "nil", nope ? rawValue(*nope) : "nil"});
    }

    // MARK: - VisitorReaction

    say({"# VisitorReaction"});
    for (VisitEvent event : VisitEventAllCases()) {
        const VisitorReaction reaction{event, 10};
        for (double now : {9.0, 10.0, 10.5, 11.4, 11.8, 13.6, 20.0}) {
            say({rawValue(event), d(now), f(reaction.progress(now)), flag(reaction.isDone(now))});
        }
    }
    for (double already : {0.0, 10.0, 30.0, 45.0, 60.0, 90.0}) {
        say({"extraStay", d(already), d(VisitorReaction::extraStay(already))});
    }

    // MARK: - VisitorLeash

    say({"# VisitorLeash"});
    VisitorLeash leash(Pt{500, 40}, 7, 610, 1.25f);
    say({"room", f(leash.room), d(leash.remaining(100)), d(leash.remaining(700))});
    for (float time = -1; time <= 9; time += 0.25f) {
        const VisitorLeash::Struggle s = leash.struggle(time);
        say({"struggle", f(time), f(s.offset), f(s.facing), flag(s.pulling)});
    }
    const RoamSurface floor{0, 0, 1440, 0};
    const std::vector<std::vector<RoamSurface>> followCases = {
        {RoamSurface{7, 400, 900, 300}}, {RoamSurface{7, 480, 560, 300}}, {RoamSurface{7, 510, 900, 300}},
        {RoamSurface{3, 400, 900, 300}}, {}};
    for (const std::vector<RoamSurface>& surfaces : followCases) {
        VisitorLeash copy = leash;
        copy.follow(surfaces, floor);
        say({"follow", std::to_string(copy.surfaceID), f(copy.stake.x), f(copy.stake.y)});
    }
    leash.stake = Pt{20, 0};
    leash.follow({}, floor);
    say({"follow-edge", std::to_string(leash.surfaceID), f(leash.stake.x), f(leash.stake.y)});
    for (double seconds : {0.0, 0.2, 1.0, 59.01, 60.0, 572.3, 600.0}) {
        say({"countdown", d(seconds), VisitorLeash::countdown(seconds)});
    }

    // MARK: - VisitorLook

    say({"# VisitorLook"});
    const VisitorLeash tied(Pt{0, 0}, 0, 600, 1);
    for (VisitEvent event :
         {VisitEvent::hit, VisitEvent::bully, VisitEvent::feed, VisitEvent::leash, VisitEvent::unleash}) {
        for (double moment : {0.0, 0.3, 0.5, 0.56, 1.0, 1.4, 2.0, 3.6}) {
            for (bool leashed : {false, true}) {
                const std::optional<VisitorLook> look =
                    VisitorLook::make(VisitorReaction{event, 0}, leashed ? std::optional<VisitorLeash>(tied) : std::nullopt,
                                      1, moment, 0.7f);
                say({"react", rawValue(event), d(moment), flag(leashed), describe(look)});
            }
        }
    }
    // Swift：stride(from: 0.0, through: 8.0, by: 0.35)（Double 累加：0.35 × n）
    for (int n = 0; 0.35 * n <= 8.0 + 1e-9; ++n) {
        const float t = static_cast<float>(0.35 * n);
        say({"leashed", f(t), describe(VisitorLook::make(std::nullopt, tied, -1, 0, t))});
    }
    say({"none", describe(VisitorLook::make(std::nullopt, std::nullopt, 1, 0, 0))});

    // MARK: - VisitMemory

    say({"# VisitMemory"});
    VisitMemory memory;
    memory.record(VisitEvent::hit, "alice", std::string("阿橘"), at(0));
    memory.record(VisitEvent::feed, "bob", std::string("煤球"), at(10));
    memory.record(VisitEvent::feed, "bob", at(20));
    memory.record(VisitEvent::bully, "carol", at(30));
    memory.record(VisitEvent::unleash, "dave", std::string("大黄"), at(40));
    memory.record(VisitEvent::feed, "erin", std::string("蓝胖"), at(50));
    for (int i = 0; i < 6; ++i) memory.record(VisitEvent::feed, "frank", std::string("雪球"), at(60));
    memory.record(VisitEvent::leash, "erin", at(70));
    const std::vector<std::string> hosts = {"alice", "bob", "carol", "dave", "erin", "frank", "gina"};
    for (double seconds : {0.0, 100.0, 1800.0, 3599.0, 3600.0, 3640.0, 3700.0, 4000.0}) {
        const Date date = at(seconds);
        std::vector<std::string> weights = {"weights", d(seconds)};
        std::string badges;
        for (const std::string& host : hosts) {
            weights.push_back(host + "=" + d(memory.weight(host, date)) + "/" + flag(memory.isHolding(host, date)));
            badges += "[" + memory.badge(host, date) + "]";
        }
        say(weights);
        say({"badges", badges});
        for (double roll : {0.0, 0.05, 0.2, 0.37, 0.5, 0.66, 0.8, 0.95, 0.999}) {
            say({"pick", d(roll), opt(memory.pick(hosts, date, roll))});
        }
        for (const VisitMemory::Friend& item : memory.friends(date)) {
            say({"friend", item.host, item.name, opt(item.grudgeMinutes), std::to_string(item.fish), d(item.urge)});
        }
        for (const std::string& entry : memory.entries(date)) say({"entry", entry});
    }
    say({"pick-empty", opt(VisitMemory{}.pick({}, t0, 0.5))});

    // MARK: - VisitTripLog

    say({"# VisitTripLog"});
    VisitTripLog log;
    dump(log, "empty");
    log.record(VisitEvent::feed, std::nullopt, at(0));
    dump(log, "fish1");
    log.record(VisitEvent::feed, std::nullopt, at(1));
    log.record(VisitEvent::hit, std::nullopt, at(2));
    dump(log, "fish2-hit");
    log.record(VisitEvent::hit, std::nullopt, at(3));
    log.record(VisitEvent::bully, std::nullopt, at(4));
    log.record(VisitEvent::leash, 42.0, at(5));
    dump(log, "leash42");
    log.record(VisitEvent::unleash, std::nullopt, at(20));
    dump(log, "unleash");
    log.record(VisitEvent::unleash, std::nullopt, at(200));
    dump(log, "unleash-again");
    for (std::optional<double> span : {std::optional<double>{}, std::optional<double>{0.4}, std::optional<double>{59.6},
                                       std::optional<double>{61.0}, std::optional<double>{125.0},
                                       std::optional<double>{600.0}}) {
        VisitTripLog leashLog;
        leashLog.record(VisitEvent::leash, span, at(0));
        dump(leashLog, "span");
        VisitTripLog broken = leashLog;
        broken.breakFree(at(150));
        dump(broken, "broke");
        VisitTripLog finished = leashLog;
        finished.finish(at(700));
        dump(finished, "finished");
    }
    VisitTripLog fight;
    fight.recordFight(false, {FightInjury::bump, FightInjury::limp});
    dump(fight, "lost");
    fight.recordFight(false, {});
    dump(fight, "lost-clean");
    fight.recordFight(true, {FightInjury::blackEye});
    fight.record(VisitEvent::bully, std::nullopt, at(1));
    fight.record(VisitEvent::bully, std::nullopt, at(2));
    dump(fight, "won");
    VisitTripLog nothing;
    nothing.breakFree(at(1));
    nothing.finish(at(2));
    dump(nothing, "nothing");
    const VisitTripRecord record{at(0), "阿橘", fight.lines(), fight.gotHurt()};
    say({"summary", record.summary()});

    // MARK: - VisitNotebook

    say({"# VisitNotebook"});
    VisitNotebook book;
    book.guestArrived(cat("阿橘"), at(0));
    book.guestArrived(cat("阿橘", "", CatCoatTheme::siamese), at(5));
    book.guestArrived(cat("", "美短"), at(6));
    book.guestArrived(cat(""), at(7));
    book.did(VisitEvent::hit, "阿橘");
    book.did(VisitEvent::hit, "阿橘");
    book.did(VisitEvent::bully, "美短");
    book.did(VisitEvent::feed, "同事的猫");
    book.did(VisitEvent::feed, "同事的猫");
    book.did(VisitEvent::leash, "阿橘");
    book.did(VisitEvent::unleash, "阿橘");
    book.did(VisitEvent::hit, "没来过");
    book.fought(true, std::string("阿橘"));
    book.fought(false, std::string("美短"));
    book.fought(false, std::string("美短"));
    book.fought(true, std::nullopt);
    book.fought(false, std::string("没来过"));
    dumpBook(book, "book");
    {
        const std::optional<CatProfile> a = book.look("阿橘");
        const std::optional<CatProfile> b = book.look("nobody");
        say({"look", a ? a->coat : "nil", b ? b->coat : "nil"});
    }
    for (int index = 0; index < 12; ++index) {
        book.guestArrived(cat("客人" + std::to_string(index)), at(100 + static_cast<double>(index)));
    }
    dumpBook(book, "evicted");
    for (int count : {-3, 0, 1, 4, 5, 6, 12, 23}) {
        const TallyMarks::Groups groups = TallyMarks::groups(count);
        say({"tally", std::to_string(count), std::to_string(groups.full), std::to_string(groups.strokes)});
    }

    // MARK: - BrawlFX

    say({"# BrawlFX"});
    const std::vector<std::pair<uint64_t, float>> brawls = {{1, 3.0f}, {42, 3.0f}, {7, 2.2f}, {123456789, 4.5f}};
    for (const auto& [seed, duration] : brawls) {
        const BrawlFX brawl(seed, duration);
        say({"brawl", std::to_string(seed), f(duration), std::to_string(brawl.hits.size()),
             std::to_string(brawl.pokes.size())});
        for (const BrawlFX::Hit& hit : brawl.hits) say({"  hit", f(hit.time), f(hit.angle), hit.label, flag(hit.heavy)});
        for (const BrawlFX::Poke& poke : brawl.pokes) {
            say({"  poke", f(poke.start), f(poke.angle), std::to_string(poke.fighter)});
        }
        // Swift：stride(from: 0.0, through: Double(duration), by: 0.13)
        for (int n = 0; 0.13 * n <= static_cast<double>(duration) + 1e-9; ++n) {
            const float time = static_cast<float>(0.13 * n);
            const std::optional<BrawlFX::SinceHit> last = brawl.sinceLastHit(time);
            say({"  t", f(time), f(brawl.motionTime(time)), flag(brawl.isFrozen(time)), last ? f(last->since) : "nil",
                 last ? f(last->hit.time) : "nil"});
        }
    }
    const std::vector<std::vector<int>> hashes = {{0}, {1, 2}, {3, 4, 5}, {-1, 7, 9}, {100, 2000, 3}};
    for (const std::vector<int>& values : hashes) {
        float hash = 0;
        if (values.size() == 1) hash = SplitMix::hash({values[0]});
        if (values.size() == 2) hash = SplitMix::hash({values[0], values[1]});
        if (values.size() == 3) hash = SplitMix::hash({values[0], values[1], values[2]});
        std::string joined;
        for (size_t i = 0; i < values.size(); ++i) joined += (i > 0 ? "," : "") + std::to_string(values[i]);
        say({"hash", joined, f(hash)});
    }

    // MARK: - 品种名

    say({"# breedName"});
    for (CatCoatTheme coat : {CatCoatTheme::classicBlack, CatCoatTheme::siamese, CatCoatTheme::shorthair,
                              CatCoatTheme::orangeWhite}) {
        say({"breed", breedName(coat)});
    }
    return 0;
}
