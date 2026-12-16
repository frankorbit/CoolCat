#pragma once
// Sources/AgentControl.swift 逐段翻译：给 AI agent 用的 `CoolCat ctl` 命令行、实时状态文件（state.json）、
// 运行中的小猫收命令的消息格式、PetSpec 自描述 schema、单猫离屏预览图的排版。
// 平台的事走 AgentControlPlatform 口子（Windows 实现在 win/AgentControlWin.hpp）：
//   · 进程号、进程活没活着（kill(pid, 0) → OpenProcess）、小猫是不是在跑（NSRunningApplication → 找隐藏窗口）
//   · 给运行中的小猫发命令（DistributedNotification → WM_COPYDATA）
//   · 把预览图画成 PNG（CGContext + NSBitmapImageRep → GDI+ Bitmap + PNG 编码器）
// 状态文件和自定义猫都在 PetLibrary::dataDirectoryURL() 下（Windows：%APPDATA%\CoolCat），JSON 格式和 macOS 版逐字节一样。
#include <algorithm>
#include <cctype>
#include <cerrno>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <functional>
#include <optional>
#include <sstream>
#include <string>
#include <utility>
#include <vector>
#include "CatBond.hpp"
#include "CatPhysics.hpp"
#include "CatProfileMine.hpp"
#include "CatRenderer.hpp"
#include "CatRoam.hpp"
#include "Choreography.hpp"
#include "ClaudeTypes.hpp"
#include "FocusTimer.hpp"
#include "Json.hpp"
#include "KeyMap.hpp"
#include "PetSpec.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Platform

/// 平台口子。没装（Mac 上的测试）时：进程号 0、谁都不算活着、发命令什么也不做 —— CLI 一律走「小猫没运行」的离线路径
struct AgentControlPlatform {
    /// ProcessInfo.processInfo.processIdentifier
    std::function<int()> processID;
    /// kill(pid, 0) == 0 || errno == EPERM
    std::function<bool(int)> isProcessAlive;
    /// NSRunningApplication.runningApplications(withBundleIdentifier:) 里有别的进程（Windows：找得到小猫的隐藏窗口）
    std::function<bool()> isAppRunning;
    /// DistributedNotificationCenter.post(ctl-command, userInfo: ["json": …])
    std::function<void(const std::string& json)> post;
    /// CustomPetPreviewRenderer.render：画好存成 PNG；失败返回原因
    std::function<std::optional<std::string>(const PetSpec&, const std::string& path, CatAccessory, KeyboardTheme)>
        renderPreview;

    static AgentControlPlatform& shared() {
        static AgentControlPlatform platform;
        return platform;
    }
};

// MARK: - Paths & Preferences

struct AgentControlPaths {
    static constexpr const char* appBundleID = "ai.today.coolcat";

    static std::filesystem::path stateFileURL() { return PetLibrary::dataDirectoryURL() / "state.json"; }

    /// macOS 上 CLI 进程读 App 的 UserDefaults 域；Windows 上大家都读同一个注册表键，就是 Defaults::standard()
    static DefaultsStore& preferences() { return Defaults::standard(); }
};

namespace agentcontrol_detail {

inline std::string lowercased(std::string s) {
    for (char& c : s) {
        if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
    }
    return s;
}

/// raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
inline std::string normalizedInput(const std::string& raw) {
    return lowercased(charset::trimmingWhitespacesAndNewlines(raw));
}

inline std::string joined(const std::vector<std::string>& items, const std::string& separator) {
    std::string out;
    for (size_t i = 0; i < items.size(); ++i) {
        if (i > 0) out += separator;
        out += items[i];
    }
    return out;
}

inline std::optional<std::string> readFile(const std::filesystem::path& url) {
    std::ifstream in(url, std::ios::binary);
    if (!in) return std::nullopt;
    std::ostringstream buffer;
    buffer << in.rdbuf();
    if (in.bad()) return std::nullopt;
    return buffer.str();
}

/// Data.write(to:options:.atomic)
inline bool writeFileAtomically(const std::filesystem::path& url, const std::string& data) {
    std::error_code ec;
    std::filesystem::path temp = url;
    temp += ".tmp";
    {
        std::ofstream out(temp, std::ios::binary | std::ios::trunc);
        if (!out) return false;
        out.write(data.data(), static_cast<std::streamsize>(data.size()));
        if (!out) return false;
    }
    std::filesystem::rename(temp, url, ec);
    if (ec) {
        std::filesystem::remove(temp, ec);
        return false;
    }
    return true;
}

/// Double(String)：整串都得是数字（不许前后空白）
inline std::optional<double> parseDouble(const std::string& text) {
    if (text.empty() || std::isspace(static_cast<unsigned char>(text[0]))) return std::nullopt;
    const std::optional<double> value = jsondetail::parseClassicDouble(text);
    if (value) return value;
    // parseClassicDouble 不认无穷大；Swift 认 "inf"，但调用方反正要 isFinite，当它不是数字也一样
    return std::nullopt;
}

/// getenv（MSVC 上 std::getenv 会报 C4996，换 _dupenv_s）
inline std::string environment(const char* name) {
#if defined(_MSC_VER)
    char* value = nullptr;
    size_t length = 0;
    if (_dupenv_s(&value, &length, name) != 0 || value == nullptr) return "";
    std::string out(value);
    std::free(value);
    return out;
#else
    const char* value = std::getenv(name);
    return value ? std::string(value) : std::string();
#endif
}

inline JsonWriteOptions prettySorted() {
    JsonWriteOptions options;
    options.prettyPrinted = true;
    options.sortedKeys = true;
    return options;
}

/// 解码时的小工具：键不在 / 是 null → nullopt；类型不对 → ok = false（JSONDecoder 抛错）
inline std::optional<std::string> optString(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    if (!v->isString()) {
        ok = false;
        return std::nullopt;
    }
    return *v->asString();
}
inline std::optional<int64_t> optInt(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    const std::optional<int64_t> value = v->asInt64();
    if (!value) ok = false;
    return value;
}
inline std::optional<double> optDouble(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    if (!v->isNumber()) {
        ok = false;
        return std::nullopt;
    }
    return v->asDouble();
}
inline std::optional<bool> optBool(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    if (!v->isBool()) {
        ok = false;
        return std::nullopt;
    }
    return v->asBool();
}
inline std::string reqString(const Json& obj, const char* key, bool& ok) {
    const std::optional<std::string> v = optString(obj, key, ok);
    if (!v) ok = false;
    return v.value_or("");
}
inline int64_t reqInt(const Json& obj, const char* key, bool& ok) {
    const std::optional<int64_t> v = optInt(obj, key, ok);
    if (!v) ok = false;
    return v.value_or(0);
}
inline double reqDouble(const Json& obj, const char* key, bool& ok) {
    const std::optional<double> v = optDouble(obj, key, ok);
    if (!v) ok = false;
    return v.value_or(0);
}
inline bool reqBool(const Json& obj, const char* key, bool& ok) {
    const std::optional<bool> v = optBool(obj, key, ok);
    if (!v) ok = false;
    return v.value_or(false);
}

inline Json stringArray(const std::vector<std::string>& items) {
    Json out = Json::array();
    for (const std::string& s : items) out.append(s);
    return out;
}

}  // namespace agentcontrol_detail

// MARK: - API Slugs & Parsers

inline const char* apiName(CatCoatTheme theme) {
    switch (theme) {
        case CatCoatTheme::classicBlack: return "classicBlack";
        case CatCoatTheme::siamese: return "siamese";
        case CatCoatTheme::shorthair: return "shorthair";
        case CatCoatTheme::orangeWhite: return "orangeWhite";
    }
    return "classicBlack";
}

/// CatCoatTheme.parse(_:)：apiName、rawValue、品种名都认，不分大小写
inline std::optional<CatCoatTheme> CatCoatThemeParse(const std::string& raw) {
    using agentcontrol_detail::lowercased;
    const std::string lower = agentcontrol_detail::normalizedInput(raw);
    for (CatCoatTheme theme : CatCoatThemeAllCases()) {
        if (lowercased(apiName(theme)) == lower || lowercased(rawValue(theme)) == lower ||
            lowercased(breedName(theme)) == lower) {
            return theme;
        }
    }
    return std::nullopt;
}

inline const char* apiName(EyeColorTheme theme) {
    switch (theme) {
        case EyeColorTheme::neonChartreuse: return "neonChartreuse";
        case EyeColorTheme::siameseBlue: return "siameseBlue";
        case EyeColorTheme::warmAmber: return "warmAmber";
        case EyeColorTheme::iceCyan: return "iceCyan";
        case EyeColorTheme::softAmber: return "softAmber";
        case EyeColorTheme::referenceHazel: return "referenceHazel";
    }
    return "neonChartreuse";
}

inline std::optional<EyeColorTheme> EyeColorThemeParse(const std::string& raw) {
    using agentcontrol_detail::lowercased;
    const std::string lower = agentcontrol_detail::normalizedInput(raw);
    for (EyeColorTheme theme : EyeColorThemeAllCases()) {
        if (lowercased(apiName(theme)) == lower || lowercased(rawValue(theme)) == lower) return theme;
    }
    return std::nullopt;
}

inline const char* apiName(KeyboardTheme theme) {
    switch (theme) {
        case KeyboardTheme::classicMilk: return "classicMilk";
        case KeyboardTheme::midnightHacker: return "midnightHacker";
        case KeyboardTheme::retroCream: return "retroCream";
    }
    return "classicMilk";
}

inline std::optional<KeyboardTheme> KeyboardThemeParse(const std::string& raw) {
    using agentcontrol_detail::lowercased;
    const std::string lower = agentcontrol_detail::normalizedInput(raw);
    for (KeyboardTheme theme : KeyboardThemeAllCases()) {
        if (lowercased(apiName(theme)) == lower || lowercased(rawValue(theme)) == lower) return theme;
    }
    return std::nullopt;
}

