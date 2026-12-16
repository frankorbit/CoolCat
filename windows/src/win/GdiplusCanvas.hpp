#pragma once
// 画布接口的 GDI+ 实现（Windows 上真正画猫用的）。和 CoreGraphics 不一样的地方都在这里补齐：
//   · 二次贝塞尔：GDI+ 只有三次，换算成等价的三次
//   · 描边：把设备坐标的路径按 CTM 的逆换回用户坐标，再把世界变换设成 CTM 去描（GDI+ 的画笔宽度也随世界变换缩放）
//   · 线性渐变：GDI+ 超出两端是平铺重复，这里把渐变拉长到整块要画的区域、两头补上端点颜色，模拟 CG 的「延伸 / 不延伸」
//   · 放射渐变：用 PathGradientBrush（圆心 → 边界）近似 CG 的双圆渐变，CoolCat 里用到的都是「起始半径 0」的情况
//   · 文字：GDI+ 没有字体回退，中文用「Microsoft YaHei UI」；图标取内嵌的纸艺 PNG
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <algorithm>
#include <cmath>
#include <memory>
#include <string>
#include <vector>
#include "PaperIcons.hpp"
#ifdef COOLCAT_WEBP
#include "../core/WebPFrames.hpp"
#endif
#include "../core/Canvas.hpp"

namespace coolcat {

class GdiplusCanvas final : public Canvas {
public:
    /// graphics 当前的世界变换当作「设备坐标」（比如按 DPI 缩放过），画布在它上面叠用户变换
    explicit GdiplusCanvas(Gdiplus::Graphics& graphics) : root_(graphics), g_(&graphics) {
        g_->GetTransform(&base_);
        g_->SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        g_->SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
        g_->SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    }

    ~GdiplusCanvas() override {
        // 没配对关上的透明层：照样合成回去
        while (!layers_.empty()) backendEndLayer(1);
        // 画完把世界变换还给调用方
        g_->SetTransform(&base_);
    }

#ifdef COOLCAT_WEBP
    bool drawWebP(const unsigned char* data, size_t len, int w, int h, Rect dest) override {
        auto pixels=animation::decode(data,len,w,h);
        if(!pixels) return false;
        Gdiplus::Bitmap image(w,h,4*w,PixelFormat32bppARGB,pixels);
        const auto saved=g_->Save();
        useTransform(ctm());
        g_->SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBilinear);
        const float opacity=std::clamp(globalAlpha(),0.f,1.f);
        Gdiplus::ColorMatrix m={{{1,0,0,0,0},{0,1,0,0,0},{0,0,1,0,0},{0,0,0,opacity,0},{0,0,0,0,1}}};
        Gdiplus::ImageAttributes attr;
        attr.SetColorMatrix(&m);
        const auto status=g_->DrawImage(&image,Gdiplus::RectF(dest.x,dest.y,dest.width,dest.height),
            0.f,0.f,float(w),float(h),Gdiplus::UnitPixel,&attr);
        g_->Restore(saved);
        return status==Gdiplus::Ok;
    }
#endif
    Size measureText(const std::string& utf8, const Font& font) override {
        std::wstring text = widen(utf8);
        for (auto mark = paper::next(text); mark.image; mark = paper::next(text, mark.start+1))
            text.replace(mark.start, mark.count, 1, L'\u3000');
        std::unique_ptr<Gdiplus::Font> gdiFont = makeFont(font);
        Gdiplus::RectF box;
        g_->MeasureString(text.c_str(), static_cast<INT>(text.size()), gdiFont.get(), Gdiplus::PointF(0, 0),
                         Gdiplus::StringFormat::GenericTypographic(), &box);
        return {box.Width, box.Height};
    }

protected:
    void backendSave() override { states_.push_back(g_->Save()); }

    void backendRestore() override {
        if (states_.empty()) return;
        g_->Restore(states_.back());
        states_.pop_back();
    }

    void backendSetAntialias(bool on) override {
        g_->SetSmoothingMode(on ? Gdiplus::SmoothingModeAntiAlias : Gdiplus::SmoothingModeNone);
    }

