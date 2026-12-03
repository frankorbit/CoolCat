#pragma once
// 短命的中继进程 → 常驻小猫：Windows 上替代 macOS 的 DistributedNotificationCenter。
//
// 传输方式：WM_COPYDATA 发给小猫的「只收消息」窗口（message-only，类名 CoolCat.RelayWindow）。
//   · 为什么不用命名管道：hook 进程每个事件都起一次、发一条就退，SendMessageTimeout 一次调用同步送达，
//     不用在小猫里另开线程守管道；消息在小猫的 UI 线程上处理，正好和 macOS 在主线程处理一样
//   · 找窗口：FindWindowExW(HWND_MESSAGE, …, 类名)。小猫没在跑就找不到，什么也不发（和 macOS「广播无人接收」一样）
//   · 小猫以管理员身份运行时，普通权限的 hook 进程发的 WM_COPYDATA 会被 UIPI 挡掉：接收窗口用
//     ChangeWindowMessageFilterEx 放行 WM_COPYDATA
//   · 消息体：dwData 区分种类（见 RelayMessageKind），lpData 是 UTF-8 文本（JSON / 一行一个路径），最大 1 MB
//
// 走这条路的三种消息：
//   · Claude Code / Codex / Antigravity 的 hook 事件（`CoolCat.exe --claude-hook` …，ClaudeHookRelay::Info 的 JSON）
//   · `CoolCat.exe ctl …` 给运行中小猫的命令（AgentControlMessage 的 JSON，见 AgentControlWin.hpp）
//   · 资源管理器「发送到 → CoolCat 小猫踢飞」（`CoolCat.exe --kick-file <路径>…`，见 FileKickWin.hpp）
//
// GUI 子系统的 exe 也能读写继承来的 stdin / stdout（助手用管道起 hook 进程），所以中继读 stdin、AGY 回 stdout 都照常；
// 只有从 cmd 里手敲命令时没有控制台，ConsoleIO 会挂到父进程的控制台上。
#include <winsock2.h>
#include <windows.h>
#include <shlobj.h>
#include <knownfolders.h>
#include <functional>
#include <optional>
#include <string>
#include <vector>
#include "../core/ClaudeBridge.hpp"
#include "../core/Geometry.hpp"

namespace coolcat {

namespace relaywin_detail {

inline std::wstring widen(const std::string& s) {
    if (s.empty()) return L"";
    const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    std::wstring out(static_cast<size_t>(n > 0 ? n : 0), L'\0');
    if (n > 0) MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &out[0], n);
    return out;
}

inline std::string narrow(const std::wstring& s) {
    if (s.empty()) return "";
    const int n = WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0, nullptr, nullptr);
    std::string out(static_cast<size_t>(n > 0 ? n : 0), '\0');
    if (n > 0) WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &out[0], n, nullptr, nullptr);
    return out;
}

inline std::wstring knownFolder(REFKNOWNFOLDERID id) {
    PWSTR raw = nullptr;
    std::wstring out;
    if (SUCCEEDED(SHGetKnownFolderPath(id, KF_FLAG_DEFAULT, nullptr, &raw)) && raw) out = raw;
    if (raw) CoTaskMemFree(raw);
    return out;
}

inline std::wstring modulePath() {
    std::wstring buffer(MAX_PATH, L'\0');
    while (true) {
        const DWORD n = GetModuleFileNameW(nullptr, &buffer[0], static_cast<DWORD>(buffer.size()));
        if (n == 0) return L"";
        if (n < buffer.size()) {
            buffer.resize(n);
            return buffer;
        }
        buffer.resize(buffer.size() * 2);
    }
}

}  // namespace relaywin_detail

/// WM_COPYDATA 的 dwData：哪种消息
enum class RelayMessageKind : ULONG_PTR {
    /// hook 事件：ClaudeHookRelay::encode 的 JSON
    claudeEvent = 0xC0CA7001,
    /// `ctl` 命令：AgentControlMessage 的 JSON（macOS 的 ai.today.coolcat.ctl-command）
    controlCommand = 0xC0CA7002,
    /// 踢文件：{"paths":[…],"point":[x,y]}（point 是发出时的鼠标位置，macOS 坐标）
    kickFiles = 0xC0CA7003,
};

