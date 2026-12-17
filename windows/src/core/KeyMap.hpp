#pragma once
// 从 Sources/KeyMap.swift 翻译：物理键标识、迷你 65% 键盘的键帽布局和画布坐标。
// 系统键码映射不在这里：macOS 的 fromCGKeyCode（CGKeyCode / kVK）留在 Mac 版；
// Windows 的 VK_ / 扫描码 → PhysicalKey 写在 win/ 里（对照 Swift 的 PhysicalKey.fromCGKeyCode）。
// USB HID 用法码（Page 0x07）和平台无关，照搬为 PhysicalKeyFromHIDUsage。
#include <cstdint>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>
#include "Geometry.hpp"

namespace coolcat {

/// Canonical physical key identifier shared across IOHIDManager (raw USB HID)
/// and CGEventTap (virtual key codes), ensuring full-state NKRO tracking in both
/// normal typing (any IME) and games.
enum class PhysicalKey {
    // Row 0: Number row
    escape, k1, k2, k3, k4, k5, k6, k7, k8, k9, k0, minus, equal, backspace,
    // Row 1: QWERTY
    tab, q, w, e, r, t, y, u, i, o, p, leftBracket, rightBracket, backslash,
    // Row 2: ASDF
    capsLock, a, s, d, f, g, h, j, k, l, semicolon, quote, enter,
    // Row 3: ZXCV
    leftShift, z, x, c, v, b, n, m, comma, period, slash, rightShift, arrowUp,
    // Row 4: Modifiers & Space
    leftControl, leftOption, leftCommand, space, rightCommand, rightOption, fn, arrowLeft, arrowDown, arrowRight,
    // Extra function / nav keys (mapped cleanly onto top/edge key positions)
    grave, rightControl, forwardDelete,
    f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12
};

/// 原始值和 case 名一样（Swift 的 String 枚举默认原始值）
inline const char* rawValue(PhysicalKey key) {
    switch (key) {
        case PhysicalKey::escape: return "escape";
        case PhysicalKey::k1: return "k1";
        case PhysicalKey::k2: return "k2";
        case PhysicalKey::k3: return "k3";
        case PhysicalKey::k4: return "k4";
        case PhysicalKey::k5: return "k5";
        case PhysicalKey::k6: return "k6";
        case PhysicalKey::k7: return "k7";
        case PhysicalKey::k8: return "k8";
        case PhysicalKey::k9: return "k9";
        case PhysicalKey::k0: return "k0";
        case PhysicalKey::minus: return "minus";
        case PhysicalKey::equal: return "equal";
        case PhysicalKey::backspace: return "backspace";
        case PhysicalKey::tab: return "tab";
        case PhysicalKey::q: return "q";
        case PhysicalKey::w: return "w";
        case PhysicalKey::e: return "e";
        case PhysicalKey::r: return "r";
        case PhysicalKey::t: return "t";
        case PhysicalKey::y: return "y";
        case PhysicalKey::u: return "u";
        case PhysicalKey::i: return "i";
        case PhysicalKey::o: return "o";
        case PhysicalKey::p: return "p";
        case PhysicalKey::leftBracket: return "leftBracket";
        case PhysicalKey::rightBracket: return "rightBracket";
        case PhysicalKey::backslash: return "backslash";
        case PhysicalKey::capsLock: return "capsLock";
        case PhysicalKey::a: return "a";
        case PhysicalKey::s: return "s";
        case PhysicalKey::d: return "d";
        case PhysicalKey::f: return "f";
        case PhysicalKey::g: return "g";
        case PhysicalKey::h: return "h";
        case PhysicalKey::j: return "j";
        case PhysicalKey::k: return "k";
        case PhysicalKey::l: return "l";
        case PhysicalKey::semicolon: return "semicolon";
        case PhysicalKey::quote: return "quote";
        case PhysicalKey::enter: return "enter";
        case PhysicalKey::leftShift: return "leftShift";
        case PhysicalKey::z: return "z";
        case PhysicalKey::x: return "x";
        case PhysicalKey::c: return "c";
        case PhysicalKey::v: return "v";
        case PhysicalKey::b: return "b";
        case PhysicalKey::n: return "n";
        case PhysicalKey::m: return "m";
        case PhysicalKey::comma: return "comma";
        case PhysicalKey::period: return "period";
        case PhysicalKey::slash: return "slash";
        case PhysicalKey::rightShift: return "rightShift";
        case PhysicalKey::arrowUp: return "arrowUp";
        case PhysicalKey::leftControl: return "leftControl";
        case PhysicalKey::leftOption: return "leftOption";
        case PhysicalKey::leftCommand: return "leftCommand";
        case PhysicalKey::space: return "space";
        case PhysicalKey::rightCommand: return "rightCommand";
        case PhysicalKey::rightOption: return "rightOption";
        case PhysicalKey::fn: return "fn";
        case PhysicalKey::arrowLeft: return "arrowLeft";
        case PhysicalKey::arrowDown: return "arrowDown";
        case PhysicalKey::arrowRight: return "arrowRight";
        case PhysicalKey::grave: return "grave";
        case PhysicalKey::rightControl: return "rightControl";
        case PhysicalKey::forwardDelete: return "forwardDelete";
        case PhysicalKey::f1: return "f1";
        case PhysicalKey::f2: return "f2";
        case PhysicalKey::f3: return "f3";
        case PhysicalKey::f4: return "f4";
        case PhysicalKey::f5: return "f5";
        case PhysicalKey::f6: return "f6";
        case PhysicalKey::f7: return "f7";
        case PhysicalKey::f8: return "f8";
        case PhysicalKey::f9: return "f9";
        case PhysicalKey::f10: return "f10";
        case PhysicalKey::f11: return "f11";
        case PhysicalKey::f12: return "f12";
    }
    return "";
}

inline const std::vector<PhysicalKey>& PhysicalKeyAllCases() {
    static const std::vector<PhysicalKey> all = {
        PhysicalKey::escape, PhysicalKey::k1, PhysicalKey::k2, PhysicalKey::k3, PhysicalKey::k4,
        PhysicalKey::k5, PhysicalKey::k6, PhysicalKey::k7, PhysicalKey::k8, PhysicalKey::k9,
        PhysicalKey::k0, PhysicalKey::minus, PhysicalKey::equal, PhysicalKey::backspace,
        PhysicalKey::tab, PhysicalKey::q, PhysicalKey::w, PhysicalKey::e, PhysicalKey::r,
        PhysicalKey::t, PhysicalKey::y, PhysicalKey::u, PhysicalKey::i, PhysicalKey::o,
        PhysicalKey::p, PhysicalKey::leftBracket, PhysicalKey::rightBracket, PhysicalKey::backslash,
        PhysicalKey::capsLock, PhysicalKey::a, PhysicalKey::s, PhysicalKey::d, PhysicalKey::f,
        PhysicalKey::g, PhysicalKey::h, PhysicalKey::j, PhysicalKey::k, PhysicalKey::l,
        PhysicalKey::semicolon, PhysicalKey::quote, PhysicalKey::enter,
        PhysicalKey::leftShift, PhysicalKey::z, PhysicalKey::x, PhysicalKey::c, PhysicalKey::v,
        PhysicalKey::b, PhysicalKey::n, PhysicalKey::m, PhysicalKey::comma, PhysicalKey::period,
        PhysicalKey::slash, PhysicalKey::rightShift, PhysicalKey::arrowUp,
        PhysicalKey::leftControl, PhysicalKey::leftOption, PhysicalKey::leftCommand, PhysicalKey::space,
        PhysicalKey::rightCommand, PhysicalKey::rightOption, PhysicalKey::fn, PhysicalKey::arrowLeft,
        PhysicalKey::arrowDown, PhysicalKey::arrowRight,
        PhysicalKey::grave, PhysicalKey::rightControl, PhysicalKey::forwardDelete,
        PhysicalKey::f1, PhysicalKey::f2, PhysicalKey::f3, PhysicalKey::f4, PhysicalKey::f5,
        PhysicalKey::f6, PhysicalKey::f7, PhysicalKey::f8, PhysicalKey::f9, PhysicalKey::f10,
        PhysicalKey::f11, PhysicalKey::f12,
    };
    return all;
}

inline std::optional<PhysicalKey> PhysicalKeyFromRaw(const std::string& raw) {
    for (PhysicalKey key : PhysicalKeyAllCases()) {
        if (raw == rawValue(key)) return key;
    }
    return std::nullopt;
}

/// Short, clean keycap badge label matching mechanical keycap aesthetics.
inline std::string badgeLabel(PhysicalKey key) {
    switch (key) {
        case PhysicalKey::escape: return "ESC";
        case PhysicalKey::grave: return "~";
        case PhysicalKey::k1: return "1";
        case PhysicalKey::k2: return "2";
        case PhysicalKey::k3: return "3";
        case PhysicalKey::k4: return "4";
        case PhysicalKey::k5: return "5";
        case PhysicalKey::k6: return "6";
        case PhysicalKey::k7: return "7";
        case PhysicalKey::k8: return "8";
        case PhysicalKey::k9: return "9";
        case PhysicalKey::k0: return "0";
        case PhysicalKey::minus: return "-";
        case PhysicalKey::equal: return "=";
        case PhysicalKey::backspace: return "⌫";
        case PhysicalKey::forwardDelete: return "⌦";
        case PhysicalKey::tab: return "⇥";
        case PhysicalKey::q: return "Q";
        case PhysicalKey::w: return "W";
        case PhysicalKey::e: return "E";
        case PhysicalKey::r: return "R";
        case PhysicalKey::t: return "T";
        case PhysicalKey::y: return "Y";
        case PhysicalKey::u: return "U";
        case PhysicalKey::i: return "I";
        case PhysicalKey::o: return "O";
        case PhysicalKey::p: return "P";
        case PhysicalKey::leftBracket: return "[";
        case PhysicalKey::rightBracket: return "]";
        case PhysicalKey::backslash: return "\\";
        case PhysicalKey::capsLock: return "⇪";
        case PhysicalKey::a: return "A";
        case PhysicalKey::s: return "S";
        case PhysicalKey::d: return "D";
        case PhysicalKey::f: return "F";
        case PhysicalKey::g: return "G";
        case PhysicalKey::h: return "H";
        case PhysicalKey::j: return "J";
        case PhysicalKey::k: return "K";
        case PhysicalKey::l: return "L";
        case PhysicalKey::semicolon: return ";";
        case PhysicalKey::quote: return "'";
        case PhysicalKey::enter: return "↵";
        case PhysicalKey::leftShift:
        case PhysicalKey::rightShift: return "⇧";
        case PhysicalKey::z: return "Z";
        case PhysicalKey::x: return "X";
        case PhysicalKey::c: return "C";
        case PhysicalKey::v: return "V";
        case PhysicalKey::b: return "B";
        case PhysicalKey::n: return "N";
        case PhysicalKey::m: return "M";
        case PhysicalKey::comma: return ",";
        case PhysicalKey::period: return ".";
        case PhysicalKey::slash: return "/";
        case PhysicalKey::leftControl:
        case PhysicalKey::rightControl: return "⌃";
        case PhysicalKey::leftOption:
        case PhysicalKey::rightOption: return "⌥";
        case PhysicalKey::leftCommand:
        case PhysicalKey::rightCommand: return "⌘";
        case PhysicalKey::space: return "␣";
        case PhysicalKey::fn: return "Fn";
        case PhysicalKey::arrowUp: return "↑";
        case PhysicalKey::arrowDown: return "↓";
        case PhysicalKey::arrowLeft: return "←";
        case PhysicalKey::arrowRight: return "→";
        case PhysicalKey::f1: return "F1";
        case PhysicalKey::f2: return "F2";
        case PhysicalKey::f3: return "F3";
        case PhysicalKey::f4: return "F4";
        case PhysicalKey::f5: return "F5";
        case PhysicalKey::f6: return "F6";
        case PhysicalKey::f7: return "F7";
        case PhysicalKey::f8: return "F8";
        case PhysicalKey::f9: return "F9";
        case PhysicalKey::f10: return "F10";
        case PhysicalKey::f11: return "F11";
        case PhysicalKey::f12: return "F12";
    }
    return "";
}

/// Which visual keycap on our 65% mini keyboard lights up when this key is pressed.
inline PhysicalKey visualKey(PhysicalKey key) {
    switch (key) {
        case PhysicalKey::grave: return PhysicalKey::escape;
        case PhysicalKey::forwardDelete: return PhysicalKey::backspace;
        case PhysicalKey::rightControl: return PhysicalKey::fn;
        case PhysicalKey::f1: return PhysicalKey::k1;
        case PhysicalKey::f2: return PhysicalKey::k2;
        case PhysicalKey::f3: return PhysicalKey::k3;
        case PhysicalKey::f4: return PhysicalKey::k4;
        case PhysicalKey::f5: return PhysicalKey::k5;
        case PhysicalKey::f6: return PhysicalKey::k6;
        case PhysicalKey::f7: return PhysicalKey::k7;
        case PhysicalKey::f8: return PhysicalKey::k8;
        case PhysicalKey::f9: return PhysicalKey::k9;
        case PhysicalKey::f10: return PhysicalKey::k0;
        case PhysicalKey::f11: return PhysicalKey::minus;
        case PhysicalKey::f12: return PhysicalKey::equal;
        default: return key;
    }
}

/// Preferred paw in viewer coordinates:
/// Because the keyboard faces the cat (rotated 180° relative to the viewer),
/// viewer-left paw = cat's RIGHT hand (mouse + Y-P, H-Enter, N-/, 6-Backspace, Arrows),
/// viewer-right paw = cat's LEFT hand (WASD, Q-T, A-G, Z-B, Esc, 1-5, Tab, Caps, LShift).
inline bool prefersLeftPaw(PhysicalKey key) {
    switch (visualKey(key)) {
        case PhysicalKey::escape: case PhysicalKey::k1: case PhysicalKey::k2: case PhysicalKey::k3:
        case PhysicalKey::k4: case PhysicalKey::k5: case PhysicalKey::k6:
        case PhysicalKey::tab: case PhysicalKey::q: case PhysicalKey::w: case PhysicalKey::e:
        case PhysicalKey::r: case PhysicalKey::t:
        case PhysicalKey::capsLock: case PhysicalKey::a: case PhysicalKey::s: case PhysicalKey::d:
        case PhysicalKey::f: case PhysicalKey::g:
        case PhysicalKey::leftShift: case PhysicalKey::z: case PhysicalKey::x: case PhysicalKey::c:
        case PhysicalKey::v: case PhysicalKey::b:
        case PhysicalKey::leftControl: case PhysicalKey::leftOption: case PhysicalKey::leftCommand:
        case PhysicalKey::space:
            return false;  // viewer-right paw (cat's left hand — zero arm crossing in WASD + Mouse gaming!)
        default:
            return true;  // viewer-left paw (cat's right hand — right half of keyboard + mouse!)
    }
}

/// Map USB HID Keyboard/Keypad Usage ID (Page 0x07) -> PhysicalKey
/// （Swift 的 static func PhysicalKey.fromHIDUsage）
inline std::optional<PhysicalKey> PhysicalKeyFromHIDUsage(uint32_t usage) {
    switch (usage) {
        case 0x04: return PhysicalKey::a;
        case 0x05: return PhysicalKey::b;
        case 0x06: return PhysicalKey::c;
        case 0x07: return PhysicalKey::d;
        case 0x08: return PhysicalKey::e;
        case 0x09: return PhysicalKey::f;
        case 0x0A: return PhysicalKey::g;
        case 0x0B: return PhysicalKey::h;
        case 0x0C: return PhysicalKey::i;
        case 0x0D: return PhysicalKey::j;
        case 0x0E: return PhysicalKey::k;
        case 0x0F: return PhysicalKey::l;
        case 0x10: return PhysicalKey::m;
        case 0x11: return PhysicalKey::n;
        case 0x12: return PhysicalKey::o;
        case 0x13: return PhysicalKey::p;
        case 0x14: return PhysicalKey::q;
        case 0x15: return PhysicalKey::r;
        case 0x16: return PhysicalKey::s;
        case 0x17: return PhysicalKey::t;
        case 0x18: return PhysicalKey::u;
        case 0x19: return PhysicalKey::v;
        case 0x1A: return PhysicalKey::w;
        case 0x1B: return PhysicalKey::x;
        case 0x1C: return PhysicalKey::y;
        case 0x1D: return PhysicalKey::z;
        case 0x1E: return PhysicalKey::k1;
        case 0x1F: return PhysicalKey::k2;
        case 0x20: return PhysicalKey::k3;
        case 0x21: return PhysicalKey::k4;
        case 0x22: return PhysicalKey::k5;
        case 0x23: return PhysicalKey::k6;
        case 0x24: return PhysicalKey::k7;
        case 0x25: return PhysicalKey::k8;
        case 0x26: return PhysicalKey::k9;
        case 0x27: return PhysicalKey::k0;
        case 0x28: return PhysicalKey::enter;
        case 0x29: return PhysicalKey::escape;
        case 0x2A: return PhysicalKey::backspace;
        case 0x2B: return PhysicalKey::tab;
        case 0x2C: return PhysicalKey::space;
        case 0x2D: return PhysicalKey::minus;
        case 0x2E: return PhysicalKey::equal;
        case 0x2F: return PhysicalKey::leftBracket;
        case 0x30: return PhysicalKey::rightBracket;
        case 0x31: return PhysicalKey::backslash;
        case 0x33: return PhysicalKey::semicolon;
        case 0x34: return PhysicalKey::quote;
        case 0x35: return PhysicalKey::grave;
        case 0x36: return PhysicalKey::comma;
        case 0x37: return PhysicalKey::period;
        case 0x38: return PhysicalKey::slash;
        case 0x39: return PhysicalKey::capsLock;
        case 0x3A: return PhysicalKey::f1;
        case 0x3B: return PhysicalKey::f2;
        case 0x3C: return PhysicalKey::f3;
        case 0x3D: return PhysicalKey::f4;
        case 0x3E: return PhysicalKey::f5;
        case 0x3F: return PhysicalKey::f6;
        case 0x40: return PhysicalKey::f7;
        case 0x41: return PhysicalKey::f8;
        case 0x42: return PhysicalKey::f9;
        case 0x43: return PhysicalKey::f10;
        case 0x44: return PhysicalKey::f11;
        case 0x45: return PhysicalKey::f12;
        case 0x4C: return PhysicalKey::forwardDelete;
        case 0x4F: return PhysicalKey::arrowRight;
        case 0x50: return PhysicalKey::arrowLeft;
        case 0x51: return PhysicalKey::arrowDown;
        case 0x52: return PhysicalKey::arrowUp;
        // Numpad support (great for gaming & data entry)
        case 0x58: return PhysicalKey::enter;
        case 0x59: return PhysicalKey::k1;
        case 0x5A: return PhysicalKey::k2;
        case 0x5B: return PhysicalKey::k3;
        case 0x5C: return PhysicalKey::k4;
        case 0x5D: return PhysicalKey::k5;
        case 0x5E: return PhysicalKey::k6;
        case 0x5F: return PhysicalKey::k7;
        case 0x60: return PhysicalKey::k8;
        case 0x61: return PhysicalKey::k9;
        case 0x62: return PhysicalKey::k0;
        case 0x63: return PhysicalKey::period;
        // Modifiers
        case 0xE0: return PhysicalKey::leftControl;
        case 0xE1: return PhysicalKey::leftShift;
        case 0xE2: return PhysicalKey::leftOption;
        case 0xE3: return PhysicalKey::leftCommand;
        case 0xE4: return PhysicalKey::rightControl;
        case 0xE5: return PhysicalKey::rightShift;
        case 0xE6: return PhysicalKey::rightOption;
        case 0xE7: return PhysicalKey::rightCommand;
        default: return std::nullopt;
    }
}

// fromCGKeyCode（macOS 虚拟键码）不翻译：Windows 在 win/ 里写 VK_ / 扫描码 → PhysicalKey。

/// Visual definition of a single keycap on the mini 65% mechanical keyboard.
struct VisualKeycap {
    PhysicalKey key = PhysicalKey::escape;
    int row = 0;
    float xUnits = 0;      // start X in normalized [0..1] keyboard interior units
    float widthUnits = 0;  // width in normalized [0..1] units
    bool isAmberAccent = false;

