#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef WINVER
#define WINVER 0x0A00
#endif
#define NOMINMAX
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
// 串门的网络（win/VisitNetwork.hpp）要 Winsock 2：<winsock2.h> 必须在 <windows.h> 之前
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <shellapi.h>
#include <winhttp.h>
#include <objidl.h>
#include <gdiplus.h>
#include <wtsapi32.h>
#include <string>
#include <vector>
#include <cmath>
#include <cwchar>
#include <algorithm>
#include <functional>
#include <memory>
// 猫本身（物理、渲染、设置、品种）都在公共层 core/，由 macOS 版的 Swift 逐文件翻译过来；这里只管 Windows 外壳
#include "core/Core.hpp"
#include "win/GdiplusCanvas.hpp"
#include "win/RegistryDefaults.hpp"
// 好几个 win/ 头文件里有 MSVC 的 #pragma comment(lib, …)：mingw 不认，链接库在构建脚本里列全了
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunknown-pragmas"
#endif
// 串门：VisitCompanion（经 RoamShell.hpp 进来）、写带话 / 回话的输入框、小本本
#include "win/RoamShell.hpp"
#include "win/VisitComposeDialog.hpp"
#include "win/NotebookWindow.hpp"
#include "win/ShellSettings.hpp"
#include "win/WinInputEngine.hpp"
// 第四期：编程助手的 hook 中继和 `ctl` 命令行、番茄钟、开会、踢飞文件；第五期：音乐（SMTC + 系统声音频谱）
#include "win/ClaudeRelayWin.hpp"
#include "win/AgentControlWin.hpp"
#include "win/FileKickWin.hpp"
#include "win/ForegroundApp.hpp"
#include "win/MeetingProbeWin.hpp"
#include "win/MusicWin.hpp"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

using namespace coolcat;

/// 单调时钟（秒）：和公共层用同一个，物理里的时间戳才对得上
inline double nowSeconds() { return mediaTime(); }

#ifndef WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY
#define WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY 4
#endif
#ifndef WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_1
#define WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_1 0x00000200
#endif
#ifndef WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2
#define WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 0x00000800
#endif

// MSVC 自动链接（mingw 的库列在 build.bat / CMakeLists.txt / build-windows-mingw.sh 里）
#if defined(_MSC_VER)
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "wtsapi32.lib")
#pragma comment(lib, "dwmapi.lib")
#pragma comment(lib, "ws2_32.lib")
#pragma comment(lib, "dnsapi.lib")
#pragma comment(lib, "iphlpapi.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "windowscodecs.lib")
#pragma comment(lib, "shlwapi.lib")
#pragma comment(lib, "comdlg32.lib")
#pragma comment(lib, "imm32.lib")
#pragma comment(lib, "uuid.lib")
#pragma comment(lib, "oleaut32.lib")
#endif

namespace {

constexpr const wchar_t* APP_VERSION = L"1.0.0";
constexpr const wchar_t* VERSION_PROP = L"CoolCatVersion"; // set on the tray owner window so newer builds can take over older ones
constexpr const wchar_t* TRAY_OWNER_CLASS = L"CoolCatTrayOwnerClass";
constexpr const wchar_t* OVERLAY_CLASS = L"CoolCatOverlayWindowClass";
constexpr double FRAME_INTERVAL = 1.0 / 60.0;
constexpr const wchar_t* UPDATE_PAGE_URL = L"https://github.com/frankorbit/CoolCat/releases";
// CoolCat 的 Windows 版暂时不发安装包：不自动检查更新，菜单里「检查更新」直接打开 release 页面
constexpr bool kUpdateChecksEnabled = false;
constexpr const wchar_t* UPDATE_WIN_EXE_PATH = L"/frankorbit/CoolCat/releases/latest/download/CoolCat-Windows-x64.exe";
constexpr UINT WM_TRAYICON = WM_APP + 1;
constexpr UINT WM_WAKE_EXISTING = WM_APP + 2;
constexpr UINT WM_UPDATE_CHECK_DONE = WM_APP + 3;
constexpr UINT WM_UPDATE_DOWNLOAD_DONE = WM_APP + 4;
constexpr UINT WM_REQUEST_QUIT = WM_APP + 5; // posted by a newer / elevated instance that is taking over
constexpr UINT_PTR TIMER_RENDER = 1;
constexpr int HOTKEY_CLICKTHROUGH_ID = 101;
UINT g_msgTaskbarCreated = 0;

enum MenuCmd : UINT {
    CMD_TOGGLE_VISIBLE = 1001,
    CMD_TOGGLE_CLICKTHROUGH,
    CMD_TOGGLE_TOPMOST,
    CMD_TOGGLE_AUTOSTART,
    CMD_TOGGLE_BADGES,
    CMD_TOGGLE_MOUSE_BADGES,
    CMD_TOGGLE_KEY_LEGENDS,
    CMD_TOGGLE_FOOT,
    CMD_TOGGLE_PET,
    CMD_COAT_BLACK,
    CMD_COAT_SIAMESE,
    CMD_COAT_SHORTHAIR,
    CMD_COAT_ORANGE_WHITE,
    CMD_KB_MILK,
    CMD_KB_HACKER,
    CMD_KB_RETRO,
    CMD_EYE_LIME,
    CMD_EYE_BLUE,
    CMD_EYE_AMBER,
    CMD_EYE_CYAN,
    CMD_EYE_SOFT_AMBER,
    CMD_EYE_REFERENCE_HAZEL,
    CMD_SCALE_65,
    CMD_SCALE_85,
    CMD_SCALE_100,
    CMD_SCALE_125,
    CMD_SCALE_150,
    CMD_DEMO_BURST,
    CMD_RESET_POS,
    CMD_CHECK_UPDATE,
    CMD_OPEN_UPDATE,
    CMD_RELAUNCH_ADMIN,
    CMD_TOGGLE_RUN_AS_ADMIN,
    CMD_FEED,
    CMD_FOCUS_MODE,
    CMD_HOLIDAY_DECOR,
    CMD_LIFE_NIGHT,
    CMD_LIFE_MORNING,
    CMD_LIFE_BATTERY,
    CMD_LIFE_WORK_BREAK,
    CMD_KEY_HABITS,
    CMD_IDLE_ANIMATIONS,
    CMD_CURSOR_PLAY,
    CMD_ROAMING,
    CMD_KNOCK_THINGS,
    CMD_ROAM_NOW,
    CMD_QUIT,
    /// 品种：CMD_PET_BASE + 在 PetLibrary::all() 里的下标
    CMD_PET_BASE = 2000,
    /// 装扮：CMD_ACCESSORY_BASE + 在 CatAccessoryAllCases() 里的下标
    CMD_ACCESSORY_BASE = 2300,
    /// 「🏠 串门」子菜单：VisitMenuBuilder 从这里往上分命令号（每项一个闭包）
    CMD_VISIT_BASE = 3000,
    CMD_VISIT_END = 3900,
    /// 番茄钟、踢文件、编程助手、听歌、开会这几个子菜单：同样每项一个闭包
    CMD_WORK_BASE = 4000,
    CMD_WORK_END = 4900
};

struct AppState {
    HWND hwnd = nullptr;
    HWND menuOwnerHwnd = nullptr; // Non-NOACTIVATE helper window so TrackPopupMenu from tray NEVER fails!
    HICON trayIcon = nullptr;
    NOTIFYICONDATAW nid = {};

    ShellSettings settings;
    /// 输入引擎装在公共层的 InputEngine::shared() 里（物理直接读它），这里留个指针给窗口消息用
    WinInputEngine* input = nullptr;
    /// CatPhysics 不能拷贝；出了 NaN 要整个换一个新的
    std::unique_ptr<CatPhysics> physics = std::make_unique<CatPhysics>();
    /// 满屏漫游：侧身小猫、窗口顶积雪、掉下桌的小东西（和 macOS 版 AppDelegate 的漫游部分一样）
    RoamShell roamShell;
    /// 串门（macOS 的 AppDelegate.visits）：wWinMain 里 OleInitialize 之后建、GdiplusShutdown 之前放掉
    /// （客人带来的图是 GDI+ 位图，气泡、客人猫都是分层窗口）
    std::unique_ptr<VisitCompanion> visits;
    /// 写带话 / 给客人回话的输入框、小猫的小本本（用到时才建）
    std::unique_ptr<VisitComposeController> visitCompose;
    std::unique_ptr<NotebookWindow> notebookWindow;
    /// VisitCompanion 的超时检查每 0.5 秒一次（Swift 里是它自己的 Timer）
    double nextVisitTick = 0.0;
    bool inVisitHeartbeat = false;
    /// 调试参数（--visit-demo 这些）排着的事：到点在 visitsHeartbeat 里做；run 返回 false 且 every > 0 就过一会儿再试
    struct VisitDebugTask {
        double at = 0;
        double every = 0;
        std::function<bool()> run;
    };
    std::vector<VisitDebugTask> visitDebugTasks;
    /// `--log-notices`：串门的气泡同时打到调试输出（OutputDebugString），联调时对着看
    bool logVisitNotices = false;
    /// 托盘提示上次写的是什么（拴着时显示倒计时、番茄钟倒计时）
    std::wstring trayTip;

    // 第四期（macOS 的 AppDelegate.focus / fileKick / statePublisher）
    /// 番茄钟：专注时小猫趴在你的窗口上陪你，到点举牌叫你休息（wWinMain 里按命令行建，`--focus-seconds` 调试用）
    std::unique_ptr<FocusCompanion> focus;
    /// 踢飞文件：图标是 GDI+ 位图，GdiplusShutdown 之前放掉
    std::unique_ptr<FileKickCompanion> fileKick;
    /// %APPDATA%\CoolCat\state.json：给 `CoolCat.exe ctl state` 和 AI agent 读
    CatStatePublisher statePublisher;
    double lastStateCheck = 0.0;
    /// 气泡里的逐行明细每秒刷 4 次就够
    double lastClaudeLinesUpdate = 0.0;
    /// 番茄钟每秒推进一次、开会每 1.5 秒查一次（Swift 里各自的 Timer）
    double nextFocusTick = 0.0;
    double nextMeetingPoll = 0.0;
    /// 最近一次在前台的别人的窗口（点托盘时前台会变成任务栏）：菜单里「踢选中的文件」要回到它那儿去拿选中项
    HWND lastUserForeground = nullptr;

    bool isVisible = true;
    bool isDragging = false;
    POINT dragStartCursor = {};
    POINT dragStartWinOrigin = {};
    bool hasLastHover = false;
    Pt lastHoverCanvas = {};

    // Reusable 32-bit premultiplied DIB backing buffer
    HDC memDC = nullptr;
    HBITMAP dibBmp = nullptr;
    HBITMAP oldBmp = nullptr;
    void* dibBits = nullptr;
    int bufW = 0;
    int bufH = 0;

    double lastTickTime = 0.0;
    /// 生活陪伴：深夜 / 早晨咖啡 / 电量 / 久坐，每 5 秒看一眼（和 macOS 版一样）
    LifeCompanion life{Defaults::standard().string("CoolCat.LastCoffeeDay")};
    double nextLifeTick = 0.0;
    bool demoActive = false;
    double demoStartTime = 0.0;
    int demoStepIdx = 0;

    std::wstring availableUpdateVersion;
    std::wstring availableUpdateUrl;
    bool isUpdating = false;

    // Robustness against games, Win+L, sleep and display changes
    double nextFrameTime = 0.0;
    double lastRenderTime = 0.0;
    double nextHousekeepingTime = 0.0;
    double pendingTopmostTime = 0.0;
    int ulwFailures = 0;
    bool isElevated = false;
    bool foregroundBlocksKeys = false;   // foreground app runs as admin -> Windows (UIPI) hides its keys from us
    double lastBlockedForegroundTime = 0.0;
    bool warnedElevatedForeground = false;
    HWINEVENTHOOK foregroundHook = nullptr;
    bool sessionNotifyRegistered = false;

    void destroyBuffer() {
        if (memDC && oldBmp) SelectObject(memDC, oldBmp);
        if (dibBmp) DeleteObject(dibBmp);
        if (memDC) DeleteDC(memDC);
        memDC = nullptr; dibBmp = nullptr; oldBmp = nullptr; dibBits = nullptr;
        bufW = 0; bufH = 0;
    }

    void ensureBuffer(int w, int h) {
        if (w == bufW && h == bufH && memDC && dibBits) return;
        destroyBuffer();

        HDC screenDC = GetDC(nullptr);
        memDC = CreateCompatibleDC(screenDC);
        ReleaseDC(nullptr, screenDC);

        BITMAPINFO bmi = {};
        bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bmi.bmiHeader.biWidth = w;
        bmi.bmiHeader.biHeight = -h; // top-down 32bpp DIB
        bmi.bmiHeader.biPlanes = 1;
        bmi.bmiHeader.biBitCount = 32;
        bmi.bmiHeader.biCompression = BI_RGB;

        dibBmp = CreateDIBSection(memDC, &bmi, DIB_RGB_COLORS, &dibBits, nullptr, 0);
        if (dibBmp) {
            oldBmp = (HBITMAP)SelectObject(memDC, dibBmp);
            bufW = w;
            bufH = h;
        }
    }
};

AppState* g_app = nullptr;

HICON createCatTrayIcon();
void refreshTrayTip(AppState& app);

// MARK: - Windows Auto-Start (HKCU\Software\Microsoft\Windows\CurrentVersion\Run)

std::wstring getCurrentExeQuotedPath() {
    wchar_t buf[MAX_PATH * 2] = {};
    DWORD len = GetModuleFileNameW(nullptr, buf, (DWORD)(sizeof(buf) / sizeof(buf[0]) - 1));
    if (len == 0) return L"";
    return L"\"" + std::wstring(buf, len) + L"\"";
}

bool isAutoStartEnabled() {
    HKEY hKey = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, KEY_READ, &hKey) != ERROR_SUCCESS) {
        return false;
    }
    DWORD type = 0, size = 0;
    bool exists = (RegQueryValueExW(hKey, L"CoolCat", nullptr, &type, nullptr, &size) == ERROR_SUCCESS && size > 0);
    RegCloseKey(hKey);
    return exists;
}

bool setAutoStartEnabled(bool enable) {
    HKEY hKey = nullptr;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, nullptr, 0, KEY_WRITE, nullptr, &hKey, nullptr) != ERROR_SUCCESS) {
        return false;
    }
    bool ok = false;
    if (enable) {
        std::wstring cmd = getCurrentExeQuotedPath();
        if (!cmd.empty()) {
            ok = (RegSetValueExW(hKey, L"CoolCat", 0, REG_SZ, (const BYTE*)cmd.c_str(), (DWORD)((cmd.size() + 1) * sizeof(wchar_t))) == ERROR_SUCCESS);
        }
    } else {
        LSTATUS st = RegDeleteValueW(hKey, L"CoolCat");
        ok = (st == ERROR_SUCCESS || st == ERROR_FILE_NOT_FOUND);
    }
    RegCloseKey(hKey);
    return ok;
}

void showTrayBalloon(AppState& app, const wchar_t* title, const wchar_t* body) {
    NOTIFYICONDATAW b = app.nid;
    b.uFlags = NIF_INFO;
    b.dwInfoFlags = NIIF_INFO | NIIF_NOSOUND;
    wcsncpy_s(b.szInfoTitle, title, _TRUNCATE);
    wcsncpy_s(b.szInfo, body, _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &b);
}

// MARK: - Elevation (UIPI) helpers
//
// Many games (and launchers such as WeGame / anti-cheat clients) run as administrator. Windows'
// User Interface Privilege Isolation then refuses to deliver that window's keystrokes to normal
// programs — Raw Input, GetAsyncKeyState and low-level hooks all go silent — while mouse movement
// is still visible. That is exactly the "cat only sees the mouse in games" report. The only fix
// is for CoolCat to run at the same level, so we detect it and offer an admin relaunch.

bool isCurrentProcessElevated() {
    HANDLE tok = nullptr;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &tok)) return false;
    TOKEN_ELEVATION te = {};
    DWORD sz = 0;
    bool elevated = GetTokenInformation(tok, TokenElevation, &te, sizeof(te), &sz) && te.TokenIsElevated != 0;
    CloseHandle(tok);
    return elevated;
}

bool isProcessElevatedOrProtected(DWORD pid) {
    HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!h) return GetLastError() == ERROR_ACCESS_DENIED; // protected / anti-cheat processes
    bool elevated = false;
    HANDLE tok = nullptr;
    if (OpenProcessToken(h, TOKEN_QUERY, &tok)) {
        TOKEN_ELEVATION te = {};
        DWORD sz = 0;
        if (GetTokenInformation(tok, TokenElevation, &te, sizeof(te), &sz)) elevated = te.TokenIsElevated != 0;
        CloseHandle(tok);
    } else {
        elevated = (GetLastError() == ERROR_ACCESS_DENIED);
    }
    CloseHandle(h);
    return elevated;
}

bool commandLineHasFlag(const wchar_t* flag) {
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!argv) return false;
    bool found = false;
    for (int i = 1; i < argc; ++i) {
        if (_wcsicmp(argv[i], flag) == 0) { found = true; break; }
    }
    LocalFree(argv);
    return found;
}

/// Starts a new elevated copy of this exe (UAC prompt). Returns false if the user declined.
bool relaunchSelfElevated(const wchar_t* params) {
    wchar_t exe[MAX_PATH * 2] = {};
    if (GetModuleFileNameW(nullptr, exe, (DWORD)(sizeof(exe) / sizeof(exe[0]) - 1)) == 0) return false;
    SHELLEXECUTEINFOW sei = {};
    sei.cbSize = sizeof(sei);
    sei.fMask = SEE_MASK_NOASYNC;
    sei.lpVerb = L"runas";
    sei.lpFile = exe;
    sei.lpParameters = params;
    sei.nShow = SW_SHOWNORMAL;
    return ShellExecuteExW(&sei) != FALSE;
}

/// True when the foreground window covers its whole monitor (borderless / fullscreen games).
bool isForegroundFullscreen() {
    HWND fg = GetForegroundWindow();
    if (!fg || fg == GetDesktopWindow() || fg == GetShellWindow()) return false;
    wchar_t cls[64] = {};
    GetClassNameW(fg, cls, 63);
    if (wcscmp(cls, L"WorkerW") == 0 || wcscmp(cls, L"Progman") == 0) return false;
    RECT wr = {};
    if (!GetWindowRect(fg, &wr)) return false;
    MONITORINFO mi = {};
    mi.cbSize = sizeof(mi);
    if (!GetMonitorInfoW(MonitorFromWindow(fg, MONITOR_DEFAULTTONEAREST), &mi)) return false;
    return wr.left <= mi.rcMonitor.left && wr.top <= mi.rcMonitor.top &&
           wr.right >= mi.rcMonitor.right && wr.bottom >= mi.rcMonitor.bottom;
}

// MARK: - Auto Update Checker (GitHub Releases via WinHTTP)

struct UpdateCheckResult {
    bool ok = false;
    bool manual = false;
    bool hasUpdate = false;
    std::wstring latestTag;
    std::wstring releaseUrl;
};

std::wstring utf8ToWide(const std::string& s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), nullptr, 0);
    if (n <= 0) return L"";
    std::wstring w(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), (int)s.size(), &w[0], n);
    return w;
}

std::string extractJsonStringField(const std::string& json, const char* fieldName) {
    std::string key = std::string("\"") + fieldName + "\"";
    size_t pos = json.find(key);
    if (pos == std::string::npos) return "";
    pos = json.find(':', pos + key.size());
    if (pos == std::string::npos) return "";
    pos = json.find('"', pos + 1);
    if (pos == std::string::npos) return "";
    size_t end = json.find('"', pos + 1);
    if (end == std::string::npos) return "";
    return json.substr(pos + 1, end - pos - 1);
}

bool isSemVerNewer(const std::wstring& lhs, const std::wstring& rhs) {
    auto parse = [](const std::wstring& v) {
        std::vector<int> parts;
        size_t i = 0;
        while (i < v.size() && (v[i] == L'v' || v[i] == L'V' || v[i] == L' ')) i++;
        int cur = 0; bool inNum = false;
        for (; i < v.size(); ++i) {
            if (v[i] >= L'0' && v[i] <= L'9') {
                cur = cur * 10 + (v[i] - L'0');
                inNum = true;
            } else if (v[i] == L'.') {
                parts.push_back(inNum ? cur : 0);
                cur = 0; inNum = false;
            } else {
                break;
            }
        }
        if (inNum) parts.push_back(cur);
        return parts;
    };
    auto a = parse(lhs);
    auto b = parse(rhs);
    size_t n = std::max(a.size(), b.size());
    for (size_t i = 0; i < n; ++i) {
        int va = i < a.size() ? a[i] : 0;
        int vb = i < b.size() ? b[i] : 0;
        if (va != vb) return va > vb;
    }
    return false;
}

