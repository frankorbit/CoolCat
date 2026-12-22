#pragma once
// 从 Sources/VisitProtocol.swift 翻译：串门协议（名片、消息、一行一条 JSON 的编解码）、门的状态、带话、收信箱、
// 陪客人玩的节奏（PlaydateClock）、打招呼 / 协作站位（VisitGreeting / VisitCoopSpot）。
// JSON 形状和 Swift 合成的 Codable 完全一样：有关联值的 case 写成 {"knock":{"profile":{…},"version":7}}，
// 没有关联值的写成 {"welcome":{}}，nil 的可选关联值不写。键顺序照 CodingKeys（macOS 那边紧凑输出时键是乱序的，
// 解码不在乎顺序）。
// VisitHostCat / VisitGreeting / VisitCoopSpot 用到 CatRoam.hpp 里的 RoamWorld 等类型：那个头文件还没翻译时整段跳过。
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <functional>
#include <optional>
#include <string>
#include <vector>
#include "CombatPower.hpp"
#include "Geometry.hpp"
#include "Json.hpp"
#include "PetSpec.hpp"
#include "Platform.hpp"

#if __has_include("CatRoam.hpp")
#include "CatRoam.hpp"
#define COOLCAT_VISIT_HAS_ROAM 1
#endif

namespace coolcat {

namespace visitdetail {

/// 去掉换行、制表符这些控制字符（CharacterSet.controlCharacters，逐个码点换成空格）和首尾空白（.whitespaces），
/// 太长的截断（按码点数，近似 Swift 的 Character 数）
inline std::string cleanOneLine(const std::string& raw, size_t maxLength) {
    std::vector<uint32_t> cps = utf8CodePoints(raw);
    for (uint32_t& cp : cps) {
        if (charset::isControl(cp)) cp = ' ';
    }
    return utf8Prefix(charset::trimmingWhitespaces(utf8FromCodePoints(cps)), maxLength);
}

}  // namespace visitdetail

// MARK: - Cat Profile

/// 一只猫的「名片」：串门时发给同事，同事那边照着它画出一模一样的猫，头上顶着名字。
/// 毛色、瞳色、装扮都用设置里的原始值（两边是同一个 App，认得出来）
struct CatProfile {
    /// 你给它取的名字（空 = 没取）
    std::string name;
    /// 品种名（没取名字时顶在头上的就是它）
    std::string breed;
    /// CatCoatTheme.rawValue
    std::string coat;
    /// EyeColorTheme.rawValue
    std::string eye;
    /// PetSpec.id（大橘、狸花这些）；经典 4 只为 nil
    std::optional<std::string> petID;
    /// CatAccessory.rawValue
    std::string accessory;
    /// PetSpec 猫的完整外观规格（内置与本地自定义猫串门时都携带，对方没有对应版本或 JSON 也能画出来）
    std::optional<PetSpec> petSpec = std::nullopt;
    /// 身上还没好的伤（FightInjury 原始值，第 4 版起）：打输了的猫去串门，对方那边也看得到它鼻青脸肿
    std::optional<std::vector<std::string>> injuries = std::nullopt;
    /// 战斗力（1…100，第 8 版起）：旧版本没写，当 10
    std::optional<int> power = std::nullopt;
    /// 体力（0…100，第 8 版起）：旧版本没写，当满的
    std::optional<int> stamina = std::nullopt;
    std::optional<bool> accountCombat = std::nullopt;
    std::optional<bool> siameseSanta = std::nullopt;

    /// 名字最长几个字：顶在头上的小牌子放得下
    static constexpr int maxNameLength = 12;

    /// 顶在头上的名字：取了就用名字，没取就用品种名。都是局域网里别人发来的，一样清理、截断
    std::string displayName() const {
        const std::string trimmed = cleanName(name);
        if (!trimmed.empty()) return trimmed;
        const std::string kind = cleanName(breed);
        return kind.empty() ? "同事的猫" : kind;
    }

    /// 去掉换行、制表符这些控制字符和首尾空白，太长的截断
    static std::string cleanName(const std::string& raw) { return visitdetail::cleanOneLine(raw, maxNameLength); }

    /// Codable 编码：键顺序 name, breed, coat, eye, petID, accessory, petSpec, injuries, power, stamina，nil 的不写
    Json encode() const {
        Json out = Json::object();
        out.set("name", name);
        out.set("breed", breed);
        out.set("coat", coat);
        out.set("eye", eye);
        if (petID) out.set("petID", *petID);
        out.set("accessory", accessory);
        if (petSpec) out.set("petSpec", petSpec->encode());
        if (injuries) out.set("injuries", codable::stringArray(*injuries));
        if (power) out.set("power", *power);
        if (stamina) out.set("stamina", *stamina);
        if (accountCombat) out.set("accountCombat", *accountCombat);
        if (siameseSanta) out.set("siameseSanta",*siameseSanta);
        return out;
    }

