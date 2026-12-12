#pragma once
// 串门带话三种窗口（VisitBubbleArt / VisitNoteArt / VisitUrgentArt）共用的两样画布没有的东西：
//   · 多行文字：NSAttributedString.boundingRect(with:options:[.usesLineFragmentOrigin, .usesFontLeading]) 和
//     draw(with:options:) 的折行（中文逐字可断、行首不放「，。！？」等、行尾不放「（「」等，英文按词断）
//   · 投影：CGContext.setShadow(offset:blur:color:) 的近似（画布没有阴影，用一圈圈渐淡的描边叠出来）
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <string>
#include <vector>
#include "Canvas.hpp"

namespace coolcat {

// MARK: - 点在不在矩形里

/// CGRect.contains(_:)：空矩形什么都不含，右边、下边不算在里面（Rect::contains 两边都算）
inline bool cgRectContains(const Rect& r, Pt p) {
    return r.width > 0 && r.height > 0 && p.x >= r.minX() && p.x < r.maxX() && p.y >= r.minY() && p.y < r.maxY();
}

// MARK: - 字素（Swift 的 Character）

namespace visit_art_detail {

/// 解一个 UTF-8 码点；i 前进到下一个码点开头
inline uint32_t decodeUTF8(const std::string& s, size_t& i) {
    const auto byte = [&](size_t k) { return k < s.size() ? static_cast<unsigned char>(s[k]) : 0u; };
    const unsigned c0 = byte(i);
    if (c0 < 0x80) {
        i += 1;
        return c0;
    }
    if ((c0 >> 5) == 0x6) {
        const uint32_t cp = ((c0 & 0x1Fu) << 6) | (byte(i + 1) & 0x3Fu);
        i += 2;
        return cp;
    }
    if ((c0 >> 4) == 0xE) {
        const uint32_t cp = ((c0 & 0x0Fu) << 12) | ((byte(i + 1) & 0x3Fu) << 6) | (byte(i + 2) & 0x3Fu);
        i += 3;
        return cp;
    }
    const uint32_t cp = ((c0 & 0x07u) << 18) | ((byte(i + 1) & 0x3Fu) << 12) | ((byte(i + 2) & 0x3Fu) << 6) |
                        (byte(i + 3) & 0x3Fu);
    i += 4;
    return cp;
}

/// 跟在前一个字后面、不单独成字的码点：组合附加符、变体选择符、emoji 肤色、标签、键帽
inline bool isExtending(uint32_t cp) {
    return (cp >= 0x0300 && cp <= 0x036F) || (cp >= 0x1AB0 && cp <= 0x1AFF) || (cp >= 0x20D0 && cp <= 0x20FF) ||
           (cp >= 0xFE00 && cp <= 0xFE0F) || (cp >= 0x1F3FB && cp <= 0x1F3FF) || (cp >= 0xE0020 && cp <= 0xE007F) ||
           (cp >= 0xE0100 && cp <= 0xE01EF) || cp == 0x200D || (cp >= 0x3099 && cp <= 0x309A);
}

inline bool isRegionalIndicator(uint32_t cp) { return cp >= 0x1F1E6 && cp <= 0x1F1FF; }

}  // namespace visit_art_detail

/// 一个字素：UTF-8 片段 + 首码点（折行时按它分类）
struct Grapheme {
    std::string text;
    uint32_t first = 0;
};

/// 按字素拆（Swift 的 Array(string)）：合并组合符、变体选择符、肤色、ZWJ 连起来的 emoji、成对的国旗
inline std::vector<Grapheme> graphemes(const std::string& s) {
    using namespace visit_art_detail;
    std::vector<Grapheme> out;
    size_t i = 0;
    bool joinNext = false;
    int regionalRun = 0;
    while (i < s.size()) {
        const size_t start = i;
        const uint32_t cp = decodeUTF8(s, i);
        const bool pairsFlag = isRegionalIndicator(cp) && regionalRun % 2 == 1;
        if (!out.empty() && (joinNext || isExtending(cp) || pairsFlag)) {
            out.back().text.append(s, start, i - start);
        } else {
            out.push_back({s.substr(start, i - start), cp});
        }
        joinNext = cp == 0x200D;
        regionalRun = isRegionalIndicator(cp) ? regionalRun + 1 : 0;
    }
    return out;
}

/// Swift String.count（字素数）
inline int graphemeCount(const std::string& s) { return static_cast<int>(graphemes(s).size()); }

// MARK: - 多行文字

/// 排好的一行：字 + 不含行尾空格的宽度
struct TextLine {
    std::string text;
    float width = 0;
};

/// boundingRect(with:options:[.usesLineFragmentOrigin, .usesFontLeading]) 排出来的结果
struct TextLayout {
    std::vector<TextLine> lines;
    /// 一行多高：取单行 measureText 的高（= NSAttributedString.size().height）。
    /// AppKit 带 .usesFontLeading 的行距是 round(ascent) + round(descent)，在 12、13.5、18、≥ 24 号等字号上和它相等；
    /// 9.5–11.5、14.5–16.5、19–21 号会比它少 1 点（这几个字号的多行字别用这里，或另外传行高）
    float lineHeight = 0;