    void backendFill(const Path& devicePath, const Color& color, FillRule rule) override {
        useTransform(Affine::identity());
        Gdiplus::GraphicsPath path(rule == FillRule::EvenOdd ? Gdiplus::FillModeAlternate : Gdiplus::FillModeWinding);
        addToGdiPath(path, devicePath);
        Gdiplus::SolidBrush brush(toGdi(color));
        g_->FillPath(&brush, &path);
    }

    void backendStroke(const Path& devicePath, const Affine& ctm, const StrokeStyle& style,
                       const Color& color) override {
        Affine inverse;
        // 缩成一条线的变换下描不出东西（CG 也一样）
        if (!ctm.inverted(inverse)) return;
        useTransform(ctm);
        Gdiplus::GraphicsPath path(Gdiplus::FillModeWinding);
        addToGdiPath(path, devicePath.transformed(inverse));
        std::unique_ptr<Gdiplus::Pen> pen = makePen(style, color);
        g_->DrawPath(pen.get(), &path);
    }

    void backendClip(const Path& devicePath, FillRule rule) override {
        useTransform(Affine::identity());
        if (devicePath.empty()) {
            g_->SetClip(Gdiplus::RectF(0, 0, 0, 0), Gdiplus::CombineModeIntersect);
            return;
        }
        Gdiplus::GraphicsPath path(rule == FillRule::EvenOdd ? Gdiplus::FillModeAlternate : Gdiplus::FillModeWinding);
        addToGdiPath(path, devicePath);
        g_->SetClip(&path, Gdiplus::CombineModeIntersect);
    }

    void backendLinearGradient(const std::vector<GradientStop>& stops, Pt start, Pt end, GradientExtend extend,
                               const Affine& ctm) override {
        if (stops.empty()) return;
        useTransform(ctm);
        const Pt axis = end - start;
        const float length = hypotPt(axis);
        if (length < 1e-4f) return;
        const Pt u = axis * (1 / length);
        const Pt n = {-u.y, u.x};
        // 要铺满的范围：当前裁剪区（用户坐标）的对角线够长
        Gdiplus::RectF clip;
        g_->GetVisibleClipBounds(&clip);
        const float reach = std::hypot(clip.Width, clip.Height) + length +
                            std::hypot(clip.X + clip.Width / 2 - start.x, clip.Y + clip.Height / 2 - start.y);
        const float t0 = extend.beforeStart ? -reach / length : 0.0f;
        const float t1 = extend.afterEnd ? 1.0f + reach / length : 1.0f;
        const Pt from = start + axis * t0;
        const Pt to = start + axis * t1;
        // 渐变方向上 [t0, t1] 那一段、横向够宽的一条带子
        Gdiplus::PointF band[4] = {
            {from.x + n.x * reach, from.y + n.y * reach}, {to.x + n.x * reach, to.y + n.y * reach},
            {to.x - n.x * reach, to.y - n.y * reach}, {from.x - n.x * reach, from.y - n.y * reach}};
        std::vector<Gdiplus::Color> colors;
        std::vector<Gdiplus::REAL> positions;
        remapStops(stops, t0, t1, colors, positions);
        Gdiplus::LinearGradientBrush brush(Gdiplus::PointF(from.x, from.y), Gdiplus::PointF(to.x, to.y),
                                           colors.front(), colors.back());
        brush.SetInterpolationColors(colors.data(), positions.data(), static_cast<INT>(colors.size()));
        // 两头已经补了颜色，翻转平铺只是防止边缘一像素的接缝
        brush.SetWrapMode(Gdiplus::WrapModeTileFlipXY);
        g_->FillPolygon(&brush, band, 4);
    }

