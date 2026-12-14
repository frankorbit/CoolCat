#pragma once
#include "PaperIcons.hpp"
#include "VisitLetterImage.hpp"
#include "../core/VisitBubbleArt.hpp"

namespace coolcat {
// Mirrors Sources/PaperLetter.swift. Body text and hit targets are always laid out at native size.
class PaperLetter {
    struct Row {
        TextLayout text;
        Font font;
        Color ink;
        Rect rect;
        Gdiplus::Bitmap* icon = nullptr;
        Rect iconRect{};
    };
    std::vector<Row> rows;
    float rule = 0, bottom = 0;
    static constexpr float top = 67, mid = 148, pi = 3.14159265f;
    static constexpr unsigned card = 0x110000, closed = card+1, opened = card+2, lid = card+3, insert = card+4;

    static void art(Canvas& c, unsigned id, Rect dest, Rect source = {}) {
        VisitLetterImage::drawBitmap(c, paper::find(id), dest, source);
    }
    static Gdiplus::Bitmap* extract(std::string& line) {
        const auto parts = graphemes(line);
        if (parts.empty()) return nullptr;
        const auto& first = parts.front();
        if (auto* image = paper::find(first.first)) {
            line.erase(0, first.text.size());
            line.erase(0, line.find_first_not_of(' '));
            return image;
        }
        return nullptr;
    }
    void stationery(Canvas& c, float peek, VisitBubbleView& view) const {
        constexpr float k = 268.f/1267;
        auto band = [&](float y, float end, float dest, float height) {
            art(c, card, {12, dest, 1295*k, height}, {122, y, 1295, end-y});
        };
        if (peek > 0) {
            c.saveGState();
            c.clipTo({0, 0, 296, top});
            band(0, 294, top - 294*k*peek, 294*k);
            c.restoreGState();
        }
        band(294, 418, top, 124*k);
        band(418, 842, top + 124*k - 0.25f, bottom - top - 229*k + 0.5f);
        band(842, 1000, bottom - 105*k, 158*k);
        if (rule > 0) {
            c.setFillColor(Color::rgb255(209,153,99));
            for (float x=28; x<264; x+=5.8f) c.fill({x,rule,3,1});
        }
        for (const auto& row : rows) {
            if (row.icon) {
                const auto& r = row.iconRect;
                const float w = static_cast<float>(row.icon->GetWidth()), h = static_cast<float>(row.icon->GetHeight());
                const float scale = std::min(r.width/w, r.height/h);
                VisitLetterImage::drawBitmap(c, row.icon, {r.midX()-scale*w/2, r.midY()-scale*h/2, scale*w, scale*h});
            }
            drawTextLayout(c, row.text, row.font, row.ink, row.rect);
        }
        view.drawControls(c);
    }
public:
    static bool available() {
        for (auto id : {card, closed, opened, lid, insert}) if (!paper::find(id)) return false;
        return true;
    }

    Size configure(Canvas& c, VisitBubbleView& view) {
        const auto& content = view.content();
        const auto ink = Color::rgb255(64,43,28);
        float y = top + 16;
        auto add = [&](const std::string& s, float x, float end, Font f, Color color) {
            const auto text = layoutText(c,s,f,end-x);
            const float height = std::ceil(text.size().height);
            rows.push_back({text,f,color,{x,y,end-x,height},nullptr,{}});
            y += height;
        };
        if (content.header && !content.header->empty()) {
            std::string title = *content.header;
            auto* icon = extract(title);
            const float start = y;
            add(title,icon ? 57.f : 29.f,content.showDismissButton ? 250.f : 264.f,{15.5f,0.56f},Color::rgb255(212,64,43));
            rows.back().icon = icon;
            rows.back().iconRect = {29,start,23,21};
            rule = y+8;
            y += 17;
        }
        if (content.isTripReport) {
            const std::string hint = "（菜单栏上有倒计时）";
            for (size_t i=0; i<content.text.size();) {
                const auto end = content.text.find('\n', i);
                auto line = content.text.substr(i,end-i);
                if (i) y += 12;
                const float start = y;
                auto* icon = extract(line);
                const auto pos = line.rfind(hint);
                const bool hasHint = pos != std::string::npos && pos+hint.size()==line.size();
                if (hasHint) line.erase(pos);
                const auto index = rows.size();
                add(line,icon ? 77.f : 29.f,264,{13.2f,0.4f},ink);
                if (hasHint) {
                    y += 1;
                    add("菜单栏上有倒计时",77,264,{11,0.23f},Color::rgb255(143,97,59));
                }
                const float side = std::max(21.f,y-start);
                rows[index].icon = icon;
                rows[index].iconRect = {29,(y+start-side)/2,40,side};
                y = std::max(y, rows[index].iconRect.maxY());
                if (end==std::string::npos) break;
                i=end+1;
            }
        } else {
            add(content.text,29,!rule && content.showDismissButton ? 250.f : 264.f,{13,0.23f},ink);
        }
        auto image=view.imageRect(), reply=view.replyRect(), dismiss=view.dismissRect();
        if (image) {
            image->x=146-image->width/2;
            image->y=y+8;
            y=image->maxY();
        }
        if (reply) {
            reply->x=264-reply->width;
            reply->y=y+8;
            y=reply->maxY();
        }
        if (dismiss) *dismiss=Rect{254,top+6,18,18};
        bottom=std::max(top+90,y+23);
        view.setPaperControls(image,reply,dismiss);
        return {296,bottom+21};
    }

