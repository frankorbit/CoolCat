#pragma once
// Sources/VisitCompanion.swift（+ VisitCompanionActions / VisitCompanionFight / VisitCompanionFrame，
// 以及 VisitTripReport.swift 里 extension VisitCompanion 的那半）的 Windows 版：串门的 App 这一侧，两头都管。
//
// 为什么是模板（VisitCompanionT<P>）：串门的状态机（敲门 / 来吧 / 婉拒 / 应门 / 进门 / 叫回来 / 走了 / 已读 /
// 遇到了事 / 打了架、超时、拴绳、打架）要和 Swift 版逐行对照测试，测试在 Mac 上跑、不能 include <windows.h>。
// 所以这个文件和它 include 的 VisitCompanion{Actions,Fight,Frame,TripReport}.hpp 只用公共层（core/），
// 碰窗口、网络的地方全部经过平台参数 P：
//   · Windows：VisitCompanionWin.hpp 里的 WinVisitPlatform（VisitNetwork / VisitLink / VisitBubbleWindow /
//     VisitNoteOverlay / VisitUrgentOverlay / VisitorRoamWindow / FightCloudWindow / WIC 图片 / TrackPopupMenu），
//     using VisitCompanion = VisitCompanionT<WinVisitPlatform>
//   · Mac 上的测试：tests/windows-core/visit-companion 里的假连接、假窗口、假时钟
// P 要提供的东西见下面「Platform」一节。
//
// 和 Swift 的差别（行为一致，写法不同）：
//   · Swift 的 Timer（每 0.5 秒 tick，小猫藏起来时每帧的循环停了也照样算超时）→ 没有自己的定时器：
//     App 的主循环每一圈调 network.pump()，每 0.5 秒调一次 tick(now)，藏起来时也照调（main.cpp 的 visitsHeartbeat）
//   · UUID → 字符串（makeVisitUUID）；ObjectIdentifier(link) → 连接的裸指针（只当键，不解引用）
//   · Swift 的弱引用闭包 → 捕获 this（连接、气泡、窗口都归 VisitCompanion 管，它没了它们也跟着没了）
//   · trip 的 didSet → setTrip(…)；exitEdge 的 private(set) → exitEdge()
//   · NSMenu / VisitActionItem → std::vector<VisitActionItem>（标题、能不能点、点了跑什么），P::popUpMenu 弹出来
//   · VisitCoopContext.fileKick（FileKickCompanion）→ VisitFileKickHooks（几个 std::function），踢文件第四期接上
//   · 坐标：Mac 约定（主屏左下角为原点、y 向上），单位是物理像素；Swift 里按「点」写死的几个数（气泡离头 4 点、
//     抚摸判定的距离）乘上这块屏幕的缩放（screenScale）
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <random>
#include <string>
#include <unordered_set>
#include <utility>
#include <vector>
#include "../core/ArenaMatch.hpp"
#include "../core/ArenaPlayback.hpp"
#include "../core/CatPhysics.hpp"
#include "../core/CatProfileMine.hpp"
#include "../core/CatRenderer.hpp"
#include "../core/CatRoam.hpp"
#include "../core/FightArt.hpp"
#include "../core/FishJar.hpp"
#include "../core/RingsideArt.hpp"
#include "../core/PetSpec.hpp"
#include "../core/RoamScan.hpp"
#include "../core/Snowpack.hpp"
#include "../core/VisitBubbleArt.hpp"
#include "../core/VisitClaw.hpp"
#include "../core/VisitFight.hpp"
#include "../core/VisitInteraction.hpp"
#include "../core/VisitNotebook.hpp"
#include "../core/VisitProtocol.hpp"
#include "../core/VisitTripLog.hpp"
#include "../core/VisitTripReport.hpp"

namespace coolcat {

// MARK: - Helpers

/// UUID().uuidString：8-4-4-4-12 位大写十六进制
inline std::string makeVisitUUID() {
    static std::mt19937_64 engine{std::random_device{}()};
    const uint64_t a = engine();
    const uint64_t b = engine();
    char text[40];
    std::snprintf(text, sizeof(text), "%08X-%04X-%04X-%04X-%012llX", static_cast<unsigned>(a >> 32),
                  static_cast<unsigned>((a >> 16) & 0xFFFF), static_cast<unsigned>(0x4000 | (a & 0x0FFF)),
                  static_cast<unsigned>(0x8000 | ((b >> 48) & 0x3FFF)),
                  static_cast<unsigned long long>(b & 0xFFFFFFFFFFFFull));
    return text;
}

/// 菜单项（Swift 的 VisitActionItem：点了就跑一段闭包）；separator = 分隔线
struct VisitActionItem {
    std::string title;
    bool enabled = false;
    bool separator = false;
    std::function<void()> handler;

    static VisitActionItem make(std::string title, bool enabled, std::function<void()> handler = nullptr) {
        VisitActionItem item;
        item.title = std::move(title);
        item.enabled = enabled;
        item.handler = std::move(handler);
        return item;
    }
    static VisitActionItem divider() {
        VisitActionItem item;
        item.separator = true;
        return item;
    }
};

/// Swift 里 VisitCoopContext.fileKick 是 FileKickCompanion：这里只要它的四个方法（踢文件第四期接上；空着 = 没在踢）
struct VisitFileKickHooks {
    std::function<std::optional<RoamKickTarget>(const std::string& id, const std::vector<RoamSurface>& surfaces,
                                                const RoamSurface& floor, float scale, Pt from)>
        kickTarget;
    std::function<void(const std::string& id, float angle, float dir)> kicked;
    std::function<void(const std::string& id)> targetUnreachable;
    std::function<void(const std::string& id)> releaseClaim;
};

// MARK: - Coop Context

/// 每帧从主猫同步给客人猫的环境与互动状态（陪番茄、举牌、踢文件、听歌、圣诞帽、撸猫）
struct VisitCoopContext {
    std::optional<RoamSignTarget> focusSpot;
    std::optional<RoamSignTarget> signTarget;
    std::vector<std::string> signLines;
    bool isFocusSign = false;
    bool santaHat = false;
    std::optional<float> musicBeat;
    bool musicNotes = false;
    bool headphones = false;
    bool petEnabled = true;
    bool canKickOnHomeScreen = false;
    const VisitFileKickHooks* fileKick = nullptr;
    std::vector<RoamSurface> surfaces;
    RoamSurface floor{0, 0, 1440, 0};
    std::optional<Rect> screenBounds;
};

/// 打架时盖在两只猫上面的特效这一幕（Swift 的 FightCloudWindow.Scene）
struct FightCloudScene {
    enum class Kind {
        /// 对峙：两只猫脑袋之间的闪电（屏幕坐标）
        tension,
        /// 扭打：烟尘动画演到第几秒
        brawl,
        /// 打完：分出胜负多久了；from 是赢家脑袋、target 是输家脑袋（屏幕坐标）：
        /// 烟尘散开、输的盖「K.O.!」、赢的撒彩纸
        aftermath
    };
    Kind kind = Kind::brawl;
    Pt from;
    Pt target;
    float time = 0;

    static FightCloudScene tension(Pt from, Pt target, float time) { return {Kind::tension, from, target, time}; }
    static FightCloudScene brawl(float time) { return {Kind::brawl, {}, {}, time}; }
    static FightCloudScene aftermath(float time, Pt winnerHead, Pt loserHead) {
        return {Kind::aftermath, winnerHead, loserHead, time};
    }
};

// MARK: - Note

/// 贴着的那张小纸条（信封气泡）
template <class Bubble>
struct VisitTripNoteT {
    std::shared_ptr<Bubble> bubble;
    VisitBubbleContent content;
    double age = 0;
    /// 猫回来了：跟着猫走；还在外面：贴在空座位上
    bool home = false;
    /// 多久后自己收起来（鼠标停在上面时不算时间）
    double duration = 0;
};

// MARK: - Visit Companion

/// 串门的 App 这一侧，两头都管。小猫自己决定去谁家，主人家不用点同意（「敲门 / 来吧」是两台电脑自动完成的）：
/// - 出门：敲同事的门 → 对方回来吧 → 自家猫走出屏幕边 → 告诉对方「出门了」→ 等对方说「它走了」→ 自家猫从那条边走回来
/// - 来客：有人敲门 → 回来吧（只有在开会、或者屏幕上已经挤了好几只客人时才婉拒）→ 对方出门了 →
///   屏幕边跳进来一只照着名片画的猫，头上顶着名字，先跑去跟自家猫打招呼，溜达一会儿，从屏幕边跳出去 → 告诉对方「它走了」。
///   几位同事的猫可以同时来；自家猫出门在外时也照样接待
///
/// 任何一步断了、超时了，都当作结束：自家猫回家、客人猫走掉
///
/// Platform（P）要提供：
///   using Network（peers() / problem() / start / stop / connect(peer) → shared_ptr<Link> / onPeersChanged /
///         onStatusChanged / onIncoming；Network::Peer 同 VisitNetwork::Peer）
///   using Link（onMessage / onClose / start / send(message, thenClose) / close / cancelConnection）
///   using Bubble（VisitBubbleWindow 的 update / setOpenProgress / orderOut / isVisible / isHovered / place / frame /
///         onReply / onDismiss / onImageClick / applyWindowLevelAndBehavior）
///   using NoteOverlay、UrgentOverlay、RoamWin（VisitorRoamWindow）、Decor（VisitorDecor）、FightCloud、
///         ClawWin（机械飞爪：show(frame, unit, time) / orderOut / isVisible / applyWindowLevelAndBehavior）、
///         ArenaWin（八角笼）、RingsideWin（围观小笼子：show(match, time, bar, visible, unit) / orderOut / isVisible /
///         onBet / onDismiss）
///   Network 还要有 myID（这次启动的编号，飞爪抓猫时告诉对方是谁抓的）；Peer 要有 clawAware
///   static mediaTime() / encodeLetterImage / validatedLetterImage / letterImage / showImage / mouseLocation /
///          screenContaining / popUpMenu
template <class P>
class VisitCompanionT {
public:
    using Network = typename P::Network;
    using Peer = typename Network::Peer;
    using Link = typename P::Link;
    using LinkPtr = std::shared_ptr<Link>;
    /// ObjectIdentifier(link)
    using LinkKey = const Link*;
    using Bubble = typename P::Bubble;
    using NoteOverlay = typename P::NoteOverlay;
    using UrgentOverlay = typename P::UrgentOverlay;
    using RoamWin = typename P::RoamWin;
    using Decor = typename P::Decor;
    using FightCloud = typename P::FightCloud;
    using ClawWin = typename P::ClawWin;
    using ArenaWin = typename P::ArenaWin;
    using RingsideWin = typename P::RingsideWin;
    using VisitTripNote = VisitTripNoteT<Bubble>;

