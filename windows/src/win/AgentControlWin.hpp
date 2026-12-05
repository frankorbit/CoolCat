#pragma once
// AgentControl 的 Windows 部分：
//   · 数据目录 %APPDATA%\CoolCat（state.json、pets\<id>.json 都在这里，JSON 和 macOS 版一样）
//   · 进程号 / 进程活没活着 / 小猫在不在跑 / 给运行中的小猫发 ctl 命令（WM_COPYDATA，见 ClaudeRelayWin.hpp）
//   · `CoolCat.exe ctl …` 命令行入口（GUI 子系统的 exe：输出走继承来的管道，或者挂到父进程的控制台）
//   · `ctl pet preview` 的出图：core 的 CustomPetPreviewRenderer 画进 GDI+ 位图，再用 GDI+ 的 PNG 编码器存盘
#include <winsock2.h>
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <shlobj.h>
#include <knownfolders.h>
#include <filesystem>
#include <memory>
#include <optional>
#include <string>
#include <vector>
#include "../core/AgentControl.hpp"
#include "../core/BuiltInPets.hpp"
#include "ClaudeRelayWin.hpp"
#include "GdiplusCanvas.hpp"
#include "CharacterSpritesWin.hpp"
#include "RegistryDefaults.hpp"

namespace coolcat {

struct AgentControlWin {
    /// %APPDATA%\CoolCat（取不到时退回 %USERPROFILE%\AppData\Roaming\CoolCat）
    static std::filesystem::path dataDirectory() {
        std::wstring appData = relaywin_detail::knownFolder(FOLDERID_RoamingAppData);
        if (appData.empty()) {
            wchar_t buffer[MAX_PATH] = {};
            if (GetEnvironmentVariableW(L"APPDATA", buffer, MAX_PATH) > 0) appData = buffer;
        }
        return std::filesystem::path(appData) / L"CoolCat";
    }

    /// 启动时（main 里、第一次用 PetLibrary::shared() 之前）装一次：数据目录 + AgentControl 的平台口子
    static void install() {
        PetLibrary::installDataDirectory(dataDirectory());
        AgentControlPlatform& p = AgentControlPlatform::shared();
        p.processID = [] { return static_cast<int>(GetCurrentProcessId()); };
        p.isProcessAlive = [](int pid) { return isProcessAlive(static_cast<DWORD>(pid)); };
        p.isAppRunning = [] {
            const HWND cat = RelaySender::findRunningCat();
            if (!cat) return false;
            DWORD owner = 0;
            GetWindowThreadProcessId(cat, &owner);
            return owner != 0 && owner != GetCurrentProcessId();
        };
        p.post = [](const std::string& json) { (void)RelaySender::send(RelayMessageKind::controlCommand, json); };
        p.renderPreview = [](const PetSpec& spec, const std::string& path, CatAccessory accessory,
                             KeyboardTheme keyboard) { return renderPreviewPNG(spec, path, accessory, keyboard); };
    }

    /// kill(pid, 0) == 0 || errno == EPERM：打得开就看退出码；没权限打开也算活着
    static bool isProcessAlive(DWORD pid) {
        if (pid == 0) return false;
        const HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
        if (!process) return GetLastError() == ERROR_ACCESS_DENIED;
        DWORD code = 0;
        const bool alive = GetExitCodeProcess(process, &code) && code == STILL_ACTIVE;
        CloseHandle(process);
        return alive;
    }

    /// main 一开头调（在 RelayCommandLine 之后）：`CoolCat.exe ctl …` / `--ctl …` 时跑完 CLI 返回退出码
    static std::optional<int> runCLIIfRequested(const std::vector<std::wstring>& args) {
        if (args.size() < 2 || (args[1] != L"ctl" && args[1] != L"--ctl")) return std::nullopt;
        ConsoleIO::attachParentConsoleIfNeeded();
        Defaults::install(std::make_unique<RegistryDefaults>());
        install();
        bootstrapForCLI();
        std::vector<std::string> rest;
        for (size_t i = 2; i < args.size(); ++i) rest.push_back(relaywin_detail::narrow(args[i]));
        AgentControlCLI::IO io;
        io.out = [](const std::string& text) { ConsoleIO::out(text); };
        io.err = [](const std::string& text) { ConsoleIO::err(text); };
        io.readStandardInput = [] { return ConsoleIO::readStandardInput(); };
        return AgentControlCLI::run(rest, io);
    }