inline std::optional<CatAccessory> CatAccessoryParse(const std::string& raw) {
    const std::string lower = agentcontrol_detail::normalizedInput(raw);
    for (CatAccessory accessory : CatAccessoryAllCases()) {
        if (agentcontrol_detail::lowercased(rawValue(accessory)) == lower) return accessory;
    }
    return std::nullopt;
}

inline const char* apiName(RoamPose pose) {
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
    return "stand";
}

inline const char* apiName(DanceMove move) {
    switch (move) {
        case DanceMove::headBob: return "headBob";
        case DanceMove::sway: return "sway";
        case DanceMove::raiseTheRoof: return "raiseTheRoof";
        case DanceMove::bounce: return "bounce";
        case DanceMove::conductor: return "conductor";
        case DanceMove::shimmy: return "shimmy";
        case DanceMove::headbang: return "headbang";
        case DanceMove::gentleSway: return "gentleSway";
        case DanceMove::dreamyCircle: return "dreamyCircle";
        case DanceMove::slowNod: return "slowNod";
        case DanceMove::concertWave: return "concertWave";
        case DanceMove::rocking: return "rocking";
    }
    return "headBob";
}

inline const char* apiName(IdleAction action) {
    switch (action) {
        case IdleAction::yawn: return "yawn";
        case IdleAction::stretch: return "stretch";
        case IdleAction::lookAround: return "lookAround";
        case IdleAction::knead: return "knead";
        case IdleAction::lickPaw: return "lickPaw";
        case IdleAction::lookAtTail: return "lookAtTail";
        case IdleAction::slowBlink: return "slowBlink";
        case IdleAction::patMouse: return "patMouse";
    }
    return "yawn";
}

/// CatCoatTheme.signatureEye：每只经典猫的招牌瞳色（换毛色时自动配上）。
/// Swift 里在 SettingsWindow.swift 的 extension；第六期移植设置窗口时就用这一个
inline EyeColorTheme signatureEye(CatCoatTheme theme) {
    switch (theme) {
        case CatCoatTheme::classicBlack: return EyeColorTheme::neonChartreuse;
        case CatCoatTheme::siamese: return EyeColorTheme::siameseBlue;
        case CatCoatTheme::shorthair:
        case CatCoatTheme::orangeWhite: return EyeColorTheme::softAmber;
    }
    return EyeColorTheme::neonChartreuse;
}

/// PetLibrary.findRepoBuiltInDirectory(startingAt:)：从当前目录往上找 CoolCat 仓库的 Resources/pets
inline std::optional<std::filesystem::path> findRepoBuiltInDirectory(
    std::filesystem::path current = std::filesystem::current_path()) {
    std::error_code ec;
    current = current.lexically_normal();
    while (true) {
        const std::filesystem::path petsDir = current / "Resources" / "pets";
        const std::filesystem::path marker = current / "Sources" / "PetSpec.swift";
        if (std::filesystem::is_directory(petsDir, ec) && std::filesystem::exists(marker, ec)) return petsDir;
        const std::filesystem::path parent = current.parent_path();
        if (parent == current || parent.empty()) return std::nullopt;
        current = parent;
    }
}

// MARK: - State Snapshot & Publisher

struct CatStateSnapshot {
    struct Appearance {
        std::string catName;
        std::string displayName;
        std::string mode;
        std::string coatTheme;
        std::string coatThemeTitle;
        std::optional<std::string> petId;
        std::optional<std::string> petName;
        bool petIsCustom = false;
        std::string eyeTheme;
        std::string eyeThemeTitle;
        std::string accessory;
        std::string keyboardTheme;
        std::string keyboardThemeTitle;
        double scale = 1;

        Json encode() const {
            Json o = Json::object();
            o.set("catName", catName);
            o.set("displayName", displayName);
            o.set("mode", mode);
            o.set("coatTheme", coatTheme);
            o.set("coatThemeTitle", coatThemeTitle);
            if (petId) o.set("petId", *petId);
            if (petName) o.set("petName", *petName);
            o.set("petIsCustom", petIsCustom);
            o.set("eyeTheme", eyeTheme);
            o.set("eyeThemeTitle", eyeThemeTitle);
            o.set("accessory", accessory);
            o.set("keyboardTheme", keyboardTheme);
            o.set("keyboardThemeTitle", keyboardThemeTitle);
            o.set("scale", scale);
            return o;
        }

        static std::optional<Appearance> decode(const Json& json) {
            using namespace agentcontrol_detail;
            if (!json.isObject()) return std::nullopt;
            bool ok = true;
            Appearance a;
            a.catName = reqString(json, "catName", ok);
            a.displayName = reqString(json, "displayName", ok);
            a.mode = reqString(json, "mode", ok);
            a.coatTheme = reqString(json, "coatTheme", ok);
            a.coatThemeTitle = reqString(json, "coatThemeTitle", ok);
            a.petId = optString(json, "petId", ok);
            a.petName = optString(json, "petName", ok);
            a.petIsCustom = reqBool(json, "petIsCustom", ok);
            a.eyeTheme = reqString(json, "eyeTheme", ok);
            a.eyeThemeTitle = reqString(json, "eyeThemeTitle", ok);
            a.accessory = reqString(json, "accessory", ok);
            a.keyboardTheme = reqString(json, "keyboardTheme", ok);
            a.keyboardThemeTitle = reqString(json, "keyboardThemeTitle", ok);
            a.scale = reqDouble(json, "scale", ok);
            if (!ok) return std::nullopt;
            return a;
        }

        friend bool operator==(const Appearance& a, const Appearance& b) { return a.encode() == b.encode(); }
        friend bool operator!=(const Appearance& a, const Appearance& b) { return !(a == b); }
    };

    struct FocusState {
        std::string phase;
        int remainingSeconds = 0;
        int completedToday = 0;
    };

    struct CodingAgentActivity {
        std::string agent;
        std::string project;
        std::string status;
        std::string detail;
        std::optional<int> elapsedSeconds;
    };

    struct Activity {
        bool visible = false;
        std::string mode;
        std::optional<std::string> roamPose;
        bool holdingSign = false;
        bool dancing = false;
        std::optional<std::string> danceMove;
        std::optional<std::string> idleAction;
        bool listening = false;
        bool inMeeting = false;
        bool micActive = false;
        bool cameraActive = false;
        bool sleepy = false;
        FocusState focus;
        std::vector<CodingAgentActivity> codingAgents;
        int visitorsCount = 0;

        Json encode() const {
            Json o = Json::object();
            o.set("visible", visible);
            o.set("mode", mode);
            if (roamPose) o.set("roamPose", *roamPose);
            o.set("holdingSign", holdingSign);
            o.set("dancing", dancing);
            if (danceMove) o.set("danceMove", *danceMove);
            if (idleAction) o.set("idleAction", *idleAction);
            o.set("listening", listening);
            o.set("inMeeting", inMeeting);
            o.set("micActive", micActive);
            o.set("cameraActive", cameraActive);
            o.set("sleepy", sleepy);
            Json f = Json::object();
            f.set("phase", focus.phase);
            f.set("remainingSeconds", focus.remainingSeconds);
            f.set("completedToday", focus.completedToday);
            o.set("focus", f);
            Json agents = Json::array();
            for (const CodingAgentActivity& a : codingAgents) {
                Json item = Json::object();
                item.set("agent", a.agent);
                item.set("project", a.project);
                item.set("status", a.status);
                item.set("detail", a.detail);
                if (a.elapsedSeconds) item.set("elapsedSeconds", *a.elapsedSeconds);
                agents.append(item);
            }
            o.set("codingAgents", agents);
            o.set("visitorsCount", visitorsCount);
            return o;
        }

        static std::optional<Activity> decode(const Json& json) {
            using namespace agentcontrol_detail;
            if (!json.isObject()) return std::nullopt;
            bool ok = true;
            Activity a;
            a.visible = reqBool(json, "visible", ok);
            a.mode = reqString(json, "mode", ok);
            a.roamPose = optString(json, "roamPose", ok);
            a.holdingSign = reqBool(json, "holdingSign", ok);
            a.dancing = reqBool(json, "dancing", ok);
            a.danceMove = optString(json, "danceMove", ok);
            a.idleAction = optString(json, "idleAction", ok);
            a.listening = reqBool(json, "listening", ok);
            a.inMeeting = reqBool(json, "inMeeting", ok);
            a.micActive = reqBool(json, "micActive", ok);
            a.cameraActive = reqBool(json, "cameraActive", ok);
            a.sleepy = reqBool(json, "sleepy", ok);
            const Json* focus = json.find("focus");
            if (!focus || !focus->isObject()) return std::nullopt;
            a.focus.phase = reqString(*focus, "phase", ok);
            a.focus.remainingSeconds = static_cast<int>(reqInt(*focus, "remainingSeconds", ok));
            a.focus.completedToday = static_cast<int>(reqInt(*focus, "completedToday", ok));
            const Json* agents = json.find("codingAgents");
            if (!agents || !agents->isArray()) return std::nullopt;
            for (const Json& item : *agents->asArray()) {
                if (!item.isObject()) return std::nullopt;
                CodingAgentActivity activity;
                activity.agent = reqString(item, "agent", ok);
                activity.project = reqString(item, "project", ok);
                activity.status = reqString(item, "status", ok);
                activity.detail = reqString(item, "detail", ok);
                if (const std::optional<int64_t> e = optInt(item, "elapsedSeconds", ok)) {
                    activity.elapsedSeconds = static_cast<int>(*e);
                }
                a.codingAgents.push_back(activity);
            }
            a.visitorsCount = static_cast<int>(reqInt(json, "visitorsCount", ok));
            if (!ok) return std::nullopt;
            return a;
        }
    };

    struct BondState {
        int level = 0;
        std::string title;
        int points = 0;
        std::optional<int> nextLevelPoints;
        int petsTotal = 0;
        int fedToday = 0;
        int feedDailyLimit = 0;

