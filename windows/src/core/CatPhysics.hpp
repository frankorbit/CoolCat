#pragma once
#include <memory>
// 从 Sources/CatPhysics.swift 翻译：主题枚举、CatSettings 偏好、弹簧、粒子、气泡提示，以及 CatPhysics（小猫的物理和程序动画状态）。
// macOS 专有的部分换成可注入的接口：
// - InputEngine（Swift 的 InputEngine.shared：CGEventTap / IOHID）→ 下面的 InputEngine 抽象类，Windows 实现用 InputEngine::install 装上
// - os.Logger（danceLog）→ danceLog() 返回的 std::function 钩子
// - CatRenderer.hitTest（CatPhysics.step 要用，但 CatRenderer.hpp 会 include 本文件）→ CatHitZone 和 catHitTest 搬到本文件末尾，
//   CatRenderer::hitTest 直接转调 catHitTest
// 坐标约定：windowFrameInScreen、鼠标位置和速度都沿用 macOS 的全局屏幕坐标（y 轴朝上），Windows 侧喂进来前要先翻转。
#include <algorithm>
#include <cmath>
#include <cstdarg>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <ctime>
#include <fstream>
#include <functional>
#include <limits>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "AudioSpectrumSnapshot.hpp"
#include "BeatCalibration.hpp"
#include "CatBond.hpp"
#include "CatPlay.hpp"
#include "CombatPower.hpp"
#include "Choreography.hpp"
#include "ClaudeTypes.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Holiday.hpp"
#include "KeyHabits.hpp"
#include "KeyMap.hpp"
#include "LifeCompanion.hpp"
#include "Platform.hpp"
#include "VisitProtocol.hpp"

namespace coolcat {

/// 跳舞锁拍诊断：只含相位误差、BPM、舞步等统计量（Swift 里是 os.Logger，subsystem "ai.today.coolcat"，category "dance"）。
/// 平台层可以装一个输出（Windows：OutputDebugString / 日志文件）；默认不输出
inline std::function<void(const std::string&)>& danceLog() {
    static std::function<void(const std::string&)> sink;
    return sink;
}

namespace catphysics_detail {

/// String(format:)：printf 风格格式化成 std::string（%@ 换成 %s 传 c_str()）
inline std::string format(const char* fmt, ...) {
    va_list args;
    va_start(args, fmt);
    va_list copy;
    va_copy(copy, args);
    const int n = std::vsnprintf(nullptr, 0, fmt, copy);
    va_end(copy);
    std::string out;
    if (n > 0) {
        out.resize(static_cast<size_t>(n));
        std::vsnprintf(&out[0], static_cast<size_t>(n) + 1, fmt, args);
    }
    va_end(args);
    return out;
}

/// ISO8601DateFormatter().string(from:)：UTC，形如 2026-12-02T08:00:00Z
inline std::string iso8601(Date date) {
    const std::time_t t = static_cast<std::time_t>(date);
    std::tm parts{};
#if defined(_WIN32)
    gmtime_s(&parts, &t);
#else
    gmtime_r(&t, &parts);
#endif
    char buf[32];
    std::strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%SZ", &parts);
    return buf;
}

/// UserDefaults 的 [String]：DefaultsStore 没有字符串数组接口，存成一个 JSON 字符串数组（键名不变）
inline std::string encodeStringArray(const std::vector<std::string>& items) {
    std::string out = "[";
    for (size_t i = 0; i < items.size(); ++i) {
        if (i > 0) out += ",";
        out += "\"";
        for (unsigned char ch : items[i]) {
            switch (ch) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (ch < 0x20) {
                    out += format("\\u%04x", static_cast<unsigned>(ch));
                } else {
                    out += static_cast<char>(ch);
                }
            }
        }
        out += "\"";
    }
    out += "]";
    return out;
}

/// encodeStringArray 的逆过程；格式不对返回 nullopt（等同 stringArray(forKey:) 取不到）
inline std::optional<std::vector<std::string>> decodeStringArray(const std::string& text) {
    std::vector<std::string> out;
    size_t i = 0;
    auto skipSpace = [&] {
        while (i < text.size() && (text[i] == ' ' || text[i] == '\n' || text[i] == '\r' || text[i] == '\t')) ++i;
    };
    skipSpace();
    if (i >= text.size() || text[i] != '[') return std::nullopt;
    ++i;
    skipSpace();
    if (i < text.size() && text[i] == ']') return out;
    while (i < text.size()) {
        skipSpace();
        if (i >= text.size() || text[i] != '"') return std::nullopt;
        ++i;
        std::string item;
        bool closed = false;
        while (i < text.size()) {
            const char ch = text[i++];
            if (ch == '"') {
                closed = true;
                break;
            }
            if (ch != '\\') {
                item.push_back(ch);
                continue;
            }
            if (i >= text.size()) return std::nullopt;
            const char esc = text[i++];
            switch (esc) {
            case '"': item.push_back('"'); break;
            case '\\': item.push_back('\\'); break;
            case '/': item.push_back('/'); break;
            case 'n': item.push_back('\n'); break;
            case 'r': item.push_back('\r'); break;
            case 't': item.push_back('\t'); break;
            case 'u': {
                // 只会出现自己写进去的 \u00XX 控制字符；更大的码点按 UTF-8 编回去（不处理代理对）
                if (i + 4 > text.size()) return std::nullopt;
                const unsigned code = static_cast<unsigned>(std::stoul(text.substr(i, 4), nullptr, 16));
                i += 4;
                if (code < 0x80) {
                    item.push_back(static_cast<char>(code));
                } else if (code < 0x800) {
                    item.push_back(static_cast<char>(0xC0 | (code >> 6)));
                    item.push_back(static_cast<char>(0x80 | (code & 0x3F)));
                } else {
                    item.push_back(static_cast<char>(0xE0 | (code >> 12)));
                    item.push_back(static_cast<char>(0x80 | ((code >> 6) & 0x3F)));
                    item.push_back(static_cast<char>(0x80 | (code & 0x3F)));
                }
                break;
            }
            default: return std::nullopt;
            }
        }
        if (!closed) return std::nullopt;
        out.push_back(item);
        skipSpace();
        if (i < text.size() && text[i] == ',') {
            ++i;
            continue;
        }
        if (i < text.size() && text[i] == ']') return out;
        return std::nullopt;
    }
    return std::nullopt;
}

}  // namespace catphysics_detail

// MARK: - Themes & Settings

enum class KeyboardTheme {
    classicMilk,
    midnightHacker,
    retroCream,
};

inline const char* rawValue(KeyboardTheme theme) {
    switch (theme) {
    case KeyboardTheme::classicMilk: return "经典奶白暖黄 (原版)";
    case KeyboardTheme::midnightHacker: return "暗夜极客黑";
    case KeyboardTheme::retroCream: return "复古奶油灰";
    }
    return "";
}

inline const std::vector<KeyboardTheme>& KeyboardThemeAllCases() {
    static const std::vector<KeyboardTheme> all = {
        KeyboardTheme::classicMilk, KeyboardTheme::midnightHacker, KeyboardTheme::retroCream};
    return all;
}

inline std::optional<KeyboardTheme> KeyboardThemeFromRaw(const std::string& raw) {
    for (KeyboardTheme theme : KeyboardThemeAllCases()) {
        if (raw == rawValue(theme)) return theme;
    }
    return std::nullopt;
}

enum class CatCoatTheme {
    classicBlack,
    siamese,
    shorthair,
    orangeWhite,
};

inline const char* rawValue(CatCoatTheme theme) {
    switch (theme) {
    case CatCoatTheme::classicBlack: return "经典小黑猫 (原版)";
    case CatCoatTheme::siamese: return "挖煤暹罗猫";
    case CatCoatTheme::shorthair: return "美短（银虎斑加白）";
    case CatCoatTheme::orangeWhite: return "橘白猫";
    }
    return "";
}

inline const std::vector<CatCoatTheme>& CatCoatThemeAllCases() {
    static const std::vector<CatCoatTheme> all = {
        CatCoatTheme::classicBlack, CatCoatTheme::siamese, CatCoatTheme::shorthair, CatCoatTheme::orangeWhite};
    return all;
}

inline std::optional<CatCoatTheme> CatCoatThemeFromRaw(const std::string& raw) {
    for (CatCoatTheme theme : CatCoatThemeAllCases()) {
        if (raw == rawValue(theme)) return theme;
    }
    return std::nullopt;
}

enum class EyeColorTheme {
    neonChartreuse,
    siameseBlue,
    warmAmber,
    iceCyan,
    softAmber,
    referenceHazel,
};

inline const char* rawValue(EyeColorTheme theme) {
    switch (theme) {
    case EyeColorTheme::neonChartreuse: return "经典荧光黄绿 (原版)";
    case EyeColorTheme::siameseBlue: return "暹罗宝石蓝 (暹罗标配)";
    case EyeColorTheme::warmAmber: return "琥珀金瞳";
    case EyeColorTheme::iceCyan: return "冰晶浅蓝";
    case EyeColorTheme::softAmber: return "柔和琥珀";
    case EyeColorTheme::referenceHazel: return "淡金青绿";
    }
    return "";
}

inline const std::vector<EyeColorTheme>& EyeColorThemeAllCases() {
    static const std::vector<EyeColorTheme> all = {
        EyeColorTheme::neonChartreuse, EyeColorTheme::siameseBlue, EyeColorTheme::warmAmber,
        EyeColorTheme::iceCyan,        EyeColorTheme::softAmber,   EyeColorTheme::referenceHazel};
    return all;
}

inline std::optional<EyeColorTheme> EyeColorThemeFromRaw(const std::string& raw) {
    for (EyeColorTheme theme : EyeColorThemeAllCases()) {
        if (raw == rawValue(theme)) return theme;
    }
    return std::nullopt;
}

/// EyeColorTheme.saved(_:)：存过的名字 → 主题（兼容改名前的「淡金青绿（参考图）」）
inline EyeColorTheme EyeColorThemeSaved(const std::string& raw) {
    return raw == "淡金青绿（参考图）" ? EyeColorTheme::referenceHazel
                                    : EyeColorThemeFromRaw(raw).value_or(EyeColorTheme::neonChartreuse);
}

inline Color primaryColor(EyeColorTheme theme) {
    switch (theme) {
    case EyeColorTheme::neonChartreuse: return {0.79f, 0.95f, 0.25f, 1.0f};  // #C9F240
    case EyeColorTheme::siameseBlue: return {0.69f, 0.855f, 0.95f, 1.0f};    // #B0DAF2 通透浅淡冰蓝
    case EyeColorTheme::warmAmber: return {0.98f, 0.76f, 0.22f, 1.0f};
    case EyeColorTheme::iceCyan: return {0.45f, 0.92f, 0.96f, 1.0f};
    case EyeColorTheme::referenceHazel: return {218.0f / 255, 178.0f / 255, 87.0f / 255, 1};
    case EyeColorTheme::softAmber: return {217.0f / 255, 173.0f / 255, 85.0f / 255, 1};
    }
    return {};
}

inline Color glowColor(EyeColorTheme theme) {
    switch (theme) {
    case EyeColorTheme::neonChartreuse: return {0.77f, 0.95f, 0.24f, 0.85f};
    case EyeColorTheme::siameseBlue: return {0.68f, 0.85f, 0.95f, 0.80f};
    case EyeColorTheme::warmAmber: return {0.98f, 0.74f, 0.20f, 0.85f};
    case EyeColorTheme::iceCyan: return {0.42f, 0.90f, 0.98f, 0.85f};
    case EyeColorTheme::referenceHazel: return {218.0f / 255, 178.0f / 255, 87.0f / 255, 0.85f};
    case EyeColorTheme::softAmber: return {217.0f / 255, 173.0f / 255, 85.0f / 255, 0.85f};
    }
    return {};
}

/// 偏好设置单例。读直接读字段；写一律走 setX(…)（对应 Swift 的 didSet，会存进 Defaults::standard()，键名不变）
class CatSettings {
public:
    static CatSettings& shared() {
        static CatSettings instance;
        return instance;
    }

    CatSettings(const CatSettings&) = delete;
    CatSettings& operator=(const CatSettings&) = delete;

    /// 离屏单猫预览等场景临时设为 false，避免改写本地 UserDefaults
    bool persistChanges = true;

