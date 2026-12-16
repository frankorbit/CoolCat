#pragma once
// 画布：和 CGContext 一一对应的绘图接口，渲染器（从 Swift 逐函数翻译过来的）只跟它打交道。
// 语义照 CoreGraphics：
//   · 路径上的点在添加时就按当前变换（CTM）换算到设备坐标，之后再改变换不影响已添加的部分
//   · 描边时把「设备坐标的路径 + 描边那一刻的 CTM」交给后端，后端在 CTM 下描，线宽随变换缩放（非等比也一样）
//   · fill / stroke 之后当前路径清空；clip 和当前裁剪区求交，跟着 save / restore 存取
//   · setAlpha 是全局透明度，乘到所有颜色上
// 具体怎么画交给子类：Windows 用 GDI+（win/GdiplusCanvas.hpp），Mac 上做像素对比用 CoreGraphics（tests/windows-core）。
#include <string>
#include <vector>
#include "Color.hpp"
#include "Geometry.hpp"
#include "Path.hpp"

namespace coolcat {

enum class FillRule { NonZero, EvenOdd };

struct GradientStop {
    float location;
    Color color;
};

/// CGGradientDrawingOptions：渐变在起点之前 / 终点之后是否继续用两头的颜色铺
struct GradientExtend {
    bool beforeStart = false;
    bool afterEnd = false;
};

struct Font {
    float size = 12;
    /// 字重，和 NSFont.Weight 同一套数值：regular 0，medium 0.23，semibold 0.3，bold 0.4，heavy 0.56
    float weight = 0;
};

class Canvas {
public:
    virtual ~Canvas() = default;
    float globalAlpha() const { return state_.alpha; }
    virtual bool drawWebP(const unsigned char*, size_t, int, int, Rect) { return false; }

    // MARK: 状态

    void saveGState() {
        stack_.push_back(state_);
        backendSave();
    }

    void restoreGState() {
        if (stack_.empty()) return;
        state_ = stack_.back();
        stack_.pop_back();
        backendRestore();
    }

    void translateBy(float dx, float dy) { state_.ctm = state_.ctm.translated(dx, dy); }
    void scaleBy(float sx, float sy) { state_.ctm = state_.ctm.scaled(sx, sy); }
    void rotate(float radians) { state_.ctm = state_.ctm.rotated(radians); }
    void concatCTM(const Affine& t) { state_.ctm = Affine::concat(t, state_.ctm); }
    const Affine& ctm() const { return state_.ctm; }

    void setFillColor(const Color& c) { state_.fill = c; }
    void setStrokeColor(const Color& c) { state_.stroke = c; }
    void setLineWidth(float w) { state_.style.width = w; }
    void setLineCap(LineCap cap) { state_.style.cap = cap; }
    void setLineJoin(LineJoin join) { state_.style.join = join; }
    void setMiterLimit(float limit) { state_.style.miterLimit = limit; }
    void setAlpha(float alpha) { state_.alpha = alpha; }
    void setShouldAntialias(bool on) {
        state_.antialias = on;
        backendSetAntialias(on);
    }

    /// CGContextBeginTransparencyLayer：之后画的东西先画进一张全透明的层里，endTransparencyLayer 时整层按开层那一刻的
    /// 全局透明度合成回去（叠在一起的部分不会互相透出来）。层里面全局透明度从 1 开始，其余状态照旧
    void beginTransparencyLayer() {
        layerAlphas_.push_back(state_.alpha);
        stack_.push_back(state_);
        state_.alpha = 1;
        backendBeginLayer(layerAlphas_.back());
    }

    void endTransparencyLayer() {
        if (layerAlphas_.empty()) return;
        const float alpha = layerAlphas_.back();
        layerAlphas_.pop_back();
        backendEndLayer(alpha);
        if (!stack_.empty()) {
            state_ = stack_.back();
            stack_.pop_back();
        }
    }

    // MARK: 当前路径（点按 CTM 换算后存进去）

    void beginPath() { path_.clear(); }
    void move(Pt p) { path_.move(state_.ctm.apply(p)); }
    void addLine(Pt p) { path_.line(state_.ctm.apply(p)); }
    /// 参数顺序和 Swift 一样：终点在前（ctx.addQuadCurve(to:control:)）
    void addQuadCurve(Pt to, Pt control) { path_.quad(state_.ctm.apply(control), state_.ctm.apply(to)); }
    /// ctx.addCurve(to:control1:control2:)
    void addCurve(Pt to, Pt control1, Pt control2) {
        path_.curve(state_.ctm.apply(control1), state_.ctm.apply(control2), state_.ctm.apply(to));
    }
    void closePath() { path_.close(); }
    void addLines(const std::vector<Pt>& points) {
        Path p;
        p.lines(points);
        addPath(p);
    }
    void addRect(const Rect& r) {
        Path p;
        p.rect(r);
        addPath(p);
    }
    void addEllipse(const Rect& r) {
        Path p;
        p.ellipse(r);
        addPath(p);
    }
    /// CGContextAddArc：圆弧在用户坐标里算好，再整体按 CTM 换算
    void addArc(Pt center, float radius, float startAngle, float endAngle, bool clockwise) {
        Affine inverse;
        Path p;
        if (path_.hasCurrentPoint() && state_.ctm.inverted(inverse)) p.move(inverse.apply(path_.currentPoint()));
        p.arc(center, radius, startAngle, endAngle, clockwise);
        appendContinuing(p);
    }
    void addPath(const Path& p) { path_.append(p, state_.ctm); }
    bool isPathEmpty() const { return path_.empty(); }

    // MARK: 画

