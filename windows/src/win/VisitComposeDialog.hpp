#pragma once
// Sources/VisitComposePanel.swift + VisitComposeImageRow.swift + VisitComposeTextField.swift 的 Windows 版：
// 给同事带话或给来串门的猫回话时弹出的轻量输入框（SwiftUI 面板 → 代码建的 Win32 窗口，没有 .rc）。
//   · 和 SwiftUI 一样的几块：标题 + 样式说明（带话）/ 它带了什么话（回话）、带话样式三选一、单行输入框 + 字数、
//     附图一行（只在带话、而且对方收得了图时能用：添加图片… / 换一张… / 移除，带缩略图）、常用带话 + 🎲 随机一句、取消 / 出发
//   · 输入框：最多 VisitLetter::maxLength 个字（按码点，和 VisitLetter.clean 一样），输入法组字时不截、不打断；
//     弹出就拿焦点；回车提交、Esc 取消（输入法组字时回车归输入法）；没字时画灰色提示
//   · 附图：Ctrl+V 剪贴板里是图而不是字时附上（不往输入框里粘），把图片文件拖进来（WM_DROPFILES），文件对话框选
//   · 字体：Microsoft YaHei UI（中文、英文都有字形）按窗口所在显示器的 DPI 换算；拖到另一块屏幕（WM_DPICHANGED）整个重排
// 按钮全部自绘（BS_OWNERDRAW）：app.manifest 没声明 Common Controls 6，系统按钮会是 Win95 样式；自绘的在哪都一样。
// 主消息循环没有 IsDialogMessage：Tab / Enter / Esc 由子控件的子类过程自己处理。
// 提交、取消都 PostMessage 回自己再做（按钮的通知还在栈上时别把窗口收起来，回调里外面可能马上再 present 一次）。
#include <windows.h>
#include <windowsx.h>
#include <imm.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>
#include "PaperIcons.hpp"
#include "../core/CatPhysics.hpp"
#include "../core/CatProfileMine.hpp"
#include "../core/VisitProtocol.hpp"
#include "VisitLetterImage.hpp"

#pragma comment(lib, "imm32.lib")
#pragma comment(lib, "comdlg32.lib")

namespace coolcat {

// MARK: - Compose Mode

/// enum VisitComposeMode（有关联值）→ kind + 字段
struct VisitComposeMode {
    enum class Kind {
        /// allowsImage：对方版本够新，收得了带话附图
        note,
        reply
    };
    Kind kind = Kind::note;
    // .note(peerID:peerName:initialStyle:allowsImage:)
    std::string peerID;
    std::string peerName;
    VisitNoteStyle initialStyle = VisitNoteStyle::envelope;
    bool allowsImage = false;
    // .reply(visitorID:guestName:incomingNote:)（Swift 的 UUID → 字符串，VisitCompanion 的移植自己定怎么表示）
    std::string visitorID;
    std::string guestName;
    std::optional<std::string> incomingNote;

    static VisitComposeMode note(const std::string& peerID, const std::string& peerName,
                                 VisitNoteStyle initialStyle = VisitNoteStyle::envelope, bool allowsImage = false) {
        VisitComposeMode mode;
        mode.kind = Kind::note;
        mode.peerID = peerID;
        mode.peerName = peerName;
        mode.initialStyle = initialStyle;
        mode.allowsImage = allowsImage;
        return mode;
    }

    static VisitComposeMode reply(const std::string& visitorID, const std::string& guestName,
                                  std::optional<std::string> incomingNote) {
        VisitComposeMode mode;
        mode.kind = Kind::reply;
        mode.visitorID = visitorID;
        mode.guestName = guestName;
        mode.incomingNote = std::move(incomingNote);
        return mode;
    }
};

// MARK: - Controller

/// 给同事带话或给来串门的猫回话时弹出的轻量悬浮输入框
class VisitComposeController {
public:
    /// 写的话（只附了图时可能是空串）、样式、附的图
    using SubmitHandler =
        std::function<void(const std::string& text, VisitNoteStyle style, const std::optional<CanvasImage>& image)>;

    VisitComposeController() = default;
    VisitComposeController(const VisitComposeController&) = delete;
    VisitComposeController& operator=(const VisitComposeController&) = delete;

    ~VisitComposeController() {
        if (hwnd_) {
            // 子控件的子类过程从父窗口的 GWLP_USERDATA 找控制器：先清掉，再销毁
            SetWindowLongPtrW(hwnd_, GWLP_USERDATA, 0);
            DestroyWindow(hwnd_);
            hwnd_ = nullptr;
        }
        clearFonts();
        if (incomingBrush_) DeleteObject(incomingBrush_);
    }

    void present(const VisitComposeMode& mode, SubmitHandler onSubmit, std::function<void()> onClose = nullptr) {
        finishCloseCallback();
        onCloseCallback_ = std::move(onClose);
        attachment_.reset();
        mode_ = mode;
        onSubmit_ = std::move(onSubmit);
        selectedStyle_ = mode.kind == VisitComposeMode::Kind::note ? mode.initialStyle : VisitNoteStyle::envelope;
        text_.clear();
        if (!ensureWindow()) return;

        const RoamScreen screen = visit_win::screenUnderMouse();
        const Rect& visible = screen.visibleFrame;
        setScale(visit_win::dpiScaleAt({visible.midX(), visible.midY()}));
        build();

        // 窗口大小（含标题栏）；Mac 坐标：中心在可见区域正中、再往上 40 点
        const SIZE outer = outerSize();
        const float w = static_cast<float>(outer.cx);
        const float h = static_cast<float>(outer.cy);
        const Rect frame{visible.midX() - w / 2, visible.midY() - h / 2 + 40 * scale_, w, h};
        const RECT win = visit_win::toWindowsRect(frame);
        SetWindowPos(hwnd_, HWND_TOPMOST, win.left, win.top, outer.cx, outer.cy, SWP_NOACTIVATE);
        ShowWindow(hwnd_, SW_SHOW);
        SetForegroundWindow(hwnd_);
        focusText();
        // 带话、对方收得了图：Ctrl+V 贴图、拖图进来
        DragAcceptFiles(hwnd_, allowsImage() ? TRUE : FALSE);
    }

    void dismiss() {
        if (hwnd_ && IsWindowVisible(hwnd_)) ShowWindow(hwnd_, SW_HIDE);
        finishCloseCallback();
    }

