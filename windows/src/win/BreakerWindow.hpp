#pragma once
#include <windows.h>
#include <shlwapi.h>
#include <WebView2.h>
#include "../core/CloudVisitClient.hpp"
#include <atomic>
#include <memory>
#include <string>

namespace coolcat {
namespace breakerweb {
// The SDK's WRL convenience wrappers are not available with MinGW.
template<class I,class A,class B>
struct Handler final : I {
    std::atomic<ULONG> refs{1};
    std::function<void(A,B)> fn;
    IID iid{};
    Handler(const wchar_t* guid,std::function<void(A,B)> cb):fn(std::move(cb)) {
        IIDFromString(guid,&iid);
    }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** out) override {
        if(!out) return E_POINTER;
        *out=nullptr;
        if(id!=IID_IUnknown && id!=iid) return E_NOINTERFACE;
        *out=static_cast<I*>(this); AddRef(); return S_OK;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override {
        auto n=--refs;
        if(!n) delete this;
        return n;
    }
    HRESULT STDMETHODCALLTYPE Invoke(A a,B b) override { fn(a,b); return S_OK; }
};
using Environment=Handler<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler,HRESULT,ICoreWebView2Environment*>;
using Controller=Handler<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,HRESULT,ICoreWebView2Controller*>;
using Message=Handler<ICoreWebView2WebMessageReceivedEventHandler,ICoreWebView2*,ICoreWebView2WebMessageReceivedEventArgs*>;
using Navigation=Handler<ICoreWebView2NavigationStartingEventHandler,ICoreWebView2*,ICoreWebView2NavigationStartingEventArgs*>;
inline std::string fromWide(PCWSTR value) {
    int n=WideCharToMultiByte(CP_UTF8,0,value,-1,nullptr,0,nullptr,nullptr);
    if(n<=0 || n>16384) return {};
    std::string s(n,0);
    WideCharToMultiByte(CP_UTF8,0,value,-1,s.data(),n,nullptr,nullptr);
    s.pop_back();
    return s;
}
}

class BreakerWindow : public std::enable_shared_from_this<BreakerWindow> {
    HWND hwnd=nullptr;
    ICoreWebView2Controller* controller=nullptr;
    ICoreWebView2* web=nullptr;
    CloudVisitClient& client;
    std::function<void()> shop;
    std::wstring folder;
    const std::wstring page=L"https://garage.coolcat.invalid/index.html";
    bool loading=false,ready=false;
    double sent=-1;

