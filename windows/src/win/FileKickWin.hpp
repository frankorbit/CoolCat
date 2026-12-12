#pragma once
// 踢飞文件的 Windows 部分（macOS 的 FinderBridge.swift + FileKickCompanion 里调 AppKit 的地方）：
//   · 资源管理器里选中了哪些文件：IShellWindows 找到前台那扇资源管理器（或桌面）→ IServiceProvider →
//     IShellBrowser → IShellView / IFolderView2 的选中项；桌面和图标视图下顺便用 IFolderView::GetItemPosition
//     拿到每个图标在屏幕上的位置（换成 macOS 坐标），踢的时候图标从原地蹦出来
//   · 移进回收站：IFileOperation（FOF_ALLOWUNDO + FOFX_RECYCLEONDELETE，能在回收站里「还原」），进度回调
//     PostDeleteItem 给出每个文件在回收站里的位置（$Rxxxxx），按 Esc 取消时就从那里搬回原处（顺手删掉配对的 $Ixxxxx）
//   · 图标：IShellItemImageFactory（缩略图缓存里有就用缩略图，否则用类型图标）→ GDI+ Bitmap → CanvasImage
//     （和 VisitLetterImage 一样：handle 里握着 std::shared_ptr<Gdiplus::Bitmap>）
//   · 右键菜单（macOS 的 Finder 服务「CoolCat 小猫踢飞（移到废纸篓）」）：HKCU\Software\Classes\AllFilesystemObjects\shell
//     下注册一个经典动词，运行 `CoolCat.exe --kick-file "<路径>"`。Win10 直接出现在右键菜单里；Win11 的新菜单只收
//     带包身份（MSIX）的 IExplorerCommand，经典动词在「显示更多选项」（Shift+右键直接是旧菜单）里。
//     多选时资源管理器每个文件起一个进程：小猫在跑时 RelayCommandLine 用 WM_COPYDATA 交给它，main 攒一小会儿一起踢；
//     没在跑就由第一个进程启动、其余的等它起来再转交
//   · 「发送到」里也能放一个「CoolCat 小猫踢飞.lnk」（设置里开关），一次把选中的文件都拼在参数后面
//   · 后台线程：移进回收站放到后台线程（网络盘可能要一会儿），做完了把回调放进 MainThreadQueue，
//     main 的渲染定时器每帧 drain() 一次
//
// COM：主线程要先 CoInitializeEx(COINIT_APARTMENTTHREADED)（或 OleInitialize）；后台线程自己初始化 MTA。
// 链接：ole32 oleaut32 uuid shell32 gdiplus
#include <winsock2.h>
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <exdisp.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <shellapi.h>
#include <knownfolders.h>
#include <cstring>
#include <cwctype>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>
#include "../core/FileKickCompanion.hpp"
#include "ClaudeRelayWin.hpp"
// WindowList.hpp 里的 #pragma comment(lib, …) 是 MSVC 的写法，mingw 会报 -Wunknown-pragmas
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunknown-pragmas"
#endif
#include "WindowList.hpp"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif
#include "WinInputEngine.hpp"

namespace coolcat {

// MARK: - 主线程队列

/// 后台线程做完的事交回 UI 线程：post 进来，main 的渲染定时器（16ms）每帧 drain() 一次
class MainThreadQueue {
public:
    static MainThreadQueue& shared() {
        static MainThreadQueue queue;
        return queue;
    }

    void post(std::function<void()> work) {
        std::lock_guard<std::mutex> lock(mutex_);
        pending_.push_back(std::move(work));
    }

    void drain() {
        std::deque<std::function<void()>> ready;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            ready.swap(pending_);
        }
        for (auto& work : ready) {
            if (work) work();
        }
    }

private:
    std::mutex mutex_;
    std::deque<std::function<void()>> pending_;
};