    bool isVisible() const { return hwnd_ && IsWindowVisible(hwnd_); }

    HWND handle() const { return hwnd_; }

    LRESULT windowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
        switch (msg) {
            case WM_COMMAND: {
                const int id = LOWORD(wp);
                const int code = HIWORD(wp);
                if (id == kEdit && code == EN_CHANGE) {
                    editChanged();
                    return 0;
                }
                if (id == kEdit && (code == EN_SETFOCUS || code == EN_KILLFOCUS)) {
                    InvalidateRect(hwnd, &editBox_, FALSE);
                    return 0;
                }
                if (code == BN_CLICKED) {
                    clicked(id);
                    return 0;
                }
                break;
            }
            case WM_DRAWITEM:
                drawItem(*reinterpret_cast<const DRAWITEMSTRUCT*>(lp));
                return TRUE;
            case WM_CTLCOLORSTATIC: return colorStatic(reinterpret_cast<HDC>(wp), reinterpret_cast<HWND>(lp));
            case WM_CTLCOLOREDIT: {
                HDC dc = reinterpret_cast<HDC>(wp);
                SetTextColor(dc, GetSysColor(COLOR_WINDOWTEXT));
                SetBkColor(dc, GetSysColor(COLOR_WINDOW));
                return reinterpret_cast<LRESULT>(GetSysColorBrush(COLOR_WINDOW));
            }
            case WM_ACTIVATE:
                // 切回来时把焦点还给上次的控件（默认会落在父窗口上，打字就没处去了）
                if (LOWORD(wp) == WA_INACTIVE) {
                    HWND focus = GetFocus();
                    if (focus && GetParent(focus) == hwnd) lastFocus_ = focus;
                } else {
                    HWND target = lastFocus_ && IsWindow(lastFocus_) && GetParent(lastFocus_) == hwnd
                                      ? lastFocus_
                                      : GetDlgItem(hwnd, kEdit);
                    if (target) SetFocus(target);
                }
                return 0;
            case WM_ERASEBKGND: return 1;
            case WM_PAINT: {
                PAINTSTRUCT ps;
                HDC dc = BeginPaint(hwnd, &ps);
                paint(dc, ps.rcPaint);
                EndPaint(hwnd, &ps);
                return 0;
            }
            case WM_KEYDOWN:
                if (handleKey(hwnd, wp)) return 0;
                break;
            case WM_DROPFILES: {
                const HDROP drop = reinterpret_cast<HDROP>(wp);
                if (allowsImage()) {
                    if (auto image = VisitLetterImage::imageFromFile(VisitLetterImage::firstDroppedFile(drop))) {
                        setAttachment(*image);
                    }
                }
                DragFinish(drop);
                return 0;
            }
            case WM_DPICHANGED: {
                const float next = static_cast<float>(LOWORD(wp)) / 96.0f;
                if (std::fabs(next - scale_) > 0.01f) {
                    const RECT* suggested = reinterpret_cast<const RECT*>(lp);
                    const std::wstring keep = editText();
                    setScale(next);
                    build();
                    setEditText(visit_win::narrow(keep));
                    const SIZE outer = outerSize();
                    SetWindowPos(hwnd, nullptr, suggested->left, suggested->top, outer.cx, outer.cy,
                                 SWP_NOZORDER | SWP_NOACTIVATE);
                }
                return 0;
            }
            case WM_CLOSE:
                // 标题栏的 ×：windowWillClose
                ShowWindow(hwnd, SW_HIDE);
                finishCloseCallback();
                return 0;
            default:
                if (msg == kSubmitMessage) {
                    submitIfAllowed();
                    return 0;
                }
                if (msg == kCancelMessage) {
                    dismiss();
                    return 0;
                }
                break;
        }
        return DefWindowProcW(hwnd, msg, wp, lp);
    }

private:
    // MARK: 控件编号

    enum : int {
        kTitle = 100,
        kDescription,
        kIncoming,
        kStyleLabel = 110,
        kStyleFirst = 111,  // 111...113：三种样式
        kEdit = 120,
        kCounter,
        kImageOldPeer = 130,
        kAddImage,
        kAddImageHint,
        kImageLabel,
        kReplaceImage,
        kRemoveImage,
        kPresetLabel = 140,
        kRandomPreset,
        kPresetEmpty,
        kCancel = 190,
        kPrimary,
        kPresetFirst = 200,  // 200...：常用带话
    };

    static constexpr UINT kSubmitMessage = WM_APP + 0x61;
    static constexpr UINT kCancelMessage = WM_APP + 0x62;
    static constexpr const wchar_t* kClass = L"CoolCatVisitCompose";
    static constexpr const wchar_t* kOriginalProc = L"CoolCat.ComposeOriginalProc";
    static constexpr float panelWidth = 396;
    static constexpr float imageRowHeight = 72;

    // MARK: 状态（SwiftUI 的 @State / attachment）

    bool isReplyMode() const { return mode_.kind == VisitComposeMode::Kind::reply; }

    /// 写带话、而且对方收得了图
    bool allowsImage() const { return mode_.kind == VisitComposeMode::Kind::note && mode_.allowsImage; }

    std::optional<std::string> cleanedText() const { return VisitLetter::cleanNonEmpty(text_); }

    size_t cleanedCount() const {
        const std::optional<std::string> cleaned = cleanedText();
        return cleaned ? utf8Count(*cleaned) : 0;
    }

    /// 只附了图、没写字也能发（带话写成「给你带了一张图」）
    bool primaryDisabled() const { return !cleanedText() && !attachment_; }

    std::string primaryTitle() const {
        if (isReplyMode()) return "让它带回去";
        return primaryTitle(selectedStyle_);
    }

    static std::string primaryTitle(VisitNoteStyle style) {
        switch (style) {
            case VisitNoteStyle::envelope: return "💌 带话出发";
            case VisitNoteStyle::fullScreen: return "📜 送大信纸";
            case VisitNoteStyle::urgent: return "🚨 加急出发";
        }
        return "";
    }

    static std::string styleDescription(VisitNoteStyle style) {
        switch (style) {
            case VisitNoteStyle::envelope: return "小猫叼着信封送过去，在对方头顶自动翻盖拆开展示";
            case VisitNoteStyle::fullScreen: return "小猫跑过去坐下，在对方屏幕上铺开一张大信纸展示";
            case VisitNoteStyle::urgent: return "🚨 在对方屏幕上连续弹出大片加急气泡占满屏幕，直到对方点收起或回话";
        }
        return "";
    }

