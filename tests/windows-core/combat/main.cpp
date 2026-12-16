// Windows 版战斗力 / 体力 / 约架消息 / 八角笼剧本的检查（Mac 上用 clang++ 编，不启动 app）：
// 规则和 Sources/CombatPower.swift 一样；剧本指纹、Swift 编出来的消息和 tests/combat/main.swift 定死的那几份一字不差
#include <cmath>
#include <cstdio>
#include <map>
#include <string>
#include <vector>

#include "ArenaScript.hpp"
#include "BattleReport.hpp"
#include <fstream>
#include "CombatPower.hpp"
#include "FishJar.hpp"
#include "VisitProtocol.hpp"

using namespace coolcat;

namespace {

int failures = 0;

void check(bool condition, const std::string& message) {
    if (!condition) {
        std::fprintf(stderr, "FAIL: %s\n", message.c_str());
        ++failures;
    }
}

bool near(double a, double b) { return std::fabs(a - b) < 1e-9; }

/// 和 tests/combat/main.swift 的 fingerprint 一个写法
std::string fingerprint(const ArenaScript& script) {
    std::string out;
    for (const auto& strike : script.strikes) {
        if (!out.empty()) out += " ";
        out += std::to_string(static_cast<long long>(std::llround(strike.time * 1000)));
        out += strike.attacker == ArenaScript::Side::challenger ? "c" : "d";
        out += std::to_string(strike.damage);
        if (strike.heavy) out += "!";
        if (strike.inCloud) out += "~";
    }
    return out;
}

}  // namespace