        Json encode() const {
            Json o = Json::object();
            o.set("level", level);
            o.set("title", title);
            o.set("points", points);
            if (nextLevelPoints) o.set("nextLevelPoints", *nextLevelPoints);
            o.set("petsTotal", petsTotal);
            o.set("fedToday", fedToday);
            o.set("feedDailyLimit", feedDailyLimit);
            return o;
        }

        static std::optional<BondState> decode(const Json& json) {
            using namespace agentcontrol_detail;
            if (!json.isObject()) return std::nullopt;
            bool ok = true;
            BondState b;
            b.level = static_cast<int>(reqInt(json, "level", ok));
            b.title = reqString(json, "title", ok);
            b.points = static_cast<int>(reqInt(json, "points", ok));
            if (const std::optional<int64_t> n = optInt(json, "nextLevelPoints", ok)) b.nextLevelPoints = static_cast<int>(*n);
            b.petsTotal = static_cast<int>(reqInt(json, "petsTotal", ok));
            b.fedToday = static_cast<int>(reqInt(json, "fedToday", ok));
            b.feedDailyLimit = static_cast<int>(reqInt(json, "feedDailyLimit", ok));
            if (!ok) return std::nullopt;
            return b;
        }
    };

    int schemaVersion = 1;
    bool running = false;
    std::optional<int32_t> pid;
    std::string updatedAt;
    Appearance appearance;
    std::optional<Activity> activity;
    std::optional<BondState> bond;

    /// Codable 的编码（键顺序无所谓：写出时一律 sortedKeys）
    Json encode() const {
        Json o = Json::object();
        o.set("schemaVersion", schemaVersion);
        o.set("running", running);
        if (pid) o.set("pid", *pid);
        o.set("updatedAt", updatedAt);
        o.set("appearance", appearance.encode());
        if (activity) o.set("activity", activity->encode());
        if (bond) o.set("bond", bond->encode());
        return o;
    }

    static std::optional<CatStateSnapshot> decode(const Json& json) {
        using namespace agentcontrol_detail;
        if (!json.isObject()) return std::nullopt;
        bool ok = true;
        CatStateSnapshot s;
        s.schemaVersion = static_cast<int>(reqInt(json, "schemaVersion", ok));
        s.running = reqBool(json, "running", ok);
        if (const std::optional<int64_t> p = optInt(json, "pid", ok)) {
            if (*p < INT32_MIN || *p > INT32_MAX) return std::nullopt;
            s.pid = static_cast<int32_t>(*p);
        }
        s.updatedAt = reqString(json, "updatedAt", ok);
        const Json* appearance = json.find("appearance");
        if (!appearance) return std::nullopt;
        std::optional<Appearance> a = Appearance::decode(*appearance);
        if (!a) return std::nullopt;
        s.appearance = *a;
        if (const Json* activity = json.find("activity"); activity && !activity->isNull()) {
            s.activity = Activity::decode(*activity);
            if (!s.activity) return std::nullopt;
        }
        if (const Json* bond = json.find("bond"); bond && !bond->isNull()) {
            s.bond = BondState::decode(*bond);
            if (!s.bond) return std::nullopt;
        }
        if (!ok) return std::nullopt;
        return s;
    }

    static std::optional<CatStateSnapshot> decode(const std::string& text) {
        const std::optional<Json> json = Json::parse(text);
        if (!json) return std::nullopt;
        return decode(*json);
    }

    /// ISO8601DateFormatter（.withInternetDateTime）：UTC，"2026-12-02T08:30:00Z"
    static std::string isoString(Date date) {
        const std::time_t t = static_cast<std::time_t>(std::floor(date));
        std::tm parts{};
#if defined(_WIN32)
        gmtime_s(&parts, &t);
#else
        gmtime_r(&t, &parts);
#endif
        char buffer[32];
        std::snprintf(buffer, sizeof buffer, "%04d-%02d-%02dT%02d:%02d:%02dZ", parts.tm_year + 1900, parts.tm_mon + 1,
                      parts.tm_mday, parts.tm_hour, parts.tm_min, parts.tm_sec);
        return buffer;
    }

    static std::string isoNow() { return isoString(now()); }

    static Appearance buildAppearance(const std::string& catName, CatCoatTheme coat, EyeColorTheme eye,
                                      KeyboardTheme keyboard, CatAccessory accessory, double scale,
                                      const std::optional<PetSpec>& pet, bool isBuiltInPet) {
        const std::string trimmed = CatProfile::cleanName(catName);
        const std::string breed = pet ? pet->name : breedName(coat);
        Appearance a;
        a.catName = trimmed;
        a.displayName = trimmed.empty() ? breed : trimmed;
        a.mode = pet ? "pet" : "classic";
        a.coatTheme = apiName(coat);
        a.coatThemeTitle = breedName(coat);
        if (pet) {
            a.petId = pet->id;
            a.petName = pet->name;
        }
        a.petIsCustom = pet.has_value() && !isBuiltInPet;
        a.eyeTheme = apiName(eye);
        a.eyeThemeTitle = pet ? pet->name + " (" + pet->eye + ")" : std::string(rawValue(eye));
        a.accessory = rawValue(accessory);
        a.keyboardTheme = apiName(keyboard);
        a.keyboardThemeTitle = rawValue(keyboard);
        a.scale = std::round(scale * 100) / 100;
        return a;
    }

    static CatStateSnapshot offlineSnapshot(DefaultsStore& defaults = AgentControlPaths::preferences(),
                                            PetLibrary& library = PetLibrary::shared()) {
        library.reloadCustomPets();
        const CatCoatTheme coat =
            CatCoatThemeFromRaw(defaults.string("CoolCat.CoatTheme").value_or("")).value_or(CatCoatTheme::classicBlack);
        const EyeColorTheme eye = EyeColorThemeSaved(defaults.string("CoolCat.EyeTheme").value_or(""));
        const KeyboardTheme keyboard = KeyboardThemeFromRaw(defaults.string("CoolCat.KeyboardTheme").value_or(""))
                                           .value_or(KeyboardTheme::classicMilk);
        const CatAccessory accessory =
            CatAccessoryFromRaw(defaults.string("CoolCat.Accessory").value_or("")).value_or(CatAccessory::none);
        const double savedScale = defaults.number("CoolCat.Scale").value_or(0);
        const double scale = savedScale > 0.3 ? savedScale : 1.0;
        const std::string catName = defaults.string("CoolCat.CatName").value_or("");
        const std::optional<std::string> petID = defaults.string("CoolCat.CustomPetID");
        const std::optional<PetSpec> pet = petID ? library.pet(*petID) : std::nullopt;
        CatStateSnapshot snapshot;
        snapshot.running = false;
        snapshot.updatedAt = isoNow();
        snapshot.appearance = buildAppearance(catName, pet ? baseCoat(pet->style) : coat, eye, keyboard, accessory,
                                              scale, pet, pet ? library.isBuiltIn(pet->id) : false);
        return snapshot;
    }
};

// MARK: - Live Control Bridge

struct AgentControlMessage {
    bool reloadPets = false;
    std::optional<std::string> invalidatedPetID;
    std::optional<std::string> selectClassicCoat;
    std::optional<std::string> selectPetID;
    std::optional<std::string> catName;
    std::optional<std::string> accessory;
    std::optional<std::string> eyeTheme;
    std::optional<std::string> keyboardTheme;
    std::optional<double> scale;

    Json encode() const {
        Json o = Json::object();
        o.set("reloadPets", reloadPets);
        if (invalidatedPetID) o.set("invalidatedPetID", *invalidatedPetID);
        if (selectClassicCoat) o.set("selectClassicCoat", *selectClassicCoat);
        if (selectPetID) o.set("selectPetID", *selectPetID);
        if (catName) o.set("catName", *catName);
        if (accessory) o.set("accessory", *accessory);
        if (eyeTheme) o.set("eyeTheme", *eyeTheme);
        if (keyboardTheme) o.set("keyboardTheme", *keyboardTheme);
        if (scale) o.set("scale", *scale);
        return o;
    }

    /// 合成的 Decodable：reloadPets 虽有默认值也是必填键
    static std::optional<AgentControlMessage> decode(const Json& json) {
        using namespace agentcontrol_detail;
        if (!json.isObject()) return std::nullopt;
        bool ok = true;
        AgentControlMessage m;
        m.reloadPets = reqBool(json, "reloadPets", ok);
        m.invalidatedPetID = optString(json, "invalidatedPetID", ok);
        m.selectClassicCoat = optString(json, "selectClassicCoat", ok);
        m.selectPetID = optString(json, "selectPetID", ok);
        m.catName = optString(json, "catName", ok);
        m.accessory = optString(json, "accessory", ok);
        m.eyeTheme = optString(json, "eyeTheme", ok);
        m.keyboardTheme = optString(json, "keyboardTheme", ok);
        m.scale = optDouble(json, "scale", ok);
        if (!ok) return std::nullopt;
        return m;
    }

    static std::optional<AgentControlMessage> decode(const std::string& text) {
        const std::optional<Json> json = Json::parse(text);
        if (!json) return std::nullopt;
        return decode(*json);
    }
};

struct AgentControlBridge {
    static constexpr const char* notificationName = "ai.today.coolcat.ctl-command";

    static bool isProcessAlive(int32_t pid) {
        if (pid <= 0) return false;
        const AgentControlPlatform& p = AgentControlPlatform::shared();
        return p.isProcessAlive ? p.isProcessAlive(pid) : false;
    }

    static int32_t myPID() {
        const AgentControlPlatform& p = AgentControlPlatform::shared();
        return p.processID ? static_cast<int32_t>(p.processID()) : 0;
    }

    static std::optional<CatStateSnapshot> readStateFile() {
        const std::optional<std::string> data = agentcontrol_detail::readFile(AgentControlPaths::stateFileURL());
        if (!data) return std::nullopt;
        return CatStateSnapshot::decode(*data);
    }