    bool showKeyBadges = true;
    void setShowKeyBadges(bool value) {
        showKeyBadges = value;
        Defaults::standard().setBool("CoolCat.ShowKeyBadges", showKeyBadges);
    }
    bool showMouseBadges = true;
    void setShowMouseBadges(bool value) {
        showMouseBadges = value;
        Defaults::standard().setBool("CoolCat.ShowMouseBadges", showMouseBadges);
    }
    int shortcutTheme = 0;
    void setShortcutTheme(int value) {
        shortcutTheme = std::clamp(value,0,2);
        Defaults::standard().setNumber("CoolCat.ShortcutTheme",shortcutTheme);
    }
    int shortcutSide = 0;
    void setShortcutSide(int value) {
        shortcutSide = std::clamp(value,0,2);
        Defaults::standard().setNumber("CoolCat.ShortcutSide",shortcutSide);
    }
    int shortcutSize = 100;
    void setShortcutSize(int value) {
        shortcutSize = std::clamp(value,75,150);
        Defaults::standard().setNumber("CoolCat.ShortcutSize",shortcutSize);
    }
    int shortcutGap = 0;
    void setShortcutGap(int value) {
        shortcutGap = std::clamp(value,-24,180);
        Defaults::standard().setNumber("CoolCat.ShortcutGap",shortcutGap);
    }
    int shortcutLift = 0;
    void setShortcutLift(int value) {
        shortcutLift = std::clamp(value,-160,240);
        Defaults::standard().setNumber("CoolCat.ShortcutLift",shortcutLift);
    }
    bool showBreakerShortcut = true;
    void setShowBreakerShortcut(bool on) {
        showBreakerShortcut=on;
        Defaults::standard().setBool("CoolCat.ShowBreakerShortcut",on);
    }
    bool showNestShortcut = true, showShopShortcut = true;
    void setShowNestShortcut(bool on) {
        showNestShortcut=on;
        Defaults::standard().setBool("CoolCat.ShowNestShortcut",on);
    }
    void setShowShopShortcut(bool on) {
        showShopShortcut=on;
        Defaults::standard().setBool("CoolCat.ShowShopShortcut",on);
    }
    bool showToolsShortcut = true;
    void setShowToolsShortcut(bool on) {
        showToolsShortcut = on;
        Defaults::standard().setBool("CoolCat.ShowToolsShortcut", on);
    }
    bool showMailShortcut = true;
    void setShowMailShortcut(bool on) {
        showMailShortcut = on;
        Defaults::standard().setBool("CoolCat.ShowMailShortcut", on);
    }
    bool arenaGloveEffects = true;
    void setArenaGloveEffects(bool on) {
        arenaGloveEffects = on;
        Defaults::standard().setBool("CoolCat.ArenaGloveEffects", on);
    }
    bool showArenaShortcut = true;
    void setShowArenaShortcut(bool on) {
        showArenaShortcut = on;
        Defaults::standard().setBool("CoolCat.ShowArenaShortcut", on);
    }
    bool showVisitShortcut = true;
    void setShowVisitShortcut(bool on) {
        showVisitShortcut = on;
        Defaults::standard().setBool("CoolCat.ShowVisitShortcut", on);
    }
    bool showKeyLegends = true;
    void setShowKeyLegends(bool value) {
        showKeyLegends = value;
        Defaults::standard().setBool("CoolCat.ShowKeyLegends", showKeyLegends);
    }
    bool footEasterEgg = true;
    void setFootEasterEgg(bool value) {
        footEasterEgg = value;
        Defaults::standard().setBool("CoolCat.FootEasterEgg", footEasterEgg);
    }
    bool petInteraction = true;
    void setPetInteraction(bool value) {
        petInteraction = value;
        Defaults::standard().setBool("CoolCat.PetInteraction", petInteraction);
    }
    bool fullClickThrough = false;
    void setFullClickThrough(bool value) {
        fullClickThrough = value;
        Defaults::standard().setBool("CoolCat.FullClickThrough", fullClickThrough);
    }
    bool fullScreenOverlay = true;
    void setFullScreenOverlay(bool value) {
        fullScreenOverlay = value;
        Defaults::standard().setBool("CoolCat.FullScreenOverlay", fullScreenOverlay);
    }
    float scale = 1.0f;
    void setScale(float value) {
        scale = value;
        if (persistChanges) Defaults::standard().setNumber("CoolCat.Scale", static_cast<double>(scale));
    }
    CatCoatTheme coatTheme = CatCoatTheme::classicBlack;
    void setCoatTheme(CatCoatTheme value) {
        coatTheme = value;
        if (persistChanges) Defaults::standard().setString("CoolCat.CoatTheme", rawValue(coatTheme));
    }
    KeyboardTheme keyboardTheme = KeyboardTheme::classicMilk;
    void setKeyboardTheme(KeyboardTheme value) {
        keyboardTheme = value;
        if (persistChanges) Defaults::standard().setString("CoolCat.KeyboardTheme", rawValue(keyboardTheme));
    }
    EyeColorTheme eyeTheme = EyeColorTheme::neonChartreuse;
    void setEyeTheme(EyeColorTheme value) {
        eyeTheme = value;
        if (persistChanges) Defaults::standard().setString("CoolCat.EyeTheme", rawValue(eyeTheme));
    }
    /// 听歌时戴耳机 + 跟节拍摇头
    bool musicHeadphones = true;
    void setMusicHeadphones(bool value) {
        musicHeadphones = value;
        Defaults::standard().setBool("CoolCat.MusicHeadphones", musicHeadphones);
    }
    /// 非音乐 App（浏览器视频、游戏等）出声时也戴耳机
    bool headphonesForAnyAudio = false;
    void setHeadphonesForAnyAudio(bool value) {
        headphonesForAnyAudio = value;
        Defaults::standard().setBool("CoolCat.HeadphonesForAnyAudio", headphonesForAnyAudio);
    }
    /// 切歌时头顶冒出歌名气泡
    bool showTrackBubble = true;
    void setShowTrackBubble(bool value) {
        showTrackBubble = value;
        Defaults::standard().setBool("CoolCat.ShowTrackBubble", showTrackBubble);
    }
    /// 听歌时猫身后的竖直频谱墙
    bool musicVisualizer = true;
    void setMusicVisualizer(bool value) {
        musicVisualizer = value;
        Defaults::standard().setBool("CoolCat.MusicVisualizer", musicVisualizer);
    }
    /// 频谱/节拍跟随真实音频（需要「录制系统音频」授权）；关掉则用模拟节拍
    bool realAudioAnalysis = true;
    void setRealAudioAnalysis(bool value) {
        realAudioAnalysis = value;
        Defaults::standard().setBool("CoolCat.RealAudioAnalysis", realAudioAnalysis);
    }
    /// 听歌且没在打字时跳舞
    bool musicDance = true;
    void setMusicDance(bool value) {
        musicDance = value;
        Defaults::standard().setBool("CoolCat.MusicDance", musicDance);
    }
    /// 空闲时随机小动作（打哈欠、伸懒腰、踩奶……）
    bool idleAnimations = true;
    void setIdleAnimations(bool value) {
        idleAnimations = value;
        Defaults::standard().setBool("CoolCat.IdleAnimations", idleAnimations);
    }
    /// 光标在小猫身边晃时盯上、蓄力、出爪拍
    bool cursorPlay = true;
    void setCursorPlay(bool value) {
        cursorPlay = value;
        Defaults::standard().setBool("CoolCat.CursorPlay", cursorPlay);
    }
    /// 举牌提醒：Claude Code / Codex 等你批准时，小猫跑到你正在看的窗口上举牌
    bool agentSign = true;
    void setAgentSign(bool value) {
        agentSign = value;
        Defaults::standard().setBool("CoolCat.AgentSign", agentSign);
    }
    /// 把东西推下桌：漫游时偶尔叼走桌上的小东西，到窗口边上一下下拨下去
    bool knockThings = true;
    void setKnockThings(bool value) {
        knockThings = value;
        Defaults::standard().setBool("CoolCat.KnockThings", knockThings);
    }
    /// 满屏漫游：闲着时下座位溜达，一打字就跑回来
    bool roaming = true;
    void setRoaming(bool value) {
        roaming = value;
        Defaults::standard().setBool("CoolCat.Roaming", roaming);
    }
    /// 专注模式：小猫守在键盘前，不自己出门溜达、串门、陪客人玩、跑去举牌；你叫它做的事（踢文件、番茄钟、去串门）照常
    bool focusMode = false;
    void setFocusMode(bool value) {
        focusMode = value;
        Defaults::standard().setBool("CoolCat.FocusMode", focusMode);
    }
    /// 菜单、设置里专注模式的说明
    static inline const std::string focusModeHint =
        std::string("小猫守在键盘前：不自己出门溜达、串门、陪客人玩，agent 等你批准时在键盘前挥爪") +
        "（陪番茄钟时照常醒来去举牌）；你叫它做的事（番茄钟、踢文件、去串门）照常";
    /// 正在用的自定义宠物（PetLibrary 里的 id）；nil = 内置猫
    std::optional<std::string> customPetID;
    void setCustomPetID(const std::optional<std::string>& value) {
        customPetID = value;
        if (persistChanges) {
            // UserDefaults.set(nil, forKey:) 等于删掉这个键
            if (customPetID) {
                Defaults::standard().setString("CoolCat.CustomPetID", *customPetID);
            } else {
                Defaults::standard().remove("CoolCat.CustomPetID");
            }
        }
    }
    /// 你给小猫取的名字（空 = 没取，用品种名）。串门时顶在头上，同事看得到
    std::string catName;
    void setCatName(const std::string& value) {
        catName = value;
        if (persistChanges) Defaults::standard().setString("CoolCat.CatName", catName);
    }
    /// 串门：和局域网里同事的小猫互相串门（默认开；小猫自己决定去谁家，不用谁点同意；第一次会弹「本地网络」授权）
    bool visits = true;
    void setVisits(bool value) {
        visits = value;
        Defaults::standard().setBool("CoolCat.Visits", visits);
    }
    /// 串门常用带话（手动串门或回话时可选 / 随机抽一句）
    std::vector<std::string> visitNotes;
    void setVisitNotes(const std::vector<std::string>& value) {
        visitNotes = value;
        Defaults::standard().setString("CoolCat.VisitNotes", catphysics_detail::encodeStringArray(visitNotes));
    }
    /// 小猫自己溜达出门串门时，随机从常用带话里挑一句带过去
    bool autoVisitRandomNote = false;
    void setAutoVisitRandomNote(bool value) {
        autoVisitRandomNote = value;
        Defaults::standard().setBool("CoolCat.AutoVisitRandomNote", autoVisitRandomNote);
    }
    /// 串门的门：开门 / 关门（不让同事的猫来，对方菜单里显示「关门了」）/ 不合群（关门，自家猫也不出门）
    VisitDoorMode visitDoorMode = VisitDoorMode::open;
    void setVisitDoorMode(VisitDoorMode value) {
        visitDoorMode = value;
        Defaults::standard().setString("CoolCat.VisitDoorMode", rawValue(visitDoorMode));
    }
    /// 收到普通带话时的默认展示样式（对方未指定或老版本带话时使用）
    VisitNoteStyle visitNoteDefaultStyle = VisitNoteStyle::envelope;
    void setVisitNoteDefaultStyle(VisitNoteStyle value) {
        visitNoteDefaultStyle = value;
        Defaults::standard().setString("CoolCat.VisitNoteDefaultStyle", rawValue(visitNoteDefaultStyle));
    }
    /// 机械飞爪解锁了没（默认藏着：按住 Ctrl+Shift（macOS 是 ⌘⇧）连按 5 下 O 打开 / 再藏起来）。
    /// 只管自己菜单里有没有「🦾 机械飞爪」，被同事抓不受影响
    bool clawUnlocked = false;
    void setClawUnlocked(bool value) {
        clawUnlocked = value;
        Defaults::standard().setBool("CoolCat.ClawUnlocked", clawUnlocked);
    }
    /// 亲密度解锁的装扮
    CatAccessory accessory = CatAccessory::none;
    void setAccessory(CatAccessory value) {
        accessory = value;
        if (persistChanges) Defaults::standard().setString("CoolCat.Accessory", rawValue(accessory));
    }
    /// 节日装扮：12 月戴圣诞帽、送圣诞礼物，冬天下小雪
    bool holidayDecor = true;
    void setHolidayDecor(bool value) {
        holidayDecor = value;
        Defaults::standard().setBool("CoolCat.HolidayDecor", holidayDecor);
    }
    /// 生活陪伴：深夜睡帽、早晨咖啡、低电量/插电、久坐喝水
    bool lifeNight = true;
    void setLifeNight(bool value) {
        lifeNight = value;
        Defaults::standard().setBool("CoolCat.LifeNight", lifeNight);
    }
    bool lifeMorning = true;
    void setLifeMorning(bool value) {
        lifeMorning = value;
        Defaults::standard().setBool("CoolCat.LifeMorning", lifeMorning);
    }
    bool lifeBattery = true;
    void setLifeBattery(bool value) {
        lifeBattery = value;
        Defaults::standard().setBool("CoolCat.LifeBattery", lifeBattery);
    }
    bool lifeWorkBreak = true;
    void setLifeWorkBreak(bool value) {
        lifeWorkBreak = value;
        Defaults::standard().setBool("CoolCat.LifeWorkBreak", lifeWorkBreak);
    }
    /// 键盘习惯小反应：⌫ 冒汗 / ⌘S 盖章 / 截图比耶 / KPM 破纪录戴皇冠
    bool keyHabitReactions = true;
    void setKeyHabitReactions(bool value) {
        keyHabitReactions = value;
        Defaults::standard().setBool("CoolCat.KeyHabitReactions", keyHabitReactions);
    }
    /// 开会时戴耳麦、开摄像头时整理仪容
    bool meetingMode = true;
    void setMeetingMode(bool value) {
        meetingMode = value;
        Defaults::standard().setBool("CoolCat.MeetingMode", meetingMode);
    }
    /// 开麦时打字太猛，小猫"嘘"你
    bool keyboardNoiseReminder = true;
    void setKeyboardNoiseReminder(bool value) {
        keyboardNoiseReminder = value;
        Defaults::standard().setBool("CoolCat.KeyboardNoiseReminder", keyboardNoiseReminder);
    }
    /// 是否展示 Claude Code 状态（hook 装没装由 ClaudeHookInstaller 判断）
    bool claudeIntegration = true;
    void setClaudeIntegration(bool value) {
        claudeIntegration = value;
        Defaults::standard().setBool("CoolCat.ClaudeIntegration", claudeIntegration);
    }
    /// 是否展示 Codex 状态（与 Claude Code 共用气泡和动作）
    bool codexIntegration = true;
    void setCodexIntegration(bool value) {
        codexIntegration = value;
        Defaults::standard().setBool("CoolCat.CodexIntegration", codexIntegration);
    }
    /// 是否展示 Antigravity 状态（与 Claude Code 共用气泡和动作）
    bool agyIntegration = true;
    void setAgyIntegration(bool value) {
        agyIntegration = value;
        Defaults::standard().setBool("CoolCat.AgyIntegration", agyIntegration);
    }

    /// 打开了状态展示的助手
    std::unordered_set<CodingAgent> enabledAgents() const {
        std::unordered_set<CodingAgent> agents;
        if (claudeIntegration) agents.insert(CodingAgent::claude);
        if (codexIntegration) agents.insert(CodingAgent::codex);
        if (agyIntegration) agents.insert(CodingAgent::agy);
        return agents;
    }

    bool isIntegrationEnabled(CodingAgent agent) const {
        switch (agent) {
        case CodingAgent::claude: return claudeIntegration;
        case CodingAgent::codex: return codexIntegration;
        case CodingAgent::agy: return agyIntegration;
        }
        return false;
    }

    void setIntegration(CodingAgent agent, bool enabled) {
        switch (agent) {
        case CodingAgent::claude: setClaudeIntegration(enabled); break;
        case CodingAgent::codex: setCodexIntegration(enabled); break;
        case CodingAgent::agy: setAgyIntegration(enabled); break;
        }
    }

private:
    // 和 Swift 的 init 一样：直接给字段赋值，不触发 setter（不回写偏好）
    CatSettings() {
        DefaultsStore& d = Defaults::standard();
        showKeyBadges = d.boolean("CoolCat.ShowKeyBadges").value_or(true);
        showMouseBadges = d.boolean("CoolCat.ShowMouseBadges").value_or(true);
        shortcutTheme = static_cast<int>(std::clamp(d.number("CoolCat.ShortcutTheme").value_or(0),0.0,2.0));
        shortcutSide = static_cast<int>(std::clamp(d.number("CoolCat.ShortcutSide").value_or(0),0.0,2.0));
        shortcutSize = static_cast<int>(std::clamp(d.number("CoolCat.ShortcutSize").value_or(100),75.0,150.0));
        shortcutGap = static_cast<int>(std::clamp(d.number("CoolCat.ShortcutGap").value_or(0),-24.0,180.0));
        shortcutLift = static_cast<int>(std::clamp(d.number("CoolCat.ShortcutLift").value_or(0),-160.0,240.0));
        showNestShortcut = d.boolean("CoolCat.ShowNestShortcut").value_or(true);
        showBreakerShortcut = d.boolean("CoolCat.ShowBreakerShortcut").value_or(true);
        showShopShortcut = d.boolean("CoolCat.ShowShopShortcut").value_or(true);
        showToolsShortcut = d.boolean("CoolCat.ShowToolsShortcut").value_or(true);
        showMailShortcut = d.boolean("CoolCat.ShowMailShortcut").value_or(true);
        arenaGloveEffects = d.boolean("CoolCat.ArenaGloveEffects").value_or(true);
        showArenaShortcut = d.boolean("CoolCat.ShowArenaShortcut").value_or(true);
        showVisitShortcut = d.boolean("CoolCat.ShowVisitShortcut").value_or(true);
        showKeyLegends = d.boolean("CoolCat.ShowKeyLegends").value_or(true);
        footEasterEgg = d.boolean("CoolCat.FootEasterEgg").value_or(true);
        petInteraction = d.boolean("CoolCat.PetInteraction").value_or(true);
        fullClickThrough = d.boolean("CoolCat.FullClickThrough").value_or(false);
        fullScreenOverlay = d.boolean("CoolCat.FullScreenOverlay").value_or(true);
        const double savedScale = d.number("CoolCat.Scale").value_or(0);
        scale = savedScale > 0.3 ? static_cast<float>(savedScale) : 1.0f;
        coatTheme = CatCoatThemeFromRaw(d.string("CoolCat.CoatTheme").value_or("")).value_or(CatCoatTheme::classicBlack);
        keyboardTheme =
            KeyboardThemeFromRaw(d.string("CoolCat.KeyboardTheme").value_or("")).value_or(KeyboardTheme::classicMilk);
        const std::string savedEye = d.string("CoolCat.EyeTheme").value_or("");
        eyeTheme = EyeColorThemeSaved(savedEye);
        musicHeadphones = d.boolean("CoolCat.MusicHeadphones").value_or(true);
        // 默认关：飞书、微信、浏览器这类 App 不出声也常占着声音通道，开着会误戴耳机
        headphonesForAnyAudio = d.boolean("CoolCat.HeadphonesForAnyAudio").value_or(false);
        showTrackBubble = d.boolean("CoolCat.ShowTrackBubble").value_or(true);
        claudeIntegration = d.boolean("CoolCat.ClaudeIntegration").value_or(true);
        codexIntegration = d.boolean("CoolCat.CodexIntegration").value_or(true);
        agyIntegration = d.boolean("CoolCat.AgyIntegration").value_or(true);
        meetingMode = d.boolean("CoolCat.MeetingMode").value_or(true);
        keyHabitReactions = d.boolean("CoolCat.KeyHabitReactions").value_or(true);
        lifeNight = d.boolean("CoolCat.LifeNight").value_or(true);
        holidayDecor = d.boolean("CoolCat.HolidayDecor").value_or(true);
        cursorPlay = d.boolean("CoolCat.CursorPlay").value_or(true);
        agentSign = d.boolean("CoolCat.AgentSign").value_or(true);
        knockThings = d.boolean("CoolCat.KnockThings").value_or(true);
        accessory = CatAccessoryFromRaw(d.string("CoolCat.Accessory").value_or("")).value_or(CatAccessory::none);
        customPetID = d.string("CoolCat.CustomPetID");
        catName = d.string("CoolCat.CatName").value_or("");
        visits = d.boolean("CoolCat.Visits").value_or(true);
        std::optional<std::vector<std::string>> savedNotes;
        if (auto raw = d.string("CoolCat.VisitNotes")) savedNotes = catphysics_detail::decodeStringArray(*raw);
        visitNotes = savedNotes ? *savedNotes : VisitLetter::defaultPresets;
        autoVisitRandomNote = d.boolean("CoolCat.AutoVisitRandomNote").value_or(false);
        // 旧版只有「关门模式」开关：没存过三档时照它来
        std::optional<VisitDoorMode> savedDoor;
        if (auto raw = d.string("CoolCat.VisitDoorMode")) savedDoor = VisitDoorModeFromRaw(*raw);
        visitDoorMode = savedDoor ? *savedDoor
                                  : (d.boolean("CoolCat.VisitClosedDoor").value_or(false) ? VisitDoorMode::closed
                                                                                          : VisitDoorMode::open);
        std::optional<VisitNoteStyle> savedStyle;
        if (auto raw = d.string("CoolCat.VisitNoteDefaultStyle")) savedStyle = VisitNoteStyleFromRaw(*raw);
        visitNoteDefaultStyle = savedStyle.value_or(VisitNoteStyle::envelope);
        clawUnlocked = d.boolean("CoolCat.ClawUnlocked").value_or(false);
        roaming = d.boolean("CoolCat.Roaming").value_or(true);
        focusMode = d.boolean("CoolCat.FocusMode").value_or(false);
        lifeMorning = d.boolean("CoolCat.LifeMorning").value_or(true);
        lifeBattery = d.boolean("CoolCat.LifeBattery").value_or(true);
        lifeWorkBreak = d.boolean("CoolCat.LifeWorkBreak").value_or(true);
        musicVisualizer = d.boolean("CoolCat.MusicVisualizer").value_or(true);
        realAudioAnalysis = d.boolean("CoolCat.RealAudioAnalysis").value_or(true);
        musicDance = d.boolean("CoolCat.MusicDance").value_or(true);
        idleAnimations = d.boolean("CoolCat.IdleAnimations").value_or(true);
        keyboardNoiseReminder = d.boolean("CoolCat.KeyboardNoiseReminder").value_or(true);
    }
};

// MARK: - Spring Primitives

struct Spring1D {
    float value;
    float velocity = 0;
    float target;

    explicit Spring1D(float initial) : value(initial), target(initial) {}

    void step(float dt, float stiffness = 260, float damping = 22) {
        const float force = (target - value) * stiffness;
        const float damp = velocity * damping;
        velocity += (force - damp) * dt;
        value += velocity * dt;
    }
};

struct Spring2D {
    Spring1D x;
    Spring1D y;

    explicit Spring2D(Pt pt) : x(pt.x), y(pt.y) {}

    Pt point() const { return {x.value, y.value}; }
    /// Swift 的 target { get set }
    Pt target() const { return {x.target, y.target}; }
    void setTarget(Pt newValue) {
        x.target = newValue.x;
        y.target = newValue.y;
    }

    void step(float dt, float stiffness = 340, float damping = 25) {
        x.step(dt, stiffness, damping);
        y.step(dt, stiffness, damping);
    }
};

// MARK: - Particles

struct FloatingKeycap {
    int id;
    std::string label;
    Pt position;
    Pt velocity;
    float age = 0;
    /// Swift 里是 let 常量；C++ 不加 const，好让 vector 能挪动元素
    float lifetime = 1.25f;
    float rotation = 0;
};

/// 聚合体，字段顺序同 Swift 的逐一成员构造器：position, velocity, age, lifetime, isSleepZ, noteGlyph, noteHue, gravity, spin
struct PurrSparkle {
    Pt position;
    Pt velocity;
    float age = 0;
    float lifetime = 0.9f;
    bool isSleepZ = false;
    /// 非 nil 时绘制为音符（♪ ♫ ♬），颜色取 noteHue
    std::optional<std::string> noteGlyph = std::nullopt;
    float noteHue = 0;
    /// 彩带等需要下落的粒子
    float gravity = 0;
    float spin = 0;
};

/// CGVector
struct Vector2 {
    float dx = 0;
    float dy = 0;
};

struct ScriptedFrameInput {
    double now = 0;
    std::unordered_set<PhysicalKey> activeKeys;
    std::vector<PhysicalKey> orderedKeys;
    Pt mouseScreenPos;
    Vector2 mouseVelocity;
    bool leftMouseDown = false;
    bool rightMouseDown = false;
    double lastMouseMoveTime = 0;
    double lastMouseClickTime = 0;
    double lastKeyActivityTime = 0;
};

struct Toast {
    enum class Style { track, meeting, camera, habit, bond, visit };
    static constexpr float duration = 4.5f;
    std::string text;
    Style style;
    float age = 0;
};

// MARK: - Input Engine（平台接口）

/// Swift 的 InputEngine.shared（全局键鼠状态）里 CatPhysics 用到的部分。macOS 版靠 CGEventTap / IOHID；
/// Windows 实现放 win/（低级键鼠钩子 + Raw Input），启动时 InputEngine::install 装上。
/// 没装时是一个什么都没按的空实现（离屏预览、测试）。
/// 坐标约定同 macOS：lastMouseLocation 是 y 轴朝上的全局屏幕坐标，mouseVelocity 也是（dy > 0 = 往上）
class InputEngine {
public:
    virtual ~InputEngine() = default;
    virtual const std::unordered_set<PhysicalKey>& activeKeys() const = 0;
    virtual const std::vector<PhysicalKey>& pressedOrder() const = 0;
    virtual bool leftMouseDown() const = 0;
    virtual bool rightMouseDown() const = 0;
    virtual double lastMouseMoveTime() const = 0;
    virtual double lastMouseClickTime() const = 0;
    virtual double lastKeyActivityTime() const = 0;
    virtual Pt lastMouseLocation() const = 0;
    virtual Vector2 mouseVelocity() const = 0;
    /// 最近 10 秒的按键数 × 6
    virtual int currentKPM() const = 0;
    /// 每帧读一次光标位置、算速度（Swift 的 pollMouse(dt:)）
    virtual void pollMouse(float dt) = 0;