    void layout() {
        if(!controller) return;
        RECT r{};
        GetClientRect(hwnd,&r);
        controller->put_Bounds(r);
        controller->put_IsVisible(visible());
    }
    static LRESULT CALLBACK proc(HWND h,UINT msg,WPARAM w,LPARAM l) {
        if(msg==WM_NCCREATE)
            SetWindowLongPtrW(h,GWLP_USERDATA,LONG_PTR(reinterpret_cast<CREATESTRUCTW*>(l)->lpCreateParams));
        auto self=reinterpret_cast<BreakerWindow*>(GetWindowLongPtrW(h,GWLP_USERDATA));
        if(self && self->hwnd) switch(msg) {
            case WM_CLOSE: self->hide();return 0;
            case WM_SIZE: self->layout();return 0;
            case WM_MOVE: if(self->controller) self->controller->NotifyParentWindowPositionChanged();break;
            case WM_DPICHANGED: {
                auto r=reinterpret_cast<RECT*>(l);
                SetWindowPos(h,nullptr,r->left,r->top,r->right-r->left,r->bottom-r->top,SWP_NOZORDER|SWP_NOACTIVATE);
                return 0;
            }
            case WM_SETFOCUS: if(self->controller) self->controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);break;
        }
        return DefWindowProcW(h,msg,w,l);
    }
    void failure() {
        loading=ready=false;
        if(controller) {controller->Close();controller->Release();controller=nullptr;}
        if(web) {web->Release();web=nullptr;}
        hide();
        MessageBoxW(nullptr,L"请完整解压客户端，并安装 Microsoft Edge WebView2 运行时后再打开战车工坊。",
                    L"桌面破坏赛",MB_OK|MB_ICONINFORMATION);
    }
    void post(const Json& value) {
        if(!web || !ready) return;
        auto json=value.dump();
        if(!json) return;
        int n=MultiByteToWideChar(CP_UTF8,0,json->c_str(),-1,nullptr,0);
        if(n<=0) return;
        std::wstring out(n,0);
        MultiByteToWideChar(CP_UTF8,0,json->c_str(),-1,out.data(),n);
        web->PostWebMessageAsJson(out.c_str());
    }
    void receive(ICoreWebView2WebMessageReceivedEventArgs* event) {
        LPWSTR source=nullptr,raw=nullptr;
        if(FAILED(event->get_Source(&source))) return;
        bool allowed=source && page==source;
        CoTaskMemFree(source);
        if(!allowed || FAILED(event->TryGetWebMessageAsString(&raw)) || !raw) return;
        auto req=Json::parse(breakerweb::fromWide(raw));
        CoTaskMemFree(raw);
        if(!req || !req->isObject()) return;
        auto op=cloudjson::text(*req,"action");
        if(op=="ready") { ready=true;sent=-1;sync();return; }
        if(op=="shop") { shop();return; }
        if(op!="invite" && op!="accept" && op!="decline" && op!="bet" && op!="replay") return;
        Json body=Json::object();
        body.set("op","breaker").set("action",op);
        for(auto key:{"peer","car","id","side","stake"}) if(auto value=req->find(key)) body.set(key,*value);
        auto seq=cloudjson::integer(*req,"seq");
        if(!client.connected || !client.battle.isObject()) {sent=-1;sync();return;}
        client.battleCommand(body,[weak=weak_from_this(),seq](const Json& reply){
            if(auto self=weak.lock()) {
                Json envelope=Json::object();
                envelope.set("seq",seq).set("reply",reply.isObject()?reply:Json::object().set("error",self->client.status));
                self->post(envelope);
            }
        });
    }
    void configure(ICoreWebView2Controller* c) {
        loading=false;
        if(!c || FAILED(c->get_CoreWebView2(&web)) || !web) return failure();
        controller=c;c->AddRef();
        layout();
        ICoreWebView2Settings* settings=nullptr;
        if(SUCCEEDED(web->get_Settings(&settings))) {
            settings->put_AreDevToolsEnabled(FALSE);
            settings->put_AreDefaultContextMenusEnabled(FALSE);
            settings->put_AreHostObjectsAllowed(FALSE);
            settings->Release();
        }
        // Use a stable, offline origin, including when the installation path
        // contains spaces or CJK characters. Expose the garage directory only.
        IID version{};
        IIDFromString(L"{A0D6DF20-3B92-416D-AA0C-437A9C727857}",&version);
        ICoreWebView2_3* host=nullptr;
        if(FAILED(web->QueryInterface(version,reinterpret_cast<void**>(&host)))) return failure();
        HRESULT mapped=host->SetVirtualHostNameToFolderMapping(L"garage.coolcat.invalid",folder.c_str(),
            COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY);
        host->Release();
        if(FAILED(mapped)) return failure();
        EventRegistrationToken token{};
        auto nav=new breakerweb::Navigation(L"{9adbe429-f36d-432b-9ddc-f8881fbd76e3}",
            [weak=weak_from_this()](auto,auto event){
                auto self=weak.lock();
                LPWSTR url=nullptr;
                if(FAILED(event->get_Uri(&url)) || !url || !self || self->page!=url) event->put_Cancel(TRUE);
                else self->ready=false;
                CoTaskMemFree(url);
            });
        auto rc=web->add_NavigationStarting(nav,&token);
        nav->Release();
        if(FAILED(rc)) return failure();
        auto message=new breakerweb::Message(L"{57213f19-00e6-49fa-8e07-898ea01ecbd2}",
            [weak=weak_from_this()](auto,auto event){if(auto self=weak.lock()) self->receive(event);});
        rc=web->add_WebMessageReceived(message,&token);
        message->Release();
        if(FAILED(rc) || FAILED(web->Navigate(page.c_str()))) return failure();
    }
    void init() {
        wchar_t path[32768]{},local[MAX_PATH]{};
        if(!GetModuleFileNameW(nullptr,path,32768) ||
           !GetEnvironmentVariableW(L"LOCALAPPDATA",local,MAX_PATH)) return failure();
        std::wstring dir(path);
        dir.resize(dir.find_last_of(L"\\/")+1);
        folder=dir+L"Breaker";
        if(GetFileAttributesW((folder+L"\\index.html").c_str())==INVALID_FILE_ATTRIBUTES) return failure();
        static auto dll=LoadLibraryExW((dir+L"WebView2Loader.dll").c_str(),nullptr,
            LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);
        auto create=dll?reinterpret_cast<decltype(&CreateCoreWebView2EnvironmentWithOptions)>(
            GetProcAddress(dll,"CreateCoreWebView2EnvironmentWithOptions")):nullptr;
        if(!create) return failure();
        auto env=new breakerweb::Environment(L"{4e8a3389-c9d8-4bd2-b6b5-124fee6cc14d}",
            [weak=weak_from_this()](HRESULT hr,ICoreWebView2Environment* e){
                auto self=weak.lock();
                if(!self) return;
                if(FAILED(hr)||!e) return self->failure();
                auto cb=new breakerweb::Controller(L"{6c4819f3-c9b7-4260-8127-c9f5bde7f68c}",
                    [weak](HRESULT result,auto c){if(auto s=weak.lock())s->configure(SUCCEEDED(result)?c:nullptr);});
                hr=e->CreateCoreWebView2Controller(self->hwnd,cb);
                cb->Release();
                if(FAILED(hr)) self->failure();
            });
        loading=true;
        auto hr=create(nullptr,(std::wstring(local)+L"\\CoolCat\\BreakerWeb").c_str(),nullptr,env);
        env->Release();
        if(FAILED(hr)) failure();
    }
public:
    BreakerWindow(CloudVisitClient& cloud,std::function<void()> shop):client(cloud),shop(std::move(shop)) {}
    ~BreakerWindow(){
        if(controller) {controller->Close();controller->Release();controller=nullptr;}
        if(web) web->Release();
        if(hwnd) DestroyWindow(hwnd);
    }
    bool visible() const { return hwnd && IsWindowVisible(hwnd) && !IsIconic(hwnd); }
    void hide(){ if(hwnd) ShowWindow(hwnd,SW_HIDE);layout(); }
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
        if(!loading && !controller) init();
        layout();sent=-1;sync();
    }
    void sync(){
        if(!ready || !visible()) return;
        auto state=client.connected?client.battle.find("breaker"):nullptr;
        double now=state&&state->find("now")?state->find("now")->asDouble().value_or(0):0;
        if(sent==now) return;
        sent=now;
        post(Json::object().set("state",state?*state:Json{}));
    }
};
}