    static bool isAppRunning() {
        const auto env = agentcontrol_detail::environment;
        const bool hasOverride = !env("COOLCAT_DATA_DIR").empty() || !env("COOLCAT_DEFAULTS_SUITE").empty();
        const AgentControlPlatform& p = AgentControlPlatform::shared();
        if (!hasOverride && p.isAppRunning && p.isAppRunning()) return true;
        if (const std::optional<CatStateSnapshot> snap = readStateFile();
            snap && snap->running && snap->pid && *snap->pid != myPID() && isProcessAlive(*snap->pid)) {
            return true;
        }
        return false;
    }

    static void post(const AgentControlMessage& message) {
        const std::optional<std::string> json = message.encode().dump();
        const AgentControlPlatform& p = AgentControlPlatform::shared();
        if (json && p.post) p.post(*json);
    }

    static CatStateSnapshot readStatusSnapshot() {
        if (const std::optional<CatStateSnapshot> snap = readStateFile();
            snap && snap->running && snap->pid && isProcessAlive(*snap->pid)) {
            return *snap;
        }
        return CatStateSnapshot::offlineSnapshot();
    }

    static void applyOffline(const AgentControlMessage& message,
                             DefaultsStore& defaults = AgentControlPaths::preferences()) {
        std::optional<PetSpec> pet = message.selectPetID ? PetLibrary::shared().pet(*message.selectPetID) : std::nullopt;
        if (pet) {
            defaults.setString("CoolCat.CustomPetID", pet->id);
            defaults.setString("CoolCat.CoatTheme", baseCoatRawValue(pet->style));
        } else if (message.selectClassicCoat) {
            if (const std::optional<CatCoatTheme> coat = CatCoatThemeParse(*message.selectClassicCoat)) {
                defaults.remove("CoolCat.CustomPetID");
                defaults.setString("CoolCat.CoatTheme", rawValue(*coat));
                if (!message.eyeTheme) defaults.setString("CoolCat.EyeTheme", rawValue(signatureEye(*coat)));
            }
        }
        if (message.catName) defaults.setString("CoolCat.CatName", CatProfile::cleanName(*message.catName));
        if (message.accessory) {
            if (const std::optional<CatAccessory> acc = CatAccessoryParse(*message.accessory)) {
                defaults.setString("CoolCat.Accessory", rawValue(*acc));
            }
        }
        if (message.eyeTheme) {
            if (const std::optional<EyeColorTheme> eye = EyeColorThemeParse(*message.eyeTheme)) {
                defaults.setString("CoolCat.EyeTheme", rawValue(*eye));
            }
        }
        if (message.keyboardTheme) {
            if (const std::optional<KeyboardTheme> kb = KeyboardThemeParse(*message.keyboardTheme)) {
                defaults.setString("CoolCat.KeyboardTheme", rawValue(*kb));
            }
        }
        if (message.scale) defaults.setNumber("CoolCat.Scale", std::max(0.5, std::min(2.0, *message.scale)));
    }
};

/// 运行中的小猫收到 ctl 命令后怎么改（Swift 里是 AppDelegate.handleAgentControlCommand，和平台无关的部分挪到这里）。
/// App 那边的事走口子：换经典猫（selectCoat 会顺带配招牌瞳色）、改体型、串门名片要刷新、重画、立刻写一次状态文件
struct AgentControlLive {
    struct Hooks {
        std::function<void(CatCoatTheme)> selectCoat;
        std::function<void(float)> applyScale;
        /// CoatThumbnails.invalidate(petID:) / invalidateCustom()（nil = 全部自定义猫）
        std::function<void(const std::optional<std::string>&)> invalidateThumbnails;
        std::function<void()> visitSettingsChanged;
        std::function<void()> redraw;
        std::function<void()> publishState;
    };

    static void apply(const AgentControlMessage& msg, const Hooks& hooks) {
        CatSettings& settings = CatSettings::shared();
        PetLibrary& library = PetLibrary::shared();
        bool visitNeedsRefresh = false;

        if (msg.reloadPets) {
            library.reloadCustomPets();
            if (hooks.invalidateThumbnails) hooks.invalidateThumbnails(msg.invalidatedPetID);
            if (const std::optional<std::string> activeID = settings.customPetID) {
                if (const std::optional<PetSpec> activePet = library.pet(*activeID)) {
                    if (settings.coatTheme != baseCoat(activePet->style)) settings.setCoatTheme(baseCoat(activePet->style));
                    if (!msg.invalidatedPetID || *msg.invalidatedPetID == *activeID) visitNeedsRefresh = true;
                } else {
                    library.select(nullptr);
                    visitNeedsRefresh = true;
                }
            }
        }

        const std::optional<PetSpec> pet = msg.selectPetID ? library.pet(*msg.selectPetID) : std::nullopt;
        if (pet) {
            library.select(*pet);
            visitNeedsRefresh = true;
        } else if (msg.selectClassicCoat) {
            if (const std::optional<CatCoatTheme> coat = CatCoatThemeParse(*msg.selectClassicCoat)) {
                if (hooks.selectCoat) hooks.selectCoat(*coat);
                visitNeedsRefresh = true;
            }
        }
        if (msg.catName) {
            settings.setCatName(CatProfile::cleanName(*msg.catName));
            visitNeedsRefresh = true;
        }
        if (msg.accessory) {
            if (const std::optional<CatAccessory> acc = CatAccessoryParse(*msg.accessory)) {
                settings.setAccessory(*acc);
                visitNeedsRefresh = true;
            }
        }
        if (msg.eyeTheme) {
            if (const std::optional<EyeColorTheme> eye = EyeColorThemeParse(*msg.eyeTheme)) {
                settings.setEyeTheme(*eye);
                visitNeedsRefresh = true;
            }
        }
        if (msg.keyboardTheme) {
            if (const std::optional<KeyboardTheme> kb = KeyboardThemeParse(*msg.keyboardTheme)) settings.setKeyboardTheme(*kb);
        }
        if (msg.scale && hooks.applyScale) hooks.applyScale(static_cast<float>(std::max(0.5, std::min(2.0, *msg.scale))));

        if (visitNeedsRefresh && hooks.visitSettingsChanged) hooks.visitSettingsChanged();
        if (hooks.redraw) hooks.redraw();
        if (hooks.publishState) hooks.publishState();
    }

    /// buildStateSnapshot 里的 codingAgents：气泡里的逐行明细 → 状态文件里的条目
    static std::vector<CatStateSnapshot::CodingAgentActivity> codingAgentActivities(
        const std::vector<ClaudeSessionLine>& lines) {
        std::vector<CatStateSnapshot::CodingAgentActivity> out;
        for (const ClaudeSessionLine& line : lines) {
            CatStateSnapshot::CodingAgentActivity activity;
            activity.agent = rawValue(line.agent);
            activity.project = line.project;
            switch (line.kind) {
                case ClaudeSessionLine::Kind::working: activity.status = "working"; break;
                case ClaudeSessionLine::Kind::waiting: activity.status = "waiting"; break;
                case ClaudeSessionLine::Kind::done: activity.status = "done"; break;
            }
            activity.detail = line.detail;
            if (line.elapsed) activity.elapsedSeconds = static_cast<int>(std::floor(*line.elapsed));
            out.push_back(activity);
        }
        return out;
    }
};

/// 状态文件的写手：离散状态一变就写，倒计时 / 计时这种每秒都变的最多 2 秒写一次
class CatStatePublisher {
public:
    void publish(const CatStateSnapshot& snapshot, double now, bool force = false) {
        const StateKey stateKey(snapshot);
        const TimerKey timerKey(snapshot);
        const bool discreteChanged = !lastStateKey_ || stateKey != *lastStateKey_;
        const bool timerChanged = !lastTimerKey_ || timerKey != *lastTimerKey_;
        if (!(force || discreteChanged || (timerChanged && now - lastWriteTime_ >= timerThrottle))) return;
        write(snapshot);
        lastStateKey_ = stateKey;
        lastTimerKey_ = timerKey;
        lastWriteTime_ = now;
    }

    void markStopped(const CatStateSnapshot::Appearance& appearance) {
        const int32_t myPID = AgentControlBridge::myPID();
        if (const std::optional<CatStateSnapshot> existing = AgentControlBridge::readStateFile();
            existing && existing->running && existing->pid && *existing->pid != myPID &&
            AgentControlBridge::isProcessAlive(*existing->pid)) {
            return;
        }
        CatStateSnapshot snapshot;
        snapshot.running = false;
        snapshot.updatedAt = CatStateSnapshot::isoNow();
        snapshot.appearance = appearance;
        write(snapshot);
        lastStateKey_ = StateKey(snapshot);
        lastTimerKey_ = TimerKey(snapshot);
        lastWriteTime_ = mediaTime();
    }

    /// JSONEncoder（.prettyPrinted, .sortedKeys）+ 结尾换行；测试也用它比字节
    static std::optional<std::string> encodeForFile(const CatStateSnapshot& snapshot) {
        CatStateSnapshot copy = snapshot;
        if (copy.updatedAt.empty()) copy.updatedAt = CatStateSnapshot::isoNow();
        std::optional<std::string> data = copy.encode().dump(agentcontrol_detail::prettySorted());
        if (data) data->push_back('\n');
        return data;
    }

private:
    /// 离散的那部分状态：变了就马上写（倒计时、计时这种每秒都变的不算在里面）
    struct StateKey {
        Json key;
        explicit StateKey(const CatStateSnapshot& snapshot) {
            key = Json::object();
            key.set("running", snapshot.running);
            key.set("pid", snapshot.pid ? Json(*snapshot.pid) : Json());
            key.set("appearance", snapshot.appearance.encode());
            if (snapshot.activity) {
                CatStateSnapshot::Activity activity = *snapshot.activity;
                // 计时的那几个不比
                activity.focus.remainingSeconds = 0;
                for (auto& agent : activity.codingAgents) agent.elapsedSeconds.reset();
                key.set("activity", activity.encode());
            }
            key.set("bond", snapshot.bond ? snapshot.bond->encode() : Json());
        }
        friend bool operator!=(const StateKey& a, const StateKey& b) { return a.key != b.key; }
    };