    static InputEngine& shared() { return *slot(); }
    static void install(std::unique_ptr<InputEngine> engine) { slot() = std::move(engine); }

private:
    class Null;
    static std::unique_ptr<InputEngine>& slot();
};

class InputEngine::Null final : public InputEngine {
public:
    const std::unordered_set<PhysicalKey>& activeKeys() const override { return keys_; }
    const std::vector<PhysicalKey>& pressedOrder() const override { return order_; }
    bool leftMouseDown() const override { return false; }
    bool rightMouseDown() const override { return false; }
    double lastMouseMoveTime() const override { return 0; }
    double lastMouseClickTime() const override { return 0; }
    double lastKeyActivityTime() const override { return 0; }
    Pt lastMouseLocation() const override { return {}; }
    Vector2 mouseVelocity() const override { return {}; }
    int currentKPM() const override { return 0; }
    void pollMouse(float) override {}

private:
    std::unordered_set<PhysicalKey> keys_;
    std::vector<PhysicalKey> order_;
};

inline std::unique_ptr<InputEngine>& InputEngine::slot() {
    static std::unique_ptr<InputEngine> engine = std::make_unique<InputEngine::Null>();
    return engine;
}

// MARK: - Hit Test（从 CatRenderer.swift 搬来）

class CatPhysics;

/// CatRenderer.swift 的 CatHitZone：CatPhysics.step 要用 hitTest，而 CatRenderer.hpp include 本文件，所以定义放这里
enum class CatHitZone {
    none,
    head,
    body,
    permissionPill,
};

/// CatRenderer.permissionPillRect
constexpr Rect catPermissionPillRect{92, 294, 176, 22};

/// CatRenderer.hitTest(point:physics:showPermissionPill:)；定义在 CatPhysics 之后。CatRenderer::hitTest 转调它
inline CatHitZone catHitTest(Pt p, const CatPhysics& physics, bool showPermissionPill);

// MARK: - Cat Physics & Procedural Animation State

class CatPhysics {
public:
    std::function<void(BondSource)> onBondEvent;
    CatPhysics() = default;
    CatPhysics(const CatPhysics&) = delete;
    CatPhysics& operator=(const CatPhysics&) = delete;

    // Logical canvas dimensions
    static constexpr Size canvasSize{360, 320};

    // Rest positions
    static constexpr Pt seatAnchor{184, 226};
    static constexpr Pt leftPawRest{164, 235};
    static constexpr Pt rightPawRest{204, 235};
    static constexpr Pt hindFootRest{214, 234};
    static constexpr Pt mouseBaseCenter{78, 258};

    // Springs
    Spring2D leftPaw{leftPawRest};
    Spring2D rightPaw{rightPawRest};
    Spring2D hindFoot{hindFootRest};
    Spring1D hindFootActive{0};  // 0 = tucked, 1 = kicking 3rd key

    Spring1D bodyShiftX{0};
    Spring1D bodyTilt{0};  // radians
    Spring1D bodySquash{1.0f};
    Spring1D headTilt{0};     // radians (roll)
    Spring1D headYaw{0};      // -1 (turn left) ... +1 (turn right)
    Spring1D headPitch{0};    // -1 (look up)   ... +1 (look down)
    Spring1D headOffsetY{0};
    Spring1D earFold{0};  // 0 = alert, 1 = relaxed petting ears
    Spring1D earTwitch{0};

    Spring2D eyeGaze{Pt{}};  // normalized [-1..1, -1..1]
    Spring1D pupilScale{1.0f};
    Spring1D huntIntensity{0};  // 0 = normal slit pupils, 1 = full hunting crouch + big round boba pupils!
    Spring2D mouseOffset{Pt{}};
    Spring1D mousePressLeft{0};
    Spring1D mousePressRight{0};

    // Paw mode flags (for crisp outline & posture rendering)
    bool leftPawOnMouse = false;
    float mouseReach = 0;
    bool leftPawTyping = false;
    bool rightPawTyping = false;

    // Keycap glow & press depths
    std::unordered_map<PhysicalKey, float> keyGlow;
    std::vector<FloatingKeycap> floatingKeycaps;
    std::vector<PurrSparkle> sparkles;

private:
    int nextBadgeID = 1;
    int badgeCascadeIndex = 0;
    double lastBadgeTime = 0;

public:
    // Time & blink
    // 一直累加的时钟用 double（Swift 的 CGFloat 本来就是双精度）：float 开机几天后精度不够，动画会越跑越快
    double time = 0;
    // 一直累加的时钟用 double（Swift 的 CGFloat 本来就是双精度）：float 开机几天后精度不够，动画会越跑越快
    double tailPhase = 0;

private:
    float nextBlinkTime = 3.2f;
    float blinkProgress = 0;  // 0 = open, 1 = closed
    bool isBlinking = false;
    float blinkTimer = 0;

public:
    // Petting state
    float petHeadIntensity = 0;  // 0..1 -> happy closed lime lines
    float petBodyIntensity = 0;  // 0..1 -> blissful half-squint
    int totalPetSessions = static_cast<int>(Defaults::standard().number("CoolCat.PetCount").value_or(0));

private:
    float petStrokeAccumulator = 0;
    double lastPetTime = 0;
    bool isCurrentlyPetting = false;
    Pt petCursorCanvasPos{};
    float petSparkleCooldown = 0;

public:
    // Music / headphones state
    /// 0 = 没戴耳机, 1 = 戴好；弹簧带一点过冲，戴上时会"啪"地弹一下
    Spring1D headphonesOn{0};
    /// 是否在听歌（由 MusicMonitor 驱动）
    bool isListening = false;
    /// true = 音乐播放器；false = 其他声音（只戴耳机，不冒音符）
    bool isListeningToMusicApp = false;
    /// 节拍相位（弧度，每拍 2π）
    // 一直累加的时钟用 double（Swift 的 CGFloat 本来就是双精度）：float 开机几天后精度不够，动画会越跑越快
    double beatPhase = 0;
    float beatsPerMinute = 108;
    /// 0..1 闭眼陶醉程度：听歌且一段时间没操作时上升
    float musicVibe = 0;

private:
    int lastNoteBeat = -1;

public:
    /// 头顶的提示气泡（歌名 / 会议提醒）
    std::optional<Toast> toast;

    /// 每拍开头的冲击包络（0..1），用于点头、爪子打拍子
    float beatPulse() const {
        const float local = std::fmod(beatPhase, 2 * kPi) / (2 * kPi);
        return std::pow(std::max(0.0f, 1 - local * 2.2f), 2.0f);
    }

private:
    // 跳舞 & 空闲小动作（姿态由导演给出，这里叠加到弹簧目标上）
    DanceDirector dance;
    IdleDirector idle;

public:
    /// 本帧的姿态叠加
    PoseOverlay overlay = PoseOverlay::none;
    /// 0..1 跳舞程度（平滑进出）
    float danceAmount = 0;
    std::optional<DanceMove> currentDanceMove;
    std::optional<IdleAction> currentIdleAction;
    float idleProgress() const { return currentIdleAction ? idle.age / duration(*currentIdleAction) : 0; }
    struct DeskTap {
        PhysicalKey key;
        double started = -10;
        void press(PhysicalKey next, double t) {
            if (t < started || t-started >= 0.095) { key=next; started=t; }
        }
    };
    DeskTap leftTap{PhysicalKey::j}, rightTap{PhysicalKey::f};
    std::optional<PhysicalKey> vectorFootKey;
    bool vectorStroke = false;
    mutable std::shared_ptr<void> vectorState;
    mutable Pt vectorHead{152,123};
    Pt vectorCursor() const { return petCursorCanvasPos; }
    bool vectorNuzzle() const { return nuzzleHold > 0.8f; }
    bool vectorSwatLeft() const { return play.swat && play.swat->side == PawSide::left; }
    double nuzzleStart = -10;
    double siameseLastBusy = 0;
    bool wasNuzzling = false;
    /// 预览/调试：允许在没有真实空闲时长的情况下做空闲动作
    bool debugAllowIdle = false;
    /// 0..1 张嘴（唱歌 / 打哈欠 / 舔爪）
    Spring1D mouthOpen{0};
    /// 尾巴摆幅倍数
    float tailAmplitude = 1;

    // 音频频谱
    AudioSpectrumSnapshot audio;

private:
    /// 真实流逝时间（不被 1/25 秒钳制），节拍时钟和延迟队列用它
    // 一直累加的时钟用 double（Swift 的 CGFloat 本来就是双精度）：float 开机几天后精度不够，动画会越跑越快
    double audioClock = 0;
    /// 上一次 step 的墙钟时间（CACurrentMediaTime），跟拍校准时把节拍外推到按键那一刻
    double lastStepClock = 0;
    /// 按输出延迟回放用的快照历史（time, snapshot）
    struct AudioHistoryEntry {
        double time;
        AudioSpectrumSnapshot snapshot;
    };
    std::vector<AudioHistoryEntry> audioHistory;
    int lastAudioBeatSerial = 0;
    /// 相位估计出现大跳变的起始时刻（用于迟滞）
    std::optional<float> phaseJumpSince;

public:
    /// 刚检测到真实鼓点的冲击（1 → 0）
    float beatKick = 0;

private:
    float lastLiveBeatTime = -10;

public:
    /// 显示用的频段（真实音频或模拟），已平滑
    std::vector<float> spectrum = std::vector<float>(static_cast<size_t>(AudioSpectrumSnapshot::bandCount), 0.0f);
    /// 每个频段的峰值帽：跟到最高点，再缓慢下落
    std::vector<float> spectrumPeaks = std::vector<float>(static_cast<size_t>(AudioSpectrumSnapshot::bandCount), 0.0f);
    Spring1D spectrumVisibility{0};
    /// 0..1 当前音乐能量（响度）
    float musicEnergy = 0.6f;
    /// 0..1 歌曲能量感（舒缓 ↔ 激烈），决定舞步风格、弹簧软硬、尾巴和音符的节奏
    float musicArousal = 0.6f;
    /// 预览/调试：强制能量感
    std::optional<float> debugArousal;
    /// 0..1 节奏强度（鼓点网格有多清晰），强时多点头、不出舒缓摇晃
    float musicRhythm = 0.5f;
    /// 预览/调试：强制节奏强度
    std::optional<float> debugRhythm;
    /// 播放器此刻没出声（未防抖）：模拟节拍模式下用它让柱子立刻停下
    bool outputSilentHint = false;

private:
    /// 安静持续的时间；超过 0.4 秒视为"没声音了"：柱子归零、停止跳舞和点头
    float quietTime = 0;

public:
    bool isAudioQuiet = false;
    /// 节拍是否锁在真实鼓点上（否则是按 BPM 自由走）
    bool isBeatLocked() const { return time - lastLiveBeatTime < 3; }

private:
    // 逗猫 & 喂食
    PlayDirector play;

public:
    float playStalk = 0;
    float playWiggle = 0;
    /// Swift 返回的具名元组 (paw:, extension:)
    struct SwatStreak {
        Pt paw;
        float extension;
    };
    /// 出爪中：哪只爪、伸展程度（给渲染画速度线）
    std::optional<SwatStreak> swatStreak() const {
        if (!play.swat) return std::nullopt;
        const auto& s = *play.swat;
        const Pt paw = s.side == PawSide::left ? leftPaw.point() : rightPaw.point();
        return SwatStreak{paw, play.extension_()};
    }

private:
    std::optional<Pt> lastCursorCanvas;

public:
    /// 预览/调试：直接指定光标在画布上的位置
    std::optional<Pt> debugCursorCanvas;
    bool debugPlayAvailable = false;
    int mealsToday() const { return AccountCombat::shared().fedToday().value_or(feedLog.count); }
    int64_t feedingAccount = -1;
    FeedLog feedLog{LifeCompanion::dayKey(now())};
    /// 非 nil = 正在吃小鱼干（已吃了几秒）
    std::optional<float> feedAge;
    /// 非 nil = 吃不下在摇头
    std::optional<float> feedRefuseAge;
    static constexpr float feedDuration = 4.2f;
    /// 已经啃掉几口（0...3）
    int fishBites = 0;

    // 满屏漫游
    /// 小猫出门溜达了（座位空着，侧身小猫在漫游窗口里）
    bool catAway = false;

    /// 这会儿该待在座位上：开会、Claude 在忙或等你、在跳舞、在睡觉、手里有东西、在吃鱼、在被摸……
    /// 正在做只能坐在座位上做的事（开会、听歌、吃东西、送礼物、被摸……）：手动「出发」也不出门，在外面也立刻回来。
    /// Claude / Codex 在干活不算：状态气泡留在键盘上方照样显示；睡觉也不算：出门前会被叫醒。
    bool prefersStayingHome() const { return stayHomeReason().has_value(); }

    /// 不能出门的原因（给设置里的「出发」按钮提示用）；nil = 可以出门
    std::optional<std::string> stayHomeReason() const {
        if (micActive || cameraActive) return std::string("在开会");
        // 放歌时戴着耳机守在键盘前跟着节奏摇，不出去玩；在外面的听到音乐就跑回来
        if (isEnjoyingMusic()) return std::string("在听歌");
        if (feedAge) return std::string("在吃小鱼干");
        if (gift) return std::string("在等你收礼物");
        if (heldProp) return std::string("手里拿着东西");
        if (nuzzle > 0.1f || petHeadIntensity > 0.1f || playStalk > 0.1f) return std::string("正在和你玩");
        if (shushTimer > 0 || groomTimer > 0) return std::string("在忙自己的事");
        if (danceAmount > 0.2f) return std::string("在跟着音乐摇摆");
        return std::nullopt;
    }

    /// 在听歌：音乐播放器在出声、戴着耳机（设置里关掉「听歌戴耳机」就不算）。
    /// 其他 App 出声（看视频等）只戴耳机，不算听歌：不守在键盘前、不出频谱墙、不跳舞
    bool isEnjoyingMusic() const { return wearsMusicHeadphones() && isListeningToMusicApp; }

    /// 戴听歌耳机：有 App 在出声；拿到了真实音频、却已经安静了 6 秒以上就摘掉
    /// （有的播放器暂停后、有的 App 不出声也一直占着声音通道）
    bool wearsMusicHeadphones() const {
        return isListening && CatSettings::shared().musicHeadphones && !(audio.isLive && quietTime > confirmedSilence);
    }

    /// 真实音频安静这么久：确认没在放东西
    static constexpr float confirmedSilence = 6;

    /// 在开会（麦克风 / 摄像头开着）：举牌提醒也不出门
    bool isInMeeting() const { return micActive || cameraActive; }

    /// Claude / Codex 在等你（批准权限、回复）：不自己出门；在外面溜达时一出现就跑回来提醒你
    bool agentNeedsYou() const { return claudeStatusIsWaiting(); }

    /// 手动「出发」被拦下时冒个提示，不然点了没反应
    void explainCannotRoam(const std::string& reason) {
        toast = Toast{"🐾 小猫" + reason + "，等会儿再出门", Toast::Style::habit};
    }

    /// 跳回座位：屁股一沉、脑袋一顿
    void landBackInSeat() {
        catAway = false;
        bodySquash.velocity -= 2.2f;
        headOffsetY.velocity += 90;
        sleepiness = 0;
    }

    // 亲密度
    BondLog bond{LifeCompanion::dayKey(now())};

private:
    /// 一起听歌累计秒数，每满 5 分钟记一次亲密度
    float musicBondSeconds = 0;

public:
    /// 0..1 光标停在头上时主动蹭（Lv2 起）
    float nuzzle = 0;

private:
    float nuzzleHold = 0;
    float nuzzleSide = 1;

public:
    /// 小猫送的礼物：推到键盘左上方的桌面上，光标碰一下就收下
    struct Gift {
        enum class Kind {
            mouseToy,
            yarn,
            flower,
            feather,
            /// 圣诞季：礼盒、拐杖糖
            present,
            candyCane,
        };
        static inline const std::vector<Kind> allCases = {Kind::mouseToy, Kind::yarn,    Kind::flower,
                                                          Kind::feather,  Kind::present, Kind::candyCane};
        static inline const std::vector<Kind> everyday = {Kind::mouseToy, Kind::yarn, Kind::flower, Kind::feather};
        static inline const std::vector<Kind> christmas = {Kind::present, Kind::candyCane};

        Kind kind;
        float age = 0;
        /// 非 nil = 已收下（收下后淡出的秒数）
        std::optional<float> acceptedAge;
    };
    std::optional<Gift> gift;
    static constexpr Pt giftRest{96, 226};
    static constexpr float giftLifetime = 40;
    /// 礼物离开爪子、滑到桌面停下的位置
    std::optional<Pt> giftPoint() const {
        if (!gift) return std::nullopt;
        const Gift& g = *gift;
        const Pt from{CatPhysics::seatAnchor.x + bodyShiftX.value - 24, 196};
        const float t = std::min(1.0f, g.age / 0.7f);
        const float e = 1 - std::pow(1 - t, 3.0f);
        // 推出去时贴着桌面滑，末尾轻轻一顿
        return Pt{from.x + (CatPhysics::giftRest.x - from.x) * e,
                  from.y + (CatPhysics::giftRest.y - from.y) * e - std::sin(t * kPi) * 10};
    }
    /// 推礼物的那只爪子：0..1
    float giftPush() const {
        if (!gift || gift->acceptedAge) return 0;
        const Gift& g = *gift;
        if (g.age < 0.7f) return std::sin(std::min(1.0f, g.age / 0.7f) * kPi * 0.5f);
        return std::max(0.0f, 1 - (g.age - 0.7f) / 0.35f);
    }

private:
    float giftCheckCooldown = 20;

public:
    /// 预览/调试：直接设置亲密度
    std::optional<BondLog> debugBond;
    BondLog bondForDisplay() const { return debugBond ? *debugBond : bond; }

    // 生活陪伴
    enum class HeldProp { coffee, milk, water };
    /// 0..1 戴睡帽（深夜）
    Spring1D nightCap{0};
    /// 帽尖的惯性：软弹簧追着头的歪斜/上下，差值就是帽尖"慢半拍"甩出去的量
    Spring1D capSway{0};
    Spring1D capBob{0};
    bool isNightTime = false;
    /// 0..1 低电量没精神
    float tiredness = 0;

private:
    float tirednessTarget = 0;

public:
    /// 电量小图标（低电量时一直显示，插电后显示几秒）
    std::optional<BatteryStatus> batteryBadge;
    /// 键盘下面常驻的战斗力 / 体力小条（App 每帧填；nullopt = 不画，预览和测试场景默认不画）
    std::optional<CombatBadge> combatBadge;

private:
    float batteryBadgeUntil = 0;
    std::optional<BatteryStatus> latestBattery;

public:
    std::optional<HeldProp> heldProp;

private:
    float propRemaining = 0;

public:
    float propAge = 0;
    /// 本帧爪子是否真的拿着道具（打字/跳舞时会先放下）
    bool isHoldingProp = false;
    /// 预览/演示：强制深夜、强制电池状态
    std::optional<bool> debugNight;
    std::optional<BatteryStatus> debugBattery;

