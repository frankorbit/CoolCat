#pragma once
// Windows 的键盘鼠标引擎：Raw Input（RIDEV_INPUTSINK，后台也收得到，输入法和游戏里都是扫描码）+ GetAsyncKeyState 兜底
// （管理员权限的游戏会挡住 Raw Input）。逻辑沿用旧版 Windows 引擎，接口换成公共层的 InputEngine，
// 键位换成公共层的 PhysicalKey。鼠标坐标和速度翻成 macOS 的约定（主屏左下角为原点、y 轴朝上），物理那边照 Swift 算。
#include <windows.h>
#include <algorithm>
#include <cmath>
#include <deque>
#include <functional>
#include <optional>
#include <unordered_set>
#include <vector>
#include "../core/CatPhysics.hpp"
#include "../core/DesktopState.hpp"

namespace coolcat {

/// Windows 屏幕坐标（主屏左上角为原点、y 向下）→ macOS 屏幕坐标（主屏左下角为原点、y 向上）
inline Pt toMacScreen(POINT p) {
    const float primaryHeight = static_cast<float>(GetSystemMetrics(SM_CYSCREEN));
    return {static_cast<float>(p.x), primaryHeight - static_cast<float>(p.y)};
}

inline Rect toMacScreen(const RECT& r) {
    const float primaryHeight = static_cast<float>(GetSystemMetrics(SM_CYSCREEN));
    return {static_cast<float>(r.left), primaryHeight - static_cast<float>(r.bottom),
            static_cast<float>(r.right - r.left), static_cast<float>(r.bottom - r.top)};
}

/// Map Windows Raw Input hardware scancode + E0 flag (+ VKey fallback) -> PhysicalKey.
/// Scancodes are completely independent of IME state and work inside DirectX/Vulkan games!
inline std::optional<PhysicalKey> mapRawInputKey(USHORT makeCode, USHORT flags, USHORT vkey) {
    bool isE0 = (flags & RI_KEY_E0) != 0;

    if (isE0) {
        switch (makeCode) {
            case 0x1C: return PhysicalKey::enter;        // Numpad Enter
            case 0x1D: return PhysicalKey::rightControl;
            case 0x35: return PhysicalKey::slash;
            case 0x38: return PhysicalKey::rightOption;  // Right Alt
            case 0x48: return PhysicalKey::arrowUp;
            case 0x4B: return PhysicalKey::arrowLeft;
            case 0x4D: return PhysicalKey::arrowRight;
            case 0x50: return PhysicalKey::arrowDown;
            case 0x53: return PhysicalKey::forwardDelete;
            case 0x5B: return PhysicalKey::leftCommand;  // Left Win
            case 0x5C: return PhysicalKey::rightCommand; // Right Win
            default: break;
        }
    } else {
        switch (makeCode) {
            case 0x01: return PhysicalKey::escape;
            case 0x02: return PhysicalKey::k1;
            case 0x03: return PhysicalKey::k2;
            case 0x04: return PhysicalKey::k3;
            case 0x05: return PhysicalKey::k4;
            case 0x06: return PhysicalKey::k5;
            case 0x07: return PhysicalKey::k6;
            case 0x08: return PhysicalKey::k7;
            case 0x09: return PhysicalKey::k8;
            case 0x0A: return PhysicalKey::k9;
            case 0x0B: return PhysicalKey::k0;
            case 0x0C: return PhysicalKey::minus;
            case 0x0D: return PhysicalKey::equal;
            case 0x0E: return PhysicalKey::backspace;
            case 0x0F: return PhysicalKey::tab;
            case 0x10: return PhysicalKey::q;
            case 0x11: return PhysicalKey::w;
            case 0x12: return PhysicalKey::e;
            case 0x13: return PhysicalKey::r;
            case 0x14: return PhysicalKey::t;
            case 0x15: return PhysicalKey::y;
            case 0x16: return PhysicalKey::u;
            case 0x17: return PhysicalKey::i;
            case 0x18: return PhysicalKey::o;
            case 0x19: return PhysicalKey::p;
            case 0x1A: return PhysicalKey::leftBracket;
            case 0x1B: return PhysicalKey::rightBracket;
            case 0x1C: return PhysicalKey::enter;
            case 0x1D: return PhysicalKey::leftControl;
            case 0x1E: return PhysicalKey::a;
            case 0x1F: return PhysicalKey::s;
            case 0x20: return PhysicalKey::d;
            case 0x21: return PhysicalKey::f;
            case 0x22: return PhysicalKey::g;
            case 0x23: return PhysicalKey::h;
            case 0x24: return PhysicalKey::j;
            case 0x25: return PhysicalKey::k;
            case 0x26: return PhysicalKey::l;
            case 0x27: return PhysicalKey::semicolon;
            case 0x28: return PhysicalKey::quote;
            case 0x29: return PhysicalKey::grave;
            case 0x2A: return PhysicalKey::leftShift;
            case 0x2B: return PhysicalKey::backslash;
            case 0x2C: return PhysicalKey::z;
            case 0x2D: return PhysicalKey::x;
            case 0x2E: return PhysicalKey::c;
            case 0x2F: return PhysicalKey::v;
            case 0x30: return PhysicalKey::b;
            case 0x31: return PhysicalKey::n;
            case 0x32: return PhysicalKey::m;
            case 0x33: return PhysicalKey::comma;
            case 0x34: return PhysicalKey::period;
            case 0x35: return PhysicalKey::slash;
            case 0x36: return PhysicalKey::rightShift;
            case 0x38: return PhysicalKey::leftOption;   // Left Alt
            case 0x39: return PhysicalKey::space;
            case 0x3A: return PhysicalKey::capsLock;
            case 0x3B: return PhysicalKey::f1;
            case 0x3C: return PhysicalKey::f2;
            case 0x3D: return PhysicalKey::f3;
            case 0x3E: return PhysicalKey::f4;
            case 0x3F: return PhysicalKey::f5;
            case 0x40: return PhysicalKey::f6;
            case 0x41: return PhysicalKey::f7;
            case 0x42: return PhysicalKey::f8;
            case 0x43: return PhysicalKey::f9;
            case 0x44: return PhysicalKey::f10;
            case 0x57: return PhysicalKey::f11;
            case 0x58: return PhysicalKey::f12;
            // Numpad digits
            case 0x47: return PhysicalKey::k7;
            case 0x48: return PhysicalKey::k8;
            case 0x49: return PhysicalKey::k9;
            case 0x4B: return PhysicalKey::k4;
            case 0x4C: return PhysicalKey::k5;
            case 0x4D: return PhysicalKey::k6;
            case 0x4F: return PhysicalKey::k1;
            case 0x50: return PhysicalKey::k2;
            case 0x51: return PhysicalKey::k3;
            case 0x52: return PhysicalKey::k0;
            case 0x53: return PhysicalKey::period;
            default: break;
        }
    }

    // Virtual key fallback
    if (vkey >= 'A' && vkey <= 'Z') {
        static const PhysicalKey letters[26] = {
            PhysicalKey::a, PhysicalKey::b, PhysicalKey::c, PhysicalKey::d, PhysicalKey::e,
            PhysicalKey::f, PhysicalKey::g, PhysicalKey::h, PhysicalKey::i, PhysicalKey::j,
            PhysicalKey::k, PhysicalKey::l, PhysicalKey::m, PhysicalKey::n, PhysicalKey::o,
            PhysicalKey::p, PhysicalKey::q, PhysicalKey::r, PhysicalKey::s, PhysicalKey::t,
            PhysicalKey::u, PhysicalKey::v, PhysicalKey::w, PhysicalKey::x, PhysicalKey::y, PhysicalKey::z
        };
        return letters[vkey - 'A'];
    }
    if (vkey == VK_SPACE) return PhysicalKey::space;
    if (vkey == VK_RETURN) return PhysicalKey::enter;
    if (vkey == VK_BACK) return PhysicalKey::backspace;
    if (vkey == VK_ESCAPE) return PhysicalKey::escape;
    return std::nullopt;
}

/// Hardware-level full-state keyboard & mouse engine via Windows Raw Input API (RIDEV_INPUTSINK).
/// Captures true N-key rollover make/break scancodes across typing (any IME) and games!
class WinInputEngine final : public InputEngine {
public:
    DailyKeys keysToday{Defaults::standard(), LifeCompanion::dayKey(now())};
    int totalKeystrokesToday() { return keysToday.total(LifeCompanion::dayKey(now())); }
    ~WinInputEngine() { keysToday.save(); }
    bool isRawInputRegistered = false;