    /// 正在家里的一只客人猫（方便菜单与回话弹窗读取）
    struct ActiveVisitorInfo {
        std::string id;
        std::string name;
        std::optional<std::string> note;
        bool hasReplied = false;
    };

    /// 网络放在第一个：析构时最后一个走，连接（trip、客人、连进来的）先放手、套接字先关
    Network network;
    /// 提示气泡
    std::function<void(const std::string&)> onNotice;
    /// 贴出 / 换了串门小纸条（标题 + 内容）：外面收掉正冒着的气泡，别叠在一起
    std::function<void(const std::string&)> onTripNote;
    /// 同事列表、网络状态变了（刷新菜单、设置）
    std::function<void()> onPeersChanged;
    /// 客人猫被点「回话」
    std::function<void(const ActiveVisitorInfo&)> onRequestReply;
    /// 客人猫落地：触发积雪扬尘
    std::function<void(Pt, std::optional<int>)> onVisitorLanded;
    /// 客人猫把小东西推下桌 / 掉下来：交给桌面物理接着落
    std::function<void(int, Pt, float)> onVisitorReleasedTrinket;
    /// 客人猫离开：释放它占住的踢飞文件与积雪步态
    std::function<void(const std::string&)> onVisitorGone;
    /// 正在给这只客人猫写回话：暂停它的离开倒计时，免得写一半走掉
    std::optional<std::string> replyingToVisitorID;
    /// 现在不方便接待客人的原因（开会：可能在共享屏幕；小猫藏起来了：客人猫根本画不出来）；nil = 方便
    std::function<std::optional<VisitBusyReason>()> busyReason;

    /// 出门：敲门中、往屏幕边走、在同事那边
    enum class TripState {
        knocking,
        going,
        away,
        /// 被对方的机械飞爪揪住、正往屏幕顶外拎（拎出去了就是 away）
        snatched,
    };

    struct Trip {
        TripState state = TripState::knocking;
        LinkPtr link;
        std::string hostName;
        /// 对方这次启动的编号：记仇记恩按它记（名字可能重，比如两位同事都养了没取名的暹罗）
        std::string hostID;
        double since = 0;
        /// 带话：带着的那句话与展示样式
        std::optional<std::string> letter;
        std::optional<VisitNoteStyle> noteStyle;
        /// 对方看到信了
        bool letterRead = false;
        /// 对方关着门，主人在决定开不开（敲门多等一会儿）
        bool answering = false;
        /// 在对方家被拴住了：拴到什么时候（这之前叫不回来）
        std::optional<double> leashedUntil;
        /// 在对方家最后遇到了什么（回家时的提示用）
        std::optional<VisitEvent> lastEvent;
        /// 在对方家打了一架：赢了没有（回家时的提示用；一趟只认一次）
        std::optional<bool> fightResult;
        /// 吃鱼多待了多久（和主人家一样封顶，超时跟着往后挪）
        double extraStay = 0;
        /// 收到过几条 happened、上一条什么时候：防止被刷屏
        int eventCount = 0;
        double lastEventAt = 0;
        /// 绳子已经松开过了（到点时两边差着网络延迟，不能只看还剩没剩时间）
        bool unleashed = false;
        /// 这趟遇到的事（攒成小纸条）
        VisitTripLog log;
        /// 这趟不是自己去的：被对方的机械飞爪抓过去的
        bool grabbed = false;

        bool isLeashed(double now) const { return leashedUntil ? now < *leashedUntil : false; }
    };

    /// 正在同事家门口敲门（还没进门：自家猫其实还在家，菜单里别显示成已经出去了）
    struct KnockingStatus {
        std::string hostName;
        bool hasLetter = false;
        /// 对方关着门、主人在决定开不开
        bool answering = false;
    };

    /// 来客：已经回了来吧、还没进门（等对方的猫走出它那边的屏幕）
    struct PendingGuest {
        LinkPtr link;
        CatProfile profile;
        double since = 0;
        std::optional<std::string> letter;
        std::optional<VisitNoteStyle> noteStyle;
        /// 带话附的图（已校验过的字节）
        std::optional<std::vector<uint8_t>> imageData;
        /// 对方的协议版本（敲门时说的）
        int version = 1;
    };

    /// 关着门时有猫在敲门：等主人点开门 / 不开（同一时间只应一扇门）
    struct KnockRequest {
        PendingGuest guest;
        std::shared_ptr<Bubble> bubble;
        double age = 0;
    };

    /// 正在家里的一只客人猫（每只一个窗口）
    struct Visitor {
        std::string id = makeVisitUUID();
        /// 演示（不走网络）时是 nil
        LinkPtr link;
        CatProfile profile;
        RoamEdge edge = RoamEdge::left;
        /// 什么时候进门的（喂了小鱼干往后挪：多待一会儿）
        double arrived = 0;
        /// 吃鱼已经多待了多久（封顶，免得喂个没完）
        double extraStay = 0;
        std::shared_ptr<RoamWin> window;
        RoamDirector roam;
        std::optional<RoamSignTarget> greetSpot;
        bool leaving = false;
        /// 水平速度（屏幕点/秒）：自家猫看它跑得快就去追
        float speed = 0;
        /// 带话来的：那句话与展示样式；送出已读回执后 readAckSent = true
        std::optional<std::string> letter;
        VisitNoteStyle noteStyle = VisitNoteStyle::envelope;
        /// 带话附的图：解码好的（显示用）和原始字节（存储用）
        std::optional<CanvasImage> letterImage;
        std::optional<std::vector<uint8_t>> letterImageData;
        bool readAckSent = false;
        std::shared_ptr<NoteOverlay> noteOverlay;
        std::shared_ptr<UrgentOverlay> urgentOverlay;
        bool overlayClosed = false;
        /// 主人写的回话（非空时会一直举着直到离开带回去）
        std::optional<std::string> reply;
        std::shared_ptr<Bubble> bubble;
        bool bubbleRevealed = false;
        double onScreenAge = 0;
        bool bubbleDismissed = false;
        double bubbleAge = 0;
        /// 爪子上沾的雪 0...1，踩雪累加上去、抖爪子甩掉
        float pawSnow = 0;
        bool snowShakeSpawned = false;
        /// 悬停撸客猫：开心剩余时间、上一帧光标与抚摸累计距离
        float petHappyTimer = 0;
        std::optional<Pt> lastPetCursor;
        float petStrokeAccum = 0;
        /// 对方的协议版本：够新才告诉它被揍了、才能拴（演示猫当最新）
        int version = VisitService::protocolVersion;
        /// 正在演的反应；猫在半空时点的先排着，落地再演
        std::optional<VisitorReaction> reaction;
        std::optional<VisitEvent> queued;
        /// 拴着
        std::optional<VisitorLeash> leash;
        /// 身上的伤：来的时候就带着的（名片上写着），加上在这儿打输了落下的
        std::unordered_set<FightInjury> injuries;
        /// 被机械飞爪抓来的（落地就开打，打完放它回去）
        bool clawed = false;
    };

    struct HomeReply {
        std::string hostName;
        std::string text;
        std::shared_ptr<Bubble> bubble;
        double age = 0;
    };

    /// 菜单里点了「打一架」：自家猫冲哪只客人猫去、什么时候点的
    struct FightRequest {
        std::string id;
        double since = 0;
    };