    /// 正在抿一口（咖啡/水每 3.4 秒抿一次；奶瓶一直咕咚咕咚）
    bool isSipping() const {
        if (!heldProp) return false;
        switch (*heldProp) {
        case HeldProp::milk: return std::fmod(propAge, 1.6f) < 1.1f;
        case HeldProp::coffee:
        case HeldProp::water: {
            const float cycle = std::fmod(propAge, 3.4f);
            return cycle > 2.2f && cycle < 3.2f;
        }
        }
        return false;
    }

private:
    // 键盘习惯
    KeyHabitDetector habits;
    float kpmSampleCooldown = 0;

public:
    /// > 0 时额头冒汗（狂按退格）
    float sweatTimer = 0;
    static constexpr float sweatDuration = 2.8f;
    /// 非 nil 时在画"已保存"印章，值为已显示秒数
    std::optional<float> saveStampAge;
    static constexpr float saveStampDuration = 1.4f;
    /// > 0 时比耶（截图）
    float peaceTimer = 0;
    static constexpr float peaceDuration = 2.2f;
    /// 截图闪光，0..1 衰减
    float cameraFlash = 0;
    /// > 0 时头戴皇冠（KPM 破纪录）；crownPop 为戴上时的弹跳
    float crownTimer = 0;
    Spring1D crownPop{0};

    // 会议模式
    bool micActive = false;
    bool cameraActive = false;
    /// 0..1 耳麦麦克风杆从下往上转到嘴边
    Spring1D boomMic{0};
    /// > 0 时爪子捂嘴"嘘"
    float shushTimer = 0;

private:
    double shushCooldownUntil = 0;
    std::vector<double> meetingKeyTimes;
    float groomSparkleCooldown = 0;

public:
    /// > 0 时在整理仪容（舔爪子洗脸）
    float groomTimer = 0;
    static constexpr float groomDuration = 3.2f;

    // Claude Code 联动状态
    ClaudeStatus claudeStatus{};  // 默认构造 = .idle
    /// 最近一次非 idle 的状态：气泡淡出过程中继续显示它的文字
    ClaudeStatus claudeBubbleStatus{};
    /// 逐会话明细（项目名 / 动作 / 耗时）。只在非空时更新，气泡淡出时保留最后一份文字。写入走 setClaudeLines
    std::vector<ClaudeSessionLine> claudeLines;
    /// Swift 的 didSet：空列表且状态不活跃时保留旧值
    void setClaudeLines(const std::vector<ClaudeSessionLine>& value) {
        if (value.empty() && claudeStatus.isActive() == false) return;
        claudeLines = value;
    }
    /// 0..1 气泡显隐（弹簧，弹出时有一点过冲）
    Spring1D claudeBubble{0};
    float claudeStatusAge = 0;
    /// 1 → 0：任务完成后的庆祝余韵（闭眼笑）
    float celebration = 0;

    // Sleepy idle state
    float sleepiness = 0;  // 0 = awake, 1 = napping

private:
    float sleepZCooldown = 0;

    // Recent key memory so fast single taps linger visibly (~140ms)
    struct RecentKey {
        PhysicalKey key;
        double time;
    };
    std::optional<RecentKey> recentLeftKey;
    std::optional<RecentKey> recentRightKey;
    std::optional<Pt> lastTypedPoint;

public:
    // Computed eye closure (0 = wide open, 0.55 = half squint, 1 = fully closed)
    float effectiveEyeClosure() const {
        const float petClose = std::max(petHeadIntensity * 1.0f, petBodyIntensity * 0.62f);
        const float sleepClose = sleepiness * 0.92f;
        const float lifeClose = std::max(isHoldingProp && isSipping() ? 0.85f : 0.0f, tiredness * 0.45f);
        return std::min(1.0f,
                        std::max(blinkProgress,
                                 std::max(petClose, std::max(sleepClose, std::max(overlay.eyeClosure, lifeClose)))));
    }

    /// True when eyes should draw the signature glowing lime horizontal closed-eye lines
    bool isHappyClosedEyes() const {
        if (claudeStatus.kind == ClaudeStatus::Kind::waiting) return petHeadIntensity > 0.45f;
        if (feedAge && *feedAge > 0.9f) return true;  // 吧唧吧唧啃，眯眼享受
        return petHeadIntensity > 0.45f || musicVibe > 0.6f || celebration > 0.35f || groomTimer > 0.3f ||
               peaceTimer > 0.3f || overlay.eyeClosure > 0.6f || nuzzle > 0.5f;
    }

    bool isBlissfulSquint() const { return petBodyIntensity > 0.35f && !isHappyClosedEyes(); }

    // MARK: - Input Hooks

    void triggerKeyDown(PhysicalKey key, std::optional<double> timestamp = std::nullopt) {
        const double now = timestamp ? *timestamp : mediaTime();
        const PhysicalKey vk = visualKey(key);
        keyGlow[vk] = 1.0f;
        (prefersLeftPaw(key) ? leftTap : rightTap).press(key,time);
        nuzzleStart=-10;

        const Pt pt = KeyboardLayout::canvasPoint(vk);
        lastTypedPoint = pt;

        // Snap memory to the appropriate paw with lively bounce velocity
        const auto& active = InputEngine::shared().activeKeys();
        const bool leftHeld = std::any_of(active.begin(), active.end(), [](PhysicalKey k) { return prefersLeftPaw(k); });
        const bool rightHeld =
            std::any_of(active.begin(), active.end(), [](PhysicalKey k) { return !prefersLeftPaw(k); });

        if (prefersLeftPaw(key)) {
            recentLeftKey = RecentKey{vk, now};
            leftPaw.y.velocity -= 180;
        } else if (!rightHeld || !leftHeld) {
            recentRightKey = RecentKey{vk, now};
            rightPaw.y.velocity -= 180;
        } else {
            recentRightKey = RecentKey{vk, now};
            rightPaw.y.velocity -= 180;
        }

        // Expressive micro-reactions
        bodySquash.velocity -= 1.3f;
        earTwitch.velocity += (prefersLeftPaw(key) ? -3.8f : 3.8f);
        headTilt.velocity += (prefersLeftPaw(key) ? -1.4f : 1.4f);
        pupilScale.target = 1.16f;

        // Wake up immediately
        sleepiness = 0;
        checkKeyboardNoise(now);
        std::unordered_set<PhysicalKey> held = InputEngine::shared().activeKeys();
        held.insert(key);
        if (auto habit = habits.keyDown(key, held, now)) {
            react(*habit);
        }

        // Spawn floating keycap badge
        if (CatSettings::shared().showKeyBadges) {
            spawnFloatingKeycap(badgeLabel(key), pt, now);
        }
    }

    void triggerMouseClick(int button, bool isDown) {
        sleepiness = 0;
        if (isDown) {
            const double now = mediaTime();
            if (button == 0) {
                mousePressLeft.target = 1.0f;
                leftPaw.y.velocity += 130;
            } else {
                mousePressRight.target = 1.0f;
                leftPaw.y.velocity += 110;
            }
            pupilScale.target = 1.12f;
            earTwitch.velocity -= 2.2f;
            if (CatSettings::shared().showMouseBadges) {
                const std::string label = button == 0 ? "左键" : (button == 1 ? "右键" : "中键");
                const Pt pt{CatPhysics::mouseBaseCenter.x + mouseOffset.point().x,
                            CatPhysics::mouseBaseCenter.y + mouseOffset.point().y - 6};
                spawnFloatingKeycap(label, pt, now);
            }
        } else {
            if (button == 0) {
                mousePressLeft.target = 0;
            } else {
                mousePressRight.target = 0;
            }
        }
    }

    /// Called by the overlay window when cursor strokes across the cat's head or body.
    void registerPetStroke(Pt canvasPoint, float delta, bool isHead, std::optional<double> timestamp = std::nullopt) {
        if (!CatSettings::shared().petInteraction) return;
        const double now = timestamp ? *timestamp : mediaTime();
        lastPetTime = now;
        petCursorCanvasPos = canvasPoint;
        sleepiness = 0;

        const float energy = std::min(delta / 26.0f, 0.35f);
        if (isHead) {
            petHeadIntensity = std::min(1.0f, petHeadIntensity + energy + 0.08f);
            petBodyIntensity = std::max(petBodyIntensity, petHeadIntensity * 0.6f);
        } else {
            petBodyIntensity = std::min(1.0f, petBodyIntensity + energy + 0.07f);
        }

        petStrokeAccumulator += delta;
        if (!isCurrentlyPetting && petStrokeAccumulator > 45) {
            isCurrentlyPetting = true;
            totalPetSessions += 1;
            Defaults::standard().setNumber("CoolCat.PetCount", totalPetSessions);
            addBond(BondSource::pet);
        }

        // Gentle nuzzle toward cursor
        const float dx = (canvasPoint.x - CatPhysics::seatAnchor.x) / 60.0f;
        headTilt.target = std::max(-0.18f, std::min(0.18f, dx * 0.16f));
        headOffsetY.velocity += 18;
    }

private:
    bool claudeStatusIsWaiting() const { return claudeStatus.kind == ClaudeStatus::Kind::waiting; }

public:
    // MARK: - Claude Code Hooks

    void updateClaude(const ClaudeStatus& status) {
        if (status == claudeStatus) return;
        // working 内部换工具不算"新状态"，不重置气泡动画
        const bool sameKind = [&] {
            if (status.kind == ClaudeStatus::Kind::working && claudeStatus.kind == ClaudeStatus::Kind::working)
                return true;
            if (status.kind == ClaudeStatus::Kind::waiting && claudeStatus.kind == ClaudeStatus::Kind::waiting)
                return true;
            return false;
        }();
        claudeStatus = status;
        if (status.isActive()) {
            claudeBubbleStatus = status;
            sleepiness = 0;
        }
        if (!sameKind) claudeStatusAge = 0;
        switch (status.kind) {
        case ClaudeStatus::Kind::done:
            addBond(BondSource::claude);
            celebration = 1;
            bodySquash.velocity -= 2.6f;
            headOffsetY.velocity -= 140;
            spawnConfetti();
            break;
        case ClaudeStatus::Kind::waiting:
            earTwitch.velocity += 7;
            pupilScale.target = 1.22f;
            break;
        default:
            break;
        }
    }

private:
    // MARK: - Cursor Play

    void reactToPlay(const PlayEvent& event) {
        switch (event.kind) {
        case PlayEvent::Kind::caught: {
            const int streak = event.streak;
            addBond(BondSource::catchToy, streak >= 3 ? 2 : 0);
            if (!play.swat) return;
            const Pt target = play.swat->target;
            sparkles.push_back(PurrSparkle{target, Pt{0, -30}, 0, 0.9f, false});
            if (streak >= 3) {
                toast = Toast{"🐾 抓到啦！连抓三下", Toast::Style::habit};
                celebration = std::max(celebration, 0.6f);
                spawnHeart();
            }
            break;
        }
        case PlayEvent::Kind::missed:
            earTwitch.velocity += 4;
            break;
        }
    }

    /// 漫游时连抓几下光标
    int roamCatchStreak = 0;

public:
    /// 漫游时扑光标的结果：抓到了给亲密度（和键盘前逗猫同一个来源，共用每日上限），连抓三下多给一点
    void roamPlayResult(bool caught) {
        if (!caught) {
            roamCatchStreak = 0;
            return;
        }
        roamCatchStreak += 1;
        addBond(BondSource::catchToy, roamCatchStreak >= 3 ? 2 : 0);
        if (roamCatchStreak >= 3) {
            roamCatchStreak = 0;
            toast = Toast{"🐾 满屏追着光标，连抓三下！", Toast::Style::habit};
        }
    }

private:
    // MARK: - Bond

    static std::string todayKey() { return LifeCompanion::dayKey(now()); }

    /// 记一次互动；升级时撒花、提示、自动换上新解锁的装扮
    void addBond(BondSource source, int bonus = 0) {
        if (debugBond) return;
        if (source == BondSource::feed && AccountCombat::shared().fedToday()) {
            AccountCombat::shared().recordMeal();
        } else if (onBondEvent) onBondEvent(source);
        const BondGain gain = bond.record(source, todayKey(), bonus);
        if (!gain.levelUp) return;
        const BondLevel& up = *gain.levelUp;
        std::string text = "💞 亲密度升级：Lv" + std::to_string(up.level) + " " + up.title;
        if (up.unlock) {
            text += std::string(" · 解锁") + title(*up.unlock);
            CatSettings::shared().setAccessory(*up.unlock);
        }
        toast = Toast{text, Toast::Style::bond};
        celebration = 1;
        spawnConfetti();
        spawnHeart();
    }

    /// 今天第一次有人理它：打招呼
    void greetIfFirstVisit() {
        bond.roll(todayKey());
        if (bond.hasVisitedToday() || debugBond) return;
        const bool firstEver = bond.points() == 0;
        const int days = bond.daysKnown();
        addBond(BondSource::visit);
        // 升级提示优先，不覆盖
        if (toast && toast->style == Toast::Style::bond && toast->age < 0.1f) return;
        toast = Toast{firstEver ? std::string("喵～ 初次见面，请多关照")
                                : "喵～ 你来啦（认识第 " + std::to_string(days) + " 天）",
                      Toast::Style::bond};
        spawnHeart();
        headOffsetY.velocity -= 90;
    }

    /// 送礼物：Lv3 起每天一次，挑小猫闲着、你也没在忙的时候
    void considerGift(float dt, double idleSeconds, bool free) {
        if (gift) {
            Gift g = *gift;
            g.age += dt;
            if (g.acceptedAge) {
                const float a = *g.acceptedAge;
                g.acceptedAge = a + dt;
                if (a + dt > 0.6f) {
                    gift = std::nullopt;
                } else {
                    gift = g;
                }
            } else {
                if (g.age > CatPhysics::giftLifetime) {
                    gift = std::nullopt;
                } else {
                    gift = g;
                }
            }
            return;
        }
        giftCheckCooldown -= dt;
        if (!(giftCheckCooldown <= 0)) return;
        giftCheckCooldown = 15;
        const BondLog b = bondForDisplay();
        if (!(b.level().level >= 3 && (!b.hasGiftedToday() || debugBond) && free && idleSeconds > 8 &&
              idleSeconds < 40 && randomDouble(0, 1) < 0.35))
            return;
        offerGift();
    }

public:
    /// 直接送一个礼物（菜单演示/预览也用）
    void offerGift(std::optional<Gift::Kind> kind = std::nullopt) {
        if (gift) return;
        // 圣诞季送圣诞礼物
        const std::vector<Gift::Kind>& pool = activeHoliday().christmas ? Gift::christmas : Gift::everyday;
        gift = Gift{kind ? *kind : randomElement(pool).value_or(Gift::Kind::mouseToy), 0, std::nullopt};
        if (!debugBond) bond.markGiftOffered(todayKey());
        sleepiness = 0;
        toast = Toast{activeHoliday().christmas ? "🎄 小猫叼来一份圣诞礼物，用光标碰碰它"
                                                : "🎁 小猫叼来一个礼物，用光标碰碰它",
                      Toast::Style::bond};
    }

private:
    /// 光标碰到礼物：收下
    void acceptGiftIfTouched(std::optional<Pt> cursor) {
        if (!cursor) return;
        const Pt c = *cursor;
        const auto pOpt = giftPoint();
        if (!pOpt || !gift) return;
        const Pt p = *pOpt;
        Gift g = *gift;
        if (!(!g.acceptedAge && g.age > 0.7f && std::hypot(c.x - p.x, c.y - p.y) < 22)) return;
        g.acceptedAge = 0.0f;
        gift = g;
        addBond(BondSource::gift);
        toast = Toast{"💝 收到啦！小猫超得意", Toast::Style::bond};
        celebration = std::max(celebration, 0.7f);
        spawnHeart();
        for (int i = 0; i < 6; ++i) {
            sparkles.push_back(PurrSparkle{p, Pt{randomFloat(-50, 50), randomFloat(-70, -30)}, 0, 1.0f, false,
                                           std::string("♥"), 0.96f, 120});
        }
    }

public:
    // MARK: - Feeding

    /// 喂一条小鱼干，吃完后可以继续喂
    void feed() {
        feedLog.roll(LifeCompanion::dayKey(now()));
        if (feedAge || feedRefuseAge) return;
        sleepiness = 0;
        const auto& account = AccountCombat::shared();
        if (account.active() && !account.ready()) {
            toast = Toast{"等待同步小聚体力，请稍后再喂", Toast::Style::habit};
            return;
        }
        feedingAccount = account.uid();
        feedAge = 0.0f;
        fishBites = 0;
        // 吃一条回点体力
        MyStamina::shared().feed(now());
        toast = Toast{AccountCombat::shared().active() ? "🐟 小鱼干来啦！" : "🐟 小鱼干来啦！⚡ 体力 " + std::to_string(MyStamina::shared().value()), Toast::Style::habit};
    }

    /// 小鱼干此刻的位置：从上方掉下来，落进捧在胸前的两只爪子里
    std::optional<Pt> fishPoint() const {
        if (!feedAge) return std::nullopt;
        const float age = *feedAge;
        const Pt hold{CatPhysics::seatAnchor.x + bodyShiftX.value + 1, mouthCanvasPoint().y + 20};
        const float fall = 0.55f;
        if (!(age < fall)) return hold;
        // easeOutBack：落下时轻轻弹一下
        const float t = age / fall, c = 1.6f;
        const float e = 1 + (c + 1) * std::pow(t - 1, 3.0f) + c * std::pow(t - 1, 2.0f);
        return Pt{hold.x, 24 + (hold.y - 24) * e};
    }

private:
    void updateFeeding(float dt) {
        if (feedAge) {
            float age = *feedAge;
            const float before = age;
            age += dt;
            // 三口：每口掉一点碎渣
            for (float biteTime : {1.4f, 2.1f, 2.8f}) {
                if (!(before < biteTime && age >= biteTime)) continue;
                fishBites += 1;
                const Pt m = mouthCanvasPoint();
                for (int i = 0; i < 5; ++i) {
                    sparkles.push_back(PurrSparkle{Pt{m.x + randomFloat(-8, 8), m.y + 14},
                                                   Pt{randomFloat(-40, 40), randomFloat(-60, -20)}, 0, 0.8f, false,
                                                   std::string("•"), 0.09f, 260, randomFloat(-6, 6)});
                }
            }
            if (before < 3.5f && age >= 3.5f) spawnHeart();
            if (age >= CatPhysics::feedDuration) {
                feedAge = std::nullopt;
                if (feedingAccount == AccountCombat::shared().uid()) {
                    if (!AccountCombat::shared().fedToday()) feedLog.recordMeal();
                    addBond(BondSource::feed);
                    toast = Toast{"嗝～ 今天第 " + std::to_string(mealsToday()) + " 条小鱼干", Toast::Style::habit};
                }
            } else {
                feedAge = age;
            }
        }
        if (feedRefuseAge) {
            const float refuse = *feedRefuseAge;
            if (refuse + dt >= 1.4f) {
                feedRefuseAge = std::nullopt;
            } else {
                feedRefuseAge = refuse + dt;
            }
        }
    }

public:
    // MARK: - Life Companion

