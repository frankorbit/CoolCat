#pragma once
// Sources/VisitLetterImage.swift 的 Windows 版，外加串门几扇窗口（VisitBubbleWindow / VisitNoteOverlay / VisitUrgentOverlay /
// VisitorRoamWindow / VisitComposeDialog / NotebookWindow）共用的底座：
//   · visit_win：UTF-8 ↔ UTF-16、base64、COM 初始化、按显示器取 DPI、macOS ↔ Windows 坐标、窗口类注册、量字用的离屏画布
//   · VisitLetterImage：发图前缩小 + 垫白底 + JPEG（WIC）+ base64；收图时先验格式和声明的像素尺寸、再解码成 CanvasImage（GDI+ Bitmap）
//   · VisitLetterImage::drawImage：公共层 DrawCanvasImage 回调的 GDI+ 实现（画布当前的 CTM、裁剪，乘上画布当前的全局透明度）
//   · VisitLayeredSurface：透明、置顶、不抢焦点的分层窗口（UpdateLayeredWindow 每像素 alpha），带淡入淡出、鼠标转发、光标
//   · VisitImageViewer：点带话里的图放大看，「存储…」另存一份
// 线程：全部只在 UI 线程上用（GDI+ 对象、WIC、剪贴板、窗口都绑在创建它的线程上）。
// COM：WIC、文件对话框要 COM（STA）。app 该在 wWinMain 开头（建任何窗口之前，和 GdiplusStartup 放一起）调一次 OleInitialize(nullptr)；
//   visit_win::ensureCom() 在第一次用到时也会补调（已初始化过就只是加个引用计数，不会出错）。
// GDI+：CanvasImage 握着的 Gdiplus::Bitmap 必须在 GdiplusShutdown 之前放掉（VisitImageViewer::shared() 关窗就放手，单例故意不析构）。
#include <windows.h>
#include <windowsx.h>
#include <objidl.h>
#include <gdiplus.h>
#include <wincodec.h>
#include <shlwapi.h>
#include <shobjidl.h>
#include <shellapi.h>
#include "TopmostGuard.hpp"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>
#include "../core/CanvasImage.hpp"
#include "../core/Platform.hpp"
#include "../core/RoamScan.hpp"
#include "GdiplusCanvas.hpp"
#include "WindowList.hpp"

#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "windowscodecs.lib")
#pragma comment(lib, "shlwapi.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "comdlg32.lib")
#pragma comment(lib, "uuid.lib")

namespace coolcat {

// MARK: - 小工具

namespace visit_win {

inline std::wstring widen(const std::string& utf8) {
    if (utf8.empty()) return {};
    const int count = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
    std::wstring out(static_cast<size_t>(std::max(0, count)), L'\0');
    if (count > 0) MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), &out[0], count);
    return out;
}

inline std::string narrow(const std::wstring& wide) {
    if (wide.empty()) return {};
    const int count =
        WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
    std::string out(static_cast<size_t>(std::max(0, count)), '\0');
    if (count > 0) {
        WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), &out[0], count, nullptr, nullptr);
    }
    return out;
}

/// 最小的 COM 智能指针（不依赖 WRL / ATL，MinGW 和 MSVC 都能编）
template <class T>
class ComRef {
public:
    ComRef() = default;
    ComRef(const ComRef&) = delete;
    ComRef& operator=(const ComRef&) = delete;
    ComRef(ComRef&& other) noexcept : p_(other.p_) { other.p_ = nullptr; }
    ComRef& operator=(ComRef&& other) noexcept {
        if (this != &other) {
            reset();
            p_ = other.p_;
            other.p_ = nullptr;
        }
        return *this;
    }
    ~ComRef() { reset(); }

    T* get() const { return p_; }
    T* operator->() const { return p_; }
    explicit operator bool() const { return p_ != nullptr; }
    /// 交给 Create… / Get… 这类出参：先放掉手上的
    T** put() {
        reset();
        return &p_;
    }
    void reset() {
        if (p_) p_->Release();
        p_ = nullptr;
    }

private:
    T* p_ = nullptr;
};

/// COM（STA）+ OLE：WIC、文件对话框要。app 已经 OleInitialize 过就只是多一次引用计数（进程退出时系统回收）。
/// 别的代码先把这条线程初始化成 MTA 时返回 RPC_E_CHANGED_MODE：WIC 照样能用，这里也算成功
inline bool ensureCom() {
    static HRESULT result = OleInitialize(nullptr);
    return SUCCEEDED(result) || result == RPC_E_CHANGED_MODE;
}

// MARK: base64（Data.base64EncodedString / Data(base64Encoded:options:.ignoreUnknownCharacters)）

inline std::string base64Encode(const std::vector<uint8_t>& data) {
    static const char* table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve((data.size() + 2) / 3 * 4);
    size_t i = 0;
    for (; i + 2 < data.size(); i += 3) {
        const uint32_t v = (uint32_t(data[i]) << 16) | (uint32_t(data[i + 1]) << 8) | data[i + 2];
        out += table[(v >> 18) & 63];
        out += table[(v >> 12) & 63];
        out += table[(v >> 6) & 63];
        out += table[v & 63];
    }
    if (i < data.size()) {
        const bool two = i + 1 < data.size();
        const uint32_t v = (uint32_t(data[i]) << 16) | (two ? uint32_t(data[i + 1]) << 8 : 0);
        out += table[(v >> 18) & 63];
        out += table[(v >> 12) & 63];
        out += two ? table[(v >> 6) & 63] : '=';
        out += '=';
    }
    return out;
}

/// 不认识的字符（换行、空格……）跳过；遇到 '=' 就算结束。剩下的位数凑不成一个字节时返回 nullopt
inline std::optional<std::vector<uint8_t>> base64Decode(const std::string& text) {
    static const auto table = [] {
        std::vector<int> t(256, -1);
        const char* alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        for (int k = 0; k < 64; ++k) t[static_cast<unsigned char>(alphabet[k])] = k;
        return t;
    }();
    std::vector<uint8_t> out;
    out.reserve(text.size() / 4 * 3);
    uint32_t buffer = 0;
    int bits = 0;
    int sextets = 0;
    for (const char ch : text) {
        if (ch == '=') break;
        const int value = table[static_cast<unsigned char>(ch)];
        if (value < 0) continue;
        buffer = (buffer << 6) | static_cast<uint32_t>(value);
        bits += 6;
        ++sextets;
        if (bits >= 8) {
            bits -= 8;
            out.push_back(static_cast<uint8_t>((buffer >> bits) & 0xFF));
        }
    }
    if (sextets % 4 == 1) return std::nullopt;
    return out;
}

// MARK: 坐标（macOS 约定：主屏左下角为原点、y 向上；单位是物理像素，和 RoamShell / WindowList 一样）

inline float primaryScreenHeight() { return static_cast<float>(GetSystemMetrics(SM_CYSCREEN)); }

inline POINT toWindowsPoint(Pt mac) {
    return {static_cast<LONG>(std::lround(mac.x)), static_cast<LONG>(std::lround(primaryScreenHeight() - mac.y))};
}

/// macOS 坐标的矩形 → Windows 屏幕像素矩形
inline RECT toWindowsRect(const Rect& r) {
    const float h = primaryScreenHeight();
    RECT out;
    out.left = static_cast<LONG>(std::lround(r.minX()));
    out.right = static_cast<LONG>(std::lround(r.maxX()));
    out.top = static_cast<LONG>(std::lround(h - r.maxY()));
    out.bottom = static_cast<LONG>(std::lround(h - r.minY()));
    return out;
}

/// NSEvent.mouseLocation
inline Pt mouseLocation() {
    POINT p = {};
    GetCursorPos(&p);
    return toMacScreen(p);
}

/// NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
inline RoamScreen screenUnderMouse() { return WindowList::screenContaining(mouseLocation()); }

// MARK: DPI（macOS 按「点」画、Retina 自动放大；Windows 是物理像素：一个点 = 显示器缩放倍数个像素）