namespace filekickwin_detail {

/// COM 指针的最小 RAII（不引 ATL / WRL）
template <typename T>
class ComPtr {
public:
    ComPtr() = default;
    ~ComPtr() { reset(); }
    ComPtr(const ComPtr&) = delete;
    ComPtr& operator=(const ComPtr&) = delete;
    T* get() const { return ptr_; }
    T* operator->() const { return ptr_; }
    T** put() {
        reset();
        return &ptr_;
    }
    void** putVoid() { return reinterpret_cast<void**>(put()); }
    explicit operator bool() const { return ptr_ != nullptr; }
    void reset() {
        if (ptr_) ptr_->Release();
        ptr_ = nullptr;
    }

private:
    T* ptr_ = nullptr;
};

// 本地定义这两个 GUID，不依赖 libuuid 里有没有
inline const GUID& sidTopLevelBrowser() {
    static const GUID id = {0x4c96be40, 0x915c, 0x11cf, {0x99, 0xd3, 0x00, 0xaa, 0x00, 0x4a, 0xe8, 0x37}};
    return id;
}
inline const CLSID& clsidShellWindows() {
    static const CLSID id = {0x9ba05972, 0xf6a8, 0x11cf, {0xa4, 0x42, 0x00, 0xa0, 0xc9, 0x0a, 0x8f, 0x39}};
    return id;
}

using relaywin_detail::narrow;
using relaywin_detail::widen;

inline std::string displayName(IShellItem* item, SIGDN form) {
    PWSTR raw = nullptr;
    std::string out;
    if (item && SUCCEEDED(item->GetDisplayName(form, &raw)) && raw) out = narrow(raw);
    if (raw) CoTaskMemFree(raw);
    return out;
}

inline std::wstring lowerW(std::wstring s) {
    for (wchar_t& c : s) c = static_cast<wchar_t>(towlower(c));
    return s;
}

}  // namespace filekickwin_detail

// MARK: - FileKickWin

struct FileKickWin {
    /// 「发送到」里的快捷方式名
    static constexpr const wchar_t* sendToName = L"CoolCat 小猫踢飞.lnk";

    /// 资源管理器里选中的文件，和（桌面 / 图标视图下）每个图标在屏幕上的中心（macOS 坐标）
    struct Selection {
        std::vector<std::string> paths;
        std::vector<std::optional<Pt>> spots;
    };

    /// 装到 FileKickCompanion 上（main 在 setupFileKick 里调一次）
    static void install(FileKickCompanion& companion) {
        FileKickPlatform& p = companion.platform;
        p.thumbnails = [](const std::vector<std::string>& paths, float size,
                          std::function<void(FileKickPlatform::Icons)> completion) {
            FileKickPlatform::Icons icons;
            for (const std::string& path : paths) icons.push_back(icon(path, size));
            completion(std::move(icons));
        };
        p.runInBackground = [](std::function<void()> work, std::function<void()> done) {
            std::thread([work = std::move(work), done = std::move(done)]() mutable {
                const HRESULT com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
                work();
                if (SUCCEEDED(com)) CoUninitialize();
                MainThreadQueue::shared().post(std::move(done));
            }).detach();
        };
        p.trash = [](const std::vector<std::string>& paths) { return trash(paths); };
        p.trashItem = [](const std::string& path, std::optional<std::string>& inTrash, std::string& error) {
            return trashItem(path, inTrash, error);
        };
        p.restore = [](const std::string& inTrash, const std::string& original) { return restore(inTrash, original); };
        p.screens = [] { return WindowList::screens(); };
        p.mouseLocation = [] {
            POINT cursor{};
            GetCursorPos(&cursor);
            return toMacScreen(cursor);
        };
        p.rulesEnvironment = [] { return rulesEnvironment(); };
    }

    /// 菜单「踢资源管理器里选中的文件」：拿前台资源管理器（或桌面）的选中项交给 companion
    static void kickExplorerSelection(FileKickCompanion& companion) {
        const Selection selection = selectedFiles();
        rememberSpots(selection);
        companion.kickFiles(selection.paths);
    }