    /// 名片是别的版本的 CoolCat 发来的：缺了的字段用默认值，多出来的字段不管。
    /// 以后给名片加字段，新旧版本之间照样串得了门（只加不删，新字段都要能缺省）
    static std::optional<CatProfile> decode(const Json& json) {
        if (!json.isObject()) return std::nullopt;
        bool ok = true;
        CatProfile p;
        p.name = codable::optionalString(json, "name", ok).value_or("");
        p.breed = codable::optionalString(json, "breed", ok).value_or("");
        p.coat = codable::optionalString(json, "coat", ok).value_or("");
        p.eye = codable::optionalString(json, "eye", ok).value_or("");
        p.petID = codable::optionalString(json, "petID", ok);
        p.accessory = codable::optionalString(json, "accessory", ok).value_or("");
        if (const Json* spec = json.find("petSpec"); spec && !spec->isNull()) {
            p.petSpec = PetSpec::decode(*spec);
            if (!p.petSpec) return std::nullopt;
        }
        // 局域网里别人发来的：最多认几条，认不出的伤由用的地方丢掉
        if (auto flag = json.find("accountCombat")) p.accountCombat = flag->asBool();
        if (auto santa=json.find("siameseSanta")) p.siameseSanta=santa->asBool();
        p.injuries = codable::optionalStringArray(json, "injuries", ok);
        if (p.injuries && p.injuries->size() > 8) p.injuries->resize(8);
        // 战斗力、体力解不开（小数、字符串）就当没写，不连累整张名片
        if (const Json* value = json.find("power")) {
            if (auto number = value->asInt()) p.power = CombatPower::clamp(*number);
        }
        if (const Json* value = json.find("stamina")) {
            if (auto number = value->asInt()) p.stamina = Stamina::clamp(*number);
        }
        if (!ok) return std::nullopt;
        return p;
    }
};

inline bool operator==(const CatProfile& a, const CatProfile& b) {
    return a.name == b.name && a.breed == b.breed && a.coat == b.coat && a.eye == b.eye && a.petID == b.petID &&
           a.accessory == b.accessory && a.petSpec == b.petSpec && a.injuries == b.injuries && a.power == b.power &&
           a.stamina == b.stamina && a.accountCombat == b.accountCombat && a.siameseSanta==b.siameseSanta;
}
inline bool operator!=(const CatProfile& a, const CatProfile& b) { return !(a == b); }

namespace CombatPower {
/// 名片上的战斗力（旧版本没写的当初始值）
inline int of(const CatProfile& profile) { return clamp(profile.power.value_or(initial)); }
}  // namespace CombatPower

namespace Stamina {
/// 名片上的体力（旧版本没写的当满的）
inline int of(const CatProfile& profile) { return clamp(profile.stamina.value_or(maximum)); }
}  // namespace Stamina

// MARK: - Messages

/// 串门时两边来回发的消息。客人（guest）是出门的那只猫的主人，主人家（host）是被串门的那台电脑：
///
///     客人 → knock（我想来串门，这是我的名片、我说的是第几版协议；带话时附上 letter，还可以附一张图 image）
///     主人家 → welcome（来吧）/ busy（不方便：开会、客人太多、猫藏起来了……reason 里写着）
///     主人家关着门 → answering（主人在决定开不开，客人多等一会儿）→ 主人点开门才 welcome，不开 / 没应就 busy
///     客人的猫走出自家屏幕 → enter（我出门了）→ 主人家屏幕边跳进来一只猫
///     客人家有急事 → recall（快回来）→ 主人家的客人猫跑出屏幕
///     带话：主人看到气泡了 → read（主人家发给客人：拆开带话啦）
///     主人家揍 / 揪尾巴 / 喂鱼 / 拴住 / 解开了客人猫 → happened（告诉客人：你家猫在这边遇到了什么）
///     两只猫打了一架 → fought（告诉客人：你家猫打赢了 / 打输了落下哪些伤，伤跟着猫回家）
///     客人猫离开主人家屏幕 → bye（它走了，可选带上主人家回话 reply）→ 客人家的猫从屏幕边走回来
///
/// 兼容规则：只加不删。新加的关联值一律可选（旧版本发来的消息里没有它，解出来是 nil；旧版本收到多出来的字段直接忽略），
/// 新加的消息类型旧版本解不开会丢掉，所以新流程要在对方的版本号够了时才用
///
/// C++：有关联值的枚举 → kind + 各 case 的字段（只有当前 case 的字段有意义），用同名静态函数构造
struct VisitMessage {
    enum class Kind {
        knock, welcome, answering, busy, enter, recall, read, happened, fought, bye, grab, grabbed, challenge, duel,
        ringside, ringResult
    };

    Kind kind = Kind::welcome;

    // knock
    CatProfile profile;
    std::optional<int> version;
    /// letter：带话时附上的一句话（第 2 版起）；style：展示样式（信封 / 全屏 / 加急，第 3 版起可选）；
    /// image：带话附的一张图，JPEG 的 base64（第 7 版起，只发给第 7 版以上的主人家：旧版本单行收不了这么长）
    std::optional<std::string> letter;
    std::optional<std::string> style;
    std::optional<std::string> image;
    // busy
    /// reason：VisitBusyReason 的原始值；不认识的原因当作「不方便」
    std::optional<std::string> reason;
    // happened
    /// event 是 VisitEvent 的原始值，seconds 是拴多久（只有拴起来时有）。不认识的 event 直接忽略
    std::string event;
    std::optional<double> seconds;
    // fought
    /// 客人猫赢没赢、输了落下哪些伤（FightInjury 原始值）
    bool won = false;
    std::optional<std::vector<std::string>> injuries;
    // bye
    std::optional<std::string> reply;
    // grab（profile 是抓的一方的名片）/ grabbed（profile 是被抓猫的名片，version 是它的协议版本）
    /// from：抓的一方这次启动的编号
    std::optional<std::string> from;
    // challenge（profile 是发起方的名片，from 是它这次启动的编号）/ duel（profile 是被挑战方的名片）
    /// 这一场的种子、谁赢（injuries 是输的那只落下的伤）
    int64_t seed = 0;
    bool challengerWins = false;
    /// challenge：发起方认得围观（ring=1 的版本才带 true），对方可以开 30 秒准备时间让同事押注
    std::optional<bool> ring;
    /// duel：亮相后定格倒数几秒（发起方没带 ring 时不写）
    std::optional<double> prep;
    // ringside（profile 是发起方的名片，opponent 是被挑战方的）：发起方的胜率、准备时间（必填）
    Json skills; // Optional presentation only. Never used to choose a winner.
    // ringResult：种子、谁赢（seed / challengerWins）
    CatProfile opponent;
    double chance = 0.5;

    static VisitMessage knock(CatProfile profile, std::optional<int> version = std::nullopt,
                              std::optional<std::string> letter = std::nullopt,
                              std::optional<std::string> style = std::nullopt,
                              std::optional<std::string> image = std::nullopt) {
        VisitMessage m;
        m.kind = Kind::knock;
        m.profile = std::move(profile);
        m.version = version;
        m.letter = std::move(letter);
        m.style = std::move(style);
        m.image = std::move(image);
        return m;
    }
    static VisitMessage welcome() { return of(Kind::welcome); }
    /// 主人家关着门，在问主人开不开（第 5 版起，只发给第 5 版以上的客人）：客人别按没开门算，等 welcome / busy
    static VisitMessage answering() { return of(Kind::answering); }
    static VisitMessage busy(std::optional<std::string> reason = std::nullopt) {
        VisitMessage m = of(Kind::busy);
        m.reason = std::move(reason);
        return m;
    }
    static VisitMessage enter() { return of(Kind::enter); }
    static VisitMessage recall() { return of(Kind::recall); }
    /// 主人看到 / 拆开带话了（第 2 版起）
    static VisitMessage read() { return of(Kind::read); }
    /// 主人家对客人猫做了什么（第 3 版起，只发给第 3 版以上的客人）
    static VisitMessage happened(std::string event, std::optional<double> seconds = std::nullopt) {
        VisitMessage m = of(Kind::happened);
        m.event = std::move(event);
        m.seconds = seconds;
        return m;
    }
    /// 两只猫打了一架（第 4 版起，主人家只发给第 4 版以上的客人）
    static VisitMessage fought(bool won, std::optional<std::vector<std::string>> injuries = std::nullopt) {
        VisitMessage m = of(Kind::fought);
        m.won = won;
        m.injuries = std::move(injuries);
        return m;
    }
    static VisitMessage bye(std::optional<std::string> reply = std::nullopt) {
        VisitMessage m = of(Kind::bye);
        m.reply = std::move(reply);
        return m;
    }
    /// 机械飞爪来抓猫（只发给登记里写着 claw=1 的同事）
    static VisitMessage grab(CatProfile profile, std::optional<std::string> from = std::nullopt) {
        VisitMessage m = of(Kind::grab);
        m.profile = std::move(profile);
        m.from = std::move(from);
        return m;
    }
    /// 被抓的猫已经拎出屏幕：带上它的名片和协议版本，之后按客人走
    static VisitMessage grabbed(CatProfile profile, std::optional<int> version = std::nullopt) {
        VisitMessage m = of(Kind::grabbed);
        m.profile = std::move(profile);
        m.version = version;
        return m;
    }

