#pragma once
// Sources/SettingsWindow.swift 的 SettingsWindowController + SettingsRootView：Windows 上的设置窗口。
//   · 普通的、能改大小的顶层窗口（出现在任务栏）：左边分页列表（自绘：彩色小方块 + 名字），右边一页可滚动的设置
//     （SettingsWindowPages.hpp 生成、SettingsWindowKit.hpp 摆控件）
//   · 开着时每秒刷新一次（实时状态：局域网、同事、hook、跳台扫描、音频……）；音乐页另有 30fps 的节拍灯
//   · Per-Monitor V2：拖到缩放不同的屏幕上（WM_DPICHANGED）字体、控件、缩略图全部按新缩放重来
//   · 键盘：主消息循环先给 preTranslateMessage（IsDialogMessage：Tab / Shift+Tab / 回车 / 方向键）；
//     跟拍校准时这里截下空格键，用按键消息的时间戳
//   · 关掉就 DestroyWindow（预览小猫、计时器都停）；再打开重新建。SettingsWindow 对象本身由 main.cpp 的 AppState 持有，
//     在 GdiplusShutdown 之前放掉（缩略图是 GDI+ 位图）
#include <windows.h>
#include <windowsx.h>
#include <optional>
#include "SettingsWindowKit.hpp"
#include "SettingsCatArt.hpp"
#include "SettingsWindowPages.hpp"

namespace coolcat {

using settingsui::SettingsDemo;
using settingsui::SettingsHost;
using settingsui::SettingsPane;
using settingsui::VisitPeerSummary;

class SettingsWindow {
public:
    explicit SettingsWindow(SettingsHost& host) : host_(host), ctx_(host) {
        ctx_.scheduleVisitApply = [this] {
            // 停手 0.6 秒再生效：改名字时不是每敲一个字就重新登记一次
            if (hwnd_) {
                SetTimer(hwnd_, kVisitApplyTimer, 600, nullptr);
                visitApplyPending_ = true;
            } else {
                host_.visitSettingsChanged();
            }
        };
        page_.afterAction = [this] {
            host_.shellSettingsChanged();
            refresh();
        };
    }

    SettingsWindow(const SettingsWindow&) = delete;
    SettingsWindow& operator=(const SettingsWindow&) = delete;

    ~SettingsWindow() {
        close();
        ctx_.thumbnails.clear();
    }

    bool isOpen() const { return hwnd_ != nullptr; }
    HWND hwnd() const { return hwnd_; }

    /// 打开（或拉到前面）；pane 给了就切到那一页
    void present(std::optional<SettingsPane> pane = std::nullopt) {
        if (!hwnd_ && !create()) return;
        if (pane) {
            switchTo(*pane);
        } else {
            refresh();
        }
        if (IsIconic(hwnd_)) ShowWindow(hwnd_, SW_RESTORE);
        ShowWindow(hwnd_, SW_SHOW);
        SetForegroundWindow(hwnd_);
    }

    void close() {
        if (hwnd_ && IsWindow(hwnd_)) DestroyWindow(hwnd_);
        hwnd_ = nullptr;
    }

    /// 主消息循环在 TranslateMessage 之前调；返回 true = 已经处理了
    bool preTranslateMessage(MSG& msg) {
        if (!hwnd_ || !msg.hwnd || (msg.hwnd != hwnd_ && !IsChild(hwnd_, msg.hwnd))) return false;
        // 跟拍校准：空格键记一下（按住不放的自动重复不算），不交给按钮
        if (msg.message == WM_KEYDOWN && msg.wParam == VK_SPACE && ctx_.beat.isCollecting()) {
            if ((msg.lParam & (1L << 30)) == 0) {
                // 消息时间戳（GetTickCount 的毫秒）换算到 mediaTime：按下那一刻，而不是现在
                const double age = static_cast<double>(static_cast<DWORD>(GetTickCount() - static_cast<DWORD>(msg.time))) / 1000.0;
                ctx_.beat.recordTap(host_.physics(), mediaTime() - std::min(age, 1.0));
                refresh();
            }
            return true;
        }
        const bool navigation = msg.message == WM_KEYDOWN && (msg.wParam == VK_TAB || msg.wParam == VK_UP ||
                                                               msg.wParam == VK_DOWN || msg.wParam == VK_LEFT ||
                                                               msg.wParam == VK_RIGHT);
        if (!IsDialogMessageW(hwnd_, &msg)) return false;
        if (navigation) page_.ensureFocusVisible();
        return true;
    }