    /// 同上，从 GetCommandLineW 拆参数
    static std::optional<int> runCLIIfRequested() {
        int argc = 0;
        LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
        std::vector<std::wstring> args;
        for (int i = 0; argv && i < argc; ++i) args.emplace_back(argv[i]);
        if (argv) LocalFree(argv);
        return runCLIIfRequested(args);
    }

    /// CustomPetPreviewRenderer.render：(360×3)×550 点、2 倍像素，存 PNG
    static std::optional<std::string> renderPreviewPNG(const PetSpec& spec, const std::string& path,
                                                       CatAccessory accessory, KeyboardTheme keyboard) {
        // GDI+ 的启动是计数的：CLI 进程里还没启动过也没关系
        Gdiplus::GdiplusStartupInput input;
        ULONG_PTR token = 0;
        if (Gdiplus::GdiplusStartup(&token, &input, nullptr) != Gdiplus::Ok) return std::string("无法启动 GDI+");
        CharacterSpritesWin::install();
        std::optional<std::string> error;
        {
            using R = CustomPetPreviewRenderer;
            Gdiplus::Bitmap bitmap(R::totalW * R::scale, R::totalH * R::scale, PixelFormat32bppPARGB);
            if (bitmap.GetLastStatus() != Gdiplus::Ok) {
                error = "无法创建离屏画布";
            } else {
                {
                    Gdiplus::Graphics graphics(&bitmap);
                    graphics.ScaleTransform(static_cast<Gdiplus::REAL>(R::scale), static_cast<Gdiplus::REAL>(R::scale));
                    GdiplusCanvas canvas(graphics);
                    R::draw(canvas, spec, accessory, keyboard);
                }
                const std::filesystem::path out = std::filesystem::u8path(path);
                std::error_code ec;
                if (out.has_parent_path()) std::filesystem::create_directories(out.parent_path(), ec);
                CLSID png{};
                if (!encoderClsid(L"image/png", png)) {
                    error = "PNG 编码失败";
                } else {
                    // .atomic：先存临时文件再换过去
                    std::filesystem::path temp = out;
                    temp += L".tmp";
                    if (bitmap.Save(temp.c_str(), &png, nullptr) != Gdiplus::Ok) {
                        error = "PNG 编码失败";
                    } else if (!MoveFileExW(temp.c_str(), out.c_str(), MOVEFILE_REPLACE_EXISTING)) {
                        DeleteFileW(temp.c_str());
                        error = "无法写入 " + path;
                    }
                }
            }
        }
        CharacterSprites::reset();
        Gdiplus::GdiplusShutdown(token);
        return error;
    }

    /// 运行中的小猫收到 ctl 命令（RelayReceiver::onControlCommand）：解开交给 AgentControlLive
    static std::optional<AgentControlMessage> decodeCommand(const std::string& json) {
        return AgentControlMessage::decode(json);
    }

private:
    /// CLI 进程里也要有内置猫（pet list / get / select 认得它们）
    static void bootstrapForCLI() {
        PetLibrary::shared().selection = PetLibrary::defaultSelection();
        PetLibrary::shared().setBuiltInTexts(builtInPetJSON());
    }

    static bool encoderClsid(const wchar_t* mime, CLSID& out) {
        UINT count = 0;
        UINT bytes = 0;
        if (Gdiplus::GetImageEncodersSize(&count, &bytes) != Gdiplus::Ok || bytes == 0) return false;
        std::vector<unsigned char> buffer(bytes);
        auto* codecs = reinterpret_cast<Gdiplus::ImageCodecInfo*>(buffer.data());
        if (Gdiplus::GetImageEncoders(count, bytes, codecs) != Gdiplus::Ok) return false;
        for (UINT i = 0; i < count; ++i) {
            if (wcscmp(codecs[i].MimeType, mime) == 0) {
                out = codecs[i].Clsid;
                return true;
            }
        }
        return false;
    }
};

}  // namespace coolcat