    void backendRadialGradient(const std::vector<GradientStop>& stops, Pt startCenter, float startRadius,
                               Pt endCenter, float endRadius, GradientExtend extend, const Affine& ctm) override {
        if (stops.empty() || endRadius <= 0) return;
        useTransform(ctm);
        Gdiplus::GraphicsPath circle;
        circle.AddEllipse(endCenter.x - endRadius, endCenter.y - endRadius, endRadius * 2, endRadius * 2);
        // PathGradientBrush 的位置从边界（0）数到圆心（1），和 CG 的方向相反；起始半径按比例挤进去
        const float inner = std::min(1.0f, std::max(0.0f, startRadius / endRadius));
        std::vector<GradientStop> mapped;
        for (auto it = stops.rbegin(); it != stops.rend(); ++it) {
            const float loc = inner + it->location * (1 - inner);
            mapped.push_back({1 - loc, it->color});
        }
        std::vector<Gdiplus::Color> colors;
        std::vector<Gdiplus::REAL> positions;
        remapStops(mapped, 0, 1, colors, positions);
        Gdiplus::PathGradientBrush brush(&circle);
        brush.SetCenterPoint(Gdiplus::PointF(startCenter.x, startCenter.y));
        brush.SetInterpolationColors(colors.data(), positions.data(), static_cast<INT>(colors.size()));
        g_->FillPath(&brush, &circle);
        if (extend.afterEnd) {
            // 圆外面铺最后一个颜色（裁剪区里）
            Gdiplus::RectF clip;
            g_->GetVisibleClipBounds(&clip);
            Gdiplus::GraphicsPath outside(Gdiplus::FillModeAlternate);
            outside.AddRectangle(clip);
            outside.AddEllipse(endCenter.x - endRadius, endCenter.y - endRadius, endRadius * 2, endRadius * 2);
            Gdiplus::SolidBrush last(toGdi(stops.back().color));
            g_->FillPath(&last, &outside);
        }
    }

    void backendText(const std::string& utf8, const Font& font, const Color& color, Pt topLeft,
                     const Affine& ctm) override {
        useTransform(ctm);
        const std::wstring text = widen(utf8);
        std::unique_ptr<Gdiplus::Font> gdiFont = makeFont(font);
        Gdiplus::SolidBrush brush(toGdi(color));
        const auto* format = Gdiplus::StringFormat::GenericTypographic();
        size_t start = 0;
        auto drawRun = [&](size_t end) {
            if (start == end) return;
            const int n = static_cast<int>(end - start);
            const Gdiplus::PointF origin(topLeft.x, topLeft.y);
            g_->DrawString(text.data() + start, n, gdiFont.get(), origin, format, &brush);
            if (end != text.size()) {
                Gdiplus::RectF box;
                Gdiplus::StringFormat measure(format);
                measure.SetFormatFlags(measure.GetFormatFlags() | Gdiplus::StringFormatFlagsMeasureTrailingSpaces);
                g_->MeasureString(text.data() + start, n, gdiFont.get(), origin, &measure, &box);
                topLeft.x += box.Width;
            }
        };
        for (auto mark = paper::next(text); mark.image; mark = paper::next(text, start)) {
            drawRun(mark.start);
            paper::paint(*g_, mark.image, topLeft.x, topLeft.y + font.size * 0.1f, font.size, color.a);
            topLeft.x += font.size;
            start = mark.start + mark.count;
        }
        drawRun(text.size());
    }

    // 透明层：开一张和目标一样大的离屏位图（ARGB，全透明），之后都画进去；结束时整张按 alpha 合成回上一层。
    // 离屏位图的世界变换、裁剪和质量设置照搬上一层，画出来的位置和直接画一样
    void backendBeginLayer(float) override {
        Layer layer;
        layer.previous = g_;
        layer.previousStates = std::move(states_);
        states_.clear();
        // 和最外层目标一样大的离屏位图（设备像素），裁剪区照搬上一层的（换成设备坐标）
        const Gdiplus::Size size = targetPixelSize();
        layer.bitmap = std::make_unique<Gdiplus::Bitmap>(size.Width, size.Height, PixelFormat32bppPARGB);
        layer.graphics = std::make_unique<Gdiplus::Graphics>(layer.bitmap.get());
        layer.graphics->SetSmoothingMode(g_->GetSmoothingMode());
        layer.graphics->SetPixelOffsetMode(g_->GetPixelOffsetMode());
        layer.graphics->SetTextRenderingHint(g_->GetTextRenderingHint());
        layer.graphics->Clear(Gdiplus::Color(0, 0, 0, 0));
        Gdiplus::Region clip;
        g_->ResetTransform();
        g_->GetClip(&clip);
        layer.graphics->SetClip(&clip);
        layers_.push_back(std::move(layer));
        g_ = layers_.back().graphics.get();
    }