    /// 下战书（第 8 版起，只发给认得约架的同事）：发起方的名片（带战斗力）、这次启动的编号；
    /// ring：发起方认得围观，对方可以开 30 秒准备时间让同事押注
    static VisitMessage challenge(CatProfile profile, std::optional<std::string> from = std::nullopt,
                                  std::optional<bool> ring = std::nullopt) {
        VisitMessage m = of(Kind::challenge);
        m.profile = std::move(profile);
        m.from = std::move(from);
        m.ring = ring;
        return m;
    }
    /// 被挑战方点了应战：它的名片、这一场的种子、谁赢、输的那只落下哪些伤。
    /// 结果由被挑战方掷（它输了不扣分，没理由作弊），两边照同一个种子演同一场；不应战回 busy
    /// prep：亮相后定格倒数几秒（发起方没带 ring 时不写，旧版本照旧马上开打）
    static VisitMessage duel(CatProfile profile, int64_t seed, bool challengerWins,
                             std::optional<std::vector<std::string>> injuries = std::nullopt,
                             std::optional<double> prep = std::nullopt) {
        VisitMessage m = of(Kind::duel);
        m.profile = std::move(profile);
        m.seed = seed;
        m.challengerWins = challengerWins;
        m.injuries = std::move(injuries);
        m.prep = prep;
        return m;
    }
    /// 八角笼开打了，请局域网里的同事围观（被挑战方应战后发给登记里写着 ring=1 的同事，不发给两个当事人）：
    /// 两边的名片、发起方的胜率、准备时间。结果先不说：准备时间倒数完才在同一条连接上发 ringResult，发完就关
    static VisitMessage ringside(CatProfile challenger, CatProfile challenged, double chance, double prep) {
        VisitMessage m = of(Kind::ringside);
        m.profile = std::move(challenger);
        m.opponent = std::move(challenged);
        m.chance = chance;
        m.prep = prep;
        return m;
    }
    /// 押注截止，揭晓这一场：种子、谁赢。没等到这条连接就断了 = 这场没打成，押的退回去
    static VisitMessage ringResult(int64_t seed, bool challengerWins) {
        VisitMessage m = of(Kind::ringResult);
        m.seed = seed;
        m.challengerWins = challengerWins;
        return m;
    }

    /// 一行消息最长多少字节：要装得下带图的敲门消息（VisitLetterImage.maxEncodedLength 加上名片）
    static constexpr size_t maxLineLength = 512 * 1024;

    /// case 名（JSON 外层的键）
    static const char* caseName(Kind kind) {
        switch (kind) {
            case Kind::knock: return "knock";
            case Kind::welcome: return "welcome";
            case Kind::answering: return "answering";
            case Kind::busy: return "busy";
            case Kind::enter: return "enter";
            case Kind::recall: return "recall";
            case Kind::read: return "read";
            case Kind::happened: return "happened";
            case Kind::fought: return "fought";
            case Kind::bye: return "bye";
            case Kind::grab: return "grab";
            case Kind::grabbed: return "grabbed";
            case Kind::challenge: return "challenge";
            case Kind::duel: return "duel";
            case Kind::ringside: return "ringside";
            case Kind::ringResult: return "ringResult";
        }
        return "welcome";
    }

    /// Swift 合成的 Codable：{"<case>":{<关联值标签>: 值, …}}
    Json encode() const {
        Json body = Json::object();
        switch (kind) {
            case Kind::knock:
                body.set("profile", profile.encode());
                if (version) body.set("version", *version);
                if (letter) body.set("letter", *letter);
                if (style) body.set("style", *style);
                if (image) body.set("image", *image);
                break;
            case Kind::busy:
                if (reason) body.set("reason", *reason);
                break;
            case Kind::happened:
                body.set("event", event);
                if (seconds) body.set("seconds", *seconds);
                break;
            case Kind::fought:
                body.set("won", won);
                if (injuries) body.set("injuries", codable::stringArray(*injuries));
                break;
            case Kind::bye:
                if (reply) body.set("reply", *reply);
                break;
            case Kind::grab:
                body.set("profile", profile.encode());
                if (from) body.set("from", *from);
                break;
            case Kind::grabbed:
                body.set("profile", profile.encode());
                if (version) body.set("version", *version);
                break;
            case Kind::challenge:
                body.set("profile", profile.encode());
                if (from) body.set("from", *from);
                if (ring) body.set("ring", *ring);
                break;
            case Kind::duel:
                body.set("profile", profile.encode());
                body.set("seed", seed);
                body.set("challengerWins", challengerWins);
                if(skills.isObject()) body.set("skills",skills);
                if (injuries) body.set("injuries", codable::stringArray(*injuries));
                if (prep) body.set("prep", *prep);
                break;
            case Kind::ringside:
                if(auto refs=skills.find("resources");refs && refs->asArray())
                    body.set("resources",*refs); // No cast list before the reveal.
                body.set("challenger", profile.encode());
                body.set("challenged", opponent.encode());
                body.set("chance", chance);
                body.set("prep", prep.value_or(0));
                break;
            case Kind::ringResult:
                body.set("seed", seed);
                body.set("challengerWins", challengerWins);
                if(skills.isObject()) body.set("skills",skills);
                break;
            case Kind::welcome:
            case Kind::answering:
            case Kind::enter:
            case Kind::recall:
            case Kind::read: break;
        }
        Json out = Json::object();
        out.set(caseName(kind), std::move(body));
        return out;
    }