    struct TimerKey {
        std::optional<int> focusRemaining;
        std::vector<std::optional<int>> agentElapsed;
        explicit TimerKey(const CatStateSnapshot& snapshot) {
            if (snapshot.activity) {
                focusRemaining = snapshot.activity->focus.remainingSeconds;
                for (const auto& agent : snapshot.activity->codingAgents) agentElapsed.push_back(agent.elapsedSeconds);
            }
        }
        friend bool operator!=(const TimerKey& a, const TimerKey& b) {
            return a.focusRemaining != b.focusRemaining || a.agentElapsed != b.agentElapsed;
        }
    };

    std::optional<StateKey> lastStateKey_;
    std::optional<TimerKey> lastTimerKey_;
    double lastWriteTime_ = 0;
    static constexpr double timerThrottle = 2.0;

    static void write(const CatStateSnapshot& snapshot) {
        const std::filesystem::path url = AgentControlPaths::stateFileURL();
        std::error_code ec;
        std::filesystem::create_directories(url.parent_path(), ec);
        if (const std::optional<std::string> data = encodeForFile(snapshot)) {
            (void)agentcontrol_detail::writeFileAtomically(url, *data);
        }
    }
};

// MARK: - Self-Describing Schema

struct PetSpecSchema {
    struct FieldDoc {
        std::string name;
        std::string type;
        bool required = false;
        std::optional<std::vector<std::string>> values;
        std::optional<std::string> range;
        std::optional<std::string> defaultValue;
        std::string description;

        Json encode() const {
            Json o = Json::object();
            o.set("name", name);
            o.set("type", type);
            o.set("required", required);
            if (values) o.set("values", agentcontrol_detail::stringArray(*values));
            if (range) o.set("range", *range);
            if (defaultValue) o.set("defaultValue", *defaultValue);
            o.set("description", description);
            return o;
        }
    };

    /// Document 编码成 JSON
    static Json build() {
        using agentcontrol_detail::stringArray;
        const std::optional<std::filesystem::path> repo = findRepoBuiltInDirectory();
        const std::string builtInDir = repo ? repo->u8string() : "Resources/pets";
        const std::string custom = PetLibrary::customDirectoryURL().u8string();
        const std::optional<std::string> none;
        auto names = [](const auto& all) {
            std::vector<std::string> out;
            for (auto v : all) out.push_back(rawValue(v));
            return out;
        };

        Json document = Json::object();
        document.set("schemaVersion", 1);
        document.set("storageDirectory", custom);
        document.set("builtInStorageDirectory", builtInDir);

        Json targets = Json::array();
        auto target = [](const std::string& name, const std::string& directory, bool needsRebuild,
                         const std::string& description) {
            Json o = Json::object();
            o.set("name", name);
            o.set("directory", directory);
            o.set("needsRebuild", needsRebuild);
            o.set("description", description);
            return o;
        };
        targets.append(target("local", custom, false,
                              "默认目标：保存到本机自定义目录，支持 --select 立即热重载，不改动仓库代码"));
        targets.append(target("builtin", builtInDir, true,
                              "写入项目默认内置猫目录 Resources/pets/<id>.json，需重新运行 ./build.sh 后生效"));
        document.set("saveTargets", targets);

        const std::vector<FieldDoc> fields = {
            {"id", "string", true, std::nullopt, "1...48 chars, ^[a-z0-9][a-z0-9_-]*$", none,
             "唯一标识符，同时用作文件名 <id>.json（不能与内置猫 ID 重复）"},
            {"name", "string", true, std::nullopt, "1...24 chars", none, "猫咪展示名称（品种名/昵称）"},
            {"style", "enum", true, names(StyleAllCases()), none, none,
             "底层画法模板：solid=纯色，tabby=虎斑+白肚，bicolor=白底+色块，colorpoint=重点色面罩/耳爪尾"},
            {"main", "hexColor", true, std::nullopt, "#RRGGBB", none,
             "主色：solid/tabby 的毛色，bicolor 的色块色，colorpoint 的重点色（脸/耳/爪/尾）"},
            {"secondary", "hexColor", true, std::nullopt, "#RRGGBB", none,
             "副色：tabby/bicolor 的白肚皮与底色，colorpoint 的身体浅色"},
            {"accent", "hexColor", true, std::nullopt, "#RRGGBB", none, "点缀色：虎斑条纹、色块阴影或三花第二色块"},
            {"eye", "hexColor", true, std::nullopt, "#RRGGBB", none, "瞳色（右眼，以及未设 eye2 时的双眼）"},
            {"eye2", "hexColor?", false, std::nullopt, "#RRGGBB", "null", "鸳鸯眼左眼瞳色；省略或 null 表示双眼同色"},
            {"shape", "object", false, std::nullopt, none, "{}", "体型与五官参数对象，可省略任意字段使用默认值"},
            {"tricolor", "boolean?", false, std::nullopt, none, "false",
             "是否在 bicolor 基础上叠加黑色/accent 色块（三花效果，仅 bicolor 生效）"},
            {"whiteFace", "boolean?", false, std::nullopt, none, "false",
             "大白脸遮罩：白色从额头细线向下覆盖两眼之间与下半张脸"},
            {"seatedForm","enum?",false,std::vector<std::string>{"xiaoheiHuman"},none,"null",
             "xiaoheiHuman=键盘前的小黑人形，离座漫游变猫；省略保持猫形"},
            {"faceStyle","enum?",false,std::vector<std::string>{"minimal"},none,"null",
             "minimal=简洁动画脸，小圆瞳、无胡须/腮红/眼部高光；省略保留原画法"},
            {"innerEar","hexColor?",false,std::nullopt,"#RRGGBB","null","自定义耳内颜色，省略使用模板颜色"},
            {"nose","hexColor?",false,std::nullopt,"#RRGGBB","null","自定义鼻子颜色，省略使用模板颜色"},
            {"whiteLegs", "boolean?", false, std::nullopt, none, "false",
             "前腿整条使用副色（白色），适用于白袜/双色猫"},
        };
        const std::vector<FieldDoc> shapeFields = {
            {"earStyle", "enum", false, names(EarStyleAllCases()), none, "pointed",
             "耳朵形态：pointed=立耳，folded=折耳，round=圆耳，floppy=垂耳"},
            {"headShape", "enum", false, names(HeadShapeAllCases()), none, "round",
             "脸型：round=圆脸，wedge=楔形尖下巴（德文/东短风格）"},
            {"earSize", "number", false, std::nullopt, "0.5...2.0", "1.0", "耳朵大小系数"},
            {"earFlare", "number", false, std::nullopt, "-0.3...0.9", "0.0", "耳朵向外撇开的角度（弧度，正值更像招风耳）"},
            {"headSize", "number", false, std::nullopt, "0.65...1.35", "1.0", "整颗头连同五官耳朵的等比缩放"},
            {"headWidth", "number", false, std::nullopt, "0.7...1.5", "1.0", "脸宽系数（两颊鼓起程度）"},
            {"bodyWidth", "number", false, std::nullopt, "0.5...1.6", "1.0", "身体胖瘦系数"},
            {"tailWidth", "number", false, std::nullopt, "0.5...1.8", "1.0", "尾巴粗细系数"},
            {"limbWidth", "number", false, std::nullopt, "0.5...1.5", "1.0", "四肢粗细系数"},
            {"eyeScale", "number", false, std::nullopt, "0.6...1.5", "1.0", "眼睛大小系数"},
            {"fluffy", "boolean", false, std::nullopt, none, "false", "长毛两颊蓬毛"},
            {"curlyWhiskers", "boolean", false, std::nullopt, none, "false", "卷胡须（德文卷毛风）"},
            {"wavyCoat", "boolean", false, std::nullopt, none, "false", "身体卷毛纹理"},
        };
        Json fieldsJson = Json::array();
        for (const FieldDoc& f : fields) fieldsJson.append(f.encode());
        document.set("fields", fieldsJson);
        Json shapeJson = Json::array();
        for (const FieldDoc& f : shapeFields) shapeJson.append(f.encode());
        document.set("shapeFields", shapeJson);

        std::vector<std::string> coats, eyes, keyboards, accessories;
        for (CatCoatTheme t : CatCoatThemeAllCases()) coats.push_back(apiName(t));
        for (EyeColorTheme t : EyeColorThemeAllCases()) eyes.push_back(apiName(t));
        for (KeyboardTheme t : KeyboardThemeAllCases()) keyboards.push_back(apiName(t));
        for (CatAccessory a : CatAccessoryAllCases()) accessories.push_back(rawValue(a));
        Json options = Json::object();
        options.set("coatThemes", stringArray(coats));
        options.set("eyeThemes", stringArray(eyes));
        options.set("keyboardThemes", stringArray(keyboards));
        options.set("accessories", stringArray(accessories));
        document.set("appearanceOptions", options);

        PetSpec example;
        example.id = "mint-agent";
        example.name = "薄荷小猫";
        example.style = PetSpec::Style::bicolor;
        example.main = "#4FA69A";
        example.secondary = "#F8FAF7";
        example.accent = "#2D6B62";
        example.eye = "#FFD166";
        example.eye2 = "#6EC1E4";
        example.shape.earStyle = PetSpec::EarStyle::pointed;
        example.shape.earSize = 1.12;
        example.shape.bodyWidth = 0.96;
        example.shape.tailWidth = 1.05;
        example.shape.headWidth = 1.02;
        example.shape.fluffy = true;
        example.whiteFace = true;
        example.whiteLegs = true;
        document.set("example", example.encode());
        return document;
    }
};

// MARK: - Single-Pet Offscreen Preview

