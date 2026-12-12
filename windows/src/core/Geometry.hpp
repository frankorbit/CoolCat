#pragma once
// 和平台无关的几何类型：点、尺寸、矩形、仿射变换。约定跟 CoreGraphics 一致（y 向下的视图坐标里用）。
#include <algorithm>
#include <cmath>

namespace coolcat {

constexpr float kPi = 3.14159265358979323846f;

struct Pt {
    float x = 0;
    float y = 0;
};

inline Pt operator+(Pt a, Pt b) { return {a.x + b.x, a.y + b.y}; }
inline Pt operator-(Pt a, Pt b) { return {a.x - b.x, a.y - b.y}; }
inline Pt operator*(Pt a, float s) { return {a.x * s, a.y * s}; }
inline float hypotPt(Pt a) { return std::sqrt(a.x * a.x + a.y * a.y); }

struct Size {
    float width = 0;
    float height = 0;
};

struct Rect {
    float x = 0;
    float y = 0;
    float width = 0;
    float height = 0;

    float minX() const { return x; }
    float minY() const { return y; }
    float maxX() const { return x + width; }
    float maxY() const { return y + height; }
    float midX() const { return x + width / 2; }
    float midY() const { return y + height / 2; }
    Rect insetBy(float dx, float dy) const { return {x + dx, y + dy, width - dx * 2, height - dy * 2}; }
    bool contains(Pt p) const { return p.x >= x && p.x <= maxX() && p.y >= y && p.y <= maxY(); }
};

/// 仿射变换，和 CGAffineTransform 同样的分量与乘法顺序：
/// x' = a*x + c*y + tx，y' = b*x + d*y + ty
struct Affine {
    float a = 1, b = 0, c = 0, d = 1, tx = 0, ty = 0;

    static Affine identity() { return {}; }

    Pt apply(Pt p) const { return {a * p.x + c * p.y + tx, b * p.x + d * p.y + ty}; }

    /// 先做 lhs 再做 rhs（CGAffineTransformConcat(lhs, rhs) 的语义）
    static Affine concat(const Affine& t1, const Affine& t2) {
        return {t1.a * t2.a + t1.b * t2.c,
                t1.a * t2.b + t1.b * t2.d,
                t1.c * t2.a + t1.d * t2.c,
                t1.c * t2.b + t1.d * t2.d,
                t1.tx * t2.a + t1.ty * t2.c + t2.tx,
                t1.tx * t2.b + t1.ty * t2.d + t2.ty};
    }

    /// CGContextTranslateCTM：新的点先平移，再走原来的变换
    Affine translated(float dx, float dy) const { return concat({1, 0, 0, 1, dx, dy}, *this); }
    Affine scaled(float sx, float sy) const { return concat({sx, 0, 0, sy, 0, 0}, *this); }
    Affine rotated(float radians) const {
        const float cs = std::cos(radians);
        const float sn = std::sin(radians);
        return concat({cs, sn, -sn, cs, 0, 0}, *this);
    }

    float determinant() const { return a * d - b * c; }

    /// 不可逆（缩成一条线或一个点）时返回 false
    bool inverted(Affine& out) const {
        const float det = determinant();
        if (std::fabs(det) < 1e-9f) return false;
        out = {d / det, -b / det, -c / det, a / det, (c * ty - d * tx) / det, (b * tx - a * ty) / det};
        return true;
    }
};

}  // namespace coolcat