    /// 和 JSONDecoder 一样严格的地方：外层必须是只有一个键的对象、键是认得的 case、里面是对象；
    /// 必填关联值（profile、event、won）缺了或类型不对、可选关联值类型不对，都解不开。多出来的键不管
    static std::optional<VisitMessage> decode(const Json& json) {
        const Json::Object* outer = json.asObject();
        if (!outer || outer->size() != 1) return std::nullopt;
        const std::string& key = outer->front().first;
        const Json& body = outer->front().second;
        if (!body.isObject()) return std::nullopt;
        std::optional<Kind> kind;
        for (Kind k : {Kind::knock, Kind::welcome, Kind::answering, Kind::busy, Kind::enter, Kind::recall, Kind::read,
                       Kind::happened, Kind::fought, Kind::bye, Kind::grab, Kind::grabbed, Kind::challenge,
                       Kind::duel, Kind::ringside, Kind::ringResult}) {
            if (key == caseName(k)) kind = k;
        }
        if (!kind) return std::nullopt;
        bool ok = true;
        VisitMessage m = of(*kind);
        switch (*kind) {
            case Kind::knock: {
                const Json* profileJson = body.find("profile");
                if (!profileJson) return std::nullopt;
                auto profile = CatProfile::decode(*profileJson);
                if (!profile) return std::nullopt;
                m.profile = std::move(*profile);
                m.version = codable::optionalInt(body, "version", ok);
                m.letter = codable::optionalString(body, "letter", ok);
                m.style = codable::optionalString(body, "style", ok);
                m.image = codable::optionalString(body, "image", ok);
                break;
            }
            case Kind::busy: m.reason = codable::optionalString(body, "reason", ok); break;
            case Kind::happened: {
                const std::string* eventValue = codable::requireString(body, "event", ok);
                if (!eventValue) return std::nullopt;
                m.event = *eventValue;
                m.seconds = codable::optionalDouble(body, "seconds", ok);
                break;
            }
            case Kind::fought: {
                const Json* wonJson = body.find("won");
                auto wonValue = wonJson ? wonJson->asBool() : std::nullopt;
                if (!wonValue) return std::nullopt;
                m.won = *wonValue;
                m.injuries = codable::optionalStringArray(body, "injuries", ok);
                break;
            }
            case Kind::bye: m.reply = codable::optionalString(body, "reply", ok); break;
            case Kind::grab:
            case Kind::grabbed: {
                const Json* profileJson = body.find("profile");
                if (!profileJson) return std::nullopt;
                auto profile = CatProfile::decode(*profileJson);
                if (!profile) return std::nullopt;
                m.profile = std::move(*profile);
                if (*kind == Kind::grab) {
                    m.from = codable::optionalString(body, "from", ok);
                } else {
                    m.version = codable::optionalInt(body, "version", ok);
                }
                break;
            }
            case Kind::challenge:
            case Kind::duel: {
                const Json* profileJson = body.find("profile");
                if (!profileJson) return std::nullopt;
                auto profile = CatProfile::decode(*profileJson);
                if (!profile) return std::nullopt;
                m.profile = std::move(*profile);
                if (*kind == Kind::challenge) {
                    m.from = codable::optionalString(body, "from", ok);
                    m.ring = codable::optionalBool(body, "ring", ok);
                    break;
                }
                // duel：种子、谁赢必填
                const Json* seedJson = body.find("seed");
                const Json* winsJson = body.find("challengerWins");
                auto seedValue = seedJson ? seedJson->asInt64() : std::nullopt;
                auto winsValue = winsJson ? winsJson->asBool() : std::nullopt;
                if (!seedValue || !winsValue) return std::nullopt;
                m.seed = *seedValue;
                m.challengerWins = *winsValue;
                if(auto plan=body.find("skills");plan && plan->isObject()) m.skills=*plan;
                m.injuries = codable::optionalStringArray(body, "injuries", ok);
                m.prep = codable::optionalDouble(body, "prep", ok);
                break;
            }
            case Kind::ringside: {
                if(auto refs=body.find("resources");refs && refs->asArray() && refs->asArray()->size()<=2)
                    m.skills=Json::object().set("resources",*refs).set("casts",Json::array());
                // 两张名片、胜率、准备时间都必填
                const Json* challengerJson = body.find("challenger");
                const Json* challengedJson = body.find("challenged");
                if (!challengerJson || !challengedJson) return std::nullopt;
                auto challenger = CatProfile::decode(*challengerJson);
                auto challenged = CatProfile::decode(*challengedJson);
                const Json* chanceJson = body.find("chance");
                const Json* prepJson = body.find("prep");
                auto chanceValue = chanceJson ? chanceJson->asDouble() : std::nullopt;
                auto prepValue = prepJson ? prepJson->asDouble() : std::nullopt;
                if (!challenger || !challenged || !chanceValue || !prepValue) return std::nullopt;
                m.profile = std::move(*challenger);
                m.opponent = std::move(*challenged);
                m.chance = *chanceValue;
                m.prep = *prepValue;
                break;
            }
            case Kind::ringResult: {
                const Json* seedJson = body.find("seed");
                const Json* winsJson = body.find("challengerWins");
                auto seedValue = seedJson ? seedJson->asInt64() : std::nullopt;
                auto winsValue = winsJson ? winsJson->asBool() : std::nullopt;
                if (!seedValue || !winsValue) return std::nullopt;
                m.seed = *seedValue;
                m.challengerWins = *winsValue;
                if(auto plan=body.find("skills");plan && plan->isObject()) m.skills=*plan;
                break;
            }
            case Kind::welcome:
            case Kind::answering:
            case Kind::enter:
            case Kind::recall:
            case Kind::read: break;
        }
        if (!ok) return std::nullopt;
        return m;
    }

    /// 一条消息一行 JSON（以换行分隔，TCP 上按行拆）
    std::optional<std::string> encodedLine() const {
        auto data = encode().dump();
        if (!data) return std::nullopt;
        data->push_back('\n');
        return data;
    }

    /// 从收到的字节流里拆出完整的几行消息，剩下没收完的留在 buffer 里；解不开的行直接丢掉
    static std::vector<VisitMessage> drain(std::string& buffer) {
        std::vector<VisitMessage> messages;
        size_t start = 0;
        while (true) {
            const size_t newline = buffer.find('\n', start);
            if (newline == std::string::npos) break;
            const std::string_view line(buffer.data() + start, newline - start);
            start = newline + 1;
            if (auto json = Json::parse(line)) {
                if (auto message = decode(*json)) messages.push_back(std::move(*message));
            }
        }
        // 一次性挪掉解析过的部分（逐行 erase 会是 O(n²)）
        buffer.erase(0, start);
        // 一直没有换行、又特别长：不是我们的消息，清掉免得越攒越多（带图的敲门消息最长几百 KB）
        if (buffer.size() > maxLineLength) buffer.clear();
        return messages;
    }