    std::function<void(PhysicalKey)> onKeyDown;
    std::function<void(PhysicalKey)> onKeyUp;
    std::function<void(int, bool)> onMouseClick;

    // MARK: 公共层要的接口（坐标翻成 macOS 那样 y 轴朝上）

    const std::unordered_set<PhysicalKey>& activeKeys() const override { return activeKeys_; }
    const std::vector<PhysicalKey>& pressedOrder() const override { return pressedOrder_; }
    bool leftMouseDown() const override { return leftMouseDown_; }
    bool rightMouseDown() const override { return rightMouseDown_; }
    double lastMouseMoveTime() const override { return lastMouseMoveTime_; }
    double lastMouseClickTime() const override { return lastMouseClickTime_; }
    double lastKeyActivityTime() const override { return lastKeyActivityTime_; }
    Pt lastMouseLocation() const override { return toMacScreen(lastCursorPos); }
    Vector2 mouseVelocity() const override { return {mouseVelocity_.x, -mouseVelocity_.y}; }

    /// 解锁 / 唤醒后当作刚动过鼠标：小猫会醒过来打招呼
    void markMouseActivity(double now) { lastMouseMoveTime_ = now; }

    bool registerRawInput(HWND hwnd) {
        RAWINPUTDEVICE rid[2] = {};
        // Keyboard (Generic Desktop 0x01, Usage 0x06)
        rid[0].usUsagePage = 0x01;
        rid[0].usUsage = 0x06;
        rid[0].dwFlags = RIDEV_INPUTSINK;
        rid[0].hwndTarget = hwnd;
        // Mouse (Generic Desktop 0x01, Usage 0x02)
        rid[1].usUsagePage = 0x01;
        rid[1].usUsage = 0x02;
        rid[1].dwFlags = RIDEV_INPUTSINK;
        rid[1].hwndTarget = hwnd;

        isRawInputRegistered = (RegisterRawInputDevices(rid, 2, sizeof(RAWINPUTDEVICE)) != FALSE);
        GetCursorPos(&lastCursorPos);
        return isRawInputRegistered;
    }

