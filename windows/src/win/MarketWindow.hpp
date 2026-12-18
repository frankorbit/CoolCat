#pragma once
#include "ArcadeSkin.hpp"
#include <windowsx.h>
#include <functional>

namespace coolcat {
// Separate from the room HWND: the shop stays usable with the furniture put away.
class MarketWindow {
public:
    using Action=std::function<void()>;
    using string=std::string;
    struct Button { string text; Action click; };
    struct Item {
        string title, subtitle;
        int icon;
        Button primary={}, secondary={}, heart={};
    };
    struct Model {
        string account, notice;
        int balance=0,earned=0,stamps=0;
        std::vector<Item> items;
    };
    std::function<Model(int)> snapshot;
    HWND hwnd=nullptr;
    bool visible() const { return hwnd && IsWindowVisible(hwnd); }
    void hide() { approve={}; hits.clear(); if(hwnd) ShowWindow(hwnd,SW_HIDE); }
    void confirm(string title,int price,Action action) {
        purchase=std::move(title);
        cost=price;
        approve=std::move(action);
        hits.clear();
        redraw();
    }
    ~MarketWindow() { if(hwnd) DestroyWindow(hwnd); }
    void redraw() { if(visible()) InvalidateRect(hwnd,nullptr,FALSE); }
    void show(int section) {
        approve={}; hits.clear();
        tab=section; page=0;
        if(!hwnd) {
            WNDCLASSW cls{};
            cls.lpfnWndProc=proc;
            cls.hInstance=GetModuleHandleW(nullptr);
            cls.lpszClassName=L"CoolCat.PawMarket";
            cls.hCursor=LoadCursorW(nullptr,IDC_ARROW);
            RegisterClassW(&cls);
            POINT pt{};
            GetCursorPos(&pt);
            MONITORINFO area{sizeof(area)};
            GetMonitorInfoW(MonitorFromPoint(pt,MONITOR_DEFAULTTONEAREST),&area);
            auto r=area.rcWork;
            auto scale=std::min({GetDpiForSystem()/96.f,(r.right-r.left)/float(W),(r.bottom-r.top)/float(H)});
            int width=int(W*scale),height=int(H*scale);
            if(!CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_TOPMOST,cls.lpszClassName,L"小窝商店",WS_POPUP,
                (r.left+r.right-width)/2,(r.top+r.bottom-height)/2,width,height,nullptr,nullptr,cls.hInstance,this)) return;
            auto radius=CatSettings::shared().shortcutTheme?32:12;
            auto mask=CreateRoundRectRgn(0,0,width+1,height+1,radius,radius);
            if(mask && !SetWindowRgn(hwnd,mask,TRUE)) DeleteObject(mask);
        }
        ShowWindow(hwnd,SW_SHOW);
        SetForegroundWindow(hwnd);
        redraw();
    }
private:
    static constexpr int W=764,H=562;
    struct Hit { RECT rect; Action click; };
    std::vector<Hit> hits;
    int tab=0,page=0,pages=1,cost=0;
    string purchase;
    Action approve;
    POINT cursor{-1,-1};
    POINT point(LPARAM l) const {
        RECT rect{};
        GetClientRect(hwnd,&rect);
        return {GET_X_LPARAM(l)*W/std::max(1L,rect.right),GET_Y_LPARAM(l)*H/std::max(1L,rect.bottom)};
    }
    Action hit(POINT p) {
        for(auto& h:hits) if(PtInRect(&h.rect,p)) return h.click;
        return {};
    }
    void paint() {
        using namespace Gdiplus;
        PAINTSTRUCT ps{};
        auto dc=BeginPaint(hwnd,&ps);
        RECT bounds{};
        GetClientRect(hwnd,&bounds);
        Bitmap surface(bounds.right,bounds.bottom);
        {
            Graphics g(&surface);
            int theme=CatSettings::shared().shortcutTheme;
            g.ScaleTransform(bounds.right/float(W),bounds.bottom/float(H));
            g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
            if(theme) g.SetSmoothingMode(SmoothingModeAntiAlias);
            auto s=arcadeSkin(g,theme);
            auto c=ccMarketColors(theme);
            auto ink=theme?c.ink:uint32_t(CCWhite);
            g.Clear(Gdiplus::Color(0xff000000|c.edge));
            auto m=snapshot(tab);
            hits.clear();
            auto text=[&](string str,int x,int y,int w,int size,uint32_t rgb,bool center=false) {
                auto count=MultiByteToWideChar(CP_UTF8,0,str.c_str(),-1,nullptr,0);
                std::wstring value(count,0);
                if(count<=1) return;
                MultiByteToWideChar(CP_UTF8,0,str.c_str(),-1,value.data(),count);
                Gdiplus::Font font(L"Microsoft YaHei UI",float(size),size>=14?FontStyleBold:FontStyleRegular,UnitPixel);
                SolidBrush brush(Gdiplus::Color(0xff000000u|rgb));
                StringFormat fmt;
                fmt.SetFormatFlags(StringFormatFlagsNoWrap);
                fmt.SetTrimming(StringTrimmingEllipsisCharacter);
                fmt.SetAlignment(center?StringAlignmentCenter:StringAlignmentNear);
                fmt.SetLineAlignment(StringAlignmentCenter);
                g.DrawString(value.c_str(),-1,&font,RectF(float(x),float(y-18),float(w),36),&fmt,&brush);
            };
            auto button=[&](Button b,int x,int y,int w,int h,bool primary) {
                if(b.text.empty()) return;
                RECT rect{x,y,x+w,y+h};
                bool hot=b.click && PtInRect(&rect,cursor);
                if(b.click) hits.push_back({rect,b.click});
                ccMarketTile(s,x,y,w,h,primary,hot,!b.click);
                text(b.text,x,y+h/2,w,13,!b.click?c.soft:primary&&!hot?c.buttonInk:c.ink,true);
            };
            auto icon=[&](int id,int x,int y,float scale) {
                auto old=g.Save();
                g.TranslateTransform(float(x),float(y));
                g.ScaleTransform(scale,scale);
                ccMarketProduct(s,0,0,id);
                g.Restore(old);
            };
            auto num=[](int n){return std::to_string(n);};
            ccMarketPanel(s,W,H,0);
            ccMarketHeader(s,m.earned,m.stamps);
            text("小窝商店",110,52,200,25,ink);
            text(m.account,111,80,208,13,ink);
            text(num(m.balance)+" 爪币",363,62,91,m.balance<10000?15:12,ink);
            text("今日 "+num(m.earned)+" / 24",475,53,108,13,ink);
            text("爪印 "+num(m.stamps)+" / 5",590,53,104,13,ink);
            button({"×",[this]{hide();}},710,45,32,31,false);
            static const char* titles[]={"家具","升级","主题","手作","小鱼干","相册","战报","收支"};
            static const char* headings[]={"家具货架","家具升级","小窝主题","材料与手作","正式小鱼干","小窝相册","八角笼战报","爪币流水"};
            static const int icons[]={2,11,5,4,13,14,12,15};
            for(int i=0;i<8;i++) {
                int y=124+i*47;
                RECT r{20,y,138,y+37};
                bool hot=PtInRect(&r,cursor);
                hits.push_back({r,[this,i]{tab=i;page=0;redraw();}});
                if(hot || i==tab) ccMarketTile(s,21,y,116,36,tab==i,hot,0);
                if(i==7) ccMarketCoin(s,33,y+5); else icon(icons[i],31,y+6,0.41f);
                text(titles[i],69,y+18,66,15,tab==i&&!hot?c.buttonInk:c.ink);
            }
            text(headings[tab],163,130,260,19,c.ink);
            int capacity=tab==0?6:4;
            pages=std::max(1,(int(m.items.size())+capacity-1)/capacity);
            page=std::clamp(page,0,pages-1);
            if(pages>1) {
                button({"‹",[this]{flip(-1);}},609,115,32,26,false);
                text(num(page+1)+" / "+num(pages),644,128,58,13,c.ink,true);
                button({"›",[this]{flip(1);}},705,115,32,26,false);
            }
            for(int i=0;i<capacity && page*capacity+i<int(m.items.size());i++) {
                auto& item=m.items[page*capacity+i];
                if(tab==0) {
                    int x=163+i%3*194,y=156+i/3*181;
                    ccMarketTile(s,x,y,181,166,0,0,0);
                    ccMarketWell(s,x+7,y+7,i%3);
                    icon(item.icon,x+55,y+13,1);
                    text(item.title,x,y+98,181,15,c.ink,true);
                    text(item.subtitle,x,y+118,181,13,c.soft,true);
                    if(item.heart.click) button(item.heart,x+139,y+10,29,26,false);
                    if(!item.secondary.text.empty()) {
                        button(item.secondary,x+12,y+131,61,28,false);
                        button(item.primary,x+80,y+131,88,28,true);
                    } else button(item.primary,x+16,y+131,149,28,true);
                } else {
                    int y=156+i*89;
                    ccMarketTile(s,164,y,567,76,0,0,0);
                    if(item.icon==15) ccMarketCoin(s,187,y+25); else icon(item.icon,175,y+15,0.74f);
                    int width=item.primary.text.empty()?469:item.secondary.text.empty()?362:257;
                    text(item.title,237,y+26,width,15,c.ink);
                    text(item.subtitle,237,y+51,width,12,c.soft);
                    button(item.secondary,502,y+21,99,32,false);
                    button(item.primary,612,y+21,104,32,true);
                }
            }
            ccMarketStar(s,171,536,6,c.awning);
            text(m.notice,186,536,551,13,c.soft);
            if(approve) {
                hits.clear();
                SolidBrush shade(Gdiplus::Color(0x770e0925u));
                g.FillRectangle(&shade,0,0,W,H);
                ccMarketTile(s,164,175,436,211,0,0,0);
                ccMarketCat(s,185,198,0);
                text(purchase,270,226,306,18,c.ink);
                text("消耗 "+num(cost)+" 爪币，购买后剩余 "+num(m.balance-cost)+" 币",190,286,385,14,c.ink,true);
                button({"取消",[this]{approve={};}},213,327,147,37,false);
                button({m.balance>=cost?"确认购买":"余额不足",[this]{
                    auto action=std::move(approve);
                    approve={};
                    if(action) action();
                }},380,327,170,37,true);
            }
        }
        { Graphics copy(dc); copy.DrawImage(&surface,0,0,bounds.right,bounds.bottom); }
        EndPaint(hwnd,&ps);
    }
    void flip(int dir) { if(approve) return; hits.clear(); page=(page+pages+dir)%pages; redraw(); }
    static LRESULT CALLBACK proc(HWND h,UINT msg,WPARAM w,LPARAM l) {
        auto self=reinterpret_cast<MarketWindow*>(GetWindowLongPtrW(h,GWLP_USERDATA));
        if(msg==WM_NCCREATE) {
            self=static_cast<MarketWindow*>(reinterpret_cast<CREATESTRUCTW*>(l)->lpCreateParams);
            self->hwnd=h;
            SetWindowLongPtrW(h,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(self));
        }
        if(self) switch(msg) {
            case WM_ERASEBKGND:return 1;
            case WM_PAINT:self->paint();return 0;
            case WM_CLOSE:self->hide();return 0;
            case WM_NCDESTROY:self->hwnd=nullptr;break;
            case WM_KEYDOWN:
                if(w==VK_ESCAPE) {
                    if(self->approve) { self->approve={}; self->hits.clear(); self->redraw(); }
                    else self->hide();
                }
                return 0;
            case WM_MOUSEWHEEL:self->flip(GET_WHEEL_DELTA_WPARAM(w)>0?-1:1);return 0;
            case WM_MOUSEMOVE: {
                TRACKMOUSEEVENT tracking{sizeof(tracking),TME_LEAVE,h,0};
                TrackMouseEvent(&tracking);
                self->cursor=self->point(l);
                SetCursor(LoadCursorW(nullptr,self->hit(self->cursor)?IDC_HAND:IDC_ARROW));
                self->redraw();return 0;
            }
            case WM_MOUSELEAVE:self->cursor={-1,-1};self->redraw();return 0;
            case WM_LBUTTONDOWN: {
                auto p=self->point(l);
                if(auto action=self->hit(p)) { self->hits.clear(); action(); self->redraw(); }
                else if(p.y<100) { ReleaseCapture();SendMessageW(h,WM_NCLBUTTONDOWN,HTCAPTION,0); }
                return 0;
            }
        }
        return DefWindowProcW(h,msg,w,l);
    }
};
} // namespace coolcat