    /// 这趟串门遇到的事攒成的小纸条：吃了亏贴在空座位上，回家后跟着猫
    std::optional<VisitTripNote> tripNote;
    /// 最近几趟串门遇到的事（菜单小本本里看）
    std::vector<VisitTripRecord> tripHistory;
    /// 小本本：来过的客人（长什么样、遭遇了什么）、打架战绩
    VisitNotebook notebook;
    std::map<LinkKey, PendingGuest> pendingGuests;
    std::optional<KnockRequest> knockRequest;
    std::vector<Visitor> visitors;
    /// 自家猫从同事那儿带回来的回话气泡（不管回家坐下还是还在漫游都继续展示一会儿）
    std::optional<HomeReply> homeReply;
    /// 最近收到的带话与回话记录
    VisitMailbox mailbox;
    /// 自家猫记仇记恩（在谁家挨过揍、吃过鱼）
    VisitMemory memory;
    /// 正在打的那一架（主人家这边：自家猫和一只客人猫）
    std::optional<VisitFight> fight;
    std::optional<FightRequest> fightRequest;
    /// 这几只客人猫这次来已经掷过「打不打」了（每次来只掷一次）
    std::unordered_set<std::string> fightRolled;
    /// 扭打时两只猫中间那团烟尘
    std::shared_ptr<FightCloud> fightCloud;
    /// 调试用（`--fight-demo win|lose`）：定下谁赢
    std::optional<bool> forcedFightOutcome;
    /// 客人来了，自家猫什么时候去陪它玩、什么时候回座位
    PlaydateClock playdate;
    /// 当前这一轮陪玩锁定配对的单只客人猫（多客在场时 1 对 1 互动，其余客猫自由漫游）
    std::optional<std::string> playdatePartnerID;
    /// 连进来的连接：自己存着，断了才放手
    std::map<LinkKey, LinkPtr> incoming;
    /// 连进来还没敲门的连接是什么时候连上的：太久不敲门就关掉
    std::map<LinkKey, double> awaitingKnock;
    /// 机械飞爪（抓的一方）：正在进行的那一趟、去抓本尊的连接、正在演的飞爪动作、画飞爪的窗口
    std::optional<ClawGrabPlan> clawGrab;
    LinkPtr clawLink;
    std::optional<ClawRig> clawRig;
    std::shared_ptr<ClawWin> clawWindow;
    /// 机械飞爪（被抓的一方）：揪自家猫的那只飞爪（main.cpp 每帧推着它、把自家猫挂在爪子上）
    std::optional<ClawRig> snatchRig;
    std::shared_ptr<ClawWin> snatchWindow;
    /// 被飞爪抓之外还有什么事让自家猫走不开（agent 等你、番茄钟、踢文件……）：nullopt = 抓得走
    std::function<std::optional<VisitBusyReason>()> snatchBlocker;
    /// 记住同事的猫长什么样：飞爪抓旧版本同事时照着画分身
    VisitLookbook lookbook = VisitLookbook::load();

    /// 我下给同事的战书：连着对方，等它点应战
    struct ArenaChallenge {
        std::string peerName;
        LinkPtr link;
        double since = 0;
        /// 送出去的名片：对方按这上面的战斗力、体力掷骰子，回来算涨跌也照它算（等回信这会儿体力还在回）
        CatProfile card;
    };
    /// 同事下给我的战书：自家猫头顶冒个气泡问你应不应战
    struct ArenaInvite {
        CatProfile profile;
        LinkPtr link;
        std::shared_ptr<Bubble> bubble;
        double age = 0;
        /// 发起方这次启动的编号（请同事围观时不发给它）
        std::optional<std::string> from;
        /// 发起方认得围观：应战时开准备时间、请同事押注
        bool ring = false;
    };
    /// 被挑战方请同事围观：连着每位同事，押注截止时告诉它们谁赢
    struct RingsideBroadcast {
        std::vector<LinkPtr> links;
        int64_t seed = 0;
        bool challengerWins = false;
        bool revealed = false;
    };
    /// 正在演的一场八角笼
    struct ArenaBout {
        ArenaMatch match;
        double start = 0;
        std::shared_ptr<ArenaWin> window;
        /// 自家猫体力的涨跌（散场气泡里写）
        PowerChange stamina;
        /// 请来围观的同事（被挑战方才有）：准备时间倒数完在这些连接上揭晓结果
        std::optional<RingsideBroadcast> ringside;
    };
    /// 正在围观的一场（别人的八角笼）
    struct RingsideWatch {
        Json skills;
        LinkPtr link;
        CatProfile challenger;
        CatProfile challenged;
        /// 发起方开打时的胜率（押注按它定赔率）
        double chance = 0.5;
        double prep = 0;
        /// 收到邀请的时刻：这边的「开打第 0 秒」
        double start = 0;
        std::shared_ptr<RingsideWin> window;
        /// 揭晓了：种子、谁赢
        bool revealed = false;
        int64_t seed = 0;
        bool challengerWins = true;
        /// 押了哪边、几条（stake 0 = 没押）
        ArenaScript::Side betSide = ArenaScript::Side::challenger;
        int stake = 0;
        /// 押中了拿回多少（揭晓时就放进罐子；散场时才说）
        int payout = 0;
        /// 点了叉：窗口收起来，押的照样算，散场时冒一句
        bool hidden = false;

        /// 这一场（含准备时间）多长、押注什么时候截止
        ArenaScript script() const { return ArenaScript(revealed ? seed : 0, revealed ? challengerWins : true, prep); }
        double chanceOf(ArenaScript::Side side) const { return side == ArenaScript::Side::challenger ? chance : 1 - chance; }
        std::string nameOf(ArenaScript::Side side) const {
            return (side == ArenaScript::Side::challenger ? challenger : challenged).displayName();
        }
    };
    std::optional<ArenaChallenge> arenaChallenge;
    std::optional<ArenaInvite> arenaInvite;
    std::optional<ArenaBout> arenaBout;
    std::optional<ArenaBout> rankedReplay;
    /// 和谁打完了、到什么时候才能再约（菜单里认人用的名字 → 时间）
    std::map<std::string, Date> arenaCooldowns;
    /// 正在围观的一场（别人的八角笼）：押了多少、窗口
    std::optional<RingsideWatch> ringside;
    /// 请同事围观的连接（发完结果才关，关之前留着引用）
    std::map<LinkKey, LinkPtr> ringsideCalls;

    VisitCompanionT() {
        network.onPeersChanged = [this](const std::vector<Peer>&) {
            if (onPeersChanged) onPeersChanged();
        };
        network.onStatusChanged = [this](const std::optional<std::string>&) {
            if (onPeersChanged) onPeersChanged();
        };
        network.onIncoming = [this](LinkPtr link) { accept(std::move(link)); };
    }

    VisitCompanionT(const VisitCompanionT&) = delete;
    VisitCompanionT& operator=(const VisitCompanionT&) = delete;

    ~VisitCompanionT() {
        // 不回调：先把各条连接的回调摘掉（它们随后跟着成员析构，套接字关掉）
        network.onPeersChanged = nullptr;
        network.onStatusChanged = nullptr;
        network.onIncoming = nullptr;
        if (trip_ && trip_->link) {
            trip_->link->onMessage = nullptr;
            trip_->link->onClose = nullptr;
        }
        if (clawLink) {
            clawLink->onMessage = nullptr;
            clawLink->onClose = nullptr;
        }
        if (arenaChallenge && arenaChallenge->link) {
            arenaChallenge->link->onMessage = nullptr;
            arenaChallenge->link->onClose = nullptr;
        }
        if (arenaInvite && arenaInvite->link) {
            arenaInvite->link->onMessage = nullptr;
            arenaInvite->link->onClose = nullptr;
        }
        if (ringside && ringside->link) {
            ringside->link->onMessage = nullptr;
            ringside->link->onClose = nullptr;
        }
        for (auto& entry : ringsideCalls) entry.second->onClose = nullptr;
        for (auto& entry : incoming) {
            entry.second->onMessage = nullptr;
            entry.second->onClose = nullptr;
        }
    }

    const std::optional<Trip>& trip() const { return trip_; }
    /// trip 的 didSet：一趟结束（回来了、断了、叫回来了）整理成小报告
    void setTrip(std::optional<Trip> value) {
        std::optional<Trip> old = std::move(trip_);
        trip_ = std::move(value);
        if (!trip_ && old) tripFinished(*old);
    }
    /// 自家猫往哪条屏幕边走出去（给漫游世界的 visitExit）；nil = 不串门 / 回来了
    const std::optional<RoamEdge>& exitEdge() const { return exitEdge_; }
    void setExitEdge(std::optional<RoamEdge> edge) { exitEdge_ = edge; }
    bool isOut() const { return trip_.has_value(); }

    std::optional<KnockingStatus> knocking() const {
        if (!trip_ || trip_->state != TripState::knocking) return std::nullopt;
        return KnockingStatus{trip_->hostName, trip_->letter.has_value(), trip_->answering};
    }
    /// 自家猫正叼着信往外走（画信封）
    bool isCarryingLetter() const { return trip_ && trip_->letter && trip_->state != TripState::away; }
    /// 自家猫刚带着回话走回屏幕、还没拆开信封（嘴里叼信封）
    bool isCarryingHomeReply() const { return homeReply && homeReply->age < 0.05; }

    bool hasVisitors() const { return !visitors.empty(); }
    int visitorCount() const { return static_cast<int>(visitors.size()); }
    std::vector<ActiveVisitorInfo> activeVisitors() const {
        std::vector<ActiveVisitorInfo> out;
        for (const Visitor& visitor : visitors) {
            if (visitor.leaving || visitor.roam.isHome) continue;
            out.push_back(ActiveVisitorInfo{visitor.id, visitor.profile.displayName(), visitor.letter,
                                            visitor.reply.has_value()});
        }
        return out;
    }

