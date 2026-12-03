#pragma once
// 画布上要画的一张位图（带话附的图）：公共层不碰像素，只认一个不透明的句柄，
// 真正怎么画交给平台（Windows 用 GDI+ 的 Bitmap，Mac 上的测试用 CGImage），经 DrawCanvasImage 回调画。
#include <algorithm>
#include <cmath>
#include <functional>
#include <memory>
#include "Canvas.hpp"

namespace coolcat {

/// NSImage 的替身：width / height 是点数（同事发来的图解码后 1 像素 = 1 点，见 VisitLetterImage.image(from:)）
struct CanvasImage {
    int width = 0;
    int height = 0;
    /// 平台自己的位图对象（GDI+ Bitmap、CGImage……），公共层只比较指针、不解引用
    std::shared_ptr<const void> handle;
};

/// NSImage.draw(in:from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)：
/// 把整张图拉伸画进 rect（用户坐标、y 向下，图的第一行在 rect.minY）。
/// 平台实现要用画布当前的 CTM 和裁剪，并乘上画布当前的全局透明度（setAlpha）。
using DrawCanvasImage = std::function<void(Canvas&, const CanvasImage&, Rect)>;

/// VisitLetterImage.fittedSize(_:in:)：在 maxSize 里等比缩放后的大小（不放大）
inline Size fittedLetterImageSize(Size size, Size maxSize) {
    if (!(size.width > 0) || !(size.height > 0)) return {};
    const float scale = std::min({1.0f, maxSize.width / size.width, maxSize.height / size.height});
    return {std::round(size.width * scale), std::round(size.height * scale)};
}

}  // namespace coolcat
