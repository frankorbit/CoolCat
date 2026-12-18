#pragma once
#include "../core/HomeLayout.hpp"
#include "VisitLetterImage.hpp"
#include <windowsx.h>

namespace coolcat::home {
inline POINT mouse(HWND hwnd,LPARAM l,Size design) {
    RECT r{};
    GetClientRect(hwnd,&r);
    return {logical(GET_X_LPARAM(l),r.right,design.width),logical(GET_Y_LPARAM(l),r.bottom,design.height)};
}

// Size the client (excluding the native room caption) for the monitor where
// the user clicked. A reused HWND may still be on a disconnected display.
inline void position(HWND hwnd,Size design,const RECT* suggested=nullptr) {
    POINT pt{};
    GetCursorPos(&pt);
    HMONITOR monitor=suggested ? MonitorFromRect(suggested,MONITOR_DEFAULTTONEAREST)
                               : MonitorFromPoint(pt,MONITOR_DEFAULTTONEAREST);
    MONITORINFO info{sizeof(info)};
    if(!GetMonitorInfoW(monitor,&info)) return;
    auto r=info.rcWork;
    auto dpi=visit_win::dpiScaleForMonitor(monitor);
    RECT frame{};
    AdjustWindowRectExForDpi(&frame,DWORD(GetWindowLongPtrW(hwnd,GWL_STYLE)),FALSE,
                             DWORD(GetWindowLongPtrW(hwnd,GWL_EXSTYLE)),UINT(std::lround(dpi*96)));
    int dx=frame.right-frame.left,dy=frame.bottom-frame.top;
    auto size=clientSize(design,{int(r.right-r.left)-dx,int(r.bottom-r.top)-dy},dpi);
    int w=size.width+dx,h=size.height+dy;
    int x=suggested?suggested->left:r.left+(r.right-r.left-w)/2;
    int y=suggested?suggested->top:r.top+(r.bottom-r.top-h)/2;
    x=std::clamp(x,int(r.left),std::max(int(r.left),int(r.right)-w));
    y=std::clamp(y,int(r.top),std::max(int(r.top),int(r.bottom)-h));
    SetWindowPos(hwnd,HWND_TOPMOST,x,y,w,h,SWP_NOACTIVATE);
}
inline void reveal(HWND hwnd) {
    ShowWindow(hwnd,IsIconic(hwnd)?SW_RESTORE:SW_SHOW);
    SetForegroundWindow(hwnd);
    RedrawWindow(hwnd,nullptr,nullptr,RDW_INVALIDATE|RDW_UPDATENOW);
}
inline void creationError(const wchar_t* title) {
    auto message=L"无法创建窗口，Windows 错误码 "+std::to_wstring(GetLastError());
    MessageBoxW(nullptr,message.c_str(),title,MB_OK|MB_ICONERROR);
}
} // namespace coolcat::home