/// "1.3.3" -> 10303. Stored as a window property so a newly launched (newer) build can tell
/// which version is already running. Builds up to 1.3.2 never set it, which reads back as 0.
int versionToNumber(const std::wstring& v) {
    int parts[3] = { 0, 0, 0 };
    int idx = 0;
    for (wchar_t c : v) {
        if (c >= L'0' && c <= L'9') parts[idx] = parts[idx] * 10 + (c - L'0');
        else if (c == L'.') { if (++idx >= 3) break; }
    }
    return parts[0] * 10000 + parts[1] * 100 + parts[2];
}

std::wstring currentExePath() {
    wchar_t buf[MAX_PATH * 2] = {};
    DWORD len = GetModuleFileNameW(nullptr, buf, (DWORD)(sizeof(buf) / sizeof(buf[0]) - 1));
    return std::wstring(buf, len);
}

std::string extractVersionFromHtml(const std::string& html) {
    auto parseVerAt = [&](size_t pos) -> std::string {
        if (pos >= html.size() || (html[pos] != 'v' && html[pos] != 'V')) return "";
        size_t i = pos + 1;
        int dots = 0;
        std::string ver = "v";
        while (i < html.size()) {
            char c = html[i];
            if (c >= '0' && c <= '9') {
                ver.push_back(c);
            } else if (c == '.') {
                dots++;
                ver.push_back(c);
            } else {
                break;
            }
            i++;
        }
        return (dots >= 2 && ver.size() > 5) ? ver : "";
    };

    const char* marker = "\xE5\xB7\xB2\xE5\x8F\x91\xE5\xB8\x83"; // "已发布" in UTF-8
    size_t mPos = html.find(marker);
    if (mPos != std::string::npos) {
        size_t searchStart = (mPos > 32) ? (mPos - 32) : 0;
        for (size_t i = mPos; i > searchStart; --i) {
            if (html[i - 1] == 'v' || html[i - 1] == 'V') {
                std::string v = parseVerAt(i - 1);
                if (!v.empty()) return v;
            }
        }
    }

    const char* verPrefix = "\xE7\x89\x88\xE6\x9C\xAC "; // "版本 " in UTF-8
    size_t vPos = html.find(verPrefix);
    if (vPos != std::string::npos) {
        std::string v = parseVerAt(vPos + 7);
        if (!v.empty()) return v;
    }
    return "";
}

std::string fetchWorkBuddyPath(HINTERNET hConnect, LPCWSTR path) {
    std::string body;
    HINTERNET hRequest = WinHttpOpenRequest(hConnect, L"GET", path, nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, WINHTTP_FLAG_SECURE);
    if (hRequest) {
        if (WinHttpSendRequest(hRequest, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
            WinHttpReceiveResponse(hRequest, nullptr)) {
            DWORD statusCode = 0, statusSize = sizeof(statusCode);
            WinHttpQueryHeaders(hRequest, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX, &statusCode, &statusSize, WINHTTP_NO_HEADER_INDEX);
            if (statusCode >= 200 && statusCode < 300) {
                DWORD avail = 0;
                while (WinHttpQueryDataAvailable(hRequest, &avail) && avail > 0) {
                    std::vector<char> buf(avail);
                    DWORD readBytes = 0;
                    if (WinHttpReadData(hRequest, buf.data(), avail, &readBytes) && readBytes > 0) {
                        body.append(buf.data(), readBytes);
                    } else {
                        break;
                    }
                }
            }
        }
        WinHttpCloseHandle(hRequest);
    }
    return body;
}

HINTERNET openWinHttpSession(const std::wstring& ua) {
    // Windows 8.1+ supports AUTOMATIC_PROXY; Windows 7 requires DEFAULT_PROXY.
    HINTERNET hSession = WinHttpOpen(ua.c_str(), WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!hSession) {
        hSession = WinHttpOpen(ua.c_str(), WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    }
    if (hSession) {
        // Enable TLS 1.2 explicitly for Windows 7 SP1 (KB3140245) compatibility
        DWORD protos = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 | WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_1 | WINHTTP_FLAG_SECURE_PROTOCOL_TLS1;
        WinHttpSetOption(hSession, WINHTTP_OPTION_SECURE_PROTOCOLS, &protos, sizeof(protos));
    }
    return hSession;
}

void enableBestDpiAwareness() {
    // 1. Windows 10 1703+: Per-Monitor V2 DPI Awareness (dynamically loaded so Win7/8 won't fail to launch)
    if (HMODULE hUser32 = GetModuleHandleW(L"user32.dll")) {
        using SetDpiCtxFn = BOOL(WINAPI*)(HANDLE);
        auto fn = reinterpret_cast<SetDpiCtxFn>(GetProcAddress(hUser32, "SetProcessDpiAwarenessContext"));
        if (fn && fn(reinterpret_cast<HANDLE>(static_cast<INT_PTR>(-4)))) {
            return;
        }
    }
    // 2. Windows 8.1+: Per-Monitor DPI Awareness via shcore.dll
    if (HMODULE hShcore = LoadLibraryW(L"shcore.dll")) {
        using SetDpiAwareFn = HRESULT(WINAPI*)(int);
        auto fn = reinterpret_cast<SetDpiAwareFn>(GetProcAddress(hShcore, "SetProcessDpiAwareness"));
        bool ok = (fn && SUCCEEDED(fn(2)));
        FreeLibrary(hShcore);
        if (ok) return;
    }
    // 3. Windows Vista / 7: System DPI Awareness
    if (HMODULE hUser32 = GetModuleHandleW(L"user32.dll")) {
        using SetSysDpiFn = BOOL(WINAPI*)();
        auto fn = reinterpret_cast<SetSysDpiFn>(GetProcAddress(hUser32, "SetProcessDPIAware"));
        if (fn) fn();
    }
}

struct UpdateCheckThreadParams {
    HWND notifyHwnd;
    bool manual;
    int delayMs;
};

DWORD WINAPI updateCheckThreadProc(LPVOID param) {
    auto* p = static_cast<UpdateCheckThreadParams*>(param);
    HWND notifyHwnd = p->notifyHwnd;
    bool manual = p->manual;
    int delayMs = p->delayMs;
    delete p;

    if (delayMs > 0) Sleep((DWORD)delayMs);
    auto* res = new UpdateCheckResult();
    res->manual = manual;

    std::wstring ua = std::wstring(L"CoolCat/") + APP_VERSION;
    HINTERNET hSession = openWinHttpSession(ua);
    if (hSession) {
        WinHttpSetTimeouts(hSession, 8000, 8000, 8000, 8000);
        HINTERNET hConnect = WinHttpConnect(hSession, L"api.github.com", INTERNET_DEFAULT_HTTPS_PORT, 0);
        if (hConnect) {
            std::string body = fetchWorkBuddyPath(hConnect, L"/repos/frankorbit/CoolCat/releases/latest");
            std::string tag = extractJsonStringField(body, "tag_name");
            std::string url = extractJsonStringField(body, "html_url");

            if (tag.empty()) {
                std::string html = fetchWorkBuddyPath(hConnect, L"/repos/frankorbit/CoolCat/releases/latest");
                tag = extractVersionFromHtml(html);
            }

            if (!tag.empty()) {
                res->ok = true;
                res->latestTag = utf8ToWide(tag);
                res->releaseUrl = url.empty() ? UPDATE_PAGE_URL : utf8ToWide(url);
                res->hasUpdate = isSemVerNewer(res->latestTag, APP_VERSION);
            }
            WinHttpCloseHandle(hConnect);
        }
        WinHttpCloseHandle(hSession);
    }

    if (!PostMessageW(notifyHwnd, WM_UPDATE_CHECK_DONE, 0, reinterpret_cast<LPARAM>(res))) {
        delete res;
    }
    return 0;
}

void startAsyncUpdateCheck(HWND notifyHwnd, bool manual, int delayMs = 0) {
    if (!kUpdateChecksEnabled) {
        if (manual) ShellExecuteW(nullptr, L"open", UPDATE_PAGE_URL, nullptr, nullptr, SW_SHOWNORMAL);
        return;
    }
    auto* params = new UpdateCheckThreadParams{ notifyHwnd, manual, delayMs };
    HANDLE hThread = CreateThread(nullptr, 0, updateCheckThreadProc, params, 0, nullptr);
    if (hThread) {
        CloseHandle(hThread);
    } else {
        delete params;
    }
}

struct UpdateDownloadResult {
    bool ok = false;
    std::wstring batPath;
};

DWORD WINAPI updateDownloadThreadProc(LPVOID param) {
    HWND notifyHwnd = reinterpret_cast<HWND>(param);
    auto* res = new UpdateDownloadResult();
    std::string exeBytes;

    std::wstring ua = std::wstring(L"CoolCat/") + APP_VERSION;
    HINTERNET hSession = openWinHttpSession(ua);
        if (hSession) {
            WinHttpSetTimeouts(hSession, 10000, 10000, 30000, 60000);
            HINTERNET hConnect = WinHttpConnect(hSession, L"github.com", INTERNET_DEFAULT_HTTPS_PORT, 0);
            if (hConnect) {
                exeBytes = fetchWorkBuddyPath(hConnect, UPDATE_WIN_EXE_PATH);
                WinHttpCloseHandle(hConnect);
            }
            WinHttpCloseHandle(hSession);
        }

        if (exeBytes.size() > 50000 && exeBytes[0] == 'M' && exeBytes[1] == 'Z') {
            wchar_t curExe[MAX_PATH] = {};
            GetModuleFileNameW(nullptr, curExe, MAX_PATH);
            wchar_t tempDir[MAX_PATH] = {};
            GetTempPathW(MAX_PATH, tempDir);

            // Keep a real .exe extension so the fallback below can launch it directly.
            std::wstring curExeStr(curExe);
            std::wstring newExePath = (curExeStr.size() > 4 && _wcsicmp(curExeStr.c_str() + curExeStr.size() - 4, L".exe") == 0)
                ? curExeStr.substr(0, curExeStr.size() - 4) + L".update.exe"
                : curExeStr + L".update.exe";
            HANDLE hNew = CreateFileW(newExePath.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
            if (hNew == INVALID_HANDLE_VALUE) {
                newExePath = std::wstring(tempDir) + L"CoolCat_update.exe";
                hNew = CreateFileW(newExePath.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
            }
            if (hNew != INVALID_HANDLE_VALUE) {
                DWORD written = 0;
                BOOL okWrite = WriteFile(hNew, exeBytes.data(), (DWORD)exeBytes.size(), &written, nullptr);
                CloseHandle(hNew);
                if (okWrite && written == (DWORD)exeBytes.size()) {
                    std::wstring batPath = std::wstring(tempDir) + L"coolcat_update.bat";
                    DWORD pid = GetCurrentProcessId();
                    std::string batUtf8 = "@echo off\r\n:wait\r\n"
                        "tasklist /FI \"PID eq " + std::to_string(pid) + "\" 2>nul | find \"" + std::to_string(pid) + "\" >nul\r\n"
                        "if not errorlevel 1 (\r\n"
                        "  ping -n 2 127.0.0.1 >nul\r\n"
                        "  goto wait\r\n"
                        ")\r\n";

                    auto wideToUtf8 = [](const std::wstring& w) -> std::string {
                        if (w.empty()) return "";
                        int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), nullptr, 0, nullptr, nullptr);
                        std::string s(n, '\0');
                        WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), &s[0], n, nullptr, nullptr);
                        return s;
                    };
                    // Use local ANSI codepage for cmd.exe .bat compatibility
                    auto wideToAcp = [](const std::wstring& w) -> std::string {
                        if (w.empty()) return "";
                        int n = WideCharToMultiByte(CP_ACP, 0, w.c_str(), (int)w.size(), nullptr, 0, nullptr, nullptr);
                        std::string s(n, '\0');
                        WideCharToMultiByte(CP_ACP, 0, w.c_str(), (int)w.size(), &s[0], n, nullptr, nullptr);
                        return s;
                    };
                    (void)wideToUtf8;
                    std::string srcAcp = wideToAcp(newExePath);
                    std::string dstAcp = wideToAcp(curExe);

                    // Per-user fallback location (no admin rights needed) for when the old exe cannot be
                    // overwritten (read-only folder, antivirus lock...). Previously the move failed silently,
                    // the OLD exe was restarted and users kept being told a new version was available.
                    wchar_t localAppData[MAX_PATH] = {};
                    GetEnvironmentVariableW(L"LOCALAPPDATA", localAppData, MAX_PATH);
                    std::wstring fallbackDirW = localAppData[0] ? (std::wstring(localAppData) + L"\\Programs\\CoolCat")
                                                                : (std::wstring(tempDir) + L"CoolCat");
                    std::string fbDirAcp = wideToAcp(fallbackDirW);
                    std::string fbExeAcp = fbDirAcp + "\\CoolCat.exe";

                    batUtf8 += "set /a tries=0\r\n"
                               ":retry\r\n"
                               "move /y \"" + srcAcp + "\" \"" + dstAcp + "\" >nul 2>&1\r\n"
                               "if not errorlevel 1 goto launch\r\n"
                               "set /a tries+=1\r\n"
                               "if %tries% lss 15 (\r\n"
                               "  ping -n 2 127.0.0.1 >nul\r\n"
                               "  goto retry\r\n"
                               ")\r\n"
                               "if not exist \"" + fbDirAcp + "\" mkdir \"" + fbDirAcp + "\"\r\n"
                               "copy /y \"" + srcAcp + "\" \"" + fbExeAcp + "\" >nul 2>&1\r\n"
                               "if errorlevel 1 goto launch\r\n"
                               "del /q \"" + srcAcp + "\" >nul 2>&1\r\n"
                               "start \"\" \"" + fbExeAcp + "\"\r\n"
                               "goto done\r\n"
                               ":launch\r\n"
                               "start \"\" \"" + dstAcp + "\"\r\n"
                               ":done\r\n"
                               "del \"%~f0\"\r\n";

                    HANDLE hBat = CreateFileW(batPath.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
                    if (hBat != INVALID_HANDLE_VALUE) {
                        DWORD bw = 0;
                        BOOL okBat = WriteFile(hBat, batUtf8.data(), (DWORD)batUtf8.size(), &bw, nullptr);
                        CloseHandle(hBat);
                        if (okBat && bw == (DWORD)batUtf8.size()) {
                            res->ok = true;
                            res->batPath = batPath;
                        }
                    }
                }
            }
        }

        if (!PostMessageW(notifyHwnd, WM_UPDATE_DOWNLOAD_DONE, 0, reinterpret_cast<LPARAM>(res))) {
            delete res;
        }
    return 0;
}

void startInAppUpdate(AppState& app) {
    if (app.isUpdating || !app.menuOwnerHwnd) return;
    app.isUpdating = true;
    HANDLE hThread = CreateThread(nullptr, 0, updateDownloadThreadProc, app.menuOwnerHwnd, 0, nullptr);
    if (hThread) {
        CloseHandle(hThread);
    } else {
        app.isUpdating = false;
    }
}

void registerTrayIcon(AppState& app) {
    if (!app.trayIcon) app.trayIcon = createCatTrayIcon();
    app.nid = {};
    app.nid.cbSize = sizeof(app.nid);
    app.nid.hWnd = app.menuOwnerHwnd ? app.menuOwnerHwnd : app.hwnd;
    app.nid.uID = 1;
    app.nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    app.nid.uCallbackMessage = WM_TRAYICON;
    app.nid.hIcon = app.trayIcon;
    wcscpy_s(app.nid.szTip, L"CoolCat \u9ED1\u732B\u952E\u76D8\u684C\u5BA0 (\u53F3\u952E/\u5DE6\u952E\u6253\u5F00\u83DC\u5355)");
    Shell_NotifyIconW(NIM_ADD, &app.nid);
    // 托盘图标重建了（资源管理器重启）：提示回到默认，下一秒 refreshTrayTip 再按需改
    app.trayTip.clear();
}

HICON createCatTrayIcon() {
    using namespace Gdiplus;
    constexpr int sz = 32;
    Bitmap bmp(sz, sz, PixelFormat32bppPARGB);
    Graphics g(&bmp);
    g.SetSmoothingMode(SmoothingModeAntiAlias);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));

    SolidBrush black(Gdiplus::Color(255, 22, 22, 26));
    PointF lEar[3] = { {4, 15}, {6, 3}, {14, 11} };
    PointF rEar[3] = { {28, 15}, {26, 3}, {18, 11} };
    g.FillPolygon(&black, lEar, 3);
    g.FillPolygon(&black, rEar, 3);
    g.FillEllipse(&black, 4.0f, 8.0f, 24.0f, 21.0f);

    SolidBrush lime(Gdiplus::Color(255, 201, 242, 64));
    g.FillEllipse(&lime, 8.5f, 14.5f, 6.0f, 5.2f);
    g.FillEllipse(&lime, 17.5f, 14.5f, 6.0f, 5.2f);
    g.FillEllipse(&black, 10.7f, 15.2f, 1.8f, 3.8f);
    g.FillEllipse(&black, 19.7f, 15.2f, 1.8f, 3.8f);

    HICON hIcon = nullptr;
    bmp.GetHICON(&hIcon);
    return hIcon;
}

void computeDefaultOrigin(int w, int h, int& outX, int& outY) {
    RECT work = {};
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
    outX = work.right - w - 24;
    outY = work.bottom - h - 12;
}

/// 小猫所在屏幕的缩放（100% = 1）：macOS 按「点」画，Retina 屏自动放大；Windows 是物理像素，要自己乘上，两边看起来才一样大
float dpiScale(HWND hwnd) {
    const UINT dpi = hwnd ? GetDpiForWindow(hwnd) : 0;
    return dpi > 0 ? static_cast<float>(dpi) / 96.0f : 1.0f;
}

/// 画布一个点占多少物理像素：设置里的大小 × 屏幕缩放
float pixelsPerPoint(const AppState& app) { return app.settings.scale * dpiScale(app.hwnd); }

void applyWindowScaleAndPosition(AppState& app, bool anchorBottomCenter, bool persist = true) {
    int newW = (int)std::round(CatPhysics::canvasSize.width * pixelsPerPoint(app));
    int newH = (int)std::round(CatPhysics::canvasSize.height * pixelsPerPoint(app));

    int x = app.settings.posX;
    int y = app.settings.posY;
    if (anchorBottomCenter && app.hwnd) {
        RECT r = {};
        GetWindowRect(app.hwnd, &r);
        int oldMidX = (r.left + r.right) / 2;
        int oldBotY = r.bottom;
        x = oldMidX - newW / 2;
        y = oldBotY - newH;
    } else if (x == -99999 || y == -99999) {
        computeDefaultOrigin(newW, newH, x, y);
    }

    // Clamp onto virtual desktop so saved off-monitor coords never get lost
    int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
    int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
    int vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
    int vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    if (x + newW < vx + 40 || x > vx + vw - 40 || y + newH < vy + 40 || y > vy + vh - 40) {
        computeDefaultOrigin(newW, newH, x, y);
    }

    HWND insertAfter = app.settings.alwaysOnTop ? HWND_TOPMOST : HWND_NOTOPMOST;
    SetWindowPos(app.hwnd, insertAfter, x, y, newW, newH, SWP_NOACTIVATE);
    if (persist) {
        app.settings.posX = x;
        app.settings.posY = y;
        app.settings.saveToRegistry();
    }
}

/// Puts the cat back on top of other topmost windows (borderless/fullscreen games that make
/// themselves topmost after launching used to bury the cat, which looked like it "vanished").
void assertTopmost(AppState& app) {
    if (!app.hwnd || !app.isVisible || !app.settings.alwaysOnTop) return;
    SetWindowPos(app.hwnd, HWND_TOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_NOSENDCHANGING);
}

/// Full self-repair after Win+L unlock, sleep/resume, display-mode changes (games switching
/// resolution) or a rendering stall: clears stuck keys, re-registers Raw Input, rebuilds the
/// layered-window buffer, restarts the frame timer and re-places the window on a visible monitor
/// WITHOUT overwriting the user's saved position.
void recoverAfterSystemEvent(AppState& app) {
    if (!app.hwnd) return;
    double now = nowSeconds();
    app.input->resetAllState();
    app.input->registerRawInput(app.hwnd);
    app.input->markMouseActivity(now); // wake the cat up so it visibly greets the user again
    app.destroyBuffer();
    app.ulwFailures = 0;
    app.isDragging = false;
    app.lastTickTime = now;
    app.nextFrameTime = 0.0;
    app.lastRenderTime = now;
    KillTimer(app.hwnd, TIMER_RENDER);
    SetTimer(app.hwnd, TIMER_RENDER, 16, nullptr);
    if (app.isVisible) ShowWindow(app.hwnd, SW_SHOWNOACTIVATE);
    applyWindowScaleAndPosition(app, false, false);
    app.pendingTopmostTime = now + 1.5; // some games re-assert topmost shortly after a mode switch
}