    /// 「发送到 → CoolCat 小猫踢飞」（RelayReceiver::onKickFiles，或者启动时带着 --kick-file）：
    /// 前台多半还是那扇资源管理器，顺手问一下这些文件的图标在哪，好让它们从原地蹦出来
    static void kickSentFiles(FileKickCompanion& companion, const std::vector<std::string>& paths) {
        const Selection selection = selectedFiles();
        Selection matched;
        for (size_t i = 0; i < selection.paths.size(); ++i) {
            const std::wstring key = filekickwin_detail::lowerW(filekickwin_detail::widen(selection.paths[i]));
            for (const std::string& path : paths) {
                if (filekickwin_detail::lowerW(filekickwin_detail::widen(path)) == key) {
                    matched.paths.push_back(selection.paths[i]);
                    matched.spots.push_back(selection.spots[i]);
                }
            }
        }
        rememberSpots(matched);
        companion.kickFiles(paths);
    }

    // MARK: 选中的文件

    /// 前台那扇资源管理器窗口里选中的文件；前台是桌面（Progman / WorkerW）就取桌面上选中的
    static Selection selectedFiles(HWND foreground = GetForegroundWindow()) {
        using namespace filekickwin_detail;
        Selection out;
        ComPtr<IShellWindows> windows;
        if (FAILED(CoCreateInstance(clsidShellWindows(), nullptr, CLSCTX_ALL, __uuidof(IShellWindows),
                                    windows.putVoid()))) {
            return out;
        }
        const HWND root = foreground ? GetAncestor(foreground, GA_ROOT) : nullptr;
        wchar_t cls[64] = {};
        if (root) GetClassNameW(root, cls, 63);
        const bool desktop = wcscmp(cls, L"Progman") == 0 || wcscmp(cls, L"WorkerW") == 0;

        ComPtr<IDispatch> dispatch;
        if (desktop) {
            VARIANT empty;
            VariantInit(&empty);
            long hwnd = 0;
            if (windows->FindWindowSW(&empty, &empty, SWC_DESKTOP, &hwnd, SWFO_NEEDDISPATCH, dispatch.put()) != S_OK) {
                return out;
            }
        } else {
            long count = 0;
            windows->get_Count(&count);
            for (long i = 0; i < count && !dispatch; ++i) {
                VARIANT index;
                VariantInit(&index);
                index.vt = VT_I4;
                index.lVal = i;
                ComPtr<IDispatch> candidate;
                if (FAILED(windows->Item(index, candidate.put())) || !candidate) continue;
                ComPtr<IWebBrowserApp> browser;
                if (FAILED(candidate->QueryInterface(__uuidof(IWebBrowserApp), browser.putVoid()))) continue;
                SHANDLE_PTR handle = 0;
                if (FAILED(browser->get_HWND(&handle))) continue;
                if (reinterpret_cast<HWND>(handle) == root) {
                    candidate->QueryInterface(__uuidof(IDispatch), dispatch.putVoid());
                }
            }
            if (!dispatch) return out;
        }

        ComPtr<IServiceProvider> provider;
        if (FAILED(dispatch->QueryInterface(__uuidof(IServiceProvider), provider.putVoid()))) return out;
        ComPtr<IShellBrowser> browser;
        if (FAILED(provider->QueryService(sidTopLevelBrowser(), __uuidof(IShellBrowser), browser.putVoid()))) return out;
        ComPtr<IShellView> view;
        if (FAILED(browser->QueryActiveShellView(view.put())) || !view) return out;
        ComPtr<IFolderView2> folderView;
        if (FAILED(view->QueryInterface(__uuidof(IFolderView2), folderView.putVoid()))) return out;
        ComPtr<IShellItemArray> items;
        if (FAILED(folderView->GetSelection(FALSE, items.put())) || !items) return out;

        // 图标位置只在桌面和图标类视图里有意义（详细信息 / 列表视图的位置是行，蹦出来会很怪）
        FOLDERVIEWMODE mode = FVM_AUTO;
        int iconSize = 48;
        folderView->GetViewModeAndIconSize(&mode, &iconSize);
        const bool positions =
            desktop || mode == FVM_ICON || mode == FVM_SMALLICON || mode == FVM_THUMBNAIL || mode == FVM_TILE;
        HWND viewWindow = nullptr;
        view->GetWindow(&viewWindow);
        // 位置是相对视图里那个列表控件（桌面：SysListView32；资源管理器：DirectUIHWND）的客户区
        HWND listWindow = viewWindow ? FindWindowExW(viewWindow, nullptr, nullptr, nullptr) : nullptr;
        if (!listWindow) listWindow = viewWindow;
        POINT spacing{iconSize, iconSize};
        folderView->GetSpacing(&spacing);

        DWORD count = 0;
        items->GetCount(&count);
        for (DWORD i = 0; i < count; ++i) {
            ComPtr<IShellItem> item;
            if (FAILED(items->GetItemAt(i, item.put()))) continue;
            const std::string path = displayName(item.get(), SIGDN_FILESYSPATH);
            if (path.empty()) continue;  // 不是磁盘上的文件（控制面板、回收站里的项目……）
            std::optional<Pt> spot;
            if (positions && listWindow) {
                PIDLIST_ABSOLUTE absolute = nullptr;
                if (SUCCEEDED(SHGetIDListFromObject(item.get(), &absolute)) && absolute) {
                    POINT position{};
                    if (SUCCEEDED(folderView->GetItemPosition(ILFindLastID(absolute), &position))) {
                        // GetItemPosition 是格子的左上角：图标在格子里横向居中
                        POINT center{position.x + spacing.x / 2, position.y + iconSize / 2 + 2};
                        ClientToScreen(listWindow, &center);
                        spot = toMacScreen(center);
                    }
                    CoTaskMemFree(absolute);
                }
            }
            out.paths.push_back(path);
            out.spots.push_back(spot);
        }
        return out;
    }

