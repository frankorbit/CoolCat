#pragma once
// 画布接口的 CoreGraphics 实现：只在 Mac 上编，用来把 C++ 渲染器画出来的东西和 Swift 版逐像素对比。
// 颜色按 Swift 版 NSColor(calibratedRed:) 的色彩空间（Generic RGB）给，和 Swift 画出来的像素一致。
#include <ApplicationServices/ApplicationServices.h>
#include <CoreText/CoreText.h>
#include "../../windows/src/core/Canvas.hpp"

namespace coolcat {

class CGCanvas : public Canvas {
public:
    explicit CGCanvas(CGContextRef ctx, CFStringRef space = kCGColorSpaceGenericRGB) : ctx_(ctx) {
        space_ = CGColorSpaceCreateWithName(space);
    }

    ~CGCanvas() override {
        for (CGColorRef color : colors_) CGColorRelease(color);
        CGColorSpaceRelease(space_);
    }

    /// 串门带话的三种窗口（VisitBubbleArt / VisitNoteArt / VisitUrgentArt）按 NSAttributedString 的排版逐像素比时打开：
    /// 行高、基线按 AppKit 的取整规则算，而且只看请求的系统字体（中文落到 PingFang、emoji 落到 Apple Color Emoji 都不影响）。
    /// 在 Mac 上实测：draw(at:) 的基线 = 顶 + round(ascent)；size().height = round(ascent) + 下沉（字号 < 24 向上取整、否则四舍五入）
    void setAppKitTextMetrics(bool on) { appKitTextMetrics_ = on; }

    Size measureText(const std::string& utf8, const Font& font) override {
        CTLineRef line = makeLine(utf8, font, Color{});
        CGFloat ascent = 0, descent = 0, leading = 0;
        const double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
        CFRelease(line);
        if (appKitTextMetrics_) {
            const AppKitMetrics m = appKitMetrics(font);
            return {static_cast<float>(width), static_cast<float>(m.ascent + m.descent)};
        }
        // NSAttributedString.size() 的高度是向上取整的行高：照着取整，渲染器里按文字高度排版的东西才对得上
        return {static_cast<float>(width), static_cast<float>(std::ceil(ascent + descent + leading))};
    }

protected:
    void backendSave() override { CGContextSaveGState(ctx_); }
    void backendRestore() override { CGContextRestoreGState(ctx_); }
    void backendSetAntialias(bool on) override { CGContextSetShouldAntialias(ctx_, on); }

    void backendFill(const Path& devicePath, const Color& color, FillRule rule) override {
        CGContextSaveGState(ctx_);
        CGContextSetFillColorWithColor(ctx_, cgColor(color));
        addDevicePath(devicePath);
        if (rule == FillRule::EvenOdd) {
            CGContextEOFillPath(ctx_);
        } else {
            CGContextFillPath(ctx_);
        }
        CGContextRestoreGState(ctx_);
    }

    void backendStroke(const Path& devicePath, const Affine& ctm, const StrokeStyle& style,
                       const Color& color) override {
        Affine inverse;
        if (!ctm.inverted(inverse)) return;
        CGContextSaveGState(ctx_);
        CGContextConcatCTM(ctx_, toCG(ctm));
        CGContextSetStrokeColorWithColor(ctx_, cgColor(color));
        CGContextSetLineWidth(ctx_, style.width);
        CGContextSetLineCap(ctx_, style.cap == LineCap::Round    ? kCGLineCapRound
                                  : style.cap == LineCap::Square ? kCGLineCapSquare
                                                                 : kCGLineCapButt);
        CGContextSetLineJoin(ctx_, style.join == LineJoin::Round   ? kCGLineJoinRound
                                   : style.join == LineJoin::Bevel ? kCGLineJoinBevel
                                                                   : kCGLineJoinMiter);
        CGContextSetMiterLimit(ctx_, style.miterLimit);
        addDevicePath(devicePath.transformed(inverse));
        CGContextStrokePath(ctx_);
        CGContextRestoreGState(ctx_);
    }

    void backendClip(const Path& devicePath, FillRule rule) override {
        addDevicePath(devicePath);
        if (CGContextIsPathEmpty(ctx_)) {
            // 空路径裁剪 = 什么都画不出来
            CGContextClipToRect(ctx_, CGRectZero);
            return;
        }
        if (rule == FillRule::EvenOdd) {
            CGContextEOClip(ctx_);
        } else {
            CGContextClip(ctx_);
        }
    }

