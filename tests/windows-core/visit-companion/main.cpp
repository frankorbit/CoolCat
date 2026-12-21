// tests/windows-core/visit-companion 的 C++ 那一半：windows/src/win/VisitCompanion.hpp（VisitCompanionT<P>）接上假连接、
// 假窗口、假时钟，跑和 main.swift 一模一样的一串调用（敲门 / 来吧 / 婉拒 / 应门 / 进门 / 叫回来 / 走了 / 已读 / 遇到了事 /
// 打了架、超时、拴绳、打架、陪玩的玩伴），打印发出去的消息、冒的气泡和状态，run.sh 逐行比。
// 不碰窗口、网络：VisitCompanion 的平台参数换成这里的 TestPlatform。
#include <cstdio>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>
#include "../../../windows/src/core/BuiltInPets.hpp"
#include "../../../windows/src/win/VisitCompanion.hpp"

using namespace coolcat;

namespace {

double fakeNow = 1000;

std::string f1(double value) {
    char text[64];
    std::snprintf(text, sizeof(text), "%.1f", value);
    return text;
}
std::string opt(const std::optional<std::string>& value) { return value ? *value : "nil"; }
std::string flag(bool value) { return value ? "1" : "0"; }
void line(const std::string& text) { std::printf("%s\n", text.c_str()); }

std::string describe(const VisitMessage& m) {
    switch (m.kind) {
        case VisitMessage::Kind::knock:
            return "knock name=" + m.profile.displayName() + " v=" + (m.version ? std::to_string(*m.version) : "nil") +
                   " letter=" + opt(m.letter) + " style=" + opt(m.style) +
                   " image=" + (m.image ? std::to_string(m.image->size()) : "nil");
        case VisitMessage::Kind::welcome: return "welcome";
        case VisitMessage::Kind::answering: return "answering";
        case VisitMessage::Kind::busy: return "busy reason=" + opt(m.reason);
        case VisitMessage::Kind::enter: return "enter";
        case VisitMessage::Kind::recall: return "recall";
        case VisitMessage::Kind::read: return "read";
        case VisitMessage::Kind::happened:
            return "happened event=" + m.event + " seconds=" + (m.seconds ? f1(*m.seconds) : "nil");
        case VisitMessage::Kind::fought: {
            std::string list = "nil";
            if (m.injuries) {
                list.clear();
                for (size_t i = 0; i < m.injuries->size(); ++i) list += (i ? "," : "") + (*m.injuries)[i];
            }
            return "fought won=" + flag(m.won) + " injuries=" + list;
        }
        case VisitMessage::Kind::bye: return "bye reply=" + opt(m.reply);
        case VisitMessage::Kind::grab: return "grab from=" + opt(m.from);
        case VisitMessage::Kind::grabbed:
            return "grabbed name=" + m.profile.displayName() + " v=" + (m.version ? std::to_string(*m.version) : "nil");
        case VisitMessage::Kind::challenge:
            return "challenge name=" + m.profile.displayName() + " from=" + opt(m.from) +
                   " ring=" + (m.ring ? flag(*m.ring) : "nil");
        case VisitMessage::Kind::duel:
            return "duel name=" + m.profile.displayName() + " seed=" + std::to_string(m.seed) +
                   " challengerWins=" + flag(m.challengerWins) + " prep=" + (m.prep ? f1(*m.prep) : "nil");
        case VisitMessage::Kind::ringside:
            return "ringside challenger=" + m.profile.displayName() + " challenged=" + m.opponent.displayName() +
                   " chance=" + f1(m.chance) + " prep=" + f1(m.prep.value_or(0));
        case VisitMessage::Kind::ringResult:
            return "ringResult seed=" + std::to_string(m.seed) + " challengerWins=" + flag(m.challengerWins);
    }
    return "?";
}

// MARK: - Fakes

class FakeLink {
public:
    explicit FakeLink(std::string label) : label(std::move(label)) {}
    std::string label;
    std::function<void(const VisitMessage&)> onMessage;
    std::function<void()> onClose;
    bool closed = false;
    bool pendingClose = false;
    /// 假连接都算连上过（两边一样）
    bool didConnect() const { return true; }
    bool usesRelay() const { return false; }

    void start() {}
    void send(const VisitMessage& message, bool thenClose = false) {
        if (closed) return;
        line("send " + label + " " + describe(message) + (thenClose ? " +close" : ""));
        if (thenClose) pendingClose = true;
    }
    void close() {
        if (closed) return;
        line("close " + label);
        finish();
    }
    /// 没 start 过的 cancel：悄悄关掉、不回调（两边一样）
    void cancelConnection() {
        line("cancel " + label);
        closed = true;
    }
    /// 对方发来一条
    void deliver(const VisitMessage& message) {
        if (closed) return;
        auto handler = onMessage;
        if (handler) handler(message);
    }
    /// 对方断了
    void remoteClose() {
        if (closed) return;
        line("remote-close " + label);
        finish();
    }

private:
    void finish() {
        if (closed) return;
        closed = true;
        onMessage = nullptr;
        auto handler = std::move(onClose);
        onClose = nullptr;
        if (handler) handler();
    }
};

std::vector<std::shared_ptr<FakeLink>> allLinks;

/// 模拟消息循环转一圈：thenClose 的那些发完了，关掉（Swift 那边是 send 完成后异步 close）
void flush() {
    std::vector<std::shared_ptr<FakeLink>> links = allLinks;
    for (auto& link : links) {
        if (link->pendingClose && !link->closed) link->close();
    }
}

struct FakeNetwork {
    struct Peer {
        std::string id;
        std::string name;
        int version = 1;
        VisitDoorMode door = VisitDoorMode::open;
        bool clawAware = false;
        bool arenaAware = false;
        bool ringAware = false;
        std::optional<int> power = std::nullopt;
        int64_t cloudUserID = 0;
        std::optional<int> stamina = std::nullopt;
        bool acceptsChallenges() const { return arenaAware; }
        bool canKnock() const { return door == VisitDoorMode::closed && version >= VisitService::knockSince; }
        bool canVisit() const { return door == VisitDoorMode::open || canKnock(); }
        bool acceptsLetters() const { return version >= VisitService::lettersSince; }
        bool acceptsLetterImages() const { return version >= VisitService::letterImagesSince; }
    };
    std::function<void(const std::vector<Peer>&)> onPeersChanged;
    std::function<void(std::shared_ptr<FakeLink>)> onIncoming;
    std::function<void(const std::optional<std::string>&)> onStatusChanged;
    std::vector<Peer> peerList;
    std::optional<std::string> problemText;
    int connections = 0;
    /// 和 Swift 桩的 myID 一样
    std::string myID = "TEST";