    /// 每隔几秒由 AppDelegate 喂入：是否深夜、电池状态、没精神程度
    void setLife(bool isNight, std::optional<BatteryStatus> battery, float tiredness) {
        isNightTime = isNight;
        latestBattery = battery;
        tirednessTarget = CatSettings::shared().lifeBattery ? tiredness : 0;
    }

    // MARK: - Holiday

    /// 按真实日期算出的节日季（AppDelegate 每 5 秒喂一次）
    HolidaySeason holidaySeason = HolidaySeason::none;

private:
    /// 设置里「预览 30 秒」：到这个时刻为止当作圣诞季
    float holidayPreviewUntil = -1;

public:
    /// 预览用：强制节日季（离屏渲染配图）
    std::optional<HolidaySeason> debugHoliday;
    Snowfall snow;
    /// 现在在戴的帽子是圣诞帽（不是深夜睡帽）
    bool capIsSanta = false;

    /// 现在生效的节日装扮：设置里关了就没有；预览是你主动点的，开关关着也照样预览
    HolidaySeason activeHoliday() const {
        if (debugHoliday) return *debugHoliday;
        const HolidaySeason real = CatSettings::shared().holidayDecor ? holidaySeason : HolidaySeason::none;
        return time < holidayPreviewUntil ? real.union_(HolidaySeason::preview) : real;
    }

    void setHoliday(const HolidaySeason& season) {
        holidaySeason = season;
        // 平安夜 / 圣诞节当天：第一次见到时打个招呼、撒彩带（每天一次）
        if (!(season.christmasDay && CatSettings::shared().holidayDecor && !debugBond)) return;
        const std::string key = "CoolCat.ChristmasGreeted";
        if (Defaults::standard().string(key) == todayKey()) return;
        Defaults::standard().setString(key, todayKey());
        toast = Toast{"🎄 圣诞快乐！今天的礼物是特别的哦", Toast::Style::bond};
        celebration = 1;
        spawnConfetti();
        spawnHeart();
    }

    /// 设置里的「预览 30 秒」：现在不是 12 月也能看看圣诞帽、小雪和圣诞礼物
    void previewHoliday() {
        holidayPreviewUntil = time + 30;
        toast = Toast{"🎄 节日装扮预览 30 秒", Toast::Style::bond};
    }

    void react(const LifeEvent& event) {
        sleepiness = 0;
        switch (event.kind) {
        case LifeEvent::Kind::nightReminder:
            toast = Toast{event.text, Toast::Style::habit};
            break;
        case LifeEvent::Kind::morningCoffee:
            toast = Toast{"☀️ 早上好！先来杯咖啡", Toast::Style::habit};
            offerProp(HeldProp::coffee, 150);
            break;
        case LifeEvent::Kind::lowBattery:
            toast = Toast{"🪫 电量只剩 " + std::to_string(event.percent) + "%，该充电啦", Toast::Style::habit};
            break;
        case LifeEvent::Kind::pluggedIn:
            toast = Toast{"⚡ 充上电啦，咕咚咕咚", Toast::Style::habit};
            offerProp(HeldProp::milk, 6);
            batteryBadgeUntil = time + 6;
            // 闪电从身体两侧往上飘，别糊在脸上
            for (int i = 0; i < 4; ++i) {
                const float side = i % 2 == 0 ? -1.0f : 1.0f;
                sparkles.push_back(PurrSparkle{
                    Pt{CatPhysics::seatAnchor.x + side * randomFloat(58, 78), randomFloat(150, 200)},
                    Pt{randomFloat(-6, 6), -26}, 0, 1.4f, false, std::string("⚡"), 0.14f});
            }
            break;
        case LifeEvent::Kind::workBreak:
            toast = Toast{"💧 已经连续忙了 " + std::to_string(event.minutes) + " 分钟，喝口水、站起来动动",
                          Toast::Style::habit};
            offerProp(HeldProp::water, 10);
            break;
        }
    }

    void offerProp(HeldProp prop, float duration) {
        heldProp = prop;
        propRemaining = duration;
        propAge = 0;
    }

    // MARK: - Key Habit Reactions

    void react(const KeyHabitEvent& habit) {
        if (!CatSettings::shared().keyHabitReactions) return;
        sleepiness = 0;
        switch (habit.kind) {
        case KeyHabitEvent::Kind::backspaceStorm:
            sweatTimer = CatPhysics::sweatDuration;
            earTwitch.velocity -= 5;
            break;
        case KeyHabitEvent::Kind::save:
            saveStampAge = 0.0f;
            headOffsetY.velocity += 70;  // 认真点个头
            break;
        case KeyHabitEvent::Kind::screenshot:
            peaceTimer = CatPhysics::peaceDuration;
            cameraFlash = 1;
            toast = Toast{"📸 咔嚓！", Toast::Style::habit};
            break;
        case KeyHabitEvent::Kind::recordBurstStarted:
            crownTimer = 30;
            crownPop.value = 0;
            crownPop.velocity = 0;
            break;
        case KeyHabitEvent::Kind::newKPMRecord:
            crownTimer = std::max(crownTimer, 12.0f);
            toast = Toast{"👑 新纪录 " + std::to_string(habit.kpm) + " KPM！", Toast::Style::habit};
            break;
        }
    }

    // MARK: - Meeting Hooks

    void setMeeting(bool mic, const std::optional<std::string>& micApp, bool camera) {
        const bool micTurnedOn = mic && !micActive;
        const bool cameraTurnedOn = camera && !cameraActive;
        micActive = mic;
        cameraActive = camera;
        if (!mic) meetingKeyTimes.clear();
        if (!CatSettings::shared().meetingMode) return;
        if (cameraTurnedOn) {
            // 镜头一开先洗把脸，洗完再"营业"
            groomTimer = CatPhysics::groomDuration;
            sleepiness = 0;
        } else if (micTurnedOn) {
            toast = Toast{"🎙 " + (micApp ? *micApp + " 开麦中" : std::string("麦克风开着")), Toast::Style::meeting};
        }
    }

private:
    /// 开麦时 2.5s 内连按 9 下以上就提醒一次键盘声，90s 冷却
    void checkKeyboardNoise(double now) {
        const CatSettings& settings = CatSettings::shared();
        if (!(micActive && settings.meetingMode && settings.keyboardNoiseReminder)) return;
        meetingKeyTimes.push_back(now);
        meetingKeyTimes.erase(std::remove_if(meetingKeyTimes.begin(), meetingKeyTimes.end(),
                                             [now](double t) { return now - t > 2.5; }),
                              meetingKeyTimes.end());
        if (!(meetingKeyTimes.size() >= 9 && now >= shushCooldownUntil)) return;
        meetingKeyTimes.clear();
        shushCooldownUntil = now + 90;
        shushTimer = 2.4f;
        toast = Toast{"🤫 开着麦呢，键盘声有点大", Toast::Style::meeting};
    }

public:
    /// 嘴巴在画布上的位置（跟随头部的位移/转动），用于捂嘴、洗脸
    Pt mouthCanvasPoint() const {
        return Pt{CatPhysics::seatAnchor.x + bodyShiftX.value + bodyTilt.value * 36 + headYaw.value * 9,
                  126 + headOffsetY.value + headPitch.value * 4.8f + 15};
    }

    /// 番茄钟到点：陪你专注完成一个番茄，记亲密度
    void completedFocus() {
        sleepiness = 0;
        addBond(BondSource::focus);
    }

    /// 头顶的提示气泡（权限说明等）
    void showNotice(const std::string& text) { toast = Toast{text, Toast::Style::habit}; }

    /// 串门的提示（样式和普通提示一样，单独标出来，小纸条贴出来时只收它）
    void showVisitNotice(const std::string& text) { toast = Toast{text, Toast::Style::visit}; }

    /// 收掉正冒着的串门提示（串门小纸条贴出来时，别和它叠在一起；电量、喝水这些别的提醒不动）
    void clearVisitNotice() {
        if (toast && toast->style == Toast::Style::visit) toast = std::nullopt;
    }

    /// 舞步相位提前量（秒），抵消跳舞时弹簧的跟随延迟；由端到端测量标定
    static constexpr float danceSpringLead = 0.05f;
    /// 头部转动/俯仰弹簧更"肉"，比身体多滞后约 0.1 拍，再额外提前一点（由逐通道实测标定）
    static constexpr float danceHeadExtraLead = 0.05f;

    // MARK: - Audio Spectrum

    /// 每帧由 AppDelegate 喂入分析器快照。真实鼓点到来时把节拍相位"吸"到整拍上，舞步就踩在点上
    ///
    /// tap 拿到的是"刚送进声卡"的声音，用户听到还要再晚一个输出延迟（蓝牙 ~0.2s、AirPlay ~2s），
    /// 所以快照先进历史队列，按延迟取出来再用：频谱和舞步都对齐到耳朵听到的时刻
    void updateAudio(const AudioSpectrumSnapshot& snapshot) {
        if (!snapshot.isLive) {
            audio = snapshot;
            audioHistory.clear();
            return;
        }
        audioHistory.push_back(AudioHistoryEntry{audioClock, snapshot});
        // 系统报告的输出延迟 + 用户为这台设备校准的偏移（蓝牙耳机自报的延迟常常不准）
        const double calibration = BeatOffsetStore::shared().offsetMs(snapshot.outputDeviceUID) / 1000;
        const float delay = static_cast<float>(std::max(0.0, std::min(2.5, snapshot.outputLatency + calibration)));
        // 取"延迟之前"最新的一份；队列只保留到这之前的最后一份
        AudioSpectrumSnapshot delayed = audioHistory[0].snapshot;
        size_t keepFrom = 0;
        for (size_t i = 0; i < audioHistory.size(); ++i) {
            if (!(audioHistory[i].time <= audioClock - delay)) continue;
            delayed = audioHistory[i].snapshot;
            keepFrom = i;
        }
        if (keepFrom > 0) audioHistory.erase(audioHistory.begin(), audioHistory.begin() + static_cast<std::ptrdiff_t>(keepFrom));
        audio = delayed;

        // 1) 速度：平滑跟随分析器（分析器侧已做连续性先验 + 迟滞，不会在 2:3 间来回跳）
        if (delayed.bpm) {
            beatsPerMinute += (*delayed.bpm - beatsPerMinute) * 0.05f;
            beatsPerMinute = std::max(60.0f, std::min(200.0f, beatsPerMinute));
        }
        // 2) 相位：每帧向梳状相位估计平滑靠拢，靠拢速度随置信度。
        //    梳状估计综合了最近 ~4 秒所有起音，强拍主导，单个切分/十六分音符起音拽不动它
        if (delayed.secondsSinceBeat && delayed.beatConfidence > 0.15f) {
            const double since = *delayed.secondsSinceBeat;
            // phaseTrim：鼓点平均比小猫的拍晚多少（自动积分出来），往后挪这么多
            const float target = (static_cast<float>(since) - phaseTrim) * beatsPerMinute / 60;  // 拍内进度 0..1
            const float beats = beatPhase / (2 * kPi);
            float error = target - (beats - std::floor(beats));
            if (error > 0.5f) {
                error -= 1;
            } else if (error < -0.5f) {
                error += 1;
            }
            // 大跳变（超过 1/4 拍，多半是估计短暂落到了反拍）要持续 1.2 秒才跟；小偏差立即平滑修正
            bool follow = true;
            if (std::fabs(error) > 0.25f) {
                if (!phaseJumpSince) phaseJumpSince = time;
                follow = time - phaseJumpSince.value_or(time) > 1.2f;
            } else {
                phaseJumpSince = std::nullopt;
            }
            if (follow) {
                const float gain = 0.06f * std::min(1.0f, delayed.beatConfidence / 0.5f);
                beatPhase += error * gain * 2 * kPi;
            }
            lastLiveBeatTime = time;
        }
        // 3) 单个起音只用来闪一下（墙、舞步重音），并统计它是否落在猫的拍子网格上（诊断用）
        if (delayed.beatSerial == lastAudioBeatSerial) return;
        lastAudioBeatSerial = delayed.beatSerial;
        const float beats = beatPhase / (2 * kPi);
        const float lagBeats = static_cast<float>(delayed.analysisDelay) * beatsPerMinute / 60;
        const float gridError = (std::round(beats - lagBeats) + lagBeats) - beats;
        recordLockSample(gridError);
        steadiness.record(static_cast<double>(gridError), static_cast<double>(time));
        // 自动修正固定偏差：梳状相位估计和鼓点检测的延迟补偿口径不完全一致，实测小猫的拍稳定早 20–35ms。
        // 只用紧贴拍点的鼓点（±0.12 拍），慢慢积分（约 20 个鼓点收敛），限制在 ±80ms。
        // 起音模糊的歌（钢琴、弦乐）鼓点前后飘 ±100ms，放宽了修正量会跟着噪声游走
        if (std::fabs(gridError) < 0.12f) {
            const float errorSeconds = gridError * 60 / std::max(1.0f, beatsPerMinute);
            phaseTrim = std::max(-0.08f, std::min(0.08f, phaseTrim + errorSeconds * 0.05f));
        }
        // 只有落在拍上的起音才给重音；反拍/切分起音不让猫在两拍之间多做一下
        if (std::fabs(gridError) < 0.15f) beatKick = std::max(beatKick, 1 - std::fabs(gridError) / 0.15f);
    }

    // MARK: - Beat Steadiness

private:
    BeatSteadinessTracker steadiness;

public:
    /// 自动相位修正（秒）：正 = 小猫的拍往后挪。跨歌保留——偏差来自分析器本身，不随歌变
    float phaseTrim = 0;
    /// 相位准：用冲击曲线硬卡点（见 BeatSteadinessTracker）
    bool beatIsSteady() const { return steadiness.isSteady; }
    /// 速度稳：跳有节奏感的舞步；不稳只跳柔和舞步
    bool beatTempoStable() const { return steadiness.tempoStable; }
    /// 0..1 动作软硬，跟着相位准度慢慢过渡
    float danceSnap = 0;

    // MARK: - Bar (Downbeat) Estimate

private:
    /// 小节里 4 个位置各自的低频能量（底鼓），慢慢平均
    std::vector<float> barBass = std::vector<float>(4, 0.0f);
    int barSamples = 0;
    int lastBarBeat = std::numeric_limits<int>::min();
    /// 拍点后 90ms 内取低频峰值（底鼓的起音落在拍点稍后一点）
    struct BarSampleWindow {
        int position;
        double until;
        float peak;
    };
    std::optional<BarSampleWindow> barSampleWindow;

public:
    /// 小节第一拍的拍号余数（0..3）；nil = 还没认出来（四踩地板这类每拍一样重的分不出来）
    std::optional<int> downbeat;

private:
    /// 底鼓通常打在第 1、3 拍：统计小节里哪个位置的低频最重，当作第一拍。
    /// 认不准时宁可不认（nil），舞步就退回到不分轻重
    void updateBarEstimate() {
        if (!(audio.isLive && isBeatLocked())) return;
        const int beat = static_cast<int>(std::floor(beatPhase / (2 * kPi)));
        if (barSampleWindow) {
            BarSampleWindow window = *barSampleWindow;
            window.peak = std::max(window.peak, audio.bass);
            if (time >= window.until) {
                const float blend = barSamples < 16 ? 0.35f : 0.12f;
                const size_t pos = static_cast<size_t>(window.position);
                barBass[pos] += (window.peak - barBass[pos]) * blend;
                barSamples += 1;
                barSampleWindow = std::nullopt;
                chooseDownbeat();
            } else {
                barSampleWindow = window;
            }
        }
        if (beat > lastBarBeat) {
            lastBarBeat = beat;
            barSampleWindow = BarSampleWindow{((beat % 4) + 4) % 4, time + 0.09f, audio.bass};
        } else if (beat < lastBarBeat - 1) {
            // 相位大幅回退（切歌、重新锁拍）：从头统计
            resetBarEstimate();
            lastBarBeat = beat;
        }
    }

    void chooseDownbeat() {
        // 至少攒 4 小节
        if (!(barSamples >= 16)) return;
        float sum = 0;
        for (float v : barBass) sum += v;
        const float mean = sum / 4;
        // indices.max(by:)：相等时取后一个（Swift 的 max 遇到相等元素返回最后一个）
        int best = 0;
        for (int i = 1; i < static_cast<int>(barBass.size()); ++i) {
            if (!(barBass[static_cast<size_t>(i)] < barBass[static_cast<size_t>(best)])) best = i;
        }
        if (!(mean > 0.02f)) {
            downbeat = std::nullopt;
            return;
        }
        // 每拍一样重（四踩地板）：分不出第一拍
        if (!(barBass[static_cast<size_t>(best)] / mean > 1.06f)) {
            downbeat = std::nullopt;
            return;
        }
        // 迟滞：新位置要明显更重才换，免得在第 1、3 拍之间来回跳
        if (downbeat && barBass[static_cast<size_t>(best)] < barBass[static_cast<size_t>(*downbeat)] * 1.06f) return;
        downbeat = best;
    }

    void appendBeatLog(const std::string& line) {
        if (!beatLogPath) return;
        // FileHandle 追加 / 不存在就创建：ofstream 的 app 模式两种情况都覆盖
        std::ofstream out(*beatLogPath, std::ios::binary | std::ios::app);
        out << line;
    }

    void resetBarEstimate() {
        barBass = std::vector<float>(4, 0.0f);
        barSamples = 0;
        barSampleWindow = std::nullopt;
        downbeat = std::nullopt;
    }

    // MARK: - Beat Lock Diagnostics

    std::vector<float> lockErrors;
    float lockWindowStart = 0;

public:
    /// 最近一次 5 秒锁拍统计（设置面板实时显示）
    std::optional<BeatLockSummary> lockSummary;

private:
    float lockSummaryTime = -100;

public:
    /// 统计是否还新鲜（10 秒内）：停歌后不再显示旧数据
    std::optional<BeatLockSummary> currentLockSummary() const {
        return time - lockSummaryTime < 10 ? lockSummary : std::nullopt;
    }
    /// `--beat-log <文件>`：每 5 秒追加一行锁拍统计，便于离线分析
    std::optional<std::string> beatLogPath;

    /// 按下按键那一刻小猫的节拍位置（拍，带整数部分）。按键发生在两帧之间，按拍速外推到那一刻
    float beatPosition(double clock) const {
        return beatPhase / (2 * kPi) + static_cast<float>(clock - lastStepClock) * beatsPerMinute / 60;
    }

    float secondsPerBeat() const { return 60 / std::max(1.0f, beatsPerMinute); }