    const std::vector<Peer>& peers() const { return network.peers(); }

    /// 设置里开关「串门」、改了名字或换了门的模式
    void setEnabled(bool enabled, const std::string& name, VisitDoorMode door) {
        const std::optional<VisitDoorMode> previous = appliedDoor_;
        appliedDoor_ = enabled ? std::optional<VisitDoorMode>(door) : std::nullopt;
        if (enabled) {
            network.start(name, door);
            // 门刚关上才请走客人：关着门敲门放进来的客人，之后改名字这些不会被请走
            if (isShut(door) && (!previous || door != *previous)) {
                dismissGuests();
            }
            // 门口还有猫在敲门：门开了就请进来，不合群就不开
            if (knockRequest && door != VisitDoorMode::closed) {
                answerKnock(door == VisitDoorMode::open, VisitBusyReason::closed);
            }
            // 不合群：在外面的叫回来（被拴着就不挣，对方松绳后会送它回家）
            if (staysHome(door)) {
                cancelClaw();
                cancelArenaRequests();
                recall();
            }
        } else {
            answerKnock(false, VisitBusyReason::off);
            cancelClaw();
            cancelArenaRequests();
            recall(false, true);
            dismissGuests();
            for (auto& entry : copyIncoming()) entry->close();
            incoming.clear();
            network.stop();
        }
    }

    // MARK: Going Out

    /// 去这位同事家串门（菜单里点的，或者溜达时自己想去）；可选带一句话
    /// - Returns: 出发了没有（已经在外面串门、不合群时不出发）
    bool visit(const Peer& peer, const std::optional<std::string>& letter = std::nullopt,
               std::optional<VisitNoteStyle> style = std::nullopt,
               const std::optional<CanvasImage>& image = std::nullopt) {
        // 飞爪还在外面抓猫：自家猫得在家等着开打
        // 在八角笼里打、战书还在路上（对方随时应战）：也不出门
        if (trip_ || clawGrab || arenaBout || arenaChallenge || staysHome(CatSettings::shared().visitDoorMode)) {
            return false;
        }
        // 只发了图没写字：替它写一句，后面「有没有带话」都按有字来走
        const std::optional<std::string> imageCode =
            peer.acceptsLetterImages() && image ? P::encodeLetterImage(*image) : std::nullopt;
        std::optional<std::string> written = letter ? VisitLetter::cleanNonEmpty(*letter) : std::nullopt;
        if (!written && imageCode) written = std::string(VisitLetter::imageOnlyText);
        const std::optional<std::string> text = peer.acceptsLetters() ? written : std::nullopt;
        const std::optional<VisitNoteStyle> sendStyle =
            text ? std::optional<VisitNoteStyle>(style.value_or(VisitNoteStyle::envelope)) : std::nullopt;
        LinkPtr link = network.connect(peer);
        Trip next;
        next.state = TripState::knocking;
        next.link = link;
        next.hostName = peer.name;
        next.hostID = peer.id;
        next.since = P::mediaTime();
        next.letter = text;
        next.noteStyle = sendStyle;
        setTrip(next);
        link->onMessage = [this](const VisitMessage& message) { handleAsGuest(message); };
        link->onClose = [this, weak = std::weak_ptr<Link>(link), host = peer.name] {
            const LinkPtr current = weak.lock();
            tripEnded(current && !current->didConnect() ? std::optional<std::string>(unreachableNotice(host))
                                                        : std::nullopt);
        };
        link->send(VisitMessage::knock(CatProfileMine(), VisitService::protocolVersion, text,
                                       sendStyle ? std::optional<std::string>(rawValue(*sendStyle)) : std::nullopt,
                                       text ? imageCode : std::nullopt));
        return true;
    }

    /// 自己挑一位同事去串门（溜达时自己想去）：吃过鱼的那家更爱去，挨过揍的那家一小时内不太想去（可能干脆不出门）；
    /// 关着门的同事不去（敲门只在你点的时候）
    void visitSomeone() {
        std::vector<Peer> openPeers;
        for (const Peer& peer : peers()) {
            if (peer.door == VisitDoorMode::open) openPeers.push_back(peer);
        }
        std::vector<std::string> ids;
        for (const Peer& peer : openPeers) ids.push_back(peer.id);
        const std::optional<std::string> id = memory.pick(ids, now(), randomDouble(0, 1));
        if (!id) return;
        auto found = std::find_if(openPeers.begin(), openPeers.end(), [&](const Peer& p) { return p.id == *id; });
        if (found == openPeers.end()) return;
        const Peer peer = *found;
        const CatSettings& settings = CatSettings::shared();
        if (settings.autoVisitRandomNote && peer.acceptsLetters()) {
            std::vector<std::string> candidates;
            for (const std::string& note : settings.visitNotes) {
                if (auto cleaned = VisitLetter::cleanNonEmpty(note)) candidates.push_back(*cleaned);
            }
            if (const std::optional<std::string> note = randomElement(candidates)) {
                visit(peer, note, VisitNoteStyle::envelope);
                return;
            }
        }
        visit(peer);
    }

    /// 叫自家猫回来（开会、agent 等你、要踢文件、开番茄钟、关了串门）：告诉对方，让它那边的猫马上走。
    /// 在对方家被拴住了叫不回来（返回 false；你从菜单点的就冒个气泡），force 时直接断开（关了串门、藏起来）
    bool recall(bool byUser = false, bool force = false) {
        if (!trip_) return true;
        const Trip current = *trip_;
        const double now = P::mediaTime();
        if (!force && current.isLeashed(now) && current.leashedUntil) {
            if (byUser) {
                postNotice("🪢 被「" + current.hostName + "」拴着呢，还有 " +
                       VisitorLeash::countdown(*current.leashedUntil - now));
            }
            return false;
        }
        setTrip(std::nullopt);
        exitEdge_.reset();
        current.link->onClose = nullptr;
        if (current.state == TripState::knocking) {
            current.link->close();
        } else {
            current.link->send(VisitMessage::recall(), true);
        }
        return true;
    }

    /// 自家猫走出屏幕边了：告诉对方，对方屏幕上跳进来一只
    void catWentAway() {
        if (!trip_ || trip_->state != TripState::going) return;
        Trip current = *trip_;
        current.state = TripState::away;
        current.since = P::mediaTime();
        setTrip(current);
        current.link->send(VisitMessage::enter());
    }

    /// 这趟串门结束了（对方说走了、断了、超时了）：自家猫从屏幕边走回来
    void tripEnded(const std::optional<std::string>& endNotice) {
        if (!trip_) return;
        const Trip current = *trip_;
        // 这趟遇到过事：trip 清掉时会整理成小报告跟着猫回来，回家的气泡就不冒了（两个会叠在一起）
        const bool reported = !current.log.isEmpty();
        setTrip(std::nullopt);
        exitEdge_.reset();
        current.link->onClose = nullptr;
        current.link->close();
        if (endNotice && !reported) postNotice(*endNotice);
    }

    // MARK: Guests

    /// 应门：开门就照常请进来（从现在起等它进门）；不开、没人应、门换了就告诉对方为什么
    void answerKnock(bool open, VisitBusyReason reason = VisitBusyReason::declined) {
        if (!knockRequest) return;
        const KnockRequest request = *knockRequest;
        knockRequest.reset();
        request.bubble->orderOut();
        const PendingGuest& guest = request.guest;
        if (open) {
            PendingGuest admitted = guest;
            admitted.since = P::mediaTime();
            pendingGuests[guest.link.get()] = admitted;
            guest.link->send(VisitMessage::welcome());
        } else {
            guest.link->send(VisitMessage::busy(std::string(rawValue(reason))), true);
        }
    }

    /// 给来串门的客人猫写回话：立即展示「收到回话，正在送回去」并请它离开，走出去后带回给对方
    bool reply(const std::string& visitorID, const std::string& text) {
        const std::optional<std::string> cleaned = VisitLetter::cleanNonEmpty(text);
        const int index = indexOf([&](const Visitor& v) { return v.id == visitorID && !v.leaving && !v.reply; });
        if (!cleaned || index < 0) return false;
        Visitor& visitor = visitors[static_cast<size_t>(index)];
        if (visitor.letter && !visitor.readAckSent) {
            visitor.readAckSent = true;
            if (visitor.link) visitor.link->send(VisitMessage::read());
        }
        if (visitor.leash) {
            visitor.leash.reset();
            if (visitor.version >= VisitService::eventsSince && visitor.link) {
                visitor.link->send(VisitMessage::happened(rawValue(VisitEvent::unleash)));
            }
        }
        visitor.reply = cleaned;
        visitor.leaving = true;
        visitor.overlayClosed = true;
        dismissOverlays(visitor);
        visitor.bubbleDismissed = false;
        const VisitBubbleContent content =
            bubbleContent("封好回信，正在送回去", *cleaned, false, false, VisitBubbleStyle::sealedSending);
        if (visitor.bubble) {
            visitor.bubble->update(content);
        } else {
            visitor.bubble = makeVisitorBubble(visitorID, content);
        }
        if (replyingToVisitorID == visitorID) replyingToVisitorID.reset();
        return true;
    }

