#pragma once
// Sources/NotebookWindow.swift 的窗口部分：「小猫的小本本」——摊开的手账（画法全在公共层 core/NotebookArt.hpp）。
//   · 无边框、背景透明（纸张自带的阴影画在透明边上）、置顶的分层窗口；这扇窗口要拿焦点（Esc、点别处合上都靠它）
//   · 能拖着走（按住纸面拖）；点 ×、按 Esc、点别处（窗口失去激活）就合上；开着时每秒重画（记仇倒计时、伤多久好）
//   · 在鼠标所在屏幕的中间偏上摊开，0.18 秒淡入；高度随内容变（往下长：顶边不动），最多和屏幕可见区域一样高
//   · 拖到另一块缩放不同的屏幕上（WM_DPICHANGED）按新缩放重画
// 和 Swift 的差别：close() 只是收起来（isReleasedWhenClosed = false 同款），对象一直可以复用；pageProvider 是 std::function。
// 激活：从托盘菜单点进来时系统允许 SetForegroundWindow；万一没拿到焦点，点别处不会合上（Esc 也收不到），点 × 照样能关。
#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>
#include "../core/NotebookArt.hpp"
#include "VisitLetterImage.hpp"

namespace coolcat {

// MARK: - Window

/// 「小猫的小本本」窗口：摊开的手账，能拖着走；点 ×、按 Esc、点别处就合上。开着时每秒重画（记仇倒计时、伤多久好）
class NotebookWindow {
public:
    /// 每次重画前取最新的一页
    std::function<NotebookPage()> pageProvider;

    NotebookWindow() = default;
    NotebookWindow(const NotebookWindow&) = delete;
    NotebookWindow& operator=(const NotebookWindow&) = delete;

    ~NotebookWindow() {
        if (hwnd_) {
            KillTimer(hwnd_, kTickTimer);
            KillTimer(hwnd_, kFadeTimer);
            SetWindowLongPtrW(hwnd_, GWLP_USERDATA, 0);
            DestroyWindow(hwnd_);
        }
        destroyBuffer();
    }

    /// 在鼠标所在的屏幕中间偏上摊开
    void present() {
        if (!ensureWindow()) return;
        const RoamScreen screen = visit_win::screenUnderMouse();
        const Rect& visible = screen.visibleFrame;
        scale_ = visit_win::dpiScaleAt({visible.midX(), visible.midY()});
        visibleHeightPt_ = visible.height / scale_;
        sizePt_ = Size{NotebookArt::width(), NotebookArt::minHeight};
        refreshPage();
        // Mac 坐标（y 向上）：x = 中间，y = max(minY, maxY - 高 - 屏高 × 0.08)
        const float w = sizePt_.width * scale_;
        const float h = sizePt_.height * scale_;
        const float x = visible.midX() - w / 2;
        const float y = std::max(visible.minY(), visible.maxY() - h - visible.height * 0.08f);
        const RECT win = visit_win::toWindowsRect(Rect{x, y, w, h});
        topLeft_ = POINT{win.left, win.top};
        alpha_ = 0;
        render();
        ShowWindow(hwnd_, SW_SHOW);
        SetForegroundWindow(hwnd_);
        SetFocus(hwnd_);
        fadeStart_ = mediaTime();
        SetTimer(hwnd_, kFadeTimer, 15, nullptr);
        // 每秒重画
        SetTimer(hwnd_, kTickTimer, 1000, nullptr);
    }

    /// 合上（收起来，下次 present 再用）
    void close() {
        if (!hwnd_) return;
        KillTimer(hwnd_, kTickTimer);
        KillTimer(hwnd_, kFadeTimer);
        dragging_ = false;
        if (GetCapture() == hwnd_) ReleaseCapture();
        closeHovered_ = false;
        if (IsWindowVisible(hwnd_)) ShowWindow(hwnd_, SW_HIDE);
    }

    bool isVisible() const { return hwnd_ && IsWindowVisible(hwnd_); }

    HWND handle() const { return hwnd_; }