/// 某块显示器的缩放（100% = 1）。GetDpiForMonitor 在 shcore.dll（Win8.1+），动态取，免得链接 shcore
inline float dpiScaleForMonitor(HMONITOR monitor) {
    using GetDpiForMonitorFn = HRESULT(WINAPI*)(HMONITOR, int, UINT*, UINT*);
    static GetDpiForMonitorFn fn = [] {
        HMODULE shcore = LoadLibraryW(L"shcore.dll");
        return shcore ? reinterpret_cast<GetDpiForMonitorFn>(
                            reinterpret_cast<void*>(GetProcAddress(shcore, "GetDpiForMonitor")))
                      : nullptr;
    }();
    UINT x = 0;
    UINT y = 0;
    // 0 = MDT_EFFECTIVE_DPI
    if (fn && monitor && SUCCEEDED(fn(monitor, 0, &x, &y)) && x > 0) return static_cast<float>(x) / 96.0f;
    HDC dc = GetDC(nullptr);
    const int dpi = dc ? GetDeviceCaps(dc, LOGPIXELSX) : 96;
    if (dc) ReleaseDC(nullptr, dc);
    return dpi > 0 ? static_cast<float>(dpi) / 96.0f : 1.0f;
}

/// macOS 坐标里某个点所在显示器的缩放
inline float dpiScaleAt(Pt macPoint) {
    return dpiScaleForMonitor(MonitorFromPoint(toWindowsPoint(macPoint), MONITOR_DEFAULTTONEAREST));
}

inline float dpiScaleForWindow(HWND hwnd) {
    const UINT dpi = hwnd ? GetDpiForWindow(hwnd) : 0;
    return dpi > 0 ? static_cast<float>(dpi) / 96.0f : 1.0f;
}

// MARK: 窗口类、消息分派

/// GWLP_USERDATA 里放对象指针；T 要有 LRESULT windowProc(HWND, UINT, WPARAM, LPARAM)。
/// 对象析构前先把 GWLP_USERDATA 清零再 DestroyWindow（之后的 WM_DESTROY / WM_NCDESTROY 走 DefWindowProc）
template <class T>
LRESULT CALLBACK windowProcThunk(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_NCCREATE) {
        const auto* create = reinterpret_cast<const CREATESTRUCTW*>(lp);
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    T* self = reinterpret_cast<T*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (msg == WM_NCDESTROY) SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
    // self->windowProc 里回调外面的代码时，外面可能把这个对象删掉：windowProc 回调之后不再碰成员，这里也不再碰 self
    return self ? self->windowProc(hwnd, msg, wp, lp) : DefWindowProcW(hwnd, msg, wp, lp);
}

/// 注册一次窗口类（同名的第二次直接返回 true）
inline bool registerWindowClass(const wchar_t* name, WNDPROC proc, HCURSOR cursor = nullptr, HBRUSH background = nullptr,
                                UINT style = 0) {
    WNDCLASSEXW existing = {};
    existing.cbSize = sizeof(existing);
    HINSTANCE instance = GetModuleHandleW(nullptr);
    if (GetClassInfoExW(instance, name, &existing)) return true;
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(wc);
    wc.style = style;
    wc.lpfnWndProc = proc;
    wc.hInstance = instance;
    wc.hCursor = cursor ? cursor : LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = background;
    wc.lpszClassName = name;
    return RegisterClassExW(&wc) != 0;
}

/// 拷一份回调再调：回调里把拥有它的对象删了也不会踩到正在执行的 std::function
template <class F, class... Args>
void fire(const F& callback, Args... args) {
    if (!callback) return;
    F copy = callback;
    copy(args...);
}

// MARK: 量字

/// 一块 1×1 的离屏 GDI+ 画布，只用来量字（排版要量字，又还没有窗口的时候）。要在 GdiplusStartup 之后用
class MeasureCanvas {
public:
    MeasureCanvas() : bitmap_(1, 1, PixelFormat32bppPARGB), graphics_(&bitmap_), canvas_(graphics_) {}
    Canvas& canvas() { return canvas_; }

private:
    Gdiplus::Bitmap bitmap_;
    Gdiplus::Graphics graphics_;
    GdiplusCanvas canvas_;
};

// MARK: 位图回调的上下文

/// 正在画的那块 GDI+ Graphics（DrawCanvasImage 只拿到 Canvas&，GdiplusCanvas 又不公开它的 Graphics）。
/// 渲染的地方用 ImageRenderScope 挂上；只在 UI 线程上用
inline Gdiplus::Graphics*& currentImageGraphics() {
    static Gdiplus::Graphics* graphics = nullptr;
    return graphics;
}

/// 画布的「基础变换」（建 GdiplusCanvas 时 Graphics 的世界变换）：画位图时 = CTM ∘ 基础变换
inline Gdiplus::Matrix*& currentImageBaseTransform() {
    static Gdiplus::Matrix* base = nullptr;
    return base;
}

/// 在建 GdiplusCanvas 之前建、在它析构之后析构（先声明它，再声明画布）
class ImageRenderScope {
public:
    explicit ImageRenderScope(Gdiplus::Graphics& graphics)
        : previousGraphics_(currentImageGraphics()), previousBase_(currentImageBaseTransform()) {
        graphics.GetTransform(&base_);
        currentImageGraphics() = &graphics;
        currentImageBaseTransform() = &base_;
    }
    ImageRenderScope(const ImageRenderScope&) = delete;
    ImageRenderScope& operator=(const ImageRenderScope&) = delete;
    ~ImageRenderScope() {
        currentImageGraphics() = previousGraphics_;
        currentImageBaseTransform() = previousBase_;
    }

private:
    Gdiplus::Matrix base_;
    Gdiplus::Graphics* previousGraphics_;
    Gdiplus::Matrix* previousBase_;
};

/// 读画布当前的全局透明度：Canvas::alpha() 是 protected，从派生类取成员指针是标准允许的读法（不改公共层的画布接口）
struct CanvasAlphaPeek : Canvas {
    static float of(const Canvas& canvas) {
        float (Canvas::*getter)() const = &CanvasAlphaPeek::alpha;
        return (canvas.*getter)();
    }
};

}  // namespace visit_win

// MARK: - Encoding

/// 带话里附的一张图：发出去前缩小、转成 JPEG、base64 塞进敲门消息；收到时先验尺寸再解码。
/// Swift 的 NSImage → CanvasImage（handle 里是 std::shared_ptr<Gdiplus::Bitmap>，32bpp PARGB，1 像素 = 1 点）；Data → std::vector<uint8_t>
struct VisitLetterImage {
    /// 发送时最长边（点数够在信封气泡和全屏信纸上看清，又不至于让一条消息太大）
    static constexpr int sendMaxPixel = 960;
    /// 编码后 JPEG 最大字节数：超了就继续缩小、降质量
    static constexpr size_t maxJPEGBytes = 220 * 1024;
    /// 收到的 base64 字符串最长多少（JPEG 上限的 4/3 再留点余量）；VisitMessage.drain 的单行上限要比它大
    static constexpr size_t maxEncodedLength = 320 * 1024;
    /// 收到的图声明的像素尺寸上限：防止小文件解出超大位图（解压炸弹）
    static constexpr UINT maxDecodedPixel = 4096;
    /// 收到后解码成多大（显示用，原图再大也只解这么大）
    static constexpr UINT displayMaxPixel = 1280;

    /// 把一张图压成可以发出去的 base64；压不进上限返回 nullopt
    static std::optional<std::string> encode(const CanvasImage& image) {
        Gdiplus::Bitmap* source = bitmap(image);
        if (!source) return std::nullopt;
        // 越来越小、越来越糊，直到塞得进去
        const std::pair<int, float> steps[] = {
            {sendMaxPixel, 0.78f}, {sendMaxPixel, 0.6f}, {720, 0.6f}, {540, 0.5f}, {400, 0.45f}};
        for (const auto& step : steps) {
            std::unique_ptr<Gdiplus::Bitmap> scaled = downscaled(*source, step.first);
            if (!scaled) continue;
            const std::optional<std::vector<uint8_t>> data = jpegData(*scaled, step.second);
            if (!data) continue;
            if (data->size() <= maxJPEGBytes) return visit_win::base64Encode(*data);
        }
        return std::nullopt;
    }

