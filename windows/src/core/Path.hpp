#pragma once
// 路径：跟 CGMutablePath 一样的用法（move / line / quad / curve / arc / ellipse / 圆角矩形 / close）。
// 圆弧、椭圆、圆角矩形都在这里换算成三次贝塞尔，GDI+ 和 CoreGraphics 两边拿到的是同一组曲线。
#include <cmath>
#include <memory>
#include <vector>
#include "Geometry.hpp"

namespace coolcat {

enum class LineCap { Butt, Round, Square };
enum class LineJoin { Miter, Round, Bevel };

struct StrokeStyle {
    float width = 1;
    LineCap cap = LineCap::Butt;
    LineJoin join = LineJoin::Miter;
    float miterLimit = 10;
};

class Path {
public:
    enum class Op { Move, Line, Quad, Cubic, Close };

    struct Segment {
        Op op;
        Pt p1;  // Move/Line 的终点；Quad/Cubic 的第一个控制点
        Pt p2;  // Quad 的终点；Cubic 的第二个控制点
        Pt p3;  // Cubic 的终点
    };

    /// 一段描边轮廓（CGPath.copy(strokingWithWidth:)）：由各端把 source 按 style 加宽成填充区域
    struct StrokedPart {
        std::shared_ptr<Path> source;
        StrokeStyle style;
    };

    const std::vector<Segment>& segments() const { return segments_; }
    const std::vector<StrokedPart>& strokedParts() const { return stroked_; }
    bool empty() const { return segments_.empty() && stroked_.empty(); }
    bool hasCurrentPoint() const { return hasCurrent_; }
    Pt currentPoint() const { return current_; }

    void clear() {
        segments_.clear();
        stroked_.clear();
        hasCurrent_ = false;
    }

    void move(Pt p) {
        segments_.push_back({Op::Move, p, {}, {}});
        current_ = p;
        start_ = p;
        hasCurrent_ = true;
    }

    void line(Pt p) {
        if (!hasCurrent_) {
            move(p);
            return;
        }
        segments_.push_back({Op::Line, p, {}, {}});
        current_ = p;
    }

    void quad(Pt control, Pt end) {
        if (!hasCurrent_) move(control);
        segments_.push_back({Op::Quad, control, end, {}});
        current_ = end;
    }

    void curve(Pt c1, Pt c2, Pt end) {
        if (!hasCurrent_) move(c1);
        segments_.push_back({Op::Cubic, c1, c2, end});
        current_ = end;
    }

    void close() {
        if (!hasCurrent_) return;
        segments_.push_back({Op::Close, {}, {}, {}});
        current_ = start_;
    }

    /// CGPathAddLines：先 move 到第一个点，再连线
    void lines(const std::vector<Pt>& points) {
        if (points.empty()) return;
        move(points.front());
        for (size_t i = 1; i < points.size(); ++i) line(points[i]);
    }

    /// CGPathAddRect：左上 → 右上 → 右下 → 左下 → 合上
    void rect(const Rect& r) {
        move({r.minX(), r.minY()});
        line({r.maxX(), r.minY()});
        line({r.maxX(), r.maxY()});
        line({r.minX(), r.maxY()});
        close();
    }

    /// CGPathAddEllipseInRect：从 (maxX, midY) 起，按角度增大的方向画一圈，四段贝塞尔
    void ellipse(const Rect& r) {
        const float rx = r.width / 2;
        const float ry = r.height / 2;
        const float cx = r.midX();
        const float cy = r.midY();
        const float kx = rx * kKappa;
        const float ky = ry * kKappa;
        move({cx + rx, cy});
        curve({cx + rx, cy + ky}, {cx + kx, cy + ry}, {cx, cy + ry});
        curve({cx - kx, cy + ry}, {cx - rx, cy + ky}, {cx - rx, cy});
        curve({cx - rx, cy - ky}, {cx - kx, cy - ry}, {cx, cy - ry});
        curve({cx + kx, cy - ry}, {cx + rx, cy - ky}, {cx + rx, cy});
        close();
    }