    void backendEndLayer(float alpha) override {
        if (layers_.empty()) return;
        Layer layer = std::move(layers_.back());
        layers_.pop_back();
        g_ = layer.previous;
        states_ = std::move(layer.previousStates);
        // 整张位图按 alpha 合成到上一层（设备像素对齐，不再走世界变换）
        g_->ResetTransform();
        Gdiplus::ColorMatrix matrix = {{{1, 0, 0, 0, 0}, {0, 1, 0, 0, 0}, {0, 0, 1, 0, 0},
                                        {0, 0, 0, std::min(1.0f, std::max(0.0f, alpha)), 0}, {0, 0, 0, 0, 1}}};
        Gdiplus::ImageAttributes attributes;
        attributes.SetColorMatrix(&matrix);
        const INT width = static_cast<INT>(layer.bitmap->GetWidth());
        const INT height = static_cast<INT>(layer.bitmap->GetHeight());
        g_->DrawImage(layer.bitmap.get(), Gdiplus::Rect(0, 0, width, height), 0, 0, width, height, Gdiplus::UnitPixel,
                      &attributes);
    }

private:
    struct Layer {
        Gdiplus::Graphics* previous = nullptr;
        std::vector<Gdiplus::GraphicsState> previousStates;
        std::unique_ptr<Gdiplus::Bitmap> bitmap;
        std::unique_ptr<Gdiplus::Graphics> graphics;
    };

    /// 最外层目标的像素大小：没有裁剪、单位矩阵时，可见范围就是整张目标位图
    Gdiplus::Size targetPixelSize() const {
        Gdiplus::Matrix saved;
        root_.GetTransform(&saved);
        Gdiplus::Region savedClip;
        root_.GetClip(&savedClip);
        root_.ResetTransform();
        root_.ResetClip();
        Gdiplus::RectF r;
        root_.GetVisibleClipBounds(&r);
        root_.SetClip(&savedClip);
        root_.SetTransform(&saved);
        return Gdiplus::Size(std::max(1, static_cast<INT>(std::ceil(r.X + r.Width))),
                             std::max(1, static_cast<INT>(std::ceil(r.Y + r.Height))));
    }

private:
    static BYTE channel(float v) { return static_cast<BYTE>(std::lround(std::min(1.0f, std::max(0.0f, v)) * 255)); }

    static Gdiplus::Color toGdi(const Color& c) {
        return Gdiplus::Color(channel(c.a), channel(c.r), channel(c.g), channel(c.b));
    }