    /// 校验并解码同事发来的图：base64 太长、不是图片、声明的尺寸离谱都丢掉
    /// - Returns: 解码出来的原始字节（存进信箱，之后再看）
    static std::optional<std::vector<uint8_t>> validatedData(const std::string& base64) {
        if (base64.size() > maxEncodedLength) return std::nullopt;
        std::optional<std::vector<uint8_t>> data = visit_win::base64Decode(base64);
        if (!data || data->empty() || data->size() > maxJPEGBytes * 2) return std::nullopt;
        if (!image(*data)) return std::nullopt;
        return data;
    }

    /// 从收到的字节里解出一张显示用的图（只认 JPEG / PNG，像素尺寸先过一遍上限，按 EXIF 方向摆正，最长边 ≤ displayMaxPixel）
    static std::optional<CanvasImage> image(const std::vector<uint8_t>& data) {
        if (data.empty() || !visit_win::ensureCom()) return std::nullopt;
        IWICImagingFactory* factory = wicFactory();
        if (!factory) return std::nullopt;
        visit_win::ComRef<IStream> stream;
        *stream.put() = SHCreateMemStream(data.data(), static_cast<UINT>(data.size()));
        if (!stream) return std::nullopt;
        visit_win::ComRef<IWICBitmapDecoder> decoder;
        if (FAILED(factory->CreateDecoderFromStream(stream.get(), nullptr, WICDecodeMetadataCacheOnDemand,
                                                    decoder.put()))) {
            return std::nullopt;
        }
        GUID container = {};
        if (FAILED(decoder->GetContainerFormat(&container))) return std::nullopt;
        if (!IsEqualGUID(container, GUID_ContainerFormatJpeg) && !IsEqualGUID(container, GUID_ContainerFormatPng)) {
            return std::nullopt;
        }
        visit_win::ComRef<IWICBitmapFrameDecode> frame;
        if (FAILED(decoder->GetFrame(0, frame.put()))) return std::nullopt;
        UINT width = 0;
        UINT height = 0;
        // 只读头里声明的尺寸，还没解像素
        if (FAILED(frame->GetSize(&width, &height))) return std::nullopt;
        if (width == 0 || height == 0 || width > maxDecodedPixel || height > maxDecodedPixel) return std::nullopt;
        return decodeFrame(frame.get(), displayMaxPixel);
    }

    /// 在 maxSize 里等比缩放后的大小（不放大）
    static Size fittedSize(Size size, Size maxSize) { return fittedLetterImageSize(size, maxSize); }

    // MARK: Windows 专有

    /// 公共层 DrawCanvasImage 的实现：整张图拉伸画进 rect（用户坐标、y 向下），用画布当前的 CTM、裁剪，乘上画布的全局透明度。
    /// 只在 ImageRenderScope 里有效（VisitLayeredSurface::render、NotebookWindow 都挂好了）
    static void drawImage(Canvas& ctx, const CanvasImage& image, Rect rect) {
        drawBitmap(ctx, bitmap(image), rect);
    }

    static void drawBitmap(Canvas& ctx, Gdiplus::Bitmap* source, Rect rect, Rect src = {}) {
        Gdiplus::Graphics* graphics = visit_win::currentImageGraphics();
        if (!graphics || !source || !(rect.width > 0) || !(rect.height > 0)) return;
        const float alpha = std::min(1.0f, std::max(0.0f, visit_win::CanvasAlphaPeek::of(ctx)));
        if (alpha <= 0.001f) return;
        Gdiplus::Matrix saved;
        graphics->GetTransform(&saved);
        const Affine& m = ctx.ctm();
        Gdiplus::Matrix world(m.a, m.b, m.c, m.d, m.tx, m.ty);
        if (Gdiplus::Matrix* base = visit_win::currentImageBaseTransform()) world.Multiply(base, Gdiplus::MatrixOrderAppend);
        graphics->SetTransform(&world);
        const Gdiplus::InterpolationMode oldInterpolation = graphics->GetInterpolationMode();
        const Gdiplus::PixelOffsetMode oldOffset = graphics->GetPixelOffsetMode();
        graphics->SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        graphics->SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
        Gdiplus::ImageAttributes attributes;
        // 缩小时边缘不混进透明黑
        attributes.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        if (alpha < 0.999f) {
            Gdiplus::ColorMatrix matrix = {{{1, 0, 0, 0, 0},
                                            {0, 1, 0, 0, 0},
                                            {0, 0, 1, 0, 0},
                                            {0, 0, 0, alpha, 0},
                                            {0, 0, 0, 0, 1}}};
            attributes.SetColorMatrix(&matrix);
        }
        if (src.width <= 0) src = {0, 0, static_cast<float>(source->GetWidth()), static_cast<float>(source->GetHeight())};
        graphics->DrawImage(source, Gdiplus::RectF(rect.x, rect.y, rect.width, rect.height),
                            src.x, src.y, src.width, src.height, Gdiplus::UnitPixel, &attributes);
        graphics->SetInterpolationMode(oldInterpolation);
        graphics->SetPixelOffsetMode(oldOffset);
        graphics->SetTransform(&saved);
    }

    /// CanvasImage 里的 GDI+ 位图（不是这里解出来的返回 nullptr）
    static Gdiplus::Bitmap* bitmap(const CanvasImage& image) {
        if (!image.handle) return nullptr;
        return const_cast<Gdiplus::Bitmap*>(static_cast<const Gdiplus::Bitmap*>(image.handle.get()));
    }

    /// 包一张 GDI+ 位图
    static CanvasImage wrap(std::shared_ptr<Gdiplus::Bitmap> bitmap) {
        CanvasImage out;
        if (!bitmap) return out;
        out.width = static_cast<int>(bitmap->GetWidth());
        out.height = static_cast<int>(bitmap->GetHeight());
        out.handle = std::shared_ptr<const void>(bitmap, bitmap.get());
        return out;
    }

    /// 写带话时附的本地图（NSImage(contentsOf:)）：WIC 认得的格式都行，最长边缩到 ≤ displayMaxPixel（发送时反正还要缩到 960）
    static std::optional<CanvasImage> imageFromFile(const std::wstring& path) {
        if (path.empty() || !visit_win::ensureCom()) return std::nullopt;
        IWICImagingFactory* factory = wicFactory();
        if (!factory) return std::nullopt;
        visit_win::ComRef<IWICBitmapDecoder> decoder;
        if (FAILED(factory->CreateDecoderFromFilename(path.c_str(), nullptr, GENERIC_READ,
                                                      WICDecodeMetadataCacheOnDemand, decoder.put()))) {
            return std::nullopt;
        }
        visit_win::ComRef<IWICBitmapFrameDecode> frame;
        if (FAILED(decoder->GetFrame(0, frame.put()))) return std::nullopt;
        return decodeFrame(frame.get(), displayMaxPixel);
    }

    /// 内存里的一张图（剪贴板的 PNG、拼好的 BMP），格式不限
    static std::optional<CanvasImage> imageFromBytes(const void* bytes, size_t count) {
        if (!bytes || count == 0 || !visit_win::ensureCom()) return std::nullopt;
        IWICImagingFactory* factory = wicFactory();
        if (!factory) return std::nullopt;
        visit_win::ComRef<IStream> stream;
        *stream.put() = SHCreateMemStream(static_cast<const BYTE*>(bytes), static_cast<UINT>(count));
        if (!stream) return std::nullopt;
        visit_win::ComRef<IWICBitmapDecoder> decoder;
        if (FAILED(factory->CreateDecoderFromStream(stream.get(), nullptr, WICDecodeMetadataCacheOnDemand,
                                                    decoder.put()))) {
            return std::nullopt;
        }
        visit_win::ComRef<IWICBitmapFrameDecode> frame;
        if (FAILED(decoder->GetFrame(0, frame.put()))) return std::nullopt;
        return decodeFrame(frame.get(), displayMaxPixel);
    }

