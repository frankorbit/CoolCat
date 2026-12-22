#pragma once
// 设置窗口（Sources/SettingsWindow.swift 的 Windows 版）用的一小套界面框架：SwiftUI 的「卡片 + 行」→ 标准 Win32 控件。
//   · 每一页是一份纯数据的 PageSpec（几张卡片、每张几行；每行带自己的回调）。页面代码每秒（以及每次你点了什么之后）
//     重新生成一遍 PageSpec：结构（行的种类、key、按钮数）没变就原地更新文字、勾选、可用状态；变了才重建控件
//     （保留滚动位置和焦点）。和 SwiftUI 每秒 objectWillChange 重算 body 是一个意思
//   · 卡片底色、圆角、分割线、页面标题、说明文字都由 PageView 自己画（双缓冲），控件只放在上面；
//     WM_CTLCOLORSTATIC / WM_CTLCOLORBTN 给控件配卡片的底色
//   · 页面是一个带竖滚动条的子窗口（WS_EX_CONTROLPARENT）：外面的顶层窗口在消息循环里过 IsDialogMessage，Tab 能走进来
//   · 回调都在 UI 线程上跑；回调里可能弹 MessageBox（模态循环里计时器照样走），所以跑回调期间不重建控件，
//     回调跑完 PostMessage 给自己再刷新（别在按钮的 BN_CLICKED 还在栈上时把按钮拆掉）
// 不依赖 comctl32 的导入库：滑块（trackbar）在第一次用时动态 LoadLibrary("comctl32.dll") + InitCommonControlsEx。
#include <windows.h>
#include <windowsx.h>
#include <commctrl.h>
#include <objidl.h>
#include <gdiplus.h>
#include <algorithm>
#include <cmath>
#include <functional>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>
#include "PaperIcons.hpp"

namespace coolcat {
namespace settingsui {

// MARK: - 文字

inline std::wstring wide(const std::string& s) {
    if (s.empty()) return {};
    const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    if (n <= 0) return {};
    std::wstring out(static_cast<size_t>(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), &out[0], n);
    return out;
}

inline std::string utf8(const std::wstring& w) {
    if (w.empty()) return {};
    const int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
    if (n <= 0) return {};
    std::string out(static_cast<size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), &out[0], n, nullptr, nullptr);
    return out;
}

/// 按钮上的 & 会被当成助记符前缀：写成 &&
inline std::wstring escapeMnemonic(const std::wstring& s) {
    std::wstring out;
    out.reserve(s.size());
    for (wchar_t c : s) {
        if (c == L'&') out += L'&';
        out += c;
    }
    return out;
}

inline std::wstring windowText(HWND hwnd) {
    const int length = GetWindowTextLengthW(hwnd);
    if (length <= 0) return {};
    std::wstring text(static_cast<size_t>(length) + 1, L'\0');
    GetWindowTextW(hwnd, &text[0], length + 1);
    text.resize(static_cast<size_t>(length));
    return text;
}

/// 动态取 comctl32：构建脚本不用多链一个库；装了 Common Controls 6 清单时拿到的就是 v6
inline void ensureCommonControls() {
    static bool done = false;
    if (done) return;
    done = true;
    HMODULE lib = LoadLibraryW(L"comctl32.dll");
    if (!lib) return;
    using InitFn = BOOL(WINAPI*)(const INITCOMMONCONTROLSEX*);
    // 先转成「通用函数指针」再转目标类型：GCC 对 FARPROC 直接转不同签名会报 -Wcast-function-type
    auto fn = reinterpret_cast<InitFn>(reinterpret_cast<void (*)(void)>(GetProcAddress(lib, "InitCommonControlsEx")));
    if (!fn) return;
    INITCOMMONCONTROLSEX icc = {};
    icc.dwSize = sizeof(icc);
    icc.dwICC = ICC_BAR_CLASSES | ICC_STANDARD_CLASSES;
    fn(&icc);
    // 不 FreeLibrary：控件类要一直注册着
}

// MARK: - 配色、字体

/// 浅色（控件用系统主题，深色模式下标准复选框画不成深色，所以整窗都用浅色，和 Windows 自带的「控制面板」一样）
struct Palette {
    COLORREF window = RGB(243, 243, 243);
    COLORREF sidebar = RGB(233, 234, 237);
    COLORREF sidebarSelection = RGB(214, 222, 236);
    COLORREF card = RGB(255, 255, 255);
    COLORREF cardBorder = RGB(222, 222, 226);
    COLORREF divider = RGB(236, 236, 239);
    COLORREF text = RGB(28, 28, 30);
    COLORREF secondary = RGB(108, 108, 114);
    COLORREF accent = RGB(0, 103, 192);
    COLORREF green = RGB(16, 124, 16);
    COLORREF orange = RGB(196, 89, 17);
};

inline const Palette& palette() {
    static const Palette p;
    return p;
}

enum class Tone { primary, secondary, green, orange, accent };

inline COLORREF toneColor(Tone tone) {
    const Palette& p = palette();
    switch (tone) {
        case Tone::primary: return p.text;
        case Tone::secondary: return p.secondary;
        case Tone::green: return p.green;
        case Tone::orange: return p.orange;
        case Tone::accent: return p.accent;
    }
    return p.text;
}

/// 按窗口所在显示器的 DPI 建的一组字体（拖到缩放不同的屏幕上整组重建）
class FontSet {
public:
    float scale = 1;
    HFONT body = nullptr;       // 13：行标题、按钮
    HFONT note = nullptr;       // 11.5：副标题、值
    HFONT caption = nullptr;    // 12 半粗：卡片标题
    HFONT pageTitle = nullptr;  // 22 粗：页面标题
    HFONT big = nullptr;        // 30 特粗：亲密度等级
    HFONT stat = nullptr;       // 17 半粗：亲密度统计数字
    HFONT tiny = nullptr;       // 10：格子里的小字
    HFONT emoji = nullptr;      // 24：装扮格子里的 emoji
    HFONT icon = nullptr;       // 13：侧栏图标里的 emoji

    FontSet() = default;
    FontSet(const FontSet&) = delete;
    FontSet& operator=(const FontSet&) = delete;
    ~FontSet() { destroy(); }

    int px(float dip) const { return static_cast<int>(std::lround(dip * scale)); }

    void rebuild(float newScale) {
        destroy();
        scale = newScale;
        const wchar_t* face = L"Microsoft YaHei UI";
        body = make(13, FW_NORMAL, face);
        note = make(11.5f, FW_NORMAL, face);
        caption = make(12, FW_SEMIBOLD, face);
        pageTitle = make(22, FW_BOLD, face);
        big = make(30, FW_HEAVY, face);
        stat = make(17, FW_SEMIBOLD, face);
        tiny = make(10, FW_NORMAL, face);
        emoji = make(24, FW_NORMAL, L"Segoe UI Emoji");
        icon = make(12.5f, FW_NORMAL, L"Segoe UI Emoji");
    }

private:
    HFONT make(float dip, int weight, const wchar_t* face) const {
        return CreateFontW(-px(dip), 0, 0, 0, weight, FALSE, FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                           CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH, face);
    }

