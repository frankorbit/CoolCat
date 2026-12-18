#pragma once
#include "../../../shared/Arcade/ArcadeArt.h"
#include "GdiplusCanvas.hpp"

namespace coolcat {
inline CCSkin arcadeSkin(Gdiplus::Graphics& g,int theme) {
    const CCInk ink{&g,[](void* ctx,int x,int y,int w,int h,uint32_t rgb) {
        Gdiplus::SolidBrush brush(Gdiplus::Color(0xff000000u|rgb));
        static_cast<Gdiplus::Graphics*>(ctx)->FillRectangle(&brush,x,y,w,h);
    }};
    return CCSkin{ink,[](void* ctx,int x,int y,int w,int h,int r,uint32_t fill,uint32_t edge,int stroke) {
        auto& gfx=*static_cast<Gdiplus::Graphics*>(ctx);
        int d=std::min(2*r,std::min(w,h));
        Gdiplus::GraphicsPath path;
        if(!d) path.AddRectangle(Gdiplus::Rect(x,y,w,h));
        else {
            path.AddArc(x,y,d,d,180,90);
            path.AddArc(x+w-d,y,d,d,270,90);
            path.AddArc(x+w-d,y+h-d,d,d,0,90);
            path.AddArc(x,y+h-d,d,d,90,90);
            path.CloseFigure();
        }
        Gdiplus::SolidBrush b(Gdiplus::Color(0xff000000u|fill));
        gfx.FillPath(&b,&path);
        if(stroke) { Gdiplus::Pen pen(Gdiplus::Color(0xff000000u|edge),float(stroke)); gfx.DrawPath(&pen,&path); }
    },[](void* ctx,const int* xy,int n,uint32_t fill,uint32_t edge,int stroke) {
        auto& gfx=*static_cast<Gdiplus::Graphics*>(ctx);
        std::vector<Gdiplus::Point> pts;
        for(int i=0;i<n;i++) pts.emplace_back(xy[i*2],xy[i*2+1]);
        Gdiplus::SolidBrush b(Gdiplus::Color(0xff000000u|fill));
        gfx.FillPolygon(&b,pts.data(),n);
        if(stroke) { Gdiplus::Pen pen(Gdiplus::Color(0xff000000u|edge),float(stroke)); gfx.DrawPolygon(&pen,pts.data(),n); }
    },theme};
}
} // namespace coolcat