/// Once per second: watchdog + game helpers.
void housekeeping(AppState& app) {
    double now = nowSeconds();
    if (now < app.nextHousekeepingTime) return;
    app.nextHousekeepingTime = now + 1.0;
    if (!app.hwnd) return;
    refreshTrayTip(app);

    // Rendering stalled for >2s while visible (e.g. the layered window lost its surface): self-heal.
    if (app.isVisible && app.lastRenderTime > 0.0 && now - app.lastRenderTime > 2.0) {
        recoverAfterSystemEvent(app);
        return;
    }
    if (app.isVisible && !IsWindowVisible(app.hwnd)) ShowWindow(app.hwnd, SW_SHOWNOACTIVATE);

    bool fullscreenFg = isForegroundFullscreen();
    if (app.pendingTopmostTime > 0.0 && now >= app.pendingTopmostTime) {
        app.pendingTopmostTime = 0.0;
        assertTopmost(app);
    } else if (fullscreenFg) {
        assertTopmost(app);
    }

    // Detect admin-level games whose keystrokes Windows withholds from us.
    app.foregroundBlocksKeys = false;
    if (!app.isElevated) {
        HWND fg = GetForegroundWindow();
        DWORD pid = 0;
        if (fg) GetWindowThreadProcessId(fg, &pid);
        if (pid && pid != GetCurrentProcessId() && isProcessElevatedOrProtected(pid)) {
            app.foregroundBlocksKeys = true;
            app.lastBlockedForegroundTime = now;
            if (fullscreenFg && !app.warnedElevatedForeground) {
                app.warnedElevatedForeground = true;
                showTrayBalloon(app,
                    L"CoolCat 听不到这个游戏的键盘",
                    L"该游戏以管理员权限运行，Windows 会拦截它的键盘输入。右键小猫/托盘图标 →「以管理员身份重新启动」即可恢复。");
            }
        }
    }
}

void quitApp(AppState& app) {
    // Destroying the overlay runs the normal WM_DESTROY cleanup (tray icon, hotkey...) and quits.
    if (app.hwnd && IsWindow(app.hwnd)) DestroyWindow(app.hwnd);
    else PostQuitMessage(0);
}

void setClickThrough(HWND hwnd, bool transparent) {
    LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    bool isTrans = (ex & WS_EX_TRANSPARENT) != 0;
    if (isTrans != transparent) {
        if (transparent) ex |= WS_EX_TRANSPARENT;
        else ex &= ~WS_EX_TRANSPARENT;
        SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex);
    }
}

// MARK: - 串门（macOS 版 AppDelegate 的串门部分：setupVisits、菜单「🏠 串门」、带话 / 回话、小本本）
//
// 没有设置窗口（第六期）之前，macOS 设置里「串门」那一节的选项（开关、门、名字、常用带话、收到带话的默认样式、
// 自己串门时随机带一句、客人预览）都放在托盘菜单「🏠 串门」里。

std::vector<std::wstring> commandLineArgs() {
    std::vector<std::wstring> out;
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    if (!argv) return out;
    for (int i = 0; i < argc; ++i) out.emplace_back(argv[i]);
    LocalFree(argv);
    return out;
}

std::string wideToUtf8(const std::wstring& w) {
    if (w.empty()) return {};
    const int n = WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    if (n <= 0) return {};
    std::string out(static_cast<size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.c_str(), (int)w.size(), &out[0], n, nullptr, nullptr);
    return out;
}

void logVisitLine(const AppState& app, const char* tag, const std::string& text) {
    if (!app.logVisitNotices) return;
    OutputDebugStringW((utf8ToWide(std::string("[") + tag + "] " + text) + L"\n").c_str());
}

// MARK: 一行字的输入框（改名字、加常用带话）

/// 内存里拼的对话框模板：一行说明 + 单行输入框 + 好 / 取消。DialogBoxIndirectParam 自带 Tab / 回车 / Esc
struct TextPromptState {
    std::wstring title;
    std::wstring prompt;
    std::wstring text;
    int maxChars = 40;
    bool accepted = false;
};

INT_PTR CALLBACK textPromptProc(HWND dlg, UINT msg, WPARAM wp, LPARAM lp) {
    constexpr int kPromptID = 100;
    constexpr int kEditID = 101;
    switch (msg) {
        case WM_INITDIALOG: {
            SetWindowLongPtrW(dlg, DWLP_USER, lp);
            const auto* state = reinterpret_cast<const TextPromptState*>(lp);
            SetWindowTextW(dlg, state->title.c_str());
            SetDlgItemTextW(dlg, kPromptID, state->prompt.c_str());
            SetDlgItemTextW(dlg, kEditID, state->text.c_str());
            SetDlgItemTextW(dlg, IDOK, L"好");
            SetDlgItemTextW(dlg, IDCANCEL, L"取消");
            SendDlgItemMessageW(dlg, kEditID, EM_LIMITTEXT, static_cast<WPARAM>(state->maxChars), 0);
            SendDlgItemMessageW(dlg, kEditID, EM_SETSEL, 0, -1);
            SetForegroundWindow(dlg);
            SetFocus(GetDlgItem(dlg, kEditID));
            return FALSE;  // 焦点自己设好了
        }
        case WM_COMMAND:
            if (LOWORD(wp) == IDOK || LOWORD(wp) == IDCANCEL) {
                auto* state = reinterpret_cast<TextPromptState*>(GetWindowLongPtrW(dlg, DWLP_USER));
                if (LOWORD(wp) == IDOK && state) {
                    const int length = GetWindowTextLengthW(GetDlgItem(dlg, kEditID));
                    std::wstring text(static_cast<size_t>(length) + 1, L'\0');
                    GetDlgItemTextW(dlg, kEditID, &text[0], length + 1);
                    text.resize(static_cast<size_t>(length));
                    state->text = text;
                    state->accepted = true;
                }
                EndDialog(dlg, LOWORD(wp));
                return TRUE;
            }
            break;
        default:
            break;
    }
    return FALSE;
}

/// 弹一个模态的一行输入框；点「好」返回输入的字（UTF-8），取消返回空
std::optional<std::string> promptForText(HWND owner, const std::string& title, const std::string& prompt,
                                         const std::string& initial, int maxChars) {
    std::vector<WORD> buffer;
    auto addDword = [&](DWORD value) {
        buffer.push_back(LOWORD(value));
        buffer.push_back(HIWORD(value));
    };
    auto addString = [&](const wchar_t* text) {
        while (*text) buffer.push_back(static_cast<WORD>(*text++));
        buffer.push_back(0);
    };
    // DLGTEMPLATE（对话框单位）
    addDword(DS_SETFONT | DS_MODALFRAME | DS_CENTER | WS_POPUP | WS_CAPTION | WS_SYSMENU);
    addDword(WS_EX_TOPMOST);
    buffer.push_back(4);  // 控件数
    buffer.push_back(0);
    buffer.push_back(0);
    buffer.push_back(230);
    buffer.push_back(74);
    buffer.push_back(0);  // 没有菜单
    buffer.push_back(0);  // 默认窗口类
    addString(L"CoolCat");
    buffer.push_back(9);
    addString(L"Microsoft YaHei UI");
    auto addItem = [&](DWORD style, short x, short y, short cx, short cy, WORD id, WORD atom) {
        if (buffer.size() % 2) buffer.push_back(0);  // DLGITEMTEMPLATE 按 DWORD 对齐
        addDword(style | WS_CHILD | WS_VISIBLE);
        addDword(0);
        buffer.push_back(static_cast<WORD>(x));
        buffer.push_back(static_cast<WORD>(y));
        buffer.push_back(static_cast<WORD>(cx));
        buffer.push_back(static_cast<WORD>(cy));
        buffer.push_back(id);
        buffer.push_back(0xFFFF);
        buffer.push_back(atom);
        buffer.push_back(0);  // 标题（WM_INITDIALOG 里设）
        buffer.push_back(0);  // 没有创建数据
    };
    addItem(SS_LEFT, 8, 8, 214, 18, 100, 0x0082);
    addItem(ES_AUTOHSCROLL | WS_BORDER | WS_TABSTOP, 8, 30, 214, 14, 101, 0x0081);
    addItem(BS_DEFPUSHBUTTON | WS_TABSTOP, 116, 52, 50, 14, IDOK, 0x0080);
    addItem(BS_PUSHBUTTON | WS_TABSTOP, 172, 52, 50, 14, IDCANCEL, 0x0080);
    TextPromptState state;
    state.title = utf8ToWide(title);
    state.prompt = utf8ToWide(prompt);
    state.text = utf8ToWide(initial);
    state.maxChars = maxChars;
    if (owner) SetForegroundWindow(owner);
    DialogBoxIndirectParamW(GetModuleHandleW(nullptr), reinterpret_cast<LPCDLGTEMPLATEW>(buffer.data()), owner,
                            textPromptProc, reinterpret_cast<LPARAM>(&state));
    if (!state.accepted) return std::nullopt;
    return wideToUtf8(state.text);
}

// MARK: 设置

/// 串门开关、门的模式、名字变了：开 / 关局域网发现，重新登记 TXT 记录
void applyVisitSettings(AppState& app) {
    if (!app.visits) return;
    const CatSettings& settings = CatSettings::shared();
    app.visits->setEnabled(settings.visits, CatProfileMine().displayName(), settings.visitDoorMode);
}

/// 换门的模式（菜单里）：马上生效，冒个气泡
void setVisitDoor(AppState& app, VisitDoorMode door) {
    if (door == CatSettings::shared().visitDoorMode) return;
    CatSettings::shared().setVisitDoorMode(door);
    applyVisitSettings(app);
    // 被拴着叫不回来：说清楚它松了绳才回家
    const bool leashed = staysHome(door) && app.visits->leashedLeft().has_value();
    app.physics->showNotice(leashed ? "🙈 不合群模式：小猫被拴着呢，松了绳就回家，之后不再出门" : notice(door));
}

/// 专注模式开关：打开时在外面串门的叫回来（被拴着就等松了绳），冒个气泡
void setFocusMode(AppState& app, bool on) {
    if (on == CatSettings::shared().focusMode) return;
    CatSettings::shared().setFocusMode(on);
    std::string text;
    if (!on) {
        text = "🎯 专注模式关了";
    } else if (app.visits->recall()) {
        text = "🎯 专注模式：小猫守在键盘前陪你";
    } else {
        text = "🎯 专注模式：小猫被拴着呢，松了绳就回来守着键盘";
    }
    app.physics->showNotice(text);
}

/// 改名字（macOS 在「设置 → 外观」里）：同事那边看到的就是它
void renameCat(AppState& app) {
    const CatSettings& settings = CatSettings::shared();
    const std::optional<std::string> name =
        promptForText(app.menuOwnerHwnd, "给小猫取个名字",
                      "顶在头上的名字（最多 " + std::to_string(CatProfile::maxNameLength) +
                          " 个字，空着就用品种名「" + CatProfileMine().breed + "」）",
                      settings.catName, CatProfile::maxNameLength * 2);
    if (!name) return;
    CatSettings::shared().setCatName(CatProfile::cleanName(*name));
    applyVisitSettings(app);
}

/// 加一句常用带话（macOS 设置里的「常用带话」）
void addVisitNote(AppState& app) {
    const std::optional<std::string> draft =
        promptForText(app.menuOwnerHwnd, "添加常用带话", "手动串门或回话时可一键选用或随机抽一句（最多 " +
                                                         std::to_string(VisitLetter::maxLength) + " 个字）",
                      "", VisitLetter::maxLength * 2);
    if (!draft) return;
    const std::optional<std::string> cleaned = VisitLetter::cleanNonEmpty(*draft);
    if (!cleaned) return;
    std::vector<std::string> notes = CatSettings::shared().visitNotes;
    if (std::find(notes.begin(), notes.end(), *cleaned) != notes.end()) return;
    notes.push_back(*cleaned);
    CatSettings::shared().setVisitNotes(notes);
}

void removeVisitNote(const std::string& phrase) {
    std::vector<std::string> notes = CatSettings::shared().visitNotes;
    notes.erase(std::remove(notes.begin(), notes.end(), phrase), notes.end());
    CatSettings::shared().setVisitNotes(notes);
}

// MARK: 带话、回话、小本本

VisitComposeController& visitCompose(AppState& app) {
    if (!app.visitCompose) app.visitCompose = std::make_unique<VisitComposeController>();
    return *app.visitCompose;
}

/// 写带话：一句话（最多 40 个字），可选信封气泡 / 全屏大信纸 / 加急连弹三种样式；对方够新还能附一张图
void presentVisitCompose(AppState& app, const VisitCompanion::Peer& peer) {
    visitCompose(app).present(
        VisitComposeMode::note(peer.id, peer.name, VisitNoteStyle::envelope, peer.acceptsLetterImages()),
        [&app, peer](const std::string& text, VisitNoteStyle style, const std::optional<CanvasImage>& image) {
            if (!app.visits->visit(peer, text, style, image)) {
                app.physics->showNotice(staysHome(CatSettings::shared().visitDoorMode) ? "🙈 不合群中，小猫不出门"
                                                                                      : "🏠 小猫正在外面串门，回来再去吧");
            }
        });
}

void presentVisitReply(AppState& app, const VisitCompanion::ActiveVisitorInfo& info) {
    const std::string visitorID = info.id;
    const std::string name = info.name;
    visitCompose(app).present(
        VisitComposeMode::reply(info.id, info.name, info.note),
        [&app, visitorID, name](const std::string& text, VisitNoteStyle, const std::optional<CanvasImage>&) {
            if (!app.visits->reply(visitorID, text)) app.physics->showNotice("「" + name + "」已经先回家啦");
        },
        [&app, visitorID] {
            if (app.visits && app.visits->replyingToVisitorID == visitorID) app.visits->replyingToVisitorID.reset();
        });
    app.visits->replyingToVisitorID = info.id;
}

/// 「📒 小猫的小本本…」：记仇记恩、身上的伤、来过的客人、打架战绩、串门日记
void openNotebook(AppState& app) {
    if (!app.notebookWindow) app.notebookWindow = std::make_unique<NotebookWindow>();
    app.notebookWindow->pageProvider = [&app] {
        return app.visits->notebookPage(CatProfileMine().displayName(), coolcat::now());
    };
    app.notebookWindow->present();
}

// MARK: 每帧 / 每 0.5 秒

/// 主循环每一圈调（菜单、对话框的模态循环里经 WM_TIMER 也调）：收网络消息、每 0.5 秒查一次超时、跑调试参数排着的事。
/// 小猫藏起来时照样调（Swift 的 VisitCompanion 自己有个 0.5 秒的 Timer，藏起来时超时照样算）
void visitsHeartbeat(AppState& app) {
    if (!app.visits || app.inVisitHeartbeat) return;
    app.inVisitHeartbeat = true;
    app.visits->network.pump();
    const double now = nowSeconds();
    if (now >= app.nextVisitTick) {
        app.nextVisitTick = now + 0.5;
        app.visits->tick(now);
    }
    if (!app.visitDebugTasks.empty()) {
        std::vector<AppState::VisitDebugTask> due;
        std::vector<AppState::VisitDebugTask> later;
        for (auto& task : app.visitDebugTasks) (now >= task.at ? due : later).push_back(std::move(task));
        app.visitDebugTasks = std::move(later);
        for (auto& task : due) {
            if (!task.run() && task.every > 0) {
                task.at = now + task.every;
                app.visitDebugTasks.push_back(std::move(task));
            }
        }
    }
    app.inVisitHeartbeat = false;
}

/// 托盘提示（macOS 的 refreshFocusStatus：菜单栏图标旁边的文字）：自家猫在同事家被拴着时显示还要拴多久（🪢），
/// 番茄钟开着时显示倒计时（休息时带个 ☕）。每秒刷一次
void refreshTrayTip(AppState& app) {
    if (!app.visits || !app.nid.hWnd) return;
    std::wstring tip = L"CoolCat 黑猫键盘桌宠 (右键/左键打开菜单)";
    const std::optional<double> leash = app.visits->leashedLeft();
    const bool focusRunning = app.focus && app.focus->timer().isRunning();
    if (leash || focusRunning) {
        std::string text = "CoolCat";
        if (leash) text += " 🪢 " + VisitorLeash::countdown(*leash);
        const bool resting = focusRunning && app.focus->timer().phase() == FocusTimer::Phase::resting;
        if (focusRunning) text += std::string(resting ? " ☕ " : " 🍅 ") + FocusTimer::clock(app.focus->remaining());
        if (leash) {
            text += "（小猫在同事家被拴住了，到点就跑回来）";
        } else {
            text += resting ? "（休息中，到点小猫会叫你）" : "（专注中，小猫在你的窗口上陪你）";
        }
        tip = utf8ToWide(text);
    }
    if (tip == app.trayTip) return;
    app.trayTip = tip;
    NOTIFYICONDATAW data = app.nid;
    data.uFlags = NIF_TIP;
    wcsncpy_s(data.szTip, tip.c_str(), _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &data);
}

void scheduleVisitDebug(AppState& app, double delay, std::function<bool()> run, double every = 0) {
    AppState::VisitDebugTask task;
    task.at = nowSeconds() + delay;
    task.every = every;
    task.run = std::move(run);
    app.visitDebugTasks.push_back(std::move(task));
}

/// 串门的调试参数（和 macOS 一样）：演示客人、送信、逗猫、打架、指定去谁家
void setupVisitDebugFlags(AppState& app) {
    const std::vector<std::wstring> args = commandLineArgs();
    auto has = [&](const wchar_t* flag) { return std::find(args.begin(), args.end(), flag) != args.end(); };
    auto after = [&](const wchar_t* flag) -> std::optional<std::wstring> {
        auto it = std::find(args.begin(), args.end(), flag);
        if (it == args.end() || std::next(it) == args.end()) return std::nullopt;
        return *std::next(it);
    };
    VisitCompanion* visits = app.visits.get();
    // `--visit-demo`：启动 2 秒后假装来了一只同事的猫（不走网络）
    if (has(L"--visit-demo")) scheduleVisitDebug(app, 2, [visits] { visits->demoVisitor(); return true; });
    // `--prank-demo feed,bully,leash,hit`：没有客人就来一只演示客人猫，每隔 6 秒对第一只客人猫做一件事
    if (const auto list = after(L"--prank-demo")) {
        scheduleVisitDebug(app, 4, [visits] {
            if (!visits->hasVisitors()) visits->demoVisitor();
            return true;
        });
        std::vector<VisitEvent> actions;
        std::string raw = wideToUtf8(*list) + ",";
        for (size_t start = 0, comma; (comma = raw.find(',', start)) != std::string::npos; start = comma + 1) {
            if (auto event = VisitEventFromRaw(raw.substr(start, comma - start))) actions.push_back(*event);
        }
        for (size_t step = 0; step < actions.size(); ++step) {
            const VisitEvent action = actions[step];
            scheduleVisitDebug(app, 8 + static_cast<double>(step) * 6, [visits, action] {
                visits->demoAction(action);
                return true;
            });
        }
    }
    // `--fight-demo [win|lose]`：来一只演示客人猫，4 秒后自家猫冲过去打一架（可以定好谁赢）
    if (has(L"--fight-demo")) {
        const std::optional<std::wstring> next = after(L"--fight-demo");
        visits->forcedFightOutcome = next && *next == L"win"    ? std::optional<bool>(true)
                                     : next && *next == L"lose" ? std::optional<bool>(false)
                                                                : std::nullopt;
        scheduleVisitDebug(app, 2, [visits] { visits->demoVisitor(); return true; });
        scheduleVisitDebug(app, 6, [visits] { visits->demoFight(); return true; });
    }
    // `--injured`：自家猫带一身伤（看伤和一瘸一拐）
    if (has(L"--injured")) {
        MyInjuries::shared().state.add(
            {FightInjury::headBandage, FightInjury::blackEye, FightInjury::limp, FightInjury::bodyWound}, coolcat::now());
    }
    // `--open-notebook`：启动 2 秒后摊开小猫的小本本
    if (has(L"--open-notebook")) scheduleVisitDebug(app, 2, [&app] { openNotebook(app); return true; });
    // `--letter-demo` / `--fullscreen-note-demo` / `--urgent-demo`：演示三种带话（不走网络）
    if (has(L"--letter-demo")) scheduleVisitDebug(app, 2, [visits] { visits->demoLetter(); return true; });
    if (has(L"--fullscreen-note-demo")) {
        scheduleVisitDebug(app, 2, [visits] { visits->demoNote(VisitNoteStyle::fullScreen); return true; });
    }
    if (has(L"--urgent-demo")) scheduleVisitDebug(app, 2, [visits] { visits->demoNote(VisitNoteStyle::urgent); return true; });
    // `--send-letter <内容>`：一找到收得了带话的同事就带话去串门
    if (const auto text = after(L"--send-letter")) {
        const std::string letter = wideToUtf8(*text);
        scheduleVisitDebug(app, 1, [visits, letter] {
            for (const auto& peer : visits->peers()) {
                if (!peer.acceptsLetters()) continue;
                visits->visit(peer, letter);
                return true;
            }
            return false;
        }, 1);
    }
    // `--visit-peer [名字]`：一找到同事就去串门（后面跟着名字就只去那一家）
    if (has(L"--visit-peer")) {
        const std::optional<std::wstring> next = after(L"--visit-peer");
        const std::optional<std::string> only =
            next && next->rfind(L"--", 0) != 0 ? std::optional<std::string>(wideToUtf8(*next)) : std::nullopt;
        scheduleVisitDebug(app, 1, [visits, only] {
            for (const auto& peer : visits->peers()) {
                if (only && peer.name != *only) continue;
                visits->visit(peer);
                return true;
            }
            return false;
        }, 1);
    }
}

