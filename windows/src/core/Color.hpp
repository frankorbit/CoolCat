#pragma once
// 颜色：0...1 的 RGBA 浮点（和 NSColor calibratedRed 那套写法一一对应），hex 解析、混色
#include <cctype>
#include <cstdint>
#include <string>

namespace coolcat {

struct Color {
    float r = 0;
    float g = 0;
    float b = 0;
    float a = 1;

    static Color rgb255(int r, int g, int b, float alpha = 1) {
        return {r / 255.0f, g / 255.0f, b / 255.0f, alpha};
    }

    /// 0xRRGGBB
    static Color hex(uint32_t value, float alpha = 1) {
        return rgb255(static_cast<int>((value >> 16) & 0xFF), static_cast<int>((value >> 8) & 0xFF),
                      static_cast<int>(value & 0xFF), alpha);
    }

    static Color white(float w, float alpha = 1) { return {w, w, w, alpha}; }

    Color withAlpha(float alpha) const { return {r, g, b, alpha}; }

    /// 线性混色：t = 0 是 a，t = 1 是 b
    static Color mix(const Color& x, const Color& y, float t, float alpha) {
        auto lerp = [t](float p, float q) { return p + (q - p) * t; };
        return {lerp(x.r, y.r), lerp(x.g, y.g), lerp(x.b, y.b), alpha};
    }

    static Color blend(const Color& x, const Color& y, float t) {
        auto lerp = [t](float p, float q) { return p + (q - p) * t; };
        return {lerp(x.r, y.r), lerp(x.g, y.g), lerp(x.b, y.b), lerp(x.a, y.a)};
    }

    /// 相对亮度（0 黑 … 1 白），和 Swift 版 HexColor.luminance 一样的系数
    float luminance() const { return 0.2126f * r + 0.7152f * g + 0.0722f * b; }

    /// "#RRGGBB" / "RRGGBB" / "#RGB"；解不出来返回 false
    static bool parseHex(const std::string& text, Color& out) {
        std::string digits;
        for (char ch : text) {
            if (ch == '#') continue;
            if (!std::isxdigit(static_cast<unsigned char>(ch))) return false;
            digits.push_back(ch);
        }
        if (digits.size() == 3) {
            digits = {digits[0], digits[0], digits[1], digits[1], digits[2], digits[2]};
        }
        if (digits.size() != 6) return false;
        out = hex(static_cast<uint32_t>(std::stoul(digits, nullptr, 16)));
        return true;
    }
};

}  // namespace coolcat
