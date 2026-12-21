#pragma once
#include "../../../shared/Arcade/ArcadeArt.h"
#include "VisitCompanionWin.hpp"
#include "ShellSettings.hpp"
#include "SettingsWindow.hpp"
#include "../core/RankedArena.hpp"
#include <array>
#include <deque>
#include <ctime>
#include "WinInputEngine.hpp"
#include "PaperIcons.hpp"
#include "ArcadeSkin.hpp"

namespace coolcat {
class ArcadeDock {
    // ccDrawKey uses fixed artwork IDs, independent of the visible row order.
    enum Key { none=-1, mail=0, arena=1, visit=2, tools=3, nest=4, shop=5, breaker=6 };
    using Action = std::function<void()>;
    struct Row {
        std::string name, detail;
        int icon;
        std::string button;
        int tone;
        Action action;
    };
    VisitCompanion& visits;
    RankedArena& rankedArena;
    CloudVisitClient& cloud;
    std::function<void(SettingsPane)> settings;
    Action enable;
    VisitLayeredSurface rail, popup, announcement{true};
    VisitLayeredSurface flight{true}, ringside;
    CCWatchCard watch{};
    std::string watchID, red, blue, preferred, nextBout;
    double resultStart=0;
    std::set<std::string> skipped;
    int amount=1, watchHover=-1, watchTheme=-1;
    std::string autoInvite;

    std::unique_ptr<VisitBubbleWindow> reader;
    double openedAt=0;
    bool podium=false, showingMedals=false, showingBets=false, arenaFromMenu=false;
    int64_t viewer=0;
    double stamp=0, started=0, elapsed=0;
    std::set<std::string> seen;
    std::deque<Json> pendingNews;
    Json bulletin;

