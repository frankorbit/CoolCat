#pragma once
// 设置窗口里画猫的部分（Sources/SettingsWindow.swift 的 CatPreviewModel / CatPreviewCard / CoatOption / CoatThumbnails）：
//   · CatPreviewView：一个子窗口，自己有一只 CatPhysics（不碰桌面猫），用空闲的脚本输入驱动，窗口在就 30fps 画；
//     毛色、瞳色、装扮读的都是 CatSettings，改了马上能看到
//   · CoatThumbnails：每只猫离屏画一张静止的头和上半身（临时改 CatSettings，persistChanges 关着，画完还原），
//     按显示器缩放缓存；GDI+ 位图，设置窗口在 GdiplusShutdown 之前放掉
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <cmath>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <vector>
#include "../core/Core.hpp"
#include "../core/AgentControl.hpp"
#include "GdiplusCanvas.hpp"
#include "SettingsWindowKit.hpp"

namespace coolcat {
namespace settingsui {

inline Gdiplus::Color gdipColor(const Color& c, float alphaScale = 1) {
    auto byte = [](float v) { return static_cast<BYTE>(std::lround(std::max(0.0f, std::min(1.0f, v)) * 255)); };
    return Gdiplus::Color(byte(c.a * alphaScale), byte(c.r), byte(c.g), byte(c.b));
}

inline float windowScale(HWND hwnd) {
    const UINT dpi = hwnd ? GetDpiForWindow(hwnd) : 0;
    return dpi > 0 ? static_cast<float>(dpi) / 96.0f : 1.0f;
}

// MARK: - 名字

/// CatCoatTheme.shortName（Swift 在 SettingsWindow.swift 的 extension 里）
inline const char* coatShortName(CatCoatTheme coat) {
    switch (coat) {
        case CatCoatTheme::classicBlack: return "小黑猫";
        case CatCoatTheme::siamese: return "暹罗";
        case CatCoatTheme::shorthair: return "美短";
        case CatCoatTheme::orangeWhite: return "橘白";
    }
    return "";
}

/// KeyboardTheme.shortName
inline const char* keyboardShortName(KeyboardTheme theme) {
    switch (theme) {
        case KeyboardTheme::classicMilk: return "奶白暖黄";
        case KeyboardTheme::midnightHacker: return "暗夜极客";
        case KeyboardTheme::retroCream: return "复古奶油";
    }
    return "";
}

// MARK: - 可选的猫

/// enum CoatOption：4 只经典猫 + PetLibrary 里的新猫（内置 + 自定义 JSON）
struct CoatOption {
    bool isPet = false;
    CatCoatTheme coat = CatCoatTheme::classicBlack;
    std::string petID;

    static CoatOption classic(CatCoatTheme coat) {
        CoatOption o;
        o.coat = coat;
        return o;
    }
    static CoatOption pet(std::string id) {
        CoatOption o;
        o.isPet = true;
        o.petID = std::move(id);
        return o;
    }

    static std::vector<CoatOption> all() {
        std::vector<CoatOption> out;
        for (CatCoatTheme coat : CatCoatThemeAllCases()) out.push_back(classic(coat));
        for (const PetSpec& spec : PetLibrary::shared().all()) out.push_back(pet(spec.id));
        return out;
    }

    static CoatOption current() {
        if (const std::optional<PetSpec> active = PetLibrary::shared().active()) return pet(active->id);
        return classic(CatSettings::shared().coatTheme);
    }

    std::string name() const {
        if (!isPet) return coatShortName(coat);
        const std::optional<PetSpec> spec = PetLibrary::shared().pet(petID);
        return spec ? spec->name : petID;
    }

    /// 缓存、控件 key 用
    std::string key() const { return isPet ? "pet:" + petID : std::string("coat:") + rawValue(coat); }

    bool operator==(const CoatOption& other) const { return key() == other.key(); }
};

// MARK: - 缩略图

/// 猫咪缩略图：离屏画一只静止的猫，裁出头和上半身；每种只画一次（按缩放）
class CoatThumbnails {
public:
    /// 画布里头和上半身的范围
    static constexpr float cropX = 110;
    static constexpr float cropY = 58;
    static constexpr float cropW = 148;
    static constexpr float cropH = 156;

    Gdiplus::Bitmap* image(const CoatOption& option, float scale) {
        if (std::fabs(scale - scale_) > 0.01f) {
            cache_.clear();
            scale_ = scale;
        }
        const std::string key = option.key();
        auto it = cache_.find(key);
        if (it != cache_.end()) return it->second.get();
        std::unique_ptr<Gdiplus::Bitmap> rendered = render(option, scale);
        Gdiplus::Bitmap* raw = rendered.get();
        cache_[key] = std::move(rendered);
        return raw;
    }

    /// 自定义猫增删、改了：内置的留着，其余重画
    void invalidateCustom() {
        for (auto it = cache_.begin(); it != cache_.end();) {
            const bool custom = it->first.rfind("pet:", 0) == 0 && !PetLibrary::shared().isBuiltIn(it->first.substr(4));
            it = custom ? cache_.erase(it) : std::next(it);
        }
    }

