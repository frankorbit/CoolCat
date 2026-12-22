#pragma once
// Sources/SettingsWindow.swift 的各个分页：通用、外观、互动、亲密度、音乐、生活陪伴、会议模式、Claude Code、Codex、
// Antigravity，外加 Windows 版多出来的「关于」。每页一个函数，按此刻的状态生成一份 PageSpec（见 SettingsWindowKit.hpp），
// 设置窗口每秒、以及每次你动了什么之后重新生成一遍。
// 改设置一律走 CatSettings::shared().setX(…)（和 macOS 同一套键名）；要 App 层配合的（窗口大小、串门登记、hook、
// 管理员身份……）走 SettingsHost，由 main.cpp 实现（macOS 的 AppDelegate: SettingsHost）。
#include <windows.h>
#include <commdlg.h>
#include <shellapi.h>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <functional>
#include <optional>
#include <sstream>
#include <string>
#include <vector>
#include "../core/Core.hpp"
#include "../core/AgentControl.hpp"
#include "../core/BeatCalibration.hpp"
#include "../core/ClaudeBridge.hpp"
#include "FileKickWin.hpp"
#include "MusicWin.hpp"
#include "SettingsCatArt.hpp"
#include "SettingsWindowKit.hpp"
#include "CloudVisitWin.hpp"

namespace coolcat {
namespace settingsui {

// MARK: - Host

/// 设置里看到的一位同事（macOS VisitPeerSummary）
struct VisitPeerSummary {
    std::string id;
    std::string name;
    bool acceptsLetters = false;
    VisitDoorMode door = VisitDoorMode::open;
    /// 关着门但等得了敲门（对方版本够新）
    bool canKnock = false;
};

enum class SettingsDemo {
    typing, life, meeting, claude, codex, agy, gift, roam, peek, nap, hop, holiday, sign, knock,
    visit, visitFullScreen, visitUrgent
};

/// 设置面板需要 App 层做的事（macOS 的 protocol SettingsHost）；面板本身只负责展示和改 CatSettings
class SettingsHost {
public:
    virtual ~SettingsHost() = default;

    virtual CatPhysics& physics() = 0;
    virtual bool petVisible() const = 0;
    virtual void setPetVisible(bool visible) = 0;
    virtual bool autoStartEnabled() const = 0;
    virtual void setAutoStartEnabled(bool enabled) = 0;
    /// 尺寸：桌面猫窗口按新大小重排（底边中点不动）
    virtual void applyScale(float scale) = 0;
    /// 「在全屏游戏 / 应用上方显示」变了：客人猫、气泡重新决定要不要一直往前顶
    virtual void applyWindowBehavior() = 0;
    /// 设置窗口直接改了 CatSettings：main.cpp 的 ShellSettings 镜像重新读一遍（不然下次存位置时会把旧值写回去）
    virtual void shellSettingsChanged() = 0;
    virtual void resetPetPosition() = 0;
    /// 重启 CoolCat（新进程接替这一个，起来后再打开设置）
    virtual void relaunch() = 0;

    // Windows 外壳
    virtual bool alwaysOnTop() const = 0;
    virtual void setAlwaysOnTop(bool on) = 0;
    virtual void setFullClickThrough(bool on) = 0;
    virtual bool runAsAdmin() const = 0;
    virtual void setRunAsAdmin(bool on) = 0;
    virtual bool isElevated() const = 0;
    /// 最近 10 分钟里前台有过以管理员身份运行的游戏（键盘被 Windows 拦了）
    virtual bool keysRecentlyBlocked() const = 0;
    virtual void relaunchAsAdmin() = 0;
    virtual bool rawInputActive() const = 0;
    virtual int keystrokesToday() const = 0;
    virtual int currentKPM() const = 0;
    virtual std::string appVersion() const = 0;
    virtual std::wstring releasesPageURL() const = 0;
    virtual HICON appIcon() const = 0;

    // 编程助手
    virtual void install(CodingAgent agent) = 0;
    virtual void uninstall(CodingAgent agent) = 0;

    virtual void runDemo(SettingsDemo demo) = 0;
    virtual void feedPet() = 0;
    /// 窗口跳台现在的情况：几处能跳，或者为什么一处都没有
    virtual std::string roamPlatformStatus() const = 0;

    // 串门
    /// 串门开关、小猫名字变了：重新登记（设置窗口自己做了「停手 0.6 秒再生效」）
    virtual void visitSettingsChanged() = 0;
    virtual void setVisitDoor(VisitDoorMode door) = 0;
    virtual void setFocusMode(bool on) = 0;
    virtual std::string meetingStatus() const { return "未检测到会议"; }
    virtual std::vector<VisitPeerSummary> visitPeers() const = 0;
    /// 局域网出了什么问题；nullopt = 正常
    virtual std::optional<std::string> visitProblem() const = 0;
    virtual void visit(const std::string& peerID) = 0;
    virtual void launchShortcut(const std::string& key) = 0;
    virtual void sendNote(const std::string& peerID) = 0;
};

// MARK: - 分页

enum class SettingsPane { shortcuts, general, appearance, interaction, social, bond, music, life, meeting, claude, codex, agy, about };

inline const std::vector<SettingsPane>& SettingsPaneAllCases() {
    static const std::vector<SettingsPane> all = {
        SettingsPane::shortcuts, SettingsPane::appearance, SettingsPane::general, SettingsPane::interaction, SettingsPane::social, SettingsPane::bond,
        SettingsPane::music,   SettingsPane::life,       SettingsPane::meeting,     SettingsPane::claude,
        SettingsPane::codex,   SettingsPane::agy,        SettingsPane::about};
    return all;
}

inline const char* paneTitle(SettingsPane pane) {
    switch (pane) {
        case SettingsPane::shortcuts: return "快捷入口";
        case SettingsPane::general: return "通用";
        case SettingsPane::appearance: return "外观";
        case SettingsPane::interaction: return "互动";
        case SettingsPane::social: return "公网社交";
        case SettingsPane::bond: return "亲密度";
        case SettingsPane::music: return "音乐";
        case SettingsPane::life: return "生活陪伴";
        case SettingsPane::meeting: return "会议模式";
        case SettingsPane::claude: return "Claude Code";
        case SettingsPane::codex: return "Codex";
        case SettingsPane::agy: return "Antigravity";
        case SettingsPane::about: return "关于";
    }
    return "";
}

/// 侧栏图标的底色（和 macOS 的 tint 一样）
inline COLORREF paneTint(SettingsPane pane) {
    auto rgb = [](double r, double g, double b) {
        return RGB(static_cast<int>(r * 255), static_cast<int>(g * 255), static_cast<int>(b * 255));
    };
    switch (pane) {
        case SettingsPane::shortcuts: return rgb(1.0,0.56,0.14);
        case SettingsPane::general: return rgb(0.55, 0.56, 0.60);
        case SettingsPane::appearance: return rgb(0.98, 0.58, 0.20);
        case SettingsPane::interaction: return rgb(0.26, 0.62, 0.98);
        case SettingsPane::social: return rgb(0.16, 0.62, 0.58);
        case SettingsPane::bond: return rgb(0.96, 0.38, 0.55);
        case SettingsPane::music: return rgb(0.98, 0.30, 0.35);
        case SettingsPane::life: return rgb(0.42, 0.40, 0.90);
        case SettingsPane::meeting: return rgb(0.20, 0.74, 0.45);
        case SettingsPane::claude: return rgb(0.85, 0.47, 0.34);
        case SettingsPane::codex: return rgb(0.16, 0.17, 0.20);
        case SettingsPane::agy: return rgb(0.18, 0.51, 1.0);
        case SettingsPane::about: return rgb(0.35, 0.45, 0.60);
    }
    return rgb(0.5, 0.5, 0.5);
}

/// 侧栏图标里的白色小字（SF Symbols 没有：用单色 emoji / 符号）
inline const wchar_t* paneGlyph(SettingsPane pane) {
    switch (pane) {
        case SettingsPane::shortcuts: return L"▦";
        case SettingsPane::general: return L"⚙";      // ⚙
        case SettingsPane::appearance: return L"\U0001F3A8";  // 🎨
        case SettingsPane::interaction: return L"\U0001F446";  // 👆
        case SettingsPane::social: return L"🌐";
        case SettingsPane::bond: return L"❤";         // ❤
        case SettingsPane::music: return L"♪";        // ♪
        case SettingsPane::life: return L"\U0001F319";     // 🌙
        case SettingsPane::meeting: return L"\U0001F4F9";  // 📹
        case SettingsPane::claude: return L"✳";       // ✳
        case SettingsPane::codex: return L"</>";
        case SettingsPane::agy: return L"⚛";          // ⚛
        case SettingsPane::about: return L"i";
    }
    return L"";
}

// MARK: - 节拍校准

/// macOS BeatCalibrationModel：节拍灯、锁拍统计、跟拍校准流程、按设备的偏移。音乐页开着时 30fps tick
class BeatCalibrationModel {
public:
    enum class Stage { idle, collecting, result };

    Stage stage = Stage::idle;
    int collected = 0;
    std::string resultText;
    bool resultSuccess = false;
    float flash = 0;
    std::string stats = "放首歌就有数据";
    std::string device = "—";
    bool canCalibrate = false;

    bool isCollecting() const { return stage == Stage::collecting; }

    double offsetMs() const { return BeatOffsetStore::shared().offsetMs(deviceUID_); }

    void setOffsetMs(double value) { BeatOffsetStore::shared().setOffsetMs(std::round(value / 10) * 10, deviceUID_); }

    void tick(const CatPhysics& physics, double now) {
        const bool live = physics.audio.isLive && physics.isEnjoyingMusic();
        if (live) {
            // 节拍灯：正好在小猫的拍点上最亮，四分之一拍内暗下去
            const double position = physics.beatPosition(now);
            flash = static_cast<float>(std::max(0.0, 1 - (position - std::floor(position)) * 4));
        } else {
            flash = 0;
        }
        if (now - lastStatsUpdate_ <= 0.5) return;
        lastStatsUpdate_ = now;
        const AudioSpectrumSnapshot& snapshot = physics.audio;
        deviceUID_ = snapshot.outputDeviceUID;
        device = snapshot.isLive ? snapshot.outputDeviceName.value_or("未知设备") + " · 系统报告延迟 " +
                                       std::to_string(static_cast<int>(snapshot.outputLatency * 1000)) + " ms"
                                 : "等音乐响起";
        canCalibrate = physics.canCalibrateBeat();
        const std::optional<BeatLockSummary> summary = physics.currentLockSummary();
        if (summary && live) {
            const char* state = physics.beatIsSteady()
                                    ? "卡点中"
                                    : (physics.beatTempoStable() ? "跟拍中（相位不太准，动作放软）" : "找拍子中");
            char text[200];
            std::snprintf(text, sizeof(text), "%s · 锁拍 %.0f%% · 抖动 %.0f ms · %.0f BPM", state,
                          summary->lockRatio() * 100, summary->meanAbsMs, summary->bpm);
            stats = text;
        } else {
            stats = live ? "统计中…" : "放首歌就有数据";
        }
    }