    void broadcast(const RECT& area,float dpi,double now) {
        using namespace cloudjson;
        const int64_t user=cloud.loggedIn ? cloud.user.id : 0;
        if (user!=viewer) {
            preferred.clear();
            skipped.clear();
            viewer=user;
            stamp=0;
            seen.clear();
            pendingNews.clear();
            bulletin=Json{};
            announcement.hide();
        }
        if (!user) return;
        const double serverTime=ranked::number(cloud.battle,"now");
        if (cloud.connected && serverTime && stamp!=serverTime) {
            std::set<std::string> batch;
            for (const auto& item:array(cloud.battle,"bulletins")) {
                const auto key=text(item,"key");
                if (!key.empty() && batch.insert(key).second && !seen.count(key)
                    && (stamp || serverTime-ranked::number(item,"at")<8)) pendingNews.push_back(item);
            }
            seen.swap(batch);
            stamp=serverTime;
        }
        if (bulletin.isObject() && now-started>=CCShowSeconds) {
            bulletin=Json{};
            announcement.hide();
        }
        if (!bulletin.isObject() && !pendingNews.empty()) {
            bulletin=std::move(pendingNews.front());
            pendingNews.pop_front();
            started=now;
        }
        if (!bulletin.isObject()) return;
        elapsed=now-started;
        const float scale=std::min(dpi,(area.right-area.left)/500.f);
        LONG x=std::lround((area.left+area.right)/2.f-250*scale),y=area.top+std::lround(8*scale);
        RECT rect{x,y,x+std::lround(500*scale),y+std::lround(156*scale)};
        announcement.setAlpha(float(ccBannerAlpha(elapsed)),false);
        if (announcement.render(rect,scale,[&](Canvas&){ paint(false,scale,true); }) && !announcement.isVisible())
            announcement.orderFront();
    }
    void updateWatch(const RECT& area,float dpi,float arenaUnit,bool pass,double now) {
        using namespace cloudjson;
        if (!cloud.loggedIn || !cloud.connected || !cloud.battle.isObject() ||
            (visits.busyReason && visits.busyReason()==VisitBusyReason::meeting)) return ringside.hide();
        std::set<std::string> active;
        std::vector<std::string> available;
        const Json* chosen=nullptr;
        int priority=0;
        for (const auto& m:array(cloud.battle,"matches")) {
            if (integer(m,"rulesVersion")!=2 || array(m,"fighters").size()!=2 ||
                integer(m,"odds")<=0 || integer(m,"odds")>=10000 || !rankedArena.showsCard(m)) continue;
            const auto id=text(m,"id");
            const bool sealed=text(m,"phase")=="sealed";
            const bool involved=integer(m,"stake") || rankedArena.joined(id) || ranked::participant(m,cloud.user.id)>=0;
            active.insert(id);
            if (skipped.count(id)) continue;
            available.push_back(id);
            int score=id==preferred ? 4 : (sealed || involved) && id==watchID ? 3 : sealed && !integer(m,"stake") ? 2 : 1;
            if (score>priority || (score==priority && id==watchID)) { chosen=&m; priority=score; }
        }
        for (auto i=skipped.begin();i!=skipped.end();) {
            if (!active.count(*i)) i=skipped.erase(i);
            else ++i;
        }
        if (!chosen) { preferred.clear(); watchID.clear(); return ringside.hide(); }
        const auto& m=*chosen;
        const auto& cards=array(m,"fighters");
        auto id=text(m,"id"),left=text(cards[0],"name"),right=text(cards[1],"name");
        auto index=std::find(available.begin(),available.end(),id)-available.begin();
        nextBout=available[(index+1)%available.size()];
        const int fish=int(integer(cloud.battle,"fish"));
        amount=id==watchID?std::clamp(amount,1,std::max(1,fish)):1;
        CCWatchCard next{rankedArena.seconds(m),int(integer(m,"odds")),fish,amount,int(integer(m,"stake")),
                         int(integer(m,"side")),rankedArena.joined(id),rankedArena.pending(id),available.size()>1,0};
        if (m.find("pawEligible")) next.paw=boolean(m,"pawEligible")?2:1;
        next.reward=int(integer(m,"pawReward"));
        next.participant=ranked::participant(m,cloud.user.id)>=0;
        if (auto stats=m.find("support"); stats && stats->isObject()) {
            next.hasSupport=1;
            next.redFans=int(integer(*stats,"redFans"));
            next.blueFans=int(integer(*stats,"blueFans"));
            next.redFish=int(integer(*stats,"redFish"));
            next.blueFish=int(integer(*stats,"blueFish"));
        }
        if (text(m,"phase")=="done" && !rankedArena.live(m)) {
            next.watching=1;
            if (auto side=m.find("winnerSide")) {
                int value=side->asInt().value_or(-1);
                if (value==0 || value==1) next.winner=value+1;
            }
        }
        BOOL animate=TRUE;
        SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&animate,0);
        if (next.winner) {
            if (id!=watchID || next.winner!=watch.winner) resultStart=now;
            next.payout=int(integer(m,"payout"));
            next.resultFrame=ccWatchResultFrame(now-resultStart,animate);
        } else next.frame=ccWatchFrame(now,animate);
        const auto& s=CatSettings::shared();
        auto pos=ccPlaceWatch(area.right-area.left,area.bottom-area.top,
            ArenaArt::canvas.width*arenaUnit,ArenaArt::canvas.height*arenaUnit,dpi*s.shortcutSize/100.f,12*dpi);
        const float scale=float(pos.scale);
        LONG w=std::lround(CCWatchWidth*scale), h=std::lround(CCWatchHeight*scale);
        LONG x=area.left+std::lround(pos.left), y=area.bottom-h-std::lround(pos.bottom);
        RECT rect{x,y,x+w,y+h};
        POINT mouse{};
        GetCursorPos(&mouse);
        int hit=pass?-1:ccWatchHit(next,(mouse.x-x)/scale,(mouse.y-y)/scale);
        if (ringside.clickThrough()!=pass) ringside.setClickThrough(pass);
        ringside.setPointingHand(hit>=0);
        if (ringside.isVisible() && EqualRect(&rect,&ringside.frame()) && id==watchID && left==red && right==blue &&
            hit==watchHover && watchTheme==s.shortcutTheme && ccWatchSame(next,watch)) return;
        watchTheme=s.shortcutTheme;
        watchID=id; watch=next; red=left; blue=right; watchHover=hit;
        if (ringside.render(rect,scale,[&](Canvas&){paint(false,scale,false,nullptr,true);}) && !ringside.isVisible())
            ringside.orderFront();
    }
    void updateGlove(const RECT& area,const RECT& home,float dpi,double now,const std::string& invite,bool pass) {
        auto& cue=rankedArena.glove;
        if (!cue.active && autoInvite.empty()) return;
        const bool enabled=CatSettings::shared().arenaGloveEffects && !(visits.busyReason && visits.busyReason());
        if (!autoInvite.empty() && (!enabled || autoInvite!=invite || cue.kind==CCGloveBump)) select(none);
        if (!cue.active) return;
        int open=0;
        const double t=ccGloveStep(&cue,now,cloud.loggedIn?cloud.user.id:0,invite.c_str(),enabled,&open);
        if (t<0) flight.hide();
        if (open && !pass && !reader && selected==none && !((GetAsyncKeyState(VK_LBUTTON)|GetAsyncKeyState(VK_RBUTTON))&0x8000)) {
            select(arena);
            arenaFromMenu=true;
            autoInvite=invite;
        }
        if (t<0) return;
        const float scale=float(ccFlightScale(area.right-area.left,area.bottom-area.top,
                                               dpi*CatSettings::shared().shortcutSize/100.f));
        auto f=ccGloveFrame(cue.kind,t,(area.right-area.left)/scale,(area.bottom-area.top)/scale,
                            ((home.left+home.right)*.5-area.left)/scale,(home.top-area.top)/scale);
        LONG x=area.left+std::lround(f.left*scale),y=area.top+std::lround(f.top*scale);
        RECT frame{x,y,x+std::lround(CCGloveWidth*scale),y+std::lround(CCGloveHeight*scale)};
        flight.setAlpha(float(f.opacity),false);
        if (flight.render(frame,scale,[&](Canvas&){ paint(false,scale,false,&f); }) && !flight.isVisible())
            flight.orderFront();
    }
    void closeLetter() {
        if (reader) reader->orderOut();
        reader.reset();
    }
    std::vector<Key> keys;
    Key homeKey=none;
    std::array<int,7> badges{};
    std::vector<Row> rows;
    std::string footer;
    Key selected = none;
    int page=0, railHover=-1, rowHover=-1;
    double refresh=0;
    bool down=false, railDirty=true, popupDirty=true;