    /// 按此刻的状态把当前这一页重新生成一遍
    void refresh() {
        if (!hwnd_ || page_.busy()) return;
        page_.show(settingsui::buildPage(pane_, ctx_), false);
    }

private:
    static constexpr UINT_PTR kRefreshTimer = 1;
    static constexpr UINT_PTR kAnimationTimer = 2;
    static constexpr UINT_PTR kVisitApplyTimer = 3;
    static constexpr int kNavID = 100;

    SettingsHost& host_;
    settingsui::SettingsContext ctx_;
    settingsui::FontSet fonts_;
    settingsui::PageView page_;
    HWND hwnd_ = nullptr;
    HWND nav_ = nullptr;
    HWND lastFocus_ = nullptr;
    HBRUSH sidebarBrush_ = nullptr;
    SettingsPane pane_ = SettingsPane::shortcuts;
    float scale_ = 1;
    bool visitApplyPending_ = false;

    int px(float dip) const { return static_cast<int>(std::lround(dip * scale_)); }

    bool create() {
        static const wchar_t* kClass = L"CoolCatSettingsWindow";
        static bool registered = false;
        if (!registered) {
            WNDCLASSEXW wc = {};
            wc.cbSize = sizeof(wc);
            wc.lpfnWndProc = &SettingsWindow::proc;
            wc.hInstance = GetModuleHandleW(nullptr);
            wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
            wc.lpszClassName = kClass;
            registered = RegisterClassExW(&wc) != 0;
        }
        hwnd_ = CreateWindowExW(WS_EX_CONTROLPARENT, kClass, L"CoolCat 设置", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
                                CW_USEDEFAULT, CW_USEDEFAULT, 400, 300, nullptr, nullptr, GetModuleHandleW(nullptr), this);
        if (!hwnd_) return false;
        ctx_.owner = hwnd_;
        if (HICON icon = host_.appIcon()) {
            SendMessageW(hwnd_, WM_SETICON, ICON_BIG, reinterpret_cast<LPARAM>(icon));
            SendMessageW(hwnd_, WM_SETICON, ICON_SMALL, reinterpret_cast<LPARAM>(icon));
        }
        placeOnCursorMonitor();
        switchTo(pane_);
        SetTimer(hwnd_, kRefreshTimer, 1000, nullptr);
        SetFocus(nav_);
        return true;
    }

    /// 放到鼠标所在的那块屏幕中间：先挪过去（缩放不同时会先收到 WM_DPICHANGED，按那块屏的缩放算大小），再定大小
    void placeOnCursorMonitor() {
        POINT cursor = {};
        GetCursorPos(&cursor);
        MONITORINFO mi = {};
        mi.cbSize = sizeof(mi);
        GetMonitorInfoW(MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST), &mi);
        const RECT work = mi.rcWork;
        SetWindowPos(hwnd_, nullptr, work.left + 40, work.top + 40, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
        const int w = std::min(px(900), static_cast<int>(work.right - work.left) - px(24));
        const int h = std::min(px(680), static_cast<int>(work.bottom - work.top) - px(24));
        SetWindowPos(hwnd_, nullptr, work.left + (work.right - work.left - w) / 2,
                     work.top + (work.bottom - work.top - h) / 2, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
    }

    int navWidth() const { return px(200); }

    void onCreate() {
        scale_ = settingsui::windowScale(hwnd_);
        fonts_.rebuild(scale_);
        sidebarBrush_ = CreateSolidBrush(settingsui::palette().sidebar);
        nav_ = CreateWindowExW(0, L"LISTBOX", L"",
                               WS_CHILD | WS_VISIBLE | WS_TABSTOP | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS |
                                   LBS_NOINTEGRALHEIGHT,
                               0, 0, 0, 0, hwnd_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(kNavID)),
                               GetModuleHandleW(nullptr), nullptr);
        SendMessageW(nav_, WM_SETFONT, reinterpret_cast<WPARAM>(fonts_.body), FALSE);
        for (SettingsPane pane : settingsui::SettingsPaneAllCases()) {
            const std::wstring title = settingsui::wide(settingsui::paneTitle(pane));
            SendMessageW(nav_, LB_ADDSTRING, 0, reinterpret_cast<LPARAM>(title.c_str()));
        }
        SendMessageW(nav_, LB_SETITEMHEIGHT, 0, px(36));
        page_.create(hwnd_, fonts_);
    }

