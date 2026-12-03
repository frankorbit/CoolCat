#pragma once
// Windows 上「屏幕上有哪些窗口、几块屏幕」：喂给公共层的 RoamSurfaceScanner（对应 macOS 的 CGWindowList / NSScreen）。
// 坐标都翻成 macOS 的约定（主屏左下角为原点、y 向上），单位是物理像素（和桌面猫窗口同一套）。
#include <windows.h>
#include <dwmapi.h>
#include <unordered_map>
#include <vector>
#include "../core/RoamScan.hpp"
#include "WinInputEngine.hpp"

#pragma comment(lib, "dwmapi.lib")

namespace coolcat {

class WindowList {
public:
    /// 别的程序的普通窗口，越靠前越在上层
    std::vector<RoamWindowInfo> visibleWindows() {
        std::vector<RoamWindowInfo> out;
        Context context{this, &out, GetCurrentProcessId()};
        EnumWindows(&WindowList::collect, reinterpret_cast<LPARAM>(&context));
        return out;
    }

    /// 最靠前的普通窗口（多半是你正在看的那扇），只在 screen 这块屏幕上找
    std::optional<RoamWindowInfo> frontmostWindow(const RoamScreen& screen) {
        for (const RoamWindowInfo& w : visibleWindows()) {
            if (w.rect.width < 120 || w.rect.height < 80) continue;
            if (screen.frame.contains({w.rect.midX(), w.rect.midY()})) return w;
        }
        return std::nullopt;
    }

    /// 窗口句柄 → 稳定的小整数（surface id = 窗口号 × 8 + 段号，句柄本身是 64 位指针，放不进 int）
    int idFor(HWND hwnd) {
        auto it = ids_.find(hwnd);
        if (it != ids_.end()) return it->second;
        const int id = nextID_++;
        ids_[hwnd] = id;
        return id;
    }

    // MARK: 屏幕

    static std::vector<RoamScreen> screens() {
        std::vector<RoamScreen> out;
        EnumDisplayMonitors(nullptr, nullptr, &WindowList::collectMonitor, reinterpret_cast<LPARAM>(&out));
        return out;
    }

    /// 某个点（macOS 坐标）所在的屏幕；不在任何屏幕上就用主屏
    static RoamScreen screenContaining(Pt macPoint) {
        const std::vector<RoamScreen> all = screens();
        for (const RoamScreen& s : all) {
            if (s.frame.contains(macPoint)) return s;
        }
        return primaryScreen();
    }

    static RoamScreen primaryScreen() {
        const POINT origin = {0, 0};
        return monitorScreen(MonitorFromPoint(origin, MONITOR_DEFAULTTOPRIMARY));
    }

    static RoamScreen monitorScreen(HMONITOR monitor) {
        MONITORINFO info = {};
        info.cbSize = sizeof(info);
        GetMonitorInfoW(monitor, &info);
        return {toMacScreen(info.rcMonitor), toMacScreen(info.rcWork)};
    }

private:
    struct Context {
        WindowList* self;
        std::vector<RoamWindowInfo>* out;
        DWORD myPID;
    };

    static BOOL CALLBACK collect(HWND hwnd, LPARAM param) {
        auto* context = reinterpret_cast<Context*>(param);
        if (!IsWindowVisible(hwnd) || IsIconic(hwnd)) return TRUE;
        DWORD pid = 0;
        GetWindowThreadProcessId(hwnd, &pid);
        if (pid == context->myPID) return TRUE;
        // 虚拟桌面上看不见的、UWP 挂起的窗口：DWM 藏起来了
        DWORD cloaked = 0;
        if (SUCCEEDED(DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked, sizeof(cloaked))) && cloaked) return TRUE;
        const LONG_PTR exStyle = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        // 工具窗口、不抢焦点的浮层（输入法候选框、通知）不算「普通窗口」（macOS 那边只看第 0 层）
        if (exStyle & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)) return TRUE;
        if (GetAncestor(hwnd, GA_ROOT) != hwnd) return TRUE;
        wchar_t cls[64] = {};
        GetClassNameW(hwnd, cls, 64);
        // 任务栏、桌面本身
        if (lstrcmpW(cls, L"Shell_TrayWnd") == 0 || lstrcmpW(cls, L"Shell_SecondaryTrayWnd") == 0 ||
            lstrcmpW(cls, L"Progman") == 0 || lstrcmpW(cls, L"WorkerW") == 0) {
            return TRUE;
        }
        // 几乎全透明的分层窗口（和 macOS 的 alpha ≤ 0.05 一样跳过）
        if (exStyle & WS_EX_LAYERED) {
            BYTE alpha = 255;
            DWORD flags = 0;
            if (GetLayeredWindowAttributes(hwnd, nullptr, &alpha, &flags) && (flags & LWA_ALPHA) && alpha < 13) {
                return TRUE;
            }
        }
        // 真正看得见的边框（Win10/11 窗口四周有一圈看不见的拖拽边）
        RECT bounds = {};
        if (FAILED(DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, &bounds, sizeof(bounds)))) {
            GetWindowRect(hwnd, &bounds);
        }
        if (bounds.right - bounds.left < 1 || bounds.bottom - bounds.top < 1) return TRUE;
        context->out->push_back({context->self->idFor(hwnd), toMacScreen(bounds)});
        return TRUE;
    }

    static BOOL CALLBACK collectMonitor(HMONITOR monitor, HDC, LPRECT, LPARAM param) {
        reinterpret_cast<std::vector<RoamScreen>*>(param)->push_back(monitorScreen(monitor));
        return TRUE;
    }

    std::unordered_map<HWND, int> ids_;
    int nextID_ = 1;
};

}  // namespace coolcat