    LRESULT windowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
        switch (msg) {
            case WM_ACTIVATE:
                // 点别处：失去激活就合上
                if (LOWORD(wp) == WA_INACTIVE) {
                    close();
                } else {
                    SetFocus(hwnd);
                }
                return 0;
            case WM_KEYDOWN:
                // Esc 合上（cancelOperation）
                if (wp == VK_ESCAPE) {
                    close();
                    return 0;
                }
                break;
            case WM_TIMER:
                if (wp == kTickTimer) {
                    refreshPage();
                    render();
                    return 0;
                }
                if (wp == kFadeTimer) {
                    const double t = std::min(1.0, (mediaTime() - fadeStart_) / 0.18);
                    alpha_ = static_cast<float>(t * t * (3 - 2 * t));
                    push();
                    if (t >= 1) KillTimer(hwnd, kFadeTimer);
                    return 0;
                }
                break;
            case WM_MOUSEMOVE: {
                if (dragging_) {
                    // 拖着本子走
                    POINT now = {};
                    GetCursorPos(&now);
                    topLeft_.x += now.x - dragStart_.x;
                    topLeft_.y += now.y - dragStart_.y;
                    dragStart_ = now;
                    push();
                    return 0;
                }
                if (!tracking_) {
                    TRACKMOUSEEVENT track = {};
                    track.cbSize = sizeof(track);
                    track.dwFlags = TME_LEAVE;
                    track.hwndTrack = hwnd;
                    tracking_ = TrackMouseEvent(&track) != FALSE;
                }
                setCloseHovered(closeHit(viewPoint(lp)));
                return 0;
            }
            case WM_MOUSELEAVE:
                tracking_ = false;
                setCloseHovered(false);
                return 0;
            case WM_LBUTTONDOWN:
                if (closeHit(viewPoint(lp))) {
                    close();
                    return 0;
                }
                dragging_ = true;
                GetCursorPos(&dragStart_);
                SetCapture(hwnd);
                return 0;
            case WM_LBUTTONUP:
                dragging_ = false;
                if (GetCapture() == hwnd) ReleaseCapture();
                return 0;
            case WM_CAPTURECHANGED:
                dragging_ = false;
                return 0;
            case WM_DPICHANGED: {
                // 拖到缩放不同的屏幕：左上角不动，按新缩放重画
                scale_ = static_cast<float>(LOWORD(wp)) / 96.0f;
                if (!(scale_ > 0)) scale_ = 1;
                render();
                return 0;
            }
            case WM_CLOSE:
                close();
                return 0;
            default: break;
        }
        return DefWindowProcW(hwnd, msg, wp, lp);
    }

private:
    static constexpr const wchar_t* kClass = L"CoolCatNotebook";
    static constexpr UINT_PTR kTickTimer = 1;
    static constexpr UINT_PTR kFadeTimer = 2;