    std::string placeholder() const {
        return isReplyMode() ? "写一句让小猫带回去的话…"
                             : "写一句让小猫带过去的话（最多 " + std::to_string(VisitLetter::maxLength) + " 字）";
    }

    // MARK: 动作

    void submitIfAllowed() {
        if (primaryDisabled() || !isVisible()) return;
        const std::string text = cleanedText().value_or("");
        const VisitNoteStyle style = selectedStyle_;
        const std::optional<CanvasImage> image = allowsImage() ? attachment_ : std::nullopt;
        const SubmitHandler onSubmit = onSubmit_;
        // closeAndNotify(after:)
        ShowWindow(hwnd_, SW_HIDE);
        if (onSubmit) onSubmit(text, style, image);
        finishCloseCallback();
    }

    void finishCloseCallback() {
        attachment_.reset();
        std::function<void()> callback = std::move(onCloseCallback_);
        onCloseCallback_ = nullptr;
        if (callback) callback();
    }

    void clicked(int id) {
        if (id >= kStyleFirst && id < kStyleFirst + 3) {
            selectStyle(VisitNoteStyleAllCases()[static_cast<size_t>(id - kStyleFirst)]);
        } else if (id == kAddImage || id == kReplaceImage) {
            chooseImage();
        } else if (id == kRemoveImage) {
            attachment_.reset();
            updateImageRow();
            updatePrimary();
        } else if (id == kRandomPreset) {
            pickRandomPreset();
        } else if (id >= kPresetFirst && id < kPresetFirst + static_cast<int>(presets_.size())) {
            selectPreset(presets_[static_cast<size_t>(id - kPresetFirst)]);
        } else if (id == kCancel) {
            PostMessageW(hwnd_, kCancelMessage, 0, 0);
        } else if (id == kPrimary) {
            PostMessageW(hwnd_, kSubmitMessage, 0, 0);
        }
    }

    void selectStyle(VisitNoteStyle style) {
        selectedStyle_ = style;
        for (int i = 0; i < 3; ++i) invalidate(kStyleFirst + i);
        invalidate(kDescription);
        if (HWND primary = GetDlgItem(hwnd_, kPrimary)) {
            SetWindowTextW(primary, visit_win::widen(primaryTitle()).c_str());
            InvalidateRect(primary, nullptr, FALSE);
        }
    }

    void selectPreset(const std::string& phrase) {
        setEditText(phrase);
        focusText();
    }

    void pickRandomPreset() {
        if (presets_.empty()) return;
        std::vector<std::string> pool;
        if (presets_.size() > 1) {
            for (const std::string& phrase : presets_) {
                if (phrase != text_) pool.push_back(phrase);
            }
        } else {
            pool = presets_;
        }
        if (const std::optional<std::string> picked = randomElement(pool)) {
            setEditText(*picked);
            focusText();
        }
    }