    void draw(Canvas& c, VisitBubbleView& view) const {
        const float t=view.openProgress();
        if (t>=1) { stationery(c,1,view); return; }
        auto phase=[t](float a,float b){
            const float x=std::clamp((t-a)/(b-a),0.f,1.f);
            return x*x*(3-2*x);
        };
        const float turn=phase(.11f,.43f), rise=phase(.34f,.61f), release=phase(.52f,.82f);
        const float spread=phase(.63f,.88f), flip=std::cos(pi*phase(.55f,.72f)), fade=phase(.64f,.82f);
        const float base=bottom-6, w=std::min(172.f,(base-9)*.92f), h=w*.61f, hinge=base-h;
        if (fade<1) {
            c.saveGState();
            c.setAlpha(1-fade);
            c.translateBy(mid,hinge+h/2+22*release);
            c.rotate(.089f*(1-phase(0,.24f))+.12f*release);
            const float s=1-release*.39f+.025f*std::sin(phase(0,.16f)*pi);
            c.scaleBy(s,s);
            c.translateBy(0,-h/2);
            const Rect body{-w/2,0,w,h};
            if (turn<=0) art(c,closed,body);
            else {
                const float k=std::cos(turn*pi);
                if (k<0) {
                    const float lift=-k*w*225/517;
                    art(c,opened,{-w/2,-lift,w,lift+.5f},{0,0,517,225});
                }
                art(c,opened,body,{0,225,517,315});
                if (flip>0) {
                    c.saveGState();
                    c.clipTo({-w/2,-2*h,w,2.94f*h});
                    c.translateBy(0,h*(.49f-.72f*rise));
                    c.rotate(-.055f);
                    c.scaleBy(1,flip);
                    art(c,insert,{-.397f*w,-w*.26f,w*.794f,w*.52f});
                    c.restoreGState();
                    c.saveGState();
                    c.move({-w/2,0});
                    c.addLine({-.1f*w,.43f*h});
                    c.addLine({0,.35f*h});
                    c.addLine({.1f*w,.43f*h});
                    c.addLine({w/2,0});
                    c.addLine({w/2,h});
                    c.addLine({-w/2,h});
                    c.clip();
                    art(c,opened,body,{0,225,517,315});
                    c.restoreGState();
                }
                if (k>0) art(c,lid,{-w/2,0,w,w*.456f*k});
            }
            c.restoreGState();
            if (turn<.5f) art(c,0x2728,{mid+w/2-19,hinge-13,22,22});
        }
        if (flip<0) {
            c.saveGState();
            const float wave=std::sin(phase(.79f,1)*pi), center=(top+bottom)/2;
            const float s=std::min(.5f,w*.51f/(bottom-top))*(1-spread)+spread+.012f*wave;
            c.translateBy(mid,(hinge-h*.1f)*(1-spread)+center*spread-2*wave);
            c.rotate(-.055f*(1-spread));
            c.scaleBy(s,-flip*s);
            c.translateBy(-mid,-center);
            stationery(c,phase(.73f,.97f),view);
            c.restoreGState();
        }
    }
};
} // namespace coolcat