int main() {
    using Bout = CombatPower::Bout;

    {
        MemoryDefaults guest;
        AccountCombat account(guest);
        MyCombatPower power(guest, &account);
        MyStamina stamina(guest, 0, &account);
        power.record(Bout::casual, true);
        stamina.spend(Bout::casual, true, 0);
        account.signIn(7);
        check(!account.ready() && stamina.isTired(), "no guest stats before first sync");
        auto state = Json::object().set("power", 42).set("stamina", 62).set("fedToday", 2);
        account.receive(7, state);
        power.record(Bout::challenged, false);
        stamina.spend(Bout::challenged, false, 0);
        stamina.feed(0);
        stamina.tick(600, true);
        account.recordMeal();
        check(power.value() == 42 && stamina.value() == 62 && account.fedToday() == 3, "server owns both values");
        AccountCombat restarted(guest);
        restarted.restore();
        check(restarted.power() == 42 && restarted.stamina() == 62 && restarted.pending().size() == 2, "offline restart");
        auto first = *account.pending()[0].find("event");
        auto last = *account.pending()[1].find("event");
        check(first.dump() == restarted.pending()[0].find("event")->dump() && first.dump() != last.dump(), "stable event IDs");
        restarted.signOut();
        restarted.signIn(8);
        restarted.receive(7, state);
        check(!restarted.ready() && restarted.pending().empty(), "no cross-account events");
        restarted.signIn(7);
        restarted.receive(7, state.set("stamina", 32).set("effortAck", Json::Array{first}));
        check(restarted.pending().size() == 1 && restarted.fedToday() == 3, "partial acknowledgement");
        restarted.receive(7, state.set("stamina", 47).set("effortAck", Json::Array{first, last}).set("fedToday", 3));
        check(restarted.pending().empty() && restarted.fedToday() == 3, "feed acknowledged once");
        account.signOut();
        check(power.value() == 11 && stamina.value() == 90, "guest save preserved");
    }

    // MARK: 规则
    check(CombatPower::delta(Bout::casual, true) == 1 && CombatPower::delta(Bout::casual, false) == -1, "casual ±1");
    check(CombatPower::delta(Bout::friendly, true) == 0 && CombatPower::delta(Bout::friendly, false) == 0,
          "claw friendlies don't move power");
    check(CombatPower::delta(Bout::challenger, true) == 4 && CombatPower::delta(Bout::challenger, false) == -4,
          "even arena bout ±4");
    check(CombatPower::delta(Bout::challenged, true, 0.9) == 1 && CombatPower::delta(Bout::challenged, false, 0.9) == -7,
          "favourite: +1 / −7");
    check(CombatPower::delta(Bout::challenger, true, 0.2) == 6 && CombatPower::delta(Bout::challenger, false, 0.2) == -2,
          "underdog: +6 / −2");
    for (int step = 1; step <= 19; ++step) {
        const double chance = step / 20.0;
        check(CombatPower::delta(Bout::challenger, true, chance) == -CombatPower::delta(Bout::challenged, false, 1 - chance),
              "arena is zero-sum");
    }
    check(Stamina::cost(Bout::friendly, false) == 20, "claw friendlies still tire the grabber");
    check(CombatPower::applying(Bout::challenger, true, 98) == 100, "power caps at 100");
    check(CombatPower::applying(Bout::challenger, false, 4) == 1, "power floors at 1");
    check(near(CombatPower::winChance(10, 10), 0.5), "equal power is a coin flip");
    check(near(CombatPower::winChance(10, 10, true), 0.7), "home edge at equal power is 70%");
    check(near(CombatPower::winChance(30, 10), 0.75), "30 vs 10 wins 75%");
    check(near(CombatPower::winChance(100, 1), CombatPower::maxChance), "odds cap at 95%");
    check(near(CombatPower::winChance(1, 100), CombatPower::minChance), "odds floor at 5%");
    check(near(CombatPower::winChance(20, 20, false, 100, 0), 2.0 / 3), "a tired opponent is easier");
    check(CombatPower::describe(5) == "+5" && CombatPower::describe(-10) == "−10" && CombatPower::describe(0) == "±0",
          "delta wording");
    check(Stamina::cost(Bout::casual, true) == 10 && Stamina::cost(Bout::challenged, false) == 30, "stamina cost");
    check(Stamina::isTired(14) && !Stamina::isTired(15), "tired below 15");

    // MARK: 存档
    const Date t0 = 1'800'000'000;
    MemoryDefaults store;
    MyStamina stamina(store, t0);
    check(stamina.value() == 100, "stamina starts full");
    check(stamina.spend(Bout::casual, false, t0) == PowerChange{100, 80}, "losing a casual fight costs 20");
    stamina.tick(t0 + 10 * 60, true);
    check(stamina.value() == 90, "resting 10 minutes gives back 10");
    stamina.tick(t0 + 20 * 60, false);
    check(stamina.value() == 94, "roaming 10 minutes gives back 4");
    for (int i = 0; i < 3; ++i) stamina.spend(Bout::challenger, false, t0 + 20 * 60);
    check(stamina.value() == 4 && stamina.isTired(), "three lost arena fights leave the cat tired");
    stamina.feed(t0 + 20 * 60);
    check(stamina.value() == 19 && !stamina.isTired(), "a fish gives 15");
    stamina.spend(Bout::casual, false, t0 + 20 * 60);
    check(stamina.value() == 0, "stamina floors at 0");
    check(MyStamina(store, t0 + 50 * 60).value() == 30, "offline time counts as rest");
    check(MyStamina(store, t0 + 50 * 3600).value() == 100, "stamina caps at 100");
    MemoryDefaults powerStore;
    MyCombatPower power(powerStore);
    check(power.value() == 10, "power starts at 10");
    check(power.record(Bout::challenger, true) == PowerChange{10, 14}, "even challenger win +4");
    check(power.record(Bout::challenged, false, 0.9) == PowerChange{14, 7}, "favourite loss −7");
    check(power.record(Bout::friendly, false) == PowerChange{7, 7}, "friendly loss costs nothing");
    check(MyCombatPower(powerStore).value() == 7, "power is saved");

    // MARK: 名片和消息（Swift 编出来的原样解）
    auto profileOf = [](const char* text) { return CatProfile::decode(*Json::parse(text)); };
    const auto old = profileOf(R"({"name":"a","breed":"b","coat":"c","eye":"d","accessory":"e"})");
    check(old && !old->power && CombatPower::of(*old) == 10 && Stamina::of(*old) == 100, "old profiles default");
    const auto wild = profileOf(R"({"name":"a","breed":"b","coat":"c","eye":"d","accessory":"e","power":999,"stamina":-5})");
    check(wild && wild->power == 100 && wild->stamina == 0, "out-of-range power / stamina are clamped");
    const auto junk = profileOf(R"({"name":"a","breed":"b","coat":"c","eye":"d","accessory":"e","power":"lots"})");
    check(junk && !junk->power, "junk power is ignored");

    std::string swiftLines =
        R"({"challenge":{"from":"peer-1","profile":{"accessory":"none","breed":"暹罗","coat":"siamese","stamina":64,"name":"咪","power":37,"eye":"blue"}}})"
        "\n"
        R"({"duel":{"injuries":["bump"],"challengerWins":false,"profile":{"accessory":"none","breed":"暹罗","coat":"siamese","stamina":64,"name":"咪","power":37,"eye":"blue"},"seed":123456}})"
        "\n";
    const auto messages = VisitMessage::drain(swiftLines);
    check(messages.size() == 2, "Swift challenge / duel decode");
    if (messages.size() == 2) {
        const VisitMessage& challenge = messages[0];
        check(challenge.kind == VisitMessage::Kind::challenge && challenge.profile.power == 37 &&
                  challenge.profile.stamina == 64 && challenge.from == std::optional<std::string>("peer-1"),
              "challenge keeps profile and sender");
        const VisitMessage& duel = messages[1];
        check(duel.kind == VisitMessage::Kind::duel && duel.seed == 123456 && !duel.challengerWins &&
                  duel.injuries == std::optional<std::vector<std::string>>(std::vector<std::string>{"bump"}),
              "duel keeps seed, winner and injuries");
        // C++ 编、C++ 解回来一样
        for (const VisitMessage& message : messages) {
            std::string line = message.encodedLine().value_or("");
            const auto back = VisitMessage::drain(line);
            check(back.size() == 1 && back[0] == message, "round-trip " + std::string(VisitMessage::caseName(message.kind)));
        }
    }
    // 围观：Swift 编出来的 ring / prep / ringside / ringResult（scripts/check-combat.sh 那几条）
    std::string ringLines =
        R"({"challenge":{"from":"peer-1","profile":{"eye":"blue","breed":"暹罗","accessory":"none","coat":"siamese","power":37,"stamina":64,"name":"咪"},"ring":true}})"
        "\n"
        R"({"duel":{"challengerWins":true,"prep":10,"seed":9,"profile":{"eye":"blue","breed":"暹罗","accessory":"none","coat":"siamese","power":37,"stamina":64,"name":"咪"}}})"
        "\n"
        R"({"ringside":{"challenger":{"accessory":"none","coat":"siamese","name":"咪","stamina":64,"power":37,"breed":"暹罗","eye":"blue"},"prep":10,"challenged":{"stamina":90,"accessory":"none","name":"煤球","power":12,"coat":"orange","breed":"橘猫","eye":"amber"},"chance":0.75}})"
        "\n"
        R"({"ringResult":{"seed":9,"challengerWins":true}})"
        "\n";
    const auto ringMessages = VisitMessage::drain(ringLines);
    check(ringMessages.size() == 4, "Swift ringside messages decode");
    if (ringMessages.size() == 4) {
        check(ringMessages[0].ring == std::optional<bool>(true), "challenge carries ring");
        check(ringMessages[1].prep == std::optional<double>(10), "duel carries prep");
        const VisitMessage& ring = ringMessages[2];
        check(ring.kind == VisitMessage::Kind::ringside && ring.profile.power == 37 &&
                  ring.opponent.displayName() == "煤球" && near(ring.chance, 0.75) &&
                  ring.prep == std::optional<double>(10),
              "ringside keeps both cards, chance and prep");
        check(ringMessages[3].kind == VisitMessage::Kind::ringResult && ringMessages[3].seed == 9 &&
                  ringMessages[3].challengerWins,
              "ringResult keeps seed and winner");
        for (const VisitMessage& message : ringMessages) {
            std::string line = message.encodedLine().value_or("");
            const auto back = VisitMessage::drain(line);
            check(back.size() == 1 && back[0] == message, "round-trip " + std::string(VisitMessage::caseName(message.kind)));
        }
    }
    // 没写 ring / prep：编出来和以前一样（旧版本照样解得开）
    const std::string plain = VisitMessage::challenge(CatProfile{}, std::string("p")).encodedLine().value_or("");
    check(plain.find("ring") == std::string::npos, "challenge without ring encodes like before");
    std::string brokenRing = R"({"ringside":{"challenger":{"name":"a"},"chance":0.5,"prep":10}})" "\n";
    check(VisitMessage::drain(brokenRing).empty(), "ringside without the challenged card is dropped");

    // MARK: 押注、鱼干罐（和 tests/combat/main.swift 一样）
    check(Wager::payout(2, 0.5) == 4 && Wager::payout(1, 0.25) == 4 && Wager::payout(5, 0.95) == 5 &&
              Wager::payout(3, 0.6) == 5 && Wager::payout(1, 0.01) == 20 && Wager::payout(0, 0.5) == 0,
          "wager payouts");
    check(Wager::describe(0.5) == "×2.0" && Wager::describe(0.25) == "×4.0", "odds label");
    for (int step = 1; step <= 19; ++step) {
        const double chance = step * 0.05;
        for (int stake = 1; stake <= Wager::maxStake; ++stake) {
            const double expected = chance * Wager::payout(stake, chance) - stake;
            check(expected <= 1e-6 && expected > -1, "wager never pays more than fair");
        }
    }
    MemoryDefaults jarStore;
    MyFishJar jar(jarStore, "2026-12-07");
    check(jar.value() == MyFishJar::initial, "jar starts with 10");
    check(jar.take(4, "2026-12-07") && jar.value() == 6, "take 4");
    check(!jar.take(7, "2026-12-07") && jar.value() == 6, "can't take more than there is");
    check(jar.take(6, "2026-12-07") && jar.value() == 0 && !jar.take(1, "2026-12-07"), "empty the jar");
    check(MyFishJar(jarStore, "2026-12-07").value() == 0, "jar is saved, no refill the same day");
    MyFishJar tomorrow(jarStore, "2026-12-08");
    check(tomorrow.value() == MyFishJar::allowance, "next day tops up to 5");
    tomorrow.add(20);
    tomorrow.refill("2026-12-09");
    check(tomorrow.value() == 25, "a full jar isn't topped up");

    std::string missingSeed = R"({"duel":{"challengerWins":true,"profile":{"name":"a"}}})" "\n";
    check(VisitMessage::drain(missingSeed).empty(), "duel without a seed is dropped");
    check(VisitBusyReasonFromRaw("tired") == VisitBusyReason::tired, "tired busy reason");
    check(VisitService::protocolVersion >= VisitService::arenaSince, "arena ships in this protocol version");

    // MARK: 剧本（和 tests/combat/main.swift 定死的指纹一字不差）
    const std::map<std::string, std::string> golden = {
        {"1 true", "5239c15 5917c14 6503d33! 7850c8~ 8300d17~ 8750c12~ 9200c8~ 10403c10 11092c7 11755c26!"},
        {"1 false", "5239d15 5917d14 6503c33! 7850d8~ 8300c17~ 8750d12~ 9200d8~ 10403d10 11092d7 11755d26!"},
        {"42 true", "5169d16 5833c8 6491d18 7850c17~ 8300c8~ 8750c13~ 9200c13~ 10355d12 11104c10 11676c31!"},
        {"42 false", "5169c16 5833d8 6491c18 7850d17~ 8300d8~ 8750d13~ 9200d13~ 10355c12 11104d10 11676d31!"},
        {"20261203 true", "5269c14 5869c12 6500d23! 7850c22!~ 8300d22!~ 8750c12~ 9200c9~ 10393d21 11073d16 11679c31!"},
        {"20261203 false", "5269d14 5869d12 6500c23! 7850d22!~ 8300c22!~ 8750d12~ 9200d9~ 10393c21 11073c16 11679d31!"},
        {"2147483000 true", "5174d12 5869d9 6522c20 7850c13~ 8300d15~ 8750c12~ 9200d15~ 10362c20 11096d13 11659c35!"},
        {"2147483000 false", "5174c12 5869c9 6522d20 7850d13~ 8300c15~ 8750d12~ 9200c15~ 10362d20 11096c13 11659d35!"},
    };
    for (const auto& [key, expected] : golden) {
        const size_t space = key.find(' ');
        const long long seed = std::stoll(key.substr(0, space));
        const std::string actual = fingerprint(ArenaScript(seed, key.substr(space + 1) == "true"));
        check(actual == expected, "fingerprint " + key + ": " + actual);
    }
    for (int seed = 100; seed < 160; ++seed) {
        for (const bool challengerWins : {true, false}) {
            const ArenaScript script(seed, challengerWins);
            const std::string tag = "seed " + std::to_string(seed);
            check(script == ArenaScript(seed, challengerWins), tag + ": deterministic");
            check(script.strikes.size() == 10, tag + ": ten strikes");
            check(script.strikes.back().attacker == script.winner() && script.strikes.back().heavy,
                  tag + ": the winner lands a heavy last blow");
            check(script.health(script.loser(), ArenaScript::roundsEnd) == 0, tag + ": the loser is out of health");
            const double left = script.health(script.winner(), ArenaScript::roundsEnd);
            check(left >= 15 && left <= 100, tag + ": the winner keeps 15…100 health");
        }
    }
    // MARK: 准备时间（和 tests/combat/main.swift 一样）
    const ArenaScript prepped(20261203, false, 10);
    check(prepped.strikes == ArenaScript(20261203, false).strikes, "prep doesn't change strikes");
    check(near(prepped.totalDuration(), ArenaScript::duration + 10) && near(prepped.betsClose(), ArenaScript::introEnd + 10),
          "prep adds ten seconds before the face-off");
    check(prepped.scriptTime(1.5) == 1.5, "before the intro ends nothing moves");
    const double frozen = prepped.scriptTime(ArenaScript::introEnd + 5);
    check(frozen < ArenaScript::introEnd && frozen > ArenaScript::introEnd - 0.01 &&
              prepped.phase(frozen) == ArenaScript::Phase::intro,
          "prep freezes on the intro");
    check(std::fabs(prepped.scriptTime(prepped.betsClose() + 1) - (ArenaScript::introEnd + 1)) < 1e-6,
          "after prep the timeline shifts back");
    const auto remaining = prepped.prepRemaining(ArenaScript::introEnd + 3);
    check(remaining && std::fabs(*remaining - 7) < 1e-6, "countdown");
    check(!prepped.prepRemaining(1) && !prepped.prepRemaining(prepped.betsClose()), "no countdown outside");
    check(ArenaScript(1, true, 999).prep == ArenaScript::maxPrep && ArenaScript(1, true, -3).prep == 0 &&
              ArenaScript(1, true, std::nan("")).prep == 0,
          "prep is clamped");
    double last = -1;
    for (int step = 0; step <= static_cast<int>(prepped.totalDuration() * 20); ++step) {
        const double mapped = prepped.scriptTime(step / 20.0);
        check(mapped >= last - 1e-6, "script time never runs backwards");
        last = mapped;
    }

    const ArenaScript sample(7, true);
    for (const auto& battle : {sample,prepped}) {
        const double intro = battle.prep>0 ? 17.2 : 11.5;
        check(near(battle.playbackTime(intro),4.4),"first round after opening");
        check(near(battle.playbackTime(battle.playbackDuration()),ArenaScript::duration),"full exit");
        for (int tick=0; tick<int(intro*60); ++tick) {
            double t=battle.playbackTime(tick/60.);
            check(t<4.4 && battle.health(ArenaScript::Side::challenger,t)==100 &&
                battle.health(ArenaScript::Side::challenged,t)==100,"no damage before FIGHT");
        }
    }
    check(sample.fighter(ArenaScript::Side::challenger, 0.5).hidden, "fighters are hidden while the cage drops");
    check(sample.fighter(ArenaScript::Side::challenger, ArenaScript::introEnd).x < 0, "challenger on the left");
    const double cloudMid = ArenaScript::roundStart(ArenaScript::cloudRound) + ArenaScript::bannerTime + 1;
    check(sample.cloudTime(cloudMid) && sample.fighter(ArenaScript::Side::challenged, cloudMid).hidden,
          "fighters vanish into the dust cloud");

    if (auto path = std::getenv("COOLCAT_TEST_REPORTS")) {
        std::ifstream in(path);
        std::string payload;
        std::getline(in,payload);
        auto reports = Json::parse(payload);
        check(reports && reports->asObject() && reports->asObject()->size()==4, "official fixtures");
        if (reports && reports->asObject()) for (const auto& entry:*reports->asObject()) {
            auto a = ranked::parse(entry.second,1), b = ranked::parse(entry.second,2), c = ranked::parse(entry.second,3);
            check(a && b && c, "server battle decoding");
            if (!a || !b || !c) continue;
            auto& script = a->match.script;
            check(script==b->match.script && script==c->match.script && b->match.mirror()==-1, "mirrored ranked scripts");
            check(script.rageAfter.size()==script.strikes.size(),"official rage timeline");
            check(!script.cloudTime(8), "no local cloud round");
            check(script.phase(script.fightEnd())==(script.knockout ? ArenaScript::Phase::knockout : ArenaScript::Phase::result),
                  "no fake KO on decision");
            for (const auto& part:script.contacts) {
                const auto side = part.target==0 ? ArenaScript::Side::challenger : ArenaScript::Side::challenged;
                check(script.health(side,part.ms/1000.0)==part.hp,"exact contact HP");
            }
        }
    }
    if (failures > 0) {
        std::fprintf(stderr, "%d windows combat check(s) failed\n", failures);
        return 1;
    }
    std::printf("windows combat checks: PASS\n");
    return 0;
}