    struct Command {
        std::string title;
        UINT id=0;
        bool enabled=false,checked=false;
        std::vector<Command> children;
    };
    struct Level { std::string title; std::vector<Command> items; int page=0; };
    std::vector<Level> stack;
    std::function<void(UINT)> dispatch;
    int theme=0;
    bool grid() const { return stack.size()==1; }
    int toolPages() const { return grid()?1:std::max(1,(int(stack.back().items.size())+5)/6); }
    int toolCount() const { return std::min(grid()?8:6,int(stack.back().items.size())-stack.back().page*6); }
    const Command& tool(int i) const { return stack.back().items[stack.back().page*6+i]; }
    static std::vector<Command> snapshot(HMENU menu) {
        std::vector<Command> result;
        for(int i=0;i<GetMenuItemCount(menu);++i) {
            MENUITEMINFOW m{};
            m.cbSize=sizeof(m);
            m.fMask=MIIM_ID|MIIM_SUBMENU|MIIM_STATE|MIIM_FTYPE|MIIM_STRING;
            if(!GetMenuItemInfoW(menu,i,TRUE,&m) || (m.fType&MFT_SEPARATOR)) continue;
            std::wstring title(m.cch+1,L'\0');
            m.dwTypeData=title.data();
            ++m.cch;
            if(!GetMenuItemInfoW(menu,i,TRUE,&m)) continue;
            title.resize(m.cch);
            size_t first=title.find_first_not_of(L" 　");
            if(first==std::wstring::npos) continue;
            title.erase(0,first);
            if((title[0]>=0xd800 && title[0]<=0xdbff) || (title[0]>=0x2300 && title[0]<=0x2bff)) {
                auto space=title.find(L' ');
                if(space<=4) title.erase(0,space+1);
            }
            for(size_t j=0;(j=title.find(L"&&",j))!=std::wstring::npos;++j) title.erase(j,1);
            Command c{visit_win::narrow(title),m.wID,!(m.fState&MFS_DISABLED),bool(m.fState&MFS_CHECKED),{}};
            if(m.hSubMenu) c.children=snapshot(m.hSubMenu);
            result.push_back(std::move(c));
        }
        return result;
    }
    void tapTool(Pt p) {
        int i=ccHitTool(grid(),toolCount(),int(p.x),int(p.y));
        if(!grid() && (p.y<44 || (p.y>=ccToolsHeight(0,toolCount())-32 && p.x<176))) {
            stack.pop_back();
        } else if(i>=0) {
            const auto& c=tool(i);
            if(!c.enabled) return;
            if(!c.children.empty()) stack.push_back({c.title,c.children});
            else if(c.id && dispatch) {
                const UINT cmd=c.id;
                auto run=std::move(dispatch);
                select(none);
                run(cmd);
                return;
            }
        } else if(p.y>=ccToolsHeight(grid(),toolCount())-32 && p.x>=176 && toolPages()>1) {
            auto& current=stack.back().page;
            current=(current+toolPages()+(p.x<223?-1:1))%toolPages();
        }
        popupDirty=true;
    }
    int pages() const { return std::max(1,(int(rows.size())+2)/3); }
    int count() const { return std::min(3,int(rows.size())-page*3); }
    void select(Key key) {
        if(key==visit || key==arena) cloud.refreshSocial();
        rankedArena.glove.offer=0;
        autoInvite.clear();
        closeLetter();
        podium=showingMedals=showingBets=false;
        arenaFromMenu=false;
        stack.clear();
        dispatch={};
        selected=key;
        page=0;
        refresh=0;
        railDirty=popupDirty=true;
        popup.hide();
        rows.clear();
    }
    int keyAt(Pt p) const {
        const int i=int(p.y)/44;
        return p.y>=0 && int(p.y)%44<40 && i<int(keys.size()) ? i : -1;
    }
    int rowAt(Pt p) const {
        if (!autoInvite.empty()) return rows.size()==2 ? ccInviteHit(p.x,p.y) : -1;
        const int y=int(p.y)-CCHead;
        return p.x>=10 && p.x<271 && y>=0 && y%CCRow<54 && y/CCRow<count() ? y/CCRow : -1;
    }
    void add(std::string name, std::string detail, int icon, std::string label={}, int tone=2, Action action={}) {
        rows.push_back({std::move(name),std::move(detail),icon,std::move(label),action ? tone : 0,std::move(action)});
    }
    static int avatar(const std::string& identity) {
        int index=0;
        for (unsigned char ch:identity) index=(index+ch)%3;
        return 3+index;
    }
    void inbox() {
        visits.mailbox.markRead();
        footer="最近的带话与回信";
        if (visits.mailbox.letters().empty()) {
            add("还没有来信","去好友家串门吧",0,"串门",2,[this]{
                if (CatSettings::shared().showVisitShortcut) select(visit);
                else settings(SettingsPane::interaction);
            });
        }
        for (const auto& letter:visits.mailbox.letters()) {
            const auto date=letter.date;
            const auto from=letter.from;
            add(from,letter.text,avatar(from),"拆信",2,[this,date,from]{ readLetter(date,from); });
        }
    }
    void guests() {
        footer="附近的小猫和小聚好友";
        auto& s=CatSettings::shared();
        if (visits.knockRequest) {
            const auto& guest=visits.knockRequest->guest;
            for (bool open:{true,false}) {
                add(guest.profile.displayName(),"正在敲门",2,open?"开门":"谢绝",open?1:2,[this,link=guest.link,open]{
                    if (visits.knockRequest && visits.knockRequest->guest.link==link) visits.answerKnock(open);
                });
            }
        }
        if (!s.visits) add("串门未开启","开启局域网串门",2,"开启",1,enable);
        else if (visits.isOut()) add("小猫出门了","叫它回家吧",3,"召回",2,[this]{ visits.recall(true); });
        else if (staysHome(s.visitDoorMode)) add("不合群模式","暂时不能出门",2,"设置",2,[this]{ settings(SettingsPane::interaction); });
        else for (const auto& p:visits.peers()) if (p.canVisit()) {
            add(p.name,p.canKnock()?"需先敲门":"欢迎串门",avatar(p.id),p.canKnock()?"敲门":"串门",1,[this,id=p.id]{
                for (const auto& target:visits.peers()) if (target.id==id && target.canVisit()) {
                    if (visits.visit(target)) return;
                    break;
                }
                if (visits.onNotice) visits.onNotice("暂时不能出门");
            });
        }
        if (rows.empty()) add("暂无可拜访的小猫","管理小聚好友",2,"好友",2,[this]{ settings(SettingsPane::social); });
    }
    void betRows(const Json* board) {
        using namespace cloudjson;
        const auto score=[](int64_t n) { return (n>0?"+":"")+std::to_string(n); };
        footer="小鱼干净收益 · 返奖减本金";
        if (!board || !board->isObject()) return add("赌神榜暂不可用","等待小聚服务更新",1);
        auto mine=integer(*board,"myRank");
        if (mine>0) footer="我 · 第 "+std::to_string(mine)+" 名   "+score(integer(*board,"myProfit"))+" 条小鱼干";
        for (const auto& player:array(*board,"rows")) {
            auto place=integer(player,"rank");
            bool first=place==1, last=!first && place==integer(*board,"total");
            auto name=text(player,"name");
            auto title=first?"赌神附体":last?"慈善赌怪":"第 "+std::to_string(place)+" 名";
            auto detail=(last?"#"+std::to_string(place)+"  ":"")+"净收益 "+score(integer(player,"profit"))+" 条";
            rows.push_back({(boolean(player,"mine")?"我 · ":"")+name,detail,first?8:avatar(name),title,first?1:2,{}});
        }
        if (rows.empty()) add("赌神虚位以待","押注后，赛果揭晓即可上榜",1);
    }
    void medalRows(const Json& state) {
        using namespace cloudjson;
        const auto& medals=array(state,"medals");
        footer="每周一 00:00 北京时间结算";
        add("周冠军奖章 · "+std::to_string(medals.size()),"每周第一名获一枚",8,"返回周榜",2,[this]{ openStandings(); });
        if (medals.empty()) add("等待首枚奖章","同胜场时负场少的猫排名更高",1);
        for (const auto& medal:medals) {
            std::time_t date=integer(medal,"weekStart")+28800;
            std::tm monday{};
            gmtime_s(&monday,&date);
            char stamp[32]{};
            std::strftime(stamp,sizeof stamp,"%Y.%m.%d",&monday);
            auto record=std::to_string(integer(medal,"wins"))+" 胜  "+std::to_string(integer(medal,"losses"))+" 负";
            rows.push_back({std::string(stamp)+" 周",record,8,"八角笼之王",1,{}});
        }
    }
    void battles() {
        using namespace cloudjson;
        footer="小聚正式赛";
        const auto& state=cloud.battle;
        const auto social=[this]{ settings(SettingsPane::social); };
        if (!cloud.loggedIn) return add("还没登录小聚","登录后参加正式赛",1,"登录",1,social);
        if (!cloud.connected || cloud.user.id<=0) return add("小聚连接中","正在自动重试",1,"设置",1,social);
        if (!state.isObject()) return add("正式赛暂不可用","等待服务器数据",1,"设置",1,social);
        footer="战力 "+std::to_string(integer(state,"power"))+"   体力 "+std::to_string(integer(state,"stamina"));
        const auto mineRank=integer(state,"myRank");
        if (podium) {
            if (showingBets) return betRows(state.find("betBoard"));
            if (showingMedals && state.find("medals")) return medalRows(state);
            if (!state.find("leaders")) return add("排行榜暂不可用","等待小聚服务更新",1);
            footer=mineRank>0?"我的排名  第 "+std::to_string(mineRank)+" 名":"我还未上榜";
            if (state.find("medals")) {
                add("周冠军奖章 · "+std::to_string(array(state,"medals").size()),"周一零点结算",8,"查看",1,
                    [this]{ openStandings(); showingMedals=true; });
            }
            int place=0;
            for (const auto& player:array(state,"leaders")) {
                ++place;
                auto name=text(player,"name");
                auto score=std::to_string(integer(player,"wins"))+" 胜  "+std::to_string(integer(player,"losses"))+" 负";
                rows.push_back({(boolean(player,"mine")?"我 · ":"")+name,score,place==1?8:avatar(name),
                    place==1?"八角笼之王":"第 "+std::to_string(place)+" 名",place==1?1:2,{}});
            }
            if(!place) add("冠军虚位以待","完成正式赛即可上榜",1);
            return;
        }
        if (mineRank==1) footer="八角笼之王  ·  战力 "+std::to_string(integer(state,"power"));
        auto command=[this](std::string op,std::string id) {
            return [this,op,id]{ rankedArena.performAction(Json::object().set("op",op).set("id",id)); };
        };
        if(auto w=state.find("wallet"); autoInvite.empty() && w && w->isObject())
            add("正式鱼干罐 · "+std::to_string(integer(state,"fish"))+" 条","爪币 "+std::to_string(integer(*w,"balance"))+
                " · 今日奖励 "+std::to_string(integer(*w,"bets"))+"/2 场",5,"买鱼干",1,rankedArena.openFish);
        if (autoInvite.empty() && integer(state,"conductPenalty")>0) {
            add("正式赛战力 −"+std::to_string(integer(state,"conductPenalty")),conductReason(state)+" · 零点恢复",1);
        } else if (autoInvite.empty() && integer(state,"punchesToday")==1) {
            add("今天已揍 1 拳","再揍会降低今天的正式赛胜率",1);
        }
        std::set<int64_t> occupied;
        for (const auto& m:array(state,"matches")) {
            const auto& cards=array(m,"fighters");
            const auto phase=text(m,"phase"), id=text(m,"id");
            if (integer(m,"rulesVersion")!=2 || cards.size()!=2 || (phase=="done" && !rankedArena.showsCard(m))) continue;
            if (!autoInvite.empty() && id!=autoInvite) continue;
            if (phase=="done") {
                const bool live=rankedArena.live(m);
                const bool join=live && !integer(m,"stake") && !rankedArena.joined(id) && ranked::participant(m,cloud.user.id)<0;
                add(text(cards[0],"name")+" vs "+text(cards[1],"name"),live?"直播中 · 已封盘":"本场结算",5,join?"围观":"查看",2,
                    [this,id,join]{
                        skipped.erase(id);
                        preferred=id;
                        if (join) rankedArena.performAction(Json::object().set("op","watch").set("id",id));
                    });
                continue;
            }
            for (const auto& c:cards) occupied.insert(integer(c,"uid"));
            const auto mine=ranked::participant(m,cloud.user.id);
            const std::string time=std::to_string(std::max(0,int(std::ceil(ranked::number(m,"deadline")-ranked::number(state,"now")))))+" 秒";
            if (mine>=0) {
                const auto index=rows.size();
                const auto name=text(cards[1-mine],"name");
                if (phase=="invite") {
                    if (mine==1) add(name,"发来战书 · "+time,1,"应战",1,command("accept",id));
                    add(name,mine==1?"婉拒这次挑战":"等待应战 · "+time,1,mine==1?"拒绝":"撤回",2,command("decline",id));
                } else add(name,"即将开赛 · "+time,1,"查看",2,[this,id]{ skipped.erase(id); preferred=id; });
                std::rotate(rows.begin(),rows.begin()+index,rows.end());
            } else if (phase=="sealed") {
                const auto stake=integer(m,"stake");
                const auto detail=stake?"已押 "+std::to_string(stake)+" 条":"开赛倒计时 "+std::to_string(rankedArena.seconds(m))+" 秒";
                add(text(cards[0],"name")+" vs "+text(cards[1],"name"),detail,5,stake?"查看":"押注围观",1,
                    [this,id]{ skipped.erase(id); preferred=id; });
            }
        }
        const auto& s=CatSettings::shared();
        if (!autoInvite.empty()) return;
        const bool busy=occupied.count(cloud.user.id)>0;
        if (!busy && !s.visits) {
            add("串门未开启","正式赛需开启串门",2,"开启",1,enable);
        } else if (!busy && staysHome(s.visitDoorMode)) {
            add("不合群模式","换个模式参加比赛",2,"设置",2,[this]{ settings(SettingsPane::interaction); });
        } else if (!busy) for (const auto& f:cloud.friends) {
            if (!f.online || !f.ranked || occupied.count(f.id)) continue;
            const bool king=integer(state,"championPeer")==f.id;
            add(f.name,king?"八角笼之王":"@"+f.username,king?8:avatar(std::to_string(f.id)),"挑战",1,[this,id=f.id]{
                rankedArena.performAction(Json::object().set("op","challenge").set("peer",id));
            });
        }
        if (rows.empty()) add("暂无可挑战好友","邀请好友上线",3,"好友",2,social);
        const auto last=text(state,"last");
        if (!last.empty()) add("最近一场","正式赛战报",6,"回放",2,command("read",last));
    }

