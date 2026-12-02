#pragma once
// 前台是哪个程序：macOS 的 AppDelegate.frontmostIsClaudeHost / frontmostIsTerminal / frontmostHasClickablePrompt 的 Windows 版。
// macOS 比 bundle ID 的小写子串；Windows 比前台窗口所属进程的 exe 文件名（小写、去掉 .exe）。
// 短名字（cmd、wt、code……）一律整名相等才算，免得 "cmd" 撞上别的程序名里的子串；长名字照 macOS 按子串认（JetBrains 一家 idea64 / pycharm64……）。
#include <windows.h>
#include <algorithm>
#include <cwctype>
#include <string>
#include <vector>

namespace coolcat {

struct ForegroundApp {
    /// 前台窗口所属进程的 exe 名（小写、不带 .exe）；取不到（没有前台窗口、受保护进程）返回空
    static std::wstring exeName() {
        const HWND foreground = GetForegroundWindow();
        if (!foreground) return L"";
        DWORD pid = 0;
        GetWindowThreadProcessId(foreground, &pid);
        if (pid == 0) return L"";
        // 按键很密：同一个前台进程就不再开进程句柄
        static DWORD cachedPID = 0;
        static std::wstring cachedName;
        if (pid == cachedPID) return cachedName;
        std::wstring name;
        if (const HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid)) {
            wchar_t path[MAX_PATH * 2] = {};
            DWORD size = static_cast<DWORD>(sizeof(path) / sizeof(path[0]));
            if (QueryFullProcessImageNameW(process, 0, path, &size)) {
                name.assign(path, size);
                const size_t slash = name.find_last_of(L"\\/");
                if (slash != std::wstring::npos) name.erase(0, slash + 1);
                for (wchar_t& c : name) c = static_cast<wchar_t>(towlower(c));
                if (name.size() > 4 && name.compare(name.size() - 4, 4, L".exe") == 0) name.resize(name.size() - 4);
            }
            CloseHandle(process);
        }
        cachedPID = pid;
        cachedName = name;
        return name;
    }

    /// 可能运行 Claude Code / Codex / Antigravity 的宿主：终端、编辑器 / IDE、各家桌面 App
    static bool isClaudeHost() {
        const std::wstring name = exeName();
        return matches(name, terminalNames(), terminalTokens()) || matches(name, editorNames(), editorTokens()) ||
               matches(name, {}, appTokens());
    }

    /// 终端和 Claude App：Esc 在这里才算打断（IDE 里 Esc 常用来关补全、退插入模式）
    static bool isTerminal() {
        const std::wstring name = exeName();
        return matches(name, terminalNames(), terminalTokens()) || matches(name, {}, {L"claude"});
    }

    /// 能「点按钮批准」的宿主（Claude App、VS Code 类编辑器的 Claude 面板）：点一下算回应
    static bool hasClickablePrompt() {
        const std::wstring name = exeName();
        return matches(name, {L"code", L"code - insiders", L"vscodium", L"zed"}, {L"cursor", L"windsurf"}) ||
               matches(name, {}, appTokens());
    }

private:
    /// 整名相等才算的终端
    static const std::vector<std::wstring>& terminalNames() {
        static const std::vector<std::wstring> names = {L"windowsterminal", L"wt", L"openconsole", L"conhost", L"cmd",
                                                        L"powershell", L"pwsh", L"powershell_ise", L"mintty",
                                                        L"bash", L"wsl", L"hyper", L"tabby", L"warp", L"kitty"};
        return names;
    }
    /// 按子串认的终端
    static const std::vector<std::wstring>& terminalTokens() {
        static const std::vector<std::wstring> tokens = {L"wezterm", L"alacritty", L"ghostty", L"mobaxterm",
                                                         L"termius", L"fluent terminal"};
        return tokens;
    }
    static const std::vector<std::wstring>& editorNames() {
        static const std::vector<std::wstring> names = {L"code", L"code - insiders", L"vscodium", L"zed", L"devenv",
                                                        L"fleet"};
        return names;
    }
    /// JetBrains 一家（idea64、pycharm64、webstorm64、clion64、goland64、rider64、phpstorm64、rubymine64、
    /// datagrip64、studio64）+ 基于 VS Code 的几家
    static const std::vector<std::wstring>& editorTokens() {
        static const std::vector<std::wstring> tokens = {
            L"cursor", L"windsurf", L"idea64", L"pycharm", L"webstorm", L"clion",   L"goland",
            L"rider",  L"phpstorm", L"rubymine", L"datagrip", L"studio64", L"jetbrains"};
        return tokens;
    }
    /// 各家桌面 App（macOS 表里的 anthropic / claude / openai / codex / chatgpt / antigravity）
    static const std::vector<std::wstring>& appTokens() {
        static const std::vector<std::wstring> tokens = {L"claude", L"anthropic", L"openai", L"codex", L"chatgpt",
                                                         L"antigravity"};
        return tokens;
    }

    static bool matches(const std::wstring& name, const std::vector<std::wstring>& exact,
                        const std::vector<std::wstring>& tokens) {
        if (name.empty()) return false;
        if (std::find(exact.begin(), exact.end(), name) != exact.end()) return true;
        return std::any_of(tokens.begin(), tokens.end(),
                           [&](const std::wstring& token) { return name.find(token) != std::wstring::npos; });
    }
};

}  // namespace coolcat