// MARK: - 控制台

/// GUI 子系统的 exe 在命令行里用：stdout / stderr 是管道或文件就直接写 UTF-8 字节；
/// 是控制台（或者根本没有、要挂到父进程的控制台上）就用 WriteConsoleW，中文才不乱码
struct ConsoleIO {
    /// 没有继承到 stdout（从 cmd 里手敲）：挂到父进程的控制台上。注意 cmd 不等 GUI 程序结束，输出会跟在提示符后面
    static void attachParentConsoleIfNeeded() {
        const HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
        if (out != nullptr && out != INVALID_HANDLE_VALUE) return;
        if (!AttachConsole(ATTACH_PARENT_PROCESS)) return;
        const HANDLE console = CreateFileW(L"CONOUT$", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                           nullptr, OPEN_EXISTING, 0, nullptr);
        if (console == INVALID_HANDLE_VALUE) return;
        SetStdHandle(STD_OUTPUT_HANDLE, console);
        const HANDLE err = GetStdHandle(STD_ERROR_HANDLE);
        if (err == nullptr || err == INVALID_HANDLE_VALUE) SetStdHandle(STD_ERROR_HANDLE, console);
    }

    static void write(DWORD which, const std::string& utf8) {
        const HANDLE handle = GetStdHandle(which);
        if (handle == nullptr || handle == INVALID_HANDLE_VALUE || utf8.empty()) return;
        DWORD mode = 0;
        if (GetConsoleMode(handle, &mode)) {
            const std::wstring wide = relaywin_detail::widen(utf8);
            DWORD written = 0;
            WriteConsoleW(handle, wide.data(), static_cast<DWORD>(wide.size()), &written, nullptr);
            return;
        }
        size_t offset = 0;
        while (offset < utf8.size()) {
            DWORD written = 0;
            if (!WriteFile(handle, utf8.data() + offset, static_cast<DWORD>(utf8.size() - offset), &written, nullptr) ||
                written == 0) {
                return;
            }
            offset += written;
        }
    }

    static void out(const std::string& utf8) { write(STD_OUTPUT_HANDLE, utf8); }
    static void err(const std::string& utf8) { write(STD_ERROR_HANDLE, utf8); }

    /// FileHandle.standardInput.readDataToEndOfFile()：只读管道 / 文件；stdin 是控制台（有人手敲命令）时不等，返回空
    static std::string readStandardInput() {
        const HANDLE in = GetStdHandle(STD_INPUT_HANDLE);
        if (in == nullptr || in == INVALID_HANDLE_VALUE) return "";
        if (GetFileType(in) == FILE_TYPE_CHAR) return "";
        std::string data;
        char buffer[8192];
        while (data.size() < (16u << 20)) {
            DWORD got = 0;
            if (!ReadFile(in, buffer, sizeof buffer, &got, nullptr) || got == 0) break;
            data.append(buffer, got);
        }
        return data;
    }
};

// MARK: - 发送端

struct RelaySender {
    static constexpr const wchar_t* className = L"CoolCat.RelayWindow";
    /// 一条消息最大多大（防止误发巨大的东西卡住小猫的 UI 线程）
    static constexpr size_t maxPayload = 1u << 20;

    /// 运行中小猫的接收窗口；没在跑返回 nullptr
    static HWND findRunningCat() { return FindWindowExW(HWND_MESSAGE, nullptr, className, nullptr); }