    /// 能做跟拍校准：在听歌、拿到了真实音频、而且拍子已经锁上
    bool canCalibrateBeat() const { return isEnjoyingMusic() && audio.isLive && isBeatLocked(); }

private:
    /// 每 5 秒汇总一次：收到多少鼓点、多少落在猫的整拍附近（|误差| < 0.1 拍）、平均误差毫秒数
    void recordLockSample(float error) {
        using catphysics_detail::format;
        lockErrors.push_back(error);
        if (!(time - lockWindowStart >= 5)) return;
        // Swift 的 defer { lockErrors.removeAll(); lockWindowStart = time } 放到函数末尾
        const BeatLockSummary summary(std::vector<double>(lockErrors.begin(), lockErrors.end()),
                                      static_cast<double>(beatsPerMinute));
        lockSummary = summary;
        lockSummaryTime = time;
        if (beatLogPath) {
            const double offset = BeatOffsetStore::shared().offsetMs(audio.outputDeviceUID);
            std::string bar = "-";
            if (downbeat) {
                std::string joined;
                for (size_t i = 0; i < barBass.size(); ++i) {
                    if (i > 0) joined += " ";
                    joined += format("%.2f", static_cast<double>(barBass[i]));
                }
                bar = std::to_string(*downbeat) + " [" + joined + "]";
            }
            const std::string line = format(
                "%s %s device=%s latency=%.0fms offset=%+.0fms move=%s downbeat=%s tempo=%d phase=%d trim=%+.0fms "
                "snap=%.2f%s\n",
                catphysics_detail::iso8601(now()).c_str(), summary.logLine().c_str(),
                audio.outputDeviceName.value_or("?").c_str(), audio.outputLatency * 1000, offset,
                currentDanceMove ? rawValue(*currentDanceMove) : "-", bar.c_str(), beatTempoStable() ? 1 : 0,
                beatIsSteady() ? 1 : 0, static_cast<double>(phaseTrim * 1000), static_cast<double>(danceSnap),
                audio.tempoDebug ? (" " + *audio.tempoDebug).c_str() : "");
            appendBeatLog(line);
        }
        std::vector<float> onGrid;
        for (float e : lockErrors) {
            if (std::fabs(e) < 0.3f) onGrid.push_back(e);
        }
        int locked = 0;
        for (float e : onGrid) {
            if (std::fabs(e) < 0.1f) ++locked;
        }
        const float msPerBeat = 60000 / std::max(1.0f, beatsPerMinute);
        float absSum = 0, signedSum = 0;
        for (float e : onGrid) {
            absSum += std::fabs(e);
            signedSum += e;
        }
        const float meanMs = onGrid.empty() ? 0 : absSum / static_cast<float>(onGrid.size()) * msPerBeat;
        const float signedMs = onGrid.empty() ? 0 : signedSum / static_cast<float>(onGrid.size()) * msPerBeat;
        const std::string line = format(
            "lock 5s: beats=%d onGrid=%d locked=%d mean|err|=%.0fms bias=%+.0fms bpm=%.1f move=%s arousal=%.2f "
            "rhythm=%.2f dance=%.2f",
            static_cast<int>(lockErrors.size()), static_cast<int>(onGrid.size()), locked, static_cast<double>(meanMs),
            static_cast<double>(signedMs), static_cast<double>(beatsPerMinute),
            currentDanceMove ? rawValue(*currentDanceMove) : "-", static_cast<double>(musicArousal),
            static_cast<double>(musicRhythm), static_cast<double>(danceAmount));
        if (danceLog()) danceLog()(line);
        lockErrors.clear();
        lockWindowStart = time;
    }

public:
    // MARK: - Debug / Preview

    void debugForceDance(DanceMove move) { dance.force(move, static_cast<int>(beatPhase / (2 * kPi))); }

    void debugForceIdle(IdleAction action, float age) {
        debugAllowIdle = true;
        idle.force(action, age);
    }

    // MARK: - Music Hooks

    void setListening(bool listening, bool musicApp) {
        isListening = listening;
        isListeningToMusicApp = listening && musicApp;
        if (listening) sleepiness = 0;
    }

    /// 切歌：弹歌名气泡，并按歌名哈希出一个稳定的 BPM，不同的歌点头速度不同
    void showTrack(const std::string& title, const std::optional<std::string>& artist) {
        resetBarEstimate();
        appendBeatLog("# track: " + title + (artist ? " - " + *artist : std::string()) + "\n");
        uint64_t hash = 1469598103934665603ULL;
        for (unsigned char b : title) hash = (hash ^ static_cast<uint64_t>(b)) * 1099511628211ULL;
        // 有真实音频时以分析结果为准，别用歌名哈希覆盖（会让刚锁好的拍子跑掉几秒）
        if (!(audio.isLive && isBeatLocked())) beatsPerMinute = 92 + static_cast<float>(hash % 37);  // 92...128
        if (!CatSettings::shared().showTrackBubble) return;
        const std::string text = artist ? title + " - " + *artist : title;
        toast = Toast{"♪ " + text, Toast::Style::track};
    }

private:
    void spawnFloatingKeycap(const std::string& label, Pt pt, double now) {
        if (now - lastBadgeTime < 0.38) {
            badgeCascadeIndex = (badgeCascadeIndex + 1) % 6;
        } else {
            badgeCascadeIndex = 0;
        }
        lastBadgeTime = now;

        // Spread fast bursts gracefully so they stay readable like "F O J F E A"
        static const float spreadOffsets[] = {-10, 14, -22, 26, 2, 36};
        const float dx = spreadOffsets[badgeCascadeIndex] + randomFloat(-3, 3);
        const float startX = std::max(55.0f, std::min(315.0f, pt.x + dx * 0.45f));
        const float startY = pt.y - 26 - static_cast<float>(badgeCascadeIndex % 2) * 8;

        FloatingKeycap badge;
        badge.id = nextBadgeID;
        badge.label = label;
        badge.position = Pt{startX, startY};
        badge.velocity = Pt{dx * 0.65f, -36 - randomFloat(0, 14)};
        badge.rotation = randomFloat(-0.07f, 0.07f);
        nextBadgeID += 1;
        floatingKeycaps.push_back(badge);
        if (floatingKeycaps.size() > 16) {
            floatingKeycaps.erase(floatingKeycaps.begin(),
                                  floatingKeycaps.begin() + static_cast<std::ptrdiff_t>(floatingKeycaps.size() - 16));
        }
    }

public:
    // MARK: - 60 FPS Simulation Step