    void fillPath(FillRule rule = FillRule::NonZero) {
        if (!path_.empty()) backendFill(path_, applyAlpha(state_.fill), rule);
        path_.clear();
    }

    void strokePath() {
        if (!path_.empty()) backendStroke(path_, state_.ctm, state_.style, applyAlpha(state_.stroke));
        path_.clear();
    }

    /// CGContextFillRect / CGContextFillEllipseInRect / StrokeEllipse：不碰当前路径
    void fill(const Rect& r) { fillShape([&](Path& p) { p.rect(r); }); }
    void fillEllipse(const Rect& r) { fillShape([&](Path& p) { p.ellipse(r); }); }
    void strokeEllipse(const Rect& r) {
        Path p;
        p.ellipse(r);
        backendStroke(p.transformed(state_.ctm), state_.ctm, state_.style, applyAlpha(state_.stroke));
    }
    void stroke(const Rect& r) {
        Path p;
        p.rect(r);
        backendStroke(p.transformed(state_.ctm), state_.ctm, state_.style, applyAlpha(state_.stroke));
    }

    void clip(FillRule rule = FillRule::NonZero) {
        backendClip(path_, rule);
        path_.clear();
    }

    void clipTo(const Rect& r) {
        Path p;
        p.rect(r);
        backendClip(p.transformed(state_.ctm), FillRule::NonZero);
    }

    /// CGContextDrawLinearGradient：start / end 是用户坐标，铺满当前裁剪区
    void drawLinearGradient(const std::vector<GradientStop>& stops, Pt start, Pt end, GradientExtend extend = {}) {
        backendLinearGradient(withAlpha(stops), start, end, extend, state_.ctm);
    }

    /// CGContextDrawRadialGradient
    void drawRadialGradient(const std::vector<GradientStop>& stops, Pt startCenter, float startRadius, Pt endCenter,
                            float endRadius, GradientExtend extend = {}) {
        backendRadialGradient(withAlpha(stops), startCenter, startRadius, endCenter, endRadius, extend, state_.ctm);
    }

    /// NSAttributedString.draw(at:)：topLeft 是文字框左上角（翻转坐标）
    void drawText(const std::string& utf8, const Font& font, const Color& color, Pt topLeft) {
        backendText(utf8, font, applyAlpha(color), topLeft, state_.ctm);
    }

    /// NSAttributedString.size()
    virtual Size measureText(const std::string& utf8, const Font& font) = 0;

protected:
    // 子类实现：路径都是设备坐标
    virtual void backendSave() = 0;
    virtual void backendRestore() = 0;
    virtual void backendSetAntialias(bool on) = 0;
    virtual void backendFill(const Path& devicePath, const Color& color, FillRule rule) = 0;
    /// 在 ctm 下描边：后端要把设备坐标的路径按 ctm 的逆换回用户坐标，再在 ctm 下按 style.width 描
    virtual void backendStroke(const Path& devicePath, const Affine& ctm, const StrokeStyle& style,
                               const Color& color) = 0;
    virtual void backendClip(const Path& devicePath, FillRule rule) = 0;
    virtual void backendLinearGradient(const std::vector<GradientStop>& stops, Pt start, Pt end,
                                       GradientExtend extend, const Affine& ctm) = 0;
    virtual void backendRadialGradient(const std::vector<GradientStop>& stops, Pt startCenter, float startRadius,
                                       Pt endCenter, float endRadius, GradientExtend extend, const Affine& ctm) = 0;
    virtual void backendText(const std::string& utf8, const Font& font, const Color& color, Pt topLeft,
                             const Affine& ctm) = 0;
    /// 开一张透明层（之后的绘制都进这张层）；结束时按 alpha 合成回上一层
    virtual void backendBeginLayer(float alpha) = 0;
    virtual void backendEndLayer(float alpha) = 0;

    float alpha() const { return state_.alpha; }

private:
    struct State {
        Affine ctm;
        Color fill = {0, 0, 0, 1};
        Color stroke = {0, 0, 0, 1};
        StrokeStyle style;
        float alpha = 1;
        bool antialias = true;
    };

    Color applyAlpha(const Color& c) const { return c.withAlpha(c.a * state_.alpha); }

    std::vector<GradientStop> withAlpha(const std::vector<GradientStop>& stops) const {
        std::vector<GradientStop> out = stops;
        for (GradientStop& s : out) s.color = applyAlpha(s.color);
        return out;
    }

    template <typename Build>
    void fillShape(Build build) {
        Path p;
        build(p);
        backendFill(p.transformed(state_.ctm), applyAlpha(state_.fill), FillRule::NonZero);
    }

    /// 圆弧的第一段（连到弧起点的线）接在当前子路径上，不另起 move
    void appendContinuing(const Path& userPath) {
        bool skipFirstMove = path_.hasCurrentPoint();
        for (const Path::Segment& s : userPath.segments()) {
            const Affine& t = state_.ctm;
            switch (s.op) {
                case Path::Op::Move:
                    if (skipFirstMove) {
                        skipFirstMove = false;
                    } else {
                        path_.move(t.apply(s.p1));
                    }
                    break;
                case Path::Op::Line: path_.line(t.apply(s.p1)); break;
                case Path::Op::Quad: path_.quad(t.apply(s.p1), t.apply(s.p2)); break;
                case Path::Op::Cubic: path_.curve(t.apply(s.p1), t.apply(s.p2), t.apply(s.p3)); break;
                case Path::Op::Close: path_.close(); break;
            }
        }
    }

    State state_;
    std::vector<State> stack_;
    std::vector<float> layerAlphas_;
    Path path_;
};

}  // namespace coolcat