    void requestReply(const std::string& visitorID) {
        const int index = indexOf([&](const Visitor& v) { return v.id == visitorID && !v.leaving && !v.reply; });
        if (index < 0) return;
        Visitor& visitor = visitors[static_cast<size_t>(index)];
        sendReadAck(visitor);
        visitor.overlayClosed = true;
        dismissOverlays(visitor);
        const ActiveVisitorInfo info{visitor.id, visitor.profile.displayName(), visitor.letter, false};
        if (onRequestReply) onRequestReply(info);
    }

    /// 放大看客人带来的图（点信封里的图、全屏信纸上的图、客人猫菜单里的「看图片」）：也算看到带话了
    void showLetterImage(const std::string& visitorID) {
        const int index = indexOf([&](const Visitor& v) { return v.id == visitorID; });
        if (index < 0) return;
        Visitor& visitor = visitors[static_cast<size_t>(index)];
        if (!visitor.letterImage) return;
        sendReadAck(visitor);
        P::showImage(*visitor.letterImage, visitor.letterImageData, visitor.profile.displayName());
    }

    void dismissNotePresentation(const std::string& visitorID) {
        const int index = indexOf([&](const Visitor& v) { return v.id == visitorID; });
        if (index < 0) return;
        Visitor& visitor = visitors[static_cast<size_t>(index)];
        sendReadAck(visitor);
        visitor.overlayClosed = true;
        visitor.bubbleDismissed = true;
        dismissOverlays(visitor);
    }

    void replyFromOverlay(const std::string& visitorID) { requestReply(visitorID); }

    void dismissHomeReply() {
        if (homeReply) homeReply->bubble->orderOut();
        homeReply.reset();
    }

    /// 小猫藏起来了：每帧的循环停了，客人猫画不出来也走不动。自家猫叫回来，客人当场送走（告诉对方它走了）
    void sendEveryoneHome() {
        answerKnock(false, VisitBusyReason::hidden);
        cancelClaw();
        // 战书作废；正在演的那一场收起来（输赢早记上了）
        cancelArenaRequests();
        endArena();
        // 每帧的循环要停了：拎到一半的飞爪先收起来（猫等下次显示时由 updateSnatch 放下来）
        if (snatchWindow) snatchWindow->orderOut();
        recall(false, true);
        closePendingGuests();
        const std::vector<Visitor> gone = visitors;
        visitors.clear();
        for (const Visitor& visitor : gone) {
            if (visitor.link) {
                visitor.link->onClose = nullptr;
                visitor.link->send(VisitMessage::bye(visitor.reply), true);
            }
            if (visitor.bubble) visitor.bubble->orderOut();
            if (visitor.noteOverlay) visitor.noteOverlay->dismiss();
            if (visitor.urgentOverlay) visitor.urgentOverlay->dismiss();
            visitor.window->orderOut();
            if (onVisitorGone) onVisitorGone(visitor.id);
        }
        endFight();
        replyingToVisitorID.reset();
        playdatePartnerID.reset();
        dismissHomeReply();
    }

    /// 全屏置顶开关变化时同步更新客人窗口和所有带话气泡 / 遮罩
    void applyWindowBehavior() {
        for (Visitor& visitor : visitors) {
            visitor.window->applyWindowLevelAndBehavior();
            if (visitor.bubble) visitor.bubble->applyWindowLevelAndBehavior();
            if (visitor.noteOverlay) visitor.noteOverlay->applyWindowLevelAndBehavior();
            if (visitor.urgentOverlay) visitor.urgentOverlay->applyWindowLevelAndBehavior();
        }
        if (homeReply) homeReply->bubble->applyWindowLevelAndBehavior();
        if (knockRequest) knockRequest->bubble->applyWindowLevelAndBehavior();
        if (arenaInvite) arenaInvite->bubble->applyWindowLevelAndBehavior();
        if (clawWindow) clawWindow->applyWindowLevelAndBehavior();
        if (snatchWindow) snatchWindow->applyWindowLevelAndBehavior();
    }

    /// 给在场且没在离开的客人猫也喂一条小鱼干（不计入主猫的喂食次数）
    std::vector<std::string> feedVisitors() {
        std::vector<std::string> fedNames;
        for (Visitor& visitor : visitors) {
            if (visitor.leaving || visitor.roam.isHome || visitor.reaction || visitor.queued) continue;
            visitor.queued = VisitEvent::feed;
            fedNames.push_back(visitor.profile.displayName());
        }
        return fedNames;
    }

    std::vector<RoamDirector::PlacedTrinket> placedTrinkets() const {
        std::vector<RoamDirector::PlacedTrinket> out;
        for (const Visitor& visitor : visitors) {
            if (const auto placed = visitor.roam.placedTrinket()) out.push_back(*placed);
        }
        return out;
    }

    std::vector<float> visitorXs() const {
        std::vector<float> out;
        for (const Visitor& visitor : visitors) {
            if (!visitor.roam.isHome) out.push_back(visitor.roam.pos.x);
        }
        return out;
    }

    /// 让客人猫也踩雪留脚印、爪子沾雪、抖落雪块
    void trackSnow(Snowpack& snowpack, float k) {
        for (Visitor& visitor : visitors) {
            if (visitor.roam.isHome) continue;
            const RoamPose pose = visitor.roam.pose();
            Snowpack::Walker walker;
            walker.pos = visitor.roam.pos;
            walker.surfaceID = visitor.roam.surfaceID;
            walker.moving = pose == RoamPose::walk || pose == RoamPose::run || pose == RoamPose::stalk;
            walker.running = pose == RoamPose::run;
            // 步态相位一直累加：取模后再转 float（每半个周期落一步，取 2π 的整数倍不影响落步时刻）
            walker.gaitPhase = static_cast<float>(std::fmod(visitor.roam.gaitPhase, 2 * kPi * 512));
            walker.facing = visitor.roam.facing;
            snowpack.track(walker, visitor.id, k);
            const bool shaking = pose == RoamPose::pawShake || pose == RoamPose::bodyShake;
            if (walker.moving && walker.surfaceID && snowpack.snowySurfaces().count(*walker.surfaceID)) {
                visitor.pawSnow = std::min(1.0f, visitor.pawSnow + 0.015f);
            } else if (!shaking) {
                visitor.pawSnow = std::max(0.0f, visitor.pawSnow - 0.004f);
            }
            if (shaking) {
                if (!visitor.snowShakeSpawned && visitor.roam.shakeProgress() > 0.3f) {
                    visitor.snowShakeSpawned = true;
                    snowpack.shakeOff(pose == RoamPose::pawShake ? Snowpack::Shake::paw : Snowpack::Shake::body,
                                      visitor.roam.pos, visitor.roam.facing, k, visitor.pawSnow);
                    visitor.pawSnow = pose == RoamPose::pawShake ? visitor.pawSnow * 0.3f : 0;
                }
            } else {
                visitor.snowShakeSpawned = false;
            }
        }
    }

    /// 演示（`--letter-demo`）：不走网络，假装「阿橘」带着一句话来了
    void demoLetter() { demoVisitor(std::string("中午一起吃饭吗？楼下新开了家面馆")); }

    /// 演示指定展示样式的带话客人
    void demoNote(VisitNoteStyle style) {
        std::string text;
        switch (style) {
            case VisitNoteStyle::envelope: text = "来找你玩啦，下午一起喝咖啡吗？☕"; break;
            case VisitNoteStyle::fullScreen: text = "中午一起吃饭吗？楼下新开了家面馆 🍜"; break;
            case VisitNoteStyle::urgent: text = "紧急！楼下咖啡店买一送一最后五分钟，速来！"; break;
        }
        demoVisitor(text, style);
    }

    /// 演示（`--visit-demo`、设置里的「客人预览」）：不走网络，假装来了一只叫「阿橘」的大橘
    void demoVisitor(const std::optional<std::string>& letter = std::string("来找你玩啦，下午一起喝咖啡吗？☕"),
                     std::optional<VisitNoteStyle> style = std::nullopt) {
        if (static_cast<int>(visitors.size()) >= maxGuests) return;
        const std::optional<PetSpec> pet = PetLibrary::shared().pet("orange-tabby");
        CatProfile profile;
        profile.name = "阿橘";
        profile.breed = pet ? pet->name : std::string("大橘");
        profile.coat = pet ? std::string(baseCoatRawValue(pet->style)) : std::string(rawValue(CatCoatTheme::orangeWhite));
        profile.eye = rawValue(EyeColorTheme::warmAmber);
        profile.petID = pet ? std::optional<std::string>(pet->id) : std::nullopt;
        profile.accessory = rawValue(CatAccessory::scarf);
        admit(profile, nullptr, letter ? VisitLetter::cleanNonEmpty(*letter) : std::nullopt, style);
    }

    // MARK: Actions（VisitCompanionActions.hpp）

    void showActions(const RoamWin* window, Pt screenPoint);
    std::optional<std::vector<VisitActionItem>> actionMenu(const std::string& visitorID);
    void perform(VisitEvent action, const RoamWin* window);
    void demoAction(VisitEvent action);
    std::optional<VisitorLook> stepActions(Visitor& visitor, const RoamWorld& host, double now, float time);
    static constexpr int maxEventsPerTrip = 30;
    static constexpr double minEventGap = 0.5;
    void guestHappened(const std::string& raw, std::optional<double> seconds);
    void recallUrgently();
    std::optional<double> leashedLeft() const;