    // MARK: 回收站

    /// FinderBridge.trash：一次移进回收站（能还原），桌面图标位置用 kickExplorerSelection 时记下的
    static FinderBridgeTrash::Outcome trash(const std::vector<std::string>& paths) {
        using namespace filekickwin_detail;
        FinderBridgeTrash::Outcome outcome;
        outcome.items.resize(paths.size());
        ComPtr<IFileOperation> operation;
        if (FAILED(CoCreateInstance(__uuidof(FileOperation), nullptr, CLSCTX_ALL, __uuidof(IFileOperation),
                                    operation.putVoid()))) {
            outcome.failure = FinderBridgeTrash::Failure::failed;
            return outcome;
        }
        operation->SetOperationFlags(FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI |
                                     FOFX_RECYCLEONDELETE | FOFX_NOCOPYHOOKS);
        ProgressSink* sink = new ProgressSink();
        DWORD cookie = 0;
        operation->Advise(sink, &cookie);
        bool queued = false;
        for (const std::string& path : paths) {
            ComPtr<IShellItem> item;
            if (FAILED(SHCreateItemFromParsingName(widen(path).c_str(), nullptr, __uuidof(IShellItem),
                                                   item.putVoid()))) {
                continue;
            }
            if (SUCCEEDED(operation->DeleteItem(item.get(), nullptr))) queued = true;
        }
        if (queued) operation->PerformOperations();
        operation->Unadvise(cookie);
        const std::unordered_map<std::wstring, std::string> recycled = sink->recycled;
        sink->Release();

        const std::unordered_map<std::wstring, Pt> spots = takeSpots();
        for (size_t i = 0; i < paths.size(); ++i) {
            const std::wstring key = lowerW(widen(paths[i]));
            auto found = recycled.find(key);
            if (found == recycled.end()) continue;
            FinderBridgeTrash::Trashed& result = outcome.items[i];
            result.trashed = true;
            if (!found->second.empty()) result.inTrash = found->second;
            if (auto spot = spots.find(key); spot != spots.end()) result.desktopSpot = spot->second;
        }
        return outcome;
    }