    /// VisitComposePasteWatcher.pastedImage：剪贴板里有图、而且不是一段字（复制了字就照常粘贴到输入框）。
    /// 依次认：复制的图片文件（CF_HDROP）→ 浏览器 / 截图工具放的 "PNG" → 位图（CF_DIB / CF_DIBV5）
    static std::optional<CanvasImage> pastedImage(HWND owner) {
        if (IsClipboardFormatAvailable(CF_UNICODETEXT) || IsClipboardFormatAvailable(CF_TEXT)) return std::nullopt;
        if (!OpenClipboard(owner)) return std::nullopt;
        struct Closer {
            ~Closer() { CloseClipboard(); }
        } closer;
        if (HANDLE drop = GetClipboardData(CF_HDROP)) {
            const std::wstring path = firstDroppedFile(static_cast<HDROP>(drop));
            if (!path.empty()) return imageFromFile(path);
        }
        static const UINT pngFormat = RegisterClipboardFormatW(L"PNG");
        if (pngFormat) {
            if (HANDLE png = GetClipboardData(pngFormat)) {
                if (auto decoded = imageFromGlobal(png, false)) return decoded;
            }
        }
        // CF_DIB 优先：32 位 BI_RGB 当不透明解（截图常把 alpha 填 0，按 V5 的 alpha 解出来会是一整张透明图）
        if (HANDLE dib = GetClipboardData(CF_DIB)) {
            if (auto decoded = imageFromGlobal(dib, true)) return decoded;
        }
        if (HANDLE dib = GetClipboardData(CF_DIBV5)) {
            if (auto decoded = imageFromGlobal(dib, true)) return decoded;
        }
        return std::nullopt;
    }

    /// 拖进来 / 剪贴板里的第一个文件
    static std::wstring firstDroppedFile(HDROP drop) {
        if (!drop || DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0) == 0) return {};
        const UINT length = DragQueryFileW(drop, 0, nullptr, 0);
        std::wstring path(length + 1, L'\0');
        DragQueryFileW(drop, 0, &path[0], length + 1);
        path.resize(length);
        return path;
    }

    /// 存储时没有原始字节（不是收到的图）就编成 PNG（VisitImageViewer.pngData）
    static std::optional<std::vector<uint8_t>> pngData(const CanvasImage& image) {
        Gdiplus::Bitmap* source = bitmap(image);
        if (!source) return std::nullopt;
        const UINT width = source->GetWidth();
        const UINT height = source->GetHeight();
        Gdiplus::Rect rect(0, 0, static_cast<INT>(width), static_cast<INT>(height));
        Gdiplus::BitmapData bits;
        // GDI+ 把预乘的 PARGB 换回直通 ARGB = WIC 的 32bppBGRA
        if (source->LockBits(&rect, Gdiplus::ImageLockModeRead, PixelFormat32bppARGB, &bits) != Gdiplus::Ok) {
            return std::nullopt;
        }
        std::optional<std::vector<uint8_t>> out =
            encodeBits(GUID_ContainerFormatPng, GUID_WICPixelFormat32bppBGRA, width, height, bits, std::nullopt);
        source->UnlockBits(&bits);
        return out;
    }

