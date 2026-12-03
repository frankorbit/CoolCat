#pragma once
// 置顶的「只在需要时才提」：小猫的几扇窗口（桌面猫、溜达的猫、客人猫、气泡、积雪层）都是置顶窗口。
// 以前每帧都 SetWindowPos(HWND_TOPMOST)：一帧里先提 A 再提 B，DWM 恰好在两次调用之间合成时 A 会短暂盖住 B，
// 两只猫叠在一起时重叠的那块就一闪一闪。现在只有被「别的程序」看得见的窗口压住时才提上去，
// 自家窗口之间的前后顺序保持不动（谁后出现谁在上面，和 macOS 同一层级的窗口一样）。
#include <windows.h>
#include <dwmapi.h>

namespace coolcat {

/// 这扇窗口上面有没有别的程序的、看得见的、和它重叠的窗口（自家窗口不算）
inline bool coveredByForeignWindow(HWND hwnd) {
    if (!hwnd || !IsWindowVisible(hwnd)) return false;
    RECT mine = {};
    GetWindowRect(hwnd, &mine);
    const DWORD self = GetCurrentProcessId();
    for (HWND w = GetWindow(hwnd, GW_HWNDPREV); w; w = GetWindow(w, GW_HWNDPREV)) {
        if (!IsWindowVisible(w)) continue;
        DWORD pid = 0;
        GetWindowThreadProcessId(w, &pid);
        if (pid == self) continue;
        // 虚拟桌面上看不见的窗口：DWM 藏起来了，不算压住
        DWORD cloaked = 0;
        if (SUCCEEDED(DwmGetWindowAttribute(w, DWMWA_CLOAKED, &cloaked, sizeof(cloaked))) && cloaked) continue;
        RECT r = {};
        RECT overlap = {};
        GetWindowRect(w, &r);
        if (IntersectRect(&overlap, &mine, &r)) return true;
    }
    return false;
}

/// 被别的程序的窗口压住了才提到最上面（全屏视频、游戏、别的置顶小工具盖过来时）
inline void raiseIfCovered(HWND hwnd) {
    if (coveredByForeignWindow(hwnd)) {
        SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
}

/// 放到自家其余置顶窗口的下面（积雪和小东西那一层比猫低一档，和 macOS 一样）：
/// 从上往下找自家最靠下的那扇看得见的窗口，插到它正下方；自家没有别的窗口时就是置顶最上面
inline void placeBelowOwnWindows(HWND hwnd) {
    if (!hwnd) return;
    const DWORD self = GetCurrentProcessId();
    HWND lowest = nullptr;
    for (HWND w = GetTopWindow(nullptr); w; w = GetWindow(w, GW_HWNDNEXT)) {
        if (w == hwnd || !IsWindowVisible(w)) continue;
        if (!(GetWindowLongPtrW(w, GWL_EXSTYLE) & WS_EX_TOPMOST)) break;  // 置顶的都排在前面
        DWORD pid = 0;
        GetWindowThreadProcessId(w, &pid);
        if (pid == self) lowest = w;
    }
    // hWndInsertAfter = lowest：放在它的后面（下面）
    SetWindowPos(hwnd, lowest ? lowest : HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

}  // namespace coolcat