/// 接好串门的回调（macOS 的 setupVisits）：气泡走桌面猫的提示、回话弹输入框、开会 / 藏起来时不接待客人
void setupVisits(AppState& app) {
    VisitCompanion& visits = *app.visits;
    app.logVisitNotices = commandLineHasFlag(L"--log-notices");
    visitMenuOwner() = app.menuOwnerHwnd;
    visits.onNotice = [&app](const std::string& text) {
        logVisitLine(app, "notice", text);
        app.physics->showVisitNotice(text);
    };
    visits.onTripNote = [&app](const std::string& text) {
        logVisitLine(app, "trip-note", text);
        app.physics->clearVisitNotice();
    };
    visits.onRequestReply = [&app](const VisitCompanion::ActiveVisitorInfo& info) { presentVisitReply(app, info); };
    // 开会时（可能在共享屏幕）、小猫藏起来时不接待客人
    visits.busyReason = [&app]() -> std::optional<VisitBusyReason> {
        // 小猫藏起来了：每帧的循环停了，客人猫画不出来
        if (!app.isVisible) return VisitBusyReason::hidden;
        return app.physics->isInMeeting() ? std::optional<VisitBusyReason>(VisitBusyReason::meeting) : std::nullopt;
    };
    app.roamShell.connectVisits(visits);
    applyVisitSettings(app);
    setupVisitDebugFlags(app);
}

// MARK: - 陪你干活（第四期）、音乐（第五期）：macOS 版 AppDelegate 的对应部分
//
// 全部在 UI 线程上：hook 中继、`ctl` 命令经 WM_COPYDATA 进来（RelayReceiver 的窗口过程）；踢文件的后台线程做完了经
// MainThreadQueue 交回来（workHeartbeat 里 drain）；音乐的探测线程的结果每帧 MusicWin::frame 取。

/// 过一会儿在 UI 线程上做（Swift 的 DispatchQueue.main.asyncAfter）：借串门的调试任务队列，visitsHeartbeat 里到点就跑
void runAfter(AppState& app, double delay, std::function<void()> work) {
    scheduleVisitDebug(app, delay, [work = std::move(work)] {
        work();
        return true;
    });
}

/// 按着 Ctrl / Alt / Win：这时的回车、数字键不算回应 agent（macOS 的 commandModifierHeld 看 ⌘ / ⌃ / ⌥）
bool commandModifierHeld() {
    static const PhysicalKey modifiers[] = {PhysicalKey::leftCommand, PhysicalKey::rightCommand,
                                            PhysicalKey::leftControl, PhysicalKey::rightControl,
                                            PhysicalKey::leftOption,  PhysicalKey::rightOption};
    const std::unordered_set<PhysicalKey>& active = InputEngine::shared().activeKeys();
    return std::any_of(std::begin(modifiers), std::end(modifiers),
                       [&](PhysicalKey key) { return active.count(key) > 0; });
}

/// 开会的状态交给小猫（MeetingMonitor.onChange）
void applyMeetingState(AppState& app, const MeetingState& state) {
    app.physics->setMeeting(state.micActive, state.micApp, state.cameraActive);
}

/// 出了 NaN 换了一个新的 CatPhysics：握着旧引用的门面重新接上，开会 / 听歌这些「状态」重新灌一次
void rebindPhysics(AppState& app) {
    MusicWin::shared().bind(*app.physics);
    MusicWin::shared().audioSettingsChanged(false);
    applyMeetingState(app, MeetingMonitor::shared().state());
    // `--beat-log <文件>`：每 5 秒记一行锁拍统计
    const std::vector<std::wstring> args = commandLineArgs();
    auto it = std::find(args.begin(), args.end(), L"--beat-log");
    if (it != args.end() && std::next(it) != args.end()) app.physics->beatLogPath = wideToUtf8(*std::next(it));
}

// MARK: 状态文件（CatStatePublisher）

CatStateSnapshot::Appearance currentAppearanceSnapshot() {
    const CatSettings& settings = CatSettings::shared();
    PetLibrary& library = PetLibrary::shared();
    const std::optional<PetSpec> pet = library.active();
    return CatStateSnapshot::buildAppearance(settings.catName, settings.coatTheme, settings.eyeTheme,
                                             settings.keyboardTheme, settings.accessory, settings.scale, pet,
                                             pet ? library.isBuiltIn(pet->id) : false);
}

CatStateSnapshot buildStateSnapshot(AppState& app) {
    const CatPhysics& p = *app.physics;
    const RoamDirector& roam = app.roamShell.roam;
    CatStateSnapshot::Activity activity;
    activity.visible = app.isVisible;
    if (!app.isVisible) {
        activity.mode = "hidden";
    } else if (roam.isAwayVisiting()) {
        activity.mode = "visiting_away";
    } else if (!roam.isHome) {
        activity.mode = "roaming";
    } else {
        activity.mode = "seated";
    }
    if (app.isVisible && !roam.isHome) activity.roamPose = apiName(roam.pose());
    activity.holdingSign = roam.isHoldingSign();
    activity.dancing = p.danceAmount > 0.2f;
    if (p.currentDanceMove) activity.danceMove = apiName(*p.currentDanceMove);
    if (p.currentIdleAction) activity.idleAction = apiName(*p.currentIdleAction);
    activity.listening = p.isListening;
    activity.inMeeting = p.micActive || p.cameraActive;
    activity.micActive = p.micActive;
    activity.cameraActive = p.cameraActive;
    activity.sleepy = p.sleepiness > 0.5f;
    activity.focus.phase = apiName(app.focus->timer().phase());
    activity.focus.remainingSeconds = static_cast<int>(std::ceil(app.focus->remaining()));
    activity.focus.completedToday = app.focus->timer().completedToday();
    activity.codingAgents = AgentControlLive::codingAgentActivities(p.claudeLines);
    activity.visitorsCount = app.visits->visitorCount();

    const BondLog bond = p.bondForDisplay();
    CatStateSnapshot::BondState bondState;
    bondState.level = bond.level().level;
    bondState.title = bond.level().title;
    bondState.points = bond.points();
    if (const std::optional<BondLevel> next = bond.nextLevel()) bondState.nextLevelPoints = next->threshold;
    bondState.petsTotal = p.totalPetSessions;
    bondState.fedToday = p.feedLog.count;
    bondState.feedDailyLimit = FeedLog::dailyLimit;

    CatStateSnapshot snapshot;
    snapshot.running = true;
    snapshot.pid = static_cast<int32_t>(GetCurrentProcessId());
    snapshot.appearance = currentAppearanceSnapshot();
    snapshot.activity = activity;
    snapshot.bond = bondState;
    return snapshot;
}

/// 每 0.25 秒看一眼（离散状态一变就写，倒计时最多 2 秒写一次）；force：藏起来 / 显示、收到 ctl 命令时马上写
void publishStateSnapshot(AppState& app, double now, bool force = false) {
    if (!app.focus || !app.visits) return;
    if (!(force || now - app.lastStateCheck >= 0.25)) return;
    app.lastStateCheck = now;
    app.statePublisher.publish(buildStateSnapshot(app), now, force);
}

/// `CoolCat.exe ctl …` 发来的命令（macOS 的 handleAgentControlCommand）
void handleAgentControlCommand(AppState& app, const std::string& json) {
    const std::optional<AgentControlMessage> message = AgentControlWin::decodeCommand(json);
    if (!message) return;
    AgentControlLive::Hooks hooks;
    // app.settings 是 CatSettings 的镜像、saveToRegistry 会整体写回：先重读一遍，免得把 apply 刚改的项改回去
    hooks.selectCoat = [&app](CatCoatTheme coat) {
        // 选回经典猫：清掉新猫的选择，换毛色时配上招牌瞳色（和菜单里选毛色一样）
        PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
        app.settings.loadFromRegistry();
        app.settings.coatTheme = coat;
        app.settings.eyeTheme = signatureEye(coat);
        app.settings.saveToRegistry();
    };
    hooks.applyScale = [&app](float scale) {
        app.settings.loadFromRegistry();
        app.settings.scale = scale;
        applyWindowScaleAndPosition(app, true);
    };
    // 设置窗口（第六期）之前没有毛色缩略图缓存
    hooks.invalidateThumbnails = [](const std::optional<std::string>&) {};
    hooks.visitSettingsChanged = [&app] { applyVisitSettings(app); };
    // 下一帧就照新设置画：重新读一遍外观设置
    hooks.redraw = [&app] { app.settings.loadFromRegistry(); };
    hooks.publishState = [&app] { publishStateSnapshot(app, nowSeconds(), true); };
    AgentControlLive::apply(*message, hooks);
}

// MARK: 编程助手（Claude Code / Codex / Antigravity）

/// 这台机器装了某个助手（有配置目录）但还没连接时，启动后各提示一次去哪里开（macOS 的 suggestAgentIntegrationIfNeeded）
void suggestAgentIntegrationIfNeeded(AppState& app) {
    double delay = 3;
    for (const CodingAgent agent : CodingAgentAllCases()) {
        const AgentHookInstaller installer = AgentHookInstaller::installer(agent);
        // 键名和 macOS 一样
        std::string key;
        switch (agent) {
            case CodingAgent::claude: key = "CoolCat.SuggestedClaudeIntegration"; break;
            case CodingAgent::codex: key = "CoolCat.SuggestedCodexIntegration"; break;
            case CodingAgent::agy: key = "CoolCat.SuggestedAgyIntegration"; break;
        }
        if (Defaults::standard().boolean(key).value_or(false) || !installer.isAgentPresent() ||
            installer.state() != HookInstallState::notInstalled) {
            continue;
        }
        Defaults::standard().setBool(key, true);
        const std::string name = displayName(agent);
        // macOS 指向「设置…」；Windows 还没有设置窗口，连接在菜单「🤖 编程助手」里
        runAfter(app, delay, [&app, name] {
            app.physics->showNotice("🤖 发现 " + name + "：右键我 →「🤖 编程助手」→ 连接 " + name);
        });
        delay += 6;
    }
}

void showInfoMessage(AppState& app, const std::string& title, const std::string& message) {
    MessageBoxW(app.menuOwnerHwnd, utf8ToWide(message).c_str(), utf8ToWide(title).c_str(),
                MB_OK | MB_ICONINFORMATION | MB_TOPMOST | MB_SETFOREGROUND);
}

/// 连接（macOS 的 installHooks）：先说清楚会改哪个文件、加几个 hook，点「是」才写
void installAgentHooks(AppState& app, CodingAgent agent) {
    const AgentHookInstaller installer = AgentHookInstaller::installer(agent);
    const std::string name = displayName(agent);
    std::string events;
    for (size_t i = 0; i < installer.events.size(); ++i) events += (i ? "、" : "") + installer.events[i];
    const size_t slash = installer.displayPath.find_last_of("\\/");
    const std::string fileName = slash == std::string::npos ? installer.displayPath : installer.displayPath.substr(slash + 1);
    std::string info = "CoolCat 会在 " + installer.displayPath + " 里加入 " + std::to_string(installer.events.size()) +
                       " 个 hook（" + events + "）。\n\n• 只把事件名、工具名、项目文件夹名发给小猫，不读取你的提示词和代码\n" +
                       "• 原文件会备份为 " + fileName + ".coolcat-backup";
    switch (agent) {
        case CodingAgent::claude: info += "\n• 已打开的 Claude Code 会话需要重启（或执行 /hooks）后生效"; break;
        case CodingAgent::codex:
            info += "\n• Codex 要求先信任新 hook：在 Codex 桌面 App「设置 → Hooks → needs review」（CLI 输入 /hooks）里"
                    "信任标题为「CoolCat 桌面小猫」的条目后才会生效";
            break;
        case CodingAgent::agy: info += "\n• 新开或下一轮 Antigravity 对话生效，无需手动信任"; break;
    }
    info += "\n\n连接吗？";
    if (MessageBoxW(app.menuOwnerHwnd, utf8ToWide(info).c_str(), utf8ToWide("连接 " + name).c_str(),
                    MB_YESNO | MB_ICONQUESTION | MB_TOPMOST | MB_SETFOREGROUND) != IDYES) {
        return;
    }
    if (const AgentHookInstaller::Failure failure = installer.install()) {
        showInfoMessage(app, "连接失败", failure->errorDescription());
        return;
    }
    CatSettings::shared().setIntegration(agent, true);
    switch (agent) {
        case CodingAgent::claude:
            showInfoMessage(app, "已连接 Claude Code 🎉",
                            "新开的 Claude Code 会话里，小猫会跟着思考、等你批准、完成任务做出反应。");
            break;
        case CodingAgent::codex:
            showInfoMessage(app, "已写入 Codex hook，还差一步 🔑",
                            "打开 Codex「设置 → Hooks」，点「needs review」，把标题为「CoolCat 桌面小猫」的 8 条 hook "
                            "标记为信任（CLI 里输入 /hooks）。\n信任之后，小猫会跟着 Codex 干活、等你批准、完成任务做出反应；"
                            "菜单里看到「已收到事件」就说明通了。");
            break;
        case CodingAgent::agy:
            showInfoMessage(app, "已连接 Antigravity 🎉",
                            "下一轮 Antigravity 对话里，小猫会跟着思考、等你回复、完成任务做出反应。");
            break;
    }
}

void uninstallAgentHooks(AppState& app, CodingAgent agent) {
    const AgentHookInstaller installer = AgentHookInstaller::installer(agent);
    if (const AgentHookInstaller::Failure failure = installer.uninstall()) {
        showInfoMessage(app, "断开失败", failure->errorDescription());
        return;
    }
    showInfoMessage(app, std::string("已断开 ") + displayName(agent),
                    "CoolCat 的 hook 已从 " + installer.displayPath + " 移除，其他配置未改动。");
}

/// 不依赖 hook，直接给 tracker 喂一串假事件，预览动画（macOS 的 runAgentDemo）
void runAgentDemo(AppState& app, CodingAgent agent) {
    struct Step {
        double delay;
        const char* event;
        const char* tool;
        const char* type;
    };
    std::string project;
    std::vector<Step> steps;
    switch (agent) {
        case CodingAgent::claude:
            project = "Claude 演示";
            steps = {{0.0, "UserPromptSubmit", nullptr, nullptr}, {2.0, "PreToolUse", "Read", nullptr},
                     {4.0, "PreToolUse", "Edit", nullptr},       {6.5, "Notification", nullptr, "permission_prompt"},
                     {10.0, "PostToolUse", "Bash", nullptr},     {11.5, "Stop", nullptr, nullptr},
                     {16.0, "SessionEnd", nullptr, nullptr}};
            break;
        case CodingAgent::codex:
            project = "Codex 演示";
            steps = {{0.0, "UserPromptSubmit", nullptr, nullptr},  {2.0, "PreToolUse", "Read", nullptr},
                     {4.0, "PreToolUse", "apply_patch", nullptr},  {6.5, "PermissionRequest", "Bash", "permission_prompt"},
                     {10.0, "PostToolUse", "Bash", nullptr},       {11.5, "Stop", nullptr, nullptr},
                     {16.0, "SessionEnd", nullptr, nullptr}};
            break;
        case CodingAgent::agy:
            project = "Antigravity 演示";
            steps = {{0.0, "PreInvocation", nullptr, nullptr},      {2.0, "PreToolUse", "read_file", nullptr},
                     {4.0, "PreToolUse", "edit_file", nullptr},     {6.5, "PreToolUse", "ask_question", nullptr},
                     {10.0, "PostToolUse", "ask_question", nullptr}, {11.5, "Stop", nullptr, nullptr},
                     {16.0, "SessionEnd", nullptr, nullptr}};
            break;
    }
    for (const Step& step : steps) {
        const std::string event = step.event;
        const std::optional<std::string> tool = step.tool ? std::optional<std::string>(step.tool) : std::nullopt;
        const std::optional<std::string> type = step.type ? std::optional<std::string>(step.type) : std::nullopt;
        runAfter(app, step.delay, [event, tool, type, project, agent] {
            ClaudeActivityTracker::shared().apply(event, "coolcat-demo", tool, type, mediaTime(), project, std::nullopt,
                                                  agent);
        });
    }
}

/// 「…前」：最近一次收到事件距今多久（设置里的 RelativeDateTimeFormatter）
std::string relativeAgo(Date date) {
    const double seconds = std::max(0.0, coolcat::now() - date);
    if (seconds < 60) return "刚刚";
    if (seconds < 3600) return std::to_string(static_cast<int>(seconds / 60)) + " 分钟前";
    if (seconds < 86400) return std::to_string(static_cast<int>(seconds / 3600)) + " 小时前";
    return std::to_string(static_cast<int>(seconds / 86400)) + " 天前";
}

/// 菜单「🤖 编程助手」：macOS 设置里 Claude Code / Codex / Antigravity 三页的连接、状态气泡开关、演示，外加举牌提醒
void appendAgentMenu(AppState& app, HMENU menu, VisitMenuBuilder& builder) {
    HMENU sub = builder.submenu(menu, "🤖 编程助手");
    for (const CodingAgent agent : CodingAgentAllCases()) {
        const AgentHookInstaller installer = AgentHookInstaller::installer(agent);
        const HookInstallState state = installer.state();
        const std::string name = displayName(agent);
        const std::optional<Date> lastEvent = ClaudeActivityTracker::lastEventDate(agent);
        std::string status;
        switch (state) {
            case HookInstallState::notInstalled:
                status = "未连接 " + name + (installer.isAgentPresent() ? "" : "（这台电脑上没找到它）");
                break;
            case HookInstallState::outdated: status = "⚠️ " + name + "：需要重新连接（hook 指向旧位置或缺事件）"; break;
            case HookInstallState::installed:
                if (lastEvent) {
                    status = "✅ 已连接 " + name + " · 已收到事件（最近一次 " + relativeAgo(*lastEvent) + "）";
                } else if (agent == CodingAgent::codex) {
                    status = "已连接 Codex · 还没收到事件：先在 Codex 里信任 hook";
                } else {
                    status = "已连接 " + name + " · 还没收到事件";
                }
                break;
        }
        HMENU agentMenu = builder.submenu(sub, status);
        builder.add(agentMenu, state == HookInstallState::notInstalled ? "连接 " + name + "…" : "重新连接…", true,
                    [&app, agent] { installAgentHooks(app, agent); });
        if (state != HookInstallState::notInstalled) {
            builder.add(agentMenu, "断开", true, [&app, agent] { uninstallAgentHooks(app, agent); });
        }
        builder.separator(agentMenu);
        builder.add(agentMenu, "显示状态气泡和动作（思考中、等你批准、完成撒花）", true, [agent] {
            CatSettings::shared().setIntegration(agent, !CatSettings::shared().isIntegrationEnabled(agent));
        }, CatSettings::shared().isIntegrationEnabled(agent));
        // 会话明细（设置里的「会话」卡片）
        const std::vector<ClaudeSessionLine> lines =
            ClaudeActivityTracker::shared().lines(mediaTime(), std::unordered_set<CodingAgent>{agent});
        builder.separator(agentMenu);
        if (lines.empty()) {
            builder.add(agentMenu, state == HookInstallState::installed ? "所有会话都空闲" : "还没有会话", false);
        } else {
            for (const ClaudeSessionLine& line : lines) {
                std::string text = "　" + line.project + "：" + line.detail;
                if (line.elapsed) text += " · " + ClaudeActivityTracker::formatElapsed(*line.elapsed);
                builder.add(agentMenu, text, false);
            }
        }
        builder.separator(agentMenu);
        builder.add(agentMenu, "▶ 演示（思考 → 等批准 → 搞定）", true, [&app, agent] { runAgentDemo(app, agent); });
    }
    builder.separator(sub);
    builder.add(sub, "🙋 举牌提醒：等你批准、你又在看别的窗口时，跑到那扇窗口顶上举牌", true, [] {
        CatSettings::shared().setAgentSign(!CatSettings::shared().agentSign);
    }, CatSettings::shared().agentSign);
    builder.add(sub, "▶ 举牌预览（假装 agent 等你批准 20 秒）", true,
                [&app] { app.roamShell.signDemoUntil = nowSeconds() + 20; });
}

// MARK: 番茄钟