    void clear() { cache_.clear(); }

private:
    std::map<std::string, std::unique_ptr<Gdiplus::Bitmap>> cache_;
    float scale_ = 0;

    static std::unique_ptr<Gdiplus::Bitmap> render(const CoatOption& option, float scale) {
        const int w = std::max(1, static_cast<int>(std::lround(cropW * scale)));
        const int h = std::max(1, static_cast<int>(std::lround(cropH * scale)));
        auto bitmap = std::make_unique<Gdiplus::Bitmap>(w, h, PixelFormat32bppPARGB);
        if (bitmap->GetLastStatus() != Gdiplus::Ok) return nullptr;
        std::optional<PetSpec> spec;
        if (option.isPet) {
            spec = PetLibrary::shared().pet(option.petID);
            if (!spec) return nullptr;
        }
        CatSettings& settings = CatSettings::shared();
        // 临时换成要画的那只猫：不写偏好设置，画完原样还原（Swift 里的 defer）
        struct Saved {
            bool persist;
            CatCoatTheme coat;
            EyeColorTheme eye;
            std::optional<std::string> customPetID;
            CatAccessory accessory;
            std::optional<PetSpec> override_;
        };
        const Saved saved{settings.persistChanges, settings.coatTheme, settings.eyeTheme, settings.customPetID,
                          settings.accessory, PetLibrary::shared().previewOverride()};
        settings.persistChanges = false;
        settings.setAccessory(CatAccessory::none);
        if (spec) {
            PetLibrary::shared().setPreviewOverride(spec);
            settings.setCoatTheme(baseCoat(spec->style));
            settings.setCustomPetID(spec->id);
        } else {
            PetLibrary::shared().setPreviewOverride(std::nullopt);
            settings.setCustomPetID(std::nullopt);
            settings.setCoatTheme(option.coat);
            settings.setEyeTheme(signatureEye(option.coat));
        }
        {
            Gdiplus::Graphics g(bitmap.get());
            g.Clear(Gdiplus::Color(0, 0, 0, 0));
            g.ScaleTransform(scale, scale);
            g.TranslateTransform(-cropX, -cropY);
            CatPhysics physics;
            GdiplusCanvas canvas(g);
            CatRenderer::draw(canvas, physics, false);
        }
        PetLibrary::shared().setPreviewOverride(saved.override_);
        settings.setCoatTheme(saved.coat);
        settings.setEyeTheme(saved.eye);
        settings.setCustomPetID(saved.customPetID);
        settings.setAccessory(saved.accessory);
        settings.persistChanges = saved.persist;
        return bitmap;
    }
};

// MARK: - 格子怎么画

/// 猫咪格子：圆角灰绿底 + 缩略图 + 名字，选中描蓝边
inline void paintCoatTile(const PaintContext& ctx, const RECT& r, Gdiplus::Bitmap* image, const std::string& name,
                          bool selected, bool focused) {
    const Palette& p = palette();
    const int labelH = ctx.px(18);
    RECT box = {r.left + 1, r.top + 1, r.right - 1, r.bottom - labelH};
    fillRoundRect(ctx.dc, box, static_cast<float>(ctx.px(10)), RGB(179, 189, 184));
    if (image) {
        const float bw = static_cast<float>(box.right - box.left);
        const float bh = static_cast<float>(box.bottom - box.top) - static_cast<float>(ctx.px(4));
        const float iw = static_cast<float>(image->GetWidth());
        const float ih = static_cast<float>(image->GetHeight());
        const float fit = std::min(bw / iw, bh / ih);
        const float dw = iw * fit;
        const float dh = ih * fit;
        Gdiplus::Graphics g(ctx.dc);
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
        g.DrawImage(image, Gdiplus::RectF(static_cast<float>(box.left) + (bw - dw) / 2,
                                          static_cast<float>(box.top + ctx.px(4)) + (bh - dh) / 2, dw, dh));
    }
    if (selected) fillRoundRect(ctx.dc, box, static_cast<float>(ctx.px(10)), 0, 0, p.accent, ctx.px(2.5f) * 1.0f);
    RECT label = {r.left, r.bottom - labelH, r.right, r.bottom};
    drawText(ctx.dc, selected ? ctx.fonts.caption : ctx.fonts.note, wide(name), label, selected ? p.accent : p.text,
             DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
    if (focused) {
        RECT f = label;
        InflateRect(&f, -ctx.px(2), -1);
        DrawFocusRect(ctx.dc, &f);
    }
}

/// 瞳色圆点：选中外面套一圈蓝
inline void paintEyeSwatch(const PaintContext& ctx, const RECT& r, const Color& color, bool selected, bool enabled,
                           bool focused) {
    const float cx = static_cast<float>(r.left + r.right) / 2;
    const float cy = static_cast<float>(r.top + r.bottom) / 2;
    const float radius = static_cast<float>(ctx.px(10));
    fillEllipse(ctx.dc, cx, cy, radius, gdipColor(color, enabled ? 1.0f : 0.5f), Gdiplus::Color(64, 0, 0, 0), 1);
    if (selected) {
        fillEllipse(ctx.dc, cx, cy, radius + static_cast<float>(ctx.px(3.5f)), Gdiplus::Color(0, 0, 0, 0),
                    settingsui::gdipColor(palette().accent), static_cast<float>(ctx.px(2)));
    }
    if (focused) {
        RECT f = r;
        DrawFocusRect(ctx.dc, &f);
    }
}

// MARK: - 预览小猫

/// macOS CatPreviewModel + CatPreviewCard：灰绿渐变的圆角卡片里一只活的猫（独立的 CatPhysics，空闲脚本输入）
class CatPreviewView {
public:
    static HWND create(HWND parent) {
        static const wchar_t* kClass = L"CoolCatSettingsCatPreview";
        static bool registered = false;
        if (!registered) {
            WNDCLASSEXW wc = {};
            wc.cbSize = sizeof(wc);
            wc.lpfnWndProc = &CatPreviewView::proc;
            wc.hInstance = GetModuleHandleW(nullptr);
            wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
            wc.lpszClassName = kClass;
            registered = RegisterClassExW(&wc) != 0;
        }
        return CreateWindowExW(0, kClass, L"", WS_CHILD | WS_VISIBLE, 0, 0, 0, 0, parent, nullptr,
                               GetModuleHandleW(nullptr), nullptr);
    }

private:
    static constexpr UINT_PTR kTimer = 1;

    struct State {
        CatPhysics physics;
        double clock = 100;
    };

    static void advance(State& s, float dt) {
        s.clock += dt;
        ScriptedFrameInput input;
        input.now = s.clock;
        s.physics.step(dt, Rect{}, input);
    }

    static void paint(HWND hwnd, State& s, HDC target) {
        RECT rc;
        GetClientRect(hwnd, &rc);
        const int w = std::max(1, static_cast<int>(rc.right));
        const int h = std::max(1, static_cast<int>(rc.bottom));
        const float scale = windowScale(hwnd);
        HDC dc = CreateCompatibleDC(target);
        HBITMAP bmp = CreateCompatibleBitmap(target, w, h);
        HGDIOBJ old = SelectObject(dc, bmp);
        HBRUSH bg = CreateSolidBrush(palette().window);
        FillRect(dc, &rc, bg);
        DeleteObject(bg);
        {
            Gdiplus::Graphics g(dc);
            g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
            Gdiplus::GraphicsPath path;
            roundRectPath(path, 0, 0, static_cast<float>(w), static_cast<float>(h), 12 * scale);
            Gdiplus::LinearGradientBrush brush(Gdiplus::PointF(0, 0), Gdiplus::PointF(0, static_cast<float>(h)),
                                               Gdiplus::Color(255, 184, 194, 189), Gdiplus::Color(255, 158, 171, 166));
            g.FillPath(&brush, &path);
            // aspectRatio(.fit) + padding(.top, 6)
            const float top = 6 * scale;
            const float fit = std::min(static_cast<float>(w) / CatPhysics::canvasSize.width,
                                       (static_cast<float>(h) - top) / CatPhysics::canvasSize.height);
            const float dw = CatPhysics::canvasSize.width * fit;
            const float dh = CatPhysics::canvasSize.height * fit;
            g.SetClip(&path);
            g.TranslateTransform((static_cast<float>(w) - dw) / 2, top + (static_cast<float>(h) - top - dh) / 2);
            g.ScaleTransform(fit, fit);
            GdiplusCanvas canvas(g);
            CatRenderer::draw(canvas, s.physics, false);
        }
        BitBlt(target, 0, 0, w, h, dc, 0, 0, SRCCOPY);
        SelectObject(dc, old);
        DeleteObject(bmp);
        DeleteDC(dc);
    }

    static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
        auto* s = reinterpret_cast<State*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        switch (msg) {
            case WM_CREATE: {
                auto* state = new State();
                SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(state));
                for (int i = 0; i < 20; ++i) advance(*state, 1.0f / 60);
                SetTimer(hwnd, kTimer, 33, nullptr);
                return 0;
            }
            case WM_TIMER:
                // 窗口最小化了、被别的页盖住了：不白画
                if (s && wp == kTimer && IsWindowVisible(hwnd) && !IsIconic(GetAncestor(hwnd, GA_ROOT))) {
                    advance(*s, 1.0f / 30);
                    InvalidateRect(hwnd, nullptr, FALSE);
                }
                return 0;
            case WM_ERASEBKGND: return 1;
            case WM_PAINT: {
                PAINTSTRUCT ps;
                HDC dc = BeginPaint(hwnd, &ps);
                if (s) paint(hwnd, *s, dc);
                EndPaint(hwnd, &ps);
                return 0;
            }
            case WM_NCDESTROY:
                KillTimer(hwnd, kTimer);
                SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
                delete s;
                break;
            default: break;
        }
        return DefWindowProcW(hwnd, msg, wp, lp);
    }
};

}  // namespace settingsui
}  // namespace coolcat