    /// 选一张图让小猫带过去（NSOpenPanel → IFileOpenDialog）
    void chooseImage() {
        if (!visit_win::ensureCom()) return;
        visit_win::ComRef<IFileOpenDialog> dialog;
        if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER, IID_IFileOpenDialog,
                                    reinterpret_cast<void**>(dialog.put())))) {
            return;
        }
        const COMDLG_FILTERSPEC types[] = {
            {L"图片", L"*.png;*.jpg;*.jpeg;*.gif;*.bmp;*.tif;*.tiff;*.heic;*.heif;*.webp;*.jxr;*.ico"}};
        dialog->SetFileTypes(1, types);
        dialog->SetTitle(L"选一张图让小猫带过去");
        FILEOPENDIALOGOPTIONS options = 0;
        dialog->GetOptions(&options);
        dialog->SetOptions(options | FOS_FILEMUSTEXIST | FOS_FORCEFILESYSTEM);
        if (FAILED(dialog->Show(hwnd_))) return;
        visit_win::ComRef<IShellItem> item;
        if (FAILED(dialog->GetResult(item.put()))) return;
        PWSTR path = nullptr;
        if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &path)) || !path) return;
        const std::wstring file = path;
        CoTaskMemFree(path);
        if (auto image = VisitLetterImage::imageFromFile(file)) {
            setAttachment(*image);
            // 选好图之后让输入框重新拿到焦点
            focusText();
        }
    }

    /// VisitComposePasteWatcher：剪贴板里是图、不是字，就附上这张图，不往输入框里粘
    bool tryPasteImage() {
        if (!allowsImage() || !isVisible()) return false;
        std::optional<CanvasImage> image = VisitLetterImage::pastedImage(hwnd_);
        if (!image) return false;
        setAttachment(*image);
        return true;
    }

    void setAttachment(const CanvasImage& image) {
        attachment_ = image;
        updateImageRow();
        updatePrimary();
    }

    void editChanged() {
        if (updatingText_) return;
        HWND edit = GetDlgItem(hwnd_, kEdit);
        // 输入法正在组字：不截、不同步（组完了会再来一次 EN_CHANGE）
        if (HIMC imc = ImmGetContext(edit)) {
            const LONG composing = ImmGetCompositionStringW(imc, GCS_COMPSTR, nullptr, 0);
            ImmReleaseContext(edit, imc);
            if (composing > 0) return;
        }
        std::string text = visit_win::narrow(editText());
        if (utf8Count(text) > static_cast<size_t>(VisitLetter::maxLength)) {
            text = utf8Prefix(text, static_cast<size_t>(VisitLetter::maxLength));
            setEditText(text);
            return;
        }
        text_ = text;
        textDidChange();
    }

    void textDidChange() {
        SetWindowTextW(GetDlgItem(hwnd_, kCounter),
                       visit_win::widen(std::to_string(cleanedCount()) + "/" + std::to_string(VisitLetter::maxLength))
                           .c_str());
        updatePrimary();
        // 常用带话里和输入框一样的那条高亮
        for (size_t i = 0; i < presets_.size(); ++i) invalidate(kPresetFirst + static_cast<int>(i));
    }

    void updatePrimary() {
        if (HWND primary = GetDlgItem(hwnd_, kPrimary)) {
            EnableWindow(primary, primaryDisabled() ? FALSE : TRUE);
            InvalidateRect(primary, nullptr, FALSE);
        }
    }

    // MARK: 键盘

    /// Tab 换焦点、Enter 提交（焦点在按钮上就按那个按钮）、Esc 取消、Ctrl+V 贴图。处理了返回 true
    bool handleKey(HWND from, WPARAM key) {
        const bool ctrl = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
        const bool shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
        const bool alt = (GetKeyState(VK_MENU) & 0x8000) != 0;
        switch (key) {
            case VK_TAB: {
                HWND next = GetNextDlgTabItem(hwnd_, from == hwnd_ ? nullptr : from, shift ? TRUE : FALSE);
                if (next) SetFocus(next);
                return true;
            }
            case VK_RETURN: {
                const int id = from == hwnd_ ? 0 : GetDlgCtrlID(from);
                if (id != 0 && id != kEdit) {
                    SendMessageW(from, BM_CLICK, 0, 0);
                } else {
                    PostMessageW(hwnd_, kSubmitMessage, 0, 0);
                }
                return true;
            }
            case VK_ESCAPE: PostMessageW(hwnd_, kCancelMessage, 0, 0); return true;
            case 'V':
                if (ctrl && !shift && !alt && tryPasteImage()) {
                    swallowPasteChar_ = true;
                    return true;
                }
                return false;
            default: return false;
        }
    }

    /// 子控件的子类过程（输入框和所有按钮）
    static LRESULT CALLBACK childProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
        const auto original = reinterpret_cast<WNDPROC>(GetPropW(hwnd, kOriginalProc));
        auto* self = reinterpret_cast<VisitComposeController*>(GetWindowLongPtrW(GetParent(hwnd), GWLP_USERDATA));
        if (msg == WM_NCDESTROY) {
            RemovePropW(hwnd, kOriginalProc);
            if (original) SetWindowLongPtrW(hwnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(original));
            return original ? CallWindowProcW(original, hwnd, msg, wp, lp) : DefWindowProcW(hwnd, msg, wp, lp);
        }
        if (!original) return DefWindowProcW(hwnd, msg, wp, lp);
        if (self) {
            switch (msg) {
                case WM_KEYDOWN:
                    if (self->handleKey(hwnd, wp)) return 0;
                    break;
                case WM_CHAR:
                    // 回车、Tab、Esc 已经在 WM_KEYDOWN 处理了：别让输入框「叮」一声
                    if (wp == '\r' || wp == '\t' || wp == 27) return 0;
                    if (wp == 0x16 && self->swallowPasteChar_) {
                        self->swallowPasteChar_ = false;
                        return 0;
                    }
                    break;
                case WM_PASTE:
                    // 右键菜单「粘贴」、Shift+Insert 也走这里
                    if (GetDlgCtrlID(hwnd) == kEdit && self->tryPasteImage()) return 0;
                    break;
                case WM_PAINT:
                    if (GetDlgCtrlID(hwnd) == kEdit) {
                        const LRESULT result = CallWindowProcW(original, hwnd, msg, wp, lp);
                        self->drawPlaceholder(hwnd);
                        return result;
                    }
                    break;
                default: break;
            }
        }
        return CallWindowProcW(original, hwnd, msg, wp, lp);
    }

    void subclass(HWND control) {
        if (!control) return;
        const LONG_PTR original = GetWindowLongPtrW(control, GWLP_WNDPROC);
        SetPropW(control, kOriginalProc, reinterpret_cast<HANDLE>(original));
        SetWindowLongPtrW(control, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&VisitComposeController::childProc));
    }

    // MARK: 窗口和控件

    bool ensureWindow() {
        if (hwnd_) return true;
        visit_win::registerWindowClass(kClass, &visit_win::windowProcThunk<VisitComposeController>, nullptr,
                                       reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1));
        // 有标题栏和 ×（.titled + .closable）、置顶（.floating）、不进任务栏的小面板
        hwnd_ = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_CONTROLPARENT, kClass, L"CoolCat",
                                WS_POPUP | WS_CAPTION | WS_SYSMENU | WS_CLIPCHILDREN, 0, 0, 100, 100, nullptr, nullptr,
                                GetModuleHandleW(nullptr), this);
        if (!hwnd_) return false;
        // 以管理员身份运行时，资源管理器（普通权限）拖进来的文件也要收得到
        ChangeWindowMessageFilterEx(hwnd_, WM_DROPFILES, MSGFLT_ALLOW, nullptr);
        ChangeWindowMessageFilterEx(hwnd_, WM_COPYDATA, MSGFLT_ALLOW, nullptr);
        ChangeWindowMessageFilterEx(hwnd_, 0x0049 /* WM_COPYGLOBALDATA */, MSGFLT_ALLOW, nullptr);
        return true;
    }

    SIZE outerSize() const {
        RECT rect = {0, 0, clientSize_.cx, clientSize_.cy};
        AdjustWindowRectExForDpi(&rect, static_cast<DWORD>(GetWindowLongPtrW(hwnd_, GWL_STYLE)), FALSE,
                                 static_cast<DWORD>(GetWindowLongPtrW(hwnd_, GWL_EXSTYLE)),
                                 static_cast<UINT>(std::lround(scale_ * 96)));
        return {rect.right - rect.left, rect.bottom - rect.top};
    }

    int px(float points) const { return static_cast<int>(std::lround(points * scale_)); }

    void setScale(float scale) {
        if (std::fabs(scale - scale_) > 0.001f) clearFonts();
        scale_ = scale > 0 ? scale : 1;
    }

    HFONT font(float points, int weight = FW_NORMAL) {
        const int key = static_cast<int>(std::lround(points * 10)) * 1000 + weight;
        auto it = fonts_.find(key);
        if (it != fonts_.end()) return it->second;
        HFONT created = CreateFontW(-px(points), 0, 0, 0, weight, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                                    OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH,
                                    L"Microsoft YaHei UI");
        fonts_[key] = created;
        return created;
    }

    void clearFonts() {
        for (auto& entry : fonts_) DeleteObject(entry.second);
        fonts_.clear();
    }

    /// 一段字在 width 宽里折行后的大小（wrap = false：单行）
    SIZE measure(const std::string& utf8, HFONT f, int width, bool wrap) const {
        const std::wstring text = visit_win::widen(utf8);
        HDC dc = CreateCompatibleDC(nullptr);
        HGDIOBJ old = SelectObject(dc, f);
        RECT rect = {0, 0, std::max(1, width), 0};
        DrawTextW(dc, text.empty() ? L" " : text.c_str(), -1, &rect,
                  DT_CALCRECT | DT_NOPREFIX | (wrap ? DT_WORDBREAK : DT_SINGLELINE));
        SelectObject(dc, old);
        DeleteDC(dc);
        return {rect.right - rect.left, rect.bottom - rect.top};
    }

    int lineHeight(HFONT f) const { return measure("Ag汉", f, 10000, false).cy; }

    HWND addControl(const wchar_t* cls, const std::string& text, DWORD style, int id, int x, int y, int w, int h,
                    HFONT f, DWORD exStyle = 0) {
        HWND control = CreateWindowExW(exStyle, cls, visit_win::widen(text).c_str(), WS_CHILD | WS_VISIBLE | style, x,
                                       y, w, h, hwnd_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),
                                       GetModuleHandleW(nullptr), nullptr);
        if (control) {
            SendMessageW(control, WM_SETFONT, reinterpret_cast<WPARAM>(f), FALSE);
            fontOf_[id] = f;
        }
        return control;
    }

    HWND addLabel(const std::string& text, int id, int x, int y, int w, int h, HFONT f, DWORD align = SS_LEFT) {
        return addControl(L"STATIC", text, align | SS_NOPREFIX, id, x, y, w, h, f);
    }

    HWND addButton(const std::string& text, int id, int x, int y, int w, int h, HFONT f) {
        HWND button = addControl(L"BUTTON", text, BS_OWNERDRAW | WS_TABSTOP, id, x, y, w, h, f);
        subclass(button);
        return button;
    }

    /// 按 mode_ / scale_ 重建所有控件、算出客户区大小（Swift 的 VisitComposeView.body）
    void build() {
        // 清掉上一次的控件
        while (HWND child = GetWindow(hwnd_, GW_CHILD)) DestroyWindow(child);
        fontOf_.clear();
        lastFocus_ = nullptr;
        presets_ = CatSettings::shared().visitNotes;
        const int x0 = px(18);
        const int width = px(panelWidth - 36);
        int y = px(16);
        const HFONT body = font(11.5f);

        // 标题
        const HFONT titleFont = font(13.5f, FW_SEMIBOLD);
        const std::string title = isReplyMode()
                                      ? "给来串门的「" + mode_.guestName + "」回话"
                                      : "让「" + CatProfileMine().displayName() + "」给「" + mode_.peerName + "」带话";
        const int titleH = measure(title, titleFont, width, true).cy;
        addLabel(title, kTitle, x0, y, width, titleH, titleFont);
        y += titleH;
        hasIncoming_ = false;
        if (!isReplyMode()) {
            // 说明随样式变：按三种里最高的留位置，切样式时面板不变高
            y += px(3);
            int descH = 0;
            for (VisitNoteStyle style : VisitNoteStyleAllCases()) {
                descH = std::max(descH, static_cast<int>(measure(styleDescription(style), body, width, true).cy));
            }
            addLabel(styleDescription(selectedStyle_), kDescription, x0, y, width, descH, body);
            y += descH;
        } else if (mode_.incomingNote && !mode_.incomingNote->empty()) {
            y += px(6);
            const std::string line = "它带话说：「" + *mode_.incomingNote + "」";
            const int innerH = measure(line, body, width - px(18), true).cy;
            incomingBox_ = RECT{x0, y, x0 + width, y + innerH + px(12)};
            addLabel(line, kIncoming, x0 + px(9), y + px(6), width - px(18), innerH, body);
            hasIncoming_ = true;
            y = incomingBox_.bottom;
        }
        y += px(14);

        // 带话样式
        if (!isReplyMode()) {
            const HFONT labelFont = font(11.5f, FW_MEDIUM);
            const int labelH = lineHeight(labelFont);
            addLabel("带话样式", kStyleLabel, x0, y, width, labelH, labelFont);
            y += labelH + px(6);
            const int pillH = lineHeight(font(11.5f, FW_SEMIBOLD)) + px(10);
            const int gap = px(6);
            const int pillW = (width - gap * 2) / 3;
            const auto& styles = VisitNoteStyleAllCases();
            for (int i = 0; i < 3; ++i) {
                addButton(title_(styles[static_cast<size_t>(i)]), kStyleFirst + i, x0 + i * (pillW + gap), y, pillW,
                          pillH, body);
            }
            y += pillH + px(14);
        }

        // 输入框（圆角框由父窗口画，输入框本身没边框、竖直居中）
        const HFONT editFont = font(12.5f);
        const int boxH = px(24);
        editBox_ = RECT{x0, y, x0 + width, y + boxH};
        const int editH = lineHeight(editFont);
        HWND edit = addControl(L"EDIT", "", ES_AUTOHSCROLL | WS_TABSTOP, kEdit, x0 + px(7), y + (boxH - editH) / 2,
                               width - px(14), editH, editFont);
        subclass(edit);
        y += boxH + px(4);
        const HFONT smallFont = font(10.5f);
        const int counterH = lineHeight(smallFont);
        addLabel("0/" + std::to_string(VisitLetter::maxLength), kCounter, x0, y, width, counterH, smallFont, SS_RIGHT);
        y += counterH + px(14);

        // 附图一行（回话不附图）
        if (!isReplyMode()) {
            if (!allowsImage()) {
                const HFONT noteFont = font(11);
                const int h = measure("🖼 对方的 CoolCat 版本较旧，带话附不了图", noteFont, width, true).cy;
                addLabel("🖼 对方的 CoolCat 版本较旧，带话附不了图", kImageOldPeer, x0, y, width, h, noteFont);
                imageRow_ = RECT{x0, y, x0 + width, y + h};
                y += h;
            } else {
                // 高度固定：附图前后面板不变高（面板大小只在弹出时按内容算一次）
                imageRow_ = RECT{x0, y, x0 + width, y + px(imageRowHeight)};
                const std::string add = "🖼 添加图片…";
                const SIZE addSize = measure(add, body, 10000, false);
                const int addW = addSize.cx + px(20);
                const int addH = addSize.cy + px(10);
                addButton(add, kAddImage, x0, y + (px(imageRowHeight) - addH) / 2, addW, addH, body);
                const std::string hint = "也可以直接 Ctrl+V 粘贴截图，或把图拖进来";
                const int hintX = x0 + addW + px(8);
                const int hintW = std::max(1, x0 + width - hintX);
                const int hintH = measure(hint, smallFont, hintW, true).cy;
                addLabel(hint, kAddImageHint, hintX, y + (px(imageRowHeight) - hintH) / 2, hintW, hintH, smallFont);
                // 附了图之后的那几样先建好藏着，位置在 updateImageRow 里按缩略图宽度摆
                addControl(L"STATIC", "附了一张图，会压缩后发过去", SS_LEFT | SS_NOPREFIX, kImageLabel, 0, 0, 1, 1,
                           font(11));
                addButton("换一张…", kReplaceImage, 0, 0, 1, 1, body);
                addButton("移除", kRemoveImage, 0, 0, 1, 1, body);
                y += px(imageRowHeight);
                updateImageRow();
            }
            y += px(14);
        }

        // 常用带话
        const HFONT headFont = font(11.5f, FW_MEDIUM);
        const int headH = std::max(lineHeight(headFont), lineHeight(body));
        addLabel("常用带话", kPresetLabel, x0, y, width / 2, headH, headFont);
        if (!presets_.empty()) {
            const std::string dice = "🎲 随机一句";
            const int diceW = measure(dice, body, 10000, false).cx + px(4);
            addButton(dice, kRandomPreset, x0 + width - diceW, y, diceW, headH, body);
        }
        y += headH + px(7);
        if (presets_.empty()) {
            const HFONT hintFont = font(11);
            const std::string hint = "可在「设置 → 互动 → 串门」里添加常用带话";
            const int h = measure(hint, hintFont, width, true).cy;
            addLabel(hint, kPresetEmpty, x0, y, width, h, hintFont);
            y += h;
        } else {
            // LazyVGrid(.adaptive(minimum: 130), spacing: 6)
            const int gap = px(6);
            const int columns = std::max(1, static_cast<int>((panelWidth - 36 + 6) / (130 + 6)));
            const int columnW = (width - gap * (columns - 1)) / columns;
            const int rowH = lineHeight(body) + px(8);
            for (size_t i = 0; i < presets_.size(); ++i) {
                const int row = static_cast<int>(i) / columns;
                const int column = static_cast<int>(i) % columns;
                addButton(presets_[i], kPresetFirst + static_cast<int>(i), x0 + column * (columnW + gap),
                          y + row * (rowH + gap), columnW, rowH, body);
            }
            const int rows = (static_cast<int>(presets_.size()) + columns - 1) / columns;
            y += rows * rowH + (rows - 1) * gap;
        }
        y += px(14);

        // 取消 / 出发（右对齐；带话按三种样式里最宽的标题定宽，切样式时按钮不跳）
        const HFONT buttonFont = font(13);
        const int buttonH = px(28);
        int primaryW = 0;
        if (isReplyMode()) {
            primaryW = measure(primaryTitle(), buttonFont, 10000, false).cx;
        } else {
            for (VisitNoteStyle style : VisitNoteStyleAllCases()) {
                primaryW = std::max(primaryW, static_cast<int>(measure(primaryTitle(style), buttonFont, 10000, false).cx));
            }
        }
        primaryW = std::max(px(80), primaryW + px(28));
        const int cancelW = std::max(px(72), static_cast<int>(measure("取消", buttonFont, 10000, false).cx) + px(28));
        addButton("取消", kCancel, x0 + width - primaryW - px(8) - cancelW, y, cancelW, buttonH, buttonFont);
        addButton(primaryTitle(), kPrimary, x0 + width - primaryW, y, primaryW, buttonH, buttonFont);
        y += buttonH + px(16);

        clientSize_ = SIZE{px(panelWidth), std::max(y, px(200))};
        setEditText("");
        InvalidateRect(hwnd_, nullptr, TRUE);
    }

    static std::string title_(VisitNoteStyle style) { return title(style); }

    /// 附图一行：没图时「添加图片…」+ 说明；有图时缩略图 + 「附了一张图…」+「换一张… / 移除」
    void updateImageRow() {
        if (!allowsImage() || !hwnd_) return;
        const bool has = attachment_.has_value();
        const int ids[] = {kAddImage, kAddImageHint};
        for (int id : ids) ShowWindow(GetDlgItem(hwnd_, id), has ? SW_HIDE : SW_SHOW);
        const int imageIds[] = {kImageLabel, kReplaceImage, kRemoveImage};
        for (int id : imageIds) ShowWindow(GetDlgItem(hwnd_, id), has ? SW_SHOW : SW_HIDE);
        if (has) {
            // .frame(maxWidth: 120, maxHeight: 72)，竖直居中
            const Size fitted = VisitLetterImage::fittedSize(
                Size{static_cast<float>(attachment_->width), static_cast<float>(attachment_->height)},
                Size{120, imageRowHeight});
            const int thumbW = px(fitted.width);
            const int thumbH = px(fitted.height);
            thumb_ = RECT{imageRow_.left, imageRow_.top + (px(imageRowHeight) - thumbH) / 2, imageRow_.left + thumbW,
                          imageRow_.top + (px(imageRowHeight) - thumbH) / 2 + thumbH};
            const int textX = thumb_.right + px(10);
            const int textW = std::max(1, static_cast<int>(imageRow_.right) - textX);
            const HFONT labelFont = font(11);
            const HFONT linkFont = font(11.5f);
            const int labelH = lineHeight(labelFont);
            const int linkH = lineHeight(linkFont);
            const int blockH = labelH + px(4) + linkH;
            const int top = imageRow_.top + (px(imageRowHeight) - blockH) / 2;
            SetWindowPos(GetDlgItem(hwnd_, kImageLabel), nullptr, textX, top, textW, labelH, SWP_NOZORDER);
            const int replaceW = measure("换一张…", linkFont, 10000, false).cx + px(4);
            const int removeW = measure("移除", linkFont, 10000, false).cx + px(4);
            SetWindowPos(GetDlgItem(hwnd_, kReplaceImage), nullptr, textX, top + labelH + px(4), replaceW, linkH,
                         SWP_NOZORDER);
            SetWindowPos(GetDlgItem(hwnd_, kRemoveImage), nullptr, textX + replaceW + px(10), top + labelH + px(4),
                         removeW, linkH, SWP_NOZORDER);
        }
        InvalidateRect(hwnd_, &imageRow_, TRUE);
    }

    void invalidate(int id) {
        if (HWND control = GetDlgItem(hwnd_, id)) InvalidateRect(control, nullptr, TRUE);
    }

    std::wstring editText() const {
        HWND edit = GetDlgItem(hwnd_, kEdit);
        if (!edit) return {};
        const int length = GetWindowTextLengthW(edit);
        std::wstring text(static_cast<size_t>(length) + 1, L'\0');
        GetWindowTextW(edit, &text[0], length + 1);
        text.resize(static_cast<size_t>(length));
        return text;
    }

    void setEditText(const std::string& utf8) {
        HWND edit = GetDlgItem(hwnd_, kEdit);
        if (!edit) return;
        updatingText_ = true;
        SetWindowTextW(edit, visit_win::widen(utf8).c_str());
        const int length = GetWindowTextLengthW(edit);
        SendMessageW(edit, EM_SETSEL, static_cast<WPARAM>(length), static_cast<LPARAM>(length));
        updatingText_ = false;
        text_ = utf8;
        textDidChange();
    }

    /// focusTrigger：输入框拿焦点、光标放到最后
    void focusText() {
        HWND edit = GetDlgItem(hwnd_, kEdit);
        if (!edit) return;
        SetFocus(edit);
        const int length = GetWindowTextLengthW(edit);
        SendMessageW(edit, EM_SETSEL, static_cast<WPARAM>(length), static_cast<LPARAM>(length));
    }

    // MARK: 画

    static COLORREF secondaryColor() { return RGB(102, 102, 102); }
    static COLORREF accentColor() { return GetSysColor(COLOR_HOTLIGHT); }
    static COLORREF urgentColor() { return RGB(217, 56, 48); }
    /// Color.primary.opacity(0.06) 叠在白底上
    static COLORREF quietFill() { return RGB(240, 240, 240); }

    static COLORREF mix(COLORREF a, COLORREF b, float t) {
        const auto channel = [t](int x, int y) { return static_cast<BYTE>(std::lround(x + (y - x) * t)); };
        return RGB(channel(GetRValue(a), GetRValue(b)), channel(GetGValue(a), GetGValue(b)),
                   channel(GetBValue(a), GetBValue(b)));
    }

    static Gdiplus::Color gdi(COLORREF c, BYTE alpha = 255) {
        return Gdiplus::Color(alpha, GetRValue(c), GetGValue(c), GetBValue(c));
    }

    static void roundedPath(Gdiplus::GraphicsPath& path, const RECT& r, float radius) {
        const float x = static_cast<float>(r.left) + 0.5f;
        const float y = static_cast<float>(r.top) + 0.5f;
        const float w = static_cast<float>(r.right - r.left) - 1;
        const float h = static_cast<float>(r.bottom - r.top) - 1;
        const float d = std::min({radius * 2, w, h});
        if (d <= 0) {
            path.AddRectangle(Gdiplus::RectF(x, y, w, h));
            return;
        }
        path.AddArc(x, y, d, d, 180, 90);
        path.AddArc(x + w - d, y, d, d, 270, 90);
        path.AddArc(x + w - d, y + h - d, d, d, 0, 90);
        path.AddArc(x, y + h - d, d, d, 90, 90);
        path.CloseFigure();
    }

    static void fillRounded(HDC dc, const RECT& r, float radius, COLORREF fill, std::optional<COLORREF> stroke,
                            float strokeWidth = 1) {
        Gdiplus::Graphics g(dc);
        g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        Gdiplus::GraphicsPath path;
        roundedPath(path, r, radius);
        Gdiplus::SolidBrush brush(gdi(fill));
        g.FillPath(&brush, &path);
        if (stroke) {
            Gdiplus::Pen pen(gdi(*stroke), strokeWidth);
            g.DrawPath(&pen, &path);
        }
    }

    void paint(HDC dc, const RECT& dirty) {
        FillRect(dc, &dirty, GetSysColorBrush(COLOR_WINDOW));
        // 输入框的圆角边（.roundedBezel）：拿焦点时描成强调色
        const bool focused = GetFocus() == GetDlgItem(hwnd_, kEdit);
        fillRounded(dc, editBox_, static_cast<float>(px(6)), GetSysColor(COLOR_WINDOW),
                    focused ? accentColor() : RGB(190, 190, 190), focused ? 1.5f * scale_ : 1.0f * scale_);
        if (hasIncoming_) fillRounded(dc, incomingBox_, static_cast<float>(px(7)), quietFill(), std::nullopt);
        if (allowsImage() && attachment_) {
            if (Gdiplus::Bitmap* bitmap = VisitLetterImage::bitmap(*attachment_)) {
                Gdiplus::Graphics g(dc);
                g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
                g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
                g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
                Gdiplus::GraphicsPath clip;
                roundedPath(clip, thumb_, static_cast<float>(px(6)));
                g.SetClip(&clip);
                Gdiplus::ImageAttributes attributes;
                attributes.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
                g.DrawImage(bitmap,
                            Gdiplus::RectF(static_cast<float>(thumb_.left), static_cast<float>(thumb_.top),
                                           static_cast<float>(thumb_.right - thumb_.left),
                                           static_cast<float>(thumb_.bottom - thumb_.top)),
                            0, 0, static_cast<Gdiplus::REAL>(bitmap->GetWidth()),
                            static_cast<Gdiplus::REAL>(bitmap->GetHeight()), Gdiplus::UnitPixel, &attributes);
                g.ResetClip();
                Gdiplus::Pen pen(Gdiplus::Color(38, 0, 0, 0), 1.0f * scale_);
                g.DrawPath(&pen, &clip);
            }
        }
    }

    /// 输入框没字时的灰色提示（placeholderString；app.manifest 没有 Common Controls 6，EM_SETCUEBANNER 用不了）
    void drawPlaceholder(HWND edit) {
        if (GetWindowTextLengthW(edit) > 0) return;
        HDC dc = GetDC(edit);
        if (!dc) return;
        RECT rect = {};
        GetClientRect(edit, &rect);
        const DWORD margins = static_cast<DWORD>(SendMessageW(edit, EM_GETMARGINS, 0, 0));
        rect.left += LOWORD(margins) + 1;
        HGDIOBJ old = SelectObject(dc, font(12.5f));
        SetBkMode(dc, TRANSPARENT);
        SetTextColor(dc, RGB(150, 150, 150));
        const std::wstring text = visit_win::widen(placeholder());
        DrawTextW(dc, text.c_str(), -1, &rect, DT_SINGLELINE | DT_NOPREFIX | DT_END_ELLIPSIS);
        SelectObject(dc, old);
        ReleaseDC(edit, dc);
    }

    LRESULT colorStatic(HDC dc, HWND control) {
        const int id = GetDlgCtrlID(control);
        SetBkMode(dc, TRANSPARENT);
        if (id == kTitle) {
            SetTextColor(dc, GetSysColor(COLOR_WINDOWTEXT));
        } else if (id == kDescription) {
            SetTextColor(dc, selectedStyle_ == VisitNoteStyle::urgent ? urgentColor() : secondaryColor());
        } else if (id == kIncoming) {
            SetTextColor(dc, secondaryColor());
            if (!incomingBrush_) incomingBrush_ = CreateSolidBrush(quietFill());
            SetBkColor(dc, quietFill());
            return reinterpret_cast<LRESULT>(incomingBrush_);
        } else {
            SetTextColor(dc, secondaryColor());
        }
        SetBkColor(dc, GetSysColor(COLOR_WINDOW));
        return reinterpret_cast<LRESULT>(GetSysColorBrush(COLOR_WINDOW));
    }

    /// 自绘按钮：样式药丸、常用带话、文字链接、取消 / 出发
    void drawItem(const DRAWITEMSTRUCT& item) {
        HDC dc = item.hDC;
        RECT rect = item.rcItem;
        const int id = static_cast<int>(item.CtlID);
        const bool disabled = (item.itemState & ODS_DISABLED) != 0;
        const bool pressed = (item.itemState & ODS_SELECTED) != 0;
        const bool focused = (item.itemState & ODS_FOCUS) != 0 && (item.itemState & ODS_NOFOCUSRECT) == 0;
        FillRect(dc, &rect, GetSysColorBrush(COLOR_WINDOW));
        wchar_t buffer[512] = {};
        GetWindowTextW(item.hwndItem, buffer, 512);
        const COLORREF text = GetSysColor(COLOR_WINDOWTEXT);
        const COLORREF accent = accentColor();
        HFONT f = fontOf_.count(id) ? fontOf_[id] : font(11.5f);
        UINT format = DT_SINGLELINE | DT_VCENTER | DT_NOPREFIX | DT_END_ELLIPSIS;
        COLORREF textColor = text;
        RECT textRect = rect;

        if (id >= kStyleFirst && id < kStyleFirst + 3) {
            const VisitNoteStyle style = VisitNoteStyleAllCases()[static_cast<size_t>(id - kStyleFirst)];
            const bool active = selectedStyle_ == style;
            const COLORREF tint = style == VisitNoteStyle::urgent ? urgentColor() : accent;
            const COLORREF fill = active ? mix(GetSysColor(COLOR_WINDOW), tint, 0.18f) : quietFill();
            fillRounded(dc, rect, static_cast<float>(px(7)), pressed ? mix(fill, text, 0.08f) : fill,
                        active ? std::optional<COLORREF>(mix(GetSysColor(COLOR_WINDOW), tint, 0.75f)) : std::nullopt);
            f = font(11.5f, active ? FW_SEMIBOLD : FW_NORMAL);
            textColor = active ? tint : text;
            format |= DT_CENTER;
            InflateRect(&textRect, -px(4), 0);
        } else if (id >= kPresetFirst) {
            const size_t index = static_cast<size_t>(id - kPresetFirst);
            const bool selected = index < presets_.size() && presets_[index] == text_;
            const COLORREF fill = selected ? mix(GetSysColor(COLOR_WINDOW), accent, 0.18f) : quietFill();
            fillRounded(dc, rect, static_cast<float>(px(6)), pressed ? mix(fill, text, 0.08f) : fill,
                        selected ? std::optional<COLORREF>(mix(GetSysColor(COLOR_WINDOW), accent, 0.55f))
                                 : std::nullopt);
            textRect.left += px(9);
            textRect.right -= px(9);
        } else if (id == kRandomPreset || id == kReplaceImage || id == kRemoveImage) {
            // PlainButtonStyle + .foregroundColor(.accentColor)：只有字
            textColor = pressed ? mix(accent, text, 0.35f) : accent;
            format |= id == kRandomPreset ? DT_RIGHT : DT_LEFT;
        } else if (id == kPrimary) {
            // 默认按钮：强调色底、白字；不能按时灰掉
            const COLORREF fill = disabled ? quietFill() : (pressed ? mix(accent, text, 0.2f) : accent);
            fillRounded(dc, rect, static_cast<float>(px(6)), fill, std::nullopt);
            textColor = disabled ? RGB(160, 160, 160) : RGB(255, 255, 255);
            format |= DT_CENTER;
        } else {
            // 普通按钮（取消、添加图片…）
            const COLORREF fill = pressed ? RGB(225, 225, 225) : RGB(250, 250, 250);
            fillRounded(dc, rect, static_cast<float>(px(6)), fill, RGB(200, 200, 200));
            format |= DT_CENTER;
            textColor = disabled ? RGB(160, 160, 160) : text;
        }

        HGDIOBJ old = SelectObject(dc, f);
        SetBkMode(dc, TRANSPARENT);
        SetTextColor(dc, textColor);
        paper::drawLabel(dc, buffer, textRect, format);
        SelectObject(dc, old);
        if (focused) {
            RECT focus = rect;
            InflateRect(&focus, -px(2), -px(2));
            DrawFocusRect(dc, &focus);
        }
    }

    // MARK: 成员

    HWND hwnd_ = nullptr;
    float scale_ = 1;
    SIZE clientSize_ = {396, 260};
    std::unordered_map<int, HFONT> fonts_;
    std::unordered_map<int, HFONT> fontOf_;
    HBRUSH incomingBrush_ = nullptr;
    RECT editBox_ = {};
    RECT incomingBox_ = {};
    RECT imageRow_ = {};
    RECT thumb_ = {};
    HWND lastFocus_ = nullptr;
    bool hasIncoming_ = false;
    bool updatingText_ = false;
    bool swallowPasteChar_ = false;

    VisitComposeMode mode_;
    SubmitHandler onSubmit_;
    std::function<void()> onCloseCallback_;
    /// VisitComposeAttachment.image
    std::optional<CanvasImage> attachment_;
    VisitNoteStyle selectedStyle_ = VisitNoteStyle::envelope;
    /// 输入框里的字（UTF-8，没清理过）
    std::string text_;
    std::vector<std::string> presets_;
};

}  // namespace coolcat
