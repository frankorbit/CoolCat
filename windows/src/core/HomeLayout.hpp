#pragma once
#include <algorithm>
#include <cmath>

namespace coolcat::home {
struct Size { int width, height; };
inline constexpr Size room{516,390}, shop{764,562};

// Logical artwork stays fixed. Give high-resolution displays a readable default
// even at 100% scaling, and fit the whole window on small laptop screens.
inline Size clientSize(Size design,Size available,double dpi) {
    double fit=std::min(available.width/double(design.width),available.height/double(design.height));
    double scale=std::min(fit*.94,std::max(dpi*1.35,fit*.72));
    return {std::max(1,int(std::lround(design.width*scale))),
            std::max(1,int(std::lround(design.height*scale)))};
}
inline int logical(int pixel,int extent,int design) {
    return int(std::floor(double(pixel)*design/std::max(1,extent)));
}
enum class RoomButton { none, photo, market };
inline RoomButton roomButton(int x,int y) {
    if(y<4 || y>=29) return RoomButton::none;
    if(x>=365 && x<413) return RoomButton::photo;
    if(x>=421 && x<508) return RoomButton::market;
    return RoomButton::none;
}
} // namespace coolcat::home
