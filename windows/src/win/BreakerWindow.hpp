#pragma once
#include "OfflineWindow.hpp"

namespace coolcat {
class BreakerWindow final : public OfflineWindow {
    static constexpr UINT_PTR watch=573;
    HWND errorText=nullptr,retry=nullptr;
    void positionError() {
        if(!errorText) return;
        RECT r{};GetClientRect(hwnd,&r);
        const int y=(r.bottom-84)/2;
        MoveWindow(errorText,6,y,std::max(1L,r.right-12),40,TRUE);
        MoveWindow(retry,(r.right-116)/2,y+46,116,34,TRUE);
    }
    void loadError(const wchar_t* text) {
        KillTimer(hwnd,watch);
        if(!errorText) {
            auto child=[&](const wchar_t* type,const wchar_t* label,DWORD style,int id) {
                HWND h=CreateWindowExW(0,type,label,WS_CHILD|WS_VISIBLE|style,0,0,1,1,hwnd,
                    reinterpret_cast<HMENU>(INT_PTR(id)),GetModuleHandleW(nullptr),nullptr);
                SendMessageW(h,WM_SETFONT,WPARAM(GetStockObject(DEFAULT_GUI_FONT)),TRUE);
                return h;
            };
            errorText=child(L"STATIC",text,SS_CENTER,1);
            retry=child(L"BUTTON",L"重新加载",BS_DEFPUSHBUTTON|WS_TABSTOP,2);
        }
        SetWindowTextW(errorText,text);
        ShowWindow(errorText,SW_SHOW);ShowWindow(retry,SW_SHOW);
        positionError();
    }
    void startLoading() {
        if(retry) {ShowWindow(retry,SW_HIDE);ShowWindow(errorText,SW_HIDE);}
        SetTimer(hwnd,watch,15000,nullptr);
        init();
    }
    void pageReady() override { KillTimer(hwnd,watch); }
    bool showLoadFailure() override {
        if(!hwnd) return false;
        loadError(GetFileAttributesW((folder+L"\\index.html").c_str())==INVALID_FILE_ATTRIBUTES
            ?L"缺少车库文件，请重新安装完整的 CoolCat。":L"车库加载失败，请检查 WebView2 运行时后重试。");
        return true;
    }
    bool windowEvent(UINT msg,WPARAM w,LPARAM l) override {
        if(msg==WM_SIZE) positionError();
        if(msg==WM_TIMER && w==watch && !ready) {
            disconnect();loadError(L"车库加载超时，请重试。");return true;
        }
        if(msg==WM_COMMAND && retry && HWND(l)==retry && HIWORD(w)==BN_CLICKED && !loading && !controller) {
            startLoading();return true;
        }
        return false;
    }
    void handle(const Json& req) override {
        auto op=cloudjson::text(req,"action");
        if(op=="shop") { shop();return; }
        if(op!="invite" && op!="accept" && op!="decline" && op!="bet" && op!="replay") return;
        Json body=Json::object();
        body.set("op","breaker").set("action",op);
        for(auto key:{"peer","car","id","side","stake"}) if(auto value=req.find(key)) body.set(key,*value);
        auto seq=cloudjson::integer(req,"seq");
        if(!client.connected || !client.battle.isObject()) {sent=-1;sync();return;}
        client.battleCommand(body,[weak=std::weak_ptr<BreakerWindow>(std::static_pointer_cast<BreakerWindow>(shared_from_this())),seq](const Json& reply){
            if(auto self=weak.lock()) {
                Json envelope=Json::object();
                envelope.set("seq",seq).set("reply",reply.isObject()?reply:Json::object().set("error",self->client.status));
                self->post(envelope);
            }
        });
    }
public:
    BreakerWindow(CloudVisitClient& cloud,std::function<void()> shop)
        :OfflineWindow(cloud,std::move(shop),L"Breaker",L"garage.coolcat.invalid") {}
    void toggle(){ if(visible()) hide();else show(); }
    void show(){
        client.refreshSocial();
        if(!hwnd) {
            WNDCLASSW wc{};
            wc.lpszClassName=L"CoolCatBreaker";wc.lpfnWndProc=proc;wc.hInstance=GetModuleHandleW(nullptr);
            wc.hCursor=LoadCursorW(nullptr,IDC_ARROW);wc.hbrBackground=GetSysColorBrush(COLOR_WINDOW);
            RegisterClassW(&wc);
            POINT pt{};GetCursorPos(&pt);
            MONITORINFO info{};info.cbSize=sizeof(info);
            GetMonitorInfoW(MonitorFromPoint(pt,MONITOR_DEFAULTTONEAREST),&info);
            RECT r=info.rcWork;
            int w=r.right-r.left,h=r.bottom-r.top;
            hwnd=CreateWindowExW(0,wc.lpszClassName,L"CoolCat · 桌面破坏赛",WS_OVERLAPPEDWINDOW,
                 r.left+w/20,r.top+h/20,w*9/10,h*9/10,nullptr,nullptr,wc.hInstance,this);
            if(!hwnd) return failure();
        }
        ShowWindow(hwnd,IsIconic(hwnd)?SW_RESTORE:SW_SHOW);
        SetForegroundWindow(hwnd);
        if(!loading && !controller) startLoading();
        layout();sent=-1;sync();
    }
    void sync() override {
        if(!ready || !visible()) return;
        auto state=client.connected?client.battle.find("breaker"):nullptr;
        double now=state&&state->find("now")?state->find("now")->asDouble().value_or(0):0;
        if(sent==now) return;
        sent=now;
        post(Json::object().set("state",state?*state:Json{}));
    }
};
}
