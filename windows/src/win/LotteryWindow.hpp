#pragma once
#include "OfflineWindow.hpp"
#include "../core/Lottery.hpp"

namespace coolcat {
class LotteryWindow final : public OfflineWindow {
    std::function<void()> back;
    std::function<void(const std::string&)> notice;
    int serial=0, openDay=0;
    bool online=false, topmost=false;
    RECT frame{};
    double medalStamp=-1;
    double rankedTime() const {
        auto stamp=client.battle.find("now");
        return stamp?stamp->asDouble().value_or(0):0;
    }
    void publish() {
        if(!ready || !visible()) return;
        sent=serial;
        if(openDay==-2) {
            medalStamp=rankedTime();
            auto& state=client.battle;
            auto medals=state.find("medals");
            if(!medals || !client.loggedIn || client.user.id!=model.owner) {hide();return;}
            post(Json::object().set("serial",serial).set("open",openDay).set("owner",model.owner)
                .set("medals",*medals).set("week",cloudjson::integer(state,"weekStart")).set("rank",cloudjson::integer(state,"myRank")));
            return;
        }
        post(Json::object().set("serial",serial).set("open",openDay).set("state",model.state)
            .set("owner",model.owner).set("online",online).set("fish",model.fish)
            .set("checking",model.checking).set("busy",model.busy).set("message",model.message)
            .set("pending",cloudjson::text(model.order(),"number")));
    }
    void handle(const Json& req) override {
        using namespace cloudjson;
        if(integer(req,"serial")!=serial || model.owner!=client.user.id || !client.loggedIn) return;
        auto op=text(req,"action");
        if(op=="back" || op=="close" || op=="shop") {
            hide();
            if(op=="back" && back) back();
            if(op=="shop" && shop) shop();
            return;
        }
        if(openDay==-2) return;
        if(!client.connected || !client.battle.isObject()) { sync();return; }
        auto body=model.command(req);
        if(!body) { publish();return; }
        publish();
        auto weak=std::weak_ptr<LotteryWindow>(std::static_pointer_cast<LotteryWindow>(shared_from_this()));
        client.battleCommand(*body,[weak,op,uid=model.owner,before=integer(req,"before"),n=integer(req,"day")](const Json& reply) {
            auto self=weak.lock();
            if(!self || self->model.owner!=uid || self->client.user.id!=uid) return;
            self->model.completed(op,reply,self->client.status);
            if(self->visible() && reply.isObject()) {
                if(op=="history" && reply.find("letters"))
                    self->post(Json::object().set("page",reply).set("before",before).set("serial",self->serial));
                if(op=="read" && reply.find("lottery"))
                    self->post(Json::object().set("read",n).set("serial",self->serial));
            }
            self->publish();
        });
    }
    bool windowEvent(UINT msg,WPARAM w,LPARAM) override {
        if(msg==WM_ACTIVATE && LOWORD(w)==WA_INACTIVE && visible()) { hide();return true; }
        if(msg==WM_KEYDOWN && w==VK_ESCAPE) { hide();return true; }
        return false;
    }
    void place() {
        auto w=frame.right-frame.left,h=frame.bottom-frame.top;
        SetWindowPos(hwnd,topmost?HWND_TOPMOST:HWND_NOTOPMOST,frame.left,frame.top,w,h,SWP_NOACTIVATE);
        const int d=MulDiv(52,w,356);
        auto clip=CreateRoundRectRgn(0,0,w+1,h+1,d,d);
        if(clip && !SetWindowRgn(hwnd,clip,TRUE)) DeleteObject(clip);
    }
public:
    Lottery model;
    LotteryWindow(CloudVisitClient& client,std::function<void()> shop,std::function<void(const std::string&)> notify)
        :OfflineWindow(client,std::move(shop),L"Lottery",L"lottery.coolcat.invalid"),notice(std::move(notify)) {}
    void attach(RECT room,float x,float bottom,float menuWidth,bool left,float dpi,bool top) {
        const long margin=std::lround(6*dpi);
        float scale=std::min({dpi,(room.right-room.left-2*margin)/356.f,(room.bottom-room.top-2*margin)/456.f});
        if(scale<=0) return;
        long w=std::lround(356*scale),h=std::lround(456*scale);
        auto l=std::clamp(std::lround(x)+(left?std::lround(menuWidth)-w:0),room.left+margin,room.right-margin-w);
        auto t=std::clamp(std::lround(bottom)-h,room.top+margin,room.bottom-margin-h);
        RECT next{l,t,l+w,t+h};
        if(EqualRect(&frame,&next) && top==topmost) return;
        topmost=top;
        frame=next;
        if(visible()) place();
    }
    // -2 opens the independent medal collection. 0 opens today's ticket, -1 the archive, a positive day a mailbox letter.
    void show(int day,std::function<void()> returning) {
        sync();
        if((day!=-2 && !model.state.isObject()) || frame.right<=frame.left) return;
        if(!hwnd) {
            WNDCLASSW wc{};
            wc.lpszClassName=L"CoolCatFishLottery";wc.lpfnWndProc=proc;wc.hInstance=GetModuleHandleW(nullptr);
            wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
            RegisterClassW(&wc);
            hwnd=CreateWindowExW(WS_EX_TOOLWINDOW,wc.lpszClassName,L"鱼干彩票",WS_POPUP,
                frame.left,frame.top,frame.right-frame.left,frame.bottom-frame.top,nullptr,nullptr,wc.hInstance,this);
            if(!hwnd) return failure();
        }
        SetWindowTextW(hwnd,day==-2?L"周冠军奖章":L"鱼干彩票");
        back=std::move(returning);openDay=day;++serial;
        if(!model.busy && !model.checking) model.message.clear();
        place();
        ShowWindow(hwnd,SW_SHOW);
        SetForegroundWindow(hwnd);
        if(!loading && !controller) init();
        layout();
        publish();
        client.refreshSocial();
    }
    void sync() override {
        const auto uid=client.loggedIn?client.user.id:0;
        if(uid!=model.owner || (model.state.isObject() && client.connected && !client.battle.find("lottery"))) {
            if(ready) post(Json::object().set("reset",true));
            hide();back={};++serial;model.reset(uid);
        }
        bool changed=online!=client.connected;
        online=client.connected;
        if(!uid) return;
        auto prior=model.day();
        if(model.apply(client.battle)) {
            changed=true;
            if(model.shouldNotify() && notice && !(visible() && !openDay && prior && model.day()!=prior))
                notice("鱼干彩票开奖啦，去邮件查看结果");
        }
        if(openDay==-2 && visible() && medalStamp!=rankedTime()) changed=true;
        if(changed || sent!=serial) publish();
    }
};
}