    static void stadiumArt(void* ctx,int x,int y,int w,int h) {
        auto* image=paper::find(0x110006);
        if (!image) return;
        auto& g=*static_cast<Gdiplus::Graphics*>(ctx);
        auto saved=g.Save();
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBilinear);
        g.DrawImage(image,Gdiplus::Rect(x,y,w,h));
        Gdiplus::LinearGradientBrush fade(Gdiplus::Point(x,y+h-25),Gdiplus::Point(x,y+h),
            Gdiplus::Color(0x000b0820),Gdiplus::Color(0xff0b0820));
        g.FillRectangle(&fade,x,y+h-25,w,25);
        g.Restore(saved);
    }
    static void gloveArt(void* ctx,int blue,double x,double y,double w,double h,double radians) {
        auto* image=paper::find(0x110005);
        if (!image) return;
        auto& g=*static_cast<Gdiplus::Graphics*>(ctx);
        auto saved=g.Save();
        g.TranslateTransform(float(x),float(y));
        g.RotateTransform(float(radians*57.29578));
        g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
        g.DrawImage(image,Gdiplus::RectF(float(-w/2),float(-h/2),float(w),float(h)),
                    float(blue?CCAtlasBlue:CCAtlasRed),float(CCAtlasY),float(CCAtlasW),float(CCAtlasH),Gdiplus::UnitPixel);
        g.Restore(saved);
    }
    void paint(bool panel,float scale,bool news=false,const CCGloveFrame* gloves=nullptr,bool spectator=false) {
        auto& g=*visit_win::currentImageGraphics();
        g.ResetTransform();
        g.ScaleTransform(scale,scale);
        g.SetSmoothingMode(Gdiplus::SmoothingModeNone);
        g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
        if(theme || spectator || news || gloves || (panel && !autoInvite.empty())) g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
        const auto skin=arcadeSkin(g,news?1:spectator?watchTheme:theme);
        if (gloves) {
            ccDrawGloves(skin,*gloves,gloveArt);
            return;
        }
        const auto primary=ccText(skin),muted=ccSoft(skin);
        auto label=[&](const std::string& text,float x,float y,float width,float size,
                       uint32_t color=CCNavy,bool center=false) {
            if (text.empty()) return;
            Gdiplus::Font font(L"Microsoft YaHei UI",size,Gdiplus::FontStyleBold,Gdiplus::UnitPixel);
            Gdiplus::SolidBrush brush(Gdiplus::Color(0xff000000u|color));
            Gdiplus::StringFormat fmt;
            const bool wrap=!spectator && !news && selected==tools && !grid() && width>=220;
            if(!wrap) fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
            fmt.SetAlignment(center?Gdiplus::StringAlignmentCenter:Gdiplus::StringAlignmentNear);
            fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
            fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);
            auto str=visit_win::widen(text);
            std::replace(str.begin(),str.end(),L'\n',L' ');
            if (news || (spectator && (width==150 || width==73 || width==86 || width==170)) || (panel && !autoInvite.empty())) {
                Gdiplus::RectF measured;
                g.MeasureString(str.c_str(),int(str.size()),&font,Gdiplus::PointF(0,0),&fmt,&measured);
                if (measured.Width>width) {
                    float fit=std::max(11.f,std::floor(size*width/measured.Width));
                    Gdiplus::Font small(L"Microsoft YaHei UI",fit,Gdiplus::FontStyleBold,Gdiplus::UnitPixel);
                    g.DrawString(str.c_str(),int(str.size()),&small,Gdiplus::RectF(x,y-size,width,size*2),&fmt,&brush);
                    return;
                }
            }
            const float half=wrap?18.f:size;
            g.DrawString(str.c_str(),int(str.size()),&font,Gdiplus::RectF(x,y-half,width,half*2),&fmt,&brush);
        };
        if (spectator) {
            using Caption=decltype(label);
            ccDrawWatch(skin,watch,watchHover,red.c_str(),blue.c_str(),stadiumArt,gloveArt,&label,
                [](void* ctx,const char* title,int x,int y,int w,int size,uint32_t color) {
                    (*static_cast<Caption*>(ctx))(title,float(x),float(y),float(w),float(size),color,true);
                });
            return;
        }
        if (panel && !autoInvite.empty()) {
            if (rows.size()!=2) return;
            ccDrawInvite(skin,rowHover,gloveArt);
            const auto saved=g.Save();
            Gdiplus::Matrix tilt(1,0,-.16f,1,14,0);
            g.MultiplyTransform(&tilt);
            auto name=rows[0].name;
            size_t end=0;
            for (int n=0;n<9 && end<name.size();n++) {
                ++end;
                while (end<name.size() && (name[end]&0xc0)==0x80) ++end;
            }
            if (end<name.size()) name=name.substr(0,end)+"…";
            label(name+"向你发起挑战",192,63,251,28,CCWhite,true);
            label("拒绝",201,113,116,23,CCWhite,true);
            label("应战",332,113,118,24,0x130725,true);
            g.Restore(saved);
            return;
        }
        if(news) {
            using namespace cloudjson;
            bool fresh=boolean(bulletin,"crowned");
            bool ko=boolean(bulletin,"ko");
            auto scene=ccBroadcast(skin,elapsed,fresh,ko);
            if(scene.versus) {
                label(text(bulletin,"winner"),scene.left-65,123,130,16,0xfff3ce,true);
                label(text(bulletin,"loser"),scene.right-65,123,130,16,0xc5faff,true);
            }
            if(scene.result) {
                label(std::string("八角笼  /  ")+(fresh?"新王加冕":ko?"击倒获胜":"赛果揭晓"),
                      scene.caption-82,30,164,15,CCWhite,true);
                label(text(bulletin,"winner"),scene.score-135,71+scene.rise,110,19,0xffdd6a,true);
                label("战胜",scene.score-24,71+scene.rise,48,14,0xc7b5e8,true);
                label(text(bulletin,"loser"),scene.score+25,71+scene.rise,110,19,CCWhite,true);
                label("八角笼之王  ·  "+text(bulletin,"champion"),scene.belt-128,117,256,17,0x24112e,true);
            }
            return;
        }
        if (!panel) {
            for (int i=0;i<int(keys.size());++i) {
                const auto k=keys[i];
                ccDrawKey(skin,i*44,k,k==selected || k==homeKey,railHover==i,badges[k]);
                if (railHover==i && (k==nest || k==shop || k==breaker || k==visit)) {
                    auto colors=ccMarketColors(theme);
                    ccRound(skin,3,i*44+6,33,26,7,colors.button,colors.ink,1);
                    label(k==homeKey?"收起":k==nest?"小窝":k==shop?"商店":k==breaker?"战车":"串门",3,i*44+19,33,13,colors.buttonInk,true);
                }
                if (badges[k]) label(k==mail?std::to_string(badges[k]):"!",24,i*44+8,19,10,CCWhite,true);
            }
            return;
        }
        if(selected==tools) {
            const int h=ccToolsHeight(grid(),toolCount());
            ccBackdrop(skin,h,3);
            label(grid()?"常用操作":"‹ 返回 · "+stack.back().title,52,22,theme==1?122:193,grid()?21:16,theme?primary:CCWhite);
            const char* labels[]={"喂小鱼干","专注模式","番茄钟","串门","设置","重置位置","隐藏小猫","更多"};
            for(int i=0;i<toolCount();i++) {
                const auto& item=tool(i);
                int x=12+(grid()?i%2*132:0),y=48+(grid()?i/2:i)*44,w=grid()?126:258;
                ccToolTile(skin,x,y,w,rowHover==i,item.checked,item.enabled);
                std::string title=item.title;
                if(grid()) {
                    ccToolIcon(skin,x+8,y+6,i);
                    title=i==1 && item.checked?"取消专注":labels[i];
                } else if(item.checked) title="✓ "+title;
                const bool arrow=!item.children.empty();
                int inset=grid()?37:10;
                label(title,x+inset,y+18,w-inset-(arrow?16:6),grid()?15:13,item.enabled?primary:muted);
                if(arrow) label("›",x+w-15,y+17,14,18,primary);
            }
            label(grid()?tool(0).title:"‹ 返回上一级",16,h-20,grid()?248:152,12,muted);
            if(toolPages()>1) label("◀   "+std::to_string(stack.back().page+1)+"/"+std::to_string(toolPages())+"   ▶",176,h-20,94,13,primary,true);
            return;
        }
        ccBackdrop(skin,ccHeight(count()),selected);
        if (podium) {
            ccStandingTabs(skin,showingBets);
            label(cloud.battle.find("weekStart")?"正式周榜":"正式赛榜",47,22,67,14,primary,true);
            label("赌神榜",114,22,67,14,primary,true);
        } else label(selected==mail?"小猫信箱":selected==arena?"小猫擂台":"小猫串门",52,22,210,21,theme?primary:CCWhite);
        if (selected==arena) {
            ccArenaTab(skin);
            label(podium?"‹ 返回":"排行榜",190,22,78,14,0x4f2409,true);
        }
        for (int i=0;i<count();i++) {
            const auto& r=rows[page*3+i];
            const int y=CCHead+CCRow*i;
            ccDrawRow(skin,i,r.icon==8?3:r.icon,rowHover==i && r.action,r.tone);
            if(r.icon==8) ccGoldCrown(skin,38,y+13,1);
            label(r.name,60,y+16,r.tone?134:202,17,primary);
            label(r.detail,60,y+39,r.tone?134:202,13,muted);
            label(r.button,198,y+26,66,podium?10:r.button=="押注围观"?13:15,r.tone==1||theme?CCWhite:primary,true);
        }
        const int y=ccHeight(count())-20;
        label(footer,16,y,pages()>1?159:248,12,muted);
        if (pages()>1) label("◀   "+std::to_string(page+1)+"/"+std::to_string(pages())+"   ▶",176,y,94,13,primary,true);
    }