    /// FileManager.trashItem：一个文件单独移进回收站（SHFileOperation，拿不到回收站里的位置）
    static bool trashItem(const std::string& path, std::optional<std::string>& inTrash, std::string& error) {
        std::wstring from = filekickwin_detail::widen(path);
        from.push_back(L'\0');  // 双 0 结尾
        SHFILEOPSTRUCTW op{};
        op.wFunc = FO_DELETE;
        op.pFrom = from.c_str();
        op.fFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI;
        const int code = SHFileOperationW(&op);
        if (code != 0 || op.fAnyOperationsAborted) {
            error = "错误代码 " + std::to_string(code);
            return false;
        }
        inTrash.reset();
        return true;
    }

    /// 从回收站放回原处：把 $Rxxxxx 搬回去，删掉配对的 $Ixxxxx（不然回收站里会留一条找不到文件的记录）
    static bool restore(const std::string& inTrash, const std::string& original) {
        const std::wstring from = filekickwin_detail::widen(inTrash);
        const std::wstring to = filekickwin_detail::widen(original);
        if (!MoveFileExW(from.c_str(), to.c_str(), MOVEFILE_COPY_ALLOWED)) return false;
        const size_t slash = from.find_last_of(L"\\/");
        const std::wstring name = slash == std::wstring::npos ? from : from.substr(slash + 1);
        if (name.size() > 2 && name[0] == L'$' && (name[1] == L'R' || name[1] == L'r')) {
            std::wstring info = from.substr(0, slash + 1) + L"$I" + name.substr(2);
            DeleteFileW(info.c_str());
        }
        SHChangeNotify(SHCNE_CREATE, SHCNF_PATHW | SHCNF_FLUSHNOWAIT, to.c_str(), nullptr);
        return true;
    }

    // MARK: 图标

    /// 和资源管理器里一样的图：缩略图缓存里有就用缩略图，否则用类型图标（不现生成缩略图，免得卡住 UI 线程）
    static std::optional<CanvasImage> icon(const std::string& path, float size) {
        using namespace filekickwin_detail;
        ComPtr<IShellItemImageFactory> factory;
        if (FAILED(SHCreateItemFromParsingName(widen(path).c_str(), nullptr, __uuidof(IShellItemImageFactory),
                                               factory.putVoid()))) {
            return std::nullopt;
        }
        const int pixels = std::max(16, static_cast<int>(std::lround(size)));
        const SIZE wanted{pixels, pixels};
        HBITMAP bitmap = nullptr;
        if (FAILED(factory->GetImage(wanted, SIIGBF_BIGGERSIZEOK | SIIGBF_INCACHEONLY, &bitmap)) || !bitmap) {
            if (FAILED(factory->GetImage(wanted, SIIGBF_BIGGERSIZEOK | SIIGBF_ICONONLY, &bitmap)) || !bitmap) {
                return std::nullopt;
            }
        }
        std::optional<CanvasImage> image = imageFromHBITMAP(bitmap);
        DeleteObject(bitmap);
        return image;
    }

    /// 32 位 DIB（带预乘透明度，可能自下而上）→ GDI+ PARGB 位图
    static std::optional<CanvasImage> imageFromHBITMAP(HBITMAP bitmap) {
        DIBSECTION dib{};
        if (GetObjectW(bitmap, sizeof(dib), &dib) != sizeof(dib) || dib.dsBm.bmBitsPixel != 32 || !dib.dsBm.bmBits) {
            return std::nullopt;
        }
        const int width = dib.dsBm.bmWidth;
        const int height = std::abs(dib.dsBm.bmHeight);
        const bool bottomUp = dib.dsBmih.biHeight > 0;
        auto out = std::make_shared<Gdiplus::Bitmap>(width, height, PixelFormat32bppPARGB);
        if (out->GetLastStatus() != Gdiplus::Ok) return std::nullopt;
        Gdiplus::BitmapData data{};
        Gdiplus::Rect rect(0, 0, width, height);
        if (out->LockBits(&rect, Gdiplus::ImageLockModeWrite, PixelFormat32bppPARGB, &data) != Gdiplus::Ok) {
            return std::nullopt;
        }
        const auto* src = static_cast<const unsigned char*>(dib.dsBm.bmBits);
        for (int y = 0; y < height; ++y) {
            const int srcRow = bottomUp ? height - 1 - y : y;
            memcpy(static_cast<unsigned char*>(data.Scan0) + static_cast<ptrdiff_t>(y) * data.Stride,
                   src + static_cast<ptrdiff_t>(srcRow) * dib.dsBm.bmWidthBytes, static_cast<size_t>(width) * 4);
        }
        out->UnlockBits(&data);
        CanvasImage image;
        image.width = width;
        image.height = height;
        image.handle = std::shared_ptr<const void>(out, out.get());
        return image;
    }