private:
    static IWICImagingFactory* wicFactory() {
        // 故意不 Release：进程退出时 COM 已经收摊，静态析构里再 Release 反而危险
        static IWICImagingFactory* factory = nullptr;
        if (!factory && visit_win::ensureCom()) {
            CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_IWICImagingFactory,
                             reinterpret_cast<void**>(&factory));
        }
        return factory;
    }

    /// EXIF 方向 → WIC 的翻转旋转（CGImageSourceCreateThumbnailWithTransform）。先转 90° 再翻
    static WICBitmapTransformOptions orientationTransform(IWICBitmapFrameDecode* frame) {
        visit_win::ComRef<IWICMetadataQueryReader> reader;
        if (FAILED(frame->GetMetadataQueryReader(reader.put())) || !reader) return WICBitmapTransformRotate0;
        PROPVARIANT value;
        PropVariantInit(&value);
        USHORT orientation = 1;
        if (SUCCEEDED(reader->GetMetadataByName(L"System.Photo.Orientation", &value)) && value.vt == VT_UI2) {
            orientation = value.uiVal;
        }
        PropVariantClear(&value);
        switch (orientation) {
            case 2: return WICBitmapTransformFlipHorizontal;
            case 3: return WICBitmapTransformRotate180;
            case 4: return WICBitmapTransformFlipVertical;
            case 5: return static_cast<WICBitmapTransformOptions>(WICBitmapTransformRotate90 | WICBitmapTransformFlipHorizontal);
            case 6: return WICBitmapTransformRotate90;
            case 7: return static_cast<WICBitmapTransformOptions>(WICBitmapTransformRotate90 | WICBitmapTransformFlipVertical);
            case 8: return WICBitmapTransformRotate270;
            default: return WICBitmapTransformRotate0;
        }
    }

    /// 解一帧：最长边缩到 ≤ maxPixel（不放大）→ 摆正方向 → 32bpp 预乘 BGRA → GDI+ PARGB 位图（GDI+ 自己管内存）
    static std::optional<CanvasImage> decodeFrame(IWICBitmapFrameDecode* frame, UINT maxPixel) {
        IWICImagingFactory* factory = wicFactory();
        if (!factory || !frame) return std::nullopt;
        UINT width = 0;
        UINT height = 0;
        if (FAILED(frame->GetSize(&width, &height)) || width == 0 || height == 0) return std::nullopt;
        IWICBitmapSource* source = frame;
        visit_win::ComRef<IWICBitmapScaler> scaler;
        const UINT longest = std::max(width, height);
        if (longest > maxPixel) {
            const double scale = static_cast<double>(maxPixel) / static_cast<double>(longest);
            const UINT w = std::max<UINT>(1, static_cast<UINT>(std::lround(width * scale)));
            const UINT h = std::max<UINT>(1, static_cast<UINT>(std::lround(height * scale)));
            // WICBitmapInterpolationModeHighQualityCubic（= 4，Win10 起才有，MinGW 的头里没有这个名字）；不认就退回 Fant
            const auto highQualityCubic = static_cast<WICBitmapInterpolationMode>(4);
            if (FAILED(factory->CreateBitmapScaler(scaler.put()))) return std::nullopt;
            if (FAILED(scaler->Initialize(source, w, h, highQualityCubic)) &&
                FAILED(scaler->Initialize(source, w, h, WICBitmapInterpolationModeFant))) {
                return std::nullopt;
            }
            source = scaler.get();
        }
        visit_win::ComRef<IWICBitmapFlipRotator> rotator;
        const WICBitmapTransformOptions transform = orientationTransform(frame);
        if (transform != WICBitmapTransformRotate0) {
            if (SUCCEEDED(factory->CreateBitmapFlipRotator(rotator.put())) &&
                SUCCEEDED(rotator->Initialize(source, transform))) {
                source = rotator.get();
            }
        }
        visit_win::ComRef<IWICFormatConverter> converter;
        if (FAILED(factory->CreateFormatConverter(converter.put())) ||
            FAILED(converter->Initialize(source, GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone, nullptr, 0,
                                         WICBitmapPaletteTypeMedianCut))) {
            return std::nullopt;
        }
        UINT outW = 0;
        UINT outH = 0;
        if (FAILED(converter->GetSize(&outW, &outH)) || outW == 0 || outH == 0) return std::nullopt;
        auto result = std::make_shared<Gdiplus::Bitmap>(static_cast<INT>(outW), static_cast<INT>(outH),
                                                        PixelFormat32bppPARGB);
        if (result->GetLastStatus() != Gdiplus::Ok) return std::nullopt;
        Gdiplus::Rect rect(0, 0, static_cast<INT>(outW), static_cast<INT>(outH));
        Gdiplus::BitmapData bits;
        if (result->LockBits(&rect, Gdiplus::ImageLockModeWrite, PixelFormat32bppPARGB, &bits) != Gdiplus::Ok) {
            return std::nullopt;
        }
        const UINT stride = static_cast<UINT>(std::abs(bits.Stride));
        const HRESULT copied =
            converter->CopyPixels(nullptr, stride, stride * outH, static_cast<BYTE*>(bits.Scan0));
        result->UnlockBits(&bits);
        if (FAILED(copied)) return std::nullopt;
        return wrap(std::move(result));
    }

    /// GlobalAlloc 的一块（剪贴板数据）解成图；isDIB 时前面补一个 BITMAPFILEHEADER 拼成 .bmp 再交给 WIC
    static std::optional<CanvasImage> imageFromGlobal(HANDLE global, bool isDIB) {
        const SIZE_T size = GlobalSize(global);
        const void* data = GlobalLock(global);
        if (!data || size == 0) {
            if (data) GlobalUnlock(global);
            return std::nullopt;
        }
        std::optional<CanvasImage> out;
        if (!isDIB) {
            out = imageFromBytes(data, size);
        } else if (size >= sizeof(BITMAPINFOHEADER)) {
            const auto* header = static_cast<const BITMAPINFOHEADER*>(data);
            DWORD offset = header->biSize;
            if (header->biSize == sizeof(BITMAPINFOHEADER) && header->biCompression == BI_BITFIELDS) offset += 12;
            const DWORD colors =
                header->biClrUsed ? header->biClrUsed : (header->biBitCount <= 8 ? (1u << header->biBitCount) : 0);
            offset += colors * 4;
            BITMAPFILEHEADER file = {};
            file.bfType = 0x4D42;  // "BM"
            file.bfSize = static_cast<DWORD>(sizeof(file) + size);
            file.bfOffBits = static_cast<DWORD>(sizeof(file) + offset);
            std::vector<uint8_t> bmp(sizeof(file) + size);
            std::memcpy(bmp.data(), &file, sizeof(file));
            std::memcpy(bmp.data() + sizeof(file), data, size);
            out = imageFromBytes(bmp.data(), bmp.size());
        }
        GlobalUnlock(global);
        return out;
    }

    /// 缩到最长边 ≤ maxPixel（不放大），24 位不透明：JPEG 没有透明，透明的地方垫白底（截图、贴纸常有透明边）
    static std::unique_ptr<Gdiplus::Bitmap> downscaled(Gdiplus::Bitmap& image, int maxPixel) {
        const INT srcW = static_cast<INT>(image.GetWidth());
        const INT srcH = static_cast<INT>(image.GetHeight());
        if (srcW <= 0 || srcH <= 0) return nullptr;
        const float longest = static_cast<float>(std::max(srcW, srcH));
        const float scale = std::min(1.0f, static_cast<float>(maxPixel) / std::max(1.0f, longest));
        const INT w = std::max(1, static_cast<INT>(std::lround(srcW * scale)));
        const INT h = std::max(1, static_cast<INT>(std::lround(srcH * scale)));
        auto out = std::make_unique<Gdiplus::Bitmap>(w, h, PixelFormat24bppRGB);
        if (out->GetLastStatus() != Gdiplus::Ok) return nullptr;
        Gdiplus::Graphics g(out.get());
        g.Clear(Gdiplus::Color(255, 255, 255, 255));
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
        g.SetCompositingQuality(Gdiplus::CompositingQualityHighQuality);
        Gdiplus::ImageAttributes attributes;
        attributes.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        g.DrawImage(&image, Gdiplus::Rect(0, 0, w, h), 0, 0, srcW, srcH, Gdiplus::UnitPixel, &attributes);
        return out;
    }

    static std::optional<std::vector<uint8_t>> jpegData(Gdiplus::Bitmap& image, float quality) {
        const UINT width = image.GetWidth();
        const UINT height = image.GetHeight();
        Gdiplus::Rect rect(0, 0, static_cast<INT>(width), static_cast<INT>(height));
        Gdiplus::BitmapData bits;
        // GDI+ 的 24bppRGB 在内存里是 B、G、R = WIC 的 24bppBGR
        if (image.LockBits(&rect, Gdiplus::ImageLockModeRead, PixelFormat24bppRGB, &bits) != Gdiplus::Ok) {
            return std::nullopt;
        }
        std::optional<std::vector<uint8_t>> out =
            encodeBits(GUID_ContainerFormatJpeg, GUID_WICPixelFormat24bppBGR, width, height, bits, quality);
        image.UnlockBits(&bits);
        return out;
    }

    /// 用 WIC 把一块锁好的像素编成 JPEG / PNG（quality 只对 JPEG 有用）
    static std::optional<std::vector<uint8_t>> encodeBits(const GUID& container, const WICPixelFormatGUID& format,
                                                          UINT width, UINT height, const Gdiplus::BitmapData& bits,
                                                          std::optional<float> quality) {
        IWICImagingFactory* factory = wicFactory();
        if (!factory || bits.Stride <= 0) return std::nullopt;
        visit_win::ComRef<IStream> stream;
        if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, stream.put()))) return std::nullopt;
        visit_win::ComRef<IWICBitmapEncoder> encoder;
        if (FAILED(factory->CreateEncoder(container, nullptr, encoder.put())) ||
            FAILED(encoder->Initialize(stream.get(), WICBitmapEncoderNoCache))) {
            return std::nullopt;
        }
        visit_win::ComRef<IWICBitmapFrameEncode> frame;
        visit_win::ComRef<IPropertyBag2> properties;
        if (FAILED(encoder->CreateNewFrame(frame.put(), properties.put()))) return std::nullopt;
        if (quality && properties) {
            wchar_t name[] = L"ImageQuality";
            PROPBAG2 option = {};
            option.pstrName = name;
            VARIANT value;
            std::memset(&value, 0, sizeof(value));
            value.vt = VT_R4;
            value.fltVal = std::min(1.0f, std::max(0.0f, *quality));
            properties->Write(1, &option, &value);
        }
        if (FAILED(frame->Initialize(properties.get())) || FAILED(frame->SetSize(width, height))) return std::nullopt;
        WICPixelFormatGUID pixelFormat = format;
        if (FAILED(frame->SetPixelFormat(&pixelFormat)) || !IsEqualGUID(pixelFormat, format)) return std::nullopt;
        const UINT stride = static_cast<UINT>(bits.Stride);
        if (FAILED(frame->WritePixels(height, stride, stride * height, static_cast<BYTE*>(bits.Scan0))) ||
            FAILED(frame->Commit()) || FAILED(encoder->Commit())) {
            return std::nullopt;
        }
        STATSTG stat = {};
        if (FAILED(stream->Stat(&stat, STATFLAG_NONAME))) return std::nullopt;
        const ULONGLONG size = stat.cbSize.QuadPart;
        if (size == 0 || size > 64ull * 1024 * 1024) return std::nullopt;
        LARGE_INTEGER zero = {};
        if (FAILED(stream->Seek(zero, STREAM_SEEK_SET, nullptr))) return std::nullopt;
        std::vector<uint8_t> out(static_cast<size_t>(size));
        ULONG read = 0;
        if (FAILED(stream->Read(out.data(), static_cast<ULONG>(size), &read)) || read != size) return std::nullopt;
        return out;
    }
};

// MARK: - Layered Surface

/// 串门的透明窗口共用的那一层：WS_EX_LAYERED + UpdateLayeredWindow（每像素 alpha）、置顶、不进任务栏、不抢焦点。
///   · 点击：全透明的像素系统自己让点击穿透到下面的窗口（任何进程的），所以气泡四周的透明边、加急一开始没压暗时都点得穿；
///     要整块穿透（淡出那一下、客人猫没被悬停够时）用 setClickThrough(true)（WS_EX_TRANSPARENT）
///   · 鼠标：转发进入 / 移动 / 离开（TrackMouseEvent）/ 按下 / 抬起 / 右键，坐标是视图坐标（点，y 向下 = 客户区像素 ÷ scale）
///   · WM_MOUSEACTIVATE → MA_NOACTIVATE：点了也不抢焦点，你照样能接着打字
///   · 淡入淡出：自己的 WM_TIMER（菜单、对话框的模态循环里也照样走），走完调 completion
///   · setNeedsDisplay()：PostMessage 一次，回到消息循环时调 onDisplay（NSView.needsDisplay 的替身，同一轮里只重画一次）
/// 回调里外面可能把这个对象删掉：所有回调都是「最后一步」调（先拷一份 std::function），调完不再碰成员
class VisitLayeredSurface {
public:
    std::function<void(Pt)> onMouseEntered;
    std::function<void(Pt)> onMouseMoved;
    std::function<void()> onMouseExited;
    std::function<void(Pt)> onMouseDown;
    std::function<void(HWND)> onButton;
    std::function<void(Pt)> onMouseUp;
    std::function<void(Pt)> onRightMouseDown;
    /// setNeedsDisplay 之后回到消息循环时调
    std::function<void()> onDisplay;