public:
    void readLetter(Date date,const std::string& from) {
        for (const auto& l:visits.mailbox.letters()) if (l.date==date && l.from==from) {
            select(none);
            VisitBubbleContent content;
            content.header="来自「"+from+"」";
            content.text=l.text;
            content.showDismissButton=true;
            content.style=VisitBubbleStyle::openedLetter;
            reader=std::make_unique<VisitBubbleWindow>();
            reader->onDismiss=[this]{ closeLetter(); };
            if (l.imageData) {
                content.image=VisitLetterImage::image(*l.imageData);
                if (content.image) reader->onImageClick=[img=*content.image,data=*l.imageData,from]{
                    VisitImageViewer::shared().show(img,data,from);
                };
            }
            reader->update(content);
            reader->setOpenProgress(0);
            openedAt=mediaTime();
            return;
        }
    }
    Action showTools,showNest,showShop,showBreaker;
    bool socialVisible() const { return selected==visit || selected==arena; }
    void openStandings() {
        select(arena);
        podium=arenaFromMenu=true;
        down=true;
    }
    void openTools(HMENU menu,const std::array<UINT,7>& ids,std::function<void(UINT)> run) {
        select(tools);
        dispatch=std::move(run);
        std::vector<Command> home(8);
        home[7].title="更多";
        home[7].enabled=true;
        for(auto& item:snapshot(menu)) {
            int slot=7;
            if(!item.children.empty()) slot=item.title=="串门"?3:2;
            else if(item.id) for(int j=0;j<7;j++) if(item.id==ids[j]) slot=j;
            if(slot==7) home[7].children.push_back(std::move(item));
            else home[slot]=std::move(item);
        }
        stack.push_back({"常用操作",std::move(home)});
    }
    ArcadeDock(VisitCompanion& v,RankedArena& r,CloudVisitClient& c,std::function<void(SettingsPane)> open,Action enableVisits)
        :visits(v),rankedArena(r),cloud(c),settings(std::move(open)),enable(std::move(enableVisits)) {
        rail.setTitle("小猫快捷键");
        rail.setPointingHand(true);
        rail.onMouseDown=[this](Pt p) {
            const int i=keyAt(p);
            if(i>=0 && (keys[i]==nest || keys[i]==shop || keys[i]==breaker)) {
                auto action=keys[i]==nest ? showNest : keys[i]==breaker ? showBreaker : showShop;
                if(GetCapture()==rail.handle()) ReleaseCapture();
                select(none);
                if(action) action();
                return;
            }
            if (i>=0 && keys[i]==tools && selected!=tools && showTools) showTools();
            else if (i>=0) select(selected==keys[i]?none:keys[i]);
        };
        ringside.onMouseDown=[this](Pt p) {
            const int hit=ccWatchHit(watch,p.x,p.y);
            if (hit==CCWatchClose) { skipped.insert(watchID); ringside.hide(); }
            else if (hit==CCWatchShop) { if(rankedArena.openFish) rankedArena.openFish(); }
            else if (hit==CCWatchJoin) rankedArena.performAction(Json::object().set("op","watch").set("id",watchID));
            else if (hit==CCWatchNext) preferred=nextBout;
            else if (hit>=CCWatchAmount) amount=hit-CCWatchAmount+1;
            else if (hit==CCWatchRed || hit==CCWatchBlue)
                rankedArena.performAction(Json::object().set("op","bet").set("id",watchID).set("side",hit).set("stake",watch.amount));
        };
        popup.onMouseDown=[this](Pt p) {
            const int tab=ccStandingHit(p.x,p.y);
            if (podium && tab>=0) {
                showingMedals=false;
                showingBets=tab==1;
                page=0;
                refresh=0;
                return;
            }
            if(autoInvite.empty() && selected==arena && p.x>=186 && p.x<=272 && p.y<43) {
                autoInvite.clear();
                showingMedals=false;
                podium=!podium;
                if(podium) cloud.refresh();
                showingBets=false;
                page=0;
                refresh=0;
                return;
            }
            if(selected==tools) return tapTool(p);
            const int i=rowAt(p);
            if (i>=0) {
                auto action=rows[page*3+i].action;
                if (action) { select(none); action(); }
            } else if (pages()>1 && p.x>=176 && p.y>=ccHeight(count())-32) {
                page=(page+pages()+(p.x<223?-1:1))%pages();
                popupDirty=true;
            }
        };
    }
    void hide() {
        ringside.hide();
        rankedArena.glove.active=0;
        flight.hide();
        closeLetter();
        announcement.hide();
        if (selected!=none) select(none);
        rankedArena.shortcutVisible=false;
        if (rail.isVisible()) rail.hide();
    }
    void update(RECT home,float scale,double now,const ShellSettings& shell,float arenaUnit,bool roomOpen,bool shopOpen,bool breakerOpen) {
        auto open=breakerOpen?breaker:shopOpen?shop:roomOpen?nest:none;
        if(homeKey!=open) { homeKey=open; railDirty=true; }
        const auto& s=CatSettings::shared();
        std::vector<Key> shown;
        if (s.showMailShortcut) shown.push_back(mail);
        if (s.showArenaShortcut) shown.push_back(arena);
        if (s.showVisitShortcut) shown.push_back(visit);
        if(s.showNestShortcut) shown.push_back(nest);
        if(s.showShopShortcut) shown.push_back(shop);
        if(s.showBreakerShortcut) shown.push_back(breaker);
        if(s.showToolsShortcut) shown.push_back(tools);
        MONITORINFO info{};
        info.cbSize=sizeof(info);
        if (!GetMonitorInfoW(MonitorFromRect(&home,MONITOR_DEFAULTTONEAREST),&info)) return hide();
        const RECT a=info.rcWork;
        broadcast(a,scale,now);
        const bool pass=shell.fullClickThrough && !(GetAsyncKeyState(VK_MENU)&0x8000);
        std::string invite;
        for (const auto& m:cloudjson::array(cloud.battle,"matches"))
            if (cloud.loggedIn && cloud.connected && cloudjson::integer(m,"rulesVersion")==2 &&
                cloudjson::text(m,"phase")=="invite" && ranked::participant(m,cloud.user.id)==1)
                invite=cloudjson::text(m,"id");
        updateWatch(a,scale,arenaUnit,pass,now);
        updateGlove(a,home,scale,now,invite,pass);
        if (reader && (GetAsyncKeyState(VK_ESCAPE)&0x8000)) closeLetter();
        if (reader) {
            double progress=(mediaTime()-openedAt-VisitCompanion::bubbleClosedHold)/VisitCompanion::bubbleOpenDuration;
            reader->setOpenProgress(float(std::clamp(progress,0.0,1.0)));
            const auto f=toMacScreen(home);
            reader->place({f.x+f.width/2,f.y+f.height*0.88f},toMacScreen(a),1);
        }
        if(shown.empty() && selected!=tools && !arenaFromMenu) {
            if(selected!=none) select(none);
            rankedArena.shortcutVisible=false;
            if(rail.isVisible()) rail.hide();
            return;
        }
        if(theme!=s.shortcutTheme) { theme=s.shortcutTheme; railDirty=popupDirty=true; }
        if (keys!=shown) { keys=std::move(shown); railDirty=true; }
        const bool pressed=(GetAsyncKeyState(VK_LBUTTON)|GetAsyncKeyState(VK_RBUTTON))&0x8000;
        POINT mouse{};
        GetCursorPos(&mouse);
        if (selected!=none && (pass || (selected!=tools && !arenaFromMenu && std::find(keys.begin(),keys.end(),selected)==keys.end()) ||
            (GetAsyncKeyState(VK_ESCAPE)&0x8000) ||
            (pressed && !down && !PtInRect(&rail.frame(),mouse) && !PtInRect(&popup.frame(),mouse)))) select(none);
        down=pressed;
        rankedArena.shortcutVisible=s.showArenaShortcut && !pass;
        std::array<int,7> next{int(visits.mailbox.unread),invite.empty()?0:1,visits.knockRequest?1:0};
        if(cloud.connected) if(auto state=cloud.battle.find("breaker"))
            for(const auto& m:cloudjson::array(*state,"matches"))
                if(cloudjson::text(m,"phase")!="carDone") { next[breaker]=1; break; }
        if (next!=badges) { badges=next; railDirty=true; refresh=0; }
        float dpi=scale;
        scale=std::min({dpi*s.shortcutSize/100.f,(a.right-a.left)/340.f,(a.bottom-a.top)/344.f});
        const float inset=(home.right-home.left)*0.11f;
        const auto pos=ccPlacement((home.left+inset-a.left)/dpi,(home.right-inset-a.left)/dpi,
            (a.right-a.left)/dpi,scale/dpi,s.shortcutSide,s.shortcutGap,!keys.empty());
        const float anchor=a.left+float(pos.rail)*dpi;
        const float bottom=home.bottom-(home.bottom-home.top)*0.09f-s.shortcutLift*dpi;
        auto show=[&](VisitLayeredSurface& surface,bool panel,float x,int width,int height,bool& dirty,int& hover) {
            const bool card=panel && !autoInvite.empty();
            const float factor=card ? float(ccFlightScale(a.right-a.left,a.bottom-a.top,dpi*s.shortcutSize/100.f)) : scale;
            const LONG w=std::lround(width*factor), h=std::lround(height*factor);
            const LONG l=card ? a.left+(a.right-a.left-w)/2 : std::max(a.left,std::min(std::lround(x),a.right-w));
            const LONG t=card ? a.top+(a.bottom-a.top-h)/2 : std::max(a.top,std::min(std::lround(bottom)-h,a.bottom-h));
            RECT frame{l,t,l+w,t+h};
            if (surface.clickThrough()!=pass) surface.setClickThrough(pass);
            const Pt p{(mouse.x-l)/factor,(mouse.y-t)/factor};
            const int focus=pass || !PtInRect(&frame,mouse)?-1:!panel?keyAt(p):
                selected==tools?ccHitTool(grid(),toolCount(),int(p.x),int(p.y)):rowAt(p);
            if(panel && selected==tools) surface.setPointingHand((focus>=0 && tool(focus).enabled) || (!grid() && (p.y<44 || p.y>=height-32)));
            else if (panel) surface.setPointingHand((!card && selected==arena && p.x>=186 && p.y<43) || (focus>=0 && rows[page*3+focus].action) ||
                (pages()>1 && p.x>=176 && p.y>=height-32));
            if (dirty || hover!=focus || !surface.isVisible() || !EqualRect(&frame,&surface.frame())) {
                hover=focus;
                if (!surface.render(frame,factor,[&](Canvas&){ paint(panel,factor); })) return;
                dirty=false;
                if (!surface.isVisible()) ShowWindow(surface.handle(),SW_SHOWNOACTIVATE);
            }
            const bool top=(GetWindowLongPtrW(surface.handle(),GWL_EXSTYLE)&WS_EX_TOPMOST)!=0;
            if (top!=shell.alwaysOnTop) SetWindowPos(surface.handle(),shell.alwaysOnTop?HWND_TOPMOST:HWND_NOTOPMOST,
                    0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);
        };
        if(keys.empty()) rail.hide();
        else show(rail,false,anchor,42,int(keys.size())*44-4,railDirty,railHover);
        if (selected==none) return;
        if(selected==tools) {
            show(popup,true,a.left+float(pos.panel)*dpi,CCWidth,ccToolsHeight(grid(),toolCount()),popupDirty,rowHover);
            return;
        }
        if (now>=refresh) {
            refresh=now+0.25;
            rows.clear();
            if (selected==mail) inbox();
            else if (selected==arena) battles();
            else guests();
            page=std::min(page,pages()-1);
            popupDirty=true;
        }
        if (!autoInvite.empty()) {
            if (rows.size()!=2) return select(none);
            return show(popup,true,0,CCInviteWidth,CCInviteHeight,popupDirty,rowHover);
        }
        show(popup,true,a.left+float(pos.panel)*dpi,CCWidth,ccHeight(count()),popupDirty,rowHover);
    }
};
} // namespace coolcat