    void step(float rawDt, const Rect& windowFrameInScreen,
              const std::optional<ScriptedFrameInput>& scripted = std::nullopt) {
        const float dt = std::min(rawDt, 1.0f / 25.0f);
        // 节拍和输出延迟队列用真实流逝时间：卡顿时不丢相位（只防极端长卡顿）
        const float clockDt = std::min(rawDt, 0.5f);
        audioClock += clockDt;
        lastStepClock = scripted ? scripted->now : mediaTime();
        time += dt;
        mouseReach=std::clamp(mouseReach+float(dt)*(leftPawOnMouse?3.f:-4.f),0.f,1.f);

        InputEngine& engine = InputEngine::shared();
        if (!scripted) {
            engine.pollMouse(dt);
        }

        const double now = scripted ? scripted->now : mediaTime();
        const std::unordered_set<PhysicalKey> activeKeys = scripted ? scripted->activeKeys : engine.activeKeys();
        const std::vector<PhysicalKey> orderedKeys = scripted ? scripted->orderedKeys : engine.pressedOrder();
        const Vector2 curMouseVel = scripted ? scripted->mouseVelocity : engine.mouseVelocity();
        const Pt curMouseLoc = scripted ? scripted->mouseScreenPos : engine.lastMouseLocation();
        const bool curLeftMouse = scripted ? scripted->leftMouseDown : engine.leftMouseDown();
        const bool curRightMouse = scripted ? scripted->rightMouseDown : engine.rightMouseDown();
        const double curLastMouseMove = scripted ? scripted->lastMouseMoveTime : engine.lastMouseMoveTime();
        const double curLastMouseClick = scripted ? scripted->lastMouseClickTime : engine.lastMouseClickTime();
        const double curLastKeyTime = scripted ? scripted->lastKeyActivityTime : engine.lastKeyActivityTime();

        // 1. Decay petting intensity gracefully when hand stops moving
        if (now - lastPetTime > 0.28) {
            petHeadIntensity = std::max(0.0f, petHeadIntensity - dt * 1.4f);
            petBodyIntensity = std::max(0.0f, petBodyIntensity - dt * 1.2f);
            if (petHeadIntensity < 0.05f && petBodyIntensity < 0.05f) {
                isCurrentlyPetting = false;
                petStrokeAccumulator = 0;
            }
        } else if (petHeadIntensity > 0.55f || petBodyIntensity > 0.55f) {
            petSparkleCooldown -= dt;
            if (petSparkleCooldown <= 0) {
                petSparkleCooldown = 0.42f;
                const float sx = CatPhysics::seatAnchor.x + randomFloat(-44, 44);
                const float sy = 88 + randomFloat(-14, 18);
                sparkles.push_back(PurrSparkle{Pt{sx, sy}, Pt{randomFloat(-10, 10), -24}, 0, 0.9f, false});
            }
        }

        // 2. Sleepy idle detection
        const double lastAnyActivity = std::max(curLastKeyTime, std::max(curLastMouseMove, lastPetTime));
        const double idleSeconds = lastAnyActivity > 0 ? (now - lastAnyActivity) : 0;
        const bool vibingToMusic = isListening && headphonesOn.value > 0.5f;
        // Claude 在干活时小猫陪着盯，不睡
        if (activeKeys.empty() && idleSeconds > 45 && !vibingToMusic && !claudeStatus.isActive()) {
            const float targetSleep = std::min(1.0f, static_cast<float>((idleSeconds - 45) / 35.0));
            sleepiness += (targetSleep - sleepiness) * dt * 1.5f;
            if (sleepiness > 0.8f) {
                sleepZCooldown -= dt;
                if (sleepZCooldown <= 0) {
                    sleepZCooldown = 2.6f;
                    sparkles.push_back(
                        PurrSparkle{Pt{CatPhysics::seatAnchor.x + 42, 100}, Pt{12, -18}, 0, 0.9f, true});
                }
            }
        } else {
            sleepiness = std::max(0.0f, sleepiness - dt * 5.0f);
        }

        // 2b. Fast Mouse Movement -> Hunting / Stalking Mode (dilated round boba pupils + low crouch!)
        const float mouseSpeed = std::hypot(curMouseVel.dx, curMouseVel.dy);
        if (mouseSpeed > 1500 && petHeadIntensity < 0.25f && petBodyIntensity < 0.25f) {
            // Only rapid mouse shaking/flicking triggers hunting dilation (ignore casual movement)
            const float boost = std::min(1.0f, (mouseSpeed - 1500) / 1800.0f);
            huntIntensity.target = std::min(1.0f, huntIntensity.target + (0.40f + boost * 1.25f) * dt);
            sleepiness = 0;
        } else {
            // Calm down quickly once cursor stops darting
            huntIntensity.target = std::max(0.0f, huntIntensity.target - dt * 1.15f);
        }
        huntIntensity.step(dt, 85, 16);
        const float hunt = std::max(0.0f, std::min(1.0f, huntIntensity.value));

        // 2c. 听歌：戴/摘耳机、节拍、陶醉闭眼、音符粒子
        const bool wantMusic = wearsMusicHeadphones();
        // 只有音乐播放器在放歌才跟拍子动、出频谱墙、跳舞；别的声音只戴耳机
        const bool playingMusic = wantMusic && isListeningToMusicApp;
        const bool wantHeadset = micActive && CatSettings::shared().meetingMode;
        headphonesOn.target = (wantMusic || wantHeadset) ? 1.0f : 0.0f;
        headphonesOn.step(dt, 170, 13);
        boomMic.target = wantHeadset ? 1.0f : 0.0f;
        boomMic.step(dt, 150, 14);
        // 只有听歌才跟拍子动；开会只戴耳麦不摇头
        const float music = playingMusic ? std::max(0.0f, std::min(1.0f, headphonesOn.value)) : 0.0f;
        if (playingMusic) {
            beatPhase += clockDt * beatsPerMinute / 60 * 2 * kPi;
            updateBarEstimate();
            steadiness.update(static_cast<double>(time), static_cast<double>(beatsPerMinute),
                              audio.isLive && isBeatLocked());
            // 动作软硬跟着相位准度慢慢变（约 1.5 秒），不会一下子从软切到硬
            danceSnap += ((beatIsSteady() ? 1.0f : 0.0f) - danceSnap) * std::min(1.0f, dt / 1.5f);
            // 2.5s 没碰键鼠就闭眼陶醉；一动就睁眼。捕猎/摸头时让位给原有表情
            const bool idleForVibe = now - std::max(curLastKeyTime, curLastMouseMove) > 2.5;
            const float vibeTarget = (idleForVibe && hunt < 0.2f) ? 1.0f : 0.0f;
            musicVibe += (vibeTarget - musicVibe) * std::min(1.0f, dt * (vibeTarget > musicVibe ? 1.2f : 6.0f));
            spawnMusicNotesIfNeeded();
        } else {
            musicVibe = std::max(0.0f, musicVibe - dt * 4);
            lastNoteBeat = -1;
        }
        // 2g. 频谱：真实音频优先，否则按节拍合成
        beatKick = std::max(0.0f, beatKick - dt * 5);
        spectrumVisibility.target = (playingMusic && CatSettings::shared().musicVisualizer) ? 1.0f : 0.0f;
        spectrumVisibility.step(dt, 90, 14);
        // 真实音频在跑：完全以它为准，安静就是安静（不再退回模拟节拍）
        const bool liveAudio = audio.isLive;
        const bool quietNow = liveAudio ? audio.level < 0.03f : outputSilentHint;
        quietTime = quietNow ? quietTime + dt : 0;
        isAudioQuiet = quietTime > 0.4f;
        musicEnergy +=
            ((liveAudio ? audio.level : (isAudioQuiet ? 0.0f : 0.6f)) - musicEnergy) * std::min(1.0f, dt * 4);
        const float arousalTarget = debugArousal ? *debugArousal : (liveAudio ? audio.arousal : 0.6f);
        musicArousal += (arousalTarget - musicArousal) * std::min(1.0f, dt / 3);
        const float rhythmTarget = debugRhythm ? *debugRhythm : (liveAudio ? audio.rhythmStrength : 0.6f);
        // 分析器侧已平滑 2 秒，这里只再平滑 1 秒：强节奏歌开头几秒就能认出来
        musicRhythm += (rhythmTarget - musicRhythm) * std::min(1.0f, dt / 1);
        if (spectrumVisibility.value > 0.01f || spectrumVisibility.target > 0) {
            for (size_t i = 0; i < spectrum.size(); ++i) {
                float target;
                if (liveAudio) {
                    target = audio.bands[i];
                } else if (isAudioQuiet) {
                    target = 0;
                } else {
                    // 模拟：低频跟拍子跳，中高频缓慢起伏
                    const float f = static_cast<float>(i) / static_cast<float>(spectrum.size());
                    const float wobble = 0.5f + 0.5f * std::sin(time * (1.3f + f * 4.1f) + static_cast<float>(i) * 1.7f);
                    target = (0.18f + wobble * 0.35f) * (1 - f * 0.35f) + beatPulse() * (1 - f) * 0.55f;
                }
                spectrum[i] += (std::min(1.0f, target) - spectrum[i]) *
                               std::min(1.0f, dt * (target > spectrum[i] ? 22.0f : 9.0f));
                spectrumPeaks[i] = std::max(spectrum[i], spectrumPeaks[i] - dt * 0.55f);
            }
        }

        // 2h. 跳舞：听歌、2.5s 没碰键鼠、没有更重要的表演时
        const bool userIdleShort = now - std::max(curLastKeyTime, curLastMouseMove) > 2.5;
        const bool busyElsewhere = shushTimer > 0 || groomTimer > 0 || peaceTimer > 0 || claudeStatusIsWaiting() ||
                                   petHeadIntensity > 0.3f || petBodyIntensity > 0.3f;
        const bool canDance = playingMusic && CatSettings::shared().musicDance && music > 0.5f && userIdleShort &&
                              !isAudioQuiet && !feedAge && hunt < 0.2f && !busyElsewhere && activeKeys.empty();
        danceAmount += ((canDance ? 1.0f : 0.0f) - danceAmount) * std::min(1.0f, dt * (canDance ? 1.5f : 6.0f));
        PoseOverlay frameOverlay = PoseOverlay::none;
        if (danceAmount > 0.01f) {
            const float seatX = CatPhysics::seatAnchor.x + bodyShiftX.value;
            // 弹簧追目标有几十毫秒滞后，姿态按"提前一点"的相位算，动作才落在拍点上
            const float lead = CatPhysics::danceSpringLead * beatsPerMinute / 60 * 2 * kPi;
            const float headLead = CatPhysics::danceHeadExtraLead * beatsPerMinute / 60 * 2 * kPi;
            frameOverlay = dance
                               .pose(beatPhase + lead, headLead, musicEnergy, beatKick, seatX, musicArousal,
                                     musicRhythm, downbeat, beatsPerMinute, beatTempoStable(), danceSnap)
                               .scaled(danceAmount);
            currentDanceMove = dance.move;
        } else {
            currentDanceMove = std::nullopt;
        }

        // 2i. 空闲小动作：不听歌、Claude 不需要你、5 秒以上没操作、还没犯困
        const double idleFor = lastAnyActivity > 0 ? now - lastAnyActivity : static_cast<double>(time);
        const bool idleAllowed =
            debugAllowIdle || (CatSettings::shared().idleAnimations && !wantMusic && !busyElsewhere &&
                               !claudeStatus.isActive() && idleFor > 5 && sleepiness < 0.2f && hunt < 0.1f &&
                               activeKeys.empty() && !micActive);
        const auto idleResult = idle.update(dt, idleAllowed, CatPhysics::seatAnchor.x + bodyShiftX.value,
                                            (debugNight ? *debugNight : isNightTime) && CatSettings::shared().lifeNight);
        currentIdleAction = idle.action;
        vectorStroke = now-lastPetTime < 0.12;
        if (!wasNuzzling && nuzzle > 0.05f) nuzzleStart=time;
        wasNuzzling=nuzzle > 0.05f;
        if (currentIdleAction || time-nuzzleStart < 6.28 || now-lastPetTime < 0.12 ||
            !CatSettings::shared().idleAnimations || !activeKeys.empty() || now-curLastKeyTime < 1.0 ||
            busyElsewhere || feedAge || feedRefuseAge || heldProp || leftPawOnMouse ||
            danceAmount > 0.01f || sleepiness > 0.2f || hunt > 0.1f || micActive) {
            siameseLastBusy = time;
        }
        if (idle.action) frameOverlay = idleResult.overlay;
        if (idleResult.started == IdleAction::slowBlink) spawnHeart();
        overlay = frameOverlay;
        float chew = 0;
        if (feedAge) {
            const float age = *feedAge;
            if (age > 0.9f && age < 3.4f) {
                chew = 0.3f + 0.3f * std::sin(age * 2 * kPi * 4.5f);  // 吧唧吧唧
            } else if (age >= 3.4f) {
                chew = 0.15f;  // 舔嘴
            }
        }
        mouthOpen.target = std::max(overlay.mouthOpen, std::max(isHoldingProp && isSipping() ? 0.25f : 0.0f, chew));
        mouthOpen.step(dt, 300, 22);
        tailAmplitude += (1 + overlay.tailBoost - tailAmplitude) * std::min(1.0f, dt * 6);
        if (overlay.pressedKey) {
            const PhysicalKey key = *overlay.pressedKey;
            auto it = keyGlow.find(key);
            keyGlow[key] = std::max(it != keyGlow.end() ? it->second : 0.0f, 0.9f);
        }

        // 2j. 生活陪伴：睡帽、没精神、手持道具计时、电量小图标
        const bool night = debugNight ? *debugNight : isNightTime;
        // 圣诞季戴圣诞帽（深夜也是这一顶，不叠戴）；不然深夜戴睡帽
        const HolidaySeason holiday = activeHoliday();
        const bool wantsNightCap = night && CatSettings::shared().lifeNight;
        if (holiday.christmas != capIsSanta && nightCap.value < 0.05f) {
            capIsSanta = holiday.christmas;
        }
        const bool wantsCap = holiday.christmas || wantsNightCap;
        // 换帽子：先摘掉旧的（降到 0）再戴新的
        nightCap.target = wantsCap && capIsSanta == holiday.christmas ? 1.0f : 0.0f;
        snow.step(dt, holiday.snow, Rect{10, 0, 340, 250});
        nightCap.step(dt, 200, 13);
        capSway.target = headTilt.value;
        capSway.step(dt, 45, 4.5f);
        capBob.target = headOffsetY.value;
        capBob.step(dt, 60, 5);
        float tiredTarget = tirednessTarget;
        if (debugBattery) {
            const BatteryStatus& b = *debugBattery;
            tiredTarget = b.onAC ? 0.0f : (b.percent <= 10 ? 1.0f : (b.percent <= 20 ? 0.6f : 0.0f));
        }
        tiredness += (tiredTarget - tiredness) * std::min(1.0f, dt * 1.5f);
        if (heldProp) {
            propRemaining -= dt;
            propAge += dt;
            if (propRemaining <= 0) heldProp = std::nullopt;
        }
        const std::optional<BatteryStatus> shownBattery = debugBattery ? debugBattery : latestBattery;
        batteryBadge = (tiredness > 0.1f || time < batteryBadgeUntil) ? shownBattery : std::nullopt;

        // 2k. 喂食 + 逗猫
        updateFeeding(dt);
        std::optional<Pt> cursorCanvasNow = debugCursorCanvas;
        if (!cursorCanvasNow && windowFrameInScreen.width > 1) {
            const float k = windowFrameInScreen.width / CatPhysics::canvasSize.width;
            cursorCanvasNow = Pt{(curMouseLoc.x - windowFrameInScreen.minX()) / k,
                                 (windowFrameInScreen.maxY() - curMouseLoc.y) / k};
        }
        float cursorSpeed = 0;
        if (cursorCanvasNow && lastCursorCanvas) {
            cursorSpeed = std::hypot(cursorCanvasNow->x - lastCursorCanvas->x, cursorCanvasNow->y - lastCursorCanvas->y) /
                          std::max(dt, 1e-3f);
        }
        lastCursorCanvas = cursorCanvasNow;
        // 逗猫区：画布内、不在头/身体/键盘（那是摸猫和拖动的地方）
        std::optional<Pt> playCursor;
        if (cursorCanvasNow) {
            const Pt c = *cursorCanvasNow;
            if (c.x >= 0 && c.y >= 0 && c.x <= CatPhysics::canvasSize.width && c.y <= CatPhysics::canvasSize.height &&
                catHitTest(c, *this, false) == CatHitZone::none) {
                playCursor = c;
            }
        }
        const bool typingRecent = !activeKeys.empty() || now - curLastKeyTime < 1.0;
        const bool playAvailable =
            debugPlayAvailable ||
            (CatSettings::shared().cursorPlay && !typingRecent && danceAmount < 0.3f && !claudeStatusIsWaiting() &&
             !heldProp && shushTimer == 0 && groomTimer == 0 && peaceTimer == 0 && !feedAge && !feedRefuseAge &&
             petHeadIntensity < 0.2f && sleepiness < 0.4f && hunt < 0.5f);
        const float seatXNow = CatPhysics::seatAnchor.x + bodyShiftX.value;
        const struct {
            Pt left;
            Pt right;
        } shoulders{Pt{seatXNow - 20, 182}, Pt{seatXNow + 20, 182}};
        if (auto playEvent = play.update(dt, playCursor, cursorSpeed, playAvailable, {shoulders.left, shoulders.right})) {
            reactToPlay(*playEvent);
        }
        playStalk = play.stalk;
        playWiggle = play.wiggle();

        // 2l. 亲密度：打招呼、一起听歌、蹭光标、送礼物
        if (!scripted && idleSeconds < 1) greetIfFirstVisit();
        if (isEnjoyingMusic() && headphonesOn.value > 0.5f && !isAudioQuiet) {
            musicBondSeconds += dt;
            if (musicBondSeconds >= 300) {
                musicBondSeconds = 0;
                addBond(BondSource::music);
            }
        }
        const int bondLevel = bondForDisplay().level().level;
        bool onHead = false;
        if (cursorCanvasNow && catHitTest(*cursorCanvasNow, *this, false) == CatHitZone::head) {
            onHead = true;
            nuzzleSide = cursorCanvasNow->x < CatPhysics::seatAnchor.x + bodyShiftX.value ? -1.0f : 1.0f;
        }
        // 光标停在头上不动（不是在摸）超过 0.8 秒：主动蹭过去
        const bool nuzzleOK = bondLevel >= 2 && onHead && cursorSpeed < 40 && now - lastPetTime > 0.5 &&
                              sleepiness < 0.5f && !feedAge && danceAmount < 0.3f && !typingRecent;
        nuzzleHold = nuzzleOK ? nuzzleHold + dt : 0;
        const float nuzzleTarget = nuzzleHold > 0.8f ? 1.0f : 0.0f;
        nuzzle += (nuzzleTarget - nuzzle) * std::min(1.0f, dt * (nuzzleTarget > nuzzle ? 3.0f : 5.0f));
        if (nuzzle > 0.6f) {
            petSparkleCooldown -= dt;
            if (petSparkleCooldown <= 0) {
                petSparkleCooldown = 0.7f;
                spawnHeart();
            }
        }
        // 不复用 playAvailable：关掉逗猫也照样会送礼物
        const bool giftFree = !typingRecent && danceAmount < 0.3f && !heldProp && !feedAge && !feedRefuseAge &&
                              sleepiness < 0.2f && !claudeStatus.isActive() && playStalk < 0.1f && !play.swat &&
                              shushTimer == 0 && groomTimer == 0 && peaceTimer == 0;
        considerGift(dt, idleSeconds, giftFree);
        acceptGiftIfTouched(cursorCanvasNow);

        // 2f. 键盘习惯：计时衰减 + 定期采样 KPM 判断破纪录
        sweatTimer = std::max(0.0f, sweatTimer - dt);
        peaceTimer = std::max(0.0f, peaceTimer - dt);
        cameraFlash = std::max(0.0f, cameraFlash - dt * 3.2f);
        crownTimer = std::max(0.0f, crownTimer - dt);
        if (saveStampAge) {
            const float age = *saveStampAge;
            if (age + dt > CatPhysics::saveStampDuration) {
                saveStampAge = std::nullopt;
            } else {
                saveStampAge = age + dt;
            }
        }
        crownPop.target = crownTimer > 0 ? 1.0f : 0.0f;
        crownPop.step(dt, 210, 12);
        if (!scripted) {
            kpmSampleCooldown -= dt;
            if (kpmSampleCooldown <= 0) {
                kpmSampleCooldown = 0.25f;
                if (auto habit = habits.sampleKPM(engine.currentKPM())) react(*habit);
            }
        }

        // 2e. 会议：嘘 / 洗脸计时
        shushTimer = std::max(0.0f, shushTimer - dt);
        if (groomTimer > 0) {
            groomTimer -= dt;
            // 洗脸冒小星星：黑猫的爪子和脸同色，靠粒子让动作看得出来
            groomSparkleCooldown -= dt;
            if (groomSparkleCooldown <= 0) {
                groomSparkleCooldown = 0.3f;
                const Pt m = mouthCanvasPoint();
                sparkles.push_back(PurrSparkle{Pt{m.x + 22 + randomFloat(-10, 14), m.y - 18 + randomFloat(-10, 8)},
                                               Pt{randomFloat(-8, 12), -22}, 0, 0.9f, false});
            }
            if (groomTimer <= 0) {
                groomTimer = 0;
                toast = Toast{"✨ 洗好脸了，营业中", Toast::Style::camera};
            }
        }

        // 2d. Claude Code：气泡显隐、庆祝衰减
        claudeStatusAge += dt;
        claudeBubble.target = claudeStatus.isActive() ? 1.0f : 0.0f;
        claudeBubble.step(dt, 240, 15);
        celebration = std::max(0.0f, celebration - dt / 2.4f);
        bool claudeWaiting = false;
        if (claudeStatus.kind == ClaudeStatus::Kind::waiting) claudeWaiting = true;
        bool claudeWorking = false;
        if (claudeStatus.kind == ClaudeStatus::Kind::working) claudeWorking = true;
        const bool userIdleForClaude = now - std::max(curLastKeyTime, curLastMouseMove) > 2.0;

        if (toast) {
            Toast current = *toast;
            current.age += dt;
            if (current.age > Toast::duration) {
                toast = std::nullopt;
            } else {
                toast = current;
            }
        }

        // 3. Determine limb targets (Left Paw, Right Paw, 3rd-Key Hind Foot!)
        const double tapHoldWindow = 0.14;
        const bool mouseRecent = (now - curLastMouseMove < 2.2) || curLeftMouse || curRightMouse;
        const bool mouseActivelyUsed = (now - curLastMouseMove < 0.75) || curLeftMouse || curRightMouse;

        // Partition active keys
        std::vector<PhysicalKey> leftCandidates;
        std::vector<PhysicalKey> rightCandidates;
        for (PhysicalKey k : orderedKeys) {
            if (prefersLeftPaw(k)) {
                leftCandidates.push_back(k);
            } else {
                rightCandidates.push_back(k);
            }
        }

        std::optional<PhysicalKey> leftKey =
            leftCandidates.empty() ? std::nullopt : std::optional<PhysicalKey>(leftCandidates.back());
        std::optional<PhysicalKey> rightKey =
            rightCandidates.empty() ? std::nullopt : std::optional<PhysicalKey>(rightCandidates.back());
        std::optional<PhysicalKey> footKey = std::nullopt;

        // Swift 的 sorted 是稳定排序
        auto sortedByX = [](std::vector<PhysicalKey> keys) {
            std::stable_sort(keys.begin(), keys.end(), [](PhysicalKey a, PhysicalKey b) {
                return KeyboardLayout::canvasPoint(a).x < KeyboardLayout::canvasPoint(b).x;
            });
            return keys;
        };

        // If 2+ keys are pressed on the same side, let the free paw help —
        // UNLESS viewer-left paw (cat's right hand) is actively driving the mouse!
        if (!leftKey && rightCandidates.size() >= 2 && !mouseActivelyUsed) {
            const auto sorted = sortedByX(rightCandidates);
            leftKey = sorted.front();
            rightKey = sorted.back();
        } else if (!rightKey && leftCandidates.size() >= 2) {
            const auto sorted = sortedByX(leftCandidates);
            leftKey = sorted.front();
            rightKey = sorted.back();
        }

        // 3+ simultaneous keys (or 2+ keys while other hand is busy on the mouse!) -> HIND FOOT EASTER EGG!!
        if (CatSettings::shared().footEasterEgg) {
            if (orderedKeys.size() >= 3) {
                for (PhysicalKey k : orderedKeys) {
                    if (k != leftKey && k != rightKey) {
                        footKey = k;
                        break;
                    }
                }
            } else if (mouseActivelyUsed && !leftKey && rightCandidates.size() >= 2) {
                for (PhysicalKey k : rightCandidates) {
                    if (k != rightKey) {
                        footKey = k;
                        break;
                    }
                }
            }
        }

        // Keep quick taps visible for a tiny snappy window
        if (!leftKey && recentLeftKey && now - recentLeftKey->time < tapHoldWindow) {
            leftKey = recentLeftKey->key;
        }
        if (!rightKey && recentRightKey && now - recentRightKey->time < tapHoldWindow) {
            rightKey = recentRightKey->key;
        }

        // Subtle mini-mouse movement driven by global cursor velocity
        const float targetMouseDx = std::max(-5.5f, std::min(5.5f, curMouseVel.dx * 0.0045f));
        const float targetMouseDy = std::max(-4.5f, std::min(4.5f, -curMouseVel.dy * 0.0045f));
        mouseOffset.setTarget(Pt{targetMouseDx, targetMouseDy});
        mouseOffset.step(dt, 120, 16);
        mousePressLeft.step(dt, 400, 24);
        mousePressRight.step(dt, 400, 24);

        const Pt liveMouseCenter{CatPhysics::mouseBaseCenter.x + mouseOffset.point().x,
                                 CatPhysics::mouseBaseCenter.y + mouseOffset.point().y};

        // Left paw target
        if (leftKey) {
            leftPaw.setTarget(KeyboardLayout::canvasPoint(*leftKey));
            leftPawTyping = true;
            leftPawOnMouse = false;
        } else if (mouseRecent && sleepiness < 0.3f) {
            leftPaw.setTarget(Pt{liveMouseCenter.x + 2, liveMouseCenter.y - 3});
            leftPawTyping = false;
            leftPawOnMouse = true;
        } else {
            leftPaw.setTarget(CatPhysics::leftPawRest);
            leftPawTyping = false;
            leftPawOnMouse = false;
        }

        // Right paw target
        if (rightKey) {
            rightPaw.setTarget(KeyboardLayout::canvasPoint(*rightKey));
            rightPawTyping = true;
        } else {
            if (claudeWaiting) {
                // Claude 等你批准：举起爪子在头边挥手
                rightPaw.setTarget(Pt{CatPhysics::rightPawRest.x + 36 + static_cast<float>(std::sin(time * 9)) * 5,
                                      146 + static_cast<float>(std::sin(time * 9 + 1.2f)) * 6});
            } else {
                // 听歌时空闲的爪子跟着拍子轻敲桌面
                rightPaw.setTarget(Pt{CatPhysics::rightPawRest.x,
                                      CatPhysics::rightPawRest.y - (1 - static_cast<float>(std::cos(beatPhase))) / 2 * 3.5f * music *
                                                                      (isAudioQuiet ? 0.0f : 1.0f)});
            }
            rightPawTyping = false;
        }

        isHoldingProp = false;
        // 优先级：喂食（你主动点的）> 捂嘴 > 洗脸 > 比耶 > 手持道具 > 逗猫出爪 > 舞步/空闲动作
        const std::optional<Pt> fish = fishPoint();
        const std::optional<Pt> giftPt = giftPoint();
        if (fish && feedAge && *feedAge > 0.15f) {
            // 两只爪子捧着小鱼干
            leftPaw.setTarget(Pt{fish->x - 9, fish->y + 7});
            rightPaw.setTarget(Pt{fish->x + 9, fish->y + 7});
            leftPawOnMouse = false;
            leftPawTyping = false;
            rightPawTyping = false;
        } else if (shushTimer > 0) {
            const Pt m = mouthCanvasPoint();
            rightPaw.setTarget(Pt{m.x + 3, m.y - 4});
            rightPawTyping = false;
        } else if (groomTimer > 0) {
            const Pt m = mouthCanvasPoint();
            rightPaw.setTarget(Pt{m.x + 20 + static_cast<float>(std::sin(time * 7)) * 4,
                                  m.y - 10 + static_cast<float>(std::cos(time * 7)) * 5});
            rightPawTyping = false;
        } else if (peaceTimer > 0) {
            // 截图比耶：举爪停在脸旁边
            rightPaw.setTarget(Pt{CatPhysics::rightPawRest.x + 32, 140});
            rightPawTyping = false;
        } else if (heldProp && !rightKey && danceAmount < 0.3f) {
            // 端着咖啡/奶瓶/水杯：平时捧在胸前，抿一口时送到嘴边
            const Pt m = mouthCanvasPoint();
            rightPaw.setTarget(isSipping() ? Pt{m.x + 9, m.y + 7}
                                           : Pt{CatPhysics::seatAnchor.x + bodyShiftX.value + 16, 184});
            rightPawTyping = false;
            isHoldingProp = true;
        } else if (play.swat) {
            // 逗猫：出爪拍光标
            const PawSide side = play.swat ? play.swat->side : PawSide::left;
            const Pt shoulder = side == PawSide::left ? shoulders.left : shoulders.right;
            if (auto target = play.swatPawTarget(shoulder)) {
                if (side == PawSide::left) {
                    leftPaw.setTarget(*target);
                    leftPawOnMouse = false;
                    leftPawTyping = false;
                } else {
                    rightPaw.setTarget(*target);
                    rightPawTyping = false;
                }
            }
        } else if (giftPush() > 0.02f && giftPt) {
            // 送礼物：左爪把礼物推到桌面上
            const Pt g = *giftPt;
            const float w = giftPush();
            const Pt rest = leftPaw.target();
            leftPaw.setTarget(Pt{rest.x + (g.x + 8 - rest.x) * w, rest.y + (g.y - 4 - rest.y) * w});
            leftPawOnMouse = false;
            leftPawTyping = false;
        } else {
            // 舞步 / 空闲动作的爪子（打字中的爪子不抢）
            // 按权重从默认位置拉过去：开始跳舞、换舞步时爪子平滑过渡，不会"嗖"地跳过去
            if (overlay.rightPaw && !rightKey) {
                const Pt paw = *overlay.rightPaw;
                const float w = std::max(0.0f, std::min(1.0f, overlay.rightPawWeight));
                rightPaw.setTarget(Pt{rightPaw.target().x + (paw.x - rightPaw.target().x) * w,
                                      rightPaw.target().y + (paw.y - rightPaw.target().y) * w});
                if (w > 0.5f) rightPawTyping = false;
            }
            if (overlay.leftPaw && !leftKey) {
                const Pt paw = *overlay.leftPaw;
                const float w = std::max(0.0f, std::min(1.0f, overlay.leftPawWeight));
                leftPaw.setTarget(Pt{leftPaw.target().x + (paw.x - leftPaw.target().x) * w,
                                     leftPaw.target().y + (paw.y - leftPaw.target().y) * w});
                if (w > 0.5f) {
                    leftPawOnMouse = false;
                    leftPawTyping = false;
                }
            }
        }

        // Hind foot target (3rd simultaneous key!)
        vectorFootKey = footKey;
        if (footKey) {
            hindFoot.setTarget(KeyboardLayout::canvasPoint(*footKey));
            hindFootActive.target = 1.0f;
        } else {
            hindFoot.setTarget(CatPhysics::hindFootRest);
            hindFootActive.target = 0.0f;
        }

        leftPaw.step(dt, 360, 24);
        rightPaw.step(dt, 360, 24);
        hindFoot.step(dt, 320, 22);
        hindFootActive.step(dt, 260, 22);

        // 4. Expressive body lean, squash, head & ears
        float targetShiftX = 0;
        float targetBodyTilt = 0;
        if (leftPawOnMouse && !rightPawTyping) {
            targetShiftX = -10;
            targetBodyTilt = -0.075f;
        } else if (leftPawOnMouse && rightPawTyping) {
            targetShiftX = -3;
            targetBodyTilt = (rightPaw.point().x - 196) * 0.0008f;
        } else if (leftPawTyping || rightPawTyping) {
            const float avgX =
                ((leftPawTyping ? leftPaw.point().x : 184.0f) + (rightPawTyping ? rightPaw.point().x : 184.0f)) * 0.5f;
            targetShiftX = (avgX - 184) * 0.14f;
            targetBodyTilt = (avgX - 184) * 0.0011f;
        }
        bodyShiftX.target = std::max(-16.0f, std::min(16.0f, targetShiftX));
        bodyTilt.target = std::max(-0.12f, std::min(0.12f, targetBodyTilt));
        // Coiled low hunting crouch when chasing a fast-moving mouse!
        bodySquash.target = 1.0f - hunt * 0.11f;
        bodyShiftX.target += overlay.bodyShiftX;
        // 逗猫蓄力：扭屁股（高频小幅左右晃）
        bodyShiftX.target += std::sin(time * 24) * 2.4f * playWiggle;
        bodyTilt.target += std::sin(time * 24) * 0.025f * playWiggle;
        bodyTilt.target += overlay.bodyTilt;
        bodySquash.target -= overlay.squash;
        bodySquash.target -= 0.14f * playStalk;  // 盯上：压低身子

        headOffsetY.target = (leftPawTyping || rightPawTyping) ? 3.5f : (sleepiness * 5.0f + hunt * 10.5f);
        // 听歌点头：每拍向下顿一下（打字时幅度减半，保证不影响看键盘）
        const bool typingNow = leftPawTyping || rightPawTyping;
        // 跳舞时由舞步接管头部上下动作
        headOffsetY.target += beatPulse() * music * (typingNow ? 1.6f : 3.4f) * (1 - hunt) * (1 - danceAmount) *
                              (isAudioQuiet ? 0.0f : 1.0f);
        headOffsetY.target += overlay.headOffsetY;
        headOffsetY.target += tiredness * 3.5f;  // 没精神：脑袋往下耷拉
        headOffsetY.target += 10 * playStalk;
        headOffsetY.target -= 3 * nuzzle;  // 蹭：脑袋往上顶
        if (feedAge && *feedAge > 0.5f && *feedAge < 3.6f) headOffsetY.target += 4;  // 低头啃
        if (claudeWaiting && !typingNow) {
            // 着急地小跳
            headOffsetY.target -= std::fabs(std::sin(time * 6)) * 4.5f;
        }
        earFold.target = std::max(petHeadIntensity * 0.7f, petBodyIntensity * 0.45f) + sleepiness * 0.25f -
                         hunt * 0.18f - (claudeWaiting ? 0.2f : 0.0f) +
                         (sweatTimer > 0 ? 0.4f : 0.0f)  // 冒汗时耳朵往后背
                         + overlay.earFold +
                         tiredness * 0.3f      // 没精神：耳朵耷拉
                         - 0.22f * playStalk   // 盯上：耳朵朝前
                         + 0.5f * nuzzle;      // 蹭的时候耳朵放松
        earTwitch.target = 0;

        // 跳舞时弹簧更硬，才跟得上 2Hz 左右的节拍
        // 激烈时弹簧更硬才跟得上节拍；舒缓时保持柔软，动作才"慢悠悠"
        const float groove = danceAmount * (0.3f + 0.7f * musicArousal);
        bodyShiftX.step(dt, 140 + groove * 260, 18 + groove * 8);
        bodyTilt.step(dt, 140 + groove * 260, 18 + groove * 8);
        bodySquash.step(dt, 280 + groove * 220, 18 + groove * 6);
        headOffsetY.step(dt, 180 + groove * 240, 19 + groove * 6);
        earFold.step(dt, 120, 16);
        earTwitch.step(dt, 320, 16);

        // 5. 2.5D Head Turning (Yaw + Pitch) + Eye Tracking!
        // Head smoothly turns in pseudo-3D toward the mouse cursor (or subtly nods down toward keys while typing).
        const bool typingRecently = !activeKeys.empty() || (now - curLastKeyTime < 0.65);
        const bool mouseMovedRecently = (now - curLastMouseMove < 1.2);
        const Pt eyeOriginCanvas{CatPhysics::seatAnchor.x + bodyShiftX.value, 124 + headOffsetY.value};

        // Compute normalized vector from cat head to real macOS screen cursor
        const float scale = std::max(0.2f, windowFrameInScreen.width / CatPhysics::canvasSize.width);
        const float headScreenX = windowFrameInScreen.minX() + eyeOriginCanvas.x * scale;
        const float headScreenY = windowFrameInScreen.maxY() - eyeOriginCanvas.y * scale;
        const Pt cursor = curMouseLoc;
        const float curDx = (cursor.x - headScreenX) / 290.0f;
        const float curDy = -(cursor.y - headScreenY) / 260.0f;
        const float curMag = std::hypot(curDx, curDy);
        const float clampedCur = std::min(1.0f, curMag);
        const float cursorNX = curMag > 0.001f ? (curDx / curMag) * clampedCur : 0.0f;
        const float cursorNY = curMag > 0.001f ? (curDy / curMag) * clampedCur : 0.0f;

        float lookTargetX;
        float lookTargetY;
        if (typingRecently && !mouseMovedRecently && lastTypedPoint) {
            const Pt keyPt = *lastTypedPoint;
            const float kdx = std::max(-0.85f, std::min(0.85f, (keyPt.x - eyeOriginCanvas.x) / 95.0f));
            const float kdy = std::max(-0.3f, std::min(0.92f, (keyPt.y - eyeOriginCanvas.y) / 125.0f));
            lookTargetX = kdx;
            lookTargetY = kdy;
        } else if (typingRecently && mouseMovedRecently && lastTypedPoint) {
            const Pt keyPt = *lastTypedPoint;
            // Blend mouse & typing naturally when gaming with mouse + keyboard!
            const float kdx = std::max(-0.85f, std::min(0.85f, (keyPt.x - eyeOriginCanvas.x) / 95.0f));
            lookTargetX = cursorNX * 0.72f + kdx * 0.28f;
            lookTargetY = cursorNY * 0.72f + 0.25f;
        } else {
            lookTargetX = cursorNX;
            lookTargetY = cursorNY;
        }

        // Claude 联动的视线：等你时盯着你（正前方），干活时抬头看右上角的思考气泡
        if (shushTimer > 0) {
            // 嘘的时候盯着你
            lookTargetX = 0;
            lookTargetY = 0.05f;
        } else if (hunt < 0.3f && userIdleForClaude) {
            if (claudeWaiting) {
                lookTargetX = 0;
                lookTargetY = 0.05f;
            } else if (claudeWorking) {
                // 偶尔低头看一眼键盘，像在等结果
                const bool glance = std::sin(time * 0.7f) > 0.75f;
                lookTargetX = glance ? 0.1f : 0.42f;
                lookTargetY = glance ? 0.5f : -0.62f;
            }
        }

        // 空闲动作接管视线（东张西望、看尾巴、打哈欠抬头）
        if (overlay.overridesGaze) {
            lookTargetX = overlay.headYaw;
            lookTargetY = overlay.headPitch;
        }

        // Head turns smoothly in 2.5D (yaw & pitch) — locks on faster during hunting mode!
        if (sleepiness > 0.45f) {
            headYaw.target = 0;
            headPitch.target = 0.45f * sleepiness;
        } else {
            const float extraYaw = overlay.overridesGaze ? 0.0f : overlay.headYaw;
            const float extraPitch = overlay.overridesGaze ? 0.0f : overlay.headPitch;
            headYaw.target = std::max(-1.0f, std::min(1.0f, lookTargetX + extraYaw));
            headPitch.target = std::max(
                -1.0f, std::min(1.0f, lookTargetY + extraPitch - (isHoldingProp && isSipping() ? 0.18f : 0.0f)));
            if (feedAge) {
                // 先抬头看鱼掉下来，接住后低头啃
                headYaw.target = 0;
                headPitch.target = *feedAge < 0.5f ? -0.5f : 0.45f;
            }
            if (feedRefuseAge) {
                const float refuse = *feedRefuseAge;
                // 吃不下：摇头
                const float env = std::sin(std::min(1.0f, refuse / 1.4f) * kPi);
                headYaw.target = std::sin(refuse * 16) * 0.5f * env;
                headPitch.target = 0.1f;
            }
        }
        const float headStiff = 88 + hunt * 75 + groove * 140 + playStalk * 80;
        const float headDamp = 14.5f + hunt * 4.5f + groove * 5;
        headYaw.step(dt, headStiff, headDamp);
        headPitch.step(dt, headStiff, headDamp);

        // Subtle natural head roll coupled to head turning (curious tilt / locked-on hunt!)
        if (now - lastPetTime > 0.28) {
            headTilt.target = bodyTilt.target * 0.45f + headYaw.value * (0.11f + hunt * 0.05f) -
                              headYaw.value * headPitch.value * 0.04f;
            // 两拍一个来回的左右摇摆
            headTilt.target += std::sin(beatPhase * 0.5f) * 0.075f * music * (1 - hunt) * (1 - danceAmount) *
                               (isAudioQuiet ? 0.0f : 1.0f);
            headTilt.target += overlay.headTilt;
            // 洗脸时脑袋歪向爪子一侧，跟着蹭
            if (groomTimer > 0) headTilt.target += 0.16f + std::sin(time * 7) * 0.04f;
            // 蹭光标：脑袋歪向光标一侧，来回蹭
            headTilt.target += nuzzle * nuzzleSide * (0.07f + std::sin(time * 3.2f) * 0.045f);
        }
        headTilt.step(dt, 130 + groove * 150, 16 + groove * 4);

        // Eyes lead slightly ahead of the 2.5D head turn
        eyeGaze.setTarget(Pt{lookTargetX * 0.88f, lookTargetY * 0.85f});
        eyeGaze.step(dt, 210 + hunt * 80, 21);

        // Pupil dilation
        if (hindFootActive.value > 0.3f) {
            pupilScale.target = 1.24f;
        } else if (claudeWaiting) {
            pupilScale.target = 1.22f;
        } else if (playStalk > 0.3f) {
            pupilScale.target = 1 + 0.38f * playStalk;  // 盯上光标：瞳孔放大
        } else if (now - curLastKeyTime > 0.45 && now - curLastMouseClick > 0.45) {
            pupilScale.target = 1.0f;
        }
        pupilScale.step(dt, 150, 18);

        // 6. Blinking (cats lock eyes without blinking during hunting mode!)
        if (isBlinking) {
            blinkTimer += dt;
            const float blinkDuration = 0.14f;
            if (blinkTimer >= blinkDuration) {
                isBlinking = false;
                blinkProgress = 0;
                nextBlinkTime = time + randomFloat(2.6f, 5.6f);
            } else {
                const float p = blinkTimer / blinkDuration;
                blinkProgress = std::sin(p * kPi);
            }
        } else if (time >= nextBlinkTime && sleepiness < 0.5f && petHeadIntensity < 0.3f && hunt < 0.35f) {
            isBlinking = true;
            blinkTimer = 0;
        }

        // 7. Tail wag speed reacts organically to energy / petting / hunting tension!
        const float kpmBoost = std::min(2.4f, static_cast<float>(engine.currentKPM()) / 160.0f);
        const float petBoost = std::max(petHeadIntensity, petBodyIntensity) * 1.4f;
        const float huntBoost = hunt * 2.8f;
        float tailSpeed = 1.85f + kpmBoost + petBoost + huntBoost - sleepiness * 1.1f + celebration * 3.5f -
                          tiredness * 0.8f + playStalk * 4;  // 蓄力时尾巴尖抽得飞快
        // 听歌时尾巴摆动速度向节拍靠拢（每拍半个周期）
        // 舒缓的歌尾巴摆得更慢（约半速）
        const float beatTailSpeed = beatsPerMinute / 60 * kPi * (0.45f + 0.55f * musicArousal);
        tailSpeed += (beatTailSpeed - tailSpeed) * music * 0.7f;
        tailPhase += dt * tailSpeed;

        // 8. Update per-keycap glows
        std::unordered_set<PhysicalKey> visualActive;
        for (PhysicalKey k : activeKeys) visualActive.insert(visualKey(k));
        // Swift 遍历的是字典的副本：这里也先拷一份再改
        const auto glowSnapshot = keyGlow;
        for (const auto& entry : glowSnapshot) {
            const PhysicalKey k = entry.first;
            const float v = entry.second;
            if (visualActive.count(k)) {
                keyGlow[k] = 1.0f;
            } else {
                const float next = v - dt * 4.5f;
                if (next <= 0.01f) {
                    keyGlow.erase(k);
                } else {
                    keyGlow[k] = next;
                }
            }
        }
        for (PhysicalKey vk : visualActive) {
            keyGlow[vk] = 1.0f;
        }

        // 9. Update floating keycaps
        for (size_t n = floatingKeycaps.size(); n-- > 0;) {
            FloatingKeycap& cap = floatingKeycaps[n];
            cap.age += dt;
            cap.position.x += cap.velocity.x * dt;
            cap.position.y += cap.velocity.y * dt;
            cap.velocity.x *= (1.0f - dt * 2.4f);
            cap.velocity.y *= (1.0f - dt * 1.6f);
            if (cap.age >= cap.lifetime) {
                floatingKeycaps.erase(floatingKeycaps.begin() + static_cast<std::ptrdiff_t>(n));
            }
        }

        // 10. Update purr / sleep particles
        for (size_t n = sparkles.size(); n-- > 0;) {
            PurrSparkle& s = sparkles[n];
            s.age += dt;
            s.position.x += s.velocity.x * dt;
            s.position.y += s.velocity.y * dt;
            s.velocity.y += s.gravity * dt;
            if (s.noteGlyph && s.gravity == 0) {
                // 音符左右飘
                s.position.x += std::sin(s.age * 5 + s.noteHue * 6) * 14 * dt;
            }
            if (s.age >= s.lifetime) {
                sparkles.erase(sparkles.begin() + static_cast<std::ptrdiff_t>(n));
            }
        }
    }

private:
    // MARK: - Music Notes