    /// 发一条；小猫没在跑 / 卡死超过 2 秒返回 false（hook 不能被小猫拖住）
    static bool send(RelayMessageKind kind, const std::string& utf8) {
        if (utf8.size() > maxPayload) return false;
        const HWND target = findRunningCat();
        if (!target) return false;
        COPYDATASTRUCT data{};
        data.dwData = static_cast<ULONG_PTR>(kind);
        data.cbData = static_cast<DWORD>(utf8.size());
        data.lpData = const_cast<char*>(utf8.data());
        DWORD_PTR result = 0;
        return SendMessageTimeoutW(target, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&data),
                                   SMTO_ABORTIFHUNG | SMTO_BLOCK, 2000, &result) != 0;
    }
};

// MARK: - 接收端（小猫进程里）

/// 小猫进程里接中继消息的隐藏窗口。启动时 create() 一次；回调都在 UI 线程上调
class RelayReceiver {
public:
    std::function<void(const ClaudeHookRelay::Info&)> onClaudeEvent;
    std::function<void(const std::string& json)> onControlCommand;
    std::function<void(const std::vector<std::string>& paths, std::optional<Pt> point)> onKickFiles;

    static RelayReceiver& shared() {
        static RelayReceiver instance;
        return instance;
    }

    /// 建窗口；已经有别的小猫在收（第二个实例）时返回 false，不抢
    bool create(HINSTANCE instance) {
        if (hwnd_) return true;
        if (RelaySender::findRunningCat()) return false;
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = &RelayReceiver::windowProc;
        wc.hInstance = instance;
        wc.lpszClassName = RelaySender::className;
        RegisterClassExW(&wc);
        hwnd_ = CreateWindowExW(0, RelaySender::className, L"CoolCat Relay", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr,
                                instance, nullptr);
        if (!hwnd_) return false;
        // 小猫以管理员身份跑时，也收普通权限 hook 进程发来的 WM_COPYDATA
        ChangeWindowMessageFilterEx(hwnd_, WM_COPYDATA, MSGFLT_ALLOW, nullptr);
        return true;
    }

    void destroy() {
        if (hwnd_) DestroyWindow(hwnd_);
        hwnd_ = nullptr;
    }

    HWND hwnd() const { return hwnd_; }

    /// WM_COPYDATA 的处理（也方便 main 自己的窗口转发）
    bool handle(const COPYDATASTRUCT* data) {
        if (!data || data->cbData > RelaySender::maxPayload || (data->cbData > 0 && !data->lpData)) return false;
        const std::string text(static_cast<const char*>(data->lpData), data->cbData);
        switch (static_cast<RelayMessageKind>(data->dwData)) {
            case RelayMessageKind::claudeEvent:
                if (const std::optional<ClaudeHookRelay::Info> info = ClaudeHookRelay::decode(text)) {
                    if (onClaudeEvent) onClaudeEvent(*info);
                }
                return true;
            case RelayMessageKind::controlCommand:
                if (onControlCommand) onControlCommand(text);
                return true;
            case RelayMessageKind::kickFiles: {
                const std::optional<Json> json = Json::parse(text);
                if (!json || !json->isObject()) return true;
                std::vector<std::string> paths;
                if (const Json* list = json->find("paths"); list && list->isArray()) {
                    for (const Json& item : *list->asArray()) {
                        if (item.isString()) paths.push_back(*item.asString());
                    }
                }
                std::optional<Pt> point;
                if (const Json* p = json->find("point"); p && p->isArray() && p->size() == 2) {
                    const Json::Array& xy = *p->asArray();
                    if (xy[0].isNumber() && xy[1].isNumber()) {
                        point = Pt{static_cast<float>(*xy[0].asDouble()), static_cast<float>(*xy[1].asDouble())};
                    }
                }
                if (onKickFiles) onKickFiles(paths, point);
                return true;
            }
        }
        return false;
    }

private:
    HWND hwnd_ = nullptr;

    static LRESULT CALLBACK windowProc(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam) {
        if (message == WM_COPYDATA) {
            return shared().handle(reinterpret_cast<const COPYDATASTRUCT*>(lParam)) ? TRUE : FALSE;
        }
        return DefWindowProcW(hwnd, message, wParam, lParam);
    }
};

// MARK: - hook 安装的平台口子