/// 菜单里的番茄钟（macOS 的 focusMenuItem）：没开时选时长，专注 / 休息时显示还剩多久和能做的事
void appendFocusMenu(AppState& app, HMENU menu, VisitMenuBuilder& builder) {
    FocusCompanion& focus = *app.focus;
    const FocusTimer& timer = focus.timer();
    const int left = static_cast<int>(std::ceil(focus.remaining() / 60));
    std::string title;
    switch (timer.phase()) {
        case FocusTimer::Phase::idle: title = "🍅 番茄钟"; break;
        case FocusTimer::Phase::focusing: title = "🍅 专注中 · 还剩 " + std::to_string(left) + " 分钟"; break;
        case FocusTimer::Phase::resting: title = "☕ 休息中 · 还剩 " + std::to_string(left) + " 分钟"; break;
    }
    HMENU sub = builder.submenu(menu, title);
    switch (timer.phase()) {
        case FocusTimer::Phase::idle:
            for (const int minutes : FocusTimer::choices()) {
                builder.add(sub, "专注 " + std::to_string(minutes) + " 分钟", true,
                            [&app, minutes] { app.focus->startFocus(minutes); });
            }
            break;
        case FocusTimer::Phase::focusing:
            builder.add(sub, "提前结束这个番茄", true, [&app] { app.focus->stop(); });
            break;
        case FocusTimer::Phase::resting:
            builder.add(sub,
                        "跳过休息，再专注 " + std::to_string(std::max(1, static_cast<int>(timer.focusDuration() / 60))) +
                            " 分钟",
                        true, [&app] { app.focus->skipRest(); });
            builder.add(sub, "结束番茄钟", true, [&app] { app.focus->stop(); });
            break;
    }
    builder.separator(sub);
    builder.add(sub,
                timer.completedToday() > 0 ? "今天完成了 " + std::to_string(timer.completedToday()) + " 个番茄"
                                           : "专注时小猫趴在你的窗口上陪你，到点举牌叫你休息",
                false);
}

void setupFocus(AppState& app) {
    FocusCompanion& focus = *app.focus;
    focus.onEvent = [&app](const FocusTimer::Event& event) {
        switch (event.kind) {
            case FocusTimer::Event::Kind::focusDone:
                // 调试时几十秒一个番茄：不算亲密度
                if (!app.focus->isDebug()) app.physics->completedFocus();
                break;
            case FocusTimer::Event::Kind::restDone: app.physics->showNotice("☕ 休息好啦，再来一个番茄？"); break;
        }
    };
    // 托盘提示里的倒计时（macOS 是菜单栏图标旁边的数字）
    focus.onTick = [&app] { refreshTrayTip(app); };
    focus.startTicking();
}

// MARK: 踢飞文件

void setupFileKick(AppState& app, const std::vector<std::string>& pendingKickFiles) {
    FileKickCompanion& fileKick = *app.fileKick;
    fileKick.onNotice = [&app](const std::string& text) { app.physics->showNotice(text); };
    fileKick.canKick = [&app] { return app.isVisible; };
    FileKickWin::install(fileKick);
    // 「发送到」快捷方式装过：exe 挪了位置时顺手改成现在的路径（和 hook 的 repairIfOutdated 一个意思）
    if (FileKickWin::isSendToShortcutInstalled()) FileKickWin::installSendToShortcut();
    // 小猫没在跑时从「发送到」启动的：起来、溜达的世界建好以后再踢（macOS 的 `--kick-file` 也是等 2 秒）
    if (!pendingKickFiles.empty()) {
        runAfter(app, 2, [&app, pendingKickFiles] { FileKickWin::kickSentFiles(*app.fileKick, pendingKickFiles); });
    }
}

/// 菜单「踢资源管理器里选中的文件」：点托盘 / 小猫时前台被换走了，先把你刚才那扇资源管理器（或桌面）放回前台再取选中项
void kickExplorerSelectionFromMenu(AppState& app) {
    if (app.lastUserForeground && IsWindow(app.lastUserForeground)) SetForegroundWindow(app.lastUserForeground);
    FileKickWin::kickExplorerSelection(*app.fileKick);
}

/// 菜单「👟 小猫踢飞文件」（macOS 的「小猫踢飞文件（移到废纸篓）…」+ Finder 右键服务）
void appendFileKickMenu(AppState& app, HMENU menu, VisitMenuBuilder& builder) {
    HMENU sub = builder.submenu(menu, "👟 小猫踢飞文件（移到回收站）");
    builder.add(sub, "踢资源管理器里选中的文件", !app.fileKick->isBusy(),
                [&app] { kickExplorerSelectionFromMenu(app); });
    const bool installed = FileKickWin::isSendToShortcutInstalled();
    builder.add(sub, "右键「发送到」里放「CoolCat 小猫踢飞」", true, [installed] {
        if (installed) {
            FileKickWin::removeSendToShortcut();
        } else {
            FileKickWin::installSendToShortcut();
        }
    }, installed);
    builder.separator(sub);
    builder.add(sub, "小猫跑过去一脚踢飞，文件进回收站（能还原）；踢之前按 Esc 不踢了", false);
}

// MARK: 音乐

/// 菜单「🎧 听歌」：macOS 设置里「听歌时」「节拍来源」两张卡片
void appendMusicMenu(AppState& app, HMENU menu, VisitMenuBuilder& builder) {
    (void)app;
    MusicWin& music = MusicWin::shared();
    const CatSettings& settings = CatSettings::shared();
    HMENU sub = builder.submenu(menu, "🎧 听歌");
    const AudioActivity& activity = music.activity();
    std::string now;
    switch (activity.kind) {
        case AudioActivity::Kind::silent: now = "当前：安静"; break;
        case AudioActivity::Kind::music: now = "当前：正在听「" + activity.app + "」"; break;
        case AudioActivity::Kind::otherAudio: now = "当前：有别的声音（视频、游戏…）"; break;
    }
    if (!music.smtcAvailable()) now += "（拿不到系统媒体信息：没有歌名）";
    builder.add(sub, now, false);
    builder.separator(sub);
    builder.add(sub, "戴耳机、跟着节拍摇头 🎧", true,
                [] { MusicWin::shared().setMusicHeadphones(!CatSettings::shared().musicHeadphones); },
                settings.musicHeadphones);
    builder.add(sub, "看视频 / 玩游戏有声音时也戴", true,
                [] { MusicWin::shared().setHeadphonesForAnyAudio(!CatSettings::shared().headphonesForAnyAudio); },
                settings.headphonesForAnyAudio);
    builder.add(sub, "切歌时冒出歌名气泡", true,
                [] { CatSettings::shared().setShowTrackBubble(!CatSettings::shared().showTrackBubble); },
                settings.showTrackBubble);
    builder.add(sub, "猫身后的频谱墙", true,
                [] { MusicWin::shared().setMusicVisualizer(!CatSettings::shared().musicVisualizer); },
                settings.musicVisualizer);
    builder.add(sub, "没在打字时跟着节奏跳舞 💃", true,
                [] { MusicWin::shared().setMusicDance(!CatSettings::shared().musicDance); }, settings.musicDance);
    builder.separator(sub);
    builder.add(sub, "跟随真实音频节拍（关掉用模拟节拍）", true,
                [] { MusicWin::shared().setRealAudioAnalysis(!CatSettings::shared().realAudioAnalysis); },
                settings.realAudioAnalysis);
    std::string analyzer;
    switch (music.analyzerState().kind) {
        case AudioSpectrumAnalyzer::State::Kind::off: analyzer = "实时音频：没在听（放歌时才打开）"; break;
        case AudioSpectrumAnalyzer::State::Kind::starting: analyzer = "实时音频：正在打开…"; break;
        case AudioSpectrumAnalyzer::State::Kind::running: analyzer = "实时音频：正在分析"; break;
        case AudioSpectrumAnalyzer::State::Kind::silentNoPermission: analyzer = "实时音频：一直是静音，用模拟节拍"; break;
        case AudioSpectrumAnalyzer::State::Kind::unsupported: analyzer = "实时音频：这台电脑不支持"; break;
        case AudioSpectrumAnalyzer::State::Kind::failed:
            analyzer = "实时音频：出错了（" + music.analyzerState().message + "）";
            break;
    }
    builder.add(sub, analyzer, false);
}

// MARK: 每一圈

/// 主循环每一圈调（菜单、对话框的模态循环里经 WM_TIMER 也调），小猫藏起来时照样调：
/// 后台线程交回来的事、番茄钟每秒一次、开会每 1.5 秒一次（Swift 里它们各有各的 Timer，藏起来照样走）
void workHeartbeat(AppState& app) {
    if (!app.focus || !app.fileKick) return;
    MainThreadQueue::shared().drain();
    const double now = nowSeconds();
    if (now >= app.nextFocusTick) {
        app.nextFocusTick = now + 1.0;
        app.focus->tickIfRunning();
    }
    if (now >= app.nextMeetingPoll) {
        app.nextMeetingPoll = now + MeetingMonitor::pollInterval;
        MeetingMonitor::shared().poll();
    }
    // 藏起来时每帧的循环停了：听歌检测照样往前走（显示时由 tickAndRender 的 MusicWin::frame(physics) 推）
    if (!app.isVisible) MusicWin::shared().frame();
}

// MARK: 菜单「🏠 串门」

std::string clockText(Date date) {
    const LocalTime t = localTime(date);
    char text[16];
    std::snprintf(text, sizeof(text), "%02d:%02d", t.hour, t.minute);
    return text;
}

/// 菜单「🏠 串门」：开门 / 关门 / 不合群、去哪位同事家、给同事带话、叫小猫回来、逗在场的客人猫、小本本、最近带话、
/// 名字（macOS 的 visitMenuItem），外加 macOS 设置里串门那一节的选项（还没有设置窗口）
void appendVisitMenu(AppState& app, HMENU menu, VisitMenuBuilder& builder) {
    VisitCompanion& visits = *app.visits;
    const CatSettings& settings = CatSettings::shared();
    HMENU sub = builder.submenu(menu, "🏠 串门");
    if (!settings.visits) {
        builder.add(sub, "打开串门（和局域网里同事的猫互相串门）", true, [&app] {
            CatSettings::shared().setVisits(true);
            applyVisitSettings(app);
        });
    } else {
        for (const VisitDoorMode door : VisitDoorModeAllCases()) {
            builder.add(sub, menuTitle(door), true, [&app, door] { setVisitDoor(app, door); },
                        settings.visitDoorMode == door);
        }
        builder.separator(sub);
        if (const std::optional<double> left = visits.leashedLeft()) {
            builder.add(sub, "🪢 小猫在同事家被拴住了，还有 " + VisitorLeash::countdown(*left), false);
        } else if (const auto knock = visits.knocking()) {
            // 还在门口敲门：猫没进对方家，说清楚在等开门，可以不等了
            const std::string what = knock->hasLetter ? "叼着带话在" : "在";
            const std::string wait = knock->answering ? "，等主人开门…" : "…";
            builder.add(sub, "🔔 " + what + "「" + knock->hostName + "」家门口敲门" + wait, false);
            builder.add(sub, "不等了，叫小猫回来", true, [&app] { app.visits->recall(true); });
        } else if (visits.isOut()) {
            builder.add(sub, "叫小猫回来", true, [&app] { app.visits->recall(true); });
        } else if (staysHome(settings.visitDoorMode)) {
            builder.add(sub, "🙈 不合群中，小猫哪儿也不去", false);
        } else if (visits.peers().empty()) {
            // macOS 在设置里显示局域网出了什么问题；Windows 还没有设置窗口，写在这儿
            if (const std::optional<std::string>& problem = visits.network.problem()) {
                builder.add(sub, "⚠️ 局域网：" + *problem, false);
            } else {
                builder.add(sub, "局域网里还没找到同事的猫", false);
            }
        } else {
            for (const VisitCompanion::Peer& peer : visits.peers()) {
                if (!peer.canVisit()) {
                    builder.add(sub, std::string(icon(peer.door)) + " 「" + peer.name + "」" + peerStatus(peer.door),
                                false);
                    continue;
                }
                // 记仇 😾 / 吃过鱼 🐟×n：小猫自己挑去谁家时会照这个
                const std::string go = peer.canKnock() ? "🚪 去「" + peer.name + "」家敲门" : "去「" + peer.name + "」家串门";
                const VisitCompanion::Peer target = peer;
                builder.add(sub, go + visits.memory.badge(peer.id, coolcat::now()), true,
                            [&app, target] { app.visits->visit(target); });
                if (peer.acceptsLetters()) {
                    builder.add(sub, "　💌 给「" + peer.name + "」带话…", true,
                                [&app, target] { presentVisitCompose(app, target); });
                } else {
                    builder.add(sub, "　💌 「" + peer.name + "」的版本太旧，收不了带话", false);
                }
            }
        }
    }
    const std::vector<VisitCompanion::ActiveVisitorInfo> guests = visits.activeVisitors();
    if (!guests.empty()) {
        builder.separator(sub);
        // 在场的每只客人猫一个子菜单：揍、揪、喂、拴、带回话，和点它弹出来的一样
        for (const VisitCompanion::ActiveVisitorInfo& guest : guests) {
            HMENU guestMenu = builder.submenu(sub, "🐱 逗逗「" + guest.name + "」");
            if (const auto items = visits.actionMenu(guest.id)) builder.append(guestMenu, *items);
        }
    }
    // 「📒 小猫的小本本…」（串门开着才有）
    if (settings.visits) {
        builder.separator(sub);
        builder.add(sub, "📒 小猫的小本本…", true, [&app] { openNotebook(app); });
    }
    const std::vector<VisitMailbox::Letter>& letters = visits.mailbox.letters();
    if (!letters.empty()) {
        builder.separator(sub);
        builder.add(sub, "💌 最近带话", false);
        for (const VisitMailbox::Letter& letter : letters) {
            const std::string title = "　" + clockText(letter.date) + "「" + letter.from + "」：" + letter.text;
            // 附了图的那条能点：放大看、另存（点了才解码）
            if (letter.imageData) {
                const std::vector<uint8_t> data = *letter.imageData;
                const std::string from = letter.from;
                builder.add(sub, title + "　🖼 看图", true, [data, from] {
                    if (const std::optional<CanvasImage> image = VisitLetterImage::image(data)) {
                        VisitImageViewer::shared().show(*image, data, from);
                    }
                });
            } else {
                builder.add(sub, title, false);
            }
        }
    }
    builder.separator(sub);
    // macOS：「我的猫叫「X」（在设置 → 外观里改名字）」；Windows 还没有设置窗口，点这一行改
    builder.add(sub, "我的猫叫「" + CatProfileMine().displayName() + "」（点这里改名字…）", true,
                [&app] { renameCat(app); });

    // macOS 设置 →「串门」那一节
    HMENU options = builder.submenu(sub, "⚙️ 串门设置");
    builder.add(options, "和同事的猫互相串门", true, [&app] {
        CatSettings::shared().setVisits(!CatSettings::shared().visits);
        applyVisitSettings(app);
    }, settings.visits);
    builder.separator(options);
    builder.add(options, "收到带话的默认样式（对方没指定、或老版本同事）", false);
    for (const VisitNoteStyle style : VisitNoteStyleAllCases()) {
        builder.add(options, std::string("　") + title(style), true,
                    [style] { CatSettings::shared().setVisitNoteDefaultStyle(style); },
                    settings.visitNoteDefaultStyle == style);
    }
    builder.separator(options);
    builder.add(options, "小猫自己串门时随机带一句常用带话", true, [] {
        CatSettings::shared().setAutoVisitRandomNote(!CatSettings::shared().autoVisitRandomNote);
    }, settings.autoVisitRandomNote);
    HMENU notes = builder.submenu(options, "常用带话");
    for (const std::string& phrase : settings.visitNotes) {
        builder.add(notes, "✕ 删掉「" + phrase + "」", true, [phrase] { removeVisitNote(phrase); });
    }
    if (!settings.visitNotes.empty()) builder.separator(notes);
    builder.add(notes, "添加一句常用带话…", true, [&app] { addVisitNote(app); });
    HMENU preview = builder.submenu(options, "客人预览（假装「阿橘」带话来串门，不走网络）");
    builder.add(preview, "💌 信封", true, [&app] { app.visits->demoNote(VisitNoteStyle::envelope); });
    builder.add(preview, "📜 全屏", true, [&app] { app.visits->demoNote(VisitNoteStyle::fullScreen); });
    builder.add(preview, "🚨 加急", true, [&app] { app.visits->demoNote(VisitNoteStyle::urgent); });
}

/// 喂小鱼干：在场的客人猫也各喂一条（macOS 的 feedCat）
void feedCat(AppState& app) {
    CatPhysics& physics = *app.physics;
    const bool hadFull = physics.feedLog.isFull();
    const bool wasBusy = physics.feedAge.has_value() || physics.feedRefuseAge.has_value();
    physics.feed();
    const std::vector<std::string> fedGuests = app.visits->feedVisitors();
    if (fedGuests.empty()) return;
    const std::string guestLabel =
        fedGuests.size() == 1 ? "「" + fedGuests[0] + "」" : std::to_string(fedGuests.size()) + " 只客人猫";
    if (wasBusy) {
        physics.showNotice("🐟 给" + guestLabel + "也喂了一条小鱼干！");
    } else if (hadFull) {
        physics.showNotice("🐟 我吃不下啦，这条分给" + guestLabel + "吃！");
    } else {
        physics.showNotice("🐟 小鱼干来啦，和" + guestLabel + "一起吃！");
    }
}

/// 藏起来 / 显示小猫（macOS 的 toggleVisibility）：藏起来后每帧的循环停了，串门的猫叫回来，客人送走
void setPetVisible(AppState& app, bool visible) {
    app.isVisible = visible;
    ShowWindow(app.hwnd, visible ? SW_SHOWNOACTIVATE : SW_HIDE);
    if (!visible) {
        app.roamShell.hideAll(app.visits.get());
        app.visits->sendEveryoneHome();
    }
    publishStateSnapshot(app, nowSeconds(), true);
}

