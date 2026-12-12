#pragma once
// 透明、点击穿透、置顶、不抢焦点的分层窗口（UpdateLayeredWindow）：每帧给一块屏幕区域和一个画画的回调，
// 用 GDI+ 画布画好后整块推上屏幕。漫游的侧身小猫、窗口顶积雪和掉下桌的小东西都用它（对应 macOS 的透明 NSPanel）。
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <functional>
#include "GdiplusCanvas.hpp"
#include "TopmostGuard.hpp"

namespace coolcat {

class LayeredWindow {
public:
    LayeredWindow() = default;
    LayeredWindow(const LayeredWindow&) = delete;
    LayeredWindow& operator=(const LayeredWindow&) = delete;

    ~LayeredWindow() {
        destroyBuffer();
        if (hwnd_) DestroyWindow(hwnd_);
    }

    /// 在 screenRect（Windows 屏幕像素坐标）这块区域里画一帧并显示。draw 拿到的画布：原点在区域左上角，单位是像素
    void render(const RECT& screenRect, const std::function<void(Canvas&)>& draw) {
        renderWithGraphics(screenRect, [&](Gdiplus::Graphics&, Canvas& canvas) { draw(canvas); });
    }

    /// 同 render，回调还拿到画布底下的 GDI+ Graphics：要画位图（文件图标）时挂 visit_win::ImageRenderScope 用
    void renderWithGraphics(const RECT& screenRect, const std::function<void(Gdiplus::Graphics&, Canvas&)>& draw) {
        const int w = std::max(1, static_cast<int>(screenRect.right - screenRect.left));
        const int h = std::max(1, static_cast<int>(screenRect.bottom - screenRect.top));
        if (!ensureWindow()) return;
        ensureBuffer(w, h);
        if (!memDC_ || !bits_) return;
        {
            Gdiplus::Bitmap bitmap(w, h, w * 4, PixelFormat32bppPARGB, static_cast<BYTE*>(bits_));
            Gdiplus::Graphics graphics(&bitmap);
            graphics.Clear(Gdiplus::Color(0, 0, 0, 0));
            GdiplusCanvas canvas(graphics);
            draw(graphics, canvas);
        }
        POINT dst = {screenRect.left, screenRect.top};
        SIZE size = {w, h};
        POINT src = {0, 0};
        BLENDFUNCTION blend = {};
        blend.BlendOp = AC_SRC_OVER;
        blend.SourceConstantAlpha = 255;
        blend.AlphaFormat = AC_SRC_ALPHA;
        HDC screenDC = GetDC(nullptr);
        UpdateLayeredWindow(hwnd_, screenDC, &dst, &size, memDC_, &src, 0, &blend, ULW_ALPHA);
        ReleaseDC(nullptr, screenDC);
        if (!IsWindowVisible(hwnd_)) {
            // 刚出现：放到置顶窗口最上面（垫底的层放到自家猫窗口下面）
            ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
            placeInZOrder();
        } else if (coveredByForeignWindow(hwnd_)) {
            // 之后只在被别的程序的窗口（全屏游戏、视频）压住时才提：每帧都提，自家几只猫叠在一起时会一闪一闪
            placeInZOrder();
        }
    }

    void hide() {
        if (hwnd_ && IsWindowVisible(hwnd_)) ShowWindow(hwnd_, SW_HIDE);
    }

    bool isVisible() const { return hwnd_ && IsWindowVisible(hwnd_); }

    /// 垫在自家其余窗口下面（积雪、掉下桌的小东西：比猫低一档）
    void setBelowOwnWindows(bool below) { belowOwnWindows_ = below; }
    HWND handle() const { return hwnd_; }

private:
    static constexpr const wchar_t* kClass = L"CoolCatLayeredOverlay";

    bool ensureWindow() {
        if (hwnd_) return true;
        static bool registered = false;
        HINSTANCE instance = GetModuleHandleW(nullptr);
        if (!registered) {
            WNDCLASSEXW wc = {};
            wc.cbSize = sizeof(wc);
            wc.lpfnWndProc = DefWindowProcW;
            wc.hInstance = instance;
            wc.lpszClassName = kClass;
            registered = RegisterClassExW(&wc) != 0;
        }
        // 点击穿透（WS_EX_TRANSPARENT）、不进任务栏和 Alt+Tab（WS_EX_TOOLWINDOW）、不抢焦点
        hwnd_ = CreateWindowExW(WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE,
                                kClass, L"", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, instance, nullptr);
        return hwnd_ != nullptr;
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
        bmi.bmiHeader.biHeight = -h;  // 自上而下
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

    void placeInZOrder() {
        if (belowOwnWindows_) {
            // 先回到置顶窗口最上面（越过压住它的别的程序），再插到自家猫窗口下面
            SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
            placeBelowOwnWindows(hwnd_);
        } else {
            SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }
    }

    bool belowOwnWindows_ = false;
    HWND hwnd_ = nullptr;
    HDC memDC_ = nullptr;
    HBITMAP bitmap_ = nullptr;
    HBITMAP oldBitmap_ = nullptr;
    void* bits_ = nullptr;
    int bufW_ = 0;
    int bufH_ = 0;
};

}  // namespace coolcat