struct AgentHookPlatformWin {
    /// 启动时（main 里、在用 AgentHookInstaller 之前）装一次：主目录、exe 路径、命令写法
    static void install() {
        AgentHookInstaller::Platform& p = AgentHookInstaller::platform();
        p.homeDirectory = [] {
            std::wstring home = relaywin_detail::knownFolder(FOLDERID_Profile);
            if (home.empty()) {
                wchar_t buffer[MAX_PATH] = {};
                if (GetEnvironmentVariableW(L"USERPROFILE", buffer, MAX_PATH) > 0) home = buffer;
            }
            return std::filesystem::path(home);
        };
        p.executablePath = [] { return relaywin_detail::narrow(relaywin_detail::modulePath()); };
        p.commandStyle = HookCommandStyle::windows;
        p.windowsCommandPath = [](const std::string& exe) { return commandPath(exe); };
        p.displayHome = "%USERPROFILE%";
        p.displaySeparator = '\\';
    }

    /// exe 路径在命令里的写法：目录里有空格就换成 8.3 短路径（文件名保留原样，好让 isOurCommand 认出 "CoolCat"）
    static std::string commandPath(const std::string& exe) {
        if (exe.find(' ') == std::string::npos) return exe;
        const size_t slash = exe.find_last_of("\\/");
        if (slash == std::string::npos) return exe;
        const std::wstring dir = relaywin_detail::widen(exe.substr(0, slash));
        const DWORD n = GetShortPathNameW(dir.c_str(), nullptr, 0);
        if (n == 0) return exe;
        std::wstring shortDir(n, L'\0');
        const DWORD got = GetShortPathNameW(dir.c_str(), &shortDir[0], n);
        if (got == 0 || got >= n) return exe;
        shortDir.resize(got);
        return relaywin_detail::narrow(shortDir) + exe.substr(slash);
    }
};

// MARK: - 中继进程的入口

/// main 一开头调：命令行是 hook 中继 / 装卸 hook / 踢文件时，在这里做完返回退出码（main 直接 return，不建任何窗口）
struct RelayCommandLine {
    /// 处理结果
    struct Outcome {
        /// 有值：进程该退出了
        std::optional<int> exitCode;
        /// `--kick-file` 但小猫没在跑：照常启动，起来后把这些文件交给 FileKickCompanion::kickFiles
        std::vector<std::string> pendingKickFiles;
    };

    static constexpr const wchar_t* kickFileArgument = L"--kick-file";
    /// 小猫进程的单实例锁（main 里建）：有它说明小猫在跑或正在起来
    static constexpr const wchar_t* singleInstanceMutexName = L"Local\\CoolCatDesktopPetSingleInstance";

    /// 把要踢的文件交给在跑的小猫；它还在起来（右键多选时别的进程刚把它拉起来）就最多等 waitSeconds 秒
    static bool relayKickFiles(const std::vector<std::string>& paths, double waitSeconds) {
        for (int waited = 0; !RelaySender::findRunningCat(); waited += 100) {
            if (waited >= static_cast<int>(waitSeconds * 1000)) return false;
            Sleep(100);
        }
        Json message = Json::object();
        Json list = Json::array();
        for (const std::string& p : paths) list.append(p);
        message.set("paths", list);
        POINT cursor{};
        if (GetCursorPos(&cursor)) {
            // 和 WinInputEngine 的 toMacScreen 一样：主屏左下角为原点、y 向上
            const float primaryHeight = static_cast<float>(GetSystemMetrics(SM_CYSCREEN));
            Json point = Json::array();
            point.append(static_cast<double>(cursor.x));
            point.append(static_cast<double>(primaryHeight - static_cast<float>(cursor.y)));
            message.set("point", point);
        }
        // 让小猫进程能把自己的气泡 / 窗口带到前台
        DWORD pid = 0;
        GetWindowThreadProcessId(RelaySender::findRunningCat(), &pid);
        if (pid) AllowSetForegroundWindow(pid);
        return RelaySender::send(RelayMessageKind::kickFiles, message.dump().value_or("{}"));
    }