    void backendLinearGradient(const std::vector<GradientStop>& stops, Pt start, Pt end, GradientExtend extend,
                               const Affine& ctm) override {
        CGGradientRef gradient = makeGradient(stops);
        CGContextSaveGState(ctx_);
        CGContextConcatCTM(ctx_, toCG(ctm));
        CGContextDrawLinearGradient(ctx_, gradient, CGPointMake(start.x, start.y), CGPointMake(end.x, end.y),
                                    options(extend));
        CGContextRestoreGState(ctx_);
        CGGradientRelease(gradient);
    }

    void backendRadialGradient(const std::vector<GradientStop>& stops, Pt startCenter, float startRadius,
                               Pt endCenter, float endRadius, GradientExtend extend, const Affine& ctm) override {
        CGGradientRef gradient = makeGradient(stops);
        CGContextSaveGState(ctx_);
        CGContextConcatCTM(ctx_, toCG(ctm));
        CGContextDrawRadialGradient(ctx_, gradient, CGPointMake(startCenter.x, startCenter.y), startRadius,
                                    CGPointMake(endCenter.x, endCenter.y), endRadius, options(extend));
        CGContextRestoreGState(ctx_);
        CGGradientRelease(gradient);
    }

    void backendText(const std::string& utf8, const Font& font, const Color& color, Pt topLeft,
                     const Affine& ctm) override {
        CTLineRef line = makeLine(utf8, font, color);
        CGFloat ascent = 0, descent = 0, leading = 0;
        CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
        CGContextSaveGState(ctx_);
        CGContextConcatCTM(ctx_, toCG(ctm));
        // 翻转坐标里画字：文字矩阵上下翻一下，基线 = 左上角 + ascent
        CGContextSetTextMatrix(ctx_, CGAffineTransformMakeScale(1, -1));
        if (appKitTextMetrics_) ascent = appKitMetrics(font).ascent;
        CGContextSetTextPosition(ctx_, topLeft.x, topLeft.y + ascent);
        CTLineDraw(line, ctx_);
        CGContextRestoreGState(ctx_);
        CFRelease(line);
    }

    void backendBeginLayer(float alpha) override {
        // CG 在 end 时按开层那一刻的全局透明度合成整层
        CGContextSaveGState(ctx_);
        CGContextSetAlpha(ctx_, alpha);
        CGContextBeginTransparencyLayer(ctx_, nullptr);
    }

    void backendEndLayer(float) override {
        CGContextEndTransparencyLayer(ctx_);
        CGContextRestoreGState(ctx_);
    }

private:
    struct AppKitMetrics {
        double ascent;
        double descent;
    };

    /// 见 setAppKitTextMetrics：AppKit 取整后的 ascent / descent（只看请求的系统字体）
    AppKitMetrics appKitMetrics(const Font& font) const {
        CTFontRef base = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, font.size, nullptr);
        const double ascent = CTFontGetAscent(base);
        const double descent = CTFontGetDescent(base);
        CFRelease(base);
        return {std::round(ascent), font.size < 24 ? std::ceil(descent) : std::round(descent)};
    }

    static CGAffineTransform toCG(const Affine& t) { return CGAffineTransformMake(t.a, t.b, t.c, t.d, t.tx, t.ty); }

    static CGGradientDrawingOptions options(GradientExtend extend) {
        CGGradientDrawingOptions opts = 0;
        if (extend.beforeStart) opts |= kCGGradientDrawsBeforeStartLocation;
        if (extend.afterEnd) opts |= kCGGradientDrawsAfterEndLocation;
        return opts;
    }

    /// 画布销毁时统一释放（测试里画布活不了多久，不必逐个管）
    CGColorRef cgColor(const Color& c) {
        const CGFloat comps[4] = {c.r, c.g, c.b, c.a};
        CGColorRef color = CGColorCreate(space_, comps);
        colors_.push_back(color);
        return color;
    }

    CGGradientRef makeGradient(const std::vector<GradientStop>& stops) {
        std::vector<CGFloat> comps;
        std::vector<CGFloat> locations;
        for (const GradientStop& s : stops) {
            comps.insert(comps.end(), {s.color.r, s.color.g, s.color.b, s.color.a});
            locations.push_back(s.location);
        }
        return CGGradientCreateWithColorComponents(space_, comps.data(), locations.data(), stops.size());
    }

