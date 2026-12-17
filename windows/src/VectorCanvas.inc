// Synchronous bridge from the freestanding Swift rig to the existing Canvas.
#include "core/CatRenderer.hpp"
#include <cstdint>
#include <cstdlib>
#ifdef _WIN32
#include <malloc.h>
#include <windows.h>
#include <bcrypt.h>
extern "C" int vc_alloc(void** p,size_t alignment,size_t bytes) {
    *p=_aligned_malloc(bytes,alignment);
    return *p?0:12;
}
extern "C" void vc_free(void* p) { _aligned_free(p); }
extern "C" void vc_random(void* p,size_t n) {
    if(n>UINT32_MAX || BCryptGenRandom(nullptr,static_cast<PUCHAR>(p),ULONG(n),BCRYPT_USE_SYSTEM_PREFERRED_RNG)!=0)
        std::abort();
}
#endif

namespace coolcat::animation {
extern "C" int32_t vc_draw(void*,const double*,void*);
extern "C" void* vc_create();
extern "C" void vc_destroy(void*);
namespace {
enum class Op:int32_t {
    save, restore, matrix, fill, stroke, width, cap, join, alpha, add, outline,
    paint, trace, clip, clipRect, ellipse, begin, end, linear, radial, shadow,
    legend, fish, cup, trinket, plaster, mouth, head
};
struct State {
    float width=1, blur=0;
    Color glow{};
};
struct Bridge {
    VectorFrame& frame;
    Path pending;
    State style;
    std::vector<State> stack;
    float outline=0;
    void path(const double* v,int n) {
        for(int i=0;i<n;i+=7) {
            const double* a=v+i;
            Pt p{float(a[1]),float(a[2])},q{float(a[3]),float(a[4])},r{float(a[5]),float(a[6])};
            switch(int(a[0])) {
                case 0: pending.move(p); break;
                case 1: pending.line(p); break;
                case 2: pending.quad(p,q); break;
                case 3: pending.curve(p,q,r); break;
                case 4: pending.close(); break;
                case 5: pending.roundedRect({p.x,p.y,q.x,q.y},r.x,r.y); break;
                case 6: pending.arcTo(p,q,r.x); break;
            }
        }
    }
    void flush(bool glow) {
        auto& c=frame.canvas;
        if(outline>0) {
            pending=pending.strokedOutline({outline,LineCap::Round,LineJoin::Round,2});
            outline=0;
        }
        // Approximate the keyboard's zero-offset Gaussian halo in local space.
        if(glow && style.blur>0) {
            c.saveGState();
            c.setStrokeColor(style.glow);
            c.setAlpha(c.globalAlpha()*0.16f);
            for(float spread:{2.f,1.25f,0.65f}) {
                c.setLineWidth(style.blur*spread);
                c.addPath(pending);
                c.strokePath();
            }
            c.restoreGState();
        }
        c.addPath(pending);
        pending.clear();
    }
};
}

bool VectorFrame::render() {
#define VC_FIELD(name) +1
    constexpr size_t count=0
#include "core/VectorFields.inc"
    ;
#undef VC_FIELD
    double values[count+sizeof(extra)/sizeof(double)]={
#define VC_FIELD(name) name,
#include "core/VectorFields.inc"
#undef VC_FIELD
    };
    std::copy_n(extra,std::size(extra),values+count);
    Bridge b{*this, {}, {}, {}, 0};
    if(physics && (!physics->vectorState || physics->vectorState.use_count()>1))
        physics->vectorState.reset(vc_create(),vc_destroy);
    return vc_draw(&b,values,physics?physics->vectorState.get():nullptr)!=0;
}

extern "C" void vc_canvas(void* handle,int32_t opcode,const double* v,int32_t n) {
    auto& b=*static_cast<Bridge*>(handle);
    auto& c=b.frame.canvas;
    auto f=[v](int i){return float(v[i]);};
    auto pt=[&](int i){return Pt{f(i),f(i+1)};};
    auto rect=[&](){return Rect{f(0),f(1),f(2),f(3)};};
    auto color=[&](int i){return Color{f(i),f(i+1),f(i+2),f(i+3)};};
    auto op=Op(opcode);
    switch(op) {
        case Op::save: b.stack.push_back(b.style); c.saveGState(); break;
        case Op::restore: b.style=b.stack.back(); b.stack.pop_back(); c.restoreGState(); break;
        case Op::matrix: c.concatCTM({f(0),f(1),f(2),f(3),f(4),f(5)}); break;
        case Op::fill: c.setFillColor(color(0)); break;
        case Op::stroke: c.setStrokeColor(color(0)); break;
        case Op::width: b.style.width=f(0); c.setLineWidth(f(0)); break;
        case Op::cap: c.setLineCap(LineCap(int(v[0]))); break;
        case Op::join: c.setLineJoin(LineJoin(int(v[0]))); break;
        case Op::alpha: c.setAlpha(f(0)); break;
        case Op::add: b.path(v,n); break;
        case Op::outline: b.outline=n?f(0):b.style.width; break;
        case Op::paint: b.flush(true); c.fillPath(FillRule(int(v[0]))); break;
        case Op::trace: b.flush(false); c.strokePath(); break;
        case Op::clip: b.flush(false); c.clip(FillRule(int(v[0]))); break;
        case Op::clipRect: c.clipTo(rect()); break;
        case Op::ellipse: c.fillEllipse(rect()); break;
        case Op::begin: c.beginTransparencyLayer(); break;
        case Op::end: c.endTransparencyLayer(); break;
        case Op::linear:
        case Op::radial: {
            std::vector<GradientStop> stops;
            for(int i=op==Op::linear?5:7;i<n;i+=5) stops.push_back({f(i),color(i+1)});
            GradientExtend extend{bool(int(v[0])&1),bool(int(v[0])&2)};
            if(op==Op::linear) c.drawLinearGradient(stops,pt(1),pt(3),extend);
            else c.drawRadialGradient(stops,pt(1),f(3),pt(4),f(6),extend);
            break;
        }
        case Op::shadow: b.style.blur=f(0); b.style.glow=color(1); break;
        case Op::legend: {
            auto key=PhysicalKey(int(v[0]));
            auto label=key==PhysicalKey::space?std::string("space"):badgeLabel(key);
            Font font{label.size()>1?17.f:21.f,0.4f};
            auto size=c.measureText(label,font);
            c.saveGState();
            c.translateBy(f(1),f(2));
            c.rotate(-0.052f);
            c.scaleBy(-1,-1);
            c.drawText(label,font,color(3),{-size.width/2,-size.height/2});
            c.restoreGState();
            break;
        }
        case Op::fish: CatRenderer::drawFish(c,pt(0),int(v[2]),f(3),f(4)); break;
        case Op::cup: {
            auto& physics=*b.frame.physics;
            auto paw=physics.rightPaw.point();
            c.saveGState();
            c.translateBy(f(0)-paw.x,f(1)-paw.y);
            CatRenderer::drawHeldProp(c,physics);
            c.restoreGState();
            break;
        }
        case Op::trinket: if(b.frame.item) CatRenderer::drawTrinket(c,*b.frame.item); break;
        case Op::plaster: FightArt::drawPlaster(c,pt(0),f(2),f(3),f(4)); break;
        case Op::head: b.frame.physics->vectorHead=pt(0); break;
        case Op::mouth: b.frame.mouth=pt(0); break;
    }
}
} // namespace coolcat::animation