    /// Normalized center (u in 0..1, v in 0..1) inside the keyboard key-well
    Pt normalizedCenter() const {
        const float u = xUnits + widthUnits * 0.5f;
        const float v = (static_cast<float>(row) + 0.5f) / 5.0f;
        return Pt{u, v};
    }
};

/// Complete 65% mini mechanical keyboard layout facing the cat (180° rotated relative to viewer),
/// matching the reference video's Spacebar closest to the cat, amber Enter on left, and amber Esc at bottom-right!
struct KeyboardLayout {
    /// Swift 的 static let（惰性初始化）→ 函数内静态变量
    static const std::vector<VisualKeycap>& keycaps() {
        static const std::vector<VisualKeycap> result = [] {
            struct Spec {
                PhysicalKey key;
                float width;
                bool isAmber;
            };
            using K = PhysicalKey;
            const std::vector<std::vector<Spec>> rows = {
                // Row 0: 15.0u total (Esc is amber -> lands at bottom-right corner when facing cat!)
                {
                    {K::escape, 1.0f, true}, {K::k1, 1.0f, false}, {K::k2, 1.0f, false}, {K::k3, 1.0f, false},
                    {K::k4, 1.0f, false}, {K::k5, 1.0f, false}, {K::k6, 1.0f, false}, {K::k7, 1.0f, false},
                    {K::k8, 1.0f, false}, {K::k9, 1.0f, false}, {K::k0, 1.0f, false}, {K::minus, 1.0f, false},
                    {K::equal, 1.0f, false}, {K::backspace, 2.0f, false},
                },
                // Row 1: 15.0u total
                {
                    {K::tab, 1.5f, false}, {K::q, 1.0f, false}, {K::w, 1.0f, false}, {K::e, 1.0f, false},
                    {K::r, 1.0f, false}, {K::t, 1.0f, false}, {K::y, 1.0f, false}, {K::u, 1.0f, false},
                    {K::i, 1.0f, false}, {K::o, 1.0f, false}, {K::p, 1.0f, false}, {K::leftBracket, 1.0f, false},
                    {K::rightBracket, 1.0f, false}, {K::backslash, 1.5f, false},
                },
                // Row 2: 15.0u total (Enter is amber -> lands on middle-left edge when facing cat!)
                {
                    {K::capsLock, 1.75f, false}, {K::a, 1.0f, false}, {K::s, 1.0f, false}, {K::d, 1.0f, false},
                    {K::f, 1.0f, false}, {K::g, 1.0f, false}, {K::h, 1.0f, false}, {K::j, 1.0f, false},
                    {K::k, 1.0f, false}, {K::l, 1.0f, false}, {K::semicolon, 1.0f, false}, {K::quote, 1.0f, false},
                    {K::enter, 2.25f, true},
                },
                // Row 3: 15.0u total
                {
                    {K::leftShift, 2.25f, false}, {K::z, 1.0f, false}, {K::x, 1.0f, false}, {K::c, 1.0f, false},
                    {K::v, 1.0f, false}, {K::b, 1.0f, false}, {K::n, 1.0f, false}, {K::m, 1.0f, false},
                    {K::comma, 1.0f, false}, {K::period, 1.0f, false}, {K::slash, 1.0f, false},
                    {K::rightShift, 1.75f, false}, {K::arrowUp, 1.0f, false},
                },
                // Row 4: 15.0u total (Spacebar row -> lands on TOP row closest to the cat!)
                {
                    {K::leftControl, 1.25f, false}, {K::leftOption, 1.25f, false}, {K::leftCommand, 1.25f, false},
                    {K::space, 5.25f, false},
                    {K::rightCommand, 1.0f, false}, {K::rightOption, 1.0f, false}, {K::fn, 1.0f, false},
                    {K::arrowLeft, 1.0f, false}, {K::arrowDown, 1.0f, false}, {K::arrowRight, 1.0f, false},
                },
            };

            std::vector<VisualKeycap> out;
            const float totalUnits = 15.0f;
            for (size_t rowIdx = 0; rowIdx < rows.size(); ++rowIdx) {
                float cursor = 0;
                for (const Spec& spec : rows[rowIdx]) {
                    out.push_back(VisualKeycap{spec.key, static_cast<int>(rowIdx), cursor / totalUnits,
                                               spec.width / totalUnits, spec.isAmber});
                    cursor += spec.width;
                }
            }
            return out;
        }();
        return result;
    }