    static Outcome dispatch(const std::vector<std::wstring>& args) {
        using relaywin_detail::narrow;
        Outcome outcome;
        auto has = [&](const std::string& flag) {
            for (size_t i = 1; i < args.size(); ++i) {
                if (narrow(args[i]) == flag) return i;
            }
            return static_cast<size_t>(0);
        };
        // Claude Code / Codex / Antigravity hook 中继：读完 stdin 立即退出，不启动任何 UI
        for (CodingAgent agent : CodingAgentAllCases()) {
            const size_t index = has(ClaudeHookRelay::argumentFor(agent));
            if (index == 0) continue;
            std::optional<std::string> explicitEvent;
            if (agent == CodingAgent::agy && index + 1 < args.size()) explicitEvent = narrow(args[index + 1]);
            outcome.exitCode = ClaudeHookRelay::run(
                agent, explicitEvent, [] { return ConsoleIO::readStandardInput(); },
                [](const ClaudeHookRelay::Info& info) {
                    (void)RelaySender::send(RelayMessageKind::claudeEvent, ClaudeHookRelay::encode(info));
                },
                [](const std::string& text) { ConsoleIO::out(text); });
            return outcome;
        }

        // 命令行安装/卸载 hook：--install-claude-hooks / --uninstall-codex-hooks …
        for (CodingAgent agent : CodingAgentAllCases()) {
            const std::string install = std::string("--install-") + rawValue(agent) + "-hooks";
            const std::string uninstall = std::string("--uninstall-") + rawValue(agent) + "-hooks";
            const bool installing = has(install) != 0;
            if (!installing && has(uninstall) == 0) continue;
            ConsoleIO::attachParentConsoleIfNeeded();
            AgentHookPlatformWin::install();
            const AgentHookInstaller installer = AgentHookInstaller::installer(agent);
            const AgentHookInstaller::Failure failure = installing ? installer.install() : installer.uninstall();
            if (failure) {
                ConsoleIO::err(failure->errorDescription() + "\n");
                outcome.exitCode = 1;
                return outcome;
            }
            std::string events;
            for (size_t i = 0; i < installer.events.size(); ++i) events += (i ? ", " : "") + installer.events[i];
            ConsoleIO::out(installing ? "已连接 " + std::string(displayName(agent)) + "（" + installer.displayPath +
                                            "）：" + events + "\n"
                                      : "已移除 CoolCat 的 " + std::string(displayName(agent)) + " hook\n");
            outcome.exitCode = 0;
            return outcome;
        }

        // 资源管理器右键「CoolCat 小猫踢飞」（每个文件一个进程）/「发送到」（选中的文件都拼在后面）：
        // CoolCat.exe --kick-file <路径1> <路径2> …
        if (const size_t index = has(narrow(kickFileArgument)); index != 0) {
            std::vector<std::string> paths;
            for (size_t i = index + 1; i < args.size(); ++i) paths.push_back(narrow(args[i]));
            // 小猫在跑，或者单实例锁已经有人拿着（正在起来）：交给它；不然自己照常启动，起来后再踢
            bool starting = false;
            if (!RelaySender::findRunningCat()) {
                if (HANDLE lock = OpenMutexW(SYNCHRONIZE, FALSE, singleInstanceMutexName)) {
                    starting = true;
                    CloseHandle(lock);
                }
            }
            if (RelaySender::findRunningCat() || starting) {
                outcome.exitCode = relayKickFiles(paths, 15) ? 0 : 1;
                return outcome;
            }
            outcome.pendingKickFiles = paths;
        }
        return outcome;
    }

    /// 用 GetCommandLineW 拆出来的参数
    static Outcome dispatchCurrentProcess() {
        int argc = 0;
        LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
        std::vector<std::wstring> args;
        for (int i = 0; argv && i < argc; ++i) args.emplace_back(argv[i]);
        if (argv) LocalFree(argv);
        return dispatch(args);
    }
};

}  // namespace coolcat