/// 单只猫的离屏预览：上排坐姿（正脸 / 侧头戴耳机 / 打字），下排漫游（漫步 / 飞奔 / 打盹）。
/// 排版和画法在这里（画布坐标 y 向下，单位是点）；位图、缩放 2 倍、PNG 编码交给平台（AgentControlPlatform.renderPreview）
struct CustomPetPreviewRenderer {
    static constexpr int cols = 3;
    static constexpr int cellW = 360;
    static constexpr int seatedH = 320;
    static constexpr int walkerH = 230;
    static constexpr int totalW = cellW * cols;
    static constexpr int totalH = seatedH + walkerH;
    /// 位图是点数的几倍
    static constexpr int scale = 2;

    /// 画整张预览（调用方已经把画布换成 y 向下、单位是点）；临时改 CatSettings / PetLibrary 的预览覆盖，画完还原
    static void draw(Canvas& ctx, const PetSpec& spec, CatAccessory accessory = CatAccessory::none,
                     KeyboardTheme keyboard = KeyboardTheme::classicMilk) {
        const PetSpec normalized = spec.normalizedForStorage();
        CatSettings& settings = CatSettings::shared();
        struct Saved {
            bool persist;
            CatCoatTheme coat;
            EyeColorTheme eye;
            std::optional<std::string> customPetID;
            KeyboardTheme keyboard;
            CatAccessory accessory;
            std::optional<PetSpec> override_;
        };
        const Saved saved{settings.persistChanges, settings.coatTheme, settings.eyeTheme, settings.customPetID,
                          settings.keyboardTheme, settings.accessory, PetLibrary::shared().previewOverride()};
        // defer：画完不管怎么退出都还原
        struct Restore {
            const Saved& saved;
            ~Restore() {
                CatSettings& s = CatSettings::shared();
                PetLibrary::shared().setPreviewOverride(saved.override_);
                s.setCoatTheme(saved.coat);
                s.setEyeTheme(saved.eye);
                s.setCustomPetID(saved.customPetID);
                s.setKeyboardTheme(saved.keyboard);
                s.setAccessory(saved.accessory);
                s.persistChanges = saved.persist;
            }
        } restore{saved};

        settings.persistChanges = false;
        PetLibrary::shared().setPreviewOverride(normalized);
        settings.setCoatTheme(baseCoat(normalized.style));
        settings.setEyeTheme(signatureEye(baseCoat(normalized.style)));
        settings.setKeyboardTheme(keyboard);
        settings.setAccessory(accessory);

        const std::vector<std::pair<std::string, std::function<void(CatPhysics&)>>> seatedPoses = {
            {"正脸", [](CatPhysics&) {}},
            {"侧头 · 耳机",
             [](CatPhysics& p) {
                 p.headphonesOn.value = 1;
                 p.headYaw.value = -0.7f;
                 p.headPitch.value = -0.2f;
                 p.headTilt.value = -0.08f;
             }},
            {"打字",
             [](CatPhysics& p) {
                 const Pt l = KeyboardLayout::canvasPoint(PhysicalKey::j);
                 const Pt r = KeyboardLayout::canvasPoint(PhysicalKey::f);
                 p.leftPaw.x.value = l.x;
                 p.leftPaw.y.value = l.y;
                 p.rightPaw.x.value = r.x;
                 p.rightPaw.y.value = r.y;
                 p.headPitch.value = 0.5f;
             }},
        };

        auto walker = [](RoamPose pose, float phase, std::optional<float> runBlend, std::optional<float> moveBlend,
                         float curl, bool asleep) {
            CatRenderer::WalkerPose w;
            w.pose = pose;
            w.phase = phase;
            w.facing = 1;
            w.air = 0;
            w.time = 1.0f;
            w.blink = false;
            w.runBlend = runBlend;
            w.moveBlend = moveBlend;
            w.curl = curl;
            w.asleep = asleep;
            return w;
        };
        const std::vector<std::pair<std::string, CatRenderer::WalkerPose>> walkerPoses = {
            {"漫步", walker(RoamPose::walk, 0.9f, 0.0f, 1.0f, 0, false)},
            {"飞奔", walker(RoamPose::run, 1.6f, 1.0f, 1.0f, 0, false)},
            {"打盹", walker(RoamPose::curl, 0, std::nullopt, std::nullopt, 1, true)},
        };

        ctx.setFillColor(Color{0.66f, 0.70f, 0.68f, 1});
        ctx.fill(Rect{0, 0, static_cast<float>(totalW), static_cast<float>(totalH)});

        // Row 1: Seated poses
        for (size_t col = 0; col < seatedPoses.size(); ++col) {
            CatPhysics physics;
            seatedPoses[col].second(physics);
            const float x0 = static_cast<float>(static_cast<int>(col) * cellW);
            ctx.saveGState();
            ctx.translateBy(x0, 0);
            ctx.setStrokeColor(Color{1, 1, 1, 0.25f});
            ctx.stroke(Rect{0.5f, 0.5f, static_cast<float>(cellW) - 1, static_cast<float>(seatedH) - 1});
            CatRenderer::draw(ctx, physics, false);
            drawLabel(normalized.name + " · " + seatedPoses[col].first, Pt{12, static_cast<float>(seatedH) - 24}, ctx);
            ctx.restoreGState();
        }

        // Row 2: Roaming walker poses
        CatProfile previewProfile;
        previewProfile.name = normalized.name;
        previewProfile.breed = normalized.name;
        previewProfile.coat = rawValue(baseCoat(normalized.style));
        previewProfile.eye = rawValue(signatureEye(baseCoat(normalized.style)));
        previewProfile.petID = normalized.id;
        previewProfile.accessory = rawValue(accessory);
        previewProfile.petSpec = normalized;

        CatRenderer::drawing(previewProfile, [&] {
            for (size_t col = 0; col < walkerPoses.size(); ++col) {
                const float x0 = static_cast<float>(static_cast<int>(col) * cellW);
                const float y0 = static_cast<float>(seatedH);
                ctx.saveGState();
                ctx.translateBy(x0, y0);
                ctx.setStrokeColor(Color{1, 1, 1, 0.25f});
                ctx.stroke(Rect{0.5f, 0.5f, static_cast<float>(cellW) - 1, static_cast<float>(walkerH) - 1});

                const float groundY = 196;
                ctx.setStrokeColor(Color{1, 1, 1, 0.22f});
                ctx.setLineWidth(1);
                ctx.beginPath();
                ctx.move(Pt{36, groundY});
                ctx.addLine(Pt{static_cast<float>(cellW) - 36, groundY});
                ctx.strokePath();

                ctx.saveGState();
                const Pt feet{static_cast<float>(cellW) / 2, groundY};
                ctx.translateBy(feet.x - CatRenderer::walkerFeet.x, feet.y - CatRenderer::walkerFeet.y);
                CatRenderer::drawWalker(ctx, walkerPoses[col].second);
                ctx.restoreGState();

                drawLabel("漫游 · " + walkerPoses[col].first, Pt{12, static_cast<float>(walkerH) - 24}, ctx);
                ctx.restoreGState();
            }
        });
    }

private:
    static void drawLabel(const std::string& text, Pt pt, Canvas& ctx) {
        ctx.drawText(text, Font{12, catrenderer_detail::weight::semibold}, Color{1, 1, 1, 1}, pt);
    }
};

// MARK: - CLI Dispatcher

/// `CoolCat ctl …`：输出都是 JSON（.prettyPrinted + .sortedKeys），出错时 stderr 一段 {"ok":false,"error":…} 并返回 1
struct AgentControlCLI {
    /// 命令行的输入输出（Windows：win/AgentControlWin.hpp 接到控制台 / 管道）
    struct IO {
        std::function<void(const std::string&)> out;
        std::function<void(const std::string&)> err;
        std::function<std::string()> readStandardInput;
    };

    /// 返回进程退出码
    static int run(const std::vector<std::string>& arguments, const IO& io) {
        Runner runner{io};
        try {
            runner.run(arguments);
        } catch (const Exit& exit) {
            return exit.code;
        }
        return 0;
    }

private:
    /// Swift 的 exit(_:)：一路扔回 run
    struct Exit {
        int code;
    };

    struct Runner {
        const IO& io;

        [[noreturn]] void exit(int code) { throw Exit{code}; }

        static bool isHelp(const std::string& s) { return s == "help" || s == "--help" || s == "-h"; }

        void run(const std::vector<std::string>& arguments) {
            // 避免 CLI 过程里的 PetLibrary 副作用改写真实偏好设置
            CatSettings::shared().persistChanges = false;

            if (arguments.empty() || isHelp(arguments[0])) {
                printUsage();
                exit(0);
            }
            const std::string& cmd = arguments[0];
            const std::vector<std::string> rest(arguments.begin() + 1, arguments.end());
            if (cmd == "status") {
                if (!rest.empty()) fail("status 命令不接受额外参数");
                printJSON(AgentControlBridge::readStatusSnapshot().encode());
                exit(0);
            } else if (cmd == "pet") {
                runPetCommand(rest);
            } else if (cmd == "appearance") {
                runAppearanceCommand(rest);
            }
            fail("未知子命令 '" + cmd + "'。运行 `CoolCat ctl --help` 查看用法。");
        }