    void layoutChildren() {
        RECT rc;
        GetClientRect(hwnd_, &rc);
        const int navW = navWidth();
        if (nav_) MoveWindow(nav_, px(8), px(10), navW - px(16), std::max(0, static_cast<int>(rc.bottom) - px(20)), TRUE);
        if (page_.hwnd()) {
            MoveWindow(page_.hwnd(), navW + 1, 0, std::max(0, static_cast<int>(rc.right) - navW - 1), rc.bottom, TRUE);
        }
    }

    void switchTo(SettingsPane pane) {
        if (pane==SettingsPane::social || pane==SettingsPane::interaction) cloudVisitClient().refreshSocial();
        if (pane_ == SettingsPane::music && pane != SettingsPane::music) ctx_.beat.cancel();
        pane_ = pane;
        const auto& all = settingsui::SettingsPaneAllCases();
        const auto it = std::find(all.begin(), all.end(), pane);
        const int index = it == all.end() ? 0 : static_cast<int>(it - all.begin());
        if (nav_ && static_cast<int>(SendMessageW(nav_, LB_GETCURSEL, 0, 0)) != index) {
            SendMessageW(nav_, LB_SETCURSEL, static_cast<WPARAM>(index), 0);
        }
        if (pane == SettingsPane::music) {
            ctx_.beat.tick(host_.physics(), mediaTime());
            SetTimer(hwnd_, kAnimationTimer, 33, nullptr);
        } else {
            KillTimer(hwnd_, kAnimationTimer);
        }
        if (!page_.busy()) page_.show(settingsui::buildPage(pane_, ctx_), true);
    }

    void dpiChanged(UINT dpi, const RECT& suggested) {
        scale_ = static_cast<float>(dpi) / 96.0f;
        fonts_.rebuild(scale_);
        if (nav_) {
            SendMessageW(nav_, WM_SETFONT, reinterpret_cast<WPARAM>(fonts_.body), FALSE);
            SendMessageW(nav_, LB_SETITEMHEIGHT, 0, px(36));
        }
        // 先换上新字体重建控件（旧字体已经删了），再按建议的大小摆窗口
        page_.fontsChanged();
        SetWindowPos(hwnd_, nullptr, suggested.left, suggested.top, suggested.right - suggested.left,
                     suggested.bottom - suggested.top, SWP_NOZORDER | SWP_NOACTIVATE);
        layoutChildren();
        InvalidateRect(hwnd_, nullptr, TRUE);
    }

    void paintSidebar(HDC dc) {
        RECT rc;
        GetClientRect(hwnd_, &rc);
        RECT side = {0, 0, navWidth(), rc.bottom};
        FillRect(dc, &side, sidebarBrush_);
        RECT line = {navWidth(), 0, navWidth() + 1, rc.bottom};
        HBRUSH divider = CreateSolidBrush(settingsui::palette().cardBorder);
        FillRect(dc, &line, divider);
        DeleteObject(divider);
    }