void showContextMenu(AppState& app, POINT screenPt) {
    HMENU menu = CreatePopupMenu();
    // 「🏠 串门」里的每一项都是闭包：按命令号找回来
    VisitMenuBuilder visitMenu(CMD_VISIT_BASE);
    // 番茄钟、踢文件、编程助手、听歌、开会：同上
    VisitMenuBuilder workMenu(CMD_WORK_BASE);

    // Status & live stats header
    std::wstring statusStr = app.input->isRawInputRegistered
        ? L"\u25CF \u786C\u4EF6\u7EA7\u5168\u72B6\u6001\u76D1\u542C\u4E2D (Raw Input \u6E38\u620F/\u6253\u5B57)"
        : L"\u26A0 Raw Input \u672A\u542F\u52A8";
    AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, statusStr.c_str());
    if (!app.isElevated && app.lastBlockedForegroundTime > 0.0 && nowSeconds() - app.lastBlockedForegroundTime < 600.0) {
        AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, L"⚠ 刚才的游戏以管理员权限运行，键盘被 Windows 拦截了");
    }

    std::wstring stats = L"\u4ECA\u65E5\u51FB\u952E " + std::to_wstring(app.input->totalKeystrokesToday)
        + L"  \u00B7  KPM " + std::to_wstring(app.input->currentKPM())
        + L"  \u00B7  \u6478\u732B " + std::to_wstring(app.physics->totalPetSessions) + L" \u6B21";
    AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, stats.c_str());
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);

    AppendMenuW(menu, MF_STRING, CMD_TOGGLE_VISIBLE, app.isVisible ? L"\u9690\u85CF\u5C0F\u732B" : L"\u663E\u793A\u5C0F\u732B");
    // 和 macOS 菜单一样的几项：喂小鱼干、专注模式、亲密度
    {
        const FeedLog& fed = app.physics->feedLog;
        const std::wstring feedCount = std::to_wstring(fed.count) + L"/" + std::to_wstring(FeedLog::dailyLimit) + L"）";
        const std::wstring feedTitle = !app.visits->activeVisitors().empty() ? L"🐟 喂小鱼干（双猫同吃 · 今天 " + feedCount
                                                                              : L"🐟 喂小鱼干（今天 " + feedCount;
        AppendMenuW(menu, MF_STRING, CMD_FEED, feedTitle.c_str());
        AppendMenuW(menu, MF_STRING | (CatSettings::shared().focusMode ? MF_CHECKED : 0), CMD_FOCUS_MODE, L"🎯 专注模式");
        appendFocusMenu(app, menu, workMenu);
        appendFileKickMenu(app, menu, workMenu);
        appendVisitMenu(app, menu, visitMenu);
        const BondLog bond = app.physics->bondForDisplay();
        const BondLevel level = bond.level();
        std::wstring bondText = L"💞 Lv" + std::to_wstring(level.level) + L" " + utf8ToWide(level.title);
        if (const std::optional<BondLevel> next = bond.nextLevel()) {
            bondText += L" · " + std::to_wstring(bond.points()) + L"/" + std::to_wstring(next->threshold);
        } else {
            bondText += L" · 满级";
        }
        AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, bondText.c_str());
    }
    AppendMenuW(menu, MF_STRING | (app.settings.fullClickThrough ? MF_CHECKED : 0), CMD_TOGGLE_CLICKTHROUGH, L"\u5B8C\u5168\u9F20\u6807\u7A7F\u900F (Ctrl+Alt+Shift+P / \u6309\u4F4FAlt\u53EF\u53F3\u952E)");
    AppendMenuW(menu, MF_STRING | (app.settings.alwaysOnTop ? MF_CHECKED : 0), CMD_TOGGLE_TOPMOST, L"\u7A97\u53E3\u7F6E\u9876\u663E\u793A");
    AppendMenuW(menu, MF_STRING | (isAutoStartEnabled() ? MF_CHECKED : 0), CMD_TOGGLE_AUTOSTART, L"\u5F00\u673A\u81EA\u52A8\u542F\u52A8");
    if (app.isElevated) {
        AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, L"\u2713 \u5DF2\u4EE5\u7BA1\u7406\u5458\u8EAB\u4EFD\u8FD0\u884C\uFF08\u7BA1\u7406\u5458\u6743\u9650\u6E38\u620F\u7684\u952E\u76D8\u4E5F\u80FD\u76D1\u542C\uFF09");
    } else {
        AppendMenuW(menu, MF_STRING, CMD_RELAUNCH_ADMIN, L"\u4EE5\u7BA1\u7406\u5458\u8EAB\u4EFD\u91CD\u65B0\u542F\u52A8\uFF08\u6E38\u620F\u91CC\u952E\u76D8\u6CA1\u53CD\u5E94\u65F6\u70B9\u8FD9\u91CC\uFF09");
    }
    AppendMenuW(menu, MF_STRING | (app.settings.runAsAdmin ? MF_CHECKED : 0), CMD_TOGGLE_RUN_AS_ADMIN, L"\u6BCF\u6B21\u542F\u52A8\u90FD\u4EE5\u7BA1\u7406\u5458\u8EAB\u4EFD\u8FD0\u884C");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);

    AppendMenuW(menu, MF_STRING | (app.settings.showKeyBadges ? MF_CHECKED : 0), CMD_TOGGLE_BADGES, L"\u663E\u793A\u6309\u952E\u6C14\u6CE1 ([S] [W] [\u21E7])");
    AppendMenuW(menu, MF_STRING | (app.settings.showMouseBadges ? MF_CHECKED : 0), CMD_TOGGLE_MOUSE_BADGES, L"\u663E\u793A\u9F20\u6807\u70B9\u51FB\u6C14\u6CE1 ([\u5DE6\u952E] [\u53F3\u952E])");
    AppendMenuW(menu, MF_STRING | (app.settings.showKeyLegends ? MF_CHECKED : 0), CMD_TOGGLE_KEY_LEGENDS, L"\u663E\u793A\u952E\u76D8\u5B57\u7B26");
    AppendMenuW(menu, MF_STRING | (app.settings.footEasterEgg ? MF_CHECKED : 0), CMD_TOGGLE_FOOT, L"3\u952E\u540C\u65F6\u6309\u300C\u7528\u811A\u6309\u300D\u5F69\u86CB");
    AppendMenuW(menu, MF_STRING | (app.settings.petInteraction ? MF_CHECKED : 0), CMD_TOGGLE_PET, L"\u6478\u5934/\u6478\u80CC\u95ED\u773C\u4E92\u52A8");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);

    // Cat Coat Skin submenu
    HMENU coatMenu = CreatePopupMenu();
    AppendMenuW(coatMenu, MF_STRING | (app.settings.coatTheme == CatCoatTheme::classicBlack ? MF_CHECKED : 0), CMD_COAT_BLACK, L"\u7ECF\u5178\u5C0F\u9ED1\u732B (\u539F\u7248)");
    AppendMenuW(coatMenu, MF_STRING | (app.settings.coatTheme == CatCoatTheme::siamese ? MF_CHECKED : 0), CMD_COAT_SIAMESE, L"\u6316\u7164\u66B9\u7F57\u732B");
    AppendMenuW(coatMenu, MF_STRING | (app.settings.coatTheme == CatCoatTheme::shorthair ? MF_CHECKED : 0), CMD_COAT_SHORTHAIR, L"美短（银虎斑加白）");
    AppendMenuW(coatMenu, MF_STRING | (app.settings.coatTheme == CatCoatTheme::orangeWhite ? MF_CHECKED : 0), CMD_COAT_ORANGE_WHITE, L"橘白猫");
    // 品种猫（内置 + 自定义 JSON）：和 macOS 设置里一样，选了就借它的画法、换它的配色
    {
        const std::vector<PetSpec> pets = PetLibrary::shared().all();
        const std::optional<std::string>& chosen = CatSettings::shared().customPetID;
        if (!pets.empty()) AppendMenuW(coatMenu, MF_SEPARATOR, 0, nullptr);
        for (size_t i = 0; i < pets.size(); ++i) {
            const bool on = chosen && *chosen == pets[i].id;
            AppendMenuW(coatMenu, MF_STRING | (on ? MF_CHECKED : 0), CMD_PET_BASE + static_cast<UINT>(i),
                        utf8ToWide(pets[i].name).c_str());
        }
    }
    AppendMenuW(menu, MF_POPUP, (UINT_PTR)coatMenu, L"\u732B\u54AA\u76AE\u80A4");

    // 装扮：亲密度到了才解锁（和 macOS 设置里一样）
    {
        HMENU accessoryMenu = CreatePopupMenu();
        const BondLog bond = app.physics->bondForDisplay();
        const std::vector<CatAccessory>& all = CatAccessoryAllCases();
        for (size_t i = 0; i < all.size(); ++i) {
            const CatAccessory accessory = all[i];
            const bool unlocked = accessory == CatAccessory::none || bond.isUnlocked(accessory);
            std::wstring title = utf8ToWide(coolcat::title(accessory));
            if (!unlocked) {
                for (const BondLevel& level : BondLog::levels) {
                    if (level.unlock == accessory) title += L"（Lv" + std::to_wstring(level.level) + L" 解锁）";
                }
            }
            const bool on = CatSettings::shared().accessory == accessory;
            AppendMenuW(accessoryMenu, MF_STRING | (on ? MF_CHECKED : 0) | (unlocked ? 0 : MF_GRAYED),
                        CMD_ACCESSORY_BASE + static_cast<UINT>(i), title.c_str());
        }
        AppendMenuW(menu, MF_POPUP, (UINT_PTR)accessoryMenu, L"🎀 装扮");
    }

    // 生活陪伴、节日、小动作（macOS 在「设置 → 互动」里）
    {
        const CatSettings& cat = CatSettings::shared();
        HMENU lifeMenu = CreatePopupMenu();
        auto item = [&](bool on, UINT id, const wchar_t* text) {
            AppendMenuW(lifeMenu, MF_STRING | (on ? MF_CHECKED : 0), id, text);
        };
        item(cat.lifeNight, CMD_LIFE_NIGHT, L"🌙 深夜戴睡帽、提醒早点休息");
        item(cat.lifeMorning, CMD_LIFE_MORNING, L"☕ 早上第一次开机喝咖啡");
        item(cat.lifeBattery, CMD_LIFE_BATTERY, L"🔋 电量低时着急、插上电开心");
        item(cat.lifeWorkBreak, CMD_LIFE_WORK_BREAK, L"🧘 连续工作太久提醒歇一会");
        item(cat.keyHabitReactions, CMD_KEY_HABITS, L"⌨️ 对 Ctrl+S、截图、狂删做反应");
        item(cat.idleAnimations, CMD_IDLE_ANIMATIONS, L"😺 闲着时的小动作（伸懒腰、洗脸…）");
        item(cat.cursorPlay, CMD_CURSOR_PLAY, L"🐾 盯着鼠标、伸爪拍");
        item(cat.holidayDecor, CMD_HOLIDAY_DECOR, L"🎄 节日装扮（12 月圣诞帽、小雪）");
        // macOS 设置里「开会时」那张卡片
        AppendMenuW(lifeMenu, MF_SEPARATOR, 0, nullptr);
        workMenu.add(lifeMenu, "🎙 开麦戴耳麦、开摄像头先洗脸", true,
                     [] { CatSettings::shared().setMeetingMode(!CatSettings::shared().meetingMode); }, cat.meetingMode);
        workMenu.add(lifeMenu, "🤫 开麦时打字太猛提醒「嘘」", true, [] {
            CatSettings::shared().setKeyboardNoiseReminder(!CatSettings::shared().keyboardNoiseReminder);
        }, cat.keyboardNoiseReminder);
        AppendMenuW(lifeMenu, MF_SEPARATOR, 0, nullptr);
        item(cat.roaming, CMD_ROAMING, L"🏃 闲着时跳下座位满屏溜达");
        item(cat.knockThings, CMD_KNOCK_THINGS, L"🖊 把窗口顶上的小东西推下去");
        AppendMenuW(lifeMenu, MF_STRING, CMD_ROAM_NOW, L"🐾 现在去溜达一圈");
        AppendMenuW(menu, MF_POPUP, (UINT_PTR)lifeMenu, L"生活与小动作");
    }
    // macOS 设置里的「Claude Code / Codex / Antigravity」「音乐」两部分（设置窗口第六期才有）
    appendAgentMenu(app, menu, workMenu);
    appendMusicMenu(app, menu, workMenu);

    // Keyboard Theme submenu
    HMENU kbMenu = CreatePopupMenu();
    AppendMenuW(kbMenu, MF_STRING | (app.settings.keyboardTheme == KeyboardTheme::classicMilk ? MF_CHECKED : 0), CMD_KB_MILK, L"\u7ECF\u5178\u5976\u767D\u6696\u9EC4 (\u539F\u7248)");
    AppendMenuW(kbMenu, MF_STRING | (app.settings.keyboardTheme == KeyboardTheme::midnightHacker ? MF_CHECKED : 0), CMD_KB_HACKER, L"\u6697\u591C\u6781\u5BA2\u9ED1");
    AppendMenuW(kbMenu, MF_STRING | (app.settings.keyboardTheme == KeyboardTheme::retroCream ? MF_CHECKED : 0), CMD_KB_RETRO, L"\u590D\u53E4\u5976\u6CB9\u7070");
    AppendMenuW(menu, MF_POPUP, (UINT_PTR)kbMenu, L"\u952E\u76D8\u914D\u8272");

    // Eye Color submenu
    HMENU eyeMenu = CreatePopupMenu();
    AppendMenuW(eyeMenu, MF_STRING | (app.settings.eyeTheme == EyeColorTheme::neonChartreuse ? MF_CHECKED : 0), CMD_EYE_LIME, L"\u7ECF\u5178\u8367\u5149\u9EC4\u7EFF (\u539F\u7248)");
    AppendMenuW(eyeMenu, MF_STRING | (app.settings.eyeTheme == EyeColorTheme::siameseBlue ? MF_CHECKED : 0), CMD_EYE_BLUE, L"\u66B9\u7F57\u5B9D\u77F3\u84DD");
    AppendMenuW(eyeMenu, MF_STRING | (app.settings.eyeTheme == EyeColorTheme::warmAmber ? MF_CHECKED : 0), CMD_EYE_AMBER, L"\u7425\u73C0\u91D1\u77B3");
    AppendMenuW(eyeMenu, MF_STRING | (app.settings.eyeTheme == EyeColorTheme::iceCyan ? MF_CHECKED : 0), CMD_EYE_CYAN, L"\u51B0\u6676\u6D45\u84DD");
    AppendMenuW(eyeMenu, MF_STRING | (app.settings.eyeTheme == EyeColorTheme::softAmber ? MF_CHECKED : 0), CMD_EYE_SOFT_AMBER, L"柔和琥珀");
    AppendMenuW(eyeMenu, MF_STRING | (app.settings.eyeTheme == EyeColorTheme::referenceHazel ? MF_CHECKED : 0), CMD_EYE_REFERENCE_HAZEL, L"淡金青绿");
    AppendMenuW(menu, MF_POPUP, (UINT_PTR)eyeMenu, L"\u77B3\u8272\u5207\u6362");

    // Scale submenu
    HMENU scaleMenu = CreatePopupMenu();
    auto chk = [&](float v) -> UINT { return std::fabs(app.settings.scale - v) < 0.05f ? MF_CHECKED : 0; };
    AppendMenuW(scaleMenu, MF_STRING | chk(0.65f), CMD_SCALE_65,  L"\u8FF7\u4F60 (0.65x)");
    AppendMenuW(scaleMenu, MF_STRING | chk(0.85f), CMD_SCALE_85,  L"\u504F\u5C0F (0.85x)");
    AppendMenuW(scaleMenu, MF_STRING | chk(1.00f), CMD_SCALE_100, L"\u6807\u51C6 (1.0x)");
    AppendMenuW(scaleMenu, MF_STRING | chk(1.25f), CMD_SCALE_125, L"\u504F\u5927 (1.25x)");
    AppendMenuW(scaleMenu, MF_STRING | chk(1.50f), CMD_SCALE_150, L"\u8D85\u5927 (1.5x)");
    AppendMenuW(menu, MF_POPUP, (UINT_PTR)scaleMenu, L"\u5C3A\u5BF8\u5927\u5C0F");

    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, CMD_DEMO_BURST, L"\u6F14\u793A\u6253\u5B57\u52A8\u753B");
    AppendMenuW(menu, MF_STRING, CMD_RESET_POS, L"\u91CD\u7F6E\u4F4D\u7F6E\u5230\u53F3\u4E0B\u89D2");
    if (!app.availableUpdateVersion.empty()) {
        std::wstring upTxt = app.isUpdating
            ? (L"\u23F3 \u6B63\u5728\u4E0B\u8F7D\u66F4\u65B0 " + app.availableUpdateVersion + L"...")
            : (L"\U0001F195 \u53D1\u73B0\u65B0\u7248\u672C " + app.availableUpdateVersion + L" (\u70B9\u51FB\u81EA\u52A8\u66F4\u65B0)");
        AppendMenuW(menu, MF_STRING | (app.isUpdating ? MF_GRAYED : 0), CMD_OPEN_UPDATE, upTxt.c_str());
    } else {
        std::wstring chkTxt = std::wstring(L"\u68C0\u67E5\u66F4\u65B0 (\u5F53\u524D v") + APP_VERSION + L")";
        AppendMenuW(menu, MF_STRING, CMD_CHECK_UPDATE, chkTxt.c_str());
    }
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, CMD_QUIT, L"\u9000\u51FA CoolCat");

    HWND menuOwner = app.menuOwnerHwnd ? app.menuOwnerHwnd : app.hwnd;
    SetForegroundWindow(menuOwner);
    UINT cmd = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, screenPt.x, screenPt.y, 0, menuOwner, nullptr);
    PostMessageW(menuOwner, WM_NULL, 0, 0);
    DestroyMenu(menu);

    // 串门：菜单已经关了，闭包里弹输入框、改设置都行
    if (cmd >= CMD_VISIT_BASE && cmd < CMD_VISIT_END) {
        visitMenu.dispatch(cmd);
        return;
    }
    if (cmd >= CMD_WORK_BASE && cmd < CMD_WORK_END) {
        workMenu.dispatch(cmd);
        return;
    }
    // 品种猫 / 装扮：按下标找（菜单是现建的，下标和建菜单时一致）
    if (cmd >= CMD_PET_BASE && cmd < CMD_ACCESSORY_BASE) {
        const std::vector<PetSpec> pets = PetLibrary::shared().all();
        const size_t index = cmd - CMD_PET_BASE;
        if (index < pets.size()) {
            PetLibrary::shared().select(&pets[index]);
            app.settings.loadFromRegistry();
        }
        return;
    }
    if (cmd >= CMD_ACCESSORY_BASE && cmd < CMD_VISIT_BASE) {
        const std::vector<CatAccessory>& all = CatAccessoryAllCases();
        const size_t index = cmd - CMD_ACCESSORY_BASE;
        if (index < all.size()) CatSettings::shared().setAccessory(all[index]);
        return;
    }

    switch (cmd) {
        case CMD_TOGGLE_VISIBLE:
            setPetVisible(app, !app.isVisible);
            break;
        case CMD_TOGGLE_CLICKTHROUGH:
            app.settings.fullClickThrough = !app.settings.fullClickThrough;
            app.settings.saveToRegistry();
            if (app.settings.fullClickThrough) {
                showTrayBalloon(app,
                    L"CoolCat \u5DF2\u5F00\u542F\u5B8C\u5168\u9F20\u6807\u7A7F\u900F",
                    L"\u53D6\u6D88\u65B9\u5F0F\uFF1A\u6309 Ctrl+Alt+Shift+P\uFF0C\u6216\u6309\u4F4F Alt \u952E\u53F3\u952E\u5C0F\u732B\uFF0C\u6216\u70B9\u53F3\u4E0B\u89D2\u6258\u76D8\u5C0F\u732B\u56FE\u6807\uFF0C\u6216\u518D\u6B21\u53CC\u51FB CoolCat.exe");
            }
            break;
        case CMD_TOGGLE_TOPMOST:
            app.settings.alwaysOnTop = !app.settings.alwaysOnTop;
            applyWindowScaleAndPosition(app, false);
            break;
        case CMD_TOGGLE_AUTOSTART:
            setAutoStartEnabled(!isAutoStartEnabled());
            break;
        case CMD_TOGGLE_BADGES:
            app.settings.showKeyBadges = !app.settings.showKeyBadges;
            app.settings.saveToRegistry();
            break;
        case CMD_TOGGLE_MOUSE_BADGES:
            app.settings.showMouseBadges = !app.settings.showMouseBadges;
            app.settings.saveToRegistry();
            break;
        case CMD_TOGGLE_KEY_LEGENDS:
            app.settings.showKeyLegends = !app.settings.showKeyLegends;
            app.settings.saveToRegistry();
            break;
        case CMD_FEED:
            feedCat(app);
            break;
        case CMD_FOCUS_MODE:
            setFocusMode(app, !CatSettings::shared().focusMode);
            break;
        case CMD_HOLIDAY_DECOR: CatSettings::shared().setHolidayDecor(!CatSettings::shared().holidayDecor); break;
        case CMD_LIFE_NIGHT: CatSettings::shared().setLifeNight(!CatSettings::shared().lifeNight); break;
        case CMD_LIFE_MORNING: CatSettings::shared().setLifeMorning(!CatSettings::shared().lifeMorning); break;
        case CMD_LIFE_BATTERY: CatSettings::shared().setLifeBattery(!CatSettings::shared().lifeBattery); break;
        case CMD_LIFE_WORK_BREAK: CatSettings::shared().setLifeWorkBreak(!CatSettings::shared().lifeWorkBreak); break;
        case CMD_KEY_HABITS:
            CatSettings::shared().setKeyHabitReactions(!CatSettings::shared().keyHabitReactions);
            break;
        case CMD_IDLE_ANIMATIONS: CatSettings::shared().setIdleAnimations(!CatSettings::shared().idleAnimations); break;
        case CMD_CURSOR_PLAY: CatSettings::shared().setCursorPlay(!CatSettings::shared().cursorPlay); break;
        case CMD_ROAMING: CatSettings::shared().setRoaming(!CatSettings::shared().roaming); break;
        case CMD_KNOCK_THINGS: CatSettings::shared().setKnockThings(!CatSettings::shared().knockThings); break;
        case CMD_ROAM_NOW: app.roamShell.goOutNow(); break;
        case CMD_TOGGLE_FOOT:
            app.settings.footEasterEgg = !app.settings.footEasterEgg;
            app.settings.saveToRegistry();
            break;
        case CMD_TOGGLE_PET:
            app.settings.petInteraction = !app.settings.petInteraction;
            app.settings.saveToRegistry();
            break;
        case CMD_COAT_BLACK:
            PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
            app.settings.coatTheme = CatCoatTheme::classicBlack;
            app.settings.eyeTheme = EyeColorTheme::neonChartreuse;
            app.settings.saveToRegistry();
            break;
        case CMD_COAT_SIAMESE:
            PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
            app.settings.coatTheme = CatCoatTheme::siamese;
            app.settings.eyeTheme = EyeColorTheme::siameseBlue;
            app.settings.saveToRegistry();
            break;
        case CMD_COAT_SHORTHAIR:
            PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
        case CMD_COAT_ORANGE_WHITE:
            PetLibrary::shared().select(static_cast<const PetSpec*>(nullptr));
            app.settings.coatTheme = cmd == CMD_COAT_SHORTHAIR ? CatCoatTheme::shorthair : CatCoatTheme::orangeWhite;
            app.settings.eyeTheme = EyeColorTheme::softAmber;
            app.settings.saveToRegistry();
            break;
        case CMD_EYE_SOFT_AMBER: app.settings.eyeTheme = EyeColorTheme::softAmber; app.settings.saveToRegistry(); break;
        case CMD_EYE_REFERENCE_HAZEL: app.settings.eyeTheme = EyeColorTheme::referenceHazel; app.settings.saveToRegistry(); break;
        case CMD_KB_MILK:   app.settings.keyboardTheme = KeyboardTheme::classicMilk; app.settings.saveToRegistry(); break;
        case CMD_KB_HACKER: app.settings.keyboardTheme = KeyboardTheme::midnightHacker; app.settings.saveToRegistry(); break;
        case CMD_KB_RETRO:  app.settings.keyboardTheme = KeyboardTheme::retroCream; app.settings.saveToRegistry(); break;
        case CMD_EYE_LIME:  app.settings.eyeTheme = EyeColorTheme::neonChartreuse; app.settings.saveToRegistry(); break;
        case CMD_EYE_BLUE:  app.settings.eyeTheme = EyeColorTheme::siameseBlue; app.settings.saveToRegistry(); break;
        case CMD_EYE_AMBER: app.settings.eyeTheme = EyeColorTheme::warmAmber; app.settings.saveToRegistry(); break;
        case CMD_EYE_CYAN:  app.settings.eyeTheme = EyeColorTheme::iceCyan; app.settings.saveToRegistry(); break;
        case CMD_SCALE_65:  app.settings.scale = 0.65f; applyWindowScaleAndPosition(app, true); break;
        case CMD_SCALE_85:  app.settings.scale = 0.85f; applyWindowScaleAndPosition(app, true); break;
        case CMD_SCALE_100: app.settings.scale = 1.00f; applyWindowScaleAndPosition(app, true); break;
        case CMD_SCALE_125: app.settings.scale = 1.25f; applyWindowScaleAndPosition(app, true); break;
        case CMD_SCALE_150: app.settings.scale = 1.50f; applyWindowScaleAndPosition(app, true); break;
        case CMD_DEMO_BURST:
            app.demoActive = true;
            app.demoStartTime = nowSeconds();
            app.demoStepIdx = 0;
            break;
        case CMD_RESET_POS:
            app.settings.posX = -99999;
            app.settings.posY = -99999;
            applyWindowScaleAndPosition(app, false);
            break;
        case CMD_CHECK_UPDATE:
            if (app.menuOwnerHwnd) startAsyncUpdateCheck(app.menuOwnerHwnd, true, 0);
            break;
        case CMD_OPEN_UPDATE: {
            startInAppUpdate(app);
            break;
        }
        case CMD_RELAUNCH_ADMIN:
            // The elevated copy starts with --takeover and waits for this one to exit.
            if (relaunchSelfElevated(L"--takeover --no-elevate")) quitApp(app);
            break;
        case CMD_TOGGLE_RUN_AS_ADMIN:
            app.settings.runAsAdmin = !app.settings.runAsAdmin;
            app.settings.saveToRegistry();
            if (app.settings.runAsAdmin && !app.isElevated && relaunchSelfElevated(L"--takeover --no-elevate")) {
                quitApp(app);
            }
            break;
        case CMD_QUIT:
            quitApp(app);
            break;
        default:
            break;
    }
}