    // MARK: Claw（VisitCompanionClaw.hpp）

    std::optional<std::string> clawBlocker(const Peer& peer) const;
    void grab(const Peer& peer);
    void demoClaw();
    CatProfile standIn(const std::string& name) const;
    void cancelClaw();
    void stepClaw(double now, const ClawScene& scene);
    void beingGrabbed(const CatProfile& profile, const std::optional<std::string>& peerID, const LinkPtr& link);
    void snatchLifted(RoamEdge edge);

    // MARK: Arena（VisitCompanionArena.hpp）

    /// 战书等对方点多久（对方 30 秒没点算没理，这边多等 10 秒）
    static constexpr double challengeTimeout = 30 + 10;
    /// 和同一位同事打完一场，多久以后才能再约（秒）
    static constexpr double arenaCooldown = 10 * 60;

    bool isInArena() const { return arenaBout.has_value(); }
    std::optional<std::string> challengeBlocker(const Peer& peer, Date at) const;
    double challengeOdds(const Peer& peer) const;
    void challenge(const Peer& peer);
    void receivedChallenge(const CatProfile& profile, const std::optional<std::string>& peerID, bool ring,
                           const LinkPtr& link);
    void answerChallenge(bool accept, VisitBusyReason reason = VisitBusyReason::declined);
    ArenaCatControl stepArena(double at, const Rect& visible, float unit);
    void endArena();
    void cancelArenaRequests();
    std::optional<VisitorLook> arenaHostLook() const;

    // MARK: Ringside（VisitCompanionRingside.hpp）

    /// 围观小笼子的大小（相对八角笼窗口）
    static constexpr float ringsideScale = 0.5f;
    /// 押注截止后多久还没等到结果就算这场没打成
    static constexpr double ringsideResultGrace = 6;
    /// 最多请几位同事围观
    static constexpr size_t ringsideMaxGuests = 16;

    void receivedRingside(const VisitMessage& invitation, const LinkPtr& link);
    void betOnRingside(ArenaScript::Side side);
    void hideRingside();
    void cancelRingside(const std::optional<std::string>& notice);
    /// visible：主屏幕可见区域（Mac 屏幕坐标）；unit：八角笼的画布单位（小笼子再缩一半）
    void stepRingside(double at, const Rect& visible, float unit);

    // MARK: Fight（VisitCompanionFight.hpp）

    void updateFight(const RoamWorld& host, const VisitHostCat& home, double now);
    void endFight();
    std::optional<VisitorLook> fightLook(const Visitor& visitor, double now) const;
    std::optional<VisitorLook> hostFightLook(double now) const;
    static VisitorLook look(const VisitFight& fight, double now, bool isHost);
    void requestFight(const std::string& visitorID);
    bool fightAvailable(const Visitor& visitor) const;
    void demoFight();
    bool updatePlaydate(double now, bool canPlay, bool autoPlay, bool userBusy);
    std::optional<RoamPlaymate> playmateForHost(Pt cat);
    void guestFought(bool won, const std::vector<std::string>& raw);
    std::string fightHomecoming(bool won, const std::string& host) const;
    /// 自家猫太累了：告诉你怎么回体力
    static std::string tiredNotice();
    /// 战斗力、体力变化写在提示末尾
    static std::string powerChange(PowerChange change, PowerChange stamina);

    // MARK: Frame（VisitCompanionFrame.hpp）

    void tick(double now);
    void stepVisitors(float dt, const RoamWorld& host, const VisitHostCat& home, float time,
                      const VisitCoopContext& coop, const std::function<void(const CatProfile&,
                                                                              const std::optional<std::string>&)>& onGreet);
    /// Swift 收 roamWindow / roamScreen / homeScreen：这里收它们的 frame / visibleFrame（Mac 坐标、像素）。
    /// scale = 设置里的大小 × 屏幕缩放（RoamShell 的 pixelsPerPoint）
    void stepHomeReply(float dt, const RoamDirector& roam, const std::optional<Rect>& roamWindowFrame,
                       const Rect& roamVisible, const Rect& homeRect, const Rect& homeVisible, float scale,
                       bool isPetVisible);
    static double timedBubbleAlpha(double age, double duration);

    // MARK: Trip Report（VisitCompanionTripReport.hpp）

    static constexpr double alertNoteDuration = VisitTripReport::alertNoteDuration;
    static constexpr double hurtReportDuration = VisitTripReport::hurtReportDuration;
    static constexpr double happyReportDuration = VisitTripReport::happyReportDuration;
    static constexpr int tripHistoryLimit = VisitTripReport::tripHistoryLimit;
    bool logTrip(const std::function<void(VisitTripLog&)>& update);
    void tripFinished(const Trip& ended);
    void dismissTripNote();
    void stepTripNote(float elapsed, const HomeBubbleAnchor& anchor, const HomeBubbleAnchor& seat, bool catIsHome,
                      bool yieldToReply);
    NotebookPage notebookPage(const std::string& catName, Date date) const;

    // MARK: Timing

    /// 敲门多久没人应就算了
    static constexpr double knockTimeout = 8;
    /// 关着门有猫敲门：等主人应门多久，没点就当没人在家
    static constexpr double answerWindow = 30;
    /// 对方说在应门了：客人这边最多再等多久（比主人家多等一会儿，免得两边同时到点）
    static constexpr double answerTimeout = answerWindow + 10;
    /// 往屏幕边走多久还没走出去（被什么事拦住了）就算了
    static constexpr double goingTimeout = 40;
    /// 客人最多待多久：到点了就请它回去（留够和自家猫玩两三轮的时间）
    static constexpr double maxStay = 120;
    /// 在同事那边最多待多久（对方一直没说「走了」，比如对方睡眠了）。
    /// 比主人家的 maxStay 多留 90 秒：客人到点时可能正在高处睡觉，醒来、爬下来、跑到屏幕边还要一阵
    static constexpr double awayTimeout = maxStay + 90;
    /// 回了来吧之后，等对方的猫走出它那边的屏幕最多等多久
    static constexpr double enterTimeout = 60;
    /// 屏幕上最多同时几只客人猫（不是限制串门，是免得十几只挤在一块屏幕上）
    static constexpr int maxGuests = 4;
    /// 连进来多久还不敲门就关掉（扫描工具、断了没说一声的连接）
    static constexpr double knockWait = 10;
    /// 最多同时开着几条连进来的连接
    static constexpr int maxIncoming = 16;
    /// 客人猫气泡停留时间
    static constexpr double visitorBubbleDuration = 25;
    /// 自家猫带回来回话的气泡停留时间
    static constexpr double homeReplyDuration = 20;
    /// 信封在头顶合拢停顿一会儿让视线注意到，再开始翻盖拆开
    static constexpr double bubbleClosedHold = 0.28;
    /// 信封气泡自动翻盖 + 展开信纸动画时长
    static constexpr double bubbleOpenDuration = 1.42;
    static constexpr double bubbleRevealTotal = bubbleClosedHold + bubbleOpenDuration;
    /// 兜底：进屏幕太久还没走到打招呼位置（如被障碍/互动拦住）也自动拆开
    static constexpr double bubbleRevealFallback = 2.8;
    /// 全屏大信纸 / 加急连弹最久停留时间（超时自动收起）
    static constexpr double overlayMaxDuration = 30;

private:
    std::optional<Trip> trip_;
    std::optional<RoamEdge> exitEdge_;
    /// 上次登记的门（nil = 串门关着）
    std::optional<VisitDoorMode> appliedDoor_;
    /// 这一帧的 pixelsPerPoint（设置里的大小 × 屏幕缩放）：从漫游世界的 scale 倒推，Swift 里是 CatSettings.shared.scale
    float petScale_ = 1;

    void postNotice(const std::string& text) {
        if (onNotice) onNotice(text);
    }

    /// 屏幕缩放（物理像素 / 点）：Swift 里按点写死的距离乘上它
    float screenScale() const { return petScale_ / std::max(0.01f, CatSettings::shared().scale); }

    template <class Pred>
    int indexOf(Pred pred) const {
        for (size_t i = 0; i < visitors.size(); ++i) {
            if (pred(visitors[i])) return static_cast<int>(i);
        }
        return -1;
    }

    /// 关掉还没进门的客人（close 会同步回调 onClose、从 pendingGuests 里删自己：先拷一份再关）
    void closePendingGuests() {
        std::vector<LinkPtr> links;
        for (const auto& entry : pendingGuests) links.push_back(entry.second.link);
        for (const LinkPtr& link : links) link->close();
        pendingGuests.clear();
    }

    std::vector<LinkPtr> copyIncoming() const {
        std::vector<LinkPtr> out;
        for (const auto& entry : incoming) out.push_back(entry.second);
        return out;
    }

    static VisitBubbleContent bubbleContent(std::optional<std::string> header, std::string text, bool reply,
                                            bool dismiss, VisitBubbleStyle style,
                                            std::string replyTitle = "回话",
                                            std::optional<CanvasImage> image = std::nullopt) {
        VisitBubbleContent content;
        content.header = std::move(header);
        content.text = std::move(text);
        content.showReplyButton = reply;
        content.showDismissButton = dismiss;
        content.style = style;
        content.replyTitle = std::move(replyTitle);
        content.image = std::move(image);
        return content;
    }