    void drawNavItem(const DRAWITEMSTRUCT& item) {
        if (item.itemID == static_cast<UINT>(-1)) return;
        const auto& all = settingsui::SettingsPaneAllCases();
        if (item.itemID >= all.size()) return;
        const SettingsPane pane = all[item.itemID];
        const settingsui::Palette& p = settingsui::palette();
        const RECT rc = item.rcItem;
        const int w = std::max(1, static_cast<int>(rc.right - rc.left));
        const int h = std::max(1, static_cast<int>(rc.bottom - rc.top));
        HDC dc = CreateCompatibleDC(item.hDC);
        HBITMAP bmp = CreateCompatibleBitmap(item.hDC, w, h);
        HGDIOBJ old = SelectObject(dc, bmp);
        RECT local = {0, 0, w, h};
        FillRect(dc, &local, sidebarBrush_);
        if (item.itemState & ODS_SELECTED) {
            RECT sel = {0, px(2), w, h - px(2)};
            settingsui::fillRoundRect(dc, sel, static_cast<float>(px(6)), p.sidebarSelection);
        }
        const int iconSize = px(22);
        const int iconLeft = px(8);
        const RECT iconRect = {iconLeft, (h - iconSize) / 2, iconLeft + iconSize, (h - iconSize) / 2 + iconSize};
        settingsui::fillRoundRect(dc, iconRect, iconSize * 0.27f, settingsui::paneTint(pane));
        // 「</>」「i」是普通字：用正文字体；其余是单色 emoji / 符号
        HFONT glyphFont = pane == SettingsPane::codex   ? fonts_.tiny
                          : pane == SettingsPane::about ? fonts_.caption
                                                        : fonts_.icon;
        settingsui::drawText(dc, glyphFont, settingsui::paneGlyph(pane), iconRect, RGB(255, 255, 255),
                             DT_CENTER | DT_VCENTER | DT_SINGLELINE);
        RECT text = {iconRect.right + px(10), 0, w - px(4), h};
        settingsui::drawText(dc, fonts_.body, settingsui::wide(settingsui::paneTitle(pane)), text, p.text,
                             DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
        if ((item.itemState & ODS_FOCUS) && GetFocus() == nav_) {
            RECT f = {px(2), px(3), w - px(2), h - px(3)};
            DrawFocusRect(dc, &f);
        }
        BitBlt(item.hDC, rc.left, rc.top, w, h, dc, 0, 0, SRCCOPY);
        SelectObject(dc, old);
        DeleteObject(bmp);
        DeleteDC(dc);
    }

    void flushVisitApply() {
        if (!visitApplyPending_) return;
        visitApplyPending_ = false;
        if (hwnd_) KillTimer(hwnd_, kVisitApplyTimer);
        host_.visitSettingsChanged();
    }

    LRESULT handle(UINT msg, WPARAM wp, LPARAM lp) {
        switch (msg) {
            case WM_CREATE: onCreate(); return 0;
            case WM_SIZE: layoutChildren(); return 0;
            case WM_GETMINMAXINFO: {
                auto* info = reinterpret_cast<MINMAXINFO*>(lp);
                info->ptMinTrackSize.x = px(760);
                info->ptMinTrackSize.y = px(520);
                return 0;
            }
            case WM_DPICHANGED: dpiChanged(HIWORD(wp), *reinterpret_cast<const RECT*>(lp)); return 0;
            case WM_ERASEBKGND: return 1;
            case WM_PAINT: {
                PAINTSTRUCT ps;
                HDC dc = BeginPaint(hwnd_, &ps);
                paintSidebar(dc);
                EndPaint(hwnd_, &ps);
                return 0;
            }
            case WM_CTLCOLORLISTBOX:
                if (reinterpret_cast<HWND>(lp) == nav_) return reinterpret_cast<LRESULT>(sidebarBrush_);
                break;
            case WM_MEASUREITEM: {
                auto* item = reinterpret_cast<MEASUREITEMSTRUCT*>(lp);
                if (item->CtlID == static_cast<UINT>(kNavID)) {
                    item->itemHeight = static_cast<UINT>(px(36));
                    return TRUE;
                }
                break;
            }
            case WM_DRAWITEM: {
                const auto* item = reinterpret_cast<const DRAWITEMSTRUCT*>(lp);
                if (item->CtlID == static_cast<UINT>(kNavID)) {
                    drawNavItem(*item);
                    return TRUE;
                }
                break;
            }
            case WM_COMMAND: {
                const int id = LOWORD(wp);
                const HWND from = reinterpret_cast<HWND>(lp);
                if (from == nav_ && HIWORD(wp) == LBN_SELCHANGE) {
                    const int index = static_cast<int>(SendMessageW(nav_, LB_GETCURSEL, 0, 0));
                    const auto& all = settingsui::SettingsPaneAllCases();
                    if (index >= 0 && index < static_cast<int>(all.size())) switchTo(all[static_cast<size_t>(index)]);
                    return 0;
                }
                if (from && page_.hwnd() && GetParent(from) == page_.hwnd()) {
                    // 对话框管理器把回车点到的按钮通知发到了顶层：转给页面
                    return SendMessageW(page_.hwnd(), WM_COMMAND, wp, lp);
                }
                if (!from && id >= 1000 && page_.hwnd()) {
                    // 同上，但它在顶层窗口的直接子窗口里找不到这个按钮，lParam 是空的：在页面里找
                    if (HWND child = GetDlgItem(page_.hwnd(), id)) {
                        return SendMessageW(page_.hwnd(), WM_COMMAND, MAKEWPARAM(id, BN_CLICKED),
                                            reinterpret_cast<LPARAM>(child));
                    }
                }
                if (id == IDOK) {
                    page_.submitFocusedEdit();
                    return 0;
                }
                if (id == IDCANCEL) return 0;  // Esc 不关窗口（和 macOS 的设置窗口一样）
                break;
            }
            case WM_TIMER:
                if (wp == kRefreshTimer) {
                    if (!IsIconic(hwnd_)) refresh();
                } else if (wp == kAnimationTimer) {
                    if (!IsIconic(hwnd_) && pane_ == SettingsPane::music) {
                        ctx_.beat.tick(host_.physics(), mediaTime());
                        page_.tickAnimations();
                    }
                } else if (wp == kVisitApplyTimer) {
                    flushVisitApply();
                }
                return 0;
            case WM_ACTIVATE:
                // 像对话框一样：切走时记下焦点，切回来时还给它（默认会落在顶层窗口上，Tab / 打字都没处去）
                if (LOWORD(wp) == WA_INACTIVE) {
                    HWND focus = GetFocus();
                    if (focus && IsChild(hwnd_, focus)) lastFocus_ = focus;
                } else {
                    HWND target = lastFocus_ && IsWindow(lastFocus_) && IsChild(hwnd_, lastFocus_) ? lastFocus_ : nav_;
                    if (target) SetFocus(target);
                }
                return 0;
            case WM_CLOSE:
                DestroyWindow(hwnd_);
                return 0;
            case WM_DESTROY:
                KillTimer(hwnd_, kRefreshTimer);
                KillTimer(hwnd_, kAnimationTimer);
                // 名字改到一半就关了窗口：马上登记
                flushVisitApply();
                ctx_.beat.cancel();
                return 0;
            default: break;
        }
        return DefWindowProcW(hwnd_, msg, wp, lp);
    }

    void onFinalDestroy() {
        page_.destroy();
        if (sidebarBrush_) DeleteObject(sidebarBrush_);
        sidebarBrush_ = nullptr;
        nav_ = nullptr;
        lastFocus_ = nullptr;
        ctx_.owner = nullptr;
        hwnd_ = nullptr;
    }

    static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
        if (msg == WM_NCCREATE) {
            auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
            auto* self = static_cast<SettingsWindow*>(cs->lpCreateParams);
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
            self->hwnd_ = hwnd;
        }
        auto* self = reinterpret_cast<SettingsWindow*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (!self) return DefWindowProcW(hwnd, msg, wp, lp);
        if (msg == WM_NCDESTROY) {
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
            self->onFinalDestroy();
            return DefWindowProcW(hwnd, msg, wp, lp);
        }
        return self->handle(msg, wp, lp);
    }
};

}  // namespace coolcat