        void runPetCommand(const std::vector<std::string>& args) {
            using agentcontrol_detail::joined;
            if (args.empty()) fail("缺少 pet 子命令（schema / list / get / save / select / delete / preview）");
            const std::string& sub = args[0];
            if (isHelp(sub)) {
                printUsage();
                exit(0);
            }
            const std::vector<std::string> rest(args.begin() + 1, args.end());
            PetLibrary& library = PetLibrary::shared();
            if (sub == "schema") {
                if (!rest.empty()) fail("pet schema 不接受额外参数");
                printJSON(PetSpecSchema::build());
                exit(0);
            }
            if (sub == "list") {
                if (!rest.empty()) fail("pet list 不接受额外参数");
                library.reloadCustomPets();
                const CatStateSnapshot snap = AgentControlBridge::readStatusSnapshot();
                Json classics = Json::array();
                for (CatCoatTheme coat : CatCoatThemeAllCases()) {
                    Json entry = Json::object();
                    entry.set("id", apiName(coat));
                    entry.set("name", breedName(coat));
                    entry.set("defaultEye", apiName(signatureEye(coat)));
                    classics.append(entry);
                }
                Json builtIns = Json::array();
                for (const PetSpec& pet : PetLibrary::builtIns()) builtIns.append(pet.encode());
                Json customs = Json::array();
                for (const PetSpec& pet : library.customPets()) {
                    Json entry = Json::object();
                    entry.set("spec", pet.encode());
                    entry.set("filePath", library.customFileURL(pet.id).u8string());
                    customs.append(entry);
                }
                Json response = Json::object();
                response.set("active", snap.appearance.encode());
                response.set("classics", classics);
                response.set("builtInPets", builtIns);
                response.set("customPets", customs);
                printJSON(response);
                exit(0);
            }
            if (sub == "get") {
                if (rest.size() != 1) fail("用法: CoolCat ctl pet get <id>");
                library.reloadCustomPets();
                const std::optional<PetSpec> pet = library.pet(rest[0]);
                if (!pet) fail("找不到 id 为 '" + rest[0] + "' 的猫咪（仅查询 PetSpec 猫，经典猫请用 pet list 查看）");
                printJSON(pet->encode());
                exit(0);
            }
            if (sub == "save") {
                const std::string usage =
                    "用法: CoolCat ctl pet save <file.json|-> [--target local|builtin] [--builtin-dir <dir>] [--select]";
                std::optional<std::string> fileArg;
                bool selectAfter = false;
                std::string target = "local";
                std::optional<std::string> builtinDirArg;
                for (size_t idx = 0; idx < rest.size(); ++idx) {
                    const std::string& arg = rest[idx];
                    if (arg == "--select") {
                        selectAfter = true;
                    } else if (arg == "--target") {
                        ++idx;
                        if (idx >= rest.size()) fail("--target 缺少参数（local 或 builtin）。" + usage);
                        target = agentcontrol_detail::lowercased(rest[idx]);
                        if (target != "local" && target != "builtin") {
                            fail("未知 --target '" + rest[idx] + "'（仅支持 local 或 builtin）。" + usage);
                        }
                    } else if (arg == "--builtin-dir") {
                        ++idx;
                        if (idx >= rest.size()) fail("--builtin-dir 缺少目录路径。" + usage);
                        builtinDirArg = rest[idx];
                    } else if (!arg.empty() && arg[0] == '-' && arg != "-") {
                        fail("未知参数 '" + arg + "'。" + usage);
                    } else if (!fileArg) {
                        fileArg = arg;
                    } else {
                        fail("参数过多：只能指定一个输入文件");
                    }
                }
                if (!fileArg) fail(usage);
                if (target == "local" && builtinDirArg) fail("--builtin-dir 仅配合 --target builtin 使用");
                if (target == "builtin" && selectAfter) {
                    fail("--target builtin 写入项目 Resources/pets/，需运行 ./build.sh 重新构建后才能选中；若想立即热重载使用请改用 --target local --select");
                }
                const PetSpec spec = decodePetSpec(*fileArg);
                if (target == "builtin") {
                    std::filesystem::path targetDir;
                    const std::string envDir = agentcontrol_detail::environment("COOLCAT_BUILTIN_PETS_DIR");
                    if (builtinDirArg) {
                        targetDir = std::filesystem::u8path(*builtinDirArg);
                    } else if (!envDir.empty()) {
                        targetDir = std::filesystem::u8path(envDir);
                    } else if (const auto repoDir = findRepoBuiltInDirectory()) {
                        targetDir = *repoDir;
                    } else {
                        fail("未找到项目内置猫目录 Resources/pets（请在 CoolCat 仓库目录内运行，或通过 --builtin-dir 指定目录）");
                    }
                    const PetLibraryResult<std::filesystem::path> saved = library.saveBuiltInPet(spec, targetDir);
                    if (!saved) failLibrary(*saved.error);
                    Json response = Json::object();
                    response.set("ok", true);
                    response.set("target", "builtin");
                    response.set("pet", spec.normalizedForStorage().encode());
                    response.set("path", saved.value->u8string());
                    response.set("selected", false);
                    response.set("notifiedRunningApp", false);
                    response.set("needsRebuild", true);
                    response.set("note", "已写入项目默认内置猫目录，运行 ./build.sh 重新构建后生效");
                    printJSON(response);
                    exit(0);
                }
                const PetLibraryResult<std::filesystem::path> url = library.saveCustomPet(spec);
                if (!url) failLibrary(*url.error);
                const PetSpec saved = library.pet(spec.id).value_or(spec.normalizedForStorage());
                AgentControlMessage msg;
                msg.reloadPets = true;
                msg.invalidatedPetID = saved.id;
                if (selectAfter) msg.selectPetID = saved.id;
                const bool running = AgentControlBridge::isAppRunning();
                if (running) {
                    AgentControlBridge::post(msg);
                } else if (selectAfter) {
                    AgentControlBridge::applyOffline(msg);
                } else {
                    DefaultsStore& prefs = AgentControlPaths::preferences();
                    if (prefs.string("CoolCat.CustomPetID") == std::optional<std::string>(saved.id)) {
                        prefs.setString("CoolCat.CoatTheme", baseCoatRawValue(saved.style));
                    }
                }
                Json response = Json::object();
                response.set("ok", true);
                response.set("target", "local");
                response.set("pet", saved.encode());
                response.set("path", url.value->u8string());
                response.set("selected", selectAfter);
                response.set("notifiedRunningApp", running);
                response.set("needsRebuild", false);
                printJSON(response);
                exit(0);
            }
            if (sub == "select") {
                if (rest.size() != 1) fail("用法: CoolCat ctl pet select <id>");
                library.reloadCustomPets();
                const std::string& target = rest[0];
                const std::string prefix = "classic:";
                const std::string classicInput =
                    target.compare(0, prefix.size(), prefix) == 0 ? target.substr(prefix.size()) : target;
                AgentControlMessage msg;
                std::string mode;
                std::string selectedID;
                if (const std::optional<PetSpec> pet = library.pet(target)) {
                    msg.selectPetID = pet->id;
                    mode = "pet";
                    selectedID = pet->id;
                } else if (const std::optional<CatCoatTheme> coat = CatCoatThemeParse(classicInput)) {
                    msg.selectClassicCoat = apiName(*coat);
                    mode = "classic";
                    selectedID = apiName(*coat);
                } else {
                    fail("找不到猫咪 '" + target + "'。可先运行 `CoolCat ctl pet list` 查看所有可用 ID。");
                }
                const bool running = AgentControlBridge::isAppRunning();
                if (running) {
                    AgentControlBridge::post(msg);
                } else {
                    AgentControlBridge::applyOffline(msg);
                }
                Json response = Json::object();
                response.set("ok", true);
                response.set("mode", mode);
                response.set("selected", selectedID);
                response.set("notifiedRunningApp", running);
                printJSON(response);
                exit(0);
            }
            if (sub == "delete") {
                if (rest.size() != 1) fail("用法: CoolCat ctl pet delete <id>");
                const std::string& id = rest[0];
                const PetLibraryResult<bool> deleted = library.deleteCustomPet(id);
                if (!deleted) fail(deleted.error->errorDescription());
                if (!*deleted.value) fail("找不到自定义猫咪 '" + id + "'");
                AgentControlMessage msg;
                msg.reloadPets = true;
                msg.invalidatedPetID = id;
                const bool running = AgentControlBridge::isAppRunning();
                if (running) {
                    AgentControlBridge::post(msg);
                } else {
                    DefaultsStore& prefs = AgentControlPaths::preferences();
                    if (prefs.string("CoolCat.CustomPetID") == std::optional<std::string>(id)) {
                        prefs.remove("CoolCat.CustomPetID");
                    }
                }
                Json response = Json::object();
                response.set("ok", true);
                response.set("id", id);
                response.set("deleted", true);
                response.set("notifiedRunningApp", running);
                printJSON(response);
                exit(0);
            }
            if (sub == "preview") {
                const std::string usage =
                    "用法: CoolCat ctl pet preview <file.json|-> <out.png> [--accessory <acc>] [--keyboard <kb>]";
                std::vector<std::string> positionals;
                CatAccessory accessory = CatAccessory::none;
                KeyboardTheme keyboard = KeyboardTheme::classicMilk;
                for (size_t i = 0; i < rest.size(); ++i) {
                    const std::string& arg = rest[i];
                    if (arg == "--accessory") {
                        ++i;
                        const std::optional<CatAccessory> parsed =
                            i < rest.size() ? CatAccessoryParse(rest[i]) : std::nullopt;
                        if (!parsed) fail("--accessory 无效，可选值: " + joined(accessoryNames(), ", "));
                        accessory = *parsed;
                    } else if (arg == "--keyboard") {
                        ++i;
                        const std::optional<KeyboardTheme> parsed =
                            i < rest.size() ? KeyboardThemeParse(rest[i]) : std::nullopt;
                        if (!parsed) fail("--keyboard 无效，可选值: " + joined(keyboardNames(), ", "));
                        keyboard = *parsed;
                    } else {
                        if (!arg.empty() && arg[0] == '-' && arg != "-") fail("未知参数 '" + arg + "'。" + usage);
                        positionals.push_back(arg);
                    }
                }
                if (positionals.size() != 2) fail(usage);
                const PetSpec spec = decodePetSpec(positionals[0]);
                const std::vector<std::string> errors = spec.validate();
                if (!errors.empty()) fail("猫咪配置校验失败", errors);
                const AgentControlPlatform& platform = AgentControlPlatform::shared();
                if (!platform.renderPreview) fail("这个平台不能画预览图");
                if (const std::optional<std::string> error =
                        platform.renderPreview(spec, positionals[1], accessory, keyboard)) {
                    fail(*error);
                }
                Json response = Json::object();
                response.set("ok", true);
                response.set("petId", spec.id);
                response.set("path", positionals[1]);
                printJSON(response);
                exit(0);
            }
            fail("未知 pet 子命令 '" + sub + "'（支持 schema / list / get / save / select / delete / preview）");
        }