    /// CGPath(roundedRect:cornerWidth:cornerHeight:)：圆角半径超过一半时按一半算
    void roundedRect(const Rect& r, float cornerWidth, float cornerHeight) {
        const float cw = std::min(std::max(cornerWidth, 0.0f), r.width / 2);
        const float ch = std::min(std::max(cornerHeight, 0.0f), r.height / 2);
        if (cw <= 0 || ch <= 0) {
            rect(r);
            return;
        }
        const float kx = cw * kKappa;
        const float ky = ch * kKappa;
        move({r.maxX(), r.minY() + ch});
        line({r.maxX(), r.maxY() - ch});
        curve({r.maxX(), r.maxY() - ch + ky}, {r.maxX() - cw + kx, r.maxY()}, {r.maxX() - cw, r.maxY()});
        line({r.minX() + cw, r.maxY()});
        curve({r.minX() + cw - kx, r.maxY()}, {r.minX(), r.maxY() - ch + ky}, {r.minX(), r.maxY() - ch});
        line({r.minX(), r.minY() + ch});
        curve({r.minX(), r.minY() + ch - ky}, {r.minX() + cw - kx, r.minY()}, {r.minX() + cw, r.minY()});
        line({r.maxX() - cw, r.minY()});
        curve({r.maxX() - cw + kx, r.minY()}, {r.maxX(), r.minY() + ch - ky}, {r.maxX(), r.minY() + ch});
        close();
    }

    /// CGPathAddArc：clockwise = false 时角度从 start 增大到 end（不够就加一圈）；有当前点时先连一条线到弧的起点
    void arc(Pt center, float radius, float startAngle, float endAngle, bool clockwise) {
        float sweep = endAngle - startAngle;
        const float full = 2 * kPi;
        if (!clockwise) {
            while (sweep < 0) sweep += full;
            if (sweep > full) sweep = full;
        } else {
            while (sweep > 0) sweep -= full;
            if (sweep < -full) sweep = -full;
        }
        const Pt startPoint = {center.x + radius * std::cos(startAngle), center.y + radius * std::sin(startAngle)};
        if (hasCurrent_) {
            line(startPoint);
        } else {
            move(startPoint);
        }
        appendArcCurves(center, radius, startAngle, sweep);
    }

    /// CGPathAddArcToPoint：从当前点朝 tangent1End 走，用半径 radius 的圆弧拐向 tangent2End
    void arcTo(Pt tangent1End, Pt tangent2End, float radius) {
        if (!hasCurrent_) {
            move(tangent1End);
            return;
        }
        const Pt p0 = current_;
        const Pt v1 = p0 - tangent1End;
        const Pt v2 = tangent2End - tangent1End;
        const float len1 = hypotPt(v1);
        const float len2 = hypotPt(v2);
        if (len1 < 1e-6f || len2 < 1e-6f || radius <= 0) {
            line(tangent1End);
            return;
        }
        const Pt u1 = v1 * (1 / len1);
        const Pt u2 = v2 * (1 / len2);
        const float cosTheta = std::max(-1.0f, std::min(1.0f, u1.x * u2.x + u1.y * u2.y));
        const float theta = std::acos(cosTheta);
        if (theta < 1e-4f || std::fabs(theta - kPi) < 1e-4f) {
            line(tangent1End);
            return;
        }
        const float dist = radius / std::tan(theta / 2);
        const Pt t1 = tangent1End + u1 * dist;
        const Pt t2 = tangent1End + u2 * dist;
        Pt bisector = u1 + u2;
        const float bl = hypotPt(bisector);
        bisector = bisector * (1 / bl);
        const float centerDist = radius / std::sin(theta / 2);
        const Pt center = tangent1End + bisector * centerDist;
        line(t1);
        const float a1 = std::atan2(t1.y - center.y, t1.x - center.x);
        const float a2 = std::atan2(t2.y - center.y, t2.x - center.x);
        float sweep = a2 - a1;
        while (sweep > kPi) sweep -= 2 * kPi;
        while (sweep < -kPi) sweep += 2 * kPi;
        appendArcCurves(center, radius, a1, sweep);
    }

    /// CGPath.addPath(_:transform:) / CGContextAddPath 的路径部分：把另一条路径（可选换算后）接上
    void append(const Path& other, const Affine& t = Affine::identity()) {
        for (const Segment& s : other.segments_) {
            switch (s.op) {
                case Op::Move: move(t.apply(s.p1)); break;
                case Op::Line: line(t.apply(s.p1)); break;
                case Op::Quad: quad(t.apply(s.p1), t.apply(s.p2)); break;
                case Op::Cubic: curve(t.apply(s.p1), t.apply(s.p2), t.apply(s.p3)); break;
                case Op::Close: close(); break;
            }
        }
        for (const StrokedPart& part : other.stroked_) {
            StrokedPart moved = part;
            moved.source = std::make_shared<Path>(part.source->transformed(t));
            moved.style.width = part.style.width * std::sqrt(std::fabs(t.determinant()));
            stroked_.push_back(moved);
        }
    }