    /// 设备坐标的路径直接加给 CG（CG 这边的 CTM 是「基础」设备变换，Canvas 已经把用户坐标换算好了）
    void addDevicePath(const Path& path) {
        CGMutablePathRef p = makeCGPath(path);
        CGContextAddPath(ctx_, p);
        CGPathRelease(p);
    }

    static CGMutablePathRef makeCGPath(const Path& path) {
        CGMutablePathRef p = CGPathCreateMutable();
        for (const Path::Segment& s : path.segments()) {
            switch (s.op) {
                case Path::Op::Move: CGPathMoveToPoint(p, nullptr, s.p1.x, s.p1.y); break;
                case Path::Op::Line: CGPathAddLineToPoint(p, nullptr, s.p1.x, s.p1.y); break;
                case Path::Op::Quad: CGPathAddQuadCurveToPoint(p, nullptr, s.p1.x, s.p1.y, s.p2.x, s.p2.y); break;
                case Path::Op::Cubic:
                    CGPathAddCurveToPoint(p, nullptr, s.p1.x, s.p1.y, s.p2.x, s.p2.y, s.p3.x, s.p3.y);
                    break;
                case Path::Op::Close: CGPathCloseSubpath(p); break;
            }
        }
        for (const Path::StrokedPart& part : path.strokedParts()) {
            CGMutablePathRef source = makeCGPath(*part.source);
            const StrokeStyle& st = part.style;
            CGPathRef outline = CGPathCreateCopyByStrokingPath(
                source, nullptr, st.width,
                st.cap == LineCap::Round ? kCGLineCapRound : st.cap == LineCap::Square ? kCGLineCapSquare : kCGLineCapButt,
                st.join == LineJoin::Round ? kCGLineJoinRound : st.join == LineJoin::Bevel ? kCGLineJoinBevel : kCGLineJoinMiter,
                st.miterLimit);
            CGPathAddPath(p, nullptr, outline);
            CGPathRelease(outline);
            CGPathRelease(source);
        }
        return p;
    }

    CTLineRef makeLine(const std::string& utf8, const Font& font, const Color& color) {
        CFStringRef text = CFStringCreateWithBytes(nullptr, reinterpret_cast<const UInt8*>(utf8.data()),
                                                   static_cast<CFIndex>(utf8.size()), kCFStringEncodingUTF8, false);
        CTFontRef base = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, font.size, nullptr);
        // 按字重取系统字体（和 NSFont.systemFont(ofSize:weight:) 一致）
        CFNumberRef weight = CFNumberCreate(nullptr, kCFNumberFloatType, &font.weight);
        const void* traitKeys[] = {kCTFontWeightTrait};
        const void* traitValues[] = {weight};
        CFDictionaryRef traits = CFDictionaryCreate(nullptr, traitKeys, traitValues, 1,
                                                    &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        const void* attrKeys[] = {kCTFontTraitsAttribute};
        const void* attrValues[] = {traits};
        CFDictionaryRef attrs = CFDictionaryCreate(nullptr, attrKeys, attrValues, 1, &kCFTypeDictionaryKeyCallBacks,
                                                   &kCFTypeDictionaryValueCallBacks);
        CTFontDescriptorRef desc = CTFontDescriptorCreateWithAttributes(attrs);
        CTFontRef ctFont = CTFontCreateCopyWithAttributes(base, font.size, nullptr, desc);
        const void* keys[] = {kCTFontAttributeName, kCTForegroundColorAttributeName};
        const void* values[] = {ctFont, cgColor(color)};
        CFDictionaryRef lineAttrs = CFDictionaryCreate(nullptr, keys, values, 2, &kCFTypeDictionaryKeyCallBacks,
                                                       &kCFTypeDictionaryValueCallBacks);
        CFAttributedStringRef attributed = CFAttributedStringCreate(nullptr, text, lineAttrs);
        CTLineRef line = CTLineCreateWithAttributedString(attributed);
        CFRelease(attributed);
        CFRelease(lineAttrs);
        CFRelease(ctFont);
        CFRelease(desc);
        CFRelease(attrs);
        CFRelease(traits);
        CFRelease(weight);
        CFRelease(base);
        CFRelease(text);
        return line;
    }

    CGContextRef ctx_;
    CGColorSpaceRef space_ = nullptr;
    bool appKitTextMetrics_ = false;
    std::vector<CGColorRef> colors_;
};

}  // namespace coolcat