    /// 每两拍从耳机罩附近冒一个音符；只有音乐播放器才冒（视频/游戏只戴耳机）
    void spawnMusicNotesIfNeeded() {
        if (isAudioQuiet) return;
        if (!(isListeningToMusicApp && headphonesOn.value > 0.8f)) return;
        const int beatIndex = static_cast<int>(beatPhase / (2 * kPi));
        // 相位校正可能让拍号短暂回退一格，只在拍号前进时才冒音符
        // 舒缓的歌四拍冒一个音符，激烈的两拍一个
        const int every = musicArousal < 0.4f ? 4 : 2;
        if (!(beatIndex > lastNoteBeat && beatIndex % every == 0)) return;
        lastNoteBeat = beatIndex;
        static const char* const glyphs[] = {"♪", "♫", "♬", "♩"};
        const bool fromLeft = (beatIndex / every) % 2 == 0;
        const float headX = CatPhysics::seatAnchor.x + bodyShiftX.value;
        sparkles.push_back(PurrSparkle{Pt{headX + (fromLeft ? -50.0f : 42.0f), 112 + headOffsetY.value},
                                       Pt{fromLeft ? -9.0f : 9.0f, -30}, 0, 1.8f, false,
                                       std::string(glyphs[randomInt(0, 3)]), randomFloat(0, 1)});
        if (sparkles.size() > 24) {
            sparkles.erase(sparkles.begin(), sparkles.begin() + static_cast<std::ptrdiff_t>(sparkles.size() - 24));
        }
    }

    // MARK: - Hearts

    /// 慢眨眼时冒一颗小爱心
    void spawnHeart() {
        const float headX = CatPhysics::seatAnchor.x + bodyShiftX.value;
        sparkles.push_back(PurrSparkle{Pt{headX + 30, 82 + headOffsetY.value}, Pt{6, -24}, 0, 1.8f, false,
                                       std::string("♥"), 0.96f});
    }

    // MARK: - Confetti

    /// 任务完成：从头顶炸出一把彩带
    void spawnConfetti() {
        static const char* const glyphs[] = {"●", "■", "▲", "✦", "♥"};
        const float headX = CatPhysics::seatAnchor.x + bodyShiftX.value;
        for (int i = 0; i < 22; ++i) {
            const float angle = randomFloat(-kPi * 0.92f, -kPi * 0.08f);
            const float speed = randomFloat(90, 170);
            sparkles.push_back(PurrSparkle{Pt{headX + randomFloat(-12, 12), 78},
                                           Pt{std::cos(angle) * speed, std::sin(angle) * speed}, 0,
                                           randomFloat(1.3f, 2.0f), false, std::string(glyphs[randomInt(0, 4)]),
                                           randomFloat(0, 1), 210, randomFloat(-8, 8)});
        }
        if (sparkles.size() > 48) {
            sparkles.erase(sparkles.begin(), sparkles.begin() + static_cast<std::ptrdiff_t>(sparkles.size() - 48));
        }
    }
};

// MARK: - Hit Test（CatRenderer.hitTest 的实现）

namespace catphysics_detail {
/// CGRect.contains：右、下边界不含（Geometry.hpp 的 Rect::contains 两头都含）
inline bool cgRectContains(const Rect& r, Pt p) {
    return p.x >= r.minX() && p.x < r.maxX() && p.y >= r.minY() && p.y < r.maxY();
}
}  // namespace catphysics_detail

/// Hit test in 360x320 logical canvas coordinates for smart click-through & petting.
inline CatHitZone catHitTest(Pt p, const CatPhysics& physics, bool showPermissionPill) {
    if (showPermissionPill && catphysics_detail::cgRectContains(catPermissionPillRect.insetBy(-4, -4), p)) {
        return CatHitZone::permissionPill;
    }
    // 小猫不在座位上：没有可摸、可拖的地方
    if (physics.catAway) return CatHitZone::none;
    const auto& petID=CatSettings::shared().customPetID;
    if (petID=="siamese-v2" || petID=="calico-v2" || petID=="tiger-v2") {
        if (std::hypot((p.x-physics.vectorHead.x)/64,(p.y-physics.vectorHead.y)/56)<=1) return CatHitZone::head;
        if (std::hypot((p.x-177)/65,(p.y-194)/63)<=1 || Rect{35,238,256,48}.contains(p)) return CatHitZone::body;
        return CatHitZone::none;
    }

    const float cx = CatPhysics::seatAnchor.x + physics.bodyShiftX.value;
    const float breath = std::sin(physics.time * 2.1f) * 1.6f;
    const float siameseLift = (CatSettings::shared().coatTheme == CatCoatTheme::siamese) ? -3.0f : 0.0f;
    const Pt headCenter{cx + physics.bodyTilt.value * 42, 124 + siameseLift + physics.headOffsetY.value + breath};

    // Head hit ellipse (strictly on the cat's head — never overlaps keyboard)
    const float hdx = (p.x - headCenter.x) / 44.0f;
    const float hdy = (p.y - headCenter.y) / 38.0f;
    if (hdx * hdx + hdy * hdy <= 1.0f) {
        return CatHitZone::head;
    }

    // Torso + keyboard area hit check
    const float bdx = (p.x - cx) / 58.0f;
    const float bdy = (p.y - 196.0f) / 56.0f;
    if (bdx * bdx + bdy * bdy <= 1.0f) {
        return CatHitZone::body;
    }

    // Mini keyboard & mouse area (allows dragging by grabbing keyboard too)
    const Rect kbRect{58, 232, 236, 64};
    if (catphysics_detail::cgRectContains(kbRect, p)) {
        return CatHitZone::body;
    }

    return CatHitZone::none;
}

}  // namespace coolcat