    /// 带话来的、还没送过已读：送一次
    static void sendReadAck(Visitor& visitor) {
        if (visitor.letter && !visitor.readAckSent) {
            visitor.readAckSent = true;
            if (visitor.link) visitor.link->send(VisitMessage::read());
        }
    }

    static void dismissOverlays(Visitor& visitor) {
        if (visitor.noteOverlay) visitor.noteOverlay->dismiss();
        visitor.noteOverlay.reset();
        if (visitor.urgentOverlay) visitor.urgentOverlay->dismiss();
        visitor.urgentOverlay.reset();
    }

    void handleAsGuest(const VisitMessage& message) {
        if (!trip_) return;
        Trip current = *trip_;
        switch (message.kind) {
            case VisitMessage::Kind::welcome:
                if (current.state != TripState::knocking) break;
                current.state = TripState::going;
                current.since = P::mediaTime();
                setTrip(current);
                exitEdge_ = randomBool() ? RoamEdge::left : RoamEdge::right;
                postNotice(setOffNotice(current));
                break;
            case VisitMessage::Kind::answering:
                if (current.state != TripState::knocking || current.answering) break;
                current.answering = true;
                current.since = P::mediaTime();
                setTrip(current);
                postNotice(!current.letter
                           ? "🔔 在「" + current.hostName + "」家门口敲门，等主人开门…"
                           : "🔔 叼着带话在「" + current.hostName + "」家门口敲门，告诉主人有信，等主人开门…");
                break;
            case VisitMessage::Kind::busy:
                tripEnded(VisitBusyReasonNotice(message.reason, current.hostName));
                break;
            case VisitMessage::Kind::fought:
                guestFought(message.won, message.injuries.value_or(std::vector<std::string>{}));
                break;
            case VisitMessage::Kind::happened:
                guestHappened(message.event, message.seconds);
                break;
            case VisitMessage::Kind::read:
                if (!current.letterRead) {
                    current.letterRead = true;
                    setTrip(current);
                    postNotice("💌 「" + current.hostName + "」拆开你的带话啦");
                }
                break;
            case VisitMessage::Kind::bye: {
                if (message.reply) {
                    if (const std::optional<std::string> replyText = VisitLetter::cleanNonEmpty(*message.reply)) {
                        showHomeReply(current.hostName, *replyText);
                        mailbox.receive(current.hostName + "（回话）", *replyText, now());
                        tripEnded(std::nullopt);
                        return;
                    }
                }
                std::string text;
                if (current.fightResult) {
                    text = fightHomecoming(*current.fightResult, current.hostName);
                } else if (current.lastEvent) {
                    text = VisitEventHomecoming(*current.lastEvent, current.hostName);
                } else if (current.grabbed) {
                    text = "🏠 从「" + current.hostName + "」家逃回来啦（被飞爪抓去的）";
                } else {
                    text = "🏠 从「" + current.hostName + "」家串门回来啦";
                }
                tripEnded(text);
                break;
            }
            default:
                break;
        }
    }

    /// 去串门连不上对方的电脑（被拒、握手一直没回）：对方根本没收到敲门，别说成没开门
    static std::string unreachableNotice(const std::string& host) {
        return "🔌 连不上「" + host + "」的电脑，可能被对方防火墙挡住了，下次再去";
    }

    /// 对方开门了、自家猫出发时冒的气泡
    static std::string setOffNotice(const Trip& trip) {
        if (!trip.letter) return "🏠 去「" + trip.hostName + "」家串门啦";
        if (trip.noteStyle == VisitNoteStyle::urgent) return "🚨 带着加急带话冲去「" + trip.hostName + "」家啦";
        return "💌 叼着带话去「" + trip.hostName + "」家啦";
    }

    /// 有同事连进来：存住这条连接，等它敲门（连进来的太多了就不接）
    void accept(LinkPtr link) {
        if (static_cast<int>(incoming.size()) >= maxIncoming) {
            link->cancelConnection();
            return;
        }
        awaitingKnock[link.get()] = P::mediaTime();
        adoptAsHost(link);
        link->start();
    }

public:
    /// 把一条连接交给主人家这一侧收消息（连进来的；或者飞爪抓来本尊后，自己连过去的那条也接着当主人家用）
    void adoptAsHost(const LinkPtr& link) {
        const LinkKey key = link.get();
        incoming[key] = link;
        std::weak_ptr<Link> weak = link;
        link->onMessage = [this, weak](const VisitMessage& message) {
            if (LinkPtr strong = weak.lock()) handleAsHost(message, strong);
        };
        link->onClose = [this, key] {
            // 先拿住：下面从 incoming 里删掉时连接可能就析构了，而我们还在它的回调里
            LinkPtr keep;
            if (auto it = incoming.find(key); it != incoming.end()) keep = it->second;
            incoming.erase(key);
            awaitingKnock.erase(key);
            pendingGuests.erase(key);
            // 敲门的猫等不及先走了：收起问你开不开的气泡
            if (knockRequest && knockRequest->guest.link.get() == key) {
                knockRequest->bubble->orderOut();
                knockRequest.reset();
            }
            markLeaving(key);
        };
    }

private:
    void handleAsHost(const VisitMessage& message, const LinkPtr& link) {
        const LinkKey key = link.get();
        switch (message.kind) {
            case VisitMessage::Kind::knock: {
                awaitingKnock.erase(key);
                const std::optional<std::string> cleanedLetter =
                    message.letter ? VisitLetter::cleanNonEmpty(*message.letter) : std::nullopt;
                // 图只跟着带话走；解不开、太大的图直接丢掉，带话照常
                PendingGuest guest;
                guest.link = link;
                guest.profile = message.profile;
                guest.since = P::mediaTime();
                guest.letter = cleanedLetter;
                guest.noteStyle = message.style ? VisitNoteStyleFromRaw(*message.style) : std::nullopt;
                guest.imageData = !cleanedLetter || !message.image ? std::nullopt
                                                                    : P::validatedLetterImage(*message.image);
                guest.version = message.version.value_or(1);
                if (const std::optional<VisitBusyReason> reason = refusal(guest)) {
                    link->send(VisitMessage::busy(std::string(rawValue(*reason))), true);
                } else if (CatSettings::shared().visitDoorMode == VisitDoorMode::closed) {
                    askToOpen(guest);
                } else {
                    pendingGuests[key] = guest;
                    link->send(VisitMessage::welcome());
                }
                break;
            }
            case VisitMessage::Kind::enter: {
                auto it = pendingGuests.find(key);
                if (it == pendingGuests.end()) return;
                const PendingGuest pending = it->second;
                pendingGuests.erase(it);
                admit(pending.profile, link, pending.letter, pending.noteStyle, pending.imageData, pending.version);
                break;
            }
            case VisitMessage::Kind::recall:
                // 拴着的猫叫不回去（第 3 版的客人自己也不会发）；断了连接照样放它走
                pendingGuests.erase(key);
                markLeaving(key, true);
                break;
            case VisitMessage::Kind::grab:
                awaitingKnock.erase(key);
                beingGrabbed(message.profile, message.from, link);
                break;
            case VisitMessage::Kind::challenge:
                awaitingKnock.erase(key);
                receivedChallenge(message.profile, message.from, message.ring == std::optional<bool>(true), link);
                break;
            case VisitMessage::Kind::ringside:
                awaitingKnock.erase(key);
                receivedRingside(message, link);
                break;
            default:
                break;
        }
    }

    /// 为什么不让这位客人进来（nil = 开着门直接请进，或者关着门让它敲门）。不用谁点同意就婉拒的：
    /// 关了串门、不合群、小猫藏起来了、在开会（可能在共享屏幕）、屏幕上已经挤满客人；
    /// 关着门时旧版本客人等不了敲门，直接说关门了；门口已经有猫在敲门，后来的下次再来
    std::optional<VisitBusyReason> refusal(const PendingGuest& guest) const {
        const CatSettings& settings = CatSettings::shared();
        const VisitDoorMode door = settings.visitDoorMode;
        if (!settings.visits) return VisitBusyReason::off;
        if (door == VisitDoorMode::antisocial || (door == VisitDoorMode::closed && guest.version < VisitService::knockSince)) {
            return VisitBusyReason::closed;
        }
        if (busyReason) {
            if (const std::optional<VisitBusyReason> busy = busyReason()) return busy;
        }
        if (door == VisitDoorMode::closed && knockRequest) return VisitBusyReason::queued;
        if (static_cast<int>(visitors.size() + pendingGuests.size()) >= maxGuests) return VisitBusyReason::full;
        return std::nullopt;
    }

    /// 关着门有猫来敲门：自家猫头顶冒个气泡问你开不开，告诉对方「在应门了」，让它多等一会儿
    void askToOpen(const PendingGuest& guest) {
        auto bubble = std::make_shared<Bubble>();
        bubble->update(knockBubbleContent(guest));
        bubble->setOpenProgress(0);
        bubble->onReply = [this] { answerKnock(true); };
        bubble->onDismiss = [this] { answerKnock(false); };
        knockRequest = KnockRequest{guest, bubble, 0};
        guest.link->send(VisitMessage::answering());
    }