    bool ensureWindow() {
        if (hwnd_) return true;
        visit_win::registerWindowClass(kClass, &visit_win::windowProcThunk<NotebookWindow>);
        // 置顶（.floating）、不进任务栏（工具窗口）、分层（透明背景）；要拿焦点，所以不加 WS_EX_NOACTIVATE
        hwnd_ = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST, kClass, L"小猫的小本本", WS_POPUP, 0,
                                0, 1, 1, nullptr, nullptr, GetModuleHandleW(nullptr), this);
        return hwnd_ != nullptr;
    }

    /// 取最新的一页；高度变了就往下长（顶边不动）
    void refreshPage() {
        if (!pageProvider) return;
        page_ = pageProvider();
        visit_win::MeasureCanvas measure;
        const float height = std::min(NotebookArt::height(*page_, measure.canvas()), visibleHeightPt_);
        if (std::fabs(sizePt_.height - height) > 0.5f) sizePt_.height = height;
        sizePt_.width = NotebookArt::width();
    }

    Pt viewPoint(LPARAM lp) const {
        return {static_cast<float>(GET_X_LPARAM(lp)) / scale_, static_cast<float>(GET_Y_LPARAM(lp)) / scale_};
    }

    bool closeHit(Pt pt) const { return NotebookArt::closeRect(sizePt_).insetBy(-4, -4).contains(pt); }

    void setCloseHovered(bool hovered) {
        if (hovered == closeHovered_) return;
        closeHovered_ = hovered;
        render();
    }

    void render() {
        if (!hwnd_ || !page_) return;
        const int w = std::max(1, static_cast<int>(std::lround(sizePt_.width * scale_)));
        const int h = std::max(1, static_cast<int>(std::lround(sizePt_.height * scale_)));
        ensureBuffer(w, h);
        if (!memDC_ || !bits_) return;
        {
            Gdiplus::Bitmap bitmap(w, h, w * 4, PixelFormat32bppPARGB, static_cast<BYTE*>(bits_));
            Gdiplus::Graphics graphics(&bitmap);
            graphics.Clear(Gdiplus::Color(0, 0, 0, 0));
            visit_win::ImageRenderScope scope(graphics);
            GdiplusCanvas canvas(graphics);
            canvas.scaleBy(scale_, scale_);
            NotebookArt::draw(canvas, *page_, sizePt_, closeHovered_);
        }
        push();
    }

    void push() {
        if (!hwnd_ || !memDC_) return;
        SIZE size = {bufW_, bufH_};
        POINT src = {0, 0};
        BLENDFUNCTION blend = {};
        blend.BlendOp = AC_SRC_OVER;
        blend.SourceConstantAlpha = static_cast<BYTE>(std::lround(std::min(1.0f, std::max(0.0f, alpha_)) * 255));
        blend.AlphaFormat = AC_SRC_ALPHA;
        HDC screenDC = GetDC(nullptr);
        const BOOL ok = UpdateLayeredWindow(hwnd_, screenDC, &topLeft_, &size, memDC_, &src, 0, &blend, ULW_ALPHA);
        ReleaseDC(nullptr, screenDC);
        if (!ok) destroyBuffer();
    }

    void ensureBuffer(int w, int h) {
        if (w == bufW_ && h == bufH_ && memDC_ && bits_) return;
        destroyBuffer();
        HDC screenDC = GetDC(nullptr);
        memDC_ = CreateCompatibleDC(screenDC);
        ReleaseDC(nullptr, screenDC);
        BITMAPINFO bmi = {};
        bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bmi.bmiHeader.biWidth = w;
        bmi.bmiHeader.biHeight = -h;
        bmi.bmiHeader.biPlanes = 1;
        bmi.bmiHeader.biBitCount = 32;
        bmi.bmiHeader.biCompression = BI_RGB;
        bitmap_ = CreateDIBSection(memDC_, &bmi, DIB_RGB_COLORS, &bits_, nullptr, 0);
        if (bitmap_) {
            oldBitmap_ = static_cast<HBITMAP>(SelectObject(memDC_, bitmap_));
            bufW_ = w;
            bufH_ = h;
        }
    }

    void destroyBuffer() {
        if (memDC_ && oldBitmap_) SelectObject(memDC_, oldBitmap_);
        if (bitmap_) DeleteObject(bitmap_);
        if (memDC_) DeleteDC(memDC_);
        memDC_ = nullptr;
        bitmap_ = nullptr;
        oldBitmap_ = nullptr;
        bits_ = nullptr;
        bufW_ = 0;
        bufH_ = 0;
    }

    HWND hwnd_ = nullptr;
    HDC memDC_ = nullptr;
    HBITMAP bitmap_ = nullptr;
    HBITMAP oldBitmap_ = nullptr;
    void* bits_ = nullptr;
    int bufW_ = 0;
    int bufH_ = 0;
    std::optional<NotebookPage> page_;
    Size sizePt_{};
    float scale_ = 1;
    float visibleHeightPt_ = 900;
    POINT topLeft_ = {};
    float alpha_ = 1;
    double fadeStart_ = 0;
    bool closeHovered_ = false;
    bool tracking_ = false;
    bool dragging_ = false;
    POINT dragStart_ = {};
};

}  // namespace coolcat