    explicit VisitLayeredSurface(bool clickThrough = false) : clickThrough_(clickThrough) {}
    VisitLayeredSurface(const VisitLayeredSurface&) = delete;
    VisitLayeredSurface& operator=(const VisitLayeredSurface&) = delete;

    ~VisitLayeredSurface() {
        if (hwnd_) {
            KillTimer(hwnd_, kFadeTimer);
            if (GetCapture() == hwnd_) ReleaseCapture();
            SetWindowLongPtrW(hwnd_, GWLP_USERDATA, 0);
            DestroyWindow(hwnd_);
            hwnd_ = nullptr;
        }
        destroyBuffer();
    }

    /// 在 screenRect（Windows 屏幕像素）画一帧并推上屏幕（不改显隐）。draw 拿到的画布已经 scaleBy(scale)：按点画，y 向下
    bool render(const RECT& screenRect, float scale, const std::function<void(Canvas&)>& draw) {
        const int w = std::max(1, static_cast<int>(screenRect.right - screenRect.left));
        const int h = std::max(1, static_cast<int>(screenRect.bottom - screenRect.top));
        if (!ensureWindow()) return false;
        ensureBuffer(w, h);
        if (!memDC_ || !bits_) return false;
        scale_ = scale > 0 ? scale : 1;
        {
            Gdiplus::Bitmap bitmap(w, h, w * 4, PixelFormat32bppPARGB, static_cast<BYTE*>(bits_));
            Gdiplus::Graphics graphics(&bitmap);
            // ctx.clear(bounds)
            graphics.Clear(Gdiplus::Color(0, 0, 0, 0));
            visit_win::ImageRenderScope scope(graphics);
            GdiplusCanvas canvas(graphics);
            canvas.saveGState();
            canvas.scaleBy(scale_, scale_);
            draw(canvas);
            canvas.restoreGState();
        }
        frame_ = screenRect;
        hasContent_ = true;
        return push();
    }

    /// NSWindow.alphaValue（整块的透明度，不重画）
    void setAlpha(float alpha, bool pushNow = true) {
        alpha_ = std::min(1.0f, std::max(0.0f, alpha));
        if (pushNow) push();
    }
    float alpha() const { return alpha_; }

    /// NSAnimationContext.runAnimationGroup { animator().alphaValue = to }（ease-in-ease-out）
    void fade(float to, double duration, std::function<void()> completion = nullptr) {
        if (!ensureWindow()) return;
        fadeFrom_ = alpha_;
        fadeTo_ = std::min(1.0f, std::max(0.0f, to));
        fadeStart_ = mediaTime();
        fadeDuration_ = std::max(0.0, duration);
        fadeCompletion_ = std::move(completion);
        fading_ = true;
        SetTimer(hwnd_, kFadeTimer, 15, nullptr);
    }

    bool isFading() const { return fading_; }

    /// orderFrontRegardless：不抢焦点地显示，提到最上层（置顶窗口里）
    void orderFront() {
        if (!hwnd_ || !hasContent_) return;
        if (!IsWindowVisible(hwnd_)) ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
        raiseAboveAll();
    }

    /// 每帧调：只在被别的程序的窗口（全屏视频、游戏）压住时才提上去。
    /// 不能每帧无条件提：自家几扇置顶窗口轮流抢最上面，叠在一起时会一闪一闪
    void raise() {
        if (hwnd_) raiseIfCovered(hwnd_);
    }

    /// 明确要压在自家别的窗口上面时（全屏信纸弹出后客人猫坐到它前面）：无条件提到最上面
    void raiseAboveAll() {
        if (hwnd_) SetWindowPos(hwnd_, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }

    /// orderOut
    void hide() {
        if (!hwnd_) return;
        if (GetCapture() == hwnd_) ReleaseCapture();
        if (IsWindowVisible(hwnd_)) ShowWindow(hwnd_, SW_HIDE);
        tracking_ = false;
    }

    bool isVisible() const { return hwnd_ && IsWindowVisible(hwnd_); }

    /// ignoresMouseEvents
    void setClickThrough(bool on) {
        clickThrough_ = on;
        if (!hwnd_) return;
        LONG_PTR ex = GetWindowLongPtrW(hwnd_, GWL_EXSTYLE);
        const LONG_PTR next = on ? (ex | WS_EX_TRANSPARENT) : (ex & ~static_cast<LONG_PTR>(WS_EX_TRANSPARENT));
        if (next != ex) SetWindowLongPtrW(hwnd_, GWL_EXSTYLE, next);
        if (on && GetCapture() == hwnd_) ReleaseCapture();
    }
    bool clickThrough() const { return clickThrough_; }

    /// NSCursor.pointingHand.set() / NSCursor.arrow.set()：鼠标正在窗口上就马上换
    void setPointingHand(bool on) {
        pointingHand_ = on;
        if (tracking_) SetCursor(LoadCursorW(nullptr, on ? IDC_HAND : IDC_ARROW));
    }

    /// 读屏念的窗口名（setAccessibilityLabel）
    void setTitle(const std::string& utf8) {
        title_ = visit_win::widen(utf8);
        if (hwnd_) SetWindowTextW(hwnd_, title_.c_str());
    }

    /// 让读屏软件知道冒出来一个提醒（NSAccessibility.announcementRequested 的近似：Narrator 会念窗口名）
    void announce() {
        if (hwnd_) NotifyWinEvent(EVENT_SYSTEM_ALERT, hwnd_, OBJID_WINDOW, CHILDID_SELF);
    }

    /// 回到消息循环时调一次 onDisplay（同一轮里多次只调一次）
    void setNeedsDisplay() {
        if (displayPosted_ || !ensureWindow()) return;
        displayPosted_ = PostMessageW(hwnd_, kDisplayMessage, 0, 0) != FALSE;
    }

    HWND handle() const { return hwnd_; }
    float scale() const { return scale_; }
    const RECT& frame() const { return frame_; }

    /// 拥有者要放手、窗口却还在淡出：交给一个静态列表，淡完自己收起、删掉（Swift 的收尾闭包强引用 self 的那一招）。
    /// 不在淡出（或正在淡入）就直接删
    static void releaseAfterFade(std::unique_ptr<VisitLayeredSurface> surface) {
        if (!surface) return;
        surface->onMouseEntered = nullptr;
        surface->onMouseMoved = nullptr;
        surface->onMouseExited = nullptr;
        surface->onButton = nullptr;
        surface->onMouseDown = nullptr;
        surface->onMouseUp = nullptr;
        surface->onRightMouseDown = nullptr;
        surface->onDisplay = nullptr;
        if (surface->fading_ && surface->fadeTo_ <= 0.001f && surface->isVisible()) {
            surface->fadeCompletion_ = nullptr;
            surface->parked_ = true;
            surface->setClickThrough(true);
            parkedSurfaces().push_back(std::move(surface));
        }
    }

    LRESULT windowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
        switch (msg) {
            case WM_DRAWITEM:
                // UI Automation buttons have an existing layered drawing.
                if (onButton) return TRUE;
                break;
            case WM_COMMAND:
                if (onButton && lp && HIWORD(wp)==BN_CLICKED) {
                    visit_win::fire(onButton,reinterpret_cast<HWND>(lp));
                    return 0;
                }
                break;
            case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
            case WM_SETCURSOR:
                if (LOWORD(lp) == HTCLIENT) {
                    SetCursor(LoadCursorW(nullptr, pointingHand_ ? IDC_HAND : IDC_ARROW));
                    return TRUE;
                }
                break;
            case WM_MOUSEMOVE: {
                const Pt pt = viewPoint(lp);
                if (!tracking_) {
                    TRACKMOUSEEVENT track = {};
                    track.cbSize = sizeof(track);
                    track.dwFlags = TME_LEAVE;
                    track.hwndTrack = hwnd;
                    tracking_ = TrackMouseEvent(&track) != FALSE;
                    visit_win::fire(onMouseEntered, pt);
                } else {
                    visit_win::fire(onMouseMoved, pt);
                }
                return 0;
            }
            case WM_MOUSELEAVE:
                tracking_ = false;
                visit_win::fire(onMouseExited);
                return 0;
            case WM_LBUTTONDOWN:
                SetCapture(hwnd);
                visit_win::fire(onMouseDown, viewPoint(lp));
                return 0;
            case WM_LBUTTONUP:
                if (GetCapture() == hwnd) ReleaseCapture();
                visit_win::fire(onMouseUp, viewPoint(lp));
                return 0;
            case WM_RBUTTONDOWN:
                visit_win::fire(onRightMouseDown, viewPoint(lp));
                return 0;
            case WM_RBUTTONUP:
                // 不要 WM_CONTEXTMENU
                return 0;
            case WM_TIMER:
                if (wp == kFadeTimer) {
                    stepFade();
                    return 0;
                }
                break;
            default:
                if (msg == kDisplayMessage) {
                    displayPosted_ = false;
                    visit_win::fire(onDisplay);
                    return 0;
                }
                break;
        }
        return DefWindowProcW(hwnd, msg, wp, lp);
    }

private:
    static constexpr const wchar_t* kClass = L"CoolCatVisitSurface";
    static constexpr UINT_PTR kFadeTimer = 1;
    static constexpr UINT kDisplayMessage = WM_APP + 0x51;