    void begin(const CatPhysics& physics) {
        if (!physics.canCalibrateBeat()) {
            finish("先放一首鼓点清楚的歌，等小猫戴上耳机、跟上拍子再来", false);
            return;
        }
        calibrator_.reset();
        collected = 0;
        stage = Stage::collecting;
    }

    void cancel() {
        if (stage == Stage::collecting) stage = Stage::idle;
    }

    /// 按空格那一刻（mediaTime）：用按键消息的时间戳，不用按钮回调（鼠标点按钮要松开才触发，会晚 100ms 左右）
    void recordTap(const CatPhysics& physics, double timestamp) {
        if (stage != Stage::collecting) return;
        calibrator_.record(physics.beatPosition(timestamp), physics.secondsPerBeat());
        const BeatTapCalibrator::Outcome outcome = calibrator_.outcome();
        switch (outcome.kind) {
            case BeatTapCalibrator::Outcome::Kind::needMore: collected = calibrator_.count(); break;
            case BeatTapCalibrator::Outcome::Kind::done: {
                const double ms = outcome.offsetSeconds * 1000;
                const double before = offsetMs();
                setOffsetMs(before + ms);
                const double after = offsetMs();
                char fix[96];
                if (std::fabs(ms) < 15) {
                    std::snprintf(fix, sizeof(fix), "已经很准了");
                } else {
                    std::snprintf(fix, sizeof(fix), "已经帮你修正（%d → %d ms）", static_cast<int>(before),
                                  static_cast<int>(after));
                }
                char text[256];
                std::snprintf(text, sizeof(text), "小猫比你听到的%s %.0f ms，%s。你按得很稳（±%.0f ms）",
                              ms >= 0 ? "早" : "晚", std::fabs(ms), fix, outcome.spreadMs);
                finish(text, true);
                break;
            }
            case BeatTapCalibrator::Outcome::Kind::inconsistent: {
                char text[160];
                std::snprintf(text, sizeof(text), "按得有点散（±%.0f ms），跟着底鼓「咚」那一下再试一次", outcome.spreadMs);
                finish(text, false);
                break;
            }
            case BeatTapCalibrator::Outcome::Kind::offBeat:
                finish("好像都按在两拍中间了（反拍）。跟着底鼓「咚」那一下再试一次", false);
                break;
        }
    }

private:
    std::optional<std::string> deviceUID_;
    BeatTapCalibrator calibrator_;
    double lastStatsUpdate_ = -10;

    void finish(std::string text, bool success) {
        stage = Stage::result;
        resultText = std::move(text);
        resultSuccess = success;
    }
};

// MARK: - 上下文

/// 页面函数用到的东西：App 层、面板自己的状态（输入到一半的常用带话、列表选中项、节拍校准、缩略图缓存）
struct SettingsContext {
    explicit SettingsContext(SettingsHost& h) : host(h) {}