    static const std::unordered_map<PhysicalKey, VisualKeycap>& lookup() {
        static const std::unordered_map<PhysicalKey, VisualKeycap> dict = [] {
            std::unordered_map<PhysicalKey, VisualKeycap> out;
            for (const VisualKeycap& cap : keycaps()) {
                out[cap.key] = cap;
            }
            return out;
        }();
        return dict;
    }

    /// Screen-space keyboard quad point (su in 0..1 left-to-right, sv in 0..1 top-to-bottom).
    static Pt screenQuadPoint(float su, float sv) {
        const Pt topLeft{109, 238};
        const Pt topRight{281, 247};
        const Pt bottomLeft{103, 282};
        const Pt bottomRight{286, 292};

        const float topX = topLeft.x + (topRight.x - topLeft.x) * su;
        const float topY = topLeft.y + (topRight.y - topLeft.y) * su;
        const float botX = bottomLeft.x + (bottomRight.x - bottomLeft.x) * su;
        const float botY = bottomLeft.y + (bottomRight.y - bottomLeft.y) * su;

        return Pt{topX + (botX - topX) * sv, topY + (botY - topY) * sv};
    }

    /// Convert logical keyboard (u, v) into 360x320 canvas coordinates,
    /// rotated 180° so the keyboard faces the cat (Spacebar at top closest to cat, Esc at bottom-right!).
    static Pt canvasPoint(float u, float v) { return screenQuadPoint(1.0f - u, 1.0f - v); }

    static Pt canvasPoint(PhysicalKey key) {
        const PhysicalKey vk = visualKey(key);
        const auto& table = lookup();
        auto it = table.find(vk);
        if (it != table.end()) {
            const Pt c = it->second.normalizedCenter();
            return canvasPoint(c.x, c.y);
        }
        return canvasPoint(0.5f, 0.5f);
    }
};

}  // namespace coolcat