    void destroy() {
        for (HFONT* f : {&body, &note, &caption, &pageTitle, &big, &stat, &tiny, &emoji, &icon}) {
            if (*f) DeleteObject(*f);
            *f = nullptr;
        }
    }
};

// MARK: - 画图小工具

/// 单行文字的宽
inline int textWidth(HDC dc, HFONT font, const std::wstring& text) {
    if (text.empty()) return 0;
    HGDIOBJ old = SelectObject(dc, font);
    RECT r = {0, 0, 0, 0};
    DrawTextW(dc, text.c_str(), static_cast<int>(text.size()), &r, DT_CALCRECT | DT_SINGLELINE | DT_NOPREFIX);
    SelectObject(dc, old);
    return r.right - r.left;
}

/// 折行后的高（width 内）；空字符串是 0
inline int textHeight(HDC dc, HFONT font, const std::wstring& text, int width) {
    if (text.empty()) return 0;
    HGDIOBJ old = SelectObject(dc, font);
    RECT r = {0, 0, std::max(1, width), 0};
    DrawTextW(dc, text.c_str(), static_cast<int>(text.size()), &r,
              DT_CALCRECT | DT_WORDBREAK | DT_EDITCONTROL | DT_NOPREFIX);
    SelectObject(dc, old);
    return r.bottom - r.top;
}

inline int lineHeight(HDC dc, HFONT font) {
    HGDIOBJ old = SelectObject(dc, font);
    TEXTMETRICW tm = {};
    GetTextMetricsW(dc, &tm);
    SelectObject(dc, old);
    return tm.tmHeight;
}

inline void drawText(HDC dc, HFONT font, const std::wstring& text, RECT r, COLORREF color,
                     UINT format = DT_LEFT | DT_TOP | DT_WORDBREAK | DT_EDITCONTROL) {
    if (text.empty()) return;
    HGDIOBJ old = SelectObject(dc, font);
    SetBkMode(dc, TRANSPARENT);
    SetTextColor(dc, color);
    paper::drawLabel(dc, text, r, format);
    SelectObject(dc, old);
}

inline Gdiplus::Color gdipColor(COLORREF c, BYTE alpha = 255) {
    return Gdiplus::Color(alpha, GetRValue(c), GetGValue(c), GetBValue(c));
}

inline void roundRectPath(Gdiplus::GraphicsPath& path, float x, float y, float w, float h, float radius) {
    const float d = std::max(0.5f, std::min({radius * 2, w, h}));
    path.AddArc(x, y, d, d, 180, 90);
    path.AddArc(x + w - d, y, d, d, 270, 90);
    path.AddArc(x + w - d, y + h - d, d, d, 0, 90);
    path.AddArc(x, y + h - d, d, d, 90, 90);
    path.CloseFigure();
}

/// 抗锯齿的圆角矩形：填充 + 可选描边（strokeWidth <= 0 不描边）
inline void fillRoundRect(HDC dc, const RECT& r, float radius, COLORREF fill, BYTE fillAlpha = 255,
                          COLORREF stroke = 0, float strokeWidth = 0, BYTE strokeAlpha = 255) {
    Gdiplus::Graphics g(dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
    Gdiplus::GraphicsPath path;
    const float inset = strokeWidth > 0 ? strokeWidth / 2 : 0;
    roundRectPath(path, static_cast<float>(r.left) + inset, static_cast<float>(r.top) + inset,
                  static_cast<float>(r.right - r.left) - 2 * inset, static_cast<float>(r.bottom - r.top) - 2 * inset,
                  radius);
    if (fillAlpha > 0) {
        Gdiplus::SolidBrush brush(gdipColor(fill, fillAlpha));
        g.FillPath(&brush, &path);
    }
    if (strokeWidth > 0) {
        Gdiplus::Pen pen(gdipColor(stroke, strokeAlpha), strokeWidth);
        g.DrawPath(&pen, &path);
    }
}

inline void fillEllipse(HDC dc, float cx, float cy, float radius, Gdiplus::Color fill, Gdiplus::Color stroke = {},
                        float strokeWidth = 0) {
    Gdiplus::Graphics g(dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
    Gdiplus::SolidBrush brush(fill);
    g.FillEllipse(&brush, cx - radius, cy - radius, radius * 2, radius * 2);
    if (strokeWidth > 0) {
        Gdiplus::Pen pen(stroke, strokeWidth);
        g.DrawEllipse(&pen, cx - radius, cy - radius, radius * 2, radius * 2);
    }
}

// MARK: - 页面的数据

/// 自定义画的那一块拿到的东西
struct PaintContext {
    HDC dc;
    const FontSet& fonts;
    int px(float dip) const { return fonts.px(dip); }
};

/// 自绘格子（猫咪缩略图、瞳色圆点、装扮）：BS_OWNERDRAW 按钮，能 Tab、能空格选
struct Tile {
    /// 读屏软件念的名字（按钮文字，不画出来）
    std::string label;
    bool selected = false;
    bool enabled = true;
    /// 外观有变化时换一个值：只在变了时重画
    std::string stamp;
    std::function<void(const PaintContext&, const RECT&, const Tile&, bool focused)> paint;
};

struct Row {
    enum class Kind {
        /// 复选框（标题就是复选框的字）+ 副标题
        toggle,
        /// 标题 + 右边一段值
        info,
        /// 标题 + 副标题 + （可选的值）+ 右边几个按钮
        action,
        /// 标题 + 右边一排互斥的按钮（macOS 的分段选择器）
        segmented,
        /// 标题 + 右边滑块 + 值 + 按钮
        slider,
        /// 标题 + 右边输入框 + 按钮（回车 = 第一个按钮）
        edit,
        /// 标题 + 按钮，下面一个列表框
        list,
        /// 自绘格子：tilesInline 时放在右边，否则在标题下面铺成网格
        tiles,
        /// 整块自己画
        paint,
        /// 宿主一个子窗口（预览小猫），右边剩下的地方可以自己画
        view,
        /// 一段说明文字
        text,
    };

    Kind kind = Kind::info;
    /// 稳定的标识：决定要不要重建控件、重建后焦点回到哪
    std::string key;
    std::string title;
    std::string subtitle;
    std::string value;
    Tone valueTone = Tone::secondary;
    bool on = false;
    bool enabled = true;
    std::vector<std::string> buttons;
    /// 和 buttons 一一对应；短了按 true 算
    std::vector<bool> buttonEnabled;
    /// segmented 选中第几个 / list 选中第几行
    int selected = -1;
    /// toggle：新值（0/1）；action / edit / list / slider：第几个按钮；segmented：第几个；tiles：第几格
    std::function<void(int)> onPress;
    std::function<void(int)> onOpen;

    // slider
    int minValue = 0;
    int maxValue = 0;
    int position = 0;
    int sliderWidthDip = 200;
    std::function<void(int)> onSlide;

    // edit
    std::string text;
    std::string placeholder;
    int maxChars = 0;
    int editWidthDip = 180;
    bool secure = false;
    std::function<void(const std::string&)> onText;

    // list
    std::vector<std::string> items;
    int visibleRows = 4;
    std::function<void(int)> onSelect;

    // tiles
    std::vector<Tile> tiles;
    bool tilesInline = false;
    bool tilesFill = false;
    int tileMinDip = 84;
    int tileMaxDip = 110;
    int tileHeightDip = 108;

    // paint / view
    int heightDip = 0;
    bool animate = false;
    std::function<void(const PaintContext&, const RECT&)> paint;
    std::function<HWND(HWND parent)> makeView;
    int viewWidthDip = 0;
    /// 行右边（按钮左边）再画一小块，比如节拍灯
    int trailingPaintDip = 0;
    std::function<void(const PaintContext&, const RECT&)> trailingPaint;
};

struct Section {
    std::string title;
    std::string footer;
    /// 不画卡片底（预览小猫、亲密度头部）
    bool plain = false;
    std::vector<Row> rows;
};

struct PageSpec {
    std::string title;
    std::vector<Section> sections;
};

// MARK: - 行的便捷构造

inline Row toggleRow(std::string key, std::string title, std::string subtitle, bool on,
                     std::function<void(bool)> set, bool enabled = true) {
    Row r;
    r.kind = Row::Kind::toggle;
    r.key = std::move(key);
    r.title = std::move(title);
    r.subtitle = std::move(subtitle);
    r.on = on;
    r.enabled = enabled;
    r.onPress = [set = std::move(set)](int v) { set(v != 0); };
    return r;
}

inline Row infoRow(std::string key, std::string title, std::string value, Tone tone = Tone::secondary,
                   std::string subtitle = {}) {
    Row r;
    r.kind = Row::Kind::info;
    r.key = std::move(key);
    r.title = std::move(title);
    r.value = std::move(value);
    r.valueTone = tone;
    r.subtitle = std::move(subtitle);
    return r;
}

inline Row actionRow(std::string key, std::string title, std::string subtitle, std::vector<std::string> buttons,
                     std::function<void(int)> onPress, std::string value = {}, Tone tone = Tone::secondary) {
    Row r;
    r.kind = Row::Kind::action;
    r.key = std::move(key);
    r.title = std::move(title);
    r.subtitle = std::move(subtitle);
    r.buttons = std::move(buttons);
    r.onPress = std::move(onPress);
    r.value = std::move(value);
    r.valueTone = tone;
    return r;
}

inline Row segmentedRow(std::string key, std::string title, std::string subtitle, std::vector<std::string> options,
                        int selected, std::function<void(int)> onPick) {
    Row r;
    r.kind = Row::Kind::segmented;
    r.key = std::move(key);
    r.title = std::move(title);
    r.subtitle = std::move(subtitle);
    r.buttons = std::move(options);
    r.selected = selected;
    r.onPress = std::move(onPick);
    return r;
}

inline Row textRow(std::string key, std::string text, Tone tone = Tone::secondary) {
    Row r;
    r.kind = Row::Kind::text;
    r.key = std::move(key);
    r.title = std::move(text);
    r.valueTone = tone;
    return r;
}

inline Row paintRow(std::string key, int heightDip, std::function<void(const PaintContext&, const RECT&)> paint,
                    bool animate = false) {
    Row r;
    r.kind = Row::Kind::paint;
    r.key = std::move(key);
    r.heightDip = heightDip;
    r.paint = std::move(paint);
    r.animate = animate;
    return r;
}

// MARK: - 页面视图

class PageView {
public:
    /// 回调跑完以后发给自己：再叫外面刷新
    static constexpr UINT kAfterActionMessage = WM_APP + 0x71;

    /// 你点了 / 改了什么之后（回调已经跑完）：外面重新生成 PageSpec 再 show
    std::function<void()> afterAction;

    PageView() = default;
    PageView(const PageView&) = delete;
    PageView& operator=(const PageView&) = delete;
    ~PageView() { destroy(); }

    bool create(HWND parent, const FontSet& fonts) {
        fonts_ = &fonts;
        ensureCommonControls();
        static const wchar_t* kClass = L"CoolCatSettingsPage";
        static bool registered = false;
        if (!registered) {
            WNDCLASSEXW wc = {};
            wc.cbSize = sizeof(wc);
            wc.lpfnWndProc = &PageView::proc;
            wc.hInstance = GetModuleHandleW(nullptr);
            wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
            wc.lpszClassName = kClass;
            registered = RegisterClassExW(&wc) != 0;
        }
        hwnd_ = CreateWindowExW(WS_EX_CONTROLPARENT, kClass, L"", WS_CHILD | WS_VISIBLE | WS_VSCROLL | WS_CLIPCHILDREN,
                                0, 0, 0, 0, parent, nullptr, GetModuleHandleW(nullptr), this);
        cardBrush_ = CreateSolidBrush(palette().card);
        windowBrush_ = CreateSolidBrush(palette().window);
        return hwnd_ != nullptr;
    }

    void destroy() {
        if (hwnd_ && IsWindow(hwnd_)) DestroyWindow(hwnd_);
        hwnd_ = nullptr;
        ctls_.clear();
        slots_.clear();
        if (cardBrush_) DeleteObject(cardBrush_);
        if (windowBrush_) DeleteObject(windowBrush_);
        cardBrush_ = windowBrush_ = nullptr;
    }

    HWND hwnd() const { return hwnd_; }

    /// 回调正在跑（里面可能有模态对话框）：外面的定时刷新先别动控件
    bool busy() const { return inAction_ > 0; }

    /// 换上新的一份 PageSpec：结构没变就原地更新，变了重建；resetScroll = 换了一页
    void show(PageSpec spec, bool resetScroll) {
        if (!hwnd_ || inAction_ > 0) return;
        const std::string sig = signature(spec);
        if (resetScroll) scrollY_ = 0;
        if (sig != signature_ || resetScroll) {
            signature_ = sig;
            rebuild(std::move(spec));
        } else {
            update(std::move(spec));
        }
        layout();
    }

    /// DPI 变了：字体换了，控件全部重建
    void fontsChanged() {
        if (!hwnd_) return;
        PageSpec spec = currentSpec();
        signature_.clear();
        show(std::move(spec), false);
    }

    /// 顶层窗口收到 IDOK（在输入框里按了回车）：等于点输入框那一行的第一个按钮
    void submitFocusedEdit() {
        const Ctl* ctl = ctlFor(GetFocus());
        if (!ctl || ctl->role != Role::edit) return;
        const Row& row = slots_[ctl->slot].row;
        if (!row.buttons.empty() && buttonEnabled(row, 0)) dispatch(row.onPress, 0);
    }

    /// Tab 走到看不见的控件上：滚过去
    void ensureFocusVisible() {
        const Ctl* ctl = ctlFor(GetFocus());
        if (!ctl) return;
        RECT client;
        GetClientRect(hwnd_, &client);
        const int margin = fonts_->px(12);
        int target = scrollY_;
        if (ctl->rect.top - scrollY_ < margin) target = ctl->rect.top - margin;
        if (ctl->rect.bottom - scrollY_ > client.bottom - margin) target = ctl->rect.bottom - client.bottom + margin;
        if (target != scrollY_) setScroll(target);
    }

    bool hasAnimations() const {
        for (const Slot& s : slots_) {
            if (s.row.animate) return true;
        }
        return false;
    }

    /// 30fps：只重画带动画的那几块（节拍灯）
    void tickAnimations() {
        for (const Slot& s : slots_) {
            if (!s.row.animate) continue;
            for (const RECT* box : {&s.paintBox, &s.trailingPaintBox}) {
                if (IsRectEmpty(box)) continue;
                RECT r = *box;
                OffsetRect(&r, 0, -scrollY_);
                InvalidateRect(hwnd_, &r, FALSE);
            }
        }
    }

private:
    enum class Role { check, title, subtitle, value, button, segment, slider, edit, list, tile, text, view };

    struct Ctl {
        HWND hwnd = nullptr;
        size_t slot = 0;
        Role role = Role::title;
        int index = 0;
        /// 内容坐标（没减滚动）
        RECT rect = {0, 0, 0, 0};
        bool visible = true;
        Tone tone = Tone::primary;
        /// 上次设上去的字 / 格子的 stamp / 列表的内容：一样就不碰
        std::wstring text;
        std::vector<std::string> items;
        /// 输入框：上次从数据那边设进去的字
        std::wstring model;
        int number = 0;
        bool hasNumber = false;
        /// 上次摆的位置（客户区坐标）
        RECT placed = {0, 0, 0, 0};
        bool placedVisible = false;
        bool everPlaced = false;
    };

    struct Slot {
        Row row;
        size_t section = 0;
        RECT box = {0, 0, 0, 0};
        RECT paintBox = {0, 0, 0, 0};
        RECT trailingPaintBox = {0, 0, 0, 0};
        HWND view = nullptr;
    };

    struct SectionBox {
        std::string title;
        std::string footer;
        bool plain = false;
        RECT titleBox = {0, 0, 0, 0};
        RECT card = {0, 0, 0, 0};
        RECT footerBox = {0, 0, 0, 0};
        size_t firstSlot = 0;
        size_t slotCount = 0;
    };

    static constexpr int kFirstID = 1000;

    HWND hwnd_ = nullptr;
    const FontSet* fonts_ = nullptr;
    HBRUSH cardBrush_ = nullptr;
    HBRUSH windowBrush_ = nullptr;
    std::string signature_;
    std::string title_;
    std::vector<SectionBox> sections_;
    std::vector<Slot> slots_;
    std::vector<Ctl> ctls_;
    RECT titleBox_ = {0, 0, 0, 0};
    int contentHeight_ = 0;
    int scrollY_ = 0;
    int wheelRemainder_ = 0;
    int inAction_ = 0;
    bool updatingText_ = false;

    int px(float dip) const { return fonts_->px(dip); }

    static std::string signature(const PageSpec& spec) {
        std::string s = spec.title;
        for (const Section& sec : spec.sections) {
            s += sec.plain ? "|P" : "|C";
            for (const Row& row : sec.rows) {
                s += ";" + std::to_string(static_cast<int>(row.kind)) + ":" + row.key + ":" +
                     std::to_string(row.buttons.size()) + ":" + std::to_string(row.tiles.size()) + (row.secure ? ":secure" : "");
            }
        }
        return s;
    }

    PageSpec currentSpec() const {
        PageSpec spec;
        spec.title = title_;
        for (const SectionBox& box : sections_) {
            Section sec;
            sec.title = box.title;
            sec.footer = box.footer;
            sec.plain = box.plain;
            for (size_t i = 0; i < box.slotCount; ++i) sec.rows.push_back(slots_[box.firstSlot + i].row);
            spec.sections.push_back(std::move(sec));
        }
        return spec;
    }

    // MARK: 建控件

    HWND makeCtl(const wchar_t* cls, const std::wstring& text, DWORD style, DWORD exStyle, size_t slot, Role role,
                 int index, HFONT font) {
        const int id = kFirstID + static_cast<int>(ctls_.size());
        HWND h = CreateWindowExW(exStyle, cls, text.c_str(), WS_CHILD | style, 0, 0, 0, 0, hwnd_,
                                 reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)), GetModuleHandleW(nullptr), nullptr);
        if (h) SendMessageW(h, WM_SETFONT, reinterpret_cast<WPARAM>(font), FALSE);
        Ctl ctl;
        ctl.hwnd = h;
        ctl.slot = slot;
        ctl.role = role;
        ctl.index = index;
        ctl.text = text;
        ctls_.push_back(ctl);
        return h;
    }

    void rebuild(PageSpec spec) {
        // 记下焦点在哪一行的哪个控件，重建后放回去
        std::string focusKey;
        Role focusRole = Role::title;
        int focusIndex = 0;
        bool hadFocus = false;
        if (const Ctl* f = ctlFor(GetFocus())) {
            focusKey = slots_[f->slot].row.key;
            focusRole = f->role;
            focusIndex = f->index;
            hadFocus = true;
        }
        // 宿主的子窗口（预览小猫）按 key 留着，新页面里还有同一个 key 就接着用（不然每次重建都从头热身）
        std::unordered_map<std::string, HWND> keptViews;
        for (const Slot& s : slots_) {
            if (s.view) keptViews[s.row.key] = s.view;
        }
        for (const Ctl& c : ctls_) {
            if (c.role != Role::view && c.hwnd) DestroyWindow(c.hwnd);
        }
        ctls_.clear();
        slots_.clear();
        sections_.clear();
        title_ = spec.title;

        for (Section& sec : spec.sections) {
            SectionBox box;
            box.title = sec.title;
            box.footer = sec.footer;
            box.plain = sec.plain;
            box.firstSlot = slots_.size();
            box.slotCount = sec.rows.size();
            const size_t sectionIndex = sections_.size();
            sections_.push_back(box);
            for (Row& row : sec.rows) {
                Slot slot;
                slot.row = std::move(row);
                slot.section = sectionIndex;
                slots_.push_back(std::move(slot));
                createControls(slots_.size() - 1, keptViews);
            }
        }
        for (auto& entry : keptViews) {
            if (entry.second) DestroyWindow(entry.second);
        }
        sync();
        for (Ctl& c : ctls_) c.everPlaced = false;
        if (hadFocus) {
            for (const Ctl& c : ctls_) {
                if (slots_[c.slot].row.key == focusKey && c.role == focusRole && c.index == focusIndex && c.hwnd &&
                    IsWindowEnabled(c.hwnd)) {
                    SetFocus(c.hwnd);
                    break;
                }
            }
        }
    }

    void createControls(size_t slotIndex, std::unordered_map<std::string, HWND>& keptViews) {
        Row& row = slots_[slotIndex].row;
        const FontSet& f = *fonts_;
        const DWORD label = WS_VISIBLE | SS_NOPREFIX | SS_LEFT;
        auto titleCtl = [&] { makeCtl(L"STATIC", wide(row.title), label, 0, slotIndex, Role::title, 0, f.body); };
        auto subtitleCtl = [&] {
            makeCtl(L"STATIC", wide(row.subtitle), label, 0, slotIndex, Role::subtitle, 0, f.note);
        };
        auto valueCtl = [&] {
            makeCtl(L"STATIC", wide(row.value), WS_VISIBLE | SS_NOPREFIX | SS_RIGHT, 0, slotIndex, Role::value, 0,
                    f.note);
        };
        auto buttonCtls = [&] {
            for (size_t i = 0; i < row.buttons.size(); ++i) {
                makeCtl(L"BUTTON", escapeMnemonic(wide(row.buttons[i])), WS_VISIBLE | WS_TABSTOP | BS_PUSHBUTTON, 0,
                        slotIndex, Role::button, static_cast<int>(i), f.body);
            }
        };
        switch (row.kind) {
            case Row::Kind::toggle:
                makeCtl(L"BUTTON", escapeMnemonic(wide(row.title)), WS_VISIBLE | WS_TABSTOP | BS_CHECKBOX | BS_MULTILINE,
                        0, slotIndex, Role::check, 0, f.body);
                subtitleCtl();
                buttonCtls();
                break;
            case Row::Kind::info:
            case Row::Kind::action:
                titleCtl();
                subtitleCtl();
                valueCtl();
                buttonCtls();
                break;
            case Row::Kind::segmented:
                titleCtl();
                subtitleCtl();
                for (size_t i = 0; i < row.buttons.size(); ++i) {
                    makeCtl(L"BUTTON", escapeMnemonic(wide(row.buttons[i])),
                            WS_VISIBLE | WS_TABSTOP | BS_RADIOBUTTON | BS_PUSHLIKE, 0, slotIndex, Role::segment,
                            static_cast<int>(i), f.body);
                }
                break;
            case Row::Kind::slider: {
                titleCtl();
                subtitleCtl();
                HWND tb = makeCtl(TRACKBAR_CLASSW, L"", WS_VISIBLE | WS_TABSTOP | TBS_HORZ | TBS_AUTOTICKS | TBS_BOTTOM,
                                  0, slotIndex, Role::slider, 0, f.body);
                forwardWheel(tb);
                valueCtl();
                buttonCtls();
                break;
            }
            case Row::Kind::edit: {
                titleCtl();
                subtitleCtl();
                HWND edit = makeCtl(L"EDIT", wide(row.text), WS_VISIBLE | WS_TABSTOP | ES_AUTOHSCROLL | (row.secure ? ES_PASSWORD : 0), WS_EX_CLIENTEDGE,
                                    slotIndex, Role::edit, 0, f.body);
                if (edit && row.maxChars > 0) SendMessageW(edit, EM_LIMITTEXT, static_cast<WPARAM>(row.maxChars), 0);
                buttonCtls();
                break;
            }
            case Row::Kind::list: {
                titleCtl();
                subtitleCtl();
                makeCtl(L"LISTBOX", L"",
                        WS_VISIBLE | WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT | LBS_HASSTRINGS,
                        WS_EX_CLIENTEDGE, slotIndex, Role::list, 0, f.body);
                buttonCtls();
                break;
            }
            case Row::Kind::tiles:
                titleCtl();
                subtitleCtl();
                for (size_t i = 0; i < row.tiles.size(); ++i) {
                    makeCtl(L"BUTTON", escapeMnemonic(wide(row.tiles[i].label)), WS_VISIBLE | WS_TABSTOP | BS_OWNERDRAW,
                            0, slotIndex, Role::tile, static_cast<int>(i), f.body);
                }
                break;
            case Row::Kind::paint: break;
            case Row::Kind::view: {
                HWND view = nullptr;
                auto kept = keptViews.find(row.key);
                if (kept != keptViews.end()) {
                    view = kept->second;
                    keptViews.erase(kept);
                } else if (row.makeView) {
                    view = row.makeView(hwnd_);
                }
                slots_[slotIndex].view = view;
                Ctl ctl;
                ctl.hwnd = view;
                ctl.slot = slotIndex;
                ctl.role = Role::view;
                ctls_.push_back(ctl);
                break;
            }
            case Row::Kind::text:
                makeCtl(L"STATIC", wide(row.title), label, 0, slotIndex, Role::text, 0, f.note);
                break;
        }
    }

    // MARK: 原地更新

    void update(PageSpec spec) {
        title_ = spec.title;
        size_t slot = 0;
        for (size_t s = 0; s < spec.sections.size() && s < sections_.size(); ++s) {
            sections_[s].title = spec.sections[s].title;
            sections_[s].footer = spec.sections[s].footer;
            for (Row& row : spec.sections[s].rows) {
                if (slot < slots_.size()) slots_[slot].row = std::move(row);
                ++slot;
            }
        }
        sync();
        InvalidateRect(hwnd_, nullptr, FALSE);
    }

    static bool buttonEnabled(const Row& row, size_t i) {
        return row.enabled && (i >= row.buttonEnabled.size() || row.buttonEnabled[i]);
    }

    void setText(Ctl& c, const std::wstring& text) {
        if (!c.hwnd || c.text == text) return;
        c.text = text;
        updatingText_ = true;
        SetWindowTextW(c.hwnd, text.c_str());
        updatingText_ = false;
        if (c.role == Role::value || c.role == Role::subtitle || c.role == Role::text || c.role == Role::title) {
            InvalidateRect(c.hwnd, nullptr, TRUE);
        }
    }

    static void setEnabled(HWND h, bool on) {
        if (h && (IsWindowEnabled(h) != FALSE) != on) EnableWindow(h, on ? TRUE : FALSE);
    }

    /// 按当前的 Row 把控件的字、勾选、可用状态对上
    void sync() {
        for (Ctl& c : ctls_) {
            const Row& row = slots_[c.slot].row;
            const size_t i = static_cast<size_t>(c.index);
            switch (c.role) {
                case Role::check:
                    setText(c, escapeMnemonic(wide(row.title)));
                    SendMessageW(c.hwnd, BM_SETCHECK, row.on ? BST_CHECKED : BST_UNCHECKED, 0);
                    setEnabled(c.hwnd, row.enabled);
                    break;
                case Role::title:
                    setText(c, wide(row.title));
                    setEnabled(c.hwnd, row.enabled);
                    c.visible = !row.title.empty();
                    break;
                case Role::subtitle:
                    setText(c, wide(row.subtitle));
                    c.tone = Tone::secondary;
                    c.visible = !row.subtitle.empty();
                    break;
                case Role::value:
                    if (c.tone != row.valueTone) {
                        c.tone = row.valueTone;
                        InvalidateRect(c.hwnd, nullptr, TRUE);
                    }
                    setText(c, wide(row.value));
                    c.visible = !row.value.empty();
                    break;
                case Role::text:
                    if (c.tone != row.valueTone) {
                        c.tone = row.valueTone;
                        InvalidateRect(c.hwnd, nullptr, TRUE);
                    }
                    setText(c, wide(row.title));
                    break;
                case Role::button:
                    if (i < row.buttons.size()) setText(c, escapeMnemonic(wide(row.buttons[i])));
                    setEnabled(c.hwnd, buttonEnabled(row, i));
                    break;
                case Role::segment:
                    if (i < row.buttons.size()) setText(c, escapeMnemonic(wide(row.buttons[i])));
                    SendMessageW(c.hwnd, BM_SETCHECK, row.selected == c.index ? BST_CHECKED : BST_UNCHECKED, 0);
                    setEnabled(c.hwnd, row.enabled);
                    break;
                case Role::slider:
                    if (!c.hasNumber || c.number != row.maxValue - row.minValue) {
                        c.hasNumber = true;
                        c.number = row.maxValue - row.minValue;
                        SendMessageW(c.hwnd, TBM_SETRANGEMIN, FALSE, row.minValue);
                        SendMessageW(c.hwnd, TBM_SETRANGEMAX, TRUE, row.maxValue);
                        // 档位多（节拍微调 80 档）时每 10 档一个刻度，不然刻度挤成一条黑线
                        SendMessageW(c.hwnd, TBM_SETTICFREQ, c.number > 12 ? 10 : 1, 0);
                        SendMessageW(c.hwnd, TBM_SETPAGESIZE, 0, c.number > 12 ? 5 : 1);
                    }
                    // 正在拖：别把滑块拽回去
                    if (GetCapture() != c.hwnd &&
                        static_cast<int>(SendMessageW(c.hwnd, TBM_GETPOS, 0, 0)) != row.position) {
                        SendMessageW(c.hwnd, TBM_SETPOS, TRUE, row.position);
                    }
                    setEnabled(c.hwnd, row.enabled);
                    break;
                case Role::edit: {
                    // 只在「数据那边」变了时才改输入框（比如加完一句清空草稿、别处改了名字）：
                    // 你打的字回到数据里是同一个值，不会被盖掉、光标也不会跳
                    const std::wstring text = wide(row.text);
                    if (!c.hasNumber || c.model != text) {
                        c.hasNumber = true;
                        c.model = text;
                        if (windowText(c.hwnd) != text) {
                            updatingText_ = true;
                            SetWindowTextW(c.hwnd, text.c_str());
                            SendMessageW(c.hwnd, EM_SETSEL, static_cast<WPARAM>(text.size()), static_cast<LPARAM>(text.size()));
                            updatingText_ = false;
                        }
                    }
                    const std::wstring cue = wide(row.placeholder);
                    if (c.text != cue) {
                        c.text = cue;
                        SendMessageW(c.hwnd, EM_SETCUEBANNER, FALSE, reinterpret_cast<LPARAM>(cue.c_str()));
                    }
                    setEnabled(c.hwnd, row.enabled);
                    break;
                }
                case Role::list:
                    if (c.items != row.items) {
                        c.items = row.items;
                        SendMessageW(c.hwnd, LB_RESETCONTENT, 0, 0);
                        for (const std::string& item : row.items) {
                            const std::wstring w = wide(item);
                            SendMessageW(c.hwnd, LB_ADDSTRING, 0, reinterpret_cast<LPARAM>(w.c_str()));
                        }
                    }
                    if (static_cast<int>(SendMessageW(c.hwnd, LB_GETCURSEL, 0, 0)) != row.selected) {
                        SendMessageW(c.hwnd, LB_SETCURSEL, static_cast<WPARAM>(row.selected), 0);
                    }
                    setEnabled(c.hwnd, row.enabled);
                    break;
                case Role::tile:
                    if (i < row.tiles.size()) {
                        const Tile& tile = row.tiles[i];
                        const std::wstring stamp = wide(tile.stamp + (tile.selected ? "#s" : "#") +
                                                        (tile.enabled ? "e" : "d"));
                        if (stamp != c.text) {
                            c.text = stamp;
                            InvalidateRect(c.hwnd, nullptr, FALSE);
                        }
                        setEnabled(c.hwnd, row.enabled && tile.enabled);
                    }
                    break;
                case Role::view: break;
            }
        }
    }

    // MARK: 排版

    struct Trail {
        size_t ctl;
        int w;
        int h;
        int gapBefore;
    };

    int buttonWidth(HDC dc, const std::string& text) const {
        return std::max(px(64), textWidth(dc, fonts_->body, wide(text)) + px(24));
    }

    /// 标题 + 副标题在左，trails 靠右；返回这一行的高
    int layoutLeftTrailing(HDC dc, size_t slotIndex, int x, int y, int innerW, const std::vector<Trail>& trails,
                           bool center = true) {
        const Row& row = slots_[slotIndex].row;
        const int rowPad = px(9);
        int trailW = 0;
        int trailH = 0;
        for (size_t i = 0; i < trails.size(); ++i) {
            trailW += trails[i].w + (i > 0 ? trails[i].gapBefore : 0);
            trailH = std::max(trailH, trails[i].h);
        }
        const int leftW = std::max(px(120), innerW - trailW - (trails.empty() ? 0 : px(16)));
        const bool isToggle = row.kind == Row::Kind::toggle;
        const int glyph = isToggle ? px(22) : 0;
        Ctl* title = find(slotIndex, isToggle ? Role::check : Role::title, 0);
        Ctl* sub = find(slotIndex, Role::subtitle, 0);
        const int lineH = lineHeight(dc, fonts_->body);
        const int titleH = row.title.empty() ? 0 : std::max(lineH, textHeight(dc, fonts_->body, wide(row.title),
                                                                                 leftW - glyph));
        const int subH = row.subtitle.empty() ? 0 : textHeight(dc, fonts_->note, wide(row.subtitle), leftW - glyph);
        const int leftH = titleH + (subH > 0 ? px(2) + subH : 0);
        const int contentH = std::max(leftH, trailH);
        const int rowH = std::max(px(40), contentH + 2 * rowPad);
        const int top = center ? y + (rowH - leftH) / 2 : y + rowPad;
        if (title) title->rect = {x, top, x + leftW, top + std::max(titleH, isToggle ? px(20) : 0)};
        if (sub) sub->rect = {x + glyph, top + titleH + px(2), x + leftW, top + titleH + px(2) + subH};
        int tx = x + innerW - trailW;
        for (size_t i = 0; i < trails.size(); ++i) {
            if (i > 0) tx += trails[i].gapBefore;
            const Trail& t = trails[i];
            const int ty = center ? y + (rowH - t.h) / 2 : y + rowPad;
            if (t.ctl == static_cast<size_t>(-1)) {
                slots_[slotIndex].trailingPaintBox = {tx, ty, tx + t.w, ty + t.h};
            } else {
                ctls_[t.ctl].rect = {tx, ty, tx + t.w, ty + t.h};
            }
            tx += t.w;
        }
        return rowH;
    }

    /// 右边那一串：值、自画的小块、滑块、输入框、分段、按钮、行内格子
    std::vector<Trail> trailsFor(HDC dc, size_t slotIndex, int innerW) {
        const Row& row = slots_[slotIndex].row;
        std::vector<Trail> trails;
        const int gap = px(8);
        for (size_t ci = 0; ci < ctls_.size(); ++ci) {
            const Ctl& c = ctls_[ci];
            if (c.slot != slotIndex) continue;
            switch (c.role) {
                case Role::value: {
                    if (row.value.empty()) break;
                    const std::wstring value = wide(row.value);
                    const int maxW = std::max(px(120), innerW * 11 / 20);
                    const int oneLine = textWidth(dc, fonts_->note, value) + px(2);
                    const int w = std::min(maxW, oneLine);
                    const int h = oneLine <= maxW ? lineHeight(dc, fonts_->note) : textHeight(dc, fonts_->note, value, w);
                    trails.push_back({ci, w, h, gap});
                    if (row.trailingPaint && row.trailingPaintDip > 0) {
                        trails.push_back({static_cast<size_t>(-1), px(static_cast<float>(row.trailingPaintDip)),
                                          px(static_cast<float>(row.trailingPaintDip)), px(10)});
                    }
                    break;
                }
                case Role::slider:
                    trails.push_back({ci, px(static_cast<float>(row.sliderWidthDip)), px(30), gap});
                    break;
                case Role::edit: trails.push_back({ci, px(static_cast<float>(row.editWidthDip)), px(26), gap}); break;
                case Role::segment: {
                    const int w = std::max(px(52), textWidth(dc, fonts_->body, wide(row.buttons[static_cast<size_t>(c.index)])) +
                                                       px(22));
                    trails.push_back({ci, w, px(28), c.index == 0 ? gap : px(2)});
                    break;
                }
                case Role::button:
                    if (row.kind != Row::Kind::list) {
                        trails.push_back({ci, buttonWidth(dc, row.buttons[static_cast<size_t>(c.index)]), px(28), px(6)});
                    }
                    break;
                case Role::tile:
                    if (row.tilesInline) {
                        trails.push_back({ci, px(static_cast<float>(row.tileMinDip)),
                                          px(static_cast<float>(row.tileHeightDip)), px(4)});
                    }
                    break;
                default: break;
            }
        }
        // 没有值时节拍灯这种小块也要摆上
        if (row.value.empty() && row.trailingPaint && row.trailingPaintDip > 0) {
            trails.insert(trails.begin(), Trail{static_cast<size_t>(-1), px(static_cast<float>(row.trailingPaintDip)),
                                           px(static_cast<float>(row.trailingPaintDip)), gap});
        }
        return trails;
    }

    int layoutRow(HDC dc, size_t slotIndex, int x, int y, int innerW) {
        Slot& slot = slots_[slotIndex];
        const Row& row = slot.row;
        slot.paintBox = {0, 0, 0, 0};
        slot.trailingPaintBox = {0, 0, 0, 0};
        const int rowPad = px(9);
        switch (row.kind) {
            case Row::Kind::toggle:
            case Row::Kind::info:
            case Row::Kind::action:
            case Row::Kind::segmented:
            case Row::Kind::slider:
            case Row::Kind::edit:
                return layoutLeftTrailing(dc, slotIndex, x, y, innerW, trailsFor(dc, slotIndex, innerW));
            case Row::Kind::list: {
                std::vector<Trail> trails;
                for (size_t ci = 0; ci < ctls_.size(); ++ci) {
                    if (ctls_[ci].slot == slotIndex && ctls_[ci].role == Role::button) {
                        trails.push_back({ci, buttonWidth(dc, row.buttons[static_cast<size_t>(ctls_[ci].index)]), px(28),
                                          px(6)});
                    }
                }
                const int headerH = layoutLeftTrailing(dc, slotIndex, x, y, innerW, trails);
                int itemH = lineHeight(dc, fonts_->body) + px(4);
                Ctl* list = find(slotIndex, Role::list, 0);
                if (list && list->hwnd) {
                    const int measured = static_cast<int>(SendMessageW(list->hwnd, LB_GETITEMHEIGHT, 0, 0));
                    if (measured > 0) itemH = measured;
                }
                const int listH = itemH * std::max(1, row.visibleRows) + px(4);
                const int listTop = y + headerH - rowPad / 2;
                if (list) list->rect = {x, listTop, x + innerW, listTop + listH};
                return headerH - rowPad / 2 + listH + rowPad;
            }
            case Row::Kind::tiles: {
                if (row.tilesInline) return layoutLeftTrailing(dc, slotIndex, x, y, innerW, trailsFor(dc, slotIndex, innerW));
                int top = y + rowPad;
                Ctl* title = find(slotIndex, Role::title, 0);
                Ctl* sub = find(slotIndex, Role::subtitle, 0);
                if (!row.title.empty() && title) {
                    const int h = textHeight(dc, fonts_->body, wide(row.title), innerW);
                    title->rect = {x, top, x + innerW, top + h};
                    top += h + px(2);
                }
                if (!row.subtitle.empty() && sub) {
                    const int h = textHeight(dc, fonts_->note, wide(row.subtitle), innerW);
                    sub->rect = {x, top, x + innerW, top + h};
                    top += h;
                }
                if (!row.title.empty() || !row.subtitle.empty()) top += px(8);
                const int n = static_cast<int>(row.tiles.size());
                const int sp = px(10);
                int cols = 1;
                int tileW = px(static_cast<float>(row.tileMinDip));
                if (row.tilesFill) {
                    cols = std::max(1, n);
                    tileW = (innerW - (cols - 1) * sp) / cols;
                } else {
                    cols = std::max(1, (innerW + sp) / (px(static_cast<float>(row.tileMinDip)) + sp));
                    tileW = std::min(px(static_cast<float>(row.tileMaxDip)), (innerW - (cols - 1) * sp) / cols);
                }
                const int tileH = px(static_cast<float>(row.tileHeightDip));
                for (Ctl& c : ctls_) {
                    if (c.slot != slotIndex || c.role != Role::tile) continue;
                    const int col = c.index % cols;
                    const int line = c.index / cols;
                    const int tx = x + col * (tileW + sp);
                    const int ty = top + line * (tileH + sp);
                    c.rect = {tx, ty, tx + tileW, ty + tileH};
                }
                const int lines = n == 0 ? 0 : (n + cols - 1) / cols;
                top += lines * tileH + std::max(0, lines - 1) * sp;
                return top + rowPad - y;
            }
            case Row::Kind::paint: {
                const int h = px(static_cast<float>(row.heightDip));
                slot.paintBox = {x, y, x + innerW, y + h};
                return h;
            }
            case Row::Kind::view: {
                const int h = px(static_cast<float>(row.heightDip));
                const int vw = row.viewWidthDip > 0 ? std::min(innerW, px(static_cast<float>(row.viewWidthDip))) : innerW;
                if (Ctl* view = find(slotIndex, Role::view, 0)) view->rect = {x, y, x + vw, y + h};
                if (row.paint && vw < innerW) slot.paintBox = {x + vw + px(18), y, x + innerW, y + h};
                return h;
            }
            case Row::Kind::text: {
                const int h = textHeight(dc, fonts_->note, wide(row.title), innerW);
                if (Ctl* text = find(slotIndex, Role::text, 0)) text->rect = {x, y + px(2), x + innerW, y + px(2) + h};
                return h + px(10);
            }
        }
        return px(40);
    }

    void layout() {
        if (!hwnd_ || !fonts_) return;
        RECT client;
        GetClientRect(hwnd_, &client);
        HDC dc = GetDC(hwnd_);
        const int margin = px(28);
        const int cardPad = px(14);
        const int x0 = margin;
        const int cardW = std::max(px(320), static_cast<int>(client.right) - 2 * margin);
        int y = px(18);
        const int titleH = lineHeight(dc, fonts_->pageTitle);
        titleBox_ = {x0, y, x0 + cardW, y + titleH};
        y += titleH + px(14);
        for (SectionBox& sec : sections_) {
            if (!sec.title.empty()) {
                const int h = lineHeight(dc, fonts_->caption);
                sec.titleBox = {x0 + px(4), y, x0 + cardW, y + h};
                y += h + px(6);
            } else {
                sec.titleBox = {0, 0, 0, 0};
            }
            const int cardTop = y;
            const int innerX = sec.plain ? x0 : x0 + cardPad;
            const int innerW = sec.plain ? cardW : cardW - 2 * cardPad;
            for (size_t i = 0; i < sec.slotCount; ++i) {
                const size_t s = sec.firstSlot + i;
                const int h = layoutRow(dc, s, innerX, y, innerW);
                slots_[s].box = {x0, y, x0 + cardW, y + h};
                y += h;
                if (sec.plain && i + 1 < sec.slotCount) y += px(12);
            }
            sec.card = {x0, cardTop, x0 + cardW, y};
            if (!sec.footer.empty()) {
                const int h = textHeight(dc, fonts_->note, wide(sec.footer), cardW - px(8));
                sec.footerBox = {x0 + px(4), y + px(6), x0 + cardW - px(4), y + px(6) + h};
                y = sec.footerBox.bottom;
            } else {
                sec.footerBox = {0, 0, 0, 0};
            }
            y += px(20);
        }
        ReleaseDC(hwnd_, dc);
        contentHeight_ = y + px(8);
        updateScrollBar();
        place();
    }

    void updateScrollBar() {
        RECT client;
        GetClientRect(hwnd_, &client);
        const int maxScroll = std::max(0, contentHeight_ - static_cast<int>(client.bottom));
        scrollY_ = std::max(0, std::min(scrollY_, maxScroll));
        SCROLLINFO si = {};
        si.cbSize = sizeof(si);
        si.fMask = SIF_RANGE | SIF_PAGE | SIF_POS;
        si.nMin = 0;
        si.nMax = std::max(0, contentHeight_ - 1);
        si.nPage = static_cast<UINT>(std::max(0, static_cast<int>(client.bottom)));
        si.nPos = scrollY_;
        SetScrollInfo(hwnd_, SB_VERT, &si, TRUE);
    }

    /// 按内容坐标减滚动摆控件；有任何一个挪了就整页重画一次（控件先 SWP_NOREDRAW，少闪）
    void place() {
        HDWP batch = BeginDeferWindowPos(static_cast<int>(ctls_.size()));
        bool moved = false;
        for (Ctl& c : ctls_) {
            if (!c.hwnd) continue;
            RECT r = c.rect;
            OffsetRect(&r, 0, -scrollY_);
            const bool visible = c.visible && !IsRectEmpty(&c.rect);
            if (c.everPlaced && EqualRect(&r, &c.placed) && visible == c.placedVisible) continue;
            c.everPlaced = true;
            c.placed = r;
            c.placedVisible = visible;
            moved = true;
            const UINT flags = SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOREDRAW | (visible ? SWP_SHOWWINDOW : SWP_HIDEWINDOW);
            if (batch) {
                batch = DeferWindowPos(batch, c.hwnd, nullptr, r.left, r.top, r.right - r.left, r.bottom - r.top, flags);
            } else {
                SetWindowPos(c.hwnd, nullptr, r.left, r.top, r.right - r.left, r.bottom - r.top, flags);
            }
        }
        if (batch) EndDeferWindowPos(batch);
        if (moved) {
            RedrawWindow(hwnd_, nullptr, nullptr, RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN);
        } else {
            InvalidateRect(hwnd_, nullptr, FALSE);
        }
    }

    void setScroll(int y) {
        RECT client;
        GetClientRect(hwnd_, &client);
        const int maxScroll = std::max(0, contentHeight_ - static_cast<int>(client.bottom));
        const int next = std::max(0, std::min(y, maxScroll));
        if (next == scrollY_) return;
        scrollY_ = next;
        SetScrollPos(hwnd_, SB_VERT, scrollY_, TRUE);
        place();
    }

    // MARK: 画

    void paint(HDC target, const RECT& dirty) {
        RECT client;
        GetClientRect(hwnd_, &client);
        const int w = std::max(1, static_cast<int>(client.right));
        const int h = std::max(1, static_cast<int>(client.bottom));
        HDC dc = CreateCompatibleDC(target);
        HBITMAP bmp = CreateCompatibleBitmap(target, w, h);
        HGDIOBJ oldBmp = SelectObject(dc, bmp);
        const Palette& p = palette();
        FillRect(dc, &client, windowBrush_);
        auto shifted = [&](RECT r) {
            OffsetRect(&r, 0, -scrollY_);
            return r;
        };
        drawText(dc, fonts_->pageTitle, wide(title_), shifted(titleBox_), p.text, DT_LEFT | DT_TOP | DT_SINGLELINE);
        const PaintContext ctx{dc, *fonts_};
        for (const SectionBox& sec : sections_) {
            if (!sec.title.empty()) {
                drawText(dc, fonts_->caption, wide(sec.title), shifted(sec.titleBox), p.secondary,
                         DT_LEFT | DT_TOP | DT_SINGLELINE);
            }
            if (!sec.plain && sec.slotCount > 0) {
                const RECT card = shifted(sec.card);
                RECT overlap;
                // 只画和这次要重画的区域有交集的卡片（节拍灯 30fps 只重画一小块）
                if (IntersectRect(&overlap, &card, &dirty)) {
                    fillRoundRect(dc, card, static_cast<float>(px(8)), p.card, 255, p.cardBorder, 1.0f);
                    HPEN pen = CreatePen(PS_SOLID, 1, p.divider);
                    HGDIOBJ oldPen = SelectObject(dc, pen);
                    for (size_t i = 1; i < sec.slotCount; ++i) {
                        const RECT box = shifted(slots_[sec.firstSlot + i].box);
                        MoveToEx(dc, box.left + px(14), box.top, nullptr);
                        LineTo(dc, box.right - 1, box.top);
                    }
                    SelectObject(dc, oldPen);
                    DeleteObject(pen);
                }
            }
            if (!sec.footer.empty()) drawText(dc, fonts_->note, wide(sec.footer), shifted(sec.footerBox), p.secondary);
            for (size_t i = 0; i < sec.slotCount; ++i) {
                const Slot& slot = slots_[sec.firstSlot + i];
                RECT overlap;
                if (slot.row.paint && !IsRectEmpty(&slot.paintBox)) {
                    const RECT r = shifted(slot.paintBox);
                    if (IntersectRect(&overlap, &r, &dirty)) slot.row.paint(ctx, r);
                }
                if (slot.row.trailingPaint && !IsRectEmpty(&slot.trailingPaintBox)) {
                    const RECT r = shifted(slot.trailingPaintBox);
                    if (IntersectRect(&overlap, &r, &dirty)) slot.row.trailingPaint(ctx, r);
                }
            }
        }
        BitBlt(target, dirty.left, dirty.top, dirty.right - dirty.left, dirty.bottom - dirty.top, dc, dirty.left,
               dirty.top, SRCCOPY);
        SelectObject(dc, oldBmp);
        DeleteObject(bmp);
        DeleteDC(dc);
    }

    void drawTile(const DRAWITEMSTRUCT& item) {
        const Ctl* c = ctlFor(item.hwndItem);
        if (!c || c->role != Role::tile) return;
        const Row& row = slots_[c->slot].row;
        if (static_cast<size_t>(c->index) >= row.tiles.size()) return;
        const Tile& tile = row.tiles[static_cast<size_t>(c->index)];
        const RECT& rc = item.rcItem;
        const int w = std::max(1, static_cast<int>(rc.right - rc.left));
        const int h = std::max(1, static_cast<int>(rc.bottom - rc.top));
        HDC dc = CreateCompatibleDC(item.hDC);
        HBITMAP bmp = CreateCompatibleBitmap(item.hDC, w, h);
        HGDIOBJ oldBmp = SelectObject(dc, bmp);
        RECT local = {0, 0, w, h};
        FillRect(dc, &local, sections_[slots_[c->slot].section].plain ? windowBrush_ : cardBrush_);
        if (tile.paint) tile.paint(PaintContext{dc, *fonts_}, local, tile, (item.itemState & ODS_FOCUS) != 0);
        BitBlt(item.hDC, rc.left, rc.top, w, h, dc, 0, 0, SRCCOPY);
        SelectObject(dc, oldBmp);
        DeleteObject(bmp);
        DeleteDC(dc);
    }

    // MARK: 回调

    Ctl* find(size_t slot, Role role, int index) {
        for (Ctl& c : ctls_) {
            if (c.slot == slot && c.role == role && c.index == index) return &c;
        }
        return nullptr;
    }

    const Ctl* ctlFor(HWND h) const {
        if (!h || !hwnd_ || GetParent(h) != hwnd_) return nullptr;
        for (const Ctl& c : ctls_) {
            if (c.hwnd == h) return &c;
        }
        return nullptr;
    }

    /// 回调拷一份再跑：跑的过程中（比如弹了 MessageBox）slots_ 不会被换掉，但保险起见不握引用
    template <typename Fn, typename Arg>
    void dispatch(const Fn& fn, Arg arg) {
        if (!fn) return;
        const Fn copy = fn;
        ++inAction_;
        copy(arg);
        --inAction_;
        PostMessageW(hwnd_, kAfterActionMessage, 0, 0);
    }

    void command(HWND child, int code) {
        const Ctl* found = ctlFor(child);
        if (!found) return;
        const Ctl c = *found;
        Row& row = slots_[c.slot].row;
        switch (c.role) {
            case Role::check:
                if (code == BN_CLICKED && row.enabled) {
                    // 先在本地翻过来：刷新（PostMessage 过来的）之前再点一下也是来回切
                    row.on = !row.on;
                    SendMessageW(c.hwnd, BM_SETCHECK, row.on ? BST_CHECKED : BST_UNCHECKED, 0);
                    dispatch(row.onPress, row.on ? 1 : 0);
                }
                break;
            case Role::button:
                if (code == BN_CLICKED && buttonEnabled(row, static_cast<size_t>(c.index))) dispatch(row.onOpen ? row.onOpen : row.onPress, c.index);
                break;
            case Role::segment:
                if (code == BN_CLICKED && row.enabled && row.selected != c.index) {
                    row.selected = c.index;
                    dispatch(row.onPress, c.index);
                }
                break;
            case Role::tile:
                if (code == BN_CLICKED && row.enabled && static_cast<size_t>(c.index) < row.tiles.size() &&
                    row.tiles[static_cast<size_t>(c.index)].enabled) {
                    dispatch(row.onPress, c.index);
                }
                break;
            case Role::edit:
                if (code == EN_CHANGE && !updatingText_) {
                    const std::wstring typed = windowText(c.hwnd);
                    // 打的字就是数据的新值：记下来，刷新时不再往回设
                    for (Ctl& ctl : ctls_) {
                        if (ctl.hwnd == c.hwnd) ctl.model = typed;
                    }
                    row.text = utf8(typed);
                    dispatch(row.onText, row.text);
                }
                break;
            case Role::list:
                if (code == LBN_SELCHANGE) {
                    row.selected = static_cast<int>(SendMessageW(c.hwnd, LB_GETCURSEL, 0, 0));
                    dispatch(row.onSelect, row.selected);
                }
                break;
            default: break;
        }
    }

    void slider(HWND child) {
        const Ctl* found = ctlFor(child);
        if (!found || found->role != Role::slider) return;
        Row& row = slots_[found->slot].row;
        const int pos = static_cast<int>(SendMessageW(child, TBM_GETPOS, 0, 0));
        if (pos == row.position) return;
        row.position = pos;
        dispatch(row.onSlide, pos);
    }

    LRESULT colorFor(HDC dc, HWND child) {
        const Ctl* c = ctlFor(child);
        const bool plain = c && sections_[slots_[c->slot].section].plain;
        SetBkColor(dc, plain ? palette().window : palette().card);
        SetTextColor(dc, c ? toneColor(c->tone) : palette().text);
        return reinterpret_cast<LRESULT>(plain ? windowBrush_ : cardBrush_);
    }

    /// 滑块自己吃滚轮（会改值）：转给页面去滚
    static std::unordered_map<HWND, WNDPROC>& oldProcs() {
        static std::unordered_map<HWND, WNDPROC> map;
        return map;
    }

    static LRESULT CALLBACK wheelForwardProc(HWND h, UINT msg, WPARAM wp, LPARAM lp) {
        auto it = oldProcs().find(h);
        const WNDPROC old = it == oldProcs().end() ? DefWindowProcW : it->second;
        if (msg == WM_MOUSEWHEEL) return SendMessageW(GetParent(h), msg, wp, lp);
        if (msg == WM_NCDESTROY && it != oldProcs().end()) {
            SetWindowLongPtrW(h, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(old));
            oldProcs().erase(it);
        }
        return CallWindowProcW(old, h, msg, wp, lp);
    }

    static void forwardWheel(HWND h) {
        if (!h) return;
        const LONG_PTR old = SetWindowLongPtrW(h, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&PageView::wheelForwardProc));
        oldProcs()[h] = reinterpret_cast<WNDPROC>(old);
    }