    // MARK: 规则

    /// FileKickRules 要的：主目录、CoolCat.exe、系统目录、文件在不在、资源管理器里显示的名字
    static FileKickRules::Environment rulesEnvironment() {
        using relaywin_detail::knownFolder;
        using relaywin_detail::narrow;
        FileKickRules::Environment env;
        env.style = FileKickRules::Style::windows;
        env.home = narrow(knownFolder(FOLDERID_Profile));
        env.app = narrow(relaywin_detail::modulePath());
        for (const KNOWNFOLDERID* id : {&FOLDERID_Windows, &FOLDERID_ProgramFiles, &FOLDERID_ProgramFilesX86,
                                        &FOLDERID_ProgramData, &FOLDERID_UserProfiles, &FOLDERID_Public}) {
            const std::wstring path = knownFolder(*id);
            if (!path.empty()) env.windowsSystemPaths.push_back(narrow(path));
        }
        env.fileExists = [](const std::string& path) {
            return GetFileAttributesW(relaywin_detail::widen(path).c_str()) != INVALID_FILE_ATTRIBUTES;
        };
        env.displayName = [](const std::string& path) {
            SHFILEINFOW info{};
            if (SHGetFileInfoW(relaywin_detail::widen(path).c_str(), 0, &info, sizeof(info), SHGFI_DISPLAYNAME)) {
                return narrow(info.szDisplayName);
            }
            const size_t slash = path.find_last_of("\\/");
            return slash == std::string::npos ? path : path.substr(slash + 1);
        };
        return env;
    }

    // MARK: 右键菜单

    /// 右键菜单项的注册表位置（只装在当前用户下，不用管理员）
    static constexpr const wchar_t* contextMenuKey = L"Software\\Classes\\AllFilesystemObjects\\shell\\CoolCat.KickFile";
    /// 和 macOS Finder 服务的菜单名一样，只把「废纸篓」换成「回收站」
    static constexpr const wchar_t* contextMenuTitle = L"CoolCat 小猫踢飞（移到回收站）";
    /// 右键菜单项开没开（Windows 专有的偏好，没设过算开）
    static constexpr const char* contextMenuEnabledKey = "CoolCat.FileKick.ContextMenu";

    static bool isContextMenuInstalled() {
        HKEY key = nullptr;
        if (RegOpenKeyExW(HKEY_CURRENT_USER, contextMenuKey, 0, KEY_READ, &key) != ERROR_SUCCESS) return false;
        RegCloseKey(key);
        return true;
    }

    /// 装上（或把 exe 路径改成现在的）：MUIVerb 是菜单名，Icon 用小猫图标，
    /// MultiSelectModel=Player 让多选超过 15 个时菜单项也在（每个文件起一个进程，main 那边攒着一起踢）
    static bool installContextMenu() {
        const std::wstring exe = relaywin_detail::modulePath();
        if (exe.empty()) return false;
        const std::wstring icon = L"\"" + exe + L"\",0";
        const std::wstring command =
            L"\"" + exe + L"\" " + std::wstring(RelayCommandLine::kickFileArgument) + L" \"%1\"";
        // 已经是这个 exe 就不动：每次启动都写一遍、发 SHCNE_ASSOCCHANGED 会让桌面图标刷一下
        if (readCommand() == command) return true;
        HKEY verb = nullptr;
        if (RegCreateKeyExW(HKEY_CURRENT_USER, contextMenuKey, 0, nullptr, 0, KEY_WRITE, nullptr, &verb, nullptr) !=
            ERROR_SUCCESS) {
            return false;
        }
        bool ok = setString(verb, L"MUIVerb", contextMenuTitle) && setString(verb, L"Icon", icon) &&
                  setString(verb, L"MultiSelectModel", L"Player");
        HKEY cmd = nullptr;
        if (ok && RegCreateKeyExW(verb, L"command", 0, nullptr, 0, KEY_WRITE, nullptr, &cmd, nullptr) == ERROR_SUCCESS) {
            ok = setString(cmd, nullptr, command);
            RegCloseKey(cmd);
        } else {
            ok = false;
        }
        RegCloseKey(verb);
        // 让资源管理器重新读右键菜单（不然要等它自己刷新）
        if (ok) SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
        return ok;
    }