    const std::vector<Peer>& peers() const { return peerList; }
    const std::optional<std::string>& problem() const { return problemText; }
    void start(const std::string& name, VisitDoorMode door) { line("net start " + name + " " + rawValue(door)); }
    void stop() { line("net stop"); }
    void refreshAdvertisement() { line("net refresh"); }
    std::shared_ptr<FakeLink> connect(const Peer& peer) {
        auto link = std::make_shared<FakeLink>("to" + std::to_string(++connections) + "-" + peer.name);
        allLinks.push_back(link);
        return link;
    }
};

struct FakeBubble {
    std::function<void()> onReply;
    std::function<void()> onDismiss;
    std::function<void()> onImageClick;
    void update(const VisitBubbleContent&) {}
    void setOpenProgress(float) {}
    void orderOut() {}
    bool isVisible() const { return false; }
    bool isHovered() const { return false; }
    void place(Pt, const Rect&, float) {}
    Rect frame() const { return {}; }
    void applyWindowLevelAndBehavior() {}
};

struct FakeNoteOverlay {
    std::function<void()> onAcknowledge;
    std::function<void()> onReply;
    std::function<void()> onImageClick;
    FakeNoteOverlay(const std::string&, const std::string&, bool, std::optional<CanvasImage>) {}
    void present(const RoamScreen&) {}
    void dismiss() {}
    void applyWindowLevelAndBehavior() {}
};

struct FakeUrgentOverlay {
    std::function<void()> onAcknowledge;
    std::function<void()> onReply;
    FakeUrgentOverlay(const std::string&, const std::string&, bool) {}
    void present(const RoamScreen&) {}
    void step(double) {}
    void dismiss() {}
    bool isControlHovered() const { return false; }
    void applyWindowLevelAndBehavior() {}
};

struct FakeDecor {
    std::vector<std::string> signLines;
    std::optional<Trinket> trinket;
    std::optional<VisitorLook> look;
    std::optional<Pt> base;
    std::string tagSuffix;
    bool clickable = false;
    bool santaHat = false;
    float pawSnow = 0;
    float kickTime = 0;
    float kickAngle = 0;
    float petting = 0;
    std::optional<float> musicBeat;
    bool musicNotes = false;
    bool headphones = false;
    std::unordered_set<FightInjury> injuries;
};

struct FakeRoamWin {
    std::function<void(Pt)> onClick;
    bool isHovered() const { return false; }
    bool isVisible() const { return false; }
    void orderOut() {}
    void orderFrontRegardless() {}
    Rect frame() const { return {}; }
    void show(const RoamDirector&, const CatProfile&, float, float, const FakeDecor&) {}
    void applyWindowLevelAndBehavior() {}
};

struct FakeClawWin {
    bool visible = false;
    void show(const ClawRig::Frame&, float, float) { visible = true; }
    void orderOut() { visible = false; }
    bool isVisible() const { return visible; }
    void applyWindowLevelAndBehavior() {}
};

struct FakeArenaWin {
    bool visible = false;
    void show(const ArenaMatch&, double, const Rect&, float, bool onScreen) { visible = onScreen; }
    void orderOut() { visible = false; }
    Pt myFeetOnScreen(const ArenaMatch&, double) const { return {}; }
};

struct FakeRingsideWin {
    bool visible = false;
    std::function<void(ArenaScript::Side)> onBet;
    std::function<void()> onDismiss;
    void show(const ArenaMatch&, double, const RingsideBar&, const Rect&, float) { visible = true; }
    void orderOut() { visible = false; }
    bool isVisible() const { return visible; }
};

struct FakeFightCloud {
    void setFighters(std::pair<FightArt::Fighter, FightArt::Fighter>) {}
    void render(const FightCloudScene&, Pt, float) {}
    void orderOut() {}
};

struct TestPlatform {
    using Network = FakeNetwork;
    using Link = FakeLink;
    using Bubble = FakeBubble;
    using NoteOverlay = FakeNoteOverlay;
    using UrgentOverlay = FakeUrgentOverlay;
    using RoamWin = FakeRoamWin;
    using Decor = FakeDecor;
    using FightCloud = FakeFightCloud;
    using ClawWin = FakeClawWin;
    using ArenaWin = FakeArenaWin;
    using RingsideWin = FakeRingsideWin;
    static double mediaTime() { return fakeNow; }
    static std::optional<std::string> encodeLetterImage(const CanvasImage&) { return std::nullopt; }
    static std::optional<std::vector<uint8_t>> validatedLetterImage(const std::string&) { return std::nullopt; }
    static std::optional<CanvasImage> letterImage(const std::vector<uint8_t>&) { return std::nullopt; }
    static void showImage(const CanvasImage&, std::optional<std::vector<uint8_t>>, const std::string&) {}
    static Pt mouseLocation() { return Pt{-100000, -100000}; }
    static RoamScreen screenContaining(Pt) {
        RoamScreen screen;
        screen.frame = Rect{0, 0, 1440, 900};
        screen.visibleFrame = Rect{0, 0, 1440, 900};
        return screen;
    }
    static void popUpMenu(const std::vector<VisitActionItem>&, Pt) {}
};

using Companion = VisitCompanionT<TestPlatform>;
using Peer = FakeNetwork::Peer;

std::optional<VisitBusyReason> busyNow;

// MARK: - Printing

std::string tripStateName(Companion::TripState state) {
    switch (state) {
        case Companion::TripState::knocking: return "knocking";
        case Companion::TripState::going: return "going";
        case Companion::TripState::away: return "away";
        case Companion::TripState::snatched: return "snatched";
    }
    return "?";
}

std::string injuryList(const std::unordered_set<FightInjury>& set) {
    std::vector<std::string> raw;
    for (const FightInjury injury : set) raw.push_back(rawValue(injury));
    std::sort(raw.begin(), raw.end());
    std::string out;
    for (size_t i = 0; i < raw.size(); ++i) out += (i ? "," : "") + raw[i];
    return out.empty() ? "-" : out;
}

void state(Companion& c, const std::string& tag) {
    line("== " + tag);
    if (const auto& trip = c.trip()) {
        line("trip " + tripStateName(trip->state) + " host=" + trip->hostName + " letter=" + opt(trip->letter) +
             " style=" + (trip->noteStyle ? rawValue(*trip->noteStyle) : "nil") + " answering=" + flag(trip->answering) +
             " read=" + flag(trip->letterRead) + " leashedUntil=" + (trip->leashedUntil ? f1(*trip->leashedUntil) : "nil") +
             " unleashed=" + flag(trip->unleashed) + " events=" + std::to_string(trip->eventCount) +
             " last=" + (trip->lastEvent ? rawValue(*trip->lastEvent) : "nil") +
             " fight=" + (trip->fightResult ? flag(*trip->fightResult) : "nil") + " since=" + f1(trip->since) +
             " extra=" + f1(trip->extraStay) + " lines=" + std::to_string(trip->log.lines().size()));
    } else {
        line("trip none");
    }
    const auto knock = c.knocking();
    line("out=" + flag(c.isOut()) + " exit=" + flag(c.exitEdge().has_value()) + " carrying=" + flag(c.isCarryingLetter()) +
         " knocking=" + (knock ? knock->hostName + "/" + flag(knock->hasLetter) + "/" + flag(knock->answering) : "nil") +
         " leashedLeft=" + (c.leashedLeft() ? f1(*c.leashedLeft()) : "nil"));
    line("pending=" + std::to_string(c.pendingGuests.size()) + " knockReq=" +
         (c.knockRequest ? c.knockRequest->guest.profile.displayName() : "nil") + " awaiting=" +
         std::to_string(c.awaitingKnock.size()) + " incoming=" + std::to_string(c.incoming.size()) +
         " visitors=" + std::to_string(c.visitors.size()));
    for (const auto& v : c.visitors) {
        line("visitor " + v.profile.displayName() + " leaving=" + flag(v.leaving) + " letter=" + opt(v.letter) +
             " style=" + rawValue(v.noteStyle) + " reply=" + opt(v.reply) + " ack=" + flag(v.readAckSent) +
             " bubble=" + flag(v.bubble != nullptr) + " dismissed=" + flag(v.bubbleDismissed) +
             " closed=" + flag(v.overlayClosed) + " v=" + std::to_string(v.version) +
             " reaction=" + (v.reaction ? rawValue(v.reaction->event) : "nil") +
             " queued=" + (v.queued ? rawValue(*v.queued) : "nil") +
             " leash=" + (v.leash ? f1(v.leash->until) : "nil") + " injuries=" + injuryList(v.injuries) +
             " arrived=" + f1(v.arrived) + " extra=" + f1(v.extraStay));
    }
    std::string active;
    for (const auto& info : c.activeVisitors()) {
        active += info.name + (info.note ? "+note" : "") + (info.hasReplied ? "+replied" : "") + " ";
    }
    line("active=" + active);
    line("homeReply=" + (c.homeReply ? c.homeReply->hostName + ":" + c.homeReply->text : std::string("nil")) +
         " tripNote=" +
         (c.tripNote ? opt(c.tripNote->content.header) + "//" + c.tripNote->content.text + "//" +
                           flag(c.tripNote->home) + "//" + f1(c.tripNote->duration)
                     : std::string("nil")) +
         " history=" + std::to_string(c.tripHistory.size()));
    std::string mail;
    for (const auto& letter : c.mailbox.letters()) mail += letter.from + ":" + letter.text + " ";
    line("mailbox=" + mail);
    std::string guests;
    for (const auto& guest : c.notebook.recentGuests()) {
        guests += guest.name() + "(";
        const auto notes = guest.notes();
        for (size_t i = 0; i < notes.size(); ++i) guests += (i ? "," : "") + notes[i];
        guests += ") ";
    }
    line("notebook won=" + std::to_string(c.notebook.fightsWon) + " lost=" + std::to_string(c.notebook.fightsLost) +
         " guests=" + guests);
    line("myInjuries=" + injuryList(MyInjuries::shared().state.current(now())) + " fight=" +
         (c.fight ? flag(c.fight->hostWins) : "nil") + " fightRequest=" + flag(c.fightRequest.has_value()) +
         " replying=" + flag(c.replyingToVisitorID.has_value()));
}

std::string poseName(RoamPose pose) {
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

std::string lookText(const std::optional<VisitorLook>& look) {
    if (!look) return "nil";
    std::string effects;
    for (const VisitorEffect& effect : look->effects) {
        switch (effect.kind) {
            case VisitorEffect::Kind::stars: effects += "stars(" + f1(effect.progress) + ")"; break;
            case VisitorEffect::Kind::anger: effects += "anger"; break;
            case VisitorEffect::Kind::leash: effects += "leash"; break;
            case VisitorEffect::Kind::hackles: effects += "hackles"; break;
            case VisitorEffect::Kind::tear: effects += "tear"; break;
            case VisitorEffect::Kind::victory: effects += "victory"; break;
        }
        effects += ";";
    }
    return "pose=" + poseName(look->pose) + " facing=" + f1(look->facing) + " hidden=" + flag(look->hidden) +
           " crouch=" + f1(look->crouch) + " effects=" + effects;
}

void printItems(const std::string& tag, const std::optional<std::vector<VisitActionItem>>& items) {
    if (!items) {
        line(tag + " nil");
        return;
    }
    for (const auto& item : *items) {
        line(tag + " " + (item.separator ? std::string("---") : item.title + " [" + flag(item.enabled) + "]"));
    }
}

CatProfile guestProfile(const std::string& name) {
    CatProfile profile;
    profile.name = name;
    profile.breed = "大橘";
    profile.coat = "orangeWhite";
    profile.eye = "warmAmber";
    profile.accessory = "none";
    return profile;
}

std::shared_ptr<FakeLink> incoming(Companion& c, const std::string& label) {
    auto link = std::make_shared<FakeLink>(label);
    allLinks.push_back(link);
    c.network.onIncoming(link);
    return link;
}

void advance(double seconds) {
    fakeNow += seconds;
    line("-- t=" + f1(fakeNow));
}

/// 客人猫落了地（站在屏幕底边 x 处）：不跑漫游（随机数两边不一样），直接摆好
void ground(Companion& c, size_t index, float x) {
    c.visitors[index].roam.isHome = false;
    c.visitors[index].roam.pos = Pt{x, 0};
    c.visitors[index].roam.surfaceID = 0;
}

RoamWorld testWorld() {
    RoamWorld world;
    world.floor = RoamSurface{0, 0, 1440, 0};
    world.scale = 1;
    world.screenTop = 900;
    return world;
}

const FakeRoamWin* windowOf(Companion& c, size_t index) { return c.visitors[index].window.get(); }

}  // namespace

// MARK: - 机械飞爪

ClawScene makeClawScene() {
    ClawScene scene;
    scene.unit = 1;
    scene.top = 900;
    scene.launchSpot = Pt{300, 400};
    scene.dropSpot = Pt{700, 300};
    scene.time = 0;
    return scene;
}
const ClawScene clawScene = makeClawScene();
std::optional<VisitBusyReason> snatchBlockNow;

std::string preyText(const std::optional<CatProfile>& p) {
    if (!p) return "nil";
    return p->displayName() + "/" + p->breed + "/" + opt(p->petID) + "/" + p->coat + "/" + (p->injuries ? "hurt" : "-");
}

std::string stageName(ClawGrabPlan::Stage stage) {
    switch (stage) {
        case ClawGrabPlan::Stage::launching: return "launching";
        case ClawGrabPlan::Stage::fishing: return "fishing";
        case ClawGrabPlan::Stage::delivering: return "delivering";
        case ClawGrabPlan::Stage::missing: return "missing";
    }
    return "?";
}

std::string standInName(ClawGrabPlan::StandIn standIn) {
    switch (standIn) {
        case ClawGrabPlan::StandIn::oldVersion: return "oldVersion";
        case ClawGrabPlan::StandIn::unreachable: return "unreachable";
        case ClawGrabPlan::StandIn::demo: return "demo";
    }
    return "?";
}

std::string missionName(ClawRig::Mission mission) {
    switch (mission) {
        case ClawRig::Mission::snatch: return "snatch";
        case ClawRig::Mission::launch: return "launch";
        case ClawRig::Mission::deliver: return "deliver";
        case ClawRig::Mission::miss: return "miss";
    }
    return "?";
}

void clawState(Companion& k, const std::string& tag) {
    line("== " + tag);
    if (k.clawGrab) {
        const ClawGrabPlan& p = *k.clawGrab;
        line("claw stage=" + stageName(p.stage) + " peer=" + p.peerName + " prey=" + preyText(p.prey) +
             " standIn=" + (p.standIn ? standInName(*p.standIn) : "nil") + " v=" + std::to_string(p.version) +
             " missed=" + flag(p.missed) + " reason=" + opt(p.missReason) + " escaped=" + flag(p.escaped) +
             " hasVisitor=" + flag(p.visitorID.has_value()));
    } else {
        line("claw none");
    }
    line("rig=" + (k.clawRig ? missionName(k.clawRig->mission) : "nil") +
         " link=" + (k.clawLink ? k.clawLink->label : "nil") + " incoming=" + std::to_string(k.incoming.size()) +
         " visitors=" + std::to_string(k.visitors.size()) + " fightRequest=" + flag(k.fightRequest.has_value()) +
         " fight=" + flag(k.fight.has_value()));
    for (const auto& v : k.visitors) {
        line("visitor " + preyText(v.profile) + " clawed=" + flag(v.clawed) + " carried=" + flag(v.roam.isCarried()) +
             " leaving=" + flag(v.leaving) + " v=" + std::to_string(v.version) + " link=" + flag(v.link != nullptr) +
             " pos=" + f1(v.roam.pos.x) + "," + f1(v.roam.pos.y));
    }
    if (k.trip()) {
        const auto& trip = *k.trip();
        line("trip " + tripStateName(trip.state) + " host=" + trip.hostName + " grabbed=" + flag(trip.grabbed) +
             " exit=" + flag(k.exitEdge().has_value()));
    } else {
        line("trip none");
    }
}

/// 每 0.1 秒推一帧飞爪
void clawFrames(Companion& k, double seconds) {
    const int steps = static_cast<int>(std::lround(seconds / 0.1));
    for (int i = 0; i < steps; ++i) {
        fakeNow += 0.1;
        k.stepClaw(fakeNow, clawScene);
    }
    line("-- t=" + f1(fakeNow));
}

void runClaw() {
    CatSettings& settings = CatSettings::shared();
    settings.setVisits(true);
    settings.setVisitDoorMode(VisitDoorMode::open);
    Companion k;
    k.onNotice = [](const std::string& text) { line("notice " + text); };
    k.onTripNote = [](const std::string& text) { line("tripnote " + text); };
    k.busyReason = [] { return busyNow; };
    k.snatchBlocker = [] { return snatchBlockNow; };
    k.setEnabled(true, "小黑", VisitDoorMode::open);
    k.network.peerList = {Peer{"E5", "飞爪猫", 7, VisitDoorMode::open, true},
                          Peer{"F6", "老古董", 7, VisitDoorMode::open, false},
                          Peer{"G7", "挤猫", 6, VisitDoorMode::open, false},
                          Peer{"H8", "不合群", 7, VisitDoorMode::antisocial, true}};
    const Peer real = k.network.peerList[0];
    const Peer old = k.network.peerList[1];
    const Peer known = k.network.peerList[2];

    line("# K1 grab the real cat");
    line("blocker=" + opt(k.clawBlocker(k.network.peerList[3])) + " " + opt(k.clawBlocker(real)));
    k.grab(real);
    const auto realLink = k.clawLink;
    line("blocker=" + opt(k.clawBlocker(old)) + " visit=" + flag(k.visit(old)));
    clawState(k, "launching");
    clawFrames(k, 1.6);
    clawState(k, "fishing");
    if (k.clawLink) k.clawLink->deliver(VisitMessage::grabbed(guestProfile("飞爪猫"), 7));
    clawFrames(k, 0.6);
    clawState(k, "caught, still fishing");
    clawFrames(k, 0.7);
    clawState(k, "delivering");
    clawFrames(k, 1.2);
    clawState(k, "released");
    clawFrames(k, 1.0);
    clawState(k, "delivered");
    line("# K2 caught cat's link drops");
    if (realLink) realLink->remoteClose();
    clawState(k, "link dropped");
    k.sendEveryoneHome();
    flush();

    line("# K3 old version stand-in");
    k.grab(old);
    clawFrames(k, 1.6);
    clawState(k, "fishing");
    clawFrames(k, 1.3);
    clawState(k, "delivering");
    clawFrames(k, 2.3);
    clawState(k, "delivered");
    k.sendEveryoneHome();
    flush();

    line("# K4 stand-in from lookbook");
    k.grab(known);
    clawFrames(k, 2.9);
    clawState(k, "delivering");
    k.cancelClaw();
    clawState(k, "cancelled");
    k.sendEveryoneHome();
    flush();

    line("# K5 busy reply");
    k.grab(real);
    clawFrames(k, 1.6);
    if (k.clawLink) k.clawLink->deliver(VisitMessage::busy(std::string("meeting")));
    clawState(k, "busy");
    clawFrames(k, 0.1);
    clawState(k, "missing");
    clawFrames(k, 2.4);
    clawState(k, "missed");

    line("# K6 escaped");
    k.grab(real);
    clawFrames(k, 1.6);
    if (k.clawLink) k.clawLink->remoteClose();
    clawFrames(k, 0.1);
    clawState(k, "escaped");
    clawFrames(k, 2.4);

    line("# K7 no answer");
    k.grab(real);
    clawFrames(k, 11);
    clawState(k, "no answer");
    clawFrames(k, 2.4);
    flush();

    line("# K8 being grabbed");
    auto inA = incoming(k, "inA");
    inA->deliver(VisitMessage::grab(guestProfile("抓猫人"), std::string("Z9")));
    clawState(k, "snatched");
    line("visit=" + flag(k.visit(old)));
    auto inB = incoming(k, "inB");
    inB->deliver(VisitMessage::grab(guestProfile("又一个"), std::string("Y8")));
    flush();
    k.snatchLifted(RoamEdge::left);
    clawState(k, "lifted");
    inA->deliver(VisitMessage::fought(false, std::nullopt));
    inA->deliver(VisitMessage::bye(std::nullopt));
    clawState(k, "home");

    line("# K9 refusals and timeout");
    busyNow = VisitBusyReason::meeting;
    incoming(k, "inC")->deliver(VisitMessage::grab(guestProfile("开会时"), std::nullopt));
    busyNow = std::nullopt;
    snatchBlockNow = VisitBusyReason::away;
    incoming(k, "inD")->deliver(VisitMessage::grab(guestProfile("忙的时候"), std::nullopt));
    snatchBlockNow = std::nullopt;
    flush();
    auto inE = incoming(k, "inE");
    inE->deliver(VisitMessage::grab(guestProfile("拎一半"), std::string("X7")));
    advance(5);
    k.tick(fakeNow);
    clawState(k, "waiting");
    advance(4);
    k.tick(fakeNow);
    flush();
    clawState(k, "gave up");
    k.setEnabled(false, "小黑", VisitDoorMode::open);
    flush();
}

int main() {
    // 内置猫和 Swift 那边一样（飞爪抓旧版本同事时按名字挑一只内置猫画分身）
    PetLibrary::shared().setBuiltInTexts(builtInPetJSON());
    CatSettings& settings = CatSettings::shared();
    settings.setCatName("小黑");
    settings.setVisits(true);
    settings.setVisitDoorMode(VisitDoorMode::open);
    settings.setVisitNoteDefaultStyle(VisitNoteStyle::envelope);
    settings.setAutoVisitRandomNote(false);
    settings.setScale(1);

    Companion c;
    c.onNotice = [](const std::string& text) { line("notice " + text); };
    c.onTripNote = [](const std::string& text) { line("tripnote " + text); };
    c.onRequestReply = [](const Companion::ActiveVisitorInfo& info) {
        line("requestReply " + info.name + " note=" + opt(info.note) + " replied=" + flag(info.hasReplied));
    };
    c.busyReason = [] { return busyNow; };
    c.setEnabled(true, "小黑", VisitDoorMode::open);
    c.network.peerList = {Peer{"A1", "小王", 7, VisitDoorMode::open}, Peer{"B2", "小李", 7, VisitDoorMode::closed},
                          Peer{"C3", "老张", 1, VisitDoorMode::open}, Peer{"D4", "小赵", 4, VisitDoorMode::closed}};
    const Peer& wang = c.network.peerList[0];
    const Peer& li = c.network.peerList[1];
    const Peer& zhang = c.network.peerList[2];
    state(c, "start");

    // MARK: 出门：敲门 → 来吧 → 出门 → 在对方家遇到的事 → 走了
    line("# G1 trip with events");
    line("visit=" + flag(c.visit(wang)));
    state(c, "knocking");
    c.trip()->link->deliver(VisitMessage::welcome());
    c.trip()->link->deliver(VisitMessage::welcome());
    state(c, "welcome");
    c.catWentAway();
    state(c, "away");
    advance(1);
    c.trip()->link->deliver(VisitMessage::happened("hit"));
    advance(0.2);
    c.trip()->link->deliver(VisitMessage::happened("bully"));
    advance(0.5);
    c.trip()->link->deliver(VisitMessage::happened("bully"));
    advance(1);
    c.trip()->link->deliver(VisitMessage::happened("feed"));
    advance(1);
    c.trip()->link->deliver(VisitMessage::happened("leash", 120.0));
    state(c, "leashed");
    line("recall=" + flag(c.recall(true)));
    advance(1);
    c.trip()->link->deliver(VisitMessage::happened("leash", 300.0));
    advance(1);
    c.trip()->link->deliver(VisitMessage::happened("unleash"));
    c.trip()->link->deliver(VisitMessage::happened("unleash"));
    c.trip()->link->deliver(VisitMessage::happened("nope"));
    c.trip()->link->deliver(VisitMessage::read());
    c.trip()->link->deliver(VisitMessage::read());
    state(c, "after events");
    advance(1);
    c.trip()->link->deliver(VisitMessage::fought(false, std::vector<std::string>{"blackEye", "bump", "blackEye", "x"}));
    c.trip()->link->deliver(VisitMessage::fought(true));
    state(c, "fought");
    c.trip()->link->deliver(VisitMessage::bye());
    flush();
    state(c, "home");
    c.dismissTripNote();

    line("# G2 busy");
    line("visit=" + flag(c.visit(wang, std::string("  下午茶？\n"), VisitNoteStyle::urgent)));
    c.trip()->link->deliver(VisitMessage::busy(std::string("meeting")));
    state(c, "busy");
    line("visit=" + flag(c.visit(wang, std::string("hi"))));
    c.trip()->link->deliver(VisitMessage::busy(std::string("whatever")));
    state(c, "busy unknown");

    line("# G3 closed door, answering, no answer");
    line("visit=" + flag(c.visit(li, std::string("你好"))));
    c.trip()->link->deliver(VisitMessage::answering());
    c.trip()->link->deliver(VisitMessage::answering());
    state(c, "answering");
    advance(39);
    c.tick(fakeNow);
    state(c, "still answering");
    advance(2);
    c.tick(fakeNow);
    state(c, "no answer");

    line("# G4 old peer, knock timeout");
    line("visit=" + flag(c.visit(zhang, std::string("hi"))));
    advance(9);
    c.tick(fakeNow);
    state(c, "knock timeout");

    line("# G5 going timeout");
    c.visit(wang);
    c.trip()->link->deliver(VisitMessage::welcome());
    advance(41);
    c.tick(fakeNow);
    flush();
    state(c, "going timeout");

    line("# G6 away timeout");
    c.visit(wang);
    c.trip()->link->deliver(VisitMessage::welcome());
    c.catWentAway();
    c.trip()->link->deliver(VisitMessage::happened("feed"));
    advance(211);
    c.tick(fakeNow);
    state(c, "away +211");
    advance(30);
    c.tick(fakeNow);
    flush();
    state(c, "away timeout");
    c.dismissTripNote();

    line("# G7 leashed, recalled urgently");
    c.visit(wang);
    c.trip()->link->deliver(VisitMessage::welcome());
    c.catWentAway();
    c.trip()->link->deliver(VisitMessage::happened("leash", 600.0));
    advance(300);
    c.tick(fakeNow);
    state(c, "leashed +300");
    line("recall=" + flag(c.recall()));
    c.recallUrgently();
    flush();
    state(c, "recalled urgently");
    c.dismissTripNote();

    line("# G8 reply brought home");
    c.visit(wang, std::string("吃饭吗"));
    c.trip()->link->deliver(VisitMessage::welcome());
    c.catWentAway();
    c.trip()->link->deliver(VisitMessage::read());
    c.trip()->link->deliver(VisitMessage::bye(std::string("  好呀 \t")));
    state(c, "reply home");
    c.dismissHomeReply();

    line("# G9 disconnected");
    c.visit(wang);
    c.trip()->link->deliver(VisitMessage::welcome());
    c.catWentAway();
    c.trip()->link->remoteClose();
    state(c, "disconnected");

    line("# G10 fight won abroad");
    c.visit(wang);
    c.trip()->link->deliver(VisitMessage::welcome());
    c.catWentAway();
    c.trip()->link->deliver(VisitMessage::fought(true));
    c.trip()->link->deliver(VisitMessage::bye());
    state(c, "fight won");
    c.dismissTripNote();

    line("# G11 recall while knocking, antisocial");
    c.visit(wang);
    line("recall=" + flag(c.recall(true)));
    settings.setVisitDoorMode(VisitDoorMode::antisocial);
    c.setEnabled(true, "小黑", VisitDoorMode::antisocial);
    line("visit=" + flag(c.visit(wang)));
    settings.setVisitDoorMode(VisitDoorMode::open);
    c.setEnabled(true, "小黑", VisitDoorMode::open);
    state(c, "guest done");

    // MARK: 来客
    line("# H1 guests arrive");
    auto inA = incoming(c, "inA");
    state(c, "connected");
    inA->deliver(VisitMessage::knock(guestProfile("阿橘"), 7, std::string("你好呀"), std::string("envelope")));
    inA->deliver(VisitMessage::enter());
    auto inB = incoming(c, "inB");
    inB->deliver(VisitMessage::knock(guestProfile("老猫"), 2));
    inB->deliver(VisitMessage::enter());
    auto inC = incoming(c, "inC");
    inC->deliver(VisitMessage::knock(guestProfile("花花"), 7, std::string("看大字"), std::string("fullScreen")));
    inC->deliver(VisitMessage::enter());
    inC->deliver(VisitMessage::enter());
    state(c, "three guests");
    ground(c, 0, 300);
    ground(c, 1, 700);
    ground(c, 2, 1000);
    state(c, "grounded");

    line("# H2 feed, actions");
    std::string fed;
    for (const auto& name : c.feedVisitors()) fed += name + " ";
    line("fed=" + fed);
    const RoamWorld world = testWorld();
    for (size_t i = 0; i < c.visitors.size(); ++i) line("look " + lookText(c.stepActions(c.visitors[i], world, fakeNow, 0)));
    state(c, "feeding");
    advance(4);
    for (size_t i = 0; i < c.visitors.size(); ++i) c.stepActions(c.visitors[i], world, fakeNow, 0);
    state(c, "fed");
    c.perform(VisitEvent::leash, windowOf(c, 0));
    c.perform(VisitEvent::leash, windowOf(c, 1));
    printItems("menuA", c.actionMenu(c.visitors[0].id));
    line("look " + lookText(c.stepActions(c.visitors[0], world, fakeNow, 0)));
    c.perform(VisitEvent::hit, windowOf(c, 0));
    line("look " + lookText(c.stepActions(c.visitors[0], world, fakeNow, 0)));
    state(c, "leashed and hit");
    printItems("menuA", c.actionMenu(c.visitors[0].id));
    printItems("menuB", c.actionMenu(c.visitors[1].id));
    printItems("menuC", c.actionMenu(c.visitors[2].id));
    advance(2);
    c.stepActions(c.visitors[0], world, fakeNow, 0);
    auto& account = AccountCombat::shared();
    account.signIn(43001);
    account.receive(43001,Json::object().set("power",10).set("stamina",100));
    for (int i=0;i<6;i++) {
        c.perform(VisitEvent::hit,windowOf(c,0));
        c.stepActions(c.visitors[0],world,fakeNow,0);
        advance(2);
        c.stepActions(c.visitors[0],world,fakeNow,0);
    }
    if (account.pending().size()!=6) std::abort();
    for (const auto& entry:account.pending()) if (*entry.find("kind")->asString()!="punch") std::abort();
    account.signOut();
    inA->deliver(VisitMessage::recall());
    state(c, "recall while leashed");
    c.perform(VisitEvent::unleash, windowOf(c, 0));
    state(c, "unleashed");
    printItems("menuA", c.actionMenu(c.visitors[0].id));
    c.perform(VisitEvent::bully, windowOf(c, 1));
    c.stepActions(c.visitors[1], world, fakeNow, 0);
    advance(1.5);
    c.stepActions(c.visitors[1], world, fakeNow, 0);
    state(c, "bullied old guest");

    line("# H3 replies");
    c.requestReply(c.visitors[1].id);
    line("reply=" + flag(c.reply(c.visitors[2].id, "  好的 ")));
    line("reply=" + flag(c.reply(c.visitors[2].id, "again")));
    line("reply=" + flag(c.reply(c.visitors[1].id, "   ")));
    c.replyingToVisitorID = c.visitors[1].id;
    line("reply=" + flag(c.reply(c.visitors[1].id, "下次见")));
    c.dismissNotePresentation(c.visitors[0].id);
    state(c, "replied");

    line("# H4 fights");
    // 要走的几只走出屏幕了（不跑漫游，直接拿掉）
    c.visitors.erase(std::remove_if(c.visitors.begin(), c.visitors.end(), [](const auto& v) { return v.leaving; }),
                     c.visitors.end());
    auto inD = incoming(c, "inD");
    inD->deliver(VisitMessage::knock(guestProfile("大黄"), 7));
    inD->deliver(VisitMessage::enter());
    ground(c, 0, 600);
    VisitHostCat home;
    home.cat = VisitHostCatPosition{Pt{500, 0}, 0};
    c.requestFight(c.visitors[0].id);
    c.requestFight(c.visitors[0].id);
    line("partner " + [&] {
        const auto mate = c.playmateForHost(Pt{500, 0});
        return mate ? f1(mate->pos.x) + "/" + (mate->surfaceID ? std::to_string(*mate->surfaceID) : "nil") + "/" +
                          flag(mate->homeAfter)
                    : std::string("nil");
    }());
    line("playdate=" + flag(c.updatePlaydate(fakeNow, true, true, false)));
    c.forcedFightOutcome = true;
    c.updateFight(world, home, fakeNow);
    c.fight->injuries = {FightInjury::blackEye};
    line("host " + lookText(c.hostFightLook(fakeNow)) + " guest " + lookText(c.fightLook(c.visitors[0], fakeNow)));
    printItems("menuD", c.actionMenu(c.visitors[0].id));
    advance(1);
    c.updateFight(world, home, fakeNow);
    line("host " + lookText(c.hostFightLook(fakeNow)));
    advance(1);
    c.updateFight(world, home, fakeNow);
    line("host " + lookText(c.hostFightLook(fakeNow)));
    advance(3);
    c.updateFight(world, home, fakeNow);
    line("host " + lookText(c.hostFightLook(fakeNow)) + " guest " + lookText(c.fightLook(c.visitors[0], fakeNow)));
    advance(0.5);
    c.updateFight(world, home, fakeNow);
    line("host " + lookText(c.hostFightLook(fakeNow)) + " guest " + lookText(c.fightLook(c.visitors[0], fakeNow)));
    advance(2.5);
    c.updateFight(world, home, fakeNow);
    state(c, "fight won at home");

    auto inE = incoming(c, "inE");
    inE->deliver(VisitMessage::knock(guestProfile("小白"), 7));
    inE->deliver(VisitMessage::enter());
    ground(c, 1, 400);
    c.forcedFightOutcome = false;
    c.requestFight(c.visitors[1].id);
    c.updateFight(world, home, fakeNow);
    c.fight->injuries = {FightInjury::bump};
    advance(4.7);
    c.updateFight(world, home, fakeNow);
    line("host " + lookText(c.hostFightLook(fakeNow)) + " guest " + lookText(c.fightLook(c.visitors[1], fakeNow)));
    advance(3);
    c.updateFight(world, home, fakeNow);
    state(c, "fight lost at home");
    c.requestFight(c.visitors[1].id);
    advance(26);
    c.updateFight(world, VisitHostCat(), fakeNow);
    c.visit(wang);
    c.requestFight(c.visitors[1].id);
    c.recall();
    state(c, "fight requests");

    line("# H5 closed door");
    settings.setVisitDoorMode(VisitDoorMode::closed);
    c.setEnabled(true, "小黑", VisitDoorMode::closed);
    flush();
    state(c, "door closed");
    auto inF = incoming(c, "inF");
    inF->deliver(VisitMessage::knock(guestProfile("敲门猫"), 7, std::string("开门呀"), std::string("urgent")));
    auto inG = incoming(c, "inG");
    inG->deliver(VisitMessage::knock(guestProfile("排队猫"), 7));
    auto inH = incoming(c, "inH");
    inH->deliver(VisitMessage::knock(guestProfile("旧猫"), 4));
    flush();
    state(c, "knocks");
    advance(31);
    c.tick(fakeNow);
    flush();
    state(c, "no answer");
    auto inI = incoming(c, "inI");
    inI->deliver(VisitMessage::knock(guestProfile("开门猫"), 7));
    c.answerKnock(true);
    state(c, "opened");
    advance(61);
    c.tick(fakeNow);
    state(c, "enter timeout");
    auto inJ = incoming(c, "inJ");
    advance(11);
    c.tick(fakeNow);
    state(c, "silent connection");
    auto inK = incoming(c, "inK");
    inK->deliver(VisitMessage::knock(guestProfile("断线猫"), 7));
    inK->remoteClose();
    state(c, "knocker left");

    line("# H6 refusals");
    busyNow = VisitBusyReason::meeting;
    auto inL = incoming(c, "inL");
    inL->deliver(VisitMessage::knock(guestProfile("开会猫"), 7));
    busyNow = std::nullopt;
    settings.setVisits(false);
    auto inM = incoming(c, "inM");
    inM->deliver(VisitMessage::knock(guestProfile("关串门猫"), 7));
    settings.setVisits(true);
    settings.setVisitDoorMode(VisitDoorMode::antisocial);
    c.setEnabled(true, "小黑", VisitDoorMode::antisocial);
    auto inN = incoming(c, "inN");
    inN->deliver(VisitMessage::knock(guestProfile("不合群猫"), 7));
    settings.setVisitDoorMode(VisitDoorMode::open);
    c.setEnabled(true, "小黑", VisitDoorMode::open);
    auto inO = incoming(c, "inO");
    inO->deliver(VisitMessage::knock(guestProfile("挤猫"), 7));
    auto inR = incoming(c, "inR");
    inR->deliver(VisitMessage::knock(guestProfile("挤猫二"), 7));
    auto inS = incoming(c, "inS");
    inS->deliver(VisitMessage::knock(guestProfile("挤不下"), 7));
    flush();
    state(c, "refusals");
    // 两只排着的进门（不然下面关门时一起关掉的顺序两边不一样：Swift 的字典无序）
    inO->deliver(VisitMessage::enter());
    inR->deliver(VisitMessage::enter());

    line("# H7 knock answered by door change");
    settings.setVisitDoorMode(VisitDoorMode::closed);
    c.setEnabled(true, "小黑", VisitDoorMode::closed);
    c.sendEveryoneHome();
    flush();
    auto inP = incoming(c, "inP");
    inP->deliver(VisitMessage::knock(guestProfile("门外猫"), 7));
    settings.setVisitDoorMode(VisitDoorMode::open);
    c.setEnabled(true, "小黑", VisitDoorMode::open);
    inP->deliver(VisitMessage::enter());
    state(c, "door opened");

    line("# H8 everyone home, off");
    c.visit(wang);
    c.sendEveryoneHome();
    flush();
    state(c, "everyone home");
    // 上面直接拿掉的客人猫留下的连接：按建的顺序断开（关串门时一起关的顺序两边不一样：Swift 的字典无序）
    for (auto& link : std::vector<std::shared_ptr<FakeLink>>(allLinks)) {
        if (link->label.rfind("in", 0) == 0) link->remoteClose();
    }
    auto inQ = incoming(c, "inQ");
    settings.setVisits(false);
    c.setEnabled(false, "小黑", VisitDoorMode::open);
    flush();
    state(c, "off");
    runClaw();
    return 0;
}