    /// boundingRect 的大小：宽是最宽一行，高是行数 × 行高
    Size size() const {
        float widest = 0;
        for (const TextLine& line : lines) widest = std::max(widest, line.width);
        return {widest, lineHeight * static_cast<float>(lines.size())};
    }
};

enum class TextAlignment { left, center };

namespace visit_art_detail {

/// 行首不能放的（UAX #14 的 CL / CP / EX / IS / NS）：右括号、逗号句号问号叹号、小假名、长音……
inline bool noBreakBefore(uint32_t cp) {
    switch (cp) {
        case ')': case ']': case '}': case ',': case '.': case '!': case '?': case ';': case ':': case '%':
        case 0x3001: case 0x3002: case 0xFF0C: case 0xFF0E: case 0xFF01: case 0xFF1F: case 0xFF1B: case 0xFF1A:
        case 0xFF09: case 0xFF3D: case 0xFF5D: case 0x300D: case 0x300F: case 0x3011: case 0x3015: case 0x3009:
        case 0x300B: case 0x3017: case 0x3019: case 0x301B: case 0x2019: case 0x201D: case 0x2026: case 0x2025:
        case 0x30FB: case 0x30FC: case 0x3005: case 0x303B: case 0x301C: case 0xFF5E: case 0x00B7: case 0xFF05:
        case 0x309B: case 0x309C: case 0x309D: case 0x309E: case 0x30FD: case 0x30FE:
            return true;
        default:
            break;
    }
    // 小写假名
    static const uint32_t smallKana[] = {0x3041, 0x3043, 0x3045, 0x3047, 0x3049, 0x3063, 0x3083, 0x3085, 0x3087,
                                         0x308E, 0x3095, 0x3096, 0x30A1, 0x30A3, 0x30A5, 0x30A7, 0x30A9, 0x30C3,
                                         0x30E3, 0x30E5, 0x30E7, 0x30EE, 0x30F5, 0x30F6};
    return std::find(std::begin(smallKana), std::end(smallKana), cp) != std::end(smallKana);
}

/// 行尾不能放的（UAX #14 的 OP）：左括号、左引号
inline bool noBreakAfter(uint32_t cp) {
    switch (cp) {
        case '(': case '[': case '{': case 0xFF08: case 0xFF3B: case 0xFF5B: case 0x300C: case 0x300E: case 0x3010:
        case 0x3014: case 0x3008: case 0x300A: case 0x3016: case 0x3018: case 0x301A: case 0x2018: case 0x201C:
            return true;
        default:
            return false;
    }
}

inline bool isSpace(uint32_t cp) { return cp == ' ' || cp == '\t'; }

/// 拼音文字（英文、数字、西文标点）：互相之间不断，整词一起换行
inline bool isWordChar(uint32_t cp) { return cp < 0x2E80 && !isSpace(cp) && cp != '\n'; }

/// g[k - 1] 和 g[k] 之间能不能换行
inline bool canBreakBefore(const std::vector<Grapheme>& g, size_t k) {
    const uint32_t a = g[k - 1].first;
    const uint32_t b = g[k].first;
    if (isSpace(b)) return false;
    if (noBreakBefore(b)) return false;
    if (isSpace(a)) return true;
    if (noBreakAfter(a)) return false;
    if (a == '-' && isWordChar(b)) return true;
    if (isWordChar(a) && isWordChar(b)) return false;
    return true;
}

inline std::string joined(const std::vector<Grapheme>& g, size_t from, size_t to) {
    std::string s;
    for (size_t k = from; k < to; ++k) s += g[k].text;
    return s;
}

/// 去掉行尾空格后的宽度
inline float lineWidth(Canvas& ctx, const std::vector<Grapheme>& g, size_t from, size_t to, const Font& font) {
    while (to > from && (isSpace(g[to - 1].first) || g[to - 1].first == '\n')) --to;
    if (to == from) return 0;
    return ctx.measureText(joined(g, from, to), font).width;
}

}  // namespace visit_art_detail

/// NSAttributedString.boundingRect(with: CGSize(maxWidth, maxHeight), options: [.usesLineFragmentOrigin, .usesFontLeading])：
/// 贪心折行（能断的地方里放得下的最远一处；一个词比整行还宽就按字硬断），放不下 maxHeight 的行不排
inline TextLayout layoutText(Canvas& ctx, const std::string& text, const Font& font, float maxWidth,
                             float maxHeight = 1e9f) {
    using namespace visit_art_detail;
    TextLayout layout;
    layout.lineHeight = ctx.measureText(text.empty() ? std::string(" ") : text, font).height;
    if (text.empty()) return layout;
    const std::vector<Grapheme> g = graphemes(text);
    const size_t n = g.size();
    const size_t maxLines =
        layout.lineHeight > 0 ? std::max<size_t>(1, static_cast<size_t>((maxHeight + 0.001f) / layout.lineHeight))
                              : n + 1;
    size_t start = 0;
    while (start < n && layout.lines.size() < maxLines) {
        size_t lineEnd = 0;
        bool hardBreak = false;
        // 能断的地方：每个允许的断点、换行符、末尾
        for (size_t end = start + 1; end <= n; ++end) {
            const bool newline = g[end - 1].first == '\n';
            const bool opportunity = end == n || newline || canBreakBefore(g, end);
            if (!opportunity) continue;
            if (lineWidth(ctx, g, start, end, font) <= maxWidth + 0.001f) {
                lineEnd = end;
                if (newline) {
                    hardBreak = true;
                    break;
                }
            } else {
                break;
            }
        }
        if (lineEnd == 0) {
            // 一个断点都放不下：按字硬断，至少放一个字
            lineEnd = start + 1;
            while (lineEnd < n && g[lineEnd].first != '\n' &&
                   lineWidth(ctx, g, start, lineEnd + 1, font) <= maxWidth + 0.001f) {
                ++lineEnd;
            }
        }
        size_t textEnd = lineEnd;
        if (hardBreak) --textEnd;
        layout.lines.push_back({joined(g, start, textEnd), lineWidth(ctx, g, start, textEnd, font)});
        start = lineEnd;
    }
    return layout;
}

/// NSAttributedString.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])：
/// 一行行往下画，放不进 rect 高度的行不画；居中对齐按每行自己的宽度居中
inline void drawTextLayout(Canvas& ctx, const TextLayout& layout, const Font& font, const Color& color, const Rect& rect,
                           TextAlignment alignment = TextAlignment::left) {
    for (size_t i = 0; i < layout.lines.size(); ++i) {
        const float top = rect.minY() + layout.lineHeight * static_cast<float>(i);
        if (layout.lineHeight * static_cast<float>(i + 1) > rect.height + 0.001f) break;
        const TextLine& line = layout.lines[i];
        const float x = alignment == TextAlignment::center ? rect.minX() + (rect.width - line.width) / 2 : rect.minX();
        ctx.drawText(line.text, font, color, Pt{x, top});
    }
}

// MARK: - 投影

/// ctx.setShadow(offset:blur:color:) 的参数（offset 和 blur 跟 CG 一样在「基础坐标」里：按视图的点算，不随 CTM 缩放旋转）
struct ShadowSpec {
    Size offset;
    float blur = 0;
    Color color;
};

namespace visit_art_detail {

/// CG 阴影在直边外侧的浓度（占阴影颜色 alpha 的比例），u = 离边的距离 / blur；u ≥ 1 时为 0。
/// 在 Mac 上实测的（CG 的模糊核在 blur 处截断，不是纯高斯）
inline float shadowEdgeProfile(float u) {
    static const float table[] = {0.5f,  0.447f, 0.408f, 0.365f, 0.329f, 0.294f, 0.259f, 0.224f, 0.192f, 0.165f, 0.137f,
                                  0.114f, 0.094f, 0.075f, 0.059f, 0.043f, 0.031f, 0.024f, 0.012f, 0.008f, 0.0f};
    if (u <= 0) return table[0];
    if (u >= 1) return 0;
    const float pos = u * 20;
    const int k = static_cast<int>(pos);
    const float t = pos - static_cast<float>(k);
    return table[k] + (table[k + 1] - table[k]) * t;
}

/// 把路径按 move 拆成一段段子路径
inline std::vector<Path> subpaths(const Path& path) {
    std::vector<Path> out;
    for (const Path::Segment& s : path.segments()) {
        if (s.op == Path::Op::Move || out.empty()) out.emplace_back();
        Path& p = out.back();
        switch (s.op) {
            case Path::Op::Move: p.move(s.p1); break;
            case Path::Op::Line: p.line(s.p1); break;
            case Path::Op::Quad: p.quad(s.p1, s.p2); break;
            case Path::Op::Cubic: p.curve(s.p1, s.p2, s.p3); break;
            case Path::Op::Close: p.close(); break;
        }
    }
    return out;
}

}  // namespace visit_art_detail

/// 带投影填一条路径：等于 Swift 里
///   ctx.setShadow(offset:blur:color:); ctx.setFillColor(fill); ctx.addPath(path); ctx.fillPath()
/// 画布没有阴影，近似成：阴影形状（路径挪到阴影位置）里面铺一层，外面按 CG 实测的衰减曲线一圈圈描边叠出来，再填路径本身。
/// viewCTM 是视图坐标系（draw 开头）的 CTM：CG 的阴影偏移和模糊不随 CTM 缩放旋转，要按视图的点算
inline void fillPathWithShadow(Canvas& ctx, const Path& path, const Color& fill, const ShadowSpec& shadow,
                               const Affine& viewCTM) {
    using namespace visit_art_detail;
    // 当前用户坐标 → 视图坐标
    Affine viewInverse;
    Affine local;
    Affine localInverse;
    const bool ok = viewCTM.inverted(viewInverse) && Affine::concat(ctx.ctm(), viewInverse).inverted(localInverse);
    const float shadowAlpha = shadow.color.a * fill.a;
    if (ok && shadowAlpha > 0) {
        local = Affine::concat(ctx.ctm(), viewInverse);
        // 偏移：按 app 里（窗口里的翻转视图）实际画出来的样子，offset.height 为正是往下（视图坐标 y 向下）
        const Pt viewOffset{shadow.offset.width, shadow.offset.height};
        const Pt userOffset{localInverse.a * viewOffset.x + localInverse.c * viewOffset.y,
                            localInverse.b * viewOffset.x + localInverse.d * viewOffset.y};
        const float scale = std::sqrt(std::fabs(local.determinant()));
        const float blur = shadow.blur / std::max(scale, 1e-6f);
        ctx.saveGState();
        ctx.translateBy(userOffset.x, userOffset.y);
        if (shadow.blur <= 0.01f) {
            ctx.setFillColor(shadow.color.withAlpha(shadowAlpha));
            ctx.addPath(path);
            ctx.fillPath();
        } else {
            // 形状里面：露出来的只有偏移方向那一窄条（大部分被路径本身盖住），取那一条中间的浓度
            const float offsetLength = hypotPt(viewOffset);
            const float inside = 1 - shadowEdgeProfile(offsetLength / 2 / shadow.blur);
            ctx.setFillColor(shadow.color.withAlpha(shadowAlpha * inside));
            ctx.addPath(path);
            ctx.fillPath();
            // 形状外面：只在每段子路径的外侧画（逐段 even-odd 裁剪求交 = 并集的外面）
            const Rect box = path.bounds();
            const float pad = blur * 2 + 4;
            const Rect outer{box.minX() - pad, box.minY() - pad, box.width + pad * 2, box.height + pad * 2};
            for (const Path& piece : subpaths(path)) {
                ctx.addRect(outer);
                ctx.addPath(piece);
                ctx.clip(FillRule::EvenOdd);
            }
            // 第 k 圈盖住离边 ≤ r_k 的地方；从外往里叠，叠出来的浓度 = 这一圈中点处的衰减值
            constexpr int kRings = 12;
            ctx.setLineJoin(LineJoin::Round);
            float outerTarget = 0;
            for (int k = kRings; k >= 1; --k) {
                const float target = shadowAlpha * shadowEdgeProfile((static_cast<float>(k) - 0.5f) / kRings);
                const float ringAlpha = 1 - (1 - target) / (1 - outerTarget);
                outerTarget = target;
                if (ringAlpha <= 0) continue;
                ctx.setStrokeColor(shadow.color.withAlpha(ringAlpha));
                ctx.setLineWidth(2 * blur * static_cast<float>(k) / kRings);
                ctx.addPath(path);
                ctx.strokePath();
            }
        }
        ctx.restoreGState();
    }
    ctx.setFillColor(fill);
    ctx.addPath(path);
    ctx.fillPath();
}

}  // namespace coolcat