    /// Drops every held key / mouse button and re-syncs the cursor. Called after Win+L unlock,
    /// sleep/resume and display changes: the key-up events for Win+L (and anything held while the
    /// secure desktop was up) never reach us, so stale state would otherwise pin the cat's paws.
    void resetAllState() {
        std::vector<PhysicalKey> held(activeKeys_.begin(), activeKeys_.end());
        rawKeys_.clear();
        asyncKeys_.clear();
        for (PhysicalKey k : held) recomputeUnifiedKeys(k);
        activeKeys_.clear();
        pressedOrder_.clear();
        if (leftMouseDown_) updateMouseButton(0, false);
        if (rightMouseDown_) updateMouseButton(1, false);
        if (otherMouseDown) updateMouseButton(2, false);
        rawDeltaAccumX = 0.0f;
        rawDeltaAccumY = 0.0f;
        mouseVelocity_ = { 0.0f, 0.0f };
        GetCursorPos(&lastCursorPos);
        lastRawKbTime_ = 0.0;
        lastRawMouseTime_ = 0.0;
    }

    /// Seconds since the last keyboard WM_INPUT arrived (used to spot UIPI-blocked games).
    double secondsSinceRawKeyboard(double now) const {
        return lastRawKbTime_ > 0.0 ? now - lastRawKbTime_ : 1e9;
    }