/// 生活陪伴每 5 秒一次（macOS 版 AppDelegate.startLifeCompanion 的 tick）：时间、电量、键鼠活动 → 小猫的反应
void lifeTick(AppState& app) {
    const CatSettings& settings = CatSettings::shared();
    LifeCompanion::Options options;
    options.night = settings.lifeNight;
    options.morning = settings.lifeMorning;
    options.battery = settings.lifeBattery;
    // 开着番茄钟时休息由番茄钟管，不再另外提醒久坐
    options.workBreak = settings.lifeWorkBreak && !(app.focus && app.focus->timer().isRunning());
    const InputEngine& engine = InputEngine::shared();
    const double lastInput =
        std::max(engine.lastKeyActivityTime(), std::max(engine.lastMouseMoveTime(), engine.lastMouseClickTime()));
    const std::optional<BatteryStatus> battery = PowerSourceProbe::read();
    const std::vector<LifeEvent> events = app.life.update(coolcat::now(), nowSeconds(), lastInput, battery, options);
    if (const std::optional<std::string>& day = app.life.coffeeDay()) {
        Defaults::standard().setString("CoolCat.LastCoffeeDay", *day);
    }
    app.physics->setHoliday(HolidaySeason::on(coolcat::now()));
    app.physics->setLife(app.life.isNight(), battery, static_cast<float>(app.life.tiredness()));
    for (const LifeEvent& event : events) app.physics->react(event);
}

/// 电量：GetSystemPowerStatus（台式机没电池返回空，和 macOS 版一样）
std::optional<BatteryStatus> readWindowsBattery() {
    SYSTEM_POWER_STATUS status = {};
    if (!GetSystemPowerStatus(&status)) return std::nullopt;
    // 128 = 没有电池，255 = 不知道
    if (status.BatteryFlag == 128 || status.BatteryFlag == 255 || status.BatteryLifePercent > 100) return std::nullopt;
    BatteryStatus battery;
    battery.percent = status.BatteryLifePercent;
    battery.onAC = status.ACLineStatus == 1;
    return battery;
}

bool physicsLooksSane(const CatPhysics& p) {
    const float vals[] = {
        p.leftPaw.x.value, p.leftPaw.y.value, p.rightPaw.x.value, p.rightPaw.y.value,
        p.hindFoot.x.value, p.hindFoot.y.value, p.bodyShiftX.value, p.bodyTilt.value,
        p.bodySquash.value, p.headTilt.value, p.headYaw.value, p.headPitch.value,
        p.headOffsetY.value, p.eyeGaze.x.value, p.eyeGaze.y.value, p.pupilScale.value,
        p.huntIntensity.value, p.mouseOffset.x.value, p.mouseOffset.y.value, static_cast<float>(p.time)
    };
    for (float v : vals) {
        if (!std::isfinite(v) || std::fabs(v) > 1.0e6f) return false;
    }
    return true;
}

void tickAndRender(AppState& app) {
    if (!app.isVisible || !app.hwnd) {
        app.roamShell.hideAll(app.visits.get());
        return;
    }

    double now = nowSeconds();
    app.lastRenderTime = now;
    float dt = (float)(now - app.lastTickTime);
    app.lastTickTime = now;
    if (dt <= 0.0f || dt > 0.2f) dt = 1.0f / 60.0f;

    // Optional menu demo typing burst
    if (app.demoActive) {
        static const PhysicalKey demoKeys[] = {
            PhysicalKey::w, PhysicalKey::a, PhysicalKey::s, PhysicalKey::d,
            PhysicalKey::f, PhysicalKey::j, PhysicalKey::o, PhysicalKey::e,
            PhysicalKey::space, PhysicalKey::leftShift
        };
        int targetIdx = (int)((now - app.demoStartTime) / 0.13);
        while (app.demoStepIdx <= targetIdx && app.demoStepIdx < 10) {
            app.physics->triggerKeyDown(demoKeys[app.demoStepIdx]);
            app.demoStepIdx++;
        }
        if (app.demoStepIdx >= 10) app.demoActive = false;
    }

    RECT wr = {};
    GetWindowRect(app.hwnd, &wr);
    int w = std::max(1, (int)(wr.right - wr.left));
    int h = std::max(1, (int)(wr.bottom - wr.top));

    if (now >= app.nextLifeTick) {
        app.nextLifeTick = now + 5.0;
        lifeTick(app);
    }
    // 编程助手的状态 → 小猫（macOS 渲染循环的开头）
    const std::unordered_set<CodingAgent> agents = CatSettings::shared().enabledAgents();
    if (!agents.empty()) {
        ClaudeActivityTracker& tracker = ClaudeActivityTracker::shared();
        app.physics->updateClaude(tracker.status(now, agents));
        // 明细每秒刷新 4 次就够（耗时按秒显示），不必每帧排序拼字符串
        if (now - app.lastClaudeLinesUpdate >= 0.25) {
            app.lastClaudeLinesUpdate = now;
            app.physics->setClaudeLines(tracker.lines(now, agents));
        }
    } else {
        app.physics->updateClaude(ClaudeStatus::idle());
    }
    // 听歌：消化探测结果、把频谱快照喂给小猫（outputSilentHint + updateAudio），要在 step 之前
    MusicWin::shared().frame(*app.physics);
    app.physics->step(dt, toMacScreen(wr));
    // 公共层里按「点」算大小的地方（踢文件图标、举牌边距）跟着小猫所在屏幕的 DPI
    screenPixelsPerPoint() = dpiScale(app.hwnd);
    app.roamShell.update(dt, now, *app.physics, toMacScreen(wr), pixelsPerPoint(app), app.isVisible, *app.visits);
    if (!physicsLooksSane(*app.physics)) {
        // A single non-finite value would otherwise make every later frame draw nothing (the cat
        // "vanishes" until restart). Rebuild the pose but keep the session statistics.
        int pets = app.physics->totalPetSessions;
        app.physics = std::make_unique<CatPhysics>();
        app.physics->totalPetSessions = pets;
        // 音乐门面握着旧 physics 的指针：重新接上，开会 / 听歌的状态重新灌一次
        rebindPhysics(app);
    }
    publishStateSnapshot(app, now);

    // Smart Click-Through + Petting Detection
    if (!app.isDragging) {
        POINT cur = {};
        GetCursorPos(&cur);
        if (PtInRect(&wr, cur)) {
            Pt cp = {
                (float)(cur.x - wr.left) / (float)w * CatPhysics::canvasSize.width,
                (float)(cur.y - wr.top)  / (float)h * CatPhysics::canvasSize.height
            };
            CatHitZone zone = CatRenderer::hitTest(cp, *app.physics, false);
            if (zone == CatHitZone::head) {
                if (app.hasLastHover) {
                    float d = std::hypot(cp.x - app.lastHoverCanvas.x, cp.y - app.lastHoverCanvas.y);
                    if (d > 1.2f && d < 80.0f) {
                        app.physics->registerPetStroke(cp, d, true);
                    }
                }
                app.lastHoverCanvas = cp;
                app.hasLastHover = true;
            } else {
                app.hasLastHover = false;
            }
            // Holding Alt temporarily unlocks click-through so user can ALWAYS right-click or drag the cat!
            bool altHeld = (GetAsyncKeyState(VK_MENU) & 0x8000) != 0;
            bool clickThrough = (app.settings.fullClickThrough && !altHeld) || (zone == CatHitZone::none);
            setClickThrough(app.hwnd, clickThrough);
        } else {
            app.hasLastHover = false;
            setClickThrough(app.hwnd, true);
        }
    }

    // Render 32-bit Premultiplied ARGB frame directly into DIB and present via UpdateLayeredWindow
    app.ensureBuffer(w, h);
    if (!app.memDC || !app.dibBits) return;

    Gdiplus::Bitmap bmp(w, h, w * 4, PixelFormat32bppPARGB, static_cast<BYTE*>(app.dibBits));
    Gdiplus::Graphics g(&bmp);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));
    g.ScaleTransform((float)w / CatPhysics::canvasSize.width, (float)h / CatPhysics::canvasSize.height);
    {
        GdiplusCanvas canvas(g);
        CatRenderer::draw(canvas, *app.physics, false);
    }

    POINT ptDst = { wr.left, wr.top };
    SIZE szWnd = { w, h };
    POINT ptSrc = { 0, 0 };
    BLENDFUNCTION blend = {};
    blend.BlendOp = AC_SRC_OVER;
    blend.SourceConstantAlpha = 255;
    blend.AlphaFormat = AC_SRC_ALPHA;

    HDC screenDC = GetDC(nullptr);
    BOOL presented = UpdateLayeredWindow(app.hwnd, screenDC, &ptDst, &szWnd, app.memDC, &ptSrc, 0, &blend, ULW_ALPHA);
    ReleaseDC(nullptr, screenDC);
    if (presented) {
        app.ulwFailures = 0;
    } else if (++app.ulwFailures > 30) {
        // Surface lost (typically after Win+L / display reconnect): rebuild the DIB next frame.
        app.ulwFailures = 0;
        app.destroyBuffer();
    }
}

/// Renders at most once per FRAME_INTERVAL; called from both the main loop and WM_TIMER (the latter
/// keeps the cat alive while a menu / message box runs its own modal loop).
void renderIfDue(AppState& app) {
    // 串门的网络消息、超时：每一圈都收（菜单、对话框开着时经 WM_TIMER 走到这里）
    visitsHeartbeat(app);
    // 后台线程交回来的事、番茄钟、开会
    workHeartbeat(app);
    double now = nowSeconds();
    if (now < app.nextFrameTime) return;
    app.nextFrameTime = (now - app.nextFrameTime < FRAME_INTERVAL) ? app.nextFrameTime + FRAME_INTERVAL
                                                                    : now + FRAME_INTERVAL;
    tickAndRender(app);
}