    static bool removeContextMenu() {
        const LSTATUS status = RegDeleteTreeW(HKEY_CURRENT_USER, contextMenuKey);
        if (status == ERROR_SUCCESS) SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
        return status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND;
    }

    // MARK: 「发送到」快捷方式

    static std::wstring sendToShortcutPath() {
        const std::wstring folder = relaywin_detail::knownFolder(FOLDERID_SendTo);
        return folder.empty() ? std::wstring() : folder + L"\\" + sendToName;
    }

    static bool isSendToShortcutInstalled() {
        const std::wstring path = sendToShortcutPath();
        return !path.empty() && GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES;
    }

    /// 在「发送到」里放「CoolCat 小猫踢飞」：目标 CoolCat.exe，参数 --kick-file（资源管理器会把选中的文件拼在后面）
    static bool installSendToShortcut() {
        using namespace filekickwin_detail;
        const std::wstring path = sendToShortcutPath();
        if (path.empty()) return false;
        ComPtr<IShellLinkW> link;
        if (FAILED(CoCreateInstance(__uuidof(ShellLink), nullptr, CLSCTX_INPROC_SERVER, __uuidof(IShellLinkW),
                                    link.putVoid()))) {
            return false;
        }
        const std::wstring exe = relaywin_detail::modulePath();
        link->SetPath(exe.c_str());
        link->SetArguments(RelayCommandLine::kickFileArgument);
        link->SetIconLocation(exe.c_str(), 0);
        link->SetDescription(L"让 CoolCat 小猫把选中的文件踢进回收站（能还原）");
        ComPtr<IPersistFile> file;
        if (FAILED(link->QueryInterface(__uuidof(IPersistFile), file.putVoid()))) return false;
        return SUCCEEDED(file->Save(path.c_str(), TRUE));
    }

    static bool removeSendToShortcut() {
        const std::wstring path = sendToShortcutPath();
        return !path.empty() && (DeleteFileW(path.c_str()) || GetLastError() == ERROR_FILE_NOT_FOUND);
    }

private:
    /// 右键菜单项现在登记的命令行（没装时空串）
    static std::wstring readCommand() {
        const std::wstring path = std::wstring(contextMenuKey) + L"\\command";
        wchar_t buffer[2048] = {};
        DWORD size = sizeof(buffer) - sizeof(wchar_t);
        if (RegGetValueW(HKEY_CURRENT_USER, path.c_str(), nullptr, RRF_RT_REG_SZ, nullptr, buffer, &size) !=
            ERROR_SUCCESS) {
            return {};
        }
        return buffer;
    }