    Path transformed(const Affine& t) const {
        Path out;
        out.append(*this, t);
        return out;
    }

    /// CGPath.copy(strokingWithWidth:lineCap:lineJoin:miterLimit:)
    Path strokedOutline(const StrokeStyle& style) const {
        Path out;
        out.stroked_.push_back({std::make_shared<Path>(*this), style});
        return out;
    }

    // MARK: 和 Swift CGMutablePath 同名、同参数顺序的写法（翻译时直接照抄）

    void addLine(Pt to) { line(to); }
    void addQuadCurve(Pt to, Pt control) { quad(control, to); }
    void addCurve(Pt to, Pt control1, Pt control2) { curve(control1, control2, to); }
    void closeSubpath() { close(); }
    void addLines(const std::vector<Pt>& between) { lines(between); }
    void addRect(const Rect& r) { rect(r); }
    void addEllipse(const Rect& in) { ellipse(in); }
    void addRoundedRect(const Rect& in, float cornerWidth, float cornerHeight) {
        roundedRect(in, cornerWidth, cornerHeight);
    }
    void addArc(Pt center, float radius, float startAngle, float endAngle, bool clockwise) {
        arc(center, radius, startAngle, endAngle, clockwise);
    }
    void addArc(Pt tangent1End, Pt tangent2End, float radius) { arcTo(tangent1End, tangent2End, radius); }
    void addPath(const Path& other, const Affine& transform = Affine::identity()) { append(other, transform); }

    /// CGPath(ellipseIn:transform:nil)
    static Path ellipseIn(const Rect& r) {
        Path p;
        p.ellipse(r);
        return p;
    }
    /// CGPath(roundedRect:cornerWidth:cornerHeight:transform:nil)
    static Path roundedRectIn(const Rect& r, float cornerWidth, float cornerHeight) {
        Path p;
        p.roundedRect(r, cornerWidth, cornerHeight);
        return p;
    }
    /// CGPath(rect:transform:nil)
    static Path rectIn(const Rect& r) {
        Path p;
        p.rect(r);
        return p;
    }

    /// 所有点的外接矩形（粗略：含控制点）
    Rect bounds() const {
        bool any = false;
        float x0 = 0, y0 = 0, x1 = 0, y1 = 0;
        auto add = [&](Pt p) {
            if (!any) {
                x0 = x1 = p.x;
                y0 = y1 = p.y;
                any = true;
            }
            x0 = std::min(x0, p.x);
            y0 = std::min(y0, p.y);
            x1 = std::max(x1, p.x);
            y1 = std::max(y1, p.y);
        };
        for (const Segment& s : segments_) {
            if (s.op == Op::Close) continue;
            add(s.p1);
            if (s.op == Op::Quad || s.op == Op::Cubic) add(s.p2);
            if (s.op == Op::Cubic) add(s.p3);
        }
        for (const StrokedPart& part : stroked_) {
            Rect r = part.source->bounds();
            const float h = part.style.width / 2;
            add({r.minX() - h, r.minY() - h});
            add({r.maxX() + h, r.maxY() + h});
        }
        return any ? Rect{x0, y0, x1 - x0, y1 - y0} : Rect{};
    }

private:
    /// 四分之一圆的贝塞尔系数
    static constexpr float kKappa = 0.5522847498f;

    /// 把一段圆弧切成每段不超过 90° 的三次贝塞尔接上（起点已经是当前点）
    void appendArcCurves(Pt center, float radius, float startAngle, float sweep) {
        if (std::fabs(sweep) < 1e-6f) return;
        const int pieces = std::max(1, static_cast<int>(std::ceil(std::fabs(sweep) / (kPi / 2) - 1e-4f)));
        const float step = sweep / static_cast<float>(pieces);
        const float k = 4.0f / 3.0f * std::tan(step / 4);
        float a = startAngle;
        for (int i = 0; i < pieces; ++i) {
            const float b = a + step;
            const Pt p0 = {center.x + radius * std::cos(a), center.y + radius * std::sin(a)};
            const Pt p3 = {center.x + radius * std::cos(b), center.y + radius * std::sin(b)};
            const Pt c1 = {p0.x - k * radius * std::sin(a), p0.y + k * radius * std::cos(a)};
            const Pt c2 = {p3.x + k * radius * std::sin(b), p3.y - k * radius * std::cos(b)};
            curve(c1, c2, p3);
            a = b;
        }
    }

    std::vector<Segment> segments_;
    std::vector<StrokedPart> stroked_;
    Pt current_;
    Pt start_;
    bool hasCurrent_ = false;
};

}  // namespace coolcat