    static std::vector<std::unique_ptr<VisitLayeredSurface>>& parkedSurfaces() {
        // 故意不析构：进程退出时窗口已经没了，静态析构里再 DestroyWindow 没意义
        static auto* list = new std::vector<std::unique_ptr<VisitLayeredSurface>>();
        return *list;
    }

    Pt viewPoint(LPARAM lp) const {
        return {static_cast<float>(GET_X_LPARAM(lp)) / scale_, static_cast<float>(GET_Y_LPARAM(lp)) / scale_};
    }

    bool ensureWindow() {
        if (hwnd_) return true;
        visit_win::registerWindowClass(kClass, &visit_win::windowProcThunk<VisitLayeredSurface>);
        // 不进任务栏和 Alt+Tab（WS_EX_TOOLWINDOW）、不抢焦点（WS_EX_NOACTIVATE）、置顶（.floating / .statusBar）
        const DWORD ex = WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE |
                         (clickThrough_ ? WS_EX_TRANSPARENT : 0);
        hwnd_ = CreateWindowExW(ex, kClass, title_.c_str(), WS_POPUP, 0, 0, 1, 1, nullptr, nullptr,
                                GetModuleHandleW(nullptr), this);
        return hwnd_ != nullptr;
    }

    bool push() {
        if (!hwnd_ || !memDC_ || !hasContent_) return false;
        POINT dst = {frame_.left, frame_.top};
        SIZE size = {bufW_, bufH_};
        POINT src = {0, 0};
        BLENDFUNCTION blend = {};
        blend.BlendOp = AC_SRC_OVER;
        blend.SourceConstantAlpha = static_cast<BYTE>(std::lround(alpha_ * 255));
        blend.AlphaFormat = AC_SRC_ALPHA;
        HDC screenDC = GetDC(nullptr);
        const BOOL ok = UpdateLayeredWindow(hwnd_, screenDC, &dst, &size, memDC_, &src, 0, &blend, ULW_ALPHA);
        ReleaseDC(nullptr, screenDC);
        if (!ok) {
            // 锁屏 / 显示器重连后表面丢了：下一帧重建
            destroyBuffer();
        }
        return ok != FALSE;
    }

    void stepFade() {
        const double t = fadeDuration_ > 0 ? std::min(1.0, (mediaTime() - fadeStart_) / fadeDuration_) : 1.0;
        const double eased = t * t * (3 - 2 * t);
        alpha_ = static_cast<float>(fadeFrom_ + (fadeTo_ - fadeFrom_) * eased);
        push();
        if (t < 1) return;
        KillTimer(hwnd_, kFadeTimer);
        fading_ = false;
        if (parked_) {
            hide();
            releaseParked(this);
            return;  // this 已经删了
        }
        std::function<void()> done = std::move(fadeCompletion_);
        fadeCompletion_ = nullptr;
        if (done) done();  // 最后一步：完成回调里可能删掉 this
    }

    static void releaseParked(VisitLayeredSurface* surface) {
        auto& list = parkedSurfaces();
        for (auto it = list.begin(); it != list.end(); ++it) {
            if (it->get() == surface) {
                std::unique_ptr<VisitLayeredSurface> doomed = std::move(*it);
                list.erase(it);
                return;  // doomed 在这里析构
            }
        }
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
        hasContent_ = false;
    }

    HWND hwnd_ = nullptr;
    HDC memDC_ = nullptr;
    HBITMAP bitmap_ = nullptr;
    HBITMAP oldBitmap_ = nullptr;
    void* bits_ = nullptr;
    int bufW_ = 0;
    int bufH_ = 0;
    bool hasContent_ = false;
    RECT frame_ = {};
    float scale_ = 1;
    float alpha_ = 1;
    bool clickThrough_ = false;
    bool pointingHand_ = false;
    bool tracking_ = false;
    bool displayPosted_ = false;
    std::wstring title_;
    // 淡入淡出
    bool fading_ = false;
    bool parked_ = false;
    float fadeFrom_ = 0;
    float fadeTo_ = 0;
    double fadeStart_ = 0;
    double fadeDuration_ = 0;
    std::function<void()> fadeCompletion_;
};

// MARK: - Viewer

/// 点带话里的图：放大看，可以另存一份（普通的置顶小窗口，有标题栏和关闭钮）
class VisitImageViewer {
public:
    /// 单例故意不析构（静态析构在 GdiplusShutdown 之后，那时再删 GDI+ 位图会崩）；关窗就放掉图
    static VisitImageViewer& shared() {
        static auto* viewer = new VisitImageViewer();
        return *viewer;
    }