    void handleRawInput(LPARAM lParam) {
        UINT size = 0;
        if (GetRawInputData((HRAWINPUT)lParam, RID_INPUT, nullptr, &size, sizeof(RAWINPUTHEADER)) != 0 || size == 0) {
            return;
        }
        // Gaming mice can post 1000–8000 WM_INPUT/s: avoid a heap allocation per message.
        alignas(8) BYTE stackBuf[256];
        std::vector<BYTE> heapBuf;
        BYTE* data = stackBuf;
        if (size > sizeof(stackBuf)) {
            heapBuf.resize(size);
            data = heapBuf.data();
        }
        if (GetRawInputData((HRAWINPUT)lParam, RID_INPUT, data, &size, sizeof(RAWINPUTHEADER)) != size) {
            return;
        }

        const RAWINPUT* raw = reinterpret_cast<const RAWINPUT*>(data);
        if (raw->header.dwType == RIM_TYPEKEYBOARD) {
            const RAWKEYBOARD& kb = raw->data.keyboard;
            // Ignore synthetic overrun / pause prefix
            if (kb.MakeCode == 0 && kb.VKey == 0xFF) return;
            const std::optional<PhysicalKey> mapped = mapRawInputKey(kb.MakeCode, kb.Flags, kb.VKey);
            if (!mapped) return;
            const PhysicalKey key = *mapped;

            bool isBreak = (kb.Flags & RI_KEY_BREAK) != 0;
            lastRawKbTime_ = mediaTime();
            setRawKeyState(key, !isBreak);
        } else if (raw->header.dwType == RIM_TYPEMOUSE) {
            const RAWMOUSE& m = raw->data.mouse;
            double now = mediaTime();
            lastRawMouseTime_ = now;
            if ((m.usFlags & MOUSE_MOVE_ABSOLUTE) == 0 && (m.lLastX != 0 || m.lLastY != 0)) {
                rawDeltaAccumX += (float)m.lLastX;
                rawDeltaAccumY += (float)m.lLastY;
                lastMouseMoveTime_ = now;
            }
            if (m.usButtonFlags & RI_MOUSE_LEFT_BUTTON_DOWN)   updateMouseButton(0, true);
            if (m.usButtonFlags & RI_MOUSE_LEFT_BUTTON_UP)     updateMouseButton(0, false);
            if (m.usButtonFlags & RI_MOUSE_RIGHT_BUTTON_DOWN)  updateMouseButton(1, true);
            if (m.usButtonFlags & RI_MOUSE_RIGHT_BUTTON_UP)    updateMouseButton(1, false);
            if (m.usButtonFlags & RI_MOUSE_MIDDLE_BUTTON_DOWN) updateMouseButton(2, true);
            if (m.usButtonFlags & RI_MOUSE_MIDDLE_BUTTON_UP)   updateMouseButton(2, false);
            if (m.usButtonFlags & RI_MOUSE_WHEEL)              lastMouseMoveTime_ = now;
        }
    }

    /// Called at 60Hz from main loop to compute smooth cursor velocity (works in desktop & locked-cursor games!).
    void pollMouse(float dt) override {
        POINT cur = lastCursorPos;
        GetCursorPos(&cur);
        float dx = (float)(cur.x - lastCursorPos.x);
        float dy = (float)(cur.y - lastCursorPos.y);
        lastCursorPos = cur;

        // If cursor is locked by a game (dx==0, dy==0), fall back to raw mouse hardware deltas!
        if (std::fabs(dx) < 0.5f && std::fabs(dy) < 0.5f && (std::fabs(rawDeltaAccumX) > 0.5f || std::fabs(rawDeltaAccumY) > 0.5f)) {
            dx = rawDeltaAccumX;
            dy = rawDeltaAccumY;
        }
        rawDeltaAccumX = 0.0f;
        rawDeltaAccumY = 0.0f;

        float dist = std::hypot(dx, dy);
        if (dist > 0.4f && dt > 0.001f) {
            lastMouseMoveTime_ = mediaTime();
            mouseVelocity_.x = dx / dt;
            mouseVelocity_.y = dy / dt;
        } else {
            mouseVelocity_.x *= 0.82f;
            mouseVelocity_.y *= 0.82f;
        }

        double now = mediaTime();
        pollAsyncFallback(now);
        while (!recentKeyTimes_.empty() && now - recentKeyTimes_.front() > 10.0) {
            recentKeyTimes_.pop_front();
        }
    }