        void runAppearanceCommand(const std::vector<std::string>& args) {
            using agentcontrol_detail::joined;
            if (args.empty()) {
                fail("用法: CoolCat ctl appearance [--name <str>] [--accessory <acc>] [--eye <theme>] [--keyboard <theme>] [--scale <0.5..2.0>] [--pet <id>] [--coat <theme>]");
            }
            if (args.size() == 1 && isHelp(args[0])) {
                printUsage();
                exit(0);
            }
            PetLibrary::shared().reloadCustomPets();
            AgentControlMessage msg;
            bool hasChange = false;
            for (size_t i = 0; i < args.size(); ++i) {
                const std::string& arg = args[i];
                if (arg == "--name") {
                    ++i;
                    if (i >= args.size()) fail("--name 缺少参数值");
                    msg.catName = CatProfile::cleanName(args[i]);
                    hasChange = true;
                } else if (arg == "--accessory") {
                    ++i;
                    const std::optional<CatAccessory> acc = i < args.size() ? CatAccessoryParse(args[i]) : std::nullopt;
                    if (!acc) fail("--accessory 无效，可选值: " + joined(accessoryNames(), ", "));
                    msg.accessory = rawValue(*acc);
                    hasChange = true;
                } else if (arg == "--eye") {
                    ++i;
                    const std::optional<EyeColorTheme> eye = i < args.size() ? EyeColorThemeParse(args[i]) : std::nullopt;
                    if (!eye) {
                        std::vector<std::string> names;
                        for (EyeColorTheme t : EyeColorThemeAllCases()) names.push_back(apiName(t));
                        fail("--eye 无效，可选值: " + joined(names, ", "));
                    }
                    msg.eyeTheme = apiName(*eye);
                    hasChange = true;
                } else if (arg == "--keyboard") {
                    ++i;
                    const std::optional<KeyboardTheme> kb = i < args.size() ? KeyboardThemeParse(args[i]) : std::nullopt;
                    if (!kb) fail("--keyboard 无效，可选值: " + joined(keyboardNames(), ", "));
                    msg.keyboardTheme = apiName(*kb);
                    hasChange = true;
                } else if (arg == "--scale") {
                    ++i;
                    const std::optional<double> value =
                        i < args.size() ? agentcontrol_detail::parseDouble(args[i]) : std::nullopt;
                    if (!value || !std::isfinite(*value) || *value < 0.5 || *value > 2.0) {
                        fail("--scale 必须是 0.5 到 2.0 之间的数字");
                    }
                    msg.scale = *value;
                    hasChange = true;
                } else if (arg == "--pet") {
                    ++i;
                    if (i >= args.size()) fail("--pet 缺少 id");
                    const std::optional<PetSpec> pet = PetLibrary::shared().pet(args[i]);
                    if (!pet) fail("找不到 PetSpec 猫咪 '" + args[i] + "'");
                    msg.selectPetID = pet->id;
                    hasChange = true;
                } else if (arg == "--coat") {
                    ++i;
                    const std::optional<CatCoatTheme> coat = i < args.size() ? CatCoatThemeParse(args[i]) : std::nullopt;
                    if (!coat) {
                        std::vector<std::string> names;
                        for (CatCoatTheme t : CatCoatThemeAllCases()) names.push_back(apiName(t));
                        fail("--coat 无效，可选值: " + joined(names, ", "));
                    }
                    msg.selectClassicCoat = apiName(*coat);
                    hasChange = true;
                } else {
                    fail("未知参数 '" + arg + "'");
                }
            }

            if (!hasChange) fail("请至少提供一个外观修改参数");
            if (msg.selectPetID && msg.selectClassicCoat) fail("--pet 与 --coat 不能同时指定");

            const bool running = AgentControlBridge::isAppRunning();
            if (running) {
                AgentControlBridge::post(msg);
            } else {
                AgentControlBridge::applyOffline(msg);
            }

            const std::optional<CatStateSnapshot> currentAfter =
                running ? std::nullopt : std::optional<CatStateSnapshot>(AgentControlBridge::readStatusSnapshot());
            bool activePetMode = false;
            if (msg.selectPetID) {
                activePetMode = true;
            } else if (msg.selectClassicCoat) {
                activePetMode = false;
            } else if (currentAfter) {
                activePetMode = currentAfter->appearance.mode == "pet";
            } else {
                activePetMode = AgentControlBridge::readStatusSnapshot().appearance.mode == "pet";
            }
            Json response = Json::object();
            response.set("ok", true);
            response.set("applied", msg.encode());
            response.set("notifiedRunningApp", running);
            if (msg.eyeTheme && activePetMode) {
                response.set("note",
                             "当前为 PetSpec 模式，小猫实际使用 PetSpec 自带的 eye 颜色；切换到经典猫或在 PetSpec 中修改 eye 后即可看到新瞳色。");
            }
            printJSON(response);
            exit(0);
        }

        static std::vector<std::string> accessoryNames() {
            std::vector<std::string> names;
            for (CatAccessory a : CatAccessoryAllCases()) names.push_back(rawValue(a));
            return names;
        }

        static std::vector<std::string> keyboardNames() {
            std::vector<std::string> names;
            for (KeyboardTheme t : KeyboardThemeAllCases()) names.push_back(apiName(t));
            return names;
        }

        /// JSONDecoder().decode(PetSpec.self, from:)；读不了 / 解不开时的说明照 Foundation 的英文原文
        PetSpec decodePetSpec(const std::string& source) {
            std::string data;
            if (source == "-") {
                data = io.readStandardInput ? io.readStandardInput() : std::string();
            } else {
                const std::optional<std::string> text = agentcontrol_detail::readFile(std::filesystem::u8path(source));
                if (!text) {
                    const std::string name = std::filesystem::u8path(source).filename().u8string();
                    fail("读取文件 '" + source + "' 失败：The file “" + name +
                         "” couldn’t be opened because there is no such file.");
                }
                data = *text;
            }
            const std::optional<Json> json = Json::parse(data);
            if (!json) fail("解析 PetSpec JSON 失败：The data couldn’t be read because it isn’t in the correct format.");
            const std::optional<PetSpec> spec = PetSpec::decode(*json);
            if (!spec) fail("解析 PetSpec JSON 失败：The data couldn’t be read because it is missing.");
            return *spec;
        }

        void printJSON(const Json& value) {
            const std::optional<std::string> text = value.dump(agentcontrol_detail::prettySorted());
            if (!text) fail("JSON 编码失败");
            if (io.out) io.out(*text + "\n");
        }

        [[noreturn]] void failLibrary(const PetLibraryError& error) {
            if (error.kind == PetLibraryError::Kind::validationFailed) fail("猫咪配置校验失败", error.errors);
            fail(error.errorDescription());
        }

        [[noreturn]] void fail(const std::string& message,
                               const std::optional<std::vector<std::string>>& details = std::nullopt) {
            Json response = Json::object();
            response.set("ok", false);
            response.set("error", message);
            if (details) response.set("details", agentcontrol_detail::stringArray(*details));
            const std::optional<std::string> text = response.dump(agentcontrol_detail::prettySorted());
            if (io.err) io.err(text ? *text + "\n" : "{\"ok\":false,\"error\":\"" + message + "\"}\n");
            exit(1);
        }

        void printUsage() {
            const std::string text = std::string("CoolCat Agent CLI (`CoolCat ctl`)\n") + "\n" + "Usage:\n" +
                                     "  CoolCat ctl status\n" + "      读取当前猫咪状态 JSON（实时状态文件：" +
                                     AgentControlPaths::stateFileURL().u8string() + "）\n" + "\n" +
                                     "  CoolCat ctl pet schema\n" +
                                     "      输出自定义猫咪 PetSpec 的 JSON Schema 与字段说明\n" + "\n" +
                                     "  CoolCat ctl pet list\n" +
                                     "      列出当前选中状态、4 只经典猫、内置新猫与自定义 JSON 猫（" +
                                     PetLibrary::customDirectoryURL().u8string() + "）\n" + "\n" +
                                     "  CoolCat ctl pet get <id>\n" + "      查看指定 PetSpec 猫咪的 JSON\n" + "\n" +
                                     "  CoolCat ctl pet preview <file.json|-> <out.png> [--accessory <acc>] [--keyboard <kb>]\n" +
                                     "      离屏渲染单只猫预览图（坐姿正脸/侧头/打字 + 漫步/飞奔/打盹）\n" + "\n" +
                                     "  CoolCat ctl pet save <file.json|-> [--target local|builtin] [--builtin-dir <dir>] [--select]\n" +
                                     "      校验并保存猫咪 JSON：默认 --target local 写入本机 pets/<id>.json（支持 --select 立即热重载）；\n" +
                                     "      --target builtin 写入项目默认目录 Resources/pets/<id>.json（需重新运行 ./build.sh 后生效）\n" +
                                     "\n" + "  CoolCat ctl pet select <id>\n" +
                                     "      切换到指定猫咪（PetSpec id 或经典猫 classicBlack/siamese/shorthair/orangeWhite）\n" +
                                     "\n" + "  CoolCat ctl pet delete <id>\n" + "      删除自定义猫咪 JSON\n" + "\n" +
                                     "  CoolCat ctl appearance [--name <str>] [--accessory <acc>] [--eye <theme>]\n" +
                                     "                         [--keyboard <theme>] [--scale <0.5..2.0>] [--pet <id>] [--coat <theme>]\n" +
                                     "      修改小猫名字、装扮、瞳色、键盘配色、缩放或切换猫咪";
            if (io.out) io.out(text + "\n");
        }
    };
};

}  // namespace coolcat
