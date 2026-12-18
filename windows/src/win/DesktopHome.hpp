#pragma once
#include "../core/Home.hpp"
#include "GdiplusCanvas.hpp"
#include "MarketWindow.hpp"
#include <filesystem>
#include <fstream>
#include <windowsx.h>

namespace coolcat {
class DesktopHome {
    using string=std::string;
    using Path=std::filesystem::path;
    using Action=std::function<void()>;
    using Graphics=Gdiplus::Graphics;
    using Bitmap=Gdiplus::Bitmap;
    using Ink=Gdiplus::Color;
    static constexpr int W=home::room.width,H=home::room.height;
    CloudVisitClient& cloud;

    home::State state;
    Path folder;
    Json history;
    HWND window=nullptr;
    int64_t generation=0;
    bool loaded=false,busy=false,reading=false,blocked=false;
    double next=0,retry=0,started=-10,bite=0,now=0,readAt=0;
    string action,note,lastBout,preview;
    double lightUntil=0,previewUntil=0;
    unsigned light=0;
    int drag=-1;
    std::map<string,std::unique_ptr<Bitmap>> images;

    static std::wstring wide(const string& s) {
        int count=MultiByteToWideChar(CP_UTF8,0,s.c_str(),-1,nullptr,0);
        std::wstring result(count,0);
        if(count) MultiByteToWideChar(CP_UTF8,0,s.c_str(),-1,result.data(),count);
        return result;
    }
    static string number(int64_t n) { return std::to_string(n); }
    bool active() const { return window && IsWindowVisible(window); }
    bool online() const { return state.uid && cloud.connected && cloud.user.id==state.uid && cloud.battle.find("wallet"); }
    bool current(int64_t serial) const { return generation==serial && state.uid==cloud.user.id && !blocked; }
    bool save() {
        if(blocked || !loaded) return false;
        auto encoded=state.data.dump();
        auto tmp=folder/L"home.tmp",target=folder/L"home.json";
        std::error_code ec;
        std::filesystem::create_directories(folder,ec);
        if(!ec && encoded) {
            std::ofstream out(tmp,std::ios::binary|std::ios::trunc);
            out<<*encoded;
            out.close();
            if(out && MoveFileExW(tmp.c_str(),target.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)) return true;
        }
        blocked=true;
        note="存档写入失败，暂停交易，请检查磁盘后重启";
        return false;
    }
    void load(int64_t uid) {
        if(loaded) market.hide();
        generation++;
        state=home::State(uid);
        history=Json{};
        images.clear();
        busy=reading=blocked=false;
        note.clear();
        action.clear();
        lastBout.clear();
        lightUntil=previewUntil=0;
        started=-10;
        drag=-1;
        retry=readAt=bite=0;
        loaded=true;
        wchar_t local[MAX_PATH]{};
        auto len=GetEnvironmentVariableW(L"LOCALAPPDATA",local,MAX_PATH);
        if(!len || len>=MAX_PATH) blocked=true;
        else {
            folder=Path(local)/L"CoolCat"/L"Home"/std::to_wstring(uid);
            std::error_code ec;
            auto file=folder/L"home.json";
            if(std::filesystem::exists(file,ec)) {
                std::ifstream input(file,std::ios::binary);
                if(!input || !state.restore(string(std::istreambuf_iterator<char>(input),{}))) blocked=true;
            }
            if(ec) blocked=true;
        }
        if(blocked) note="无法读取小家存档，已暂停写入";
    }
    void readHistory() {
        if(!online() || reading) return;
        reading=true;
        readAt=now+45;
        cloud.battleCommand(Json::object().set("op","paw").set("kind","history"),
          [this,g=generation](const Json& j) {
            if(generation!=g) return;
            reading=false;
            if(!current(g)) return;
            if(j.find("entries")) history=j;
        });
    }
    void flush() {
        if(!online() || busy || state.queue().empty() || now<retry) return;
        auto cmd=state.queue().front();
        busy=true;
        cloud.battleCommand(cmd,[this,g=generation,id=cloudjson::text(cmd,"event"),kind=cloudjson::text(cmd,"kind")](const Json& j){
            if(generation!=g) return;
            busy=false;
            if(!current(g)) return;
            if(!state.settle(id,j,std::time(nullptr))) { retry=now+5; note="连接中断，将自动重试"; return; }
            if(kind!="activity" || cloudjson::boolean(j,"declined"))
                note=cloudjson::boolean(j,"declined")?cloud.status:"已完成，钱包已更新";
            readAt=0;
            save();
        });
    }
    void order(string kind,string id,const string& title) {
        int price=state.price(kind,id);
        auto g=generation;
        if(price<0 || (state.uid && !online())) { note="请先联网并确认所需材料"; return; }
        auto purchase=[this,kind,id,g,price]{
            if(!current(g) || (state.uid && !online()) || state.price(kind,id)!=price) {
                note="商品状态已变化，请重新选择";return;
            }
            if(!state.order(kind,id,std::time(nullptr))) { note="请检查余额、材料、服务端版本或待同步订单";return; }
            note=state.uid?"正在同步…":"已完成";
            if(save()) flush();
        };
        if(price) market.confirm(title,price,purchase);
        else purchase();
    }
    void animate(const string& id) { action=id; started=now; }
    void interact(int index) {
        auto id=home::catalog[index].id;
        if(!state.owns(id)) { note=home::catalog[index].name+" 尚未拥有，可到商店选购"; return; }
        if(!state.visible(id)) { menu(); return; }
        auto t=std::time(nullptr);
        if(id=="tank" || id=="box") {
            if(action!=id || !bite) {
                bite=now+1+(std::rand()%25)*0.1;
                animate(id);
                note=id=="tank"?"抛竿了，看到咬钩时再点鱼缸":"听到沙沙声，等老鼠探头再点纸箱";
                return;
            }
            bool hit=now>=bite && now<bite+1.8;
            bite=0;
            if(id=="box") {
                if(state.n("board")==6) note="纸板已满";
                else { state.stock("board"); note=hit?"捉到了！纸板 +1":"跑掉了，留下纸板 +1"; }
                state.activity(hit?"caught":"mouse",t);
            } else {
                if(hit) state.landFish(std::rand()%6,t);
                note=hit?"钓到了！多余的重复鱼可制成鱼料":"收竿太早，再试一次吧";
            }
        } else {
            bite=0;
            bool tend=id=="fountain" || id=="garden" || id=="litter";
            state.activity(id=="dish"?"care":tend?"tend":"play",t);
            note="小猫正在使用"+home::catalog[index].name;
        }
        animate(id);
        save();
    }
    Path photo(const string& id) const { return folder/(std::wstring(id.begin(),id.end())+L".png"); }
    void capture() {
        auto v=cloudjson::array(state.data,"photos");
        if(v.size()>=100) { note="相册已满，请移除未冲印的照片"; return; }
        Bitmap image(W,290);
        { Graphics g(&image); g.TranslateTransform(0,-36); scene(g); }
        CLSID png{0x557cf406,0x1a04,0x11d3,{0x9a,0x73,0x00,0x00,0xf8,0x1e,0xf3,0x2e}};
        auto id=cloudjson::uuid();
        if(image.Save(photo(id).c_str(),&png,nullptr)!=Gdiplus::Ok) { note="照片保存失败"; return; }
        v.insert(v.begin(),id);
        state.data.set("photos",v);
        note="已拍下小家，可在相册冲印";
        save();
    }
    void display(const string& id) {
        state.exhibit(id);
        images.clear();
        save();
    }
    int slot(int i) const {
        auto pos=state.n("slot."+number(i));
        return pos>=1 && pos<=12?int(pos)-1:i;
    }
    int hit(int x,int y) const {
        if(x<0 || x>=W || y<140 || y>=320) return -1;
        for(int i=0;i<12;i++) if(slot(i)==(y-140)/90*6+x/86) return i;
        return -1;
    }
    void drop(int end) {
        int from=drag;
        drag=-1;
        ReleaseCapture();
        if(end<0 || from<0 || blocked) return;
        if(end==from) { interact(end); return; }
        int a=slot(from), b=slot(end);
        state.data.set("slot."+number(from),b+1).set("slot."+number(end),a+1);
        save();
    }
    static void label(Graphics& g,const string& s,int x,int y,int size=13,unsigned color=0xff513727) {
        Gdiplus::Font font(L"Microsoft YaHei UI",float(size),Gdiplus::FontStyleRegular,Gdiplus::UnitPixel);
        Gdiplus::SolidBrush ink{Ink(color)};
        g.DrawString(wide(s).c_str(),-1,&font,Gdiplus::PointF(float(x),float(y)),&ink);
    }
    void scene(Graphics& g) {
        g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        auto box=[&](int x,int y,int w,int h,unsigned c) {
            Gdiplus::SolidBrush brush{Ink(c)}; g.FillRectangle(&brush,x,y,w,h);
        };
        auto oval=[&](int x,int y,int w,int h,unsigned c) {
            Gdiplus::SolidBrush brush{Ink(c)}; g.FillEllipse(&brush,x,y,w,h);
        };
        auto line=[&](int x,int y,int u,int v,unsigned c,int width=2) {
            Gdiplus::Pen pen{Ink(c),float(width)}; g.DrawLine(&pen,x,y,u,v);
        };
        constexpr unsigned wood=0xffb26c47, light=0xffffd590, dark=0xff704231, milk=0xfffff6dd, blue=0xff69bad2;
        auto skin=arcadeSkin(g,CatSettings::shared().shortcutTheme);
        auto colors=ccMarketColors(skin.theme);
        box(0,36,W,290,0xff000000|colors.rail);
        box(0,138,W,188,0xff000000|colors.base);
        for(int i=0;i<2;i++) box(0,221+i*90,W,8,0xff000000|colors.shadow);
        for(int i=0;i<16;i++) ccRound(skin,i*32,36,33,10,5,i%2?colors.trim:colors.awning,colors.edge,1);
        for(int i=0;i<5;i++) ccMarketStar(skin,33+95*i,74+23*(i%3),6,colors.awning);
        int x=24;
        for(auto& v:cloudjson::array(state.data,"display")) {
            if(!v.asString()) continue;
            auto id=*v.asString();
            box(x,51,116,73,wood);
            box(x+4,55,108,65,milk);
            if(home::validID(id)) {
                auto& img=images[id];
                if(!img) img=std::make_unique<Bitmap>(photo(id).c_str());
                if(img->GetLastStatus()==Gdiplus::Ok) g.DrawImage(img.get(),x+4,56,108,63);
            } else {
                label(g,state.str("title."+id),x+8,63,12);
                label(g,state.str("score."+id),x+8,87,12);
            }
            x+=127;
        }
        double elapsed=now-started;
        bool engaged=elapsed>=0 && elapsed<3.6;
        int bob=int(std::sin(now*6)*4);
        for(int i=0;i<12;i++) {
            const auto& item=home::catalog[i];
            int x=43+slot(i)%6*86,y=200+slot(i)/6*90;
            if(!state.visible(item.id)) {
                label(g,state.owns(item.id)?"已收起":item.name+" · "+number(item.price),x-37,y-20,11,0xff000000|colors.soft);
                continue;
            }
            bool up=state.owns("up."+item.id),use=engaged && action==item.id;
            string theme=now<previewUntil?preview:state.str("theme."+item.id);
            unsigned paint=theme=="theme.night"?0xff6b67ac:theme=="theme.forest"?0xff579575:
                theme=="theme.cream"?0xffffbc77:0xffdf806c;
            if(theme=="theme.night" && (i==0 || i==2) && now<lightUntil && !state.n("mute"))
                oval(x-37,y-51,74,58,light);
            oval(x-32,y-8,64,12,0x33884a36);
            if(i==0) {
                bool bubbles=state.n("bubbles")>std::time(nullptr);
                oval(x-31,y-44,62,44,milk); oval(x-28,y-39,56,37,blue);
                box(x-26,y-44,52,5,paint);
                int j=0;
                for(auto& f:cloudjson::array(state.data,"tank")) {
                    int u=x+int(std::sin(now+j)*(bubbles?9:18));
                    int v=y-33+6*j++;
                    oval(u-5,v,10,6,f.asInt64().value_or(0)%2?light:0xffff775b);
                    oval(u+3,v+1,5,4,milk);
                }
                if(bubbles) for(int k=0;k<6;k++) oval(x-17+6*k,y-5-int(std::fmod(now*15+k*8,31)),4,4,milk);
            } else if(i==1) {
                box(x-26,y-36,52,36,wood);
                box(x-28,y-33,56,27,light);
                box(x-8,y-32,16,13,paint);
                if(up) box(x-18,y-48,36,12,paint);
                if(action=="box" && bite && now>=bite) {
                    oval(x-8,y-53,16,15,dark); oval(x-10,y-56,7,7,dark); oval(x+3,y-56,7,7,dark);
                }
            } else if(i==2 || i==3 || i==8) {
                if(i==8) { box(x-23,y-32,46,23,milk); if(up) oval(x-26,y-46,52,24,paint); }
                oval(x-30,y-25,60,25,paint);
                oval(x-25,y-24,50,13,i==3?wood:milk);
                if(i==2) oval(x-26,y-34,24,19,light);
                if(i==3 && up) oval(x+12,y-22,17,10,light);
            } else if(i==4) {
                if(use) x+=bob*2;
                oval(x-19,y-38,38,38,paint);
                for(int k=0;k<4;k++) line(x-16+k*6,y-17-k*5,x-5+k*6,y-5-k*5,milk);
                line(x,y-3,x+32,y-1,paint,3);
            } else if(i==5) {
                line(x,y-12,x-6,y-44,0xff487f43,4);
                oval(x-14,y-54,17,17,paint); oval(x+1,y-38,17,9,0xff62954e);
                box(x-15,y-19,30,19,wood); box(x-18,y-22,36,6,paint);
                if(action=="bouquet" && engaged) {
                    oval(x+7,y-48+bob,13,10,0xffde68a5); oval(x+17,y-49+bob,11,11,blue);
                }
            } else if(i==6 || i==11) {
                box(x-26,y-7,52,7,paint);
                box(x-7,y-48,14,42,wood);
                for(int k=0;k<7;k++) line(x-7,y-46+k*5,x+7,y-42+k*5,light);
                if(i==11 || up) box(x-23,y-53,46,7,paint);
                if(i==11) box(x+5,y-26,24,5,milk);
            } else if(i==7) {
                oval(x-26,y-26,52,26,paint); oval(x-24,y-27,48,14,blue);
                for(int k=0;k<(up?2:1);k++) line(x+9*k,y-22,x+9*k,y-41+bob,blue,4);
            } else if(i==9) {
                line(x-24,y,x+8,y-53,wood,4); line(x+8,y-53,x+18+bob,y-22,dark);
                oval(x+9+bob,y-25,19,13,paint);
            } else {
                box(x-20,y-36,42,36,paint); oval(x+5,y-36,31,36,paint);
                oval(x-33,y-36,32,36,light); oval(x-29,y-32,24,28,dark);
                if(up) oval(x+4,y-30,15,14,dark);
            }
            label(g,item.name+(up?" ✦":""),x-24,y+3,12,0xff000000|colors.ink);
        }
        CatRenderer::WalkerPose pose;
        pose.time=float(now);
        pose.facing=-1;
        pose.pose=RoamPose::sit;
        int cx=451,cy=137;
        if(engaged) {
            bool upgraded=state.owns("up."+action);
            auto u=float(elapsed/3.6);
            if(action=="bed") {
                pose.pose=RoamPose::curl; pose.curl=1; pose.asleep=true;
                if(upgraded && u>0.5) pose.facing=1;
            } else if(action=="dish" && upgraded && u>0.55) {
                pose.pose=RoamPose::pawShake; pose.shake=(u-.55f)/.45f;
            } else if(action=="tree" || action=="wand" || action=="paper" || action=="fold" || action=="yarn") {
                pose.pose=RoamPose::air; pose.air=std::fmod(u*3,1.f);
                cy-=int(std::sin(pose.air*3.14159)*(upgraded?27:18));
                oval(cx-48+bob,108+bob,18,18,action=="fold"?milk:0xffe86778);
                oval(cx-44+bob,111+bob,9,9,action=="paper"?blue:light);
            } else {
                pose.pose=RoamPose::crouch; pose.crouchProgress=0.6f+0.08f*bob;
                if(action=="tunnel" && upgraded) cx+=bob*4;
            }
        }
        GdiplusCanvas canvas(g);
        canvas.saveGState();
        canvas.translateBy(float(cx),float(cy));
        canvas.scaleBy(.56f,.56f);
        canvas.translateBy(-CatRenderer::walkerFeet.x,-CatRenderer::walkerFeet.y);
        CatRenderer::drawWalker(canvas,pose);
        canvas.restoreGState();
    }
    void paint() {
        PAINTSTRUCT ps{};
        auto dc=BeginPaint(window,&ps);
        RECT bounds{};
        GetClientRect(window,&bounds);
        Bitmap surface(bounds.right,bounds.bottom);
        {
            Graphics g(&surface);
            g.ScaleTransform(bounds.right/float(W),bounds.bottom/float(H));
            g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
            auto skin=arcadeSkin(g,CatSettings::shared().shortcutTheme);
            auto c=ccMarketColors(skin.theme);
            g.Clear(Ink(0xff000000|c.card));
            ccRound(skin,0,0,W,36,0,c.band,0,0);
            if(!blocked) scene(g);
            label(g,(state.uid?string("小聚"):string("本机"))+"  ·  "+number(state.n("balance"))+" 爪币     今日 "+
                number(state.n("earned"))+"/24    爪印 "+number(state.n("stamps"))+"/5",10,8,14,skin.theme?0xff000000|c.ink:0xffffffff);
            ccMarketTile(skin,365,4,48,25,0,0,0);
            ccMarketTile(skin,421,4,87,25,1,0,0);
            label(g,"拍照",374,7,13,0xff000000|c.ink);
            label(g,"商店",451,7,13,0xff000000|c.buttonInk);
            auto hint=bite && now>=bite?(action=="box"?"探头了！点击纸箱":"咬钩了！点击鱼缸"):note;
            label(g,hint.empty()?"点击家具互动，拖动换位，右键打开菜单":hint,11,333,13,0xff000000|c.ink);
            auto wish=state.str("wish");
            string info="纸板 "+number(state.n("board"))+"   鱼料 "+number(state.n("feed"))+"   猫草 "+number(state.n("grass"));
            for(auto& item:home::catalog) if(item.id==wish) info+="     心愿 · "+item.name+" "+number(item.price)+" 币";
            if(!state.queue().empty()) info+="    待同步 "+number(state.queue().size());
            label(g,info,11,360,12,0xff000000|c.soft);
        }
        { Graphics g(dc); g.DrawImage(&surface,0,0,bounds.right,bounds.bottom); }
        EndPaint(window,&ps);
    }
    double marketRefresh=0;
    void changeStyle(const string& id,const string& theme) {
        previewUntil=0;
        for(auto& item:home::catalog) if(item.upgrade && (id.empty() || item.id==id))
            state.data.set("theme."+item.id,theme);
        save();
    }
    static string entryName(const Json& e) {
        auto id=cloudjson::text(e,"item"),kind=cloudjson::text(e,"kind");
        static const std::map<string,string> names={{"open","初次打开"},{"care","照顾"},{"catch","钓鱼"},{"mouse","捕鼠"},
            {"caught","捉到老鼠"},{"play","陪玩"},{"tend","照料"},{"trip","探险"},{"stamp","五枚爪印"},{"print","冲印"},
            {"arena","八角笼"},{"race","破坏赛参赛与首胜"},{"raceBet","破坏赛押注"},{"fish","购买鱼干"},{"frame","装裱"},{"collect","收藏"}};
        for(auto& item:home::catalog) if(id==item.id || id=="up."+item.id) return item.name+(id==item.id?"":"升级");
        for(auto& item:home::recipes) if(id==item.id) return item.name;
        return names.count(kind)?names.at(kind):names.count(id)?names.at(id):id;
    }
    MarketWindow market;
    MarketWindow::Model shopModel(int tab) {
        using Button=MarketWindow::Button;
        MarketWindow::Model m;
        auto& rows=m.items;
        auto serial=generation;
        auto enabled=[&](string title,Action click,bool allow=true) {
            return Button{title,!allow?Action{}:Action([this,click,serial]{if(current(serial)) click();})};
        };
        auto offer=[&](string kind,string id,string name,string title) {
            int cost=state.price(kind,id);
            auto funds=state.n("balance");
            bool ready=(!state.uid || online()) && state.queue().empty() && cost>=0;
            if(state.uid && (kind=="print" || kind=="use") && !state.n("craftVersion")) ready=false;
            if(cost>funds) title="差 "+number(cost-funds)+" 币";
            return enabled(title,[=]{order(kind,id,name);},ready && funds>=cost);
        };
        auto wish=[&](string id,bool heart=false) {
            bool selected=state.str("wish")==id;
            return enabled(heart?(selected?"♥":"♡"):(selected?"取消心愿":"设心愿"),[=]{
                state.data.set("wish",selected?"":id);save();
            });
        };
        m.balance=int(state.n("balance"));
        m.earned=int(state.n("earned"));
        m.stamps=int(state.n("stamps"));
        m.account=!state.uid?"本机钱包":online()?"小聚钱包":"小聚 · 离线";
        for(auto& item:home::catalog) {
            const auto goal=state.str("wish");
            if(goal!=item.id && goal!="up."+item.id) continue;
            int price=goal==item.id?item.price:item.upgrade;
            m.account=item.name+(goal==item.id?"":"升级")+(m.balance>=price?"已攒够":"还差 "+number(price-m.balance)+" 币");
        }
        static const char* tips[]={"点击心形设置心愿，所有家具永久保留","升级会解锁新造型与互动，不影响日常奖励",
            "在小窝内右键可逐件混搭","捕鼠得纸板，重复鱼换鱼料，探险可带回猫草","只用于正式赛，购买不会自动下注",
            "照片保存在本机，冲印后可反复展示","收藏免费，每张战报只需装裱一次","最近 100 笔收支"};
        m.notice=state.queue().empty() ? (note.empty()?tips[tab]:note) : "正在等待同步 · "+number(state.queue().size())+" 笔";
        if(blocked) { m.notice=note;return m; }
        if(tab<=2) {
            for(size_t i=0;i<home::catalog.size();i++) {
                auto item=home::catalog[i];
                auto id=item.id,name=item.name;
                bool theme=id.rfind("theme.",0)==0;
                if(tab==0 && !theme && item.price) {
                    if(!state.owns(id)) rows.push_back({name,number(item.price)+" 爪币",int(i),
                        offer("buy",id,name,"购买"),{},wish(id,true)});
                    else if(id=="shelf") rows.push_back({name,"可同时展示三张",12,{"已拥有",{}}});
                    else rows.push_back({name,"已拥有",int(i),enabled(state.visible(id)?"收起":"摆放",[=]{
                        state.data.set("hide."+id,state.visible(id)?1:0);save();
                    })});
                }
                if(tab==1 && item.upgrade) {
                    auto key="up."+id;
                    bool owned=state.owns(id), upgraded=state.owns(key);
                    static const char* effects[]={"全景灯光与五条鱼","双层纸堡","翻身睡姿","餐后抬爪","彩色毛线球","双株花盆",
                        "立式抓板","双水柱","小屋造型","腾空扑击","弯管侧窗","高处观察"};
                    auto buy=offer("buy",key,"升级"+name,number(item.upgrade)+" 币升级");
                    rows.push_back({name,effects[i],int(i),!owned?enabled("去家具页",[this]{market.show(0);}):
                        upgraded?Button{"已升级",{}}:buy,owned&&!upgraded?wish(key):Button{}});
                }
                if(tab==2 && theme) {
                    auto apply=enabled("整套应用",[=]{ changeStyle("",id); });
                    rows.push_back({name,number(item.price)+" 爪币 · 全部家具适用",int(i==13?2:i==14?5:0),
                        state.owns(id)?apply:offer("buy",id,name,"购买"),enabled("试用 10 秒",[=]{
                            show();
                            preview=id; previewUntil=now+10;
                        })});
                }
            }
            if(tab==2) {
                rows.push_back({"原有搭配","所有家具恢复原色",4,enabled("恢复",[this]{changeStyle("","");})});
                if(state.owns("theme.night")) rows.push_back({"赛果灯","比赛揭晓后亮 3 秒",0,
                    enabled(state.n("mute")?"开启":"关闭",[this]{state.data.set("mute",state.n("mute")?0:1);save();})});
            }
        } else if(tab==3) {
            for(auto& r:home::recipes)
                rows.push_back({r.name,r.material+" ×1 · 有 "+number(state.n(r.stock))+" 份",r.id=="paper"?4:r.id=="bubbles"?0:5,
                    offer("use",r.id,r.name+" · "+r.material+" ×1",number(r.price)+" 币制作")});
            rows.push_back({"材料加工","纸板 "+number(state.n("board"))+" · 重复鱼 "+number(state.n("spares")),1,
                enabled("折纸球",[this]{if(state.fold(std::time(nullptr))) {animate("fold");save();}},
                    !bite && state.n("board") && state.queue().empty()),
                enabled("换鱼料",[this]{if(state.convertFish()) save();},state.n("spares") && state.n("feed")<6)});
            auto due=state.n("due"),t=int64_t(std::time(nullptr));
            auto trip=[this](string id){note=state.trip(std::time(nullptr),id)?"探险已更新":"请先腾出材料空间";save();};
            rows.push_back({"探险",!due?"10 分钟后带回材料":due>t?"还需 "+number(due-t)+" 秒":"材料已送达",11,
                enabled(due?"领取":"找猫草",[trip]{trip("grass");},due<=t),due?Button{}:enabled("找纸板",[trip]{trip("board");})});
        } else if(tab==4) {
            if(!online()) rows.push_back({"请先连接小聚","登录后可用爪币购买正式小鱼干",13});
            else {
                auto left=3-state.n("bought");
                rows.push_back({"正式鱼干罐 · "+number(cloudjson::integer(cloud.battle,"fish"))+" 条",
                    "今日还可买 "+number(left)+" 条 · 正式赛奖励 "+number(state.n("bets"))+"/2 场",13});
                for(int i=1;i<=3;i++) {
                    auto title="小鱼干 × "+number(i);
                    rows.push_back({title,i>left?"已超今日额度":"每条 8 爪币",13,offer("fish",number(i),title,number(8*i)+" 币购买")});
                }
            }
        } else if(tab==5) {
            rows.push_back({"小窝相册","最多保存 100 张",14,enabled("拍照",[this]{show();capture();}),
                enabled("收起相框",[this]{display("");})});
            int count=int(cloudjson::array(state.data,"photos").size());
            for(auto& v:cloudjson::array(state.data,"photos")) {
                auto id=*v.asString();
                bool framed=state.n("print."+id)!=0;
                rows.push_back({"照片 "+number(count--),framed?"已冲印":"冲印后可展示",14,
                    framed?enabled("展示",[=]{display(id);show();}):offer("print",id,"冲印照片","冲印 12 币"),
                    enabled("查看照片",[=]{ShellExecuteW(market.hwnd,L"open",photo(id).c_str(),nullptr,nullptr,SW_SHOWNORMAL);})});
            }
        } else if(tab==6) {
            for(auto& r:cloudjson::array(history,"reports")) {
                auto id=cloudjson::text(r,"id");
                string winner=cloudjson::integer(r,"winner")?"蓝方获胜":"红方获胜";
                if(cloudjson::boolean(r,"minority")) winner+=" · 少数派";
                string score=number(cloudjson::integer(r,"red"))+" : "+number(cloudjson::integer(r,"blue"))+" 鱼干";
                bool framed=home::contains(history,"frames",id),saved=home::contains(history,"saved",id);
                auto displayReport=enabled("展示",[=]{
                    state.data.set("title.r"+id,winner).set("score.r"+id,score);
                    display("r"+id);show();
                });
                rows.push_back({winner,score+" · +"+number(cloudjson::integer(r,"coins"))+" 币",12,framed?displayReport:
                    saved?offer("frame",id,winner,"装裱 12 币"):offer("collect",id,winner,"收藏")});
            }
            if(rows.empty()) rows.push_back({online()?"暂无战报":"请先连接小聚","正式赛揭晓后可收藏战报",12});
        } else {
            for(auto& e:cloudjson::array(state.uid?history:state.data,"entries")) {
                auto delta=cloudjson::integer(e,"delta");
                rows.push_back({entryName(e)+"  "+(delta>0?"+":"")+number(delta),"余额 "+number(cloudjson::integer(e,"balance")),15});
            }
            if(rows.empty()) rows.push_back({"暂无收支记录","打开小窝可开始累积爪币",15});
        }
        return m;
    }
    void menu() {
        if(blocked || !loaded || !current(generation)) return;
        auto g=generation;
        HMENU root=CreatePopupMenu();
        std::vector<Action> commands;
        auto add=[&](HMENU parent,const string& name,Action fn={},bool enable=true) {
            commands.push_back(fn);
            AppendMenuW(parent,MF_STRING|(enable && fn?0:MF_GRAYED),commands.size(),wide(name).c_str());
        };
        auto sub=[&](HMENU parent,const string& name) {
            auto m=CreatePopupMenu();
            AppendMenuW(parent,MF_POPUP,reinterpret_cast<UINT_PTR>(m),wide(name).c_str());
            return m;
        };
        add(root,"商店 · "+number(state.n("balance"))+" 爪币",[this]{showShop();});
        auto pieces=sub(root,"家具摆放与混搭");
        for(auto& item:home::catalog) {
            auto id=item.id;
            if(!item.upgrade || !state.owns(id)) continue;
            auto p=sub(pieces,item.name);
            add(p,state.visible(id)?"收起":"摆放",[=]{ state.data.set("hide."+id,state.visible(id)?1:0); save(); });
            add(p,"恢复原色",[=]{changeStyle(id,"");});
            for(auto& style:home::catalog) if(style.id.rfind("theme.",0)==0 && state.owns(style.id))
                add(p,style.name,[=]{changeStyle(id,style.id);});
        }
        add(root,"材料与探险",[this]{showShop(3);});
        add(root,"购买小鱼干",[this]{showShop(4);},online());
        auto album=sub(root,"小家相册");
        add(album,"拍照 · 仅保存在本机",[this]{capture();});
        add(album,"收起所有相框",[this]{display("");});
        int count=int(cloudjson::array(state.data,"photos").size());
        for(auto& shot:cloudjson::array(state.data,"photos")) {
            auto id=*shot.asString();
            auto p=sub(album,"照片 "+number(count--)+(state.n("print."+id)?" · 已冲印":""));
            add(p,"查看照片",[=]{
                ShellExecuteW(window,L"open",photo(id).c_str(),nullptr,nullptr,SW_SHOWNORMAL);
            });
            if(state.n("print."+id)) add(p,"展示",[=]{display(id);});
            else {
                add(p,"去相册冲印",[this]{showShop(5);});
                add(p,"移除照片",[=]{
                    if(MessageBoxW(window,L"删除这张本机照片？",L"小家相册",MB_OKCANCEL|MB_DEFBUTTON2)!=IDOK ||
                       !current(g) || !state.queue().empty() || state.n("print."+id)) return;
                    auto photos=cloudjson::array(state.data,"photos");
                    photos.erase(std::remove_if(photos.begin(),photos.end(),[&](auto& j){return *j.asString()==id;}),photos.end());
                    state.data.set("photos",photos);
                    if(save()) DeleteFileW(photo(id).c_str());
                },state.queue().empty());
            }
        }
        add(root,"八角笼战报",[this]{showShop(6);});
        add(root,"爪币流水",[this]{showShop(7);});
        add(root,"收起小家",[this]{ShowWindow(window,SW_HIDE);});
        POINT p{};
        GetCursorPos(&p);
        int cmd=TrackPopupMenu(root,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,window,nullptr);
        DestroyMenu(root);
        if(current(g) && cmd>0 && size_t(cmd)<=commands.size() && commands[cmd-1]) commands[cmd-1]();
    }
    static LRESULT CALLBACK proc(HWND wnd,UINT msg,WPARAM w,LPARAM l) {
        auto self=reinterpret_cast<DesktopHome*>(GetWindowLongPtrW(wnd,GWLP_USERDATA));
        if(msg==WM_NCCREATE) {
            self=static_cast<DesktopHome*>(reinterpret_cast<CREATESTRUCTW*>(l)->lpCreateParams);
            self->window=wnd;
            SetWindowLongPtrW(wnd,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(self));
        }
        if(self) switch(msg) {
            case WM_DPICHANGED:
                home::position(wnd,home::room,reinterpret_cast<const RECT*>(l));
                InvalidateRect(wnd,nullptr,FALSE);
                return 0;
            case WM_ERASEBKGND:return 1;
            case WM_PAINT:self->paint();return 0;
            case WM_CLOSE: ShowWindow(wnd,SW_HIDE);return 0;
            case WM_NCDESTROY:self->window=nullptr;break;
            case WM_CONTEXTMENU:self->menu();return 0;
            case WM_CAPTURECHANGED:self->drag=-1;return 0;
            case WM_LBUTTONDOWN: {
                if(self->blocked || !self->current(self->generation)) return 0;
                auto p=home::mouse(wnd,l,home::room);
                auto button=home::roomButton(p.x,p.y);
                if(button==home::RoomButton::photo) self->capture();
                else if(button==home::RoomButton::market) self->showShop();
                else if((self->drag=self->hit(p.x,p.y))>=0) SetCapture(wnd);
                return 0;
            }
            case WM_LBUTTONUP:
                if(self->drag>=0) {
                    auto p=home::mouse(wnd,l,home::room);
                    self->drop(self->hit(p.x,p.y));
                }
                return 0;
        }
        return DefWindowProcW(wnd,msg,w,l);
    }
public:
    explicit DesktopHome(CloudVisitClient& c):cloud(c) {
        market.openRoom=[this]{show();};
        market.snapshot=[this](int tab){return shopModel(tab);};
    }
    bool roomVisible() const { return active(); }
    bool shopVisible() const { return market.visible(); }
    // Only the rail toggles. An explicit menu command always brings the requested panel forward.
    void toggleNest() {
        if(active() && !market.visible()) ShowWindow(window,SW_HIDE);
        else show();
    }
    void toggleShop() {
        if(market.visible()) market.hide();
        else showShop();
    }
    void showShop(int tab=0) {
        cloud.refresh();
        if(cloud.loggedIn && !cloud.user.id) {
            MessageBoxW(nullptr,L"正在恢复小聚账号，稍后再试。",L"商店",MB_OK);
            return;
        }
        next=0;
        update(mediaTime());
        if(!blocked) note.clear();
        market.show(tab);
        next=0;
        update(mediaTime());
    }
    ~DesktopHome() { if(window) DestroyWindow(window); }
    void show() {
        cloud.refresh();
        if(cloud.loggedIn && !cloud.user.id) { MessageBoxW(nullptr,L"正在恢复小聚账号，稍后再试。",L"我的小窝",MB_OK); return; }
        next=0;
        update(mediaTime());
        if(!window) {
            WNDCLASSW cls{};
            cls.lpfnWndProc=proc;
            cls.hInstance=GetModuleHandleW(nullptr);
            cls.lpszClassName=L"CoolCat.DesktopHome";
            cls.hCursor=LoadCursorW(nullptr,IDC_ARROW);
            RegisterClassW(&cls);
            DWORD style=WS_POPUP|WS_CAPTION|WS_SYSMENU;
            DWORD ex=WS_EX_TOOLWINDOW|WS_EX_TOPMOST;
            if(!CreateWindowExW(ex,cls.lpszClassName,L"我的小窝",style,0,0,W,H,
                                nullptr,nullptr,cls.hInstance,this)) {
                home::creationError(L"我的小窝");
                return;
            }
        }
        market.hide();
        home::position(window,home::room);
        home::reveal(window);
        next=0;
        update(mediaTime());
    }
    void hide() { market.hide(); if(window) ShowWindow(window,SW_HIDE); }
    void care() {
        if(loaded && !blocked && state.uid==cloud.user.id && state.activity("care",std::time(nullptr))) save();
    }
    void update(double time) {
        if(time<next && loaded && state.uid==cloud.user.id) return;
        now=time;
        next=now+(active()?0.05:0.5);
        if(cloud.loggedIn && !cloud.user.id) { hide(); return; }
        if(!loaded || state.uid!=cloud.user.id) load(cloud.user.id);
        if(window) {
            if(active()) InvalidateRect(window,nullptr,FALSE);
            else images.clear();
        }
        if(market.visible() && now>=marketRefresh) { marketRefresh=now+0.3;market.redraw(); }
        if(blocked) return;
        bool changed=(active() || market.visible() || state.n("opened")) && online() && state.sync(*cloud.battle.find("wallet"));
        if(active() || market.visible()) {
            auto t=std::time(nullptr);
            if(state.activity("open",t)) changed=true;
            if(now>readAt) readHistory();
        }
        if(active()) {
            if(online()) for(auto& m:cloudjson::array(cloud.battle,"matches")) {
                auto elapsed=ranked::number(cloud.battle,"now")-ranked::number(m,"endsAt");
                auto id=cloudjson::text(m,"id");
                if(!m.find("winnerSide") || elapsed<0 || elapsed>4) continue;
                if(lastBout!=id) {
                    lastBout=id;
                    light=cloudjson::integer(m,"winnerSide")?0xff73a7ff:0xffff7286;
                    BOOL animate=TRUE;
                    if(SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&animate,0) && animate) lightUntil=now+3;
                }
                break;
            }
            if(bite && now>=bite+1.8) {
                if(action=="box") interact(1);
                else { bite=0; note="鱼跑掉了，点击鱼缸重新抛竿"; }
            }
            if(!bite && now-started>3.6) {
                for(auto id:{"paper","bouquet"}) if(state.n(id) && (string(id)=="paper" || state.visible("garden"))) {
                    animate(id);
                    state.data.set(id,0);
                    note=string(id)=="paper"?"小猫在追彩色纸球":"双色蝴蝶来访";
                    changed=true;
                    break;
                }
            }
        }
        if(changed && !save()) return;
        flush();
    }
};
} // namespace coolcat