    /// name 为空：写默认值
    static bool setString(HKEY key, const wchar_t* name, const std::wstring& value) {
        return RegSetValueExW(key, name, 0, REG_SZ, reinterpret_cast<const BYTE*>(value.c_str()),
                              static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t))) == ERROR_SUCCESS;
    }

    /// IFileOperation 的进度回调：只关心每个文件删完后在回收站里的位置
    class ProgressSink final : public IFileOperationProgressSink {
    public:
        /// 原路径（小写）→ 回收站里的路径（拿不到时空串，但也算删成了）
        std::unordered_map<std::wstring, std::string> recycled;

        IFACEMETHODIMP QueryInterface(REFIID riid, void** out) override {
            if (riid == __uuidof(IUnknown) || riid == __uuidof(IFileOperationProgressSink)) {
                *out = static_cast<IFileOperationProgressSink*>(this);
                AddRef();
                return S_OK;
            }
            *out = nullptr;
            return E_NOINTERFACE;
        }
        IFACEMETHODIMP_(ULONG) AddRef() override { return static_cast<ULONG>(InterlockedIncrement(&refs_)); }
        IFACEMETHODIMP_(ULONG) Release() override {
            const LONG left = InterlockedDecrement(&refs_);
            if (left == 0) delete this;
            return static_cast<ULONG>(left);
        }

        IFACEMETHODIMP PostDeleteItem(DWORD, IShellItem* item, HRESULT result, IShellItem* newlyCreated) override {
            if (FAILED(result) || !item) return S_OK;
            const std::string original = filekickwin_detail::displayName(item, SIGDN_FILESYSPATH);
            const std::string inBin =
                newlyCreated ? filekickwin_detail::displayName(newlyCreated, SIGDN_FILESYSPATH) : std::string();
            if (!original.empty()) recycled[filekickwin_detail::lowerW(filekickwin_detail::widen(original))] = inBin;
            return S_OK;
        }

        IFACEMETHODIMP StartOperations() override { return S_OK; }
        IFACEMETHODIMP FinishOperations(HRESULT) override { return S_OK; }
        IFACEMETHODIMP PreRenameItem(DWORD, IShellItem*, LPCWSTR) override { return S_OK; }
        IFACEMETHODIMP PostRenameItem(DWORD, IShellItem*, LPCWSTR, HRESULT, IShellItem*) override { return S_OK; }
        IFACEMETHODIMP PreMoveItem(DWORD, IShellItem*, IShellItem*, LPCWSTR) override { return S_OK; }
        IFACEMETHODIMP PostMoveItem(DWORD, IShellItem*, IShellItem*, LPCWSTR, HRESULT, IShellItem*) override {
            return S_OK;
        }
        IFACEMETHODIMP PreCopyItem(DWORD, IShellItem*, IShellItem*, LPCWSTR) override { return S_OK; }
        IFACEMETHODIMP PostCopyItem(DWORD, IShellItem*, IShellItem*, LPCWSTR, HRESULT, IShellItem*) override {
            return S_OK;
        }
        IFACEMETHODIMP PreDeleteItem(DWORD, IShellItem*) override { return S_OK; }
        IFACEMETHODIMP PreNewItem(DWORD, IShellItem*, LPCWSTR) override { return S_OK; }
        IFACEMETHODIMP PostNewItem(DWORD, IShellItem*, LPCWSTR, LPCWSTR, DWORD, HRESULT, IShellItem*) override {
            return S_OK;
        }
        IFACEMETHODIMP UpdateProgress(UINT, UINT) override { return S_OK; }
        IFACEMETHODIMP ResetTimer() override { return S_OK; }
        IFACEMETHODIMP PauseTimer() override { return S_OK; }
        IFACEMETHODIMP ResumeTimer() override { return S_OK; }

    private:
        LONG refs_ = 1;
    };

    /// 选中时记下的桌面图标位置（原路径小写 → 屏幕坐标），移进回收站时取走
    static std::mutex& spotsMutex() {
        static std::mutex m;
        return m;
    }
    static std::unordered_map<std::wstring, Pt>& spotsSlot() {
        static std::unordered_map<std::wstring, Pt> spots;
        return spots;
    }

    static void rememberSpots(const Selection& selection) {
        std::lock_guard<std::mutex> lock(spotsMutex());
        spotsSlot().clear();
        for (size_t i = 0; i < selection.paths.size() && i < selection.spots.size(); ++i) {
            if (selection.spots[i]) {
                spotsSlot()[filekickwin_detail::lowerW(filekickwin_detail::widen(selection.paths[i]))] = *selection.spots[i];
            }
        }
    }

    static std::unordered_map<std::wstring, Pt> takeSpots() {
        std::lock_guard<std::mutex> lock(spotsMutex());
        std::unordered_map<std::wstring, Pt> out;
        out.swap(spotsSlot());
        return out;
    }
};

}  // namespace coolcat