    SettingsHost& host;
    /// 弹对话框用的父窗口（设置窗口）
    HWND owner = nullptr;
    CoatThumbnails thumbnails;
    BeatCalibrationModel beat;
    std::string noteDraft;
    std::string cloudUsername, cloudPassword, cloudFriend, cloudSearch;
    int noteSelection = -1;
    /// 改名字、开关串门：停手 0.6 秒再重新登记（不是每敲一个字就登记一次）
    std::function<void()> scheduleVisitApply;
};

// MARK: - 小工具

/// 「…前」（macOS 用 RelativeDateTimeFormatter）
inline std::string relativeAgo(Date date) {
    const double seconds = std::max(0.0, coolcat::now() - date);
    if (seconds < 60) return "刚刚";
    if (seconds < 3600) return std::to_string(static_cast<int>(seconds / 60)) + " 分钟前";
    if (seconds < 86400) return std::to_string(static_cast<int>(seconds / 3600)) + " 小时前";
    return std::to_string(static_cast<int>(seconds / 86400)) + " 天前";
}

inline void showMessage(HWND owner, const std::string& title, const std::string& text, UINT icon = MB_ICONINFORMATION) {
    MessageBoxW(owner, wide(text).c_str(), wide(title).c_str(), MB_OK | icon);
}

inline void openInShell(const std::wstring& target) {
    ShellExecuteW(nullptr, L"open", target.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
}

inline Section section(std::string title, std::string footer = {}) {
    Section s;
    s.title = std::move(title);
    s.footer = std::move(footer);
    return s;
}

/// 「是 / 否」之外的状态行：已解锁 / 🔒 Lv2
inline Row unlockRow(std::string key, std::string title, std::string subtitle, int need, int level,
                     std::vector<std::string> buttons = {}, std::function<void(int)> onPress = nullptr) {
    Row r = actionRow(std::move(key), std::move(title), std::move(subtitle), std::move(buttons), std::move(onPress),
                      level >= need ? "已解锁" : "🔒 Lv" + std::to_string(need),
                      level >= need ? Tone::green : Tone::secondary);
    return r;
}

// MARK: - 通用

inline PageSpec generalPage(SettingsContext& ctx) {
    SettingsHost& host = ctx.host;
    PageSpec page;
    page.title = paneTitle(SettingsPane::general);
    static const std::vector<std::pair<const char*, float>> scales = {
        {"迷你", 0.65f}, {"偏小", 0.85f}, {"标准", 1.0f}, {"偏大", 1.25f}, {"超大", 1.5f}};
    const float scale = CatSettings::shared().scale;
    int scaleIndex = 2;
    for (size_t i = 0; i < scales.size(); ++i) {
        if (std::fabs(scales[i].second - scale) < std::fabs(scales[static_cast<size_t>(scaleIndex)].second - scale)) {
            scaleIndex = static_cast<int>(i);
        }
    }

    Section cat = section("小猫");
    cat.rows.push_back(toggleRow("visible", "显示小猫", "", host.petVisible(), [&host](bool on) { host.setPetVisible(on); }));
    Row size;
    size.kind = Row::Kind::slider;
    size.key = "scale";
    size.title = "尺寸";
    size.minValue = 0;
    size.maxValue = static_cast<int>(scales.size()) - 1;
    size.position = scaleIndex;
    size.value = scales[static_cast<size_t>(scaleIndex)].first;
    size.valueTone = Tone::primary;
    size.sliderWidthDip = 220;
    size.onSlide = [&host](int i) {
        if (i >= 0 && i < static_cast<int>(scales.size())) host.applyScale(scales[static_cast<size_t>(i)].second);
    };
    cat.rows.push_back(std::move(size));
    cat.rows.push_back(actionRow("position", "位置", "拖动小猫可以随意摆放", {"重置到右下角"},
                                 [&host](int) { host.resetPetPosition(); }));
    page.sections.push_back(std::move(cat));

    const CatSettings& settings = CatSettings::shared();
    Section window = section("窗口");
    window.rows.push_back(toggleRow("clickThrough", "完全鼠标穿透",
                                    "点击直接穿过小猫；按住 Alt 可临时右键、拖动；Ctrl+Alt+Shift+P 随时开关",
                                    settings.fullClickThrough, [&host](bool on) { host.setFullClickThrough(on); }));
    window.rows.push_back(toggleRow("fullScreenOverlay", "在全屏游戏 / 应用上方显示",
                                    "串门来的客人猫、带话气泡也一直压在全屏窗口上面", settings.fullScreenOverlay,
                                    [&host](bool on) {
                                        CatSettings::shared().setFullScreenOverlay(on);
                                        host.applyWindowBehavior();
                                    }));
    window.rows.push_back(toggleRow("alwaysOnTop", "窗口置顶显示",
                                    "小猫总在别的窗口上面；全屏游戏把它盖住时会自己重新顶上来", host.alwaysOnTop(),
                                    [&host](bool on) { host.setAlwaysOnTop(on); }));
    window.rows.push_back(toggleRow("autostart", "开机自动启动", "", host.autoStartEnabled(),
                                    [&host](bool on) { host.setAutoStartEnabled(on); }));
    page.sections.push_back(std::move(window));

    const bool blocked = host.keysRecentlyBlocked() && !host.isElevated();
    Section status = section("状态",
                             "以管理员身份运行的游戏（还有不少反作弊程序）会让 Windows 把它的键盘输入藏起来，小猫只看得到鼠标："
                             "点「以管理员身份重新启动」就好。");
    {
        std::string subtitle = host.rawInputActive() ? "硬件级全状态监听中（Raw Input：游戏 / 打字）" : "Raw Input 没启动起来";
        if (blocked) subtitle += "\n⚠️ 刚才的游戏以管理员权限运行，键盘被 Windows 拦下了";
        Row keyboard = actionRow("keyboard", "键盘监听", subtitle,
                                 blocked ? std::vector<std::string>{"以管理员身份重新启动"} : std::vector<std::string>{},
                                 [&host](int) { host.relaunchAsAdmin(); });
        if (!blocked) {
            keyboard.value = host.rawInputActive() ? "正常" : "未启动";
            keyboard.valueTone = host.rawInputActive() ? Tone::green : Tone::orange;
        }
        status.rows.push_back(std::move(keyboard));
    }
    status.rows.push_back(infoRow("today", "今日",
                                  "击键 " + std::to_string(host.keystrokesToday()) + " · KPM " +
                                      std::to_string(host.currentKPM()) + " · 摸猫 " +
                                      std::to_string(host.physics().totalPetSessions) + " 次"));
    status.rows.push_back(actionRow("relaunch", "重启 CoolCat", "", {"重启"}, [&host](int) { host.relaunch(); }));
    status.rows.push_back(infoRow("version", "版本", "CoolCat v" + host.appVersion()));
    page.sections.push_back(std::move(status));

    // Windows 才有的：管理员身份、右键菜单、「发送到」、全局快捷键
    Section windows = section("Windows");
    if (host.isElevated()) {
        windows.rows.push_back(infoRow("admin", "管理员身份", "✓ 已以管理员身份运行", Tone::green,
                                       "以管理员权限运行的游戏里按的键也听得到"));
    } else {
        windows.rows.push_back(actionRow("admin", "以管理员身份重新启动",
                                         "游戏里键盘没反应时点这里（Windows 会弹一次 UAC 确认）", {"重新启动"},
                                         [&host](int) { host.relaunchAsAdmin(); }));
    }
    windows.rows.push_back(toggleRow("runAsAdmin", "每次启动都以管理员身份运行", "开机自启时也会弹 UAC 确认",
                                     host.runAsAdmin(), [&host](bool on) { host.setRunAsAdmin(on); }));
    windows.rows.push_back(toggleRow(
        "contextMenu", "右键菜单里放「CoolCat 小猫踢飞」",
        "资源管理器里右键文件就有（Windows 11 在「显示更多选项」里，或者 Shift+右键）：小猫跑过去一脚把它踢进回收站（能还原）",
        FileKickWin::isContextMenuInstalled(), [&ctx](bool on) {
            Defaults::standard().setBool(FileKickWin::contextMenuEnabledKey, on);
            const bool ok = on ? FileKickWin::installContextMenu() : FileKickWin::removeContextMenu();
            if (!ok) showMessage(ctx.owner, "CoolCat", on ? "没能把「CoolCat 小猫踢飞」加进右键菜单。" : "没能从右键菜单里拿掉「CoolCat 小猫踢飞」。",
                                 MB_ICONWARNING);
        }));
    windows.rows.push_back(toggleRow(
        "sendTo", "右键「发送到」里放「CoolCat 小猫踢飞」",
        "资源管理器里右键文件 → 发送到 →「CoolCat 小猫踢飞」：小猫跑过去一脚把它踢进回收站（能还原）",
        FileKickWin::isSendToShortcutInstalled(), [&ctx](bool on) {
            const bool ok = on ? FileKickWin::installSendToShortcut() : FileKickWin::removeSendToShortcut();
            if (!ok) showMessage(ctx.owner, "CoolCat", on ? "没能建好「发送到」里的快捷方式。" : "没能删掉「发送到」里的快捷方式。",
                                 MB_ICONWARNING);
        }));
    windows.rows.push_back(infoRow("hotkey", "全局快捷键", "Ctrl+Alt+Shift+P：开 / 关完全鼠标穿透"));
    windows.rows.push_back(infoRow("wake", "找不到小猫时", "再双击一次 CoolCat.exe：取消穿透、把小猫叫出来"));
    page.sections.push_back(std::move(windows));
    return page;
}

// MARK: - 外观

inline void selectCoat(SettingsContext& ctx, const CoatOption& option) {
    if (option.isPet) {
        if (const std::optional<PetSpec> spec = PetLibrary::shared().pet(option.petID)) PetLibrary::shared().select(&*spec);
    } else {
        // 选回经典猫：清掉新猫的选择，配上招牌瞳色（之后仍可单独改）
        PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
        CatSettings::shared().setCoatTheme(option.coat);
        CatSettings::shared().setEyeTheme(signatureEye(option.coat));
    }
    ctx.host.shellSettingsChanged();
}

/// 导入一份 PetSpec JSON（Windows 版多的）：校验 → 存进 %APPDATA%\CoolCat\pets → 选上它
inline void importCustomPet(SettingsContext& ctx) {
    wchar_t file[MAX_PATH * 4] = L"";
    OPENFILENAMEW ofn = {};
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = ctx.owner;
    ofn.lpstrFilter = L"猫咪配置 (*.json)\0*.json\0所有文件 (*.*)\0*.*\0\0";
    ofn.lpstrFile = file;
    ofn.nMaxFile = static_cast<DWORD>(sizeof(file) / sizeof(file[0]));
    ofn.lpstrTitle = L"导入猫咪 JSON";
    ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR | OFN_EXPLORER | OFN_HIDEREADONLY;
    if (!GetOpenFileNameW(&ofn)) return;
    std::ifstream in(std::filesystem::path(file), std::ios::binary);
    if (!in) {
        showMessage(ctx.owner, "导入失败", "读不了这个文件。", MB_ICONWARNING);
        return;
    }
    std::ostringstream buffer;
    buffer << in.rdbuf();
    std::string parseError;
    const std::optional<Json> json = Json::parse(buffer.str(), &parseError);
    if (!json) {
        showMessage(ctx.owner, "导入失败", "不是合法的 JSON：" + parseError, MB_ICONWARNING);
        return;
    }
    const std::optional<PetSpec> spec = PetSpec::decode(*json);
    if (!spec) {
        showMessage(ctx.owner, "导入失败", "缺少必填字段，或者字段类型不对（格式见 Resources/pets 里的内置猫）。",
                    MB_ICONWARNING);
        return;
    }
    PetLibrary& library = PetLibrary::shared();
    if (!library.isBuiltIn(spec->id) && library.pet(spec->id)) {
        const std::string ask = "已经有一只 id 是「" + spec->id + "」的自定义猫咪了，用这个文件替换它吗？";
        if (MessageBoxW(ctx.owner, wide(ask).c_str(), L"导入猫咪", MB_YESNO | MB_ICONQUESTION) != IDYES) return;
    }
    const PetLibraryResult<std::filesystem::path> saved = library.saveCustomPet(*spec);
    if (!saved) {
        showMessage(ctx.owner, "导入失败", saved.error->errorDescription(), MB_ICONWARNING);
        return;
    }
    ctx.thumbnails.invalidateCustom();
    if (const std::optional<PetSpec> stored = library.pet(spec->id)) library.select(&*stored);
    ctx.host.shellSettingsChanged();
}

inline void deleteCustomPet(SettingsContext& ctx, const std::string& id) {
    PetLibrary& library = PetLibrary::shared();
    const std::optional<PetSpec> spec = library.pet(id);
    const std::string name = spec ? spec->name : id;
    const std::string ask = "删掉自定义猫咪「" + name + "」？\n会删除文件 " + library.customFileURL(id).u8string() +
                            "，不能撤销。";
    if (MessageBoxW(ctx.owner, wide(ask).c_str(), L"删除猫咪", MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES) {
        return;
    }
    const PetLibraryResult<bool> result = library.deleteCustomPet(id);
    if (!result) showMessage(ctx.owner, "删除失败", result.error->errorDescription(), MB_ICONWARNING);
    ctx.thumbnails.invalidateCustom();
    ctx.host.shellSettingsChanged();
}

inline void revealCustomPetFolder(SettingsContext& ctx) {
    const std::filesystem::path dir = PetLibrary::customDirectoryURL();
    if (dir.empty()) {
        showMessage(ctx.owner, "CoolCat", "没有数据目录。", MB_ICONWARNING);
        return;
    }
    std::error_code ec;
    std::filesystem::create_directories(dir, ec);
    openInShell(dir.wstring());
}

inline PageSpec appearancePage(SettingsContext& ctx) {
    PageSpec page;
    page.title = paneTitle(SettingsPane::appearance);
    const CatSettings& settings = CatSettings::shared();

    Section preview;
    preview.plain = true;
    Row view;
    view.kind = Row::Kind::view;
    view.key = "preview";
    view.heightDip = 220;
    view.makeView = [](HWND parent) { return CatPreviewView::create(parent); };
    preview.rows.push_back(std::move(view));
    page.sections.push_back(std::move(preview));

    Section cat = section("小猫");
    Row name;
    name.kind = Row::Kind::edit;
    name.key = "name";
    name.title = "名字";
    name.subtitle = "去同事家串门时顶在头上；不取就用品种名";
    name.text = settings.catName;
    name.placeholder = CatProfileMine().breed;
    name.maxChars = CatProfile::maxNameLength * 2;
    name.editWidthDip = 160;
    name.onText = [&ctx](const std::string& text) {
        CatSettings::shared().setCatName(text);
        if (ctx.scheduleVisitApply) ctx.scheduleVisitApply();
    };
    cat.rows.push_back(std::move(name));

    Row coats;
    coats.kind = Row::Kind::tiles;
    coats.key = "coats";
    coats.title = "猫咪";
    coats.tileMinDip = 84;
    coats.tileMaxDip = 110;
    coats.tileHeightDip = 104;
    const std::vector<CoatOption> options = CoatOption::all();
    const CoatOption current = CoatOption::current();
    for (const CoatOption& option : options) {
        Tile tile;
        tile.label = option.name();
        tile.selected = option == current;
        tile.stamp = option.key() + "|" + tile.label;
        tile.paint = [&ctx, option, label = tile.label](const PaintContext& pc, const RECT& r, const Tile& t, bool focused) {
            paintCoatTile(pc, r, ctx.thumbnails.image(option, pc.fonts.scale), label, t.selected, focused);
        };
        coats.tiles.push_back(std::move(tile));
    }
    coats.onPress = [&ctx, options](int i) {
        if (i >= 0 && i < static_cast<int>(options.size())) selectCoat(ctx, options[static_cast<size_t>(i)]);
    };
    cat.rows.push_back(std::move(coats));

    if (const std::optional<PetSpec> pet = PetLibrary::shared().active()) {
        // 新猫有自己的招牌瞳色：只显示，不能改
        Row eye = infoRow("eye", "瞳色", "", Tone::secondary, pet->name + "有自己的招牌瞳色");
        const Color color = pet->eyeColor();
        eye.trailingPaintDip = 22;
        eye.trailingPaint = [color](const PaintContext& pc, const RECT& r) {
            paintEyeSwatch(pc, r, color, false, true, false);
        };
        cat.rows.push_back(std::move(eye));
    } else {
        Row eye;
        eye.kind = Row::Kind::tiles;
        eye.key = "eye";
        eye.title = "瞳色";
        eye.subtitle = rawValue(settings.eyeTheme);
        eye.tilesInline = true;
        eye.tileMinDip = 30;
        eye.tileHeightDip = 30;
        for (EyeColorTheme theme : EyeColorThemeAllCases()) {
            Tile tile;
            tile.label = rawValue(theme);
            tile.selected = settings.eyeTheme == theme;
            tile.stamp = rawValue(theme);
            const Color color = primaryColor(theme);
            tile.paint = [color](const PaintContext& pc, const RECT& r, const Tile& t, bool focused) {
                paintEyeSwatch(pc, r, color, t.selected, t.enabled, focused);
            };
            eye.tiles.push_back(std::move(tile));
        }
        eye.onPress = [&ctx](int i) {
            const std::vector<EyeColorTheme>& all = EyeColorThemeAllCases();
            if (i < 0 || i >= static_cast<int>(all.size())) return;
            CatSettings::shared().setEyeTheme(all[static_cast<size_t>(i)]);
            ctx.host.shellSettingsChanged();
        };
        cat.rows.push_back(std::move(eye));
    }
    cat.rows.push_back(infoRow("accessory", "装扮", coolcat::title(settings.accessory), Tone::secondary,
                               "在「亲密度」里随等级解锁"));
    page.sections.push_back(std::move(cat));

    // Windows 版多的：导入 / 删除自定义猫（macOS 版靠 ctl 命令行和直接放文件）
    const std::filesystem::path customDir = PetLibrary::customDirectoryURL();
    Section custom = section("自定义猫咪",
                             "PetSpec JSON（字段和 macOS 版、`CoolCat.exe ctl` 用的一样），存在 " + customDir.u8string() +
                                 "；导入后出现在上面的「猫咪」里。");
    custom.rows.push_back(actionRow("import", "导入猫咪 JSON…", "选一个 .json 文件，校验通过就存进自定义文件夹并换上它",
                                    {"导入…", "打开文件夹"}, [&ctx](int i) {
                                        if (i == 0) {
                                            importCustomPet(ctx);
                                        } else {
                                            revealCustomPetFolder(ctx);
                                        }
                                    }));
    const std::vector<PetSpec>& customs = PetLibrary::shared().customPets();
    if (customs.empty()) {
        custom.rows.push_back(textRow("noCustom", "还没有自定义猫咪"));
    }
    for (const PetSpec& spec : customs) {
        const std::string id = spec.id;
        custom.rows.push_back(actionRow("custom:" + id, "「" + spec.name + "」", "id：" + id, {"删除"},
                                        [&ctx, id](int) { deleteCustomPet(ctx, id); }));
    }
    page.sections.push_back(std::move(custom));

    Section holiday = section("节日");
    holiday.rows.push_back(toggleRow("holiday", "节日装扮 🎄",
                                     "12 月戴圣诞帽、送圣诞礼物；冬天下小雪、窗口顶积雪，小猫踩出脚印；平安夜和圣诞节会打招呼",
                                     settings.holidayDecor, [](bool on) { CatSettings::shared().setHolidayDecor(on); }));
    holiday.rows.push_back(actionRow("holidayDemo", "预览 30 秒", "现在不是 12 月也能先看看（窗口顶几秒就积满雪）",
                                     {"看看"}, [&ctx](int) { ctx.host.runDemo(SettingsDemo::holiday); }));
    page.sections.push_back(std::move(holiday));

    Section keyboard = section("键盘");
    std::vector<std::string> themes;
    int selected = 0;
    for (size_t i = 0; i < KeyboardThemeAllCases().size(); ++i) {
        themes.push_back(keyboardShortName(KeyboardThemeAllCases()[i]));
        if (KeyboardThemeAllCases()[i] == settings.keyboardTheme) selected = static_cast<int>(i);
    }
    keyboard.rows.push_back(segmentedRow("keyboardTheme", "配色", "", themes, selected, [&ctx](int i) {
        const std::vector<KeyboardTheme>& all = KeyboardThemeAllCases();
        if (i < 0 || i >= static_cast<int>(all.size())) return;
        CatSettings::shared().setKeyboardTheme(all[static_cast<size_t>(i)]);
        ctx.host.shellSettingsChanged();
    }));
    keyboard.rows.push_back(toggleRow("keyLegends", "显示键帽字符", "", settings.showKeyLegends, [&ctx](bool on) {
        CatSettings::shared().setShowKeyLegends(on);
        ctx.host.shellSettingsChanged();
    }));
    page.sections.push_back(std::move(keyboard));
    return page;
}

inline PageSpec shortcutsPage(SettingsContext& ctx) {
    const auto& settings=CatSettings::shared();
    PageSpec page;
    page.title=paneTitle(SettingsPane::shortcuts);
    auto menu=section("快捷菜单","关闭入口后，仍可在这里打开。右键小猫也能展开快捷菜单。");
    menu.rows.push_back(infoRow("fixed","桌面固定显示","邮件    八角笼    设置"));
    auto option=[&](std::string key,std::string label,bool value,void(CatSettings::*setter)(bool)) {
        auto row=toggleRow(key,label,"",value,[setter](bool on){(CatSettings::shared().*setter)(on);});
        row.buttons={"打开"};
        row.onOpen=[&ctx,key](int){ctx.host.launchShortcut(key);};
        menu.rows.push_back(std::move(row));
    };
    option("visit","串门",settings.showVisitShortcut,&CatSettings::setShowVisitShortcut);
    option("nest","小窝",settings.showNestShortcut,&CatSettings::setShowNestShortcut);
    option("shop","商店",settings.showShopShortcut,&CatSettings::setShowShopShortcut);
    option("breaker","桌面破坏赛",settings.showBreakerShortcut,&CatSettings::setShowBreakerShortcut);
    page.sections.push_back(std::move(menu));
    Section shortcuts=section("快捷键布局");
    shortcuts.rows.push_back(segmentedRow("shortcutTheme","菜单风格","",{"像素街机","美式漫画贴纸","奶油风"},
        settings.shortcutTheme,[](int i){ CatSettings::shared().setShortcutTheme(i); }));
    shortcuts.rows.push_back(segmentedRow("shortcutSide","靠近键盘哪一侧","",{"自动","左侧","右侧"},
        settings.shortcutSide,[](int i){ CatSettings::shared().setShortcutSide(i); }));
    auto adjustment=[&](std::string key, std::string title,int lo,int hi,int step,int value,
                        void (CatSettings::*setter)(int),const char* unit) {
        Row row;
        row.kind=Row::Kind::slider;
        row.key=key;
        row.title=title;
        row.value=std::to_string(value)+unit;
        row.minValue=0;
        row.maxValue=(hi-lo)/step;
        row.position=(value-lo)/step;
        row.onSlide=[=](int i){ (CatSettings::shared().*setter)(lo+i*step); };
        shortcuts.rows.push_back(std::move(row));
    };
    adjustment("shortcutSize","图标与面板大小",75,150,5,settings.shortcutSize,&CatSettings::setShortcutSize,"%");
    adjustment("shortcutGap","水平间距",-24,180,4,settings.shortcutGap,&CatSettings::setShortcutGap," pt");
    adjustment("shortcutLift","上下位置",-160,240,5,settings.shortcutLift,&CatSettings::setShortcutLift," pt");
    shortcuts.rows.push_back(actionRow("shortcutReset","快捷键布局","数值越大，离键盘越远或位置越高",{"恢复默认"},[](int){
        auto& s=CatSettings::shared();
        s.setShortcutSide(0); s.setShortcutSize(100); s.setShortcutGap(0); s.setShortcutLift(0);
    }));
    page.sections.push_back(std::move(shortcuts));
    return page;
}

// MARK: - 互动

inline PageSpec interactionPage(SettingsContext& ctx) {
    SettingsHost& host = ctx.host;
    const CatSettings& settings = CatSettings::shared();
    PageSpec page;
    page.title = paneTitle(SettingsPane::interaction);
    // 专注模式开着时，被它盖住的开关后面补一句说明
    auto focusModeNote = [&settings](const std::string& text) {
        return settings.focusMode ? "（🎯 专注模式开着：" + text + "）" : std::string();
    };

    Section play = section("和小猫玩");
    play.rows.push_back(toggleRow("pet", "摸头 / 摸背闭眼", "光标在小猫头上、背上来回划", settings.petInteraction,
                                  [&host](bool on) {
                                      CatSettings::shared().setPetInteraction(on);
                                      host.shellSettingsChanged();
                                  }));
    play.rows.push_back(toggleRow("cursorPlay", "光标逗猫",
                                  "在小猫身前慢慢晃光标：盯上 → 扭屁股 → 出爪拍；出门溜达时会追着光标满屏扑",
                                  settings.cursorPlay, [](bool on) { CatSettings::shared().setCursorPlay(on); }));
    play.rows.push_back(toggleRow("idle", "空闲时的小动作", "打哈欠、伸懒腰、踩奶、慢眨眼……", settings.idleAnimations,
                                  [](bool on) { CatSettings::shared().setIdleAnimations(on); }));
    play.rows.push_back(toggleRow("focusMode", "专注模式 🎯", CatSettings::focusModeHint, settings.focusMode,
                                  [&host](bool on) { host.setFocusMode(on); }));
    play.rows.push_back(toggleRow("roaming", "满屏漫游 🐾",
                                  "30 秒没打字就自己跳下键盘溜达、跳上窗口顶、躲到屏幕边偷看；"
                                  "你一打字就跑回来，Claude / Codex / Antigravity 等你批准时也会回来提醒；放歌时守在键盘前跟着节奏摇" +
                                      focusModeNote("暂不生效"),
                                  settings.roaming, [](bool on) { CatSettings::shared().setRoaming(on); },
                                  !settings.focusMode));
    play.rows.push_back(toggleRow("knockThings", "把东西推下桌 😼",
                                  "溜达时偶尔叼走你桌上的笔、橡皮、瓶盖，放到窗口边上，盯着看一会儿，再一下下拨下去" +
                                      focusModeNote("暂不生效"),
                                  settings.knockThings, [](bool on) { CatSettings::shared().setKnockThings(on); },
                                  !settings.focusMode));
    // 专注模式下陪番茄钟时还会去举牌：开关仍然有用，不置灰
    play.rows.push_back(toggleRow("agentSign", "举牌提醒 🙋",
                                  "Claude Code / Codex / Antigravity 等你批准、你又在看别的窗口时，小猫跑到那扇窗口顶上举牌；你一回应它就回家" +
                                      focusModeNote("只在陪番茄钟时去举牌"),
                                  settings.agentSign, [](bool on) { CatSettings::shared().setAgentSign(on); }));
    auto demo = [&host](SettingsDemo d) { return [&host, d](int) { host.runDemo(d); }; };
    play.rows.push_back(actionRow("signDemo", "举牌预览", "假装 agent 等你批准 20 秒，看小猫跑去你最前面的窗口", {"举牌"},
                                  demo(SettingsDemo::sign)));
    play.rows.push_back(actionRow("roamDemo", "现在去溜达一圈", "预览用：不等闲置，立刻出门（敲一下键盘就回来）", {"出发"},
                                  demo(SettingsDemo::roam)));
    play.rows.push_back(actionRow("peekDemo", "偷看一下 👀", "预览用：溜达时会随机躲到屏幕边外，只露脑袋和两只爪子偷看你",
                                  {"看看"}, demo(SettingsDemo::peek)));
    // 副标题实时显示现在有几处能跳、为什么一处都没有（每秒刷新）
    play.rows.push_back(actionRow("hopDemo", "窗口跳台 🪟", "预览用：把窗口当桌子跳来跳去。" + host.roamPlatformStatus(),
                                  {"跳吧"}, demo(SettingsDemo::hop)));
    play.rows.push_back(actionRow("napDemo", "打个盹 💤", "预览用：溜达时会随机找个地方（最爱窗口顶上）蜷成一团睡一会儿",
                                  {"睡吧"}, demo(SettingsDemo::nap)));
    play.rows.push_back(actionRow("knockDemo", "推东西 😼", "预览用：叼着一样小东西出门，跑到窗口边上把它推下去", {"推吧"},
                                  demo(SettingsDemo::knock)));
    page.sections.push_back(std::move(play));

    Section arena = section("八角笼");
    arena.rows.push_back(toggleRow("arenaGloveEffects", "正式赛拳套特效",
        "下战书时拳套飞出，收到挑战时飞入并展开战书，应战后双方击拳。关闭后仍可从擂台或串门菜单应战。",
        settings.arenaGloveEffects, [](bool on){ CatSettings::shared().setArenaGloveEffects(on); }));
    page.sections.push_back(std::move(arena));

    Section visits = section("串门 🏠",
                             "局域网串门直接连接；登录「公网社交」后也可与异地好友互访。公网互动和带话经小聚 HTTPS 转发。"
                             "局域网首次连接可能需要允许 Windows 防火墙的「专用网络」访问");
    visits.rows.push_back(toggleRow("visits", "和同事的猫互相串门",
                                    "局域网同伴或公网好友：小猫闲着时自己决定去谁家，走出屏幕边去他那儿溜达一圈；"
                                    "他的猫也会从你屏幕边跳进来，头上顶着名字，先跑来跟你的猫打招呼。你开会时不接待客人",
                                    settings.visits, [&ctx](bool on) {
                                        CatSettings::shared().setVisits(on);
                                        if (ctx.scheduleVisitApply) ctx.scheduleVisitApply();
                                    }));
    if (settings.visits) {
        std::vector<std::string> doors;
        int doorIndex = 0;
        for (size_t i = 0; i < VisitDoorModeAllCases().size(); ++i) {
            doors.push_back(shortTitle(VisitDoorModeAllCases()[i]));
            if (VisitDoorModeAllCases()[i] == settings.visitDoorMode) doorIndex = static_cast<int>(i);
        }
        visits.rows.push_back(segmentedRow("door", "门", detail(settings.visitDoorMode), doors, doorIndex, [&host](int i) {
            const std::vector<VisitDoorMode>& all = VisitDoorModeAllCases();
            if (i >= 0 && i < static_cast<int>(all.size())) host.setVisitDoor(all[static_cast<size_t>(i)]);
        }));
        const std::vector<VisitPeerSummary> peers = host.visitPeers();
        if (const std::optional<std::string> problem = host.visitProblem()) {
            visits.rows.push_back(infoRow("lan", "局域网", *problem, Tone::orange));
        } else if (peers.empty()) {
            visits.rows.push_back(infoRow("lan", "可串门的同伴", "还没有在线的同伴；可在「公网社交」添加好友"));
        }
        const bool staysHomeNow = staysHome(settings.visitDoorMode);
        for (const VisitPeerSummary& peer : peers) {
            const std::string title = "「" + peer.name + "」";
            if (isShut(peer.door) && !peer.canKnock) {
                visits.rows.push_back(infoRow("peer:" + peer.id, title,
                                              std::string(icon(peer.door)) + " " + peerStatus(peer.door)));
                continue;
            }
            const std::string id = peer.id;
            Row row = actionRow("peer:" + id, title, peer.canKnock ? "🚪 关着门，要先敲门" : "同事的猫",
                                {peer.canKnock ? "敲门" : "去串门", "带话…"}, [&host, id](int i) {
                                    if (i == 0) {
                                        host.visit(id);
                                    } else {
                                        host.sendNote(id);
                                    }
                                });
            row.buttonEnabled = {!staysHomeNow, !staysHomeNow && peer.acceptsLetters};
            visits.rows.push_back(std::move(row));
        }
        // 常用带话（macOS 的 VisitNotesSection：小块块 + ✕；这里用列表 + 删掉选中的）
        const std::vector<std::string>& notes = settings.visitNotes;
        if (ctx.noteSelection >= static_cast<int>(notes.size())) ctx.noteSelection = -1;
        Row list;
        list.kind = Row::Kind::list;
        list.key = "notes";
        list.title = "常用带话";
        list.subtitle = "手动串门或回话时可一键选用或随机抽一句";
        list.items = notes;
        list.selected = ctx.noteSelection;
        list.visibleRows = std::max(3, std::min(6, static_cast<int>(notes.size())));
        list.buttons = {"删掉选中的"};
        list.buttonEnabled = {ctx.noteSelection >= 0};
        list.onSelect = [&ctx](int i) { ctx.noteSelection = i; };
        list.onPress = [&ctx](int) {
            std::vector<std::string> all = CatSettings::shared().visitNotes;
            if (ctx.noteSelection < 0 || ctx.noteSelection >= static_cast<int>(all.size())) return;
            all.erase(all.begin() + ctx.noteSelection);
            CatSettings::shared().setVisitNotes(all);
            ctx.noteSelection = std::min(ctx.noteSelection, static_cast<int>(all.size()) - 1);
        };
        visits.rows.push_back(std::move(list));
        Row draft;
        draft.kind = Row::Kind::edit;
        draft.key = "noteDraft";
        draft.title = "添加一句";
        draft.subtitle = "最多 " + std::to_string(VisitLetter::maxLength) + " 个字，回车也能加";
        draft.text = ctx.noteDraft;
        draft.placeholder = "添加一句常用带话…";
        draft.maxChars = VisitLetter::maxLength * 2;
        draft.editWidthDip = 260;
        draft.onText = [&ctx](const std::string& text) { ctx.noteDraft = text; };
        draft.buttons = {"添加"};
        draft.buttonEnabled = {VisitLetter::cleanNonEmpty(ctx.noteDraft).has_value()};
        draft.onPress = [&ctx](int) {
            const std::optional<std::string> cleaned = VisitLetter::cleanNonEmpty(ctx.noteDraft);
            if (!cleaned) return;
            std::vector<std::string> all = CatSettings::shared().visitNotes;
            if (std::find(all.begin(), all.end(), *cleaned) == all.end()) {
                all.push_back(*cleaned);
                CatSettings::shared().setVisitNotes(all);
            }
            ctx.noteDraft.clear();
        };
        visits.rows.push_back(std::move(draft));
        std::vector<std::string> styles;
        int styleIndex = 0;
        for (size_t i = 0; i < VisitNoteStyleAllCases().size(); ++i) {
            styles.push_back(shortTitle(VisitNoteStyleAllCases()[i]));
            if (VisitNoteStyleAllCases()[i] == settings.visitNoteDefaultStyle) styleIndex = static_cast<int>(i);
        }
        visits.rows.push_back(segmentedRow("noteStyle", "收到带话的默认样式",
                                           "对方未指定样式（或老版本同事）时，按这里选的样式展示", styles, styleIndex,
                                           [](int i) {
                                               const std::vector<VisitNoteStyle>& all = VisitNoteStyleAllCases();
                                               if (i >= 0 && i < static_cast<int>(all.size())) {
                                                   CatSettings::shared().setVisitNoteDefaultStyle(all[static_cast<size_t>(i)]);
                                               }
                                           }));
        visits.rows.push_back(toggleRow("autoNote", "小猫自己串门时随机带一句",
                                        "闲着自己溜达去同事家时，随机从常用带话里挑一句带过去", settings.autoVisitRandomNote,
                                        [](bool on) { CatSettings::shared().setAutoVisitRandomNote(on); }));
    }
    visits.rows.push_back(actionRow("guestDemo", "客人预览", "预览用：假装「阿橘」带话来串门（不走网络）",
                                    {"💌 信封", "📜 全屏", "🚨 加急"}, [&host](int i) {
                                        host.runDemo(i == 0   ? SettingsDemo::visit
                                                     : i == 1 ? SettingsDemo::visitFullScreen
                                                              : SettingsDemo::visitUrgent);
                                    }));
    page.sections.push_back(std::move(visits));

    Section keys = section("键盘和鼠标");
    keys.rows.push_back(toggleRow("keyBadges", "按键气泡", "按下的键从键盘上冒出来，如 [S] [W] [⇧]", settings.showKeyBadges,
                                  [&host](bool on) {
                                      CatSettings::shared().setShowKeyBadges(on);
                                      host.shellSettingsChanged();
                                  }));
    keys.rows.push_back(toggleRow("mouseBadges", "鼠标点击气泡", "[左键] [右键]", settings.showMouseBadges, [&host](bool on) {
        CatSettings::shared().setShowMouseBadges(on);
        host.shellSettingsChanged();
    }));
    keys.rows.push_back(toggleRow("keyHabits", "键盘习惯小反应", "狂按退格冒汗、Ctrl+S 盖章、截图比耶、KPM 破纪录戴皇冠",
                                  settings.keyHabitReactions, [](bool on) { CatSettings::shared().setKeyHabitReactions(on); }));
    keys.rows.push_back(toggleRow("foot", "「用脚按」彩蛋 🐾", "同时按住 3 个键，小猫伸出后脚帮忙", settings.footEasterEgg,
                                  [&host](bool on) {
                                      CatSettings::shared().setFootEasterEgg(on);
                                      host.shellSettingsChanged();
                                  }));
    page.sections.push_back(std::move(keys));

    Section typing;
    typing.rows.push_back(actionRow("typingDemo", "演示打字 + 摸猫", "", {"播放"}, demo(SettingsDemo::typing)));
    page.sections.push_back(std::move(typing));
    return page;
}

// MARK: - 亲密度

inline const char* accessoryEmoji(CatAccessory accessory) {
    switch (accessory) {
        case CatAccessory::none: return "🚫";
        case CatAccessory::bell: return "🔔";
        case CatAccessory::scarf: return "🧣";
        case CatAccessory::bow: return "🎀";
        case CatAccessory::shades: return "🕶️";
    }
    return "";
}

inline const char* accessoryName(CatAccessory accessory) {
    switch (accessory) {
        case CatAccessory::none: return "不戴";
        case CatAccessory::bell: return "铃铛项圈";
        case CatAccessory::scarf: return "毛线围巾";
        case CatAccessory::bow: return "蝴蝶结";
        case CatAccessory::shades: return "墨镜";
    }
    return "";
}

/// 两种颜色按 t 混（白卡片上画「12% 透明度的粉」）
inline COLORREF blend(COLORREF base, COLORREF over, double t) {
    auto mix = [t](int a, int b) { return static_cast<int>(std::lround(a + (b - a) * t)); };
    return RGB(mix(GetRValue(base), GetRValue(over)), mix(GetGValue(base), GetGValue(over)),
               mix(GetBValue(base), GetBValue(over)));
}

inline PageSpec bondPage(SettingsContext& ctx) {
    SettingsHost& host = ctx.host;
    CatPhysics& physics = host.physics();
    const BondLog bond = physics.bondForDisplay();
    const BondLevel level = bond.level();
    const std::optional<BondLevel> next = bond.nextLevel();
    double progress = 1;
    if (next) {
        const double span = static_cast<double>(next->threshold - level.threshold);
        progress = span > 0 ? static_cast<double>(bond.points() - level.threshold) / span : 1;
    }
    progress = std::max(0.0, std::min(1.0, progress));
    int today = 0;
    for (const auto& entry : bond.todayBySource()) today += entry.second;
    const COLORREF tint = paneTint(SettingsPane::bond);

    PageSpec page;
    page.title = paneTitle(SettingsPane::bond);

    // 头部：左边预览小猫，右边等级、进度条、几个统计
    Section header;
    header.plain = true;
    Row view;
    view.kind = Row::Kind::view;
    view.key = "preview";
    view.heightDip = 170;
    view.viewWidthDip = 210;
    view.makeView = [](HWND parent) { return CatPreviewView::create(parent); };
    std::string nextLine;
    if (next) {
        nextLine = std::to_string(bond.points()) + " / " + std::to_string(next->threshold) + " · 下一级「" + next->title +
                   "」解锁 " + (next->unlock ? accessoryName(*next->unlock) : "");
    } else {
        nextLine = std::to_string(bond.points()) + " 分 · 满级啦，你们是最好的朋友";
    }
    const std::vector<std::pair<std::string, std::string>> stats = {
        {std::to_string(bond.daysKnown()), "认识天数"}, {std::to_string(bond.pets()), "摸摸"},
        {std::to_string(bond.catches()), "抓到光标"},   {std::to_string(bond.fish()), "小鱼干"},
        {"+" + std::to_string(today), "今天"}};
    const std::string levelText = "Lv" + std::to_string(level.level);
    const std::string levelTitle = level.title;
    view.paint = [=](const PaintContext& pc, const RECT& r) {
        const Palette& p = palette();
        HDC dc = pc.dc;
        const int lineBig = lineHeight(dc, pc.fonts.big);
        const int contentH = lineBig + pc.px(8) + pc.px(6) + pc.px(8) + lineHeight(dc, pc.fonts.note) + pc.px(12) +
                             lineHeight(dc, pc.fonts.stat) + lineHeight(dc, pc.fonts.tiny);
        int y = r.top + std::max(0, static_cast<int>(r.bottom - r.top) - contentH) / 2;
        const std::wstring lv = wide(levelText);
        const int lvW = textWidth(dc, pc.fonts.big, lv);
        drawText(dc, pc.fonts.big, lv, {r.left, y, r.left + lvW + 2, y + lineBig}, tint, DT_LEFT | DT_TOP | DT_SINGLELINE);
        const int titleH = lineHeight(dc, pc.fonts.stat);
        drawText(dc, pc.fonts.stat, wide(levelTitle),
                 {r.left + lvW + pc.px(8), y + lineBig - titleH - pc.px(3), r.right, y + lineBig}, p.text,
                 DT_LEFT | DT_TOP | DT_SINGLELINE);
        y += lineBig + pc.px(8);
        const RECT track = {r.left, y, r.right, y + pc.px(6)};
        fillRoundRect(dc, track, static_cast<float>(pc.px(3)), RGB(222, 222, 226));
        RECT bar = track;
        bar.right = bar.left + static_cast<LONG>(std::lround((track.right - track.left) * progress));
        if (bar.right - bar.left >= pc.px(6)) fillRoundRect(dc, bar, static_cast<float>(pc.px(3)), tint);
        y += pc.px(6) + pc.px(8);
        const int smallH = lineHeight(dc, pc.fonts.note);
        drawText(dc, pc.fonts.note, wide(nextLine), {r.left, y, r.right, y + smallH}, p.secondary,
                 DT_LEFT | DT_TOP | DT_SINGLELINE | DT_END_ELLIPSIS);
        y += smallH + pc.px(12);
        int x = r.left;
        const int statH = lineHeight(dc, pc.fonts.stat);
        for (const auto& stat : stats) {
            const std::wstring value = wide(stat.first);
            const std::wstring label = wide(stat.second);
            const int w = std::max(textWidth(dc, pc.fonts.stat, value), textWidth(dc, pc.fonts.tiny, label));
            drawText(dc, pc.fonts.stat, value, {x, y, x + w + 2, y + statH}, p.text, DT_LEFT | DT_TOP | DT_SINGLELINE);
            drawText(dc, pc.fonts.tiny, label, {x, y + statH, x + w + 2, y + statH + lineHeight(dc, pc.fonts.tiny)},
                     p.secondary, DT_LEFT | DT_TOP | DT_SINGLELINE);
            x += w + pc.px(16);
        }
    };
    header.rows.push_back(std::move(view));
    page.sections.push_back(std::move(header));

    Section dress = section("装扮");
    Row tiles;
    tiles.kind = Row::Kind::tiles;
    tiles.key = "accessories";
    tiles.tilesFill = true;
    tiles.tileHeightDip = 78;
    const std::vector<CatAccessory>& all = CatAccessoryAllCases();
    for (CatAccessory accessory : all) {
        const bool unlocked = bond.isUnlocked(accessory);
        int need = 0;
        for (const BondLevel& candidate : BondLog::levels) {
            if (candidate.unlock == accessory) need = candidate.level;
        }
        const bool selected = CatSettings::shared().accessory == accessory;
        Tile tile;
        tile.label = accessoryName(accessory);
        tile.selected = selected;
        tile.enabled = unlocked;
        const std::string status = unlocked ? (selected ? "戴着" : " ") : "🔒 Lv" + std::to_string(need);
        tile.stamp = status;
        tile.paint = [accessory, status, tint](const PaintContext& pc, const RECT& r, const Tile& t, bool focused) {
            const Palette& p = palette();
            const COLORREF bg = t.selected ? blend(p.card, tint, 0.12) : blend(p.card, RGB(0, 0, 0), 0.04);
            fillRoundRect(pc.dc, r, static_cast<float>(pc.px(8)), bg, 255, tint, t.selected ? 1.5f * pc.fonts.scale : 0);
            const int emojiH = lineHeight(pc.dc, pc.fonts.emoji);
            int y = r.top + pc.px(6);
            drawText(pc.dc, pc.fonts.emoji, wide(accessoryEmoji(accessory)), {r.left, y, r.right, y + emojiH},
                     t.enabled ? p.text : RGB(190, 190, 194), DT_CENTER | DT_TOP | DT_SINGLELINE);
            y += emojiH;
            const int nameH = lineHeight(pc.dc, pc.fonts.note);
            drawText(pc.dc, pc.fonts.note, wide(accessoryName(accessory)), {r.left, y, r.right, y + nameH}, p.text,
                     DT_CENTER | DT_TOP | DT_SINGLELINE);
            y += nameH;
            drawText(pc.dc, pc.fonts.tiny, wide(status), {r.left, y, r.right, r.bottom}, t.selected ? tint : p.secondary,
                     DT_CENTER | DT_TOP | DT_SINGLELINE);
            if (focused) {
                RECT f = r;
                InflateRect(&f, -pc.px(3), -pc.px(3));
                DrawFocusRect(pc.dc, &f);
            }
        };
        tiles.tiles.push_back(std::move(tile));
    }
    tiles.onPress = [&ctx](int i) {
        const std::vector<CatAccessory>& list = CatAccessoryAllCases();
        if (i < 0 || i >= static_cast<int>(list.size())) return;
        CatSettings::shared().setAccessory(list[static_cast<size_t>(i)]);
        ctx.host.shellSettingsChanged();
    };
    dress.rows.push_back(std::move(tiles));
    page.sections.push_back(std::move(dress));

    Section feed = section("喂食", "摸摸、逗猫、喂鱼、一起听歌、陪 Claude Code 干完活都会加亲密度；每种每天有上限，不理它也不会掉分。");
    feed.rows.push_back(actionRow("feed", "🐟 喂一条小鱼干",
                                  "今天已喂 " + std::to_string(physics.mealsToday()) + " 条，吃完可继续喂",
                                  {"喂"}, [&host](int) { host.feedPet(); }));
    page.sections.push_back(std::move(feed));

    Section unlocks = section("随等级解锁的互动");
    unlocks.rows.push_back(unlockRow("nuzzle", "主动蹭你", "光标停在它头上不动，它会歪头来回蹭", 2, level.level));
    unlocks.rows.push_back(unlockRow("gift", "每天送一个小礼物", "趁你闲着推到桌上，用光标碰一下收下", 3, level.level,
                                     {"演示"}, [&host](int) { host.runDemo(SettingsDemo::gift); }));
    page.sections.push_back(std::move(unlocks));
    return page;
}

// MARK: - 音乐

/// SettingsStatus.analyzer（Windows：系统声音回环，不要授权）
inline std::string analyzerStatus(const CatPhysics& physics) {
    const CatSettings& settings = CatSettings::shared();
    const AudioSpectrumAnalyzer::State state = MusicWin::shared().analyzerState();
    switch (state.kind) {
        case AudioSpectrumAnalyzer::State::Kind::off:
            return settings.realAudioAnalysis ? "等音乐响起时启动" : "已关闭，使用模拟节拍";
        case AudioSpectrumAnalyzer::State::Kind::starting: return "启动中…";
        case AudioSpectrumAnalyzer::State::Kind::running:
            return physics.audio.bpm ? "分析中，约 " + std::to_string(static_cast<int>(*physics.audio.bpm)) + " BPM"
                                     : std::string("分析中");
        case AudioSpectrumAnalyzer::State::Kind::silentNoPermission:
            return "⚠️ 一直只收到静音，先用模拟节拍；重新打开上面的开关再试一次";
        case AudioSpectrumAnalyzer::State::Kind::unsupported: return "这台电脑不支持，当前使用模拟节拍";
        case AudioSpectrumAnalyzer::State::Kind::failed: return "启动失败：" + state.message;
    }
    return "";
}

/// SettingsStatus.nowPlaying
inline std::string nowPlayingStatus() {
    MusicWin& music = MusicWin::shared();
    const AudioActivity& activity = music.activity();
    std::string text;
    switch (activity.kind) {
        case AudioActivity::Kind::music: text = "正在听：" + activity.app; break;
        case AudioActivity::Kind::otherAudio: text = "其他 App 在出声"; break;
        case AudioActivity::Kind::silent: text = "当前没有声音"; break;
    }
    if (!music.smtcAvailable()) text += "（拿不到系统媒体信息：认不出播放器）";
    return text;
}

inline PageSpec musicPage(SettingsContext& ctx) {
    SettingsHost& host = ctx.host;
    const CatSettings& settings = CatSettings::shared();
    PageSpec page;
    page.title = paneTitle(SettingsPane::music);

    Section listening = section("听歌时");
    listening.rows.push_back(toggleRow("headphones", "戴耳机、跟着节拍摇头 🎧", "", settings.musicHeadphones,
                                       [](bool on) { MusicWin::shared().setMusicHeadphones(on); }));
    listening.rows.push_back(toggleRow("anyAudio", "看视频 / 玩游戏有声音时也戴",
                                       "只戴耳机，不出频谱墙、不跳舞。飞书、微信、浏览器不出声也常占着声音通道，打开后可能误戴",
                                       settings.headphonesForAnyAudio,
                                       [](bool on) { MusicWin::shared().setHeadphonesForAnyAudio(on); }));
    listening.rows.push_back(toggleRow("trackBubble", "切歌时冒出歌名气泡", "", settings.showTrackBubble,
                                       [](bool on) { CatSettings::shared().setShowTrackBubble(on); }));
    listening.rows.push_back(toggleRow("visualizer", "猫身后的频谱墙", "", settings.musicVisualizer,
                                       [](bool on) { MusicWin::shared().setMusicVisualizer(on); }));
    listening.rows.push_back(toggleRow("dance", "没在打字时跟着节奏跳舞 💃", "强节奏多点头，舒缓的歌慢慢摇", settings.musicDance,
                                       [](bool on) { MusicWin::shared().setMusicDance(on); }));
    page.sections.push_back(std::move(listening));

    BeatCalibrationModel& beat = ctx.beat;
    Section calibration = section("节拍校准",
                                  "蓝牙耳机、外接音箱自报的延迟常常不准，会让小猫每一拍都早一点或晚一点。按输出设备分别记住，换耳机不用重新调。");
    calibration.rows.push_back(infoRow("device", "输出设备", beat.device));
    Row lamp = infoRow("lamp", "节拍灯", beat.stats, Tone::secondary, "亮的那一下就是小猫认为的拍点，和你听到的鼓点对比看看");
    lamp.trailingPaintDip = 22;
    lamp.animate = true;
    lamp.trailingPaint = [&beat](const PaintContext& pc, const RECT& r) {
        const float f = beat.flash;
        const float cx = static_cast<float>(r.left + r.right) / 2;
        const float cy = static_cast<float>(r.top + r.bottom) / 2;
        const float radius = static_cast<float>(pc.px(8)) * (1 + 0.25f * f);
        HBRUSH bg = CreateSolidBrush(palette().card);
        FillRect(pc.dc, &r, bg);
        DeleteObject(bg);
        fillEllipse(pc.dc, cx, cy, radius,
                    Gdiplus::Color(static_cast<BYTE>(std::lround((0.18f + 0.82f * f) * 255)), 255, 149, 0));
    };
    calibration.rows.push_back(std::move(lamp));
    {
        const bool collecting = beat.isCollecting();
        Row tap = actionRow("tap", "跟拍校准",
                            "放一首鼓点清楚的歌，跟着鼓点按空格键 " + std::to_string(BeatTapCalibrator::taps) + " 下",
                            {collecting ? "取消" : "开始"}, [&ctx](int) {
                                if (ctx.beat.isCollecting()) {
                                    ctx.beat.cancel();
                                } else {
                                    ctx.beat.begin(ctx.host.physics());
                                }
                            });
        if (collecting) {
            tap.value = "按空格 " + std::to_string(beat.collected) + "/" + std::to_string(BeatTapCalibrator::taps);
            tap.valueTone = Tone::primary;
        } else {
            tap.buttonEnabled = {beat.canCalibrate};
        }
        calibration.rows.push_back(std::move(tap));
    }
    if (beat.stage == BeatCalibrationModel::Stage::result) {
        calibration.rows.push_back(textRow("tapResult", beat.resultText, beat.resultSuccess ? Tone::green : Tone::orange));
    }
    {
        Row offset;
        offset.kind = Row::Kind::slider;
        offset.key = "offset";
        offset.title = "手动微调";
        offset.subtitle = "正数 = 小猫往后挪（原来太早），负数 = 往前挪";
        offset.minValue = static_cast<int>(BeatOffsetStore::range.lowerBound / 10);
        offset.maxValue = static_cast<int>(BeatOffsetStore::range.upperBound / 10);
        offset.position = static_cast<int>(std::lround(beat.offsetMs() / 10));
        offset.sliderWidthDip = 150;
        char text[32];
        std::snprintf(text, sizeof(text), "%+.0f ms", beat.offsetMs());
        offset.value = text;
        offset.valueTone = Tone::primary;
        offset.onSlide = [&ctx](int v) { ctx.beat.setOffsetMs(v * 10.0); };
        offset.buttons = {"归零"};
        offset.onPress = [&ctx](int) { ctx.beat.setOffsetMs(0); };
        calibration.rows.push_back(std::move(offset));
    }
    page.sections.push_back(std::move(calibration));

    Section source = section("节拍来源", "关掉后用模拟节拍：动作照样有，只是不会严丝合缝地踩在鼓点上。");
    source.rows.push_back(toggleRow("realAudio", "跟随真实音频节拍",
                                    "用系统声音回环（WASAPI loopback）在内存里分析正在放的歌，不录音、不上传，也不用授权",
                                    settings.realAudioAnalysis, [](bool on) { MusicWin::shared().setRealAudioAnalysis(on); }));
    source.rows.push_back(infoRow("analyzer", "实时音频", analyzerStatus(host.physics())));
    source.rows.push_back(infoRow("now", "当前", nowPlayingStatus()));
    page.sections.push_back(std::move(source));
    return page;
}

// MARK: - 生活陪伴、会议模式

inline PageSpec lifePage(SettingsContext& ctx) {
    const CatSettings& settings = CatSettings::shared();
    PageSpec page;
    page.title = paneTitle(SettingsPane::life);
    Section life = section("陪你过日子");
    life.rows.push_back(toggleRow("night", "🌙 深夜戴睡帽、提醒早点睡", "23 点、1 点各提醒一次", settings.lifeNight,
                                  [](bool on) { CatSettings::shared().setLifeNight(on); }));
    life.rows.push_back(toggleRow("morning", "☀️ 早上第一次开工端咖啡", "", settings.lifeMorning,
                                  [](bool on) { CatSettings::shared().setLifeMorning(on); }));
    life.rows.push_back(toggleRow("battery", "🪫 低电量没精神 / ⚡ 插电喝奶", "", settings.lifeBattery,
                                  [](bool on) { CatSettings::shared().setLifeBattery(on); }));
    life.rows.push_back(toggleRow("workBreak", "💧 连续工作 50 分钟提醒喝水", "歇满 5 分钟重新计时", settings.lifeWorkBreak,
                                  [](bool on) { CatSettings::shared().setLifeWorkBreak(on); }));
    page.sections.push_back(std::move(life));
    Section demo;
    demo.rows.push_back(actionRow("lifeDemo", "演示", "睡帽 → 咖啡 → 没电 → 插电 → 喝水，约 30 秒", {"播放"},
                                  [&ctx](int) { ctx.host.runDemo(SettingsDemo::life); }));
    page.sections.push_back(std::move(demo));
    return page;
}

inline PageSpec meetingPage(SettingsContext& ctx) {
    const CatSettings& settings = CatSettings::shared();
    SettingsHost& host = ctx.host;
    PageSpec page;
    page.title = paneTitle(SettingsPane::meeting);
    Section meeting = section("开会时");
    meeting.rows.push_back(infoRow("meetingStatus","当前",host.meetingStatus()));
    meeting.rows.push_back(toggleRow("meetingMode","开麦戴耳麦、开摄像头先洗脸","",
        settings.meetingMode,[](bool on){ CatSettings::shared().setMeetingMode(on); }));
    meeting.rows.push_back(toggleRow("shush", "开麦时打字太猛提醒「嘘」🤫", "", settings.keyboardNoiseReminder,
                                     [](bool on) { CatSettings::shared().setKeyboardNoiseReminder(on); }));
    page.sections.push_back(std::move(meeting));
    Section demo;
    demo.rows.push_back(actionRow("meetingDemo", "演示", "开摄像头 → 开麦 → 打字太吵", {"播放"},
                                  [&ctx](int) { ctx.host.runDemo(SettingsDemo::meeting); }));
    page.sections.push_back(std::move(demo));
    return page;
}

// MARK: - Claude Code / Codex / Antigravity

inline PageSpec agentPage(SettingsContext& ctx, CodingAgent agent, SettingsPane pane) {
    SettingsHost& host = ctx.host;
    const AgentHookInstaller installer = AgentHookInstaller::installer(agent);
    const HookInstallState state = installer.state();
    const std::vector<ClaudeSessionLine> lines =
        ClaudeActivityTracker::shared().lines(mediaTime(), std::unordered_set<CodingAgent>{agent});
    const std::optional<Date> lastEvent = ClaudeActivityTracker::lastEventDate(agent);
    const std::string name = displayName(agent);
    PageSpec page;
    page.title = paneTitle(pane);

    std::string statusTitle;
    std::string statusSubtitle;
    switch (state) {
        case HookInstallState::notInstalled:
            statusTitle = "未连接 " + name;
            statusSubtitle = "连接后，小猫会跟着 " + name + " 思考、等你批准、完成任务做出反应";
            if (!installer.isAgentPresent()) statusSubtitle += "（这台电脑上还没找到它）";
            break;
        case HookInstallState::outdated:
            statusTitle = "⚠️ 需要重新连接";
            statusSubtitle = "hook 还指向旧的 CoolCat 位置，或缺少新版本需要的事件";
            break;
        case HookInstallState::installed:
            statusTitle = "已连接 " + name;
            if (lastEvent) {
                statusSubtitle = "已收到事件（最近一次 " + relativeAgo(*lastEvent) + "）";
            } else {
                switch (agent) {
                    case CodingAgent::claude: statusSubtitle = "已打开的会话需要重启（或执行 /hooks）后生效"; break;
                    case CodingAgent::codex: statusSubtitle = "已写入，还没收到事件：先在 Codex 里信任 hook"; break;
                    case CodingAgent::agy: statusSubtitle = "已写入，新开或下一轮 Antigravity 对话即可生效"; break;
                }
            }
            break;
    }
    Section connection = section("连接", "连接会在 " + installer.displayPath +
                                             " 里加入 hook：只把事件名、工具名、项目文件夹名发给小猫，不读取提示词和代码；原文件会备份。");
    const bool installed = state != HookInstallState::notInstalled;
    std::vector<std::string> buttons;
    if (installed) buttons.push_back("断开");
    buttons.push_back(installed ? "重新连接" : "连接…");
    connection.rows.push_back(actionRow("status", statusTitle, statusSubtitle, buttons, [&host, agent, installed](int i) {
        if (installed && i == 0) {
            host.uninstall(agent);
        } else {
            host.install(agent);
        }
    }));
    if (agent == CodingAgent::codex && installed) {
        connection.rows.push_back(infoRow("trust", "信任 hook", lastEvent ? "已生效" : "等待信任",
                                          lastEvent ? Tone::green : Tone::orange,
                                          "Codex 不会运行未经信任的新 hook：桌面 App 在「设置 → Hooks」点「needs review」，"
                                          "CLI 输入 /hooks，信任标题为「CoolCat 桌面小猫」的 8 条"));
    }
    connection.rows.push_back(toggleRow("bubbles", "显示状态气泡和动作", "思考中、等你批准、完成撒花",
                                        CatSettings::shared().isIntegrationEnabled(agent),
                                        [agent](bool on) { CatSettings::shared().setIntegration(agent, on); }));
    page.sections.push_back(std::move(connection));

    Section sessions = section("会话");
    if (lines.empty()) {
        sessions.rows.push_back(infoRow("idle", state == HookInstallState::installed ? "所有会话都空闲" : "还没有会话", ""));
    } else {
        for (size_t i = 0; i < lines.size(); ++i) {
            const ClaudeSessionLine& line = lines[i];
            std::string value = line.detail;
            if (line.elapsed) value += " · " + ClaudeActivityTracker::formatElapsed(*line.elapsed);
            sessions.rows.push_back(infoRow("line:" + std::to_string(i), line.project, value));
        }
    }
    page.sections.push_back(std::move(sessions));

    Section demo;
    demo.rows.push_back(actionRow("demo", "演示", "思考 → 等批准 → 搞定", {"播放"}, [&host, agent](int) {
        switch (agent) {
            case CodingAgent::claude: host.runDemo(SettingsDemo::claude); break;
            case CodingAgent::codex: host.runDemo(SettingsDemo::codex); break;
            case CodingAgent::agy: host.runDemo(SettingsDemo::agy); break;
        }
    }));
    page.sections.push_back(std::move(demo));
    return page;
}

// MARK: - 关于（Windows 版多的：macOS 的版本号在「通用 → 状态」里，链接在 README）

inline PageSpec aboutPage(SettingsContext& ctx) {
    SettingsHost& host = ctx.host;
    PageSpec page;
    page.title = paneTitle(SettingsPane::about);
    const std::string version = host.appVersion();
    const HICON icon = host.appIcon();

    Section header;
    header.plain = true;
    header.rows.push_back(paintRow("hero", 72, [version, icon](const PaintContext& pc, const RECT& r) {
        const Palette& p = palette();
        const int size = pc.px(56);
        const int top = r.top + (static_cast<int>(r.bottom - r.top) - size) / 2;
        fillRoundRect(pc.dc, {r.left, top, r.left + size, top + size}, static_cast<float>(pc.px(13)), RGB(184, 194, 189));
        if (icon) {
            const int inner = pc.px(40);
            DrawIconEx(pc.dc, r.left + (size - inner) / 2, top + (size - inner) / 2, icon, inner, inner, 0, nullptr,
                       DI_NORMAL);
        }
        const int x = r.left + size + pc.px(16);
        const int bigH = lineHeight(pc.dc, pc.fonts.pageTitle);
        drawText(pc.dc, pc.fonts.pageTitle, L"CoolCat", {x, top + pc.px(4), r.right, top + pc.px(4) + bigH}, p.text,
                 DT_LEFT | DT_TOP | DT_SINGLELINE);
        drawText(pc.dc, pc.fonts.note, wide("黑猫键盘桌宠 · Windows 版 v" + version),
                 {x, top + pc.px(4) + bigH + pc.px(2), r.right, r.bottom}, p.secondary, DT_LEFT | DT_TOP | DT_SINGLELINE);
    }));
    page.sections.push_back(std::move(header));

    const std::wstring releases = host.releasesPageURL();
    Section update = section("版本");
    update.rows.push_back(infoRow("version", "当前版本", "CoolCat v" + version));
    update.rows.push_back(actionRow("release", "下载新版",
                                    "启动时和每 6 小时自动检查。确认后更新整个安装包并重启，也可以从托盘菜单手动检查。",
                                    {"打开发布页"}, [releases](int) { openInShell(releases); }));
    page.sections.push_back(std::move(update));

    Section links = section("链接");
    links.rows.push_back(actionRow("repo", "项目主页", "github.com/frankorbit/CoolCat", {"打开"},
                                   [](int) { openInShell(L"https://github.com/frankorbit/CoolCat"); }));
    links.rows.push_back(actionRow("upstream", "致谢", "基于 chanke17/KuroCat 魔改，感谢原作者", {"打开"},
                                   [](int) { openInShell(L"https://github.com/chanke17/KuroCat"); }));
    links.rows.push_back(infoRow("license", "许可证", "MIT License"));
    page.sections.push_back(std::move(links));

    Section data = section("数据", "偏好设置存在注册表 HKCU\\Software\\CoolCat\\Defaults，键名和 macOS 版一样。");
    const std::filesystem::path dir = PetLibrary::dataDirectoryURL();
    data.rows.push_back(actionRow("dataDir", "数据文件夹", "自定义猫咪、state.json：" + dir.u8string(), {"打开"},
                                  [dir](int) {
                                      if (dir.empty()) return;
                                      std::error_code ec;
                                      std::filesystem::create_directories(dir, ec);
                                      openInShell(dir.wstring());
                                  }));
    page.sections.push_back(std::move(data));
    return page;
}

// MARK: - 入口


// Account data comes from the shared relay client; no password enters CatSettings or the registry.
inline PageSpec socialPage(SettingsContext& ctx) {
    auto& cloud=cloudVisitClient();
    PageSpec page;page.title="公网社交";
    const bool ready=cloud.connected && !cloud.busy;
    auto account=section("小聚账号", "使用 mingbai.ggff.net 的账号。一个账号同时连接一台 CoolCat；朋友需使用各自的账号。");
    if(!cloud.loggedIn) {
        Row username;username.kind=Row::Kind::edit;username.key="cloudUsername";username.title="账号";
        username.text=ctx.cloudUsername;username.maxChars=24;username.enabled=!cloud.busy;
        username.onText=[&ctx](const std::string& text){ctx.cloudUsername=text;};account.rows.push_back(std::move(username));
        Row password;password.kind=Row::Kind::edit;password.key="cloudPassword";password.title="密码";
        password.text=ctx.cloudPassword;password.secure=true;password.maxChars=128;password.enabled=!cloud.busy;
        password.onText=[&ctx](const std::string& text){ctx.cloudPassword=text;};account.rows.push_back(std::move(password));
        auto login=actionRow("cloudLogin","登录小聚","登录凭据保存在 Windows 凭据管理器",{"登录","注册账号"},[&ctx](int i){
            if(i==1){openInShell(L"https://mingbai.ggff.net");return;}
            cloudVisitClient().login(ctx.cloudUsername,ctx.cloudPassword);
            std::fill(ctx.cloudPassword.begin(),ctx.cloudPassword.end(),'\0');ctx.cloudPassword.clear();
        });
        login.buttonEnabled={!cloud.busy && !ctx.cloudUsername.empty() && !ctx.cloudPassword.empty(),true};
        account.rows.push_back(std::move(login));
    } else {
        account.rows.push_back(actionRow("cloudAccount",cloud.user.nickname.empty()?"正在同步账号…":cloud.user.nickname,
            cloud.user.username.empty()?"":"@"+cloud.user.username,{"退出登录"},[&ctx](int){
                cloudVisitClient().logout();ctx.cloudPassword.clear();ctx.cloudFriend.clear();ctx.cloudSearch.clear();
            }));
    }
    account.rows.push_back(infoRow("cloudStatus","连接状态",cloud.status,cloud.connected?Tone::green:Tone::secondary));
    page.sections.push_back(std::move(account));
    auto mail=section("邮件");
    mail.rows.push_back(toggleRow("lotteryAlert","开奖提醒","关闭后仍会收到开奖信，奖金自动入账。",
        Defaults::standard().boolean("CoolCat.Lottery.alert").value_or(true),
        [](bool on){ Defaults::standard().setBool("CoolCat.Lottery.alert",on); }));
    page.sections.push_back(std::move(mail));
    if(!cloud.loggedIn)return page;
    auto privacy=section("可见范围","私密：仅好友可见。公开：在用户广场发现其他公开用户；仍需双方成为好友，才能串门。此设置不改变局域网发现。");
    auto mode=segmentedRow("cloudVisibility","账号可见性","默认私密",{"私密 · 仅好友","公开"},cloud.visibility=="public"?1:0,
        [](int i){cloudVisitClient().setVisibility(i==1?"public":"private");});
    mode.enabled=ready && cloud.supportsVisibility;privacy.rows.push_back(std::move(mode));
    page.sections.push_back(std::move(privacy));
    auto friends=section("好友管理","输入对方账号（不是昵称）发送申请，等待对方同意。解除好友会结束正在进行的公网串门。");
    Row add;add.kind=Row::Kind::edit;add.key="cloudFriend";add.title="添加好友";add.text=ctx.cloudFriend;add.maxChars=24;
    add.buttons={"申请"};add.buttonEnabled={ready && !ctx.cloudFriend.empty()};
    add.onText=[&ctx](const std::string& text){ctx.cloudFriend=text;};
    add.onPress=[&ctx](int){cloudVisitClient().requestFriend(ctx.cloudFriend);};friends.rows.push_back(std::move(add));
    if(cloud.friends.empty())friends.rows.push_back(textRow("cloudNoFriends","还没有好友，先发送一份申请吧"));
    for(const auto& f:cloud.friends) {
        const auto id=f.id;const auto name=f.nickname+" · @"+f.username;
        const bool accepted=f.status=="accepted";
        auto buttons=accepted?std::vector<std::string>{"解除好友"}:
            f.incoming?std::vector<std::string>{"同意","拒绝"}:std::vector<std::string>{"取消申请"};
        auto row=actionRow("cloudFriend:"+std::to_string(id),name,
            accepted?(f.online?"在线 · 可在「互动」页串门和带话":"离线"):(f.incoming?"请求添加你为好友":"等待对方同意"),buttons,
            [&ctx,id,accepted,incoming=f.incoming,name](int i){
                if(!accepted && incoming && i==0){cloudVisitClient().updateFriend(id,"accept");return;}
                if(accepted && MessageBoxW(ctx.owner,wide("确定解除与「"+name+"」的好友关系？正在进行的公网串门也会结束。").c_str(),
                    L"解除好友",MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2)!=IDYES)return;
                cloudVisitClient().updateFriend(id,"remove");
            });
        row.enabled=ready;friends.rows.push_back(std::move(row));
    }
    page.sections.push_back(std::move(friends));
    if(cloud.visibility=="public") {
        auto directory=section("用户广场","展示选择公开的已注册用户，包括离线用户。私密用户不会出现在广场；陌生人不能直接串门。");
        Row search;search.kind=Row::Kind::edit;search.key="cloudSearch";search.title="搜索账号或昵称";search.text=ctx.cloudSearch;search.maxChars=40;
        search.onText=[&ctx](const std::string& text){ctx.cloudSearch=text;};directory.rows.push_back(std::move(search));
        size_t count=0;
        auto fold=[](std::string value){for(auto& c:value)if(c>='A' && c<='Z')c+=('a'-'A');return value;};
        for(const auto& u:cloud.directory) {
            if(!ctx.cloudSearch.empty() && fold(u.username+" "+u.nickname).find(fold(ctx.cloudSearch))==std::string::npos)continue;
            ++count;auto relation=std::find_if(cloud.friends.begin(),cloud.friends.end(),[&](const CloudVisitClient::Friend& f){return f.id==u.id;});
            const bool known=relation!=cloud.friends.end();
            const std::string button=known?(relation->status=="accepted"?"已是好友":"申请处理中"):"添加好友";
            auto row=actionRow("cloudUser:"+std::to_string(u.id),u.nickname+" · @"+u.username,u.online?"在线":"离线",{button},
                [username=u.username](int){cloudVisitClient().requestFriend(username);});
            row.buttonEnabled={ready && !known};directory.rows.push_back(std::move(row));
        }
        if(!count)directory.rows.push_back(textRow("cloudEmptyDirectory",ctx.cloudSearch.empty()?"暂时没有其他公开用户":"没有匹配的用户"));
        page.sections.push_back(std::move(directory));
    }
    auto visits=section("跨平台串门","Windows 和 macOS 使用同一套好友关系。双方在线、在「互动」打开串门并开门后即可互访；会议模式和门的设置仍然生效。公网内容经 HTTPS 转发，并非端到端加密。");
    visits.rows.push_back(infoRow("cloudVisitSwitch","本机串门",CatSettings::shared().visits?"已开启；在「互动」页选择在线好友":"未开启，请到「互动」页开启"));
    page.sections.push_back(std::move(visits));return page;
}

inline PageSpec buildPage(SettingsPane pane, SettingsContext& ctx) {
    switch (pane) {
        case SettingsPane::shortcuts: return shortcutsPage(ctx);
        case SettingsPane::general: return generalPage(ctx);
        case SettingsPane::appearance: return appearancePage(ctx);
        case SettingsPane::interaction: return interactionPage(ctx);
        case SettingsPane::social: return socialPage(ctx);
        case SettingsPane::bond: return bondPage(ctx);
        case SettingsPane::music: return musicPage(ctx);
        case SettingsPane::life: return lifePage(ctx);
        case SettingsPane::meeting: return meetingPage(ctx);
        case SettingsPane::claude: return agentPage(ctx, CodingAgent::claude, pane);
        case SettingsPane::codex: return agentPage(ctx, CodingAgent::codex, pane);
        case SettingsPane::agy: return agentPage(ctx, CodingAgent::agy, pane);
        case SettingsPane::about: return aboutPage(ctx);
    }
    return generalPage(ctx);
}

}  // namespace settingsui
}  // namespace coolcat