    static std::wstring widen(const std::string& utf8) {
        if (utf8.empty()) return {};
        const int count = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
        std::wstring out(static_cast<size_t>(count), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), &out[0], count);
        return out;
    }

    /// 世界变换 = 用户变换 ∘ 基础变换（先用户、后基础）
    void useTransform(const Affine& user) {
        Gdiplus::Matrix m(user.a, user.b, user.c, user.d, user.tx, user.ty);
        m.Multiply(&base_, Gdiplus::MatrixOrderAppend);
        g_->SetTransform(&m);
    }

    static void addToGdiPath(Gdiplus::GraphicsPath& out, const Path& path) {
        Pt current;
        for (const Path::Segment& s : path.segments()) {
            switch (s.op) {
                case Path::Op::Move:
                    out.StartFigure();
                    current = s.p1;
                    break;
                case Path::Op::Line:
                    out.AddLine(current.x, current.y, s.p1.x, s.p1.y);
                    current = s.p1;
                    break;
                case Path::Op::Quad: {
                    // 二次 → 三次：控制点各往端点方向收 1/3
                    const Pt c1 = current + (s.p1 - current) * (2.0f / 3.0f);
                    const Pt c2 = s.p2 + (s.p1 - s.p2) * (2.0f / 3.0f);
                    out.AddBezier(current.x, current.y, c1.x, c1.y, c2.x, c2.y, s.p2.x, s.p2.y);
                    current = s.p2;
                    break;
                }
                case Path::Op::Cubic:
                    out.AddBezier(current.x, current.y, s.p1.x, s.p1.y, s.p2.x, s.p2.y, s.p3.x, s.p3.y);
                    current = s.p3;
                    break;
                case Path::Op::Close: out.CloseFigure(); break;
            }
        }
        for (const Path::StrokedPart& part : path.strokedParts()) {
            Gdiplus::GraphicsPath source(Gdiplus::FillModeWinding);
            addToGdiPath(source, *part.source);
            std::unique_ptr<Gdiplus::Pen> pen = makePen(part.style, Color{});
            source.Widen(pen.get());
            out.AddPath(&source, FALSE);
        }
    }

    static std::unique_ptr<Gdiplus::Pen> makePen(const StrokeStyle& style, const Color& color) {
        auto pen = std::make_unique<Gdiplus::Pen>(toGdi(color), style.width);
        const Gdiplus::LineCap cap = style.cap == LineCap::Round    ? Gdiplus::LineCapRound
                                     : style.cap == LineCap::Square ? Gdiplus::LineCapSquare
                                                                    : Gdiplus::LineCapFlat;
        pen->SetLineCap(cap, cap, cap == Gdiplus::LineCapRound ? Gdiplus::DashCapRound : Gdiplus::DashCapFlat);
        pen->SetLineJoin(style.join == LineJoin::Round   ? Gdiplus::LineJoinRound
                         : style.join == LineJoin::Bevel ? Gdiplus::LineJoinBevel
                                                         : Gdiplus::LineJoinMiterClipped);
        pen->SetMiterLimit(style.miterLimit);
        return pen;
    }

    static std::unique_ptr<Gdiplus::Font> makeFont(const Font& font) {
        // 半粗及以上用粗体（GDI+ 只有常规 / 粗两档）
        const INT styleFlags = font.weight >= 0.3f ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular;
        return std::make_unique<Gdiplus::Font>(L"Microsoft YaHei UI", font.size, styleFlags, Gdiplus::UnitPixel);
    }

    /// 把 [t0, t1] 区间外的部分补成两端颜色，位置换算到 [0, 1]（GDI+ 要求首尾正好是 0 和 1）
    static void remapStops(const std::vector<GradientStop>& stops, float t0, float t1,
                           std::vector<Gdiplus::Color>& colors, std::vector<Gdiplus::REAL>& positions) {
        std::vector<GradientStop> sorted = stops;
        std::sort(sorted.begin(), sorted.end(),
                  [](const GradientStop& a, const GradientStop& b) { return a.location < b.location; });
        const float span = std::max(1e-6f, t1 - t0);
        colors.push_back(toGdi(sorted.front().color));
        positions.push_back(0);
        for (const GradientStop& s : sorted) {
            const float p = std::min(1.0f, std::max(0.0f, (s.location - t0) / span));
            if (p <= positions.back()) continue;
            colors.push_back(toGdi(s.color));
            positions.push_back(p);
        }
        if (positions.back() < 1) {
            colors.push_back(toGdi(sorted.back().color));
            positions.push_back(1);
        }
    }

    Gdiplus::Graphics& root_;
    /// 正在画的那一层（平时就是 root_，开透明层时是离屏位图的）
    Gdiplus::Graphics* g_;
    Gdiplus::Matrix base_;
    std::vector<Gdiplus::GraphicsState> states_;
    std::vector<Layer> layers_;
};

}  // namespace coolcat