    /// - Parameter data: 收到的原始字节（存储时原样写出去）
    void show(const CanvasImage& image, std::optional<std::vector<uint8_t>> data, const std::string& sender) {
        // 已经开着一张：先关（WM_DESTROY 会清掉手上的图），再换新的
        if (hwnd_) DestroyWindow(hwnd_);
        image_ = image;
        data_ = std::move(data);
        sender_ = sender;
        const RoamScreen screen = visit_win::screenUnderMouse();
        const Rect& visible = screen.visibleFrame;
        const float scale = visit_win::dpiScaleAt({visible.midX(), visible.midY()});
        // 换成点算（和 Swift 一样），最后再乘回像素
        const Size visiblePt{visible.width / scale, visible.height / scale};
        imageSize_ = VisitLetterImage::fittedSize(
            Size{static_cast<float>(image.width), static_cast<float>(image.height)},
            Size{visiblePt.width * 0.7f, visiblePt.height * 0.7f - kBarHeight});
        contentSize_ = Size{std::max(280.0f, imageSize_.width), imageSize_.height + kBarHeight};

        visit_win::registerWindowClass(kClass, &visit_win::windowProcThunk<VisitImageViewer>, nullptr,
                                       reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1), CS_HREDRAW | CS_VREDRAW);
        const std::wstring title = visit_win::widen("「" + sender + "」带来的图片");
        const DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU;
        const DWORD ex = WS_EX_TOPMOST | WS_EX_DLGMODALFRAME;
        const POINT center = visit_win::toWindowsPoint({visible.midX(), visible.midY()});
        hwnd_ = CreateWindowExW(ex, kClass, title.c_str(), style, center.x, center.y, 100, 100, nullptr, nullptr,
                                GetModuleHandleW(nullptr), this);
        if (!hwnd_) return;
        layout(center);
        ShowWindow(hwnd_, SW_SHOW);
        SetForegroundWindow(hwnd_);
    }

    void close() {
        if (hwnd_) DestroyWindow(hwnd_);
    }

    bool isVisible() const { return hwnd_ && IsWindowVisible(hwnd_); }

    LRESULT windowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
        switch (msg) {
            case WM_PAINT: {
                PAINTSTRUCT ps;
                HDC dc = BeginPaint(hwnd, &ps);
                paint(dc);
                EndPaint(hwnd, &ps);
                return 0;
            }
            case WM_COMMAND:
                if (LOWORD(wp) == kSaveID && HIWORD(wp) == BN_CLICKED) {
                    saveImage();
                    return 0;
                }
                break;
            case WM_KEYDOWN:
                if (wp == VK_ESCAPE) {
                    DestroyWindow(hwnd);
                    return 0;
                }
                break;
            case WM_DPICHANGED: {
                const RECT* suggested = reinterpret_cast<const RECT*>(lp);
                layout(POINT{(suggested->left + suggested->right) / 2, (suggested->top + suggested->bottom) / 2});
                return 0;
            }
            case WM_DESTROY:
                // 关掉就放手，图片不在内存里多留
                image_ = CanvasImage{};
                data_.reset();
                if (font_) DeleteObject(font_);
                font_ = nullptr;
                saveButton_ = nullptr;
                hwnd_ = nullptr;
                return 0;
            default: break;
        }
        return DefWindowProcW(hwnd, msg, wp, lp);
    }

private:
    static constexpr const wchar_t* kClass = L"CoolCatVisitImageViewer";
    static constexpr int kSaveID = 101;
    /// 底下放「存储…」那一条有多高（点）
    static constexpr float kBarHeight = 44;

    VisitImageViewer() = default;

    /// 按当前窗口的 DPI 摆窗口大小、按钮；center 是屏幕上的中心点
    void layout(POINT center) {
        const float scale = visit_win::dpiScaleForWindow(hwnd_);
        const int clientW = static_cast<int>(std::lround(contentSize_.width * scale));
        const int clientH = static_cast<int>(std::lround(contentSize_.height * scale));
        RECT rect = {0, 0, clientW, clientH};
        AdjustWindowRectExForDpi(&rect, static_cast<DWORD>(GetWindowLongPtrW(hwnd_, GWL_STYLE)), FALSE,
                                 static_cast<DWORD>(GetWindowLongPtrW(hwnd_, GWL_EXSTYLE)), GetDpiForWindow(hwnd_));
        const int w = rect.right - rect.left;
        const int h = rect.bottom - rect.top;
        SetWindowPos(hwnd_, nullptr, center.x - w / 2, center.y - h / 2, w, h, SWP_NOZORDER | SWP_NOACTIVATE);

        if (font_) DeleteObject(font_);
        font_ = CreateFontW(-static_cast<int>(std::lround(13 * scale)), 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                            DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                            DEFAULT_PITCH, L"Microsoft YaHei UI");
        const int buttonW = static_cast<int>(std::lround(84 * scale));
        const int buttonH = static_cast<int>(std::lround(28 * scale));
        const int x = clientW - buttonW - static_cast<int>(std::lround(12 * scale));
        const int y = clientH - buttonH - static_cast<int>(std::lround(8 * scale));
        if (!saveButton_) {
            saveButton_ = CreateWindowExW(0, L"BUTTON", L"存储…", WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_PUSHBUTTON,
                                          x, y, buttonW, buttonH, hwnd_, reinterpret_cast<HMENU>(kSaveID),
                                          GetModuleHandleW(nullptr), nullptr);
        } else {
            SetWindowPos(saveButton_, nullptr, x, y, buttonW, buttonH, SWP_NOZORDER | SWP_NOACTIVATE);
        }
        SendMessageW(saveButton_, WM_SETFONT, reinterpret_cast<WPARAM>(font_), TRUE);
        InvalidateRect(hwnd_, nullptr, TRUE);
    }

    void paint(HDC dc) {
        Gdiplus::Bitmap* bitmap = VisitLetterImage::bitmap(image_);
        if (!bitmap) return;
        const float scale = visit_win::dpiScaleForWindow(hwnd_);
        RECT client = {};
        GetClientRect(hwnd_, &client);
        const float w = imageSize_.width * scale;
        const float h = imageSize_.height * scale;
        // NSImageView 在内容上方（y = 44 起，macOS 坐标向上）= Windows 里从顶上开始、底下留 44 点
        const float x = (static_cast<float>(client.right) - w) / 2;
        Gdiplus::Graphics g(dc);
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
        Gdiplus::ImageAttributes attributes;
        attributes.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        g.DrawImage(bitmap, Gdiplus::RectF(x, 0, w, h), 0, 0, static_cast<Gdiplus::REAL>(bitmap->GetWidth()),
                    static_cast<Gdiplus::REAL>(bitmap->GetHeight()), Gdiplus::UnitPixel, &attributes);
    }

    void saveImage() {
        std::optional<std::vector<uint8_t>> bytes = data_;
        if (!bytes) bytes = VisitLetterImage::pngData(image_);
        if (!bytes || !hwnd_ || !visit_win::ensureCom()) return;
        const bool isJPEG = data_.has_value();
        visit_win::ComRef<IFileSaveDialog> dialog;
        if (FAILED(CoCreateInstance(CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER, IID_IFileSaveDialog,
                                    reinterpret_cast<void**>(dialog.put())))) {
            return;
        }
        const COMDLG_FILTERSPEC jpeg[] = {{L"JPEG 图像", L"*.jpg;*.jpeg"}};
        const COMDLG_FILTERSPEC png[] = {{L"PNG 图像", L"*.png"}};
        dialog->SetFileTypes(1, isJPEG ? jpeg : png);
        dialog->SetDefaultExtension(isJPEG ? L"jpg" : L"png");
        // 名字里不能有的字符换成下划线
        std::wstring name = visit_win::widen(sender_ + "的带话图片") + (isJPEG ? L".jpg" : L".png");
        for (wchar_t& ch : name) {
            if (ch < 32 || std::wstring(L"<>:\"/\\|?*").find(ch) != std::wstring::npos) ch = L'_';
        }
        dialog->SetFileName(name.c_str());
        const HWND owner = hwnd_;
        if (FAILED(dialog->Show(owner))) return;  // 取消
        visit_win::ComRef<IShellItem> item;
        if (FAILED(dialog->GetResult(item.put()))) return;
        PWSTR path = nullptr;
        if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &path)) || !path) return;
        const std::wstring target = path;
        CoTaskMemFree(path);
        HANDLE file = CreateFileW(target.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL,
                                  nullptr);
        DWORD written = 0;
        bool ok = file != INVALID_HANDLE_VALUE &&
                  WriteFile(file, bytes->data(), static_cast<DWORD>(bytes->size()), &written, nullptr) &&
                  written == bytes->size();
        const DWORD error = ok ? 0 : GetLastError();
        if (file != INVALID_HANDLE_VALUE) ok = CloseHandle(file) && ok;
        if (!ok) {
            wchar_t* text = nullptr;
            FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
                           nullptr, error, 0, reinterpret_cast<LPWSTR>(&text), 0, nullptr);
            MessageBoxW(owner, text ? text : L"", L"图片没存上", MB_OK | MB_ICONWARNING);
            if (text) LocalFree(text);
        }
    }

    HWND hwnd_ = nullptr;
    HWND saveButton_ = nullptr;
    HFONT font_ = nullptr;
    CanvasImage image_;
    std::optional<std::vector<uint8_t>> data_;
    std::string sender_;
    Size imageSize_;
    Size contentSize_;
};

}  // namespace coolcat