    int currentKPM() const override {
        return (int)recentKeyTimes_.size() * 6;
    }

private:
    std::unordered_set<PhysicalKey> activeKeys_;
    std::vector<PhysicalKey> pressedOrder_;
    bool leftMouseDown_ = false;
    bool rightMouseDown_ = false;
    bool otherMouseDown = false;
    double lastMouseMoveTime_ = 0.0;
    double lastMouseClickTime_ = 0.0;
    double lastKeyActivityTime_ = 0.0;
    POINT lastCursorPos = {0, 0};
    Pt mouseVelocity_ = {0.0f, 0.0f};
    float rawDeltaAccumX = 0.0f;
    float rawDeltaAccumY = 0.0f;
    std::deque<double> recentKeyTimes_;
    std::unordered_set<PhysicalKey> rawKeys_;
    std::unordered_set<PhysicalKey> asyncKeys_;
    double lastRawKbTime_ = 0.0;
    double lastRawMouseTime_ = 0.0;

    void setRawKeyState(PhysicalKey key, bool isDown) {
        if (isDown) {
            rawKeys_.insert(key);
        } else {
            rawKeys_.erase(key);
            asyncKeys_.erase(key);
        }
        recomputeUnifiedKeys(key);
    }

    void pollAsyncFallback(double now) {
        struct VkEntry { int vk; PhysicalKey key; };
        static constexpr VkEntry kTable[] = {
            {'A', PhysicalKey::a}, {'B', PhysicalKey::b}, {'C', PhysicalKey::c}, {'D', PhysicalKey::d},
            {'E', PhysicalKey::e}, {'F', PhysicalKey::f}, {'G', PhysicalKey::g}, {'H', PhysicalKey::h},
            {'I', PhysicalKey::i}, {'J', PhysicalKey::j}, {'K', PhysicalKey::k}, {'L', PhysicalKey::l},
            {'M', PhysicalKey::m}, {'N', PhysicalKey::n}, {'O', PhysicalKey::o}, {'P', PhysicalKey::p},
            {'Q', PhysicalKey::q}, {'R', PhysicalKey::r}, {'S', PhysicalKey::s}, {'T', PhysicalKey::t},
            {'U', PhysicalKey::u}, {'V', PhysicalKey::v}, {'W', PhysicalKey::w}, {'X', PhysicalKey::x},
            {'Y', PhysicalKey::y}, {'Z', PhysicalKey::z},
            {'0', PhysicalKey::k0}, {'1', PhysicalKey::k1}, {'2', PhysicalKey::k2}, {'3', PhysicalKey::k3},
            {'4', PhysicalKey::k4}, {'5', PhysicalKey::k5}, {'6', PhysicalKey::k6}, {'7', PhysicalKey::k7},
            {'8', PhysicalKey::k8}, {'9', PhysicalKey::k9},
            {VK_SPACE, PhysicalKey::space}, {VK_RETURN, PhysicalKey::enter}, {VK_BACK, PhysicalKey::backspace},
            {VK_TAB, PhysicalKey::tab}, {VK_ESCAPE, PhysicalKey::escape}, {VK_CAPITAL, PhysicalKey::capsLock},
            {VK_LSHIFT, PhysicalKey::leftShift}, {VK_RSHIFT, PhysicalKey::rightShift},
            {VK_LCONTROL, PhysicalKey::leftControl}, {VK_RCONTROL, PhysicalKey::rightControl},
            {VK_LMENU, PhysicalKey::leftOption}, {VK_RMENU, PhysicalKey::rightOption},
            {VK_LWIN, PhysicalKey::leftCommand}, {VK_RWIN, PhysicalKey::rightCommand},
            {VK_UP, PhysicalKey::arrowUp}, {VK_DOWN, PhysicalKey::arrowDown},
            {VK_LEFT, PhysicalKey::arrowLeft}, {VK_RIGHT, PhysicalKey::arrowRight},
            {VK_F1, PhysicalKey::f1}, {VK_F2, PhysicalKey::f2}, {VK_F3, PhysicalKey::f3}, {VK_F4, PhysicalKey::f4},
            {VK_F5, PhysicalKey::f5}, {VK_F6, PhysicalKey::f6}, {VK_F7, PhysicalKey::f7}, {VK_F8, PhysicalKey::f8},
            {VK_F9, PhysicalKey::f9}, {VK_F10, PhysicalKey::f10}, {VK_F11, PhysicalKey::f11}, {VK_F12, PhysicalKey::f12},
            {VK_OEM_MINUS, PhysicalKey::minus}, {VK_OEM_PLUS, PhysicalKey::equal},
            {VK_OEM_4, PhysicalKey::leftBracket}, {VK_OEM_6, PhysicalKey::rightBracket},
            {VK_OEM_5, PhysicalKey::backslash}, {VK_OEM_1, PhysicalKey::semicolon},
            {VK_OEM_7, PhysicalKey::quote}, {VK_OEM_COMMA, PhysicalKey::comma},
            {VK_OEM_PERIOD, PhysicalKey::period}, {VK_OEM_2, PhysicalKey::slash},
            {VK_OEM_3, PhysicalKey::grave}, {VK_DELETE, PhysicalKey::forwardDelete}
        };

        bool rawIdle = (now - lastRawKbTime_) > 0.25;
        for (const auto& e : kTable) {
            bool isDown = (GetAsyncKeyState(e.vk) & 0x8000) != 0;
            bool inRaw = rawKeys_.count(e.key) > 0;
            bool inAsync = asyncKeys_.count(e.key) > 0;
            if (isDown && !inRaw && !inAsync) {
                asyncKeys_.insert(e.key);
                recomputeUnifiedKeys(e.key);
            } else if (!isDown && (inAsync || (rawIdle && inRaw))) {
                asyncKeys_.erase(e.key);
                if (rawIdle) rawKeys_.erase(e.key);
                recomputeUnifiedKeys(e.key);
            }
        }

        if ((now - lastRawMouseTime_) > 0.25) {
            bool lDown = (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0;
            bool rDown = (GetAsyncKeyState(VK_RBUTTON) & 0x8000) != 0;
            bool mDown = (GetAsyncKeyState(VK_MBUTTON) & 0x8000) != 0;
            if (lDown != leftMouseDown_) updateMouseButton(0, lDown);
            if (rDown != rightMouseDown_) updateMouseButton(1, rDown);
            if (mDown != otherMouseDown) updateMouseButton(2, mDown);
        }
    }

    void recomputeUnifiedKeys(PhysicalKey key) {
        bool wasActive = activeKeys_.count(key) > 0;
        bool isNowActive = (rawKeys_.count(key) > 0) || (asyncKeys_.count(key) > 0);
        if (isNowActive && !wasActive) {
            activeKeys_.insert(key);
            pressedOrder_.erase(std::remove(pressedOrder_.begin(), pressedOrder_.end(), key), pressedOrder_.end());
            pressedOrder_.push_back(key);
            double now = mediaTime();
            lastKeyActivityTime_ = now;
            recentKeyTimes_.push_back(now);
            keysToday.pressed(LifeCompanion::dayKey(coolcat::now()));
            if (onKeyDown) onKeyDown(key);
        } else if (!isNowActive && wasActive) {
            activeKeys_.erase(key);
            pressedOrder_.erase(std::remove(pressedOrder_.begin(), pressedOrder_.end(), key), pressedOrder_.end());
            if (onKeyUp) onKeyUp(key);
        }
    }

    void updateMouseButton(int button, bool isDown) {
        bool prev = false;
        if (button == 0) { prev = leftMouseDown_; leftMouseDown_ = isDown; }
        else if (button == 1) { prev = rightMouseDown_; rightMouseDown_ = isDown; }
        else { prev = otherMouseDown; otherMouseDown = isDown; }

        if (prev != isDown) {
            double now = mediaTime();
            lastMouseMoveTime_ = now;
            if (isDown) lastMouseClickTime_ = now;
            if (onMouseClick) onMouseClick(button, isDown);
        }
    }
};

}  // namespace coolcat