    /// 敲门气泡：叼着信来的要说清楚有信（加急的标出来、附了图也说），按钮写「开门看信」
    static VisitBubbleContent knockBubbleContent(const PendingGuest& guest) {
        const std::string name = guest.profile.displayName();
        if (!guest.letter) {
            return bubbleContent("🔔 「" + name + "」在敲门", "让它进来吗？", true, true, VisitBubbleStyle::openedLetter,
                                 "开门");
        }
        const bool urgent = guest.noteStyle == VisitNoteStyle::urgent;
        const std::string letter = urgent ? "一封加急带话" : "一封带话";
        const std::string extra = !guest.imageData ? "" : "（还附了一张图）";
        return bubbleContent(urgent ? "🚨 「" + name + "」叼着加急信在敲门" : "💌 「" + name + "」叼着信在敲门",
                             "给你带了" + letter + extra + "，开门就能看", true, true, VisitBubbleStyle::openedLetter,
                             "开门看信");
    }

public:
    /// 客人猫进门：从左边或右边屏幕外跳进来。recordVisit = false：飞爪抓来的分身（没真来过），不记来访
    std::string admit(const CatProfile& profile, LinkPtr link, const std::optional<std::string>& letter = std::nullopt,
                      std::optional<VisitNoteStyle> style = std::nullopt,
                      const std::optional<std::vector<uint8_t>>& imageData = std::nullopt,
                      int version = VisitService::protocolVersion, bool recordVisit = true) {
        RoamDirector roam;
        roam.goOutNow();
        auto window = std::make_shared<RoamWin>();
        std::weak_ptr<RoamWin> weakWindow = window;
        window->onClick = [this, weakWindow](Pt point) {
            if (auto strong = weakWindow.lock()) showActions(strong.get(), point);
        };
        const std::optional<std::string> cleanedLetter = letter ? VisitLetter::cleanNonEmpty(*letter) : std::nullopt;
        const VisitNoteStyle effectiveStyle = style.value_or(CatSettings::shared().visitNoteDefaultStyle);
        Visitor visitor;
        visitor.link = std::move(link);
        visitor.profile = profile;
        visitor.edge = randomBool() ? RoamEdge::left : RoamEdge::right;
        visitor.arrived = P::mediaTime();
        visitor.window = window;
        visitor.roam = roam;
        visitor.letter = cleanedLetter;
        visitor.noteStyle = effectiveStyle;
        visitor.version = version;
        // 名片上写着的伤：来的时候就带着
        if (profile.injuries) {
            for (const std::string& raw : *profile.injuries) {
                if (auto injury = FightInjuryFromRaw(raw)) visitor.injuries.insert(*injury);
            }
        }
        if (cleanedLetter && imageData) {
            if (std::optional<CanvasImage> image = P::letterImage(*imageData)) {
                visitor.letterImage = image;
                visitor.letterImageData = imageData;
            }
        }
        if (recordVisit) {
            notebook.guestArrived(profile, now());
            lookbook.remember(profile, profile.displayName(), now());
            lookbook.save();
        }
        if (cleanedLetter) {
            mailbox.receive(profile.displayName(), *cleanedLetter, now(), visitor.letterImageData);
            if (effectiveStyle == VisitNoteStyle::envelope) {
                const VisitBubbleContent content =
                    bubbleContent("「" + profile.displayName() + "」带话", *cleanedLetter, true, true,
                                  VisitBubbleStyle::openedLetter, "回话", visitor.letterImage);
                auto bubble = makeVisitorBubble(visitor.id, content);
                bubble->setOpenProgress(0);
                visitor.bubble = bubble;
            }
        }
        const std::string id = visitor.id;
        visitors.push_back(visitor);
        return id;
    }

private:
    /// 这位客人家里有事、或者断了：请它回去
    void markLeaving(LinkKey link, bool unlessLeashed = false) {
        for (Visitor& visitor : visitors) {
            if (!visitor.link || visitor.link.get() != link) continue;
            if (unlessLeashed && visitor.leash) continue;
            visitor.leaving = true;
        }
    }

    std::shared_ptr<Bubble> makeVisitorBubble(const std::string& visitorID, const VisitBubbleContent& content) {
        auto bubble = std::make_shared<Bubble>();
        bubble->update(content);
        bubble->onReply = [this, visitorID] { requestReply(visitorID); };
        bubble->onDismiss = [this, visitorID] { dismissVisitorBubble(visitorID); };
        bubble->onImageClick = [this, visitorID] { showLetterImage(visitorID); };
        return bubble;
    }

    void dismissVisitorBubble(const std::string& visitorID) {
        const int index = indexOf([&](const Visitor& v) { return v.id == visitorID; });
        if (index < 0) return;
        Visitor& visitor = visitors[static_cast<size_t>(index)];
        sendReadAck(visitor);
        visitor.bubbleDismissed = true;
        if (visitor.bubble) visitor.bubble->orderOut();
    }

    void showHomeReply(const std::string& hostName, const std::string& text) {
        if (homeReply) homeReply->bubble->orderOut();
        auto bubble = std::make_shared<Bubble>();
        bubble->update(bubbleContent("「" + hostName + "」回话", text, false, true, VisitBubbleStyle::openedLetter));
        bubble->setOpenProgress(0);
        bubble->onDismiss = [this] { dismissHomeReply(); };
        homeReply = HomeReply{hostName, text, bubble, 0};
    }

    /// 关了串门：客人都请回去
    void dismissGuests() {
        closePendingGuests();
        for (Visitor& visitor : visitors) visitor.leaving = true;
    }

    // Actions
    std::vector<VisitActionItem> actionItems(const Visitor& visitor);
    VisitActionItem leashItem(const Visitor& visitor, const RoamWin* window, bool free);
    void startQueued(Visitor& visitor, const RoamWorld& host, double now);
    void release(size_t index, const std::string& text);
    void releaseLeash(Visitor& visitor, const std::string& text);
    void tell(const Visitor& visitor, VisitEvent event, std::optional<double> seconds = std::nullopt);

    // Fight
    bool canFight(const Visitor& visitor) const;
    void startFight(size_t index, Pt hostFeet, double now);
    void advanceFight(const RoamWorld& host, double now);
    void settleFight(const VisitFight& fight, size_t index);
    void updateFightOverlay(const VisitFight& fight, float unit, const Visitor& visitor, double now);
    bool isPlayableVisitor(const Visitor& visitor) const;

    // Frame
    void stepKnockRequest(float dt, const HomeBubbleAnchor& anchor, const std::shared_ptr<Bubble>& above, float pt);
    std::vector<RoamEvent> stepVisitor(size_t index, float dt, const RoamWorld& host, const VisitHostCat& home,
                                       float time, const VisitCoopContext& coop);
    void updateVisitorPetting(Visitor& current, float dt, bool enabled);
    void updateVisitorBubble(Visitor& current, float dt, const RoamWorld& host, const std::optional<VisitorLook>& look,
                             float edgeAlpha, const std::optional<Rect>& customScreenBounds);
    void updateVisitorOverlay(Visitor& current, float dt);
    static float edgeFadeAlpha(float x, float minX, float maxX, float unit);

    // Arena
    void handleChallengeReply(const VisitMessage& message);
    void dropChallengeLink();
    std::optional<VisitBusyReason> challengeRefusal() const;
    static VisitBubbleContent challengeBubbleContent(const CatProfile& profile);
    void stepArenaInvite(float dt, const HomeBubbleAnchor& anchor, const std::shared_ptr<Bubble>& above, float pt);
    void startArena(const ArenaMatch& match, PowerChange stamina, const std::string& cooldownKey,
                    std::optional<RingsideBroadcast> ringside = std::nullopt);
    static std::vector<FightInjury> arenaInjuries(const std::optional<std::vector<std::string>>& raw);

    // Ringside
    std::optional<RingsideBroadcast> inviteRingside(const VisitMessage& invitation,
                                                    const std::optional<std::string>& challengerID, int64_t seed,
                                                    bool challengerWins);
    void revealRingside();
    std::optional<VisitBusyReason> ringsideRefusal() const;
    void revealedRingside(int64_t seed, bool challengerWins);
    void finishRingside(const RingsideWatch& watch);
    ArenaMatch ringsideMatch(const RingsideWatch& watch) const;
    RingsideBar ringsideBar(const RingsideWatch& watch, double time) const;

    // Claw
    void handleClawReply(const VisitMessage& message);
    void clawLinkClosed(bool didConnect);
    void dropClawLink();
    ClawGrabPlan stepFishing(ClawGrabPlan plan, double now, const ClawScene& scene);
    void stepDelivering(const ClawGrabPlan& plan, double now, const ClawScene& scene);
    ClawGrabPlan startDelivery(ClawGrabPlan plan, const CatProfile& prey, double now, const ClawScene& scene);
    static std::string missNotice(const ClawGrabPlan& plan);
    void showClaw(const ClawRig::Frame& frame, const ClawScene& scene);
    std::optional<VisitBusyReason> snatchRefusal() const;

    // Trip Report
    void showTripNote(const std::string& header, const std::vector<std::string>& lines, bool home, double duration);
};

}  // namespace coolcat

#include "VisitCompanionActions.hpp"
#include "VisitCompanionArena.hpp"
#include "VisitCompanionClaw.hpp"
#include "VisitCompanionRingside.hpp"
#include "VisitCompanionFight.hpp"
#include "VisitCompanionFrame.hpp"
#include "VisitCompanionTripReport.hpp"