LRESULT CALLBACK wndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    AppState* app = g_app;
    switch (msg) {
        case WM_INPUT:
            if (app) app->input->handleRawInput(lParam);
            return 0;

        case WM_TIMER:
            if (wParam == TIMER_RENDER && app) renderIfDue(*app);
            return 0;

        case WM_WTSSESSION_CHANGE:
            if (app && hwnd == app->hwnd) {
                switch (wParam) {
                    case WTS_SESSION_LOCK:
                    case WTS_CONSOLE_DISCONNECT:
                    case WTS_REMOTE_DISCONNECT:
                        // Win+L: the key-ups for Win and L go to the secure desktop, never to us.
                        app->input->resetAllState();
                        break;
                    case WTS_SESSION_UNLOCK:
                    case WTS_SESSION_LOGON:
                    case WTS_CONSOLE_CONNECT:
                    case WTS_REMOTE_CONNECT:
                        recoverAfterSystemEvent(*app);
                        break;
                    default:
                        break;
                }
            }
            return 0;

        case WM_POWERBROADCAST:
            if (app && hwnd == app->hwnd &&
                (wParam == PBT_APMRESUMEAUTOMATIC || wParam == PBT_APMRESUMESUSPEND)) {
                recoverAfterSystemEvent(*app);
            }
            return TRUE;

        case WM_DPICHANGED:
            // 拖到缩放不一样的屏幕上、或者改了系统缩放：按新的 DPI 重新算窗口大小（底边中点不动）
            if (app && hwnd == app->hwnd) {
                applyWindowScaleAndPosition(*app, true);
                app->destroyBuffer();
            }
            return 0;

        case WM_DISPLAYCHANGE:
            // Fullscreen games often switch resolution; the cat could end up off-screen or with a
            // stale surface. Re-place it (without touching the saved position) and rebuild the buffer.
            if (app && hwnd == app->hwnd) recoverAfterSystemEvent(*app);
            return 0;

        case WM_REQUEST_QUIT:
            if (app) quitApp(*app);
            return 0;

        case WM_SETCURSOR:
            if (LOWORD(lParam) == HTCLIENT) {
                SetCursor(LoadCursorW(nullptr, IDC_HAND));
                return TRUE;
            }
            break;

        case WM_LBUTTONDOWN: {
            bool altHeld = (GetAsyncKeyState(VK_MENU) & 0x8000) != 0;
            if (app && (!app->settings.fullClickThrough || altHeld)) {
                app->isDragging = true;
                GetCursorPos(&app->dragStartCursor);
                RECT wr = {};
                GetWindowRect(hwnd, &wr);
                app->dragStartWinOrigin = { wr.left, wr.top };
                SetCapture(hwnd);
            }
            return 0;
        }

        case WM_MOUSEMOVE:
            if (app && app->isDragging) {
                POINT cur = {};
                GetCursorPos(&cur);
                int nx = app->dragStartWinOrigin.x + (cur.x - app->dragStartCursor.x);
                int ny = app->dragStartWinOrigin.y + (cur.y - app->dragStartCursor.y);
                SetWindowPos(hwnd, nullptr, nx, ny, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
            }
            return 0;

        case WM_LBUTTONUP:
            if (app && app->isDragging) {
                app->isDragging = false;
                ReleaseCapture();
                RECT wr = {};
                GetWindowRect(hwnd, &wr);
                app->settings.posX = wr.left;
                app->settings.posY = wr.top;
                app->settings.saveToRegistry();
            }
            return 0;

        case WM_RBUTTONUP:
            if (app) {
                POINT pt = {};
                GetCursorPos(&pt);
                showContextMenu(*app, pt);
            }
            return 0;

        case WM_TRAYICON:
            if (app && (lParam == WM_RBUTTONUP || lParam == WM_LBUTTONUP || lParam == WM_CONTEXTMENU)) {
                POINT pt = {};
                GetCursorPos(&pt);
                showContextMenu(*app, pt);
            }
            return 0;

        case WM_HOTKEY:
            if (app && wParam == HOTKEY_CLICKTHROUGH_ID) {
                app->settings.fullClickThrough = !app->settings.fullClickThrough;
                app->settings.saveToRegistry();
                if (app->settings.fullClickThrough) {
                    showTrayBalloon(*app,
                        L"CoolCat \u5DF2\u5F00\u542F\u5B8C\u5168\u9F20\u6807\u7A7F\u900F",
                        L"\u518D\u6B21\u6309 Ctrl+Alt+Shift+P \u6216\u6309\u4F4F Alt \u53F3\u952E\u5C0F\u732B\u5373\u53EF\u53D6\u6D88");
                } else {
                    showTrayBalloon(*app,
                        L"CoolCat \u5DF2\u53D6\u6D88\u5B8C\u5168\u9F20\u6807\u7A7F\u900F",
                        L"\u73B0\u5728\u53EF\u4EE5\u6B63\u5E38\u62D6\u52A8\u3001\u6478\u5934\u548C\u53F3\u952E\u6253\u5F00\u83DC\u5355\u4E86");
                }
            }
            return 0;

        case WM_WAKE_EXISTING:
            if (app) {
                // Re-launching CoolCat.exe unlocks click-through, restores visibility & opens settings menu!
                if (app->settings.fullClickThrough) {
                    app->settings.fullClickThrough = false;
                    app->settings.saveToRegistry();
                }
                if (!app->isVisible) {
                    app->isVisible = true;
                    ShowWindow(app->hwnd, SW_SHOWNOACTIVATE);
                }
                POINT pt = {};
                GetCursorPos(&pt);
                showContextMenu(*app, pt);
            }
            return 0;

        case WM_UPDATE_CHECK_DONE: {
            auto* res = reinterpret_cast<UpdateCheckResult*>(lParam);
            if (res) {
                if (app && res->ok && res->hasUpdate) {
                    app->availableUpdateVersion = res->latestTag;
                    app->availableUpdateUrl = res->releaseUrl;
                    // Show WHICH exe is running: the usual cause of "I already updated but it still
                    // says there's a new version" is an old copy (Desktop / autostart) still running.
                    std::wstring msg = L"\u53D1\u73B0 CoolCat \u65B0\u7248\u672C " + res->latestTag
                        + L"\n\u5F53\u524D\u7248\u672C\uFF1Av" + APP_VERSION
                        + L"\n\u5F53\u524D\u8FD0\u884C\u7684\u7A0B\u5E8F\uFF1A" + currentExePath()
                        + L"\n\n\u5982\u679C\u4F60\u5DF2\u7ECF\u4E0B\u8F7D\u8FC7\u65B0\u7248\uFF0C\u76F4\u63A5\u53CC\u51FB\u65B0\u7248 exe \u5373\u53EF\u81EA\u52A8\u66FF\u6362\u6389\u8FD9\u4E2A\u65E7\u7248\u3002"
                        + L"\n\n\u662F\u5426\u7ACB\u5373\u5728\u8F6F\u4EF6\u5185\u81EA\u52A8\u4E0B\u8F7D\u5E76\u66F4\u65B0\u91CD\u542F\uFF1F";
                    if (MessageBoxW(nullptr, msg.c_str(), L"CoolCat \u66F4\u65B0\u63D0\u9192",
                                    MB_YESNO | MB_ICONINFORMATION | MB_TOPMOST) == IDYES) {
                        startInAppUpdate(*app);
                    }
                } else if (res->manual) {
                    if (res->ok) {
                        std::wstring msg = std::wstring(L"\u5F53\u524D\u7248\u672C v") + APP_VERSION + L" \u5DF2\u662F\u6700\u65B0\u7248\u672C\u3002";
                        MessageBoxW(nullptr, msg.c_str(), L"CoolCat \u68C0\u67E5\u66F4\u65B0", MB_OK | MB_ICONINFORMATION | MB_TOPMOST);
                    } else {
                        MessageBoxW(nullptr, L"\u65E0\u6CD5\u8FDE\u63A5\u5230\u66F4\u65B0\u670D\u52A1\u5668\uFF0C\u8BF7\u7A0D\u540E\u91CD\u8BD5\u6216\u68C0\u67E5\u7F51\u7EDC\u3002",
                                    L"CoolCat \u68C0\u67E5\u66F4\u65B0", MB_OK | MB_ICONWARNING | MB_TOPMOST);
                    }
                }
                delete res;
            }
            return 0;
        }

        case WM_UPDATE_DOWNLOAD_DONE: {
            auto* res = reinterpret_cast<UpdateDownloadResult*>(lParam);
            if (res) {
                if (app) app->isUpdating = false;
                if (res->ok && !res->batPath.empty()) {
                    ShellExecuteW(nullptr, L"open", res->batPath.c_str(), nullptr, nullptr, SW_HIDE);
                    PostQuitMessage(0);
                } else {
                    if (MessageBoxW(nullptr,
                                    L"\u81EA\u52A8\u4E0B\u8F7D\u6216\u66FF\u6362\u5B89\u88C5\u5305\u5931\u8D25\uFF0C\u662F\u5426\u6253\u5F00\u4E0B\u8F7D\u9875\u624B\u52A8\u4E0B\u8F7D\uFF1F",
                                    L"CoolCat \u81EA\u52A8\u66F4\u65B0", MB_YESNO | MB_ICONWARNING | MB_TOPMOST) == IDYES) {
                        const wchar_t* url = (app && !app->availableUpdateUrl.empty())
                            ? app->availableUpdateUrl.c_str()
                            : UPDATE_PAGE_URL;
                        ShellExecuteW(nullptr, L"open", url, nullptr, nullptr, SW_SHOWNORMAL);
                    }
                }
                delete res;
            }
            return 0;
        }

        case WM_DESTROY:
            if (hwnd == (app ? app->hwnd : nullptr)) {
                KillTimer(hwnd, TIMER_RENDER);
                if (app) {
                    if (app->sessionNotifyRegistered) {
                        WTSUnRegisterSessionNotification(hwnd);
                        app->sessionNotifyRegistered = false;
                    }
                    if (app->foregroundHook) {
                        UnhookWinEvent(app->foregroundHook);
                        app->foregroundHook = nullptr;
                    }
                    if (app->menuOwnerHwnd) {
                        UnregisterHotKey(app->menuOwnerHwnd, HOTKEY_CLICKTHROUGH_ID);
                        RemovePropW(app->menuOwnerHwnd, VERSION_PROP);
                        DestroyWindow(app->menuOwnerHwnd);
                        app->menuOwnerHwnd = nullptr;
                    }
                    Shell_NotifyIconW(NIM_DELETE, &app->nid);
                    if (app->trayIcon) DestroyIcon(app->trayIcon);
                    app->destroyBuffer();
                }
                PostQuitMessage(0);
            }
            return 0;
    }
    if (g_msgTaskbarCreated != 0 && msg == g_msgTaskbarCreated && app && hwnd == app->menuOwnerHwnd) {
        registerTrayIcon(*app);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

/// 任务栏、托盘溢出区、开始菜单 / 搜索这些系统外壳的窗口：点托盘时前台会短暂变成它们，不算「你刚才在用的窗口」
bool isShellChromeWindow(HWND hwnd) {
    wchar_t cls[96] = {};
    GetClassNameW(hwnd, cls, 95);
    static const wchar_t* const shell[] = {L"Shell_TrayWnd", L"Shell_SecondaryTrayWnd", L"NotifyIconOverflowWindow",
                                          L"TopLevelWindowForOverflowXamlIsland", L"Windows.UI.Core.CoreWindow",
                                          L"XamlExplorerHostIslandWindow", L"ForegroundStaging",
                                          L"MultitaskingViewFrame", L"TaskListThumbnailWnd", L"#32768"};
    for (const wchar_t* name : shell) {
        if (wcscmp(cls, name) == 0) return true;
    }
    return false;
}

void CALLBACK onForegroundChanged(HWINEVENTHOOK, DWORD, HWND hwnd, LONG, LONG, DWORD, DWORD) {
    if (!g_app) return;
    // A game just came to the front: many make themselves topmost right after showing, so
    // re-assert our own topmost state shortly afterwards instead of staying buried ("vanished").
    g_app->pendingTopmostTime = nowSeconds() + 0.4;
    // 菜单「踢资源管理器里选中的文件」要回到这扇窗口取选中项（自己进程的窗口不会进来：WINEVENT_SKIPOWNPROCESS）
    if (hwnd && !isShellChromeWindow(hwnd)) g_app->lastUserForeground = hwnd;
}

/// Asks the already-running CoolCat to exit and waits for it. Builds <= 1.3.2 do not know
/// WM_REQUEST_QUIT, but they shut down cleanly when their overlay window receives WM_CLOSE.
bool shutDownRunningInstance(HWND owner, DWORD timeoutMs) {
    DWORD pid = 0;
    if (owner) GetWindowThreadProcessId(owner, &pid);
    HANDLE hProc = pid ? OpenProcess(SYNCHRONIZE, FALSE, pid) : nullptr;
    if (owner) PostMessageW(owner, WM_REQUEST_QUIT, 0, 0);
    if (HWND overlay = FindWindowW(OVERLAY_CLASS, nullptr)) PostMessageW(overlay, WM_CLOSE, 0, 0);
    bool gone = false;
    if (hProc) {
        gone = (WaitForSingleObject(hProc, timeoutMs) == WAIT_OBJECT_0);
        CloseHandle(hProc);
    } else {
        for (DWORD waited = 0; waited <= timeoutMs; waited += 100) {
            if (!FindWindowW(TRAY_OWNER_CLASS, nullptr) && !FindWindowW(OVERLAY_CLASS, nullptr)) { gone = true; break; }
            Sleep(100);
        }
    }
    return gone;
}

} // namespace

int WINAPI wWinMain(HINSTANCE hInst, HINSTANCE, PWSTR, int) {
    // 短命的辅助进程先走，不建任何窗口、不碰单实例锁：编程助手的 hook 中继（读完 stdin 发给小猫就退出）、
    // 命令行装卸 hook、「发送到」踢文件（小猫在跑就交给它；没在跑就照常启动，起来后再踢）
    const RelayCommandLine::Outcome relay = RelayCommandLine::dispatchCurrentProcess();
    if (relay.exitCode) return *relay.exitCode;
    // `CoolCat.exe ctl …`：给 AI agent 用的命令行（读写状态、换猫、出预览图）
    if (const std::optional<int> code = AgentControlWin::runCLIIfRequested()) return *code;

    // Enable best available DPI awareness (Per-Monitor V2 on Win10/11, Per-Monitor on Win8.1, System DPI on Win7)
    enableBestDpiAwareness();

    const int myVersion = versionToNumber(APP_VERSION);
    const bool forceTakeover = commandLineHasFlag(L"--takeover");   // admin relaunch
    const bool noElevate = commandLineHasFlag(L"--no-elevate");
    const wchar_t* kMutexName = L"Local\\CoolCatDesktopPetSingleInstance";

    // Single-instance guard. Re-launching the SAME version wakes the existing cat (cancels full
    // click-through and pops the menu so users never get stuck). Launching a NEWER version (e.g. a
    // freshly downloaded exe while the old one still sits in the tray or autostarts from another
    // folder) now replaces the old process instead of silently waking it — previously the old
    // version kept running and kept reporting "new version available".
    HANDLE hMutex = CreateMutexW(nullptr, FALSE, kMutexName);
    DWORD mutexErr = GetLastError();
    bool alreadyRunning = (hMutex && mutexErr == ERROR_ALREADY_EXISTS) || (!hMutex && mutexErr == ERROR_ACCESS_DENIED);
    if (alreadyRunning) {
        HWND owner = FindWindowW(TRAY_OWNER_CLASS, nullptr);
        if (!owner && forceTakeover) {
            // The instance we replace is already shutting down; give it a moment to disappear.
            for (int i = 0; i < 50 && FindWindowW(OVERLAY_CLASS, nullptr); ++i) Sleep(100);
        } else if (!owner) {
            if (hMutex) CloseHandle(hMutex);
            return 0;
        }
        if (owner) {
            int runningVersion = (int)(INT_PTR)GetPropW(owner, VERSION_PROP);
            bool replace = forceTakeover || runningVersion < myVersion;
            if (!replace || !shutDownRunningInstance(owner, 6000)) {
                PostMessageW(owner, WM_WAKE_EXISTING, 0, 0);
                if (hMutex) CloseHandle(hMutex);
                return 0;
            }
        }
        if (!hMutex) hMutex = CreateMutexW(nullptr, FALSE, kMutexName);
    }

    // 偏好设置存注册表（键名和 macOS 版一样）；要在任何人碰 CatSettings::shared() 之前装上
    Defaults::install(std::make_unique<RegistryDefaults>());
    // 数据目录 %APPDATA%\CoolCat（自定义猫、state.json）和 AgentControl 的平台口子：第一次用 PetLibrary 之前
    AgentControlWin::install();
    bootstrapCore();
    // 编程助手的 hook：主目录、exe 路径、命令写法；exe 换了位置就顺手把已连接的 hook 路径修好（和 macOS 一样不看开关）
    AgentHookPlatformWin::install();
    for (const CodingAgent agent : CodingAgentAllCases()) AgentHookInstaller::installer(agent).repairIfOutdated();
    KeyHabitDetector::windowsShortcuts() = true;
    PowerSourceProbe::install(readWindowsBattery);

    AppState app;
    g_app = &app;
    {
        auto engine = std::make_unique<WinInputEngine>();
        app.input = engine.get();
        InputEngine::install(std::move(engine));
    }
    app.settings.loadFromRegistry();
    app.isElevated = isCurrentProcessElevated();

    // "Always run as administrator": hand over to an elevated copy (one UAC prompt). If the user
    // declines, simply carry on non-elevated.
    if (app.settings.runAsAdmin && !app.isElevated && !noElevate) {
        if (hMutex) { CloseHandle(hMutex); hMutex = nullptr; }
        if (relaunchSelfElevated(L"--takeover --no-elevate")) {
            g_app = nullptr;
            return 0;
        }
        hMutex = CreateMutexW(nullptr, FALSE, kMutexName);
    }

    g_msgTaskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");

    Gdiplus::GdiplusStartupInput gdipInput;
    ULONG_PTR gdipToken = 0;
    Gdiplus::GdiplusStartup(&gdipToken, &gdipInput, nullptr);
    // 串门的图片（WIC）、文件对话框、拖放要 COM（STA）：建任何窗口之前
    const HRESULT oleResult = OleInitialize(nullptr);

    // Refresh auto-start exe path if user enabled auto-start and moved CoolCat.exe
    if (isAutoStartEnabled()) {
        setAutoStartEnabled(true);
    }

    // 键鼠 → 小猫；顺带：Esc 取消踢文件、在终端 / IDE 里按键算回应了 agent 的弹窗（macOS 的 engine.onKeyDown）。
    // Raw Input 在 UI 线程上处理，回调就在 UI 线程上
    app.input->onKeyDown = [&](PhysicalKey k) {
        app.physics->triggerKeyDown(k);
        // 踢之前按 Esc：不踢了，文件放回原处
        if (k == PhysicalKey::escape && app.fileKick) app.fileKick->cancel();
        // 只认在终端 / IDE 里、且没按修饰键的按键：在微信里按回车、Ctrl+1 切标签、Win+Shift+S 截图都不算回应 Claude
        if (!ForegroundApp::isClaudeHost() || commandModifierHeld()) return;
        const double now = nowSeconds();
        ClaudeActivityTracker& tracker = ClaudeActivityTracker::shared();
        switch (k) {
            case PhysicalKey::arrowUp:
            case PhysicalKey::arrowDown:
                // 用方向键挑选项后再回车，就不知道选的是"是"还是"否"了
                tracker.noteSelectionNavigation(now);
                break;
            case PhysicalKey::enter:
            case PhysicalKey::k1:
            case PhysicalKey::k2:
                tracker.acknowledgeWaiting(now, ClaudeActivityTracker::UserResponse::approve);
                break;
            case PhysicalKey::escape:
            case PhysicalKey::k3:
                tracker.acknowledgeWaiting(now, ClaudeActivityTracker::UserResponse::reject);
                // IDE 里 Esc 常用来关补全 / 退插入模式，只在终端和 Claude App 里当作打断
                if (k == PhysicalKey::escape && ForegroundApp::isTerminal()) tracker.userPressedEscape(now);
                break;
            default:
                break;
        }
    };
    app.input->onMouseClick = [&](int btn, bool down) {
        app.physics->triggerMouseClick(btn, down);
        // 右键：记下在哪儿点的，「发送到 → CoolCat 小猫踢飞」的文件从这儿蹦出来（macOS 的全局右键监听）
        if (down && btn == 1 && app.fileKick) {
            POINT cursor = {};
            GetCursorPos(&cursor);
            app.fileKick->noteContextClick(toMacScreen(cursor));
        }
        // 只有能"点按钮批准"的宿主（Claude App、VS Code 类编辑器的 Claude 面板）才把点击当作回应
        if (down && btn == 0 && ForegroundApp::hasClickablePrompt()) {
            ClaudeActivityTracker::shared().acknowledgeWaiting(nowSeconds(),
                                                               ClaudeActivityTracker::UserResponse::approve);
        }
    };

    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = wndProc;
    wc.hInstance = hInst;
    wc.lpszClassName = OVERLAY_CLASS;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    RegisterClassExW(&wc);

    // Dedicated hidden tray/menu owner window (NO WS_EX_NOACTIVATE / WS_EX_TRANSPARENT)
    WNDCLASSEXW trayWc = {};
    trayWc.cbSize = sizeof(trayWc);
    trayWc.lpfnWndProc = wndProc;
    trayWc.hInstance = hInst;
    trayWc.lpszClassName = TRAY_OWNER_CLASS;
    RegisterClassExW(&trayWc);

    app.menuOwnerHwnd = CreateWindowExW(
        WS_EX_TOOLWINDOW,
        trayWc.lpszClassName,
        L"CoolCatTray",
        WS_POPUP,
        0, 0, 0, 0,
        nullptr, nullptr, hInst, nullptr
    );
    if (app.menuOwnerHwnd) {
        SetPropW(app.menuOwnerHwnd, VERSION_PROP, (HANDLE)(INT_PTR)myVersion);
        // When elevated, UIPI would drop messages from the (non-elevated) taskbar and from a
        // re-launched CoolCat. Explicitly allow the few messages we rely on.
        const UINT allowed[] = { WM_TRAYICON, WM_WAKE_EXISTING, WM_REQUEST_QUIT };
        for (UINT m : allowed) ChangeWindowMessageFilterEx(app.menuOwnerHwnd, m, MSGFLT_ALLOW, nullptr);
        if (g_msgTaskbarCreated) ChangeWindowMessageFilterEx(app.menuOwnerHwnd, g_msgTaskbarCreated, MSGFLT_ALLOW, nullptr);
    }

    int initW = (int)std::round(CatPhysics::canvasSize.width * app.settings.scale);
    int initH = (int)std::round(CatPhysics::canvasSize.height * app.settings.scale);
    int initX = 0, initY = 0;
    if (app.settings.posX != -99999 && app.settings.posY != -99999) {
        initX = app.settings.posX; initY = app.settings.posY;
    } else {
        computeDefaultOrigin(initW, initH, initX, initY);
    }

    DWORD exStyle = WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT
                  | (app.settings.alwaysOnTop ? WS_EX_TOPMOST : 0);

    app.hwnd = CreateWindowExW(
        exStyle,
        wc.lpszClassName,
        L"CoolCat",
        WS_POPUP,
        initX, initY, initW, initH,
        nullptr, nullptr, hInst, nullptr
    );
    if (!app.hwnd) {
        if (app.menuOwnerHwnd) DestroyWindow(app.menuOwnerHwnd);
        Gdiplus::GdiplusShutdown(gdipToken);
        if (SUCCEEDED(oleResult)) OleUninitialize();
        if (hMutex) CloseHandle(hMutex);
        return 1;
    }

    applyWindowScaleAndPosition(app, false);
    app.input->registerRawInput(app.hwnd);
    registerTrayIcon(app);

    // Win+L / fast-user-switch notifications (see recoverAfterSystemEvent)
    app.sessionNotifyRegistered = WTSRegisterSessionNotification(app.hwnd, NOTIFY_FOR_THIS_SESSION) != FALSE;

    // 串门：登记自己、找同事（第一次监听时 Windows 防火墙可能弹窗，见 win/VisitNetwork.hpp）
    app.visits = std::make_unique<VisitCompanion>();
    setupVisits(app);
    // 第四期：番茄钟、踢飞文件（溜达的小猫每帧要用，第一帧之前接好）
    {
        std::vector<std::string> arguments;
        for (const std::wstring& arg : commandLineArgs()) arguments.push_back(wideToUtf8(arg));
        app.focus = std::make_unique<FocusCompanion>(arguments);
    }
    app.fileKick = std::make_unique<FileKickCompanion>();
    app.roamShell.connectCompanions(*app.focus, *app.fileKick);
    setupFocus(app);
    setupFileKick(app, relay.pendingKickFiles);
    // 麦克风 / 摄像头占用 → 耳麦、嘘、洗脸（读隐私设置的记录，不碰设备）
    MeetingProbeWin::install();
    MeetingMonitor::shared().onChange = [&app](const MeetingState& state) { applyMeetingState(app, state); };
    // 第五期：听歌检测 → 戴耳机 / 歌名气泡 / 频谱 / 跟着鼓点跳（探测、采集都在后台线程，结果每帧在 UI 线程上取）
    MusicWin::shared().start();
    rebindPhysics(app);
    // hook 中继、`ctl` 命令、「发送到」踢文件：别的进程经 WM_COPYDATA 发进来。
    // 命令和踢文件放到下一圈再做：在 SendMessage 的处理里不能再往外打跨进程的 COM 调用（资源管理器的选中项），也别让发送方干等
    {
        RelayReceiver& receiver = RelayReceiver::shared();
        receiver.onClaudeEvent = [](const ClaudeHookRelay::Info& info) {
            ClaudeActivityTracker::shared().handleEvent(info, mediaTime());
        };
        receiver.onControlCommand = [&app](const std::string& json) {
            MainThreadQueue::shared().post([&app, json] { handleAgentControlCommand(app, json); });
        };
        receiver.onKickFiles = [&app](const std::vector<std::string>& paths, std::optional<Pt>) {
            MainThreadQueue::shared().post([&app, paths] {
                if (app.fileKick) FileKickWin::kickSentFiles(*app.fileKick, paths);
            });
        };
        receiver.create(hInst);
    }
    suggestAgentIntegrationIfNeeded(app);
    // `--sign-demo`：启动后假装 agent 等你批准 20 秒，看小猫跑去举牌
    if (commandLineHasFlag(L"--sign-demo")) runAfter(app, 2, [&app] { app.roamShell.signDemoUntil = nowSeconds() + 20; });
    // `--focus-now`：启动后马上开始一个番茄（配合 `--focus-seconds 40` 几分钟看完一整轮）
    if (commandLineHasFlag(L"--focus-now")) {
        runAfter(app, 2, [&app] { app.focus->startFocus(FocusTimer::choices()[0]); });
    }
    if (HWND foreground = GetForegroundWindow(); foreground && !isShellChromeWindow(foreground)) {
        DWORD pid = 0;
        GetWindowThreadProcessId(foreground, &pid);
        if (pid != GetCurrentProcessId()) app.lastUserForeground = foreground;
    }
    // Foreground changes (games launching) -> re-assert topmost
    app.foregroundHook = SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, nullptr,
                                         onForegroundChanged, 0, 0, WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);

    // Global shortcut Ctrl+Alt+Shift+P to toggle full click-through anytime!
    if (app.menuOwnerHwnd) {
        RegisterHotKey(app.menuOwnerHwnd, HOTKEY_CLICKTHROUGH_ID, MOD_CONTROL | MOD_ALT | MOD_SHIFT | MOD_NOREPEAT, 'P');
        startAsyncUpdateCheck(app.menuOwnerHwnd, false, 2500);
    }

    ShowWindow(app.hwnd, SW_SHOWNOACTIVATE);
    app.lastTickTime = nowSeconds();
    tickAndRender(app);
    publishStateSnapshot(app, nowSeconds(), true);
    app.nextFrameTime = nowSeconds() + FRAME_INTERVAL;
    SetTimer(app.hwnd, TIMER_RENDER, 16, nullptr);

    // Frame loop. WM_TIMER is only generated when the queue is empty, so a 1000-8000 Hz gaming mouse
    // (one WM_INPUT per report) could starve it and freeze the cat. Here frames are driven by time:
    // drain messages for at most ~10 ms, then render if a frame is due. WM_TIMER still calls
    // renderIfDue() so the cat keeps animating inside menus / message boxes (their own modal loops).
    MSG msg = {};
    int exitCode = 0;
    bool running = true;
    while (running) {
        double now = nowSeconds();
        double waitSec = app.isVisible ? (app.nextFrameTime - now) : 0.25;
        if (waitSec > 0.0) {
            MsgWaitForMultipleObjectsEx(0, nullptr, (DWORD)(waitSec * 1000.0), QS_ALLINPUT, MWMO_INPUTAVAILABLE);
        }
        double drainUntil = nowSeconds() + 0.010;
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) {
                running = false;
                exitCode = (int)msg.wParam;
                break;
            }
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
            if (nowSeconds() > drainUntil) break;
        }
        if (!running) break;
        renderIfDue(app);
        housekeeping(app);
    }

    // 先停会从别的线程 / 别的进程打进来的：音乐的探测和采集线程、中继窗口、开会轮询；再写「已退出」的状态文件
    MusicWin::shared().stop();
    RelayReceiver::shared().destroy();
    MeetingMonitor::shared().onChange = nullptr;
    app.focus->stopTicking();
    // 踢文件移进回收站的后台线程还没做完：等它交回来（最多 1.5 秒），图标（GDI+ 位图）在下面跟着 FileKickCompanion 一起放掉
    for (const double until = nowSeconds() + 1.5; app.fileKick->isBusy() && nowSeconds() < until;) {
        MainThreadQueue::shared().drain();
        Sleep(20);
    }
    // 上面 drain 可能刚处理完一条 ctl 命令（会写一次「在跑」）：「已退出」放在它后面
    app.statePublisher.markStopped(currentAppearanceSnapshot());
    app.roamShell.disconnectCompanions();
    app.fileKick.reset();
    app.focus.reset();
    // 串门的窗口、客人带来的图（GDI+ 位图）要在 GdiplusShutdown 之前放掉；网络在这里注销登记、关套接字
    VisitImageViewer::shared().close();
    app.notebookWindow.reset();
    app.visitCompose.reset();
    app.visits.reset();
    g_app = nullptr;
    Gdiplus::GdiplusShutdown(gdipToken);
    if (SUCCEEDED(oleResult)) OleUninitialize();
    if (hMutex) CloseHandle(hMutex);
    return exitCode;
}