    static std::vector<VisitMessage> drain(std::vector<uint8_t>& buffer) {
        std::string text(buffer.begin(), buffer.end());
        auto messages = drain(text);
        buffer.assign(text.begin(), text.end());
        return messages;
    }

private:
    static VisitMessage of(Kind kind) {
        VisitMessage m;
        m.kind = kind;
        return m;
    }
};

/// Equatable：只比当前 case 的关联值
inline bool operator==(const VisitMessage& a, const VisitMessage& b) {
    if (a.kind != b.kind) return false;
    using Kind = VisitMessage::Kind;
    switch (a.kind) {
        case Kind::knock:
            return a.profile == b.profile && a.version == b.version && a.letter == b.letter && a.style == b.style &&
                   a.image == b.image;
        case Kind::busy: return a.reason == b.reason;
        case Kind::happened: return a.event == b.event && a.seconds == b.seconds;
        case Kind::fought: return a.won == b.won && a.injuries == b.injuries;
        case Kind::bye: return a.reply == b.reply;
        case Kind::grab: return a.profile == b.profile && a.from == b.from;
        case Kind::grabbed: return a.profile == b.profile && a.version == b.version;
        case Kind::challenge: return a.profile == b.profile && a.from == b.from && a.ring == b.ring;
        case Kind::duel:
            return a.profile == b.profile && a.seed == b.seed && a.challengerWins == b.challengerWins &&
                   a.injuries == b.injuries && a.prep == b.prep && a.skills==b.skills;
        case Kind::ringside:
            return a.profile == b.profile && a.opponent == b.opponent && a.chance == b.chance && a.prep == b.prep && a.skills==b.skills;
        case Kind::ringResult: return a.seed == b.seed && a.challengerWins == b.challengerWins && a.skills==b.skills;
        case Kind::welcome:
        case Kind::answering:
        case Kind::enter:
        case Kind::recall:
        case Kind::read: return true;
    }
    return false;
}
inline bool operator!=(const VisitMessage& a, const VisitMessage& b) { return !(a == b); }

// MARK: - Door

/// 串门的门：开门迎客；关门谢绝来访（自家猫照常出门）；不合群（不接客，自家猫也不出门）
enum class VisitDoorMode { open, closed, antisocial };

inline const char* rawValue(VisitDoorMode v) {
    switch (v) {
        case VisitDoorMode::open: return "open";
        case VisitDoorMode::closed: return "closed";
        case VisitDoorMode::antisocial: return "antisocial";
    }
    return "open";
}

inline const std::vector<VisitDoorMode>& VisitDoorModeAllCases() {
    static const std::vector<VisitDoorMode> all = {VisitDoorMode::open, VisitDoorMode::closed,
                                                   VisitDoorMode::antisocial};
    return all;
}

inline std::optional<VisitDoorMode> VisitDoorModeFromRaw(const std::string& raw) {
    for (auto v : VisitDoorModeAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

/// 关着门：同事的猫不会自己进来（关门要先敲门，不合群敲了也不开）
inline bool isShut(VisitDoorMode mode) { return mode != VisitDoorMode::open; }
/// 自家猫也不出门
inline bool staysHome(VisitDoorMode mode) { return mode == VisitDoorMode::antisocial; }

inline const char* icon(VisitDoorMode mode) {
    switch (mode) {
        case VisitDoorMode::open: return "🏠";
        case VisitDoorMode::closed: return "🚪";
        case VisitDoorMode::antisocial: return "🙈";
    }
    return "🏠";
}

inline const char* menuTitle(VisitDoorMode mode) {
    switch (mode) {
        case VisitDoorMode::open: return "🏠 开门（欢迎串门）";
        case VisitDoorMode::closed: return "🚪 关门（来客要先敲门）";
        case VisitDoorMode::antisocial: return "🙈 不合群（不接客，也不出门）";
    }
    return "";
}

inline const char* shortTitle(VisitDoorMode mode) {
    switch (mode) {
        case VisitDoorMode::open: return "开门";
        case VisitDoorMode::closed: return "关门";
        case VisitDoorMode::antisocial: return "不合群";
    }
    return "";
}

/// 设置里选择器下面的说明
inline const char* detail(VisitDoorMode mode) {
    switch (mode) {
        case VisitDoorMode::open: return "同事的猫可以来串门，自家猫闲着也会自己出门";
        case VisitDoorMode::closed: return "同事的猫不会自己进门：来了先敲门，你点「开门」才进来；自家猫仍可出门串门";
        case VisitDoorMode::antisocial:
            return "不接待同事的猫（敲门也不开），自家猫也哪儿都不去；对方列表里会显示「不合群」";
    }
    return "";
}

/// 切过来时冒的气泡
inline const char* notice(VisitDoorMode mode) {
    switch (mode) {
        case VisitDoorMode::open: return "🏠 开门迎客啦，欢迎同事的猫来串门";
        case VisitDoorMode::closed: return "🚪 已开启关门模式，同事的猫来了要先敲门";
        case VisitDoorMode::antisocial: return "🙈 不合群模式：不接待客人，小猫也不出门了";
    }
    return "";
}

/// 同事家是这个状态时，列表里怎么说
inline const char* peerStatus(VisitDoorMode mode) {
    switch (mode) {
        case VisitDoorMode::open: return "开着门";
        case VisitDoorMode::closed: return "关门了";
        case VisitDoorMode::antisocial: return "不合群";
    }
    return "";
}

// MARK: - Busy

/// 主人家为什么不方便
enum class VisitBusyReason {
    /// 在开会（可能在共享屏幕）
    meeting,
    /// 屏幕上客人太多了
    full,
    /// 主人把小猫藏起来了
    hidden,
    /// 主人关了串门
    off,
    /// 主人开启了关门模式（旧版本客人等不了敲门、或主人不合群）
    closed,
    /// 敲了门，主人没给开（第 5 版起）
    declined,
    /// 敲了门，一直没人应（第 5 版起）
    noAnswer,
    /// 门口已经有别的猫在敲门了（第 5 版起）
    queued,
    /// 自家猫不在家（出门串门、正被别的飞爪抓着），飞爪抓了个空
    away,
    /// 太累了（体力见底），接不了战书
    tired,
};

inline const char* rawValue(VisitBusyReason v) {
    switch (v) {
        case VisitBusyReason::meeting: return "meeting";
        case VisitBusyReason::full: return "full";
        case VisitBusyReason::hidden: return "hidden";
        case VisitBusyReason::off: return "off";
        case VisitBusyReason::closed: return "closed";
        case VisitBusyReason::declined: return "declined";
        case VisitBusyReason::noAnswer: return "noAnswer";
        case VisitBusyReason::queued: return "queued";
        case VisitBusyReason::away: return "away";
        case VisitBusyReason::tired: return "tired";
    }
    return "meeting";
}

inline const std::vector<VisitBusyReason>& VisitBusyReasonAllCases() {
    static const std::vector<VisitBusyReason> all = {
        VisitBusyReason::meeting, VisitBusyReason::full,     VisitBusyReason::hidden,   VisitBusyReason::off,
        VisitBusyReason::closed,  VisitBusyReason::declined, VisitBusyReason::noAnswer, VisitBusyReason::queued,
        VisitBusyReason::away,    VisitBusyReason::tired};
    return all;
}

inline std::optional<VisitBusyReason> VisitBusyReasonFromRaw(const std::string& raw) {
    for (auto v : VisitBusyReasonAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

/// 客人这边冒的气泡
inline std::string notice(VisitBusyReason reason, const std::string& host) {
    switch (reason) {
        case VisitBusyReason::meeting: return "「" + host + "」那边正在开会，下次再去";
        case VisitBusyReason::full: return "「" + host + "」家客人太多了，下次再去";
        case VisitBusyReason::hidden: return "「" + host + "」的猫藏起来了，下次再去";
        case VisitBusyReason::off: return "「" + host + "」关了串门";
        case VisitBusyReason::closed: return "🚪 「" + host + "」关门了，下次再去";
        case VisitBusyReason::declined: return "🚪 「" + host + "」没给开门，下次再去";
        case VisitBusyReason::noAnswer: return "🔔 「" + host + "」家没人应门，下次再去";
        case VisitBusyReason::queued: return "🔔 「" + host + "」家门口已经有猫在敲门了，下次再去";
        case VisitBusyReason::away: return "「" + host + "」的猫不在家，下次再去";
        case VisitBusyReason::tired: return "😮‍💨 「" + host + "」的猫累趴了，歇够了再来";
    }
    return "";
}

/// VisitBusyReason.notice(raw, host:)：原始值认不出来时说「不方便」
inline std::string VisitBusyReasonNotice(const std::optional<std::string>& raw, const std::string& host) {
    if (raw) {
        if (auto reason = VisitBusyReasonFromRaw(*raw)) return notice(*reason, host);
    }
    return "「" + host + "」那边现在不方便，下次再去";
}

// MARK: - Bonjour

struct VisitService {
    /// 串门协议的版本（敲门时带上，Bonjour 登记里也写着）：
    /// 1 = 串门；2 = 送信（knock 带 letter、主人家回 read）；3 = 互动（主人家发 happened）；
    /// 4 = 打架（主人家发 fought，名片里带着还没好的伤）；5 = 敲门（关着门时主人家先回 answering，主人点开门才 welcome）；
    /// 6 = 留给局域网小游戏（另一个分支）；7 = 带话附图（knock 带 image）；
    /// 8 = 战斗力（名片带 power）和约架（challenge / duel）
    static constexpr int protocolVersion = 8;
    /// 收得了信的最低版本
    static constexpr int lettersSince = 2;
    /// 收得了 happened（知道自家猫被揍、被拴）的最低版本：更旧的客人不发，也不能拴（它那边到点会把猫叫回去）
    static constexpr int eventsSince = 3;
    /// 收得了 fought（知道自家猫在别人家打了架）的最低版本
    static constexpr int fightsSince = 4;
    /// 等得了敲门（收到 answering 后多等一会儿）的最低版本：更旧的客人敲关着的门，直接说关门了
    static constexpr int knockSince = 5;
    /// 收得了带话附图的最低版本：更旧的主人家单行消息上限只有 64 KB，图发过去整条敲门都会丢
    static constexpr int letterImagesSince = 7;
    /// 接得了战书（challenge）的最低版本
    static constexpr int arenaSince = 8;
    static constexpr const char* versionKey = "v";
    /// 局域网里互相发现用的 Bonjour 服务类型（Windows：DnsServiceRegister / DnsServiceBrowse 用同一个）
    static constexpr const char* type = "_coolcat._tcp";
    /// TXT 记录里的键：这只猫顶在头上的名字、这次启动的编号（认出自己，不去串自己的门）
    static constexpr const char* nameKey = "name";
    static constexpr const char* idKey = "id";
    static constexpr const char* closedKey = "closed";
    /// 不合群（同时也写着 closed=1：旧版本只认得关门）
    static constexpr const char* antisocialKey = "antisocial";
    /// 这份登记是什么时候写的（毫秒）：同一只猫报了好几份（多网卡、旧的还没过期）时认最新的；旧版本不写，当 0
    static constexpr const char* revisionKey = "rev";
    /// 认得机械飞爪（收得了 grab）：和协议版本号分开写，免得和别的分支占用的版本号撞上
    static constexpr const char* clawKey = "claw";
    /// 认得约架（收得了 challenge）
    static constexpr const char* arenaKey = "arena";
    /// 认得围观八角笼（收得了 ringside、约架时开得了准备时间）
    static constexpr const char* ringKey = "ring";
    /// 约架的准备时间（押注时间）
    static constexpr double ringPrep = 30.0;
    /// 现在的战斗力（同事菜单里算胜率用）
    static constexpr const char* powerKey = "pw";
    /// 门的模式变了以后过这么久各再登记一遍：组播会丢包，同事错过了第一次的通告就会一直认缓存里的旧门
    static constexpr double reannounceDelays[] = {3, 15};
};

// MARK: - Playdate

/// 客人来了，自家猫什么时候去陪它玩、玩多久、什么时候回座位「接着工作」。纯逻辑，时间由调用方传入：
/// - 客人一进门：放下手头的事去玩（18～26 秒）
/// - 玩着的时候你在打字：至少玩 8 秒，然后回座位
/// - 回座位后过 20～40 秒，客人还在就又惦记着去玩（15～22 秒），如此往复，直到客人走
/// - 不方便玩（开会、agent 等你、番茄钟、踢文件、自家猫出门了）：马上不玩，方便了也要等下一轮
struct PlaydateClock {
    struct Phase {
        enum class Kind {
            /// 没有客人
            idle,
            playing,
            /// 回座位接着工作，到这个时刻又想去玩
            working,
        };
        Kind kind = Kind::idle;
        /// playing(since:until:)
        double since = 0;
        double until = 0;
        /// working(nextPlay:)
        double nextPlay = 0;

        static Phase idle() { return {}; }
        static Phase playing(double since, double until) { return {Kind::playing, since, until, 0}; }
        static Phase working(double nextPlay) { return {Kind::working, 0, 0, nextPlay}; }

        friend bool operator==(const Phase& a, const Phase& b) {
            if (a.kind != b.kind) return false;
            switch (a.kind) {
                case Kind::idle: return true;
                case Kind::playing: return a.since == b.since && a.until == b.until;
                case Kind::working: return a.nextPlay == b.nextPlay;
            }
            return false;
        }
        friend bool operator!=(const Phase& a, const Phase& b) { return !(a == b); }
    };

    /// ClosedRange<TimeInterval>
    struct Range {
        double lowerBound;
        double upperBound;
    };

    /// 至少玩这么久，你在打字也不马上回去
    static constexpr double minPlay = 8;
    static constexpr Range firstPlay = {18, 26};
    static constexpr Range laterPlay = {15, 22};
    static constexpr Range workBetween = {20, 40};

    explicit PlaydateClock(std::function<double()> random = [] { return randomDouble(0, 1); })
        : random_(std::move(random)) {}

    const Phase& phase() const { return phase_; }

    bool isPlaying() const { return phase_.kind == Phase::Kind::playing; }

    /// 每帧喂一次：现在要不要去陪客人玩
    /// - hasGuest: 屏幕上有客人猫（不算正要走的）
    /// - canPlay: 现在方便玩
    /// - userBusy: 你正在打字
    bool update(double now, bool hasGuest, bool canPlay, bool userBusy) {
        if (!hasGuest) {
            phase_ = Phase::idle();
            return false;
        }
        switch (phase_.kind) {
            case Phase::Kind::idle:
                // 客人刚进门：方便就马上去玩，不方便就等方便了再去
                if (canPlay) {
                    phase_ = Phase::playing(now, now + pick(firstPlay));
                } else {
                    phase_ = Phase::working(now);
                }
                break;
            case Phase::Kind::playing: {
                const double played = now - phase_.since;
                if (!canPlay || now >= phase_.until || (userBusy && played >= minPlay)) {
                    phase_ = Phase::working(now + pick(workBetween));
                }
                break;
            }
            case Phase::Kind::working:
                if (canPlay && now >= phase_.nextPlay) {
                    phase_ = Phase::playing(now, now + pick(laterPlay));
                }
                break;
        }
        return isPlaying();
    }

private:
    Phase phase_;
    std::function<double()> random_;

    double pick(Range range) const { return range.lowerBound + random_() * (range.upperBound - range.lowerBound); }
};

#if defined(COOLCAT_VISIT_HAS_ROAM)

// MARK: - Greeting

/// Swift 的元组 (pos: CGPoint, surfaceID: Int)：主人家的猫在哪个面上的哪儿
struct VisitHostCatPosition {
    Pt pos;
    int surfaceID = 0;
};

/// 主人家的猫：在哪（在座位上、或者不在客人这块屏幕上时 cat 是 nil），是不是正在陪客人玩（客人们也把它当玩伴）
struct VisitHostCat {
    std::optional<VisitHostCatPosition> cat;
    std::optional<RoamPlaymate> playmate;
    /// 你多久没打字了：泡泡展开一会儿后你一打字就算看到了
    double keyIdle = 1000;
};

struct VisitGreeting {
    /// 打招呼与协作站位的默认中心间距与最小不重叠间距（画布单位，乘 scale）
    static constexpr float slotSpacing = 125;
    static constexpr float minSlotGap = 115;

    /// 在指定表面上找一个不与 taken 重叠的安全位置；放不下返回 nil
    static std::optional<float> pickOnSurface(const RoamSurface& surface, float margin,
                                              const std::vector<float>& candidates, const std::vector<float>& taken,
                                              float minGap) {
        const float minX = surface.minX + margin;
        const float maxX = surface.maxX - margin;
        if (!(maxX >= minX)) return std::nullopt;
        for (float raw : candidates) {
            const float x = std::min(std::max(raw, minX), maxX);
            if (std::all_of(taken.begin(), taken.end(), [&](float t) { return std::fabs(x - t) >= minGap; })) {
                return x;
            }
        }
        return std::nullopt;
    }

    /// 进门先去哪儿打招呼：自家猫在座位上就去座位窗口旁边的地上；在外面就去它旁边，站在客人进来的那一侧。
    /// 若进门侧靠近屏幕或窗口边缘放不下，自动翻到另一侧或排到地面，避免多猫被 clamp 压在同一点。
    static RoamSignTarget spot(const RoamWorld& host, const std::optional<VisitHostCatPosition>& hostCat,
                               RoamEdge edge, int queue, const std::vector<RoamSignTarget>& existing = {}) {
        const float unit = host.scale;
        const float side = edge == RoamEdge::left ? -1.0f : 1.0f;
        const float spacing = slotSpacing * unit;
        const float minGap = minSlotGap * unit;
        const RoamSurface floor = host.floor;
        const auto xsOn = [&](int surfaceID) {
            std::vector<float> xs;
            for (const auto& t : existing) {
                if (t.surfaceID == surfaceID) xs.push_back(t.x);
            }
            return xs;
        };

        const std::optional<RoamSurface> hostSurface =
            hostCat ? host.surface(hostCat->surfaceID) : std::optional<RoamSurface>();
        if (!hostCat || !hostSurface) {
            const float blockLeft = std::min(host.homeRect.minX(), host.seat.x - 40 * unit);
            const float blockRight = std::max(host.homeRect.maxX(), host.seat.x + 40 * unit);
            const std::vector<float> taken = xsOn(floor.id);
            const float leftAnchor = blockLeft - 95 * unit;
            const float rightAnchor = blockRight + 95 * unit;
            const int startRank = existing.empty() ? std::max(0, queue) : 0;
            const int maxRank = std::max(queue, static_cast<int>(taken.size())) + 4;
            std::vector<float> candidates;
            // 优先进门那一侧往外排，放不下再翻到主猫另一侧往外排
            for (float dir : {side, -side}) {
                const float start = dir > 0 ? rightAnchor : leftAnchor;
                for (int rank = startRank; rank <= maxRank; ++rank) {
                    const float x = start + dir * static_cast<float>(rank) * spacing;
                    if (x >= floor.minX + 60 * unit && x <= floor.maxX - 60 * unit) candidates.push_back(x);
                }
            }
            if (auto x = pickOnSurface(floor, 60 * unit, candidates, taken, minGap)) {
                return RoamSignTarget{floor.id, *x};
            }
            // 极端窄屏兜底：挑离主猫和已有客猫最远的地面点
            const float fallback = side > 0 ? leftAnchor : rightAnchor;
            return RoamSignTarget{floor.id, std::min(std::max(fallback, floor.minX + 60 * unit), floor.maxX - 60 * unit)};
        }

        const RoamSurface& surface = *hostSurface;
        std::vector<float> surfaceTaken = {hostCat->pos.x};
        for (float x : xsOn(surface.id)) surfaceTaken.push_back(x);
        const int startRank = existing.empty() ? std::max(0, queue) + 1 : 1;
        const int maxRank = std::max(queue, static_cast<int>(surfaceTaken.size())) + 3;
        std::vector<float> surfaceCandidates;
        for (float dir : {side, -side}) {
            for (int rank = startRank; rank <= maxRank; ++rank) {
                const float x = hostCat->pos.x + dir * static_cast<float>(rank) * spacing;
                if (x >= surface.minX + 30 * unit && x <= surface.maxX - 30 * unit) surfaceCandidates.push_back(x);
            }
        }
        if (auto x = pickOnSurface(surface, 30 * unit, surfaceCandidates, surfaceTaken, minGap)) {
            return RoamSignTarget{surface.id, *x};
        }

        // 窗口顶放不下：确定性溢出到主猫正下方的地面两侧
        std::vector<float> floorTaken = xsOn(floor.id);
        if (surface.id == floor.id) floorTaken.push_back(hostCat->pos.x);
        std::vector<float> floorCandidates;
        if (surface.id != floor.id) floorCandidates.push_back(hostCat->pos.x);
        for (int rank = 1; rank <= maxRank + 2; ++rank) {
            for (float dir : {side, -side}) floorCandidates.push_back(hostCat->pos.x + dir * static_cast<float>(rank) * spacing);
        }
        if (auto x = pickOnSurface(floor, 60 * unit, floorCandidates, floorTaken, minGap)) {
            return RoamSignTarget{floor.id, *x};
        }
        return RoamSignTarget{floor.id,
                              std::min(std::max(hostCat->pos.x, floor.minX + 60 * unit), floor.maxX - 60 * unit)};
    }
};

/// 举牌提醒 / 陪番茄钟时的协作并排站位：按活跃客猫的确定性槽位分配，窄窗口放不下时确定性溢出到地面
struct VisitCoopSpot {
    static RoamSignTarget spot(const RoamSignTarget& target, const RoamWorld& world, int slot,
                               float spacing = VisitGreeting::slotSpacing,
                               const std::vector<RoamSignTarget>& blocked = {}) {
        const float unit = world.scale;
        const float stepGap = spacing * unit;
        const float minGap = std::min(stepGap - 10 * unit, VisitGreeting::minSlotGap * unit);
        const RoamSurface surface = world.surface(target.surfaceID).value_or(world.floor);
        const RoamSurface floor = world.floor;
        const bool isFloorTarget = surface.id == floor.id;

        std::vector<float> surfaceTaken = {target.x};
        std::vector<float> floorTaken;
        if (isFloorTarget) floorTaken.push_back(target.x);
        for (const auto& b : blocked) {
            if (b.surfaceID == surface.id) surfaceTaken.push_back(b.x);
        }
        for (const auto& b : blocked) {
            if (b.surfaceID == floor.id) floorTaken.push_back(b.x);
        }

        for (int s = 0; s <= std::max(0, slot); ++s) {
            const float preferredDir = s % 2 == 0 ? 1.0f : -1.0f;
            const int maxRing = s + 2;
            std::vector<float> surfaceCandidates;
            for (int ring = 1; ring <= maxRing; ++ring) {
                const float offset = static_cast<float>(ring) * stepGap;
                for (float dir : {preferredDir, -preferredDir}) {
                    const float x = target.x + dir * offset;
                    if (x >= surface.minX + 30 * unit && x <= surface.maxX - 30 * unit) surfaceCandidates.push_back(x);
                }
            }
            if (auto x = VisitGreeting::pickOnSurface(surface, 30 * unit, surfaceCandidates, surfaceTaken, minGap)) {
                surfaceTaken.push_back(*x);
                if (isFloorTarget) floorTaken.push_back(*x);
                if (s == slot) return RoamSignTarget{surface.id, *x};
                continue;
            }

            // 当前窗口顶放不下该槽位：确定性排到目标正下方的地面，不 clamp 回主猫位置
            std::vector<float> floorCandidates;
            if (!isFloorTarget) floorCandidates.push_back(target.x);
            for (int ring = 1; ring <= maxRing + 2; ++ring) {
                const float offset = static_cast<float>(ring) * stepGap;
                for (float dir : {preferredDir, -preferredDir}) floorCandidates.push_back(target.x + dir * offset);
            }
            const float x = VisitGreeting::pickOnSurface(floor, 30 * unit, floorCandidates, floorTaken, minGap)
                                .value_or(std::min(std::max(target.x + preferredDir * stepGap, floor.minX + 30 * unit),
                                                   floor.maxX - 30 * unit));
            floorTaken.push_back(x);
            if (s == slot) return RoamSignTarget{floor.id, x};
        }
        return target;
    }
};

#endif  // COOLCAT_VISIT_HAS_ROAM

// MARK: - Letters

/// 收到带话时的展示样式（发送方可选，接收方也可设置普通带话默认样式）
enum class VisitNoteStyle {
    /// 客人猫头顶自动翻盖拆开的信封气泡
    envelope,
    /// 铺满屏幕的暖色大信纸卡片
    fullScreen,
    /// 加急连弹：陆续弹出大片加急气泡占满屏幕一大截
    urgent,
};

inline const char* rawValue(VisitNoteStyle v) {
    switch (v) {
        case VisitNoteStyle::envelope: return "envelope";
        case VisitNoteStyle::fullScreen: return "fullScreen";
        case VisitNoteStyle::urgent: return "urgent";
    }
    return "envelope";
}

inline const std::vector<VisitNoteStyle>& VisitNoteStyleAllCases() {
    static const std::vector<VisitNoteStyle> all = {VisitNoteStyle::envelope, VisitNoteStyle::fullScreen,
                                                    VisitNoteStyle::urgent};
    return all;
}

inline std::optional<VisitNoteStyle> VisitNoteStyleFromRaw(const std::string& raw) {
    for (auto v : VisitNoteStyleAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

inline const char* title(VisitNoteStyle style) {
    switch (style) {
        case VisitNoteStyle::envelope: return "💌 信封气泡";
        case VisitNoteStyle::fullScreen: return "📜 全屏大信纸";
        case VisitNoteStyle::urgent: return "🚨 加急连弹";
    }
    return "";
}

inline const char* shortTitle(VisitNoteStyle style) {
    switch (style) {
        case VisitNoteStyle::envelope: return "信封气泡";
        case VisitNoteStyle::fullScreen: return "全屏信纸";
        case VisitNoteStyle::urgent: return "加急连弹";
    }
    return "";
}

/// 串门时带的一句话 / 主人家的回话，在猫头顶拆开信封气泡或全屏 / 加急展示
struct VisitLetter {
    /// 单条带话最长字符数（保证小气泡一眼能看完）
    static constexpr int maxLength = 40;
    /// 默认快速带话 / 回话短语
    static inline const std::vector<std::string> defaultPresets = {
        "来摸鱼啦～", "喝口水歇会儿 💧", "午饭吃啥？", "快起来活动一下！", "加油加油 ✨",
    };

    /// 去掉换行、制表符这些控制字符和首尾空白，太长的截断（自己写的、局域网里别人发来的都这么清理）
    static std::string clean(const std::string& raw) { return visitdetail::cleanOneLine(raw, maxLength); }

    /// 只发了一张图、没写字时替它写的那句（收到的人看到的带话）
    static constexpr const char* imageOnlyText = "🖼 给你带了一张图";

    /// 清理后非空才返回，空白返回 nil
    static std::optional<std::string> cleanNonEmpty(const std::string& raw) {
        std::string text = clean(raw);
        if (text.empty()) return std::nullopt;
        return text;
    }
};

// MARK: - Mailbox

/// 最近收到的带话与回话记录（防错过），只在内存里，CoolCat 退出就清空
struct VisitMailbox {
    struct Letter {
        std::string from;
        std::string text;
        Date date = 0;
        /// 附的图（已校验过的 JPEG / PNG 字节）
        std::optional<std::vector<uint8_t>> imageData;

        friend bool operator==(const Letter& a, const Letter& b) {
            return a.from == b.from && a.text == b.text && a.date == b.date && a.imageData == b.imageData;
        }
        friend bool operator!=(const Letter& a, const Letter& b) { return !(a == b); }
    };

    static constexpr size_t capacity = 10;
    size_t unread = 0;
    void markRead() { unread = 0; }

    /// 最近的在前面
    const std::vector<Letter>& letters() const { return letters_; }

    void receive(const std::string& sender, const std::string& text, Date date,
                 std::optional<std::vector<uint8_t>> imageData = std::nullopt) {
        letters_.insert(letters_.begin(), Letter{sender, VisitLetter::clean(text), date, std::move(imageData)});
        unread = std::min(capacity, unread + 1);
        if (letters_.size() > capacity) letters_.resize(capacity);
    }

private:
    std::vector<Letter> letters_;
};

}  // namespace coolcat