    static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
        if (msg == WM_NCCREATE) {
            auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
            SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
        }
        auto* self = reinterpret_cast<PageView*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (!self || !self->fonts_) return DefWindowProcW(hwnd, msg, wp, lp);
        switch (msg) {
            case WM_ERASEBKGND: return 1;
            case WM_PAINT: {
                PAINTSTRUCT ps;
                HDC dc = BeginPaint(hwnd, &ps);
                self->paint(dc, ps.rcPaint);
                EndPaint(hwnd, &ps);
                return 0;
            }
            case WM_SIZE:
                self->layout();
                return 0;
            case WM_COMMAND:
                if (lp) self->command(reinterpret_cast<HWND>(lp), HIWORD(wp));
                return 0;
            case WM_HSCROLL:
                if (lp) self->slider(reinterpret_cast<HWND>(lp));
                return 0;
            case WM_DRAWITEM:
                self->drawTile(*reinterpret_cast<const DRAWITEMSTRUCT*>(lp));
                return TRUE;
            case WM_CTLCOLORSTATIC:
            case WM_CTLCOLORBTN:
                return self->colorFor(reinterpret_cast<HDC>(wp), reinterpret_cast<HWND>(lp));
            case WM_VSCROLL: {
                RECT client;
                GetClientRect(hwnd, &client);
                SCROLLINFO si = {};
                si.cbSize = sizeof(si);
                si.fMask = SIF_ALL;
                GetScrollInfo(hwnd, SB_VERT, &si);
                int y = self->scrollY_;
                switch (LOWORD(wp)) {
                    case SB_LINEUP: y -= self->px(40); break;
                    case SB_LINEDOWN: y += self->px(40); break;
                    case SB_PAGEUP: y -= client.bottom * 9 / 10; break;
                    case SB_PAGEDOWN: y += client.bottom * 9 / 10; break;
                    case SB_THUMBTRACK:
                    case SB_THUMBPOSITION: y = si.nTrackPos; break;
                    case SB_TOP: y = 0; break;
                    case SB_BOTTOM: y = self->contentHeight_; break;
                    default: break;
                }
                self->setScroll(y);
                return 0;
            }
            case WM_MOUSEWHEEL: {
                self->wheelRemainder_ += GET_WHEEL_DELTA_WPARAM(wp);
                const int notches = self->wheelRemainder_ / WHEEL_DELTA;
                if (notches != 0) {
                    self->wheelRemainder_ -= notches * WHEEL_DELTA;
                    self->setScroll(self->scrollY_ - notches * self->px(56));
                }
                return 0;
            }
            case kAfterActionMessage:
                if (self->afterAction) self->afterAction();
                return 0;
            case WM_NCDESTROY:
                SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
                if (self->hwnd_ == hwnd) {
                    self->hwnd_ = nullptr;
                    self->ctls_.clear();
                    self->slots_.clear();
                }
                break;
            default: break;
        }
        return DefWindowProcW(hwnd, msg, wp, lp);
    }
};

}  // namespace settingsui
}  // namespace coolcat
