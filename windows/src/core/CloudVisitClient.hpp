#pragma once
// Platform-independent account/relay state. All public methods/callbacks run on the UI thread.
// Only the injected HTTP function runs on the worker; pump() dispatches its results.
#include "Json.hpp"
#include "CombatPower.hpp"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <ctime>
#include <cctype>
#include <condition_variable>
#include <deque>
#include <functional>
#include <map>
#include <mutex>
#include <optional>
#include <random>
#include <set>
#include <string>
#include <thread>
#include <vector>

namespace coolcat {
namespace cloudjson {
inline std::string text(const Json& j, const char* k) {
    auto p = j.find(k);
    return p && p->asString() ? *p->asString() : "";
}
inline int64_t integer(const Json& j, const char* k) {
    auto p = j.find(k);
    return p ? p->asInt64().value_or(0) : 0;
}
inline bool boolean(const Json& j, const char* k) {
    auto p = j.find(k);
    return p && p->asBool().value_or(false);
}
inline const Json::Array& array(const Json& j, const char* k) {
    static const Json::Array empty;
    auto p = j.find(k);
    return p && p->asArray() ? *p->asArray() : empty;
}
inline double clock() {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}
inline std::string uuid() {
    return AccountCombat::eventID();
}
}  // namespace cloudjson
class CloudVisitClient {
   public:
    struct Response {
        int code = 0;
        std::string body;
        std::string error;
        double retryAfter = -1;
    };
    static double cooldown(const Response& r, std::time_t now) {
        if (r.code != 429) return 0;
        auto text = r.body.substr(0,32768);
        std::transform(text.begin(),text.end(),text.begin(),[](unsigned char c){ return char(std::tolower(c)); });
        const auto code = text.find("1027");
        const auto start = text.rfind("error",code);
        if (start != std::string::npos && code != std::string::npos && code-start < 256 &&
            (code+4==text.size() || !std::isdigit(static_cast<unsigned char>(text[code+4]))))
            return std::max(r.retryAfter, double(86400-now%86400));
        return r.retryAfter < 0 ? 60 : std::max(1.0,r.retryAfter);
    }

    using HTTP = std::function<Response(const std::string&, const std::string&, const std::string&)>;
    struct User {
        int64_t id = 0;
        std::string username, nickname;
    };
    struct Friend : User {
        std::string status, peerID, name, door;
        bool incoming = false, online = false;
        int version = 1;
        /// 对方认得八角笼约架（老服务器不回这一项：当不认得）
        bool arena = false, ranked = false;
        /// 对方的战斗力（不认得约架的不报）
        std::optional<int> power;
        std::optional<int> stamina;
        /// 对方认得机械飞爪（老服务器不回这一项：当不认得，飞爪只能抓分身）
        bool claw = false;
    };
    struct DirectoryUser : User {
        bool online = false;
    };
    User user;
    std::vector<Friend> friends;
    std::vector<DirectoryUser> directory;
    std::string visibility = "private", status = "登录后可以添加异地好友";
    bool loggedIn = false, connected = false, busy = false, supportsVisibility = false;
    std::function<void()> onChanged;
    std::function<void(const std::string&, int64_t)> onIncoming;
    std::function<void(const std::string&, const std::string&, bool)> onMessage;
    std::function<void(const std::string&)> onClosed;
    /// 认得八角笼约架：每次同步报上 arena 和这一刻的战斗力；空 = 不报（服务器当不认得，战书开不了新连接）
    std::function<int()> arenaPower;
    Json battle;
    AccountCombat* combat = nullptr;
    std::function<void(Json&)> battleCard;
    std::function<bool()> isRoaming;
    std::function<double()> panelInterval;
    void refresh() {
        standingsSince_ = 0;
        urgent_ = true;
    }
    void refreshSocial() {
        warmUntil_ = cloudjson::clock()+15;
        refresh();
    }
    std::function<void(const Json&)> onBattle;
    void battleCommand(const Json& body, std::function<void(const Json&)> completion = {}) {
        if (!connected || !battle.isObject()) return;
        submit("battle",body,token_,[this,completion,reportDecline=cloudjson::text(body,"op")=="paw" || cloudjson::text(body,"op")=="lottery"](const Response& response) {
            auto data = decode(response);
            urgent_ = true;
            if (reportDecline && (response.code==400 || response.code==409) && completion) {
                completion(Json::object().set("declined",true));
            } else if (completion) completion(data.value_or(Json{}));
        });
    }
    /// 认得机械飞爪：每次同步报上 claw（服务器才放行 grab 开头的新连接）
    bool reportsClaw = false;
    // Empty token means delete credentials. Never receives the password.
    std::function<bool(const std::string&)> saveToken;

    explicit CloudVisitClient(HTTP http) : http_(std::move(http)), worker_([this] { run(); }) {}
    ~CloudVisitClient() {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            stopping_ = true;
            jobs_.clear();
        }
        ready_.notify_one();
        if (worker_.joinable()) worker_.join();
    }
    CloudVisitClient(const CloudVisitClient&) = delete;
    CloudVisitClient& operator=(const CloudVisitClient&) = delete;
    void restore(const std::string& token) {
        token_ = token;
        loggedIn = !token.empty();
        if (combat && loggedIn) combat->restore();
        if (loggedIn) { status = "正在连接小聚…"; refreshSocial(); }
    }
    void configure(bool enabled, const std::string& peerID, const std::string& name, const std::string& door,
                   int version) {
        if (enabled_==enabled && peerID_==peerID && name_==name && door_==door && version_==version) return;
        enabled_ = enabled;
        peerID_ = peerID;
        name_ = name;
        door_ = door;
        version_ = version;
        if (!enabled) closeAll();
        urgent_ = true;
    }
    void login(const std::string& username, const std::string& password) {
        if (busy || loggedIn) return;
        busy = true;
        status = "正在登录…";
        Json body = Json::object();
        body.set("username", username).set("password", password);
        submit("login", body, "", [this](const Response& response) {
            busy = false;
            auto data = decode(response, false);
            if (!data) return;
            auto token = cloudjson::text(*data, "token");
            auto account = data->find("user");
            if (token.empty() || !account) {
                status = "登录响应不正确";
                return;
            }
            token_ = token;
            user = parseUser(*account);
            loggedIn = true;
            if (combat) combat->signIn(user.id);
            refreshSocial();
            cursor_ = 0;
            status = "正在同步好友…";
            if (saveToken && !saveToken(token_)) status = "已登录，但凭据保存失败；重启后需重新登录";
        });
    }
    void logout() {
        const auto old = token_;
        reset();
        status = "已退出小聚账号";
        if (!old.empty()) submit("logout", Json::object(), old, [](const Response&) {});
    }
    void setVisibility(const std::string& value) {
        if (!supportsVisibility || (value != "public" && value != "private") || value == visibility) return;
        Json body = Json::object();
        body.set("visibility", value);
        action("visibility", body, value == "public" ? "已公开，可以在用户广场互相发现" : "已切换为私密，仅好友可见",
               [this, value] {
                   visibility = value;
                   if (value == "private") directory.clear();
               });
    }
    void requestFriend(const std::string& username) {
        Json body = Json::object();
        body.set("username", username);
        action("friends/request", body, "已发送好友申请", [] {});
    }
    void updateFriend(int64_t id, const std::string& operation) {
        if (operation != "accept" && operation != "remove") return;
        Json body = Json::object();
        body.set("action", operation);
        action("friends/" + std::to_string(id), body,
               operation == "accept" ? "已同意好友申请" : "已解除好友关系或取消申请", [this, id, operation] {
                   if (operation == "accept")
                       for (auto& f : friends)
                           if (f.id == id) f.status = "accepted";
                   if (operation == "remove") {
                       friends.erase(
                           std::remove_if(friends.begin(), friends.end(), [id](const Friend& f) { return f.id == id; }),
                           friends.end());
                       std::vector<std::string> removed;
                       for (const auto& c : channels_)
                           if (c.second.peer == id) removed.push_back(c.first);
                       for (const auto& c : removed) end(c);
                   }
               });
    }
    std::string connect(int64_t peer) {
        auto id = cloudjson::uuid();
        channels_[id] = {peer, cloudjson::clock()};
        return id;
    }
    void send(const std::string& id, const std::string& message, bool closing) {
        auto it = channels_.find(id);
        if (it == channels_.end() || !loggedIn) return;
        if (pendingSends_ >= 64) {
            status = "消息发送过于频繁，已结束本次串门";
            end(id);
            return;
        }
        Json body = Json::object();
        body.set("peer", it->second.peer).set("channel", id).set("closing", closing);
        if (!message.empty()) body.set("message", message);
        if (closing) channels_.erase(it);
        ++pendingSends_;
        submit("send", body, token_, [this, id](const Response& response) {
            --pendingSends_;
            if (!decode(response)) end(id);
        });
    }
    void pump() {
        std::deque<Done> done;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            done.swap(done_);
        }
        for (auto& item : done)
            if (item.epoch == epoch_) {
                item.completion(item.response);
                changed();
            }
        const auto now = cloudjson::clock();
        if (loggedIn && connected && (now - lastSuccess_ > (enabled_ ? 35 : 65) || blockedUntil_.load() > std::time(nullptr)+30)) {
            connected = false;
            closeAll();
            friends.clear();
            directory.clear();
            peopleStamp_.clear();
            changed();
        }
        if (!loggedIn || polling_ || now < retryAt_ || blockedUntil_.load() > std::time(nullptr)) return;
        if (urgent_ || (isRoaming && isRoaming()!=wasRoaming_) || pendingEffort()!=lastEffort_ ||
            now-lastDispatch_ >= interval(now)) poll();
    }

   private:
    struct Channel {
        int64_t peer = 0;
        double created = 0;
    };
    using Completion = std::function<void(const Response&)>;
    struct Job {
        uint64_t epoch;
        std::string path, body, token;
        Completion completion;
    };
    struct Done {
        uint64_t epoch;
        Response response;
        Completion completion;
    };
    HTTP http_;
    std::mutex mutex_;
    std::condition_variable ready_;
    std::deque<Job> jobs_;
    std::deque<Done> done_;
    bool stopping_ = false;
    std::thread worker_;
    uint64_t epoch_ = 0, revision_ = 0;
    std::string token_, peerID_ = cloudjson::uuid(), name_ = "小猫", door_ = "closed";
    bool enabled_ = false, polling_ = false;
    int version_ = 7, pendingSends_ = 0;
    int64_t cursor_ = 0;
    bool urgent_ = true;
    double lastSuccess_ = 0, lastDispatch_ = 0, retryAt_ = 0, warmUntil_ = 0;
    std::atomic<double> blockedUntil_{0};
    int failures_ = 0;
    bool wasRoaming_ = false;
    double standingsSince_ = 0;
    double battleInterval_ = 30;
    std::string lastEffort_, peopleStamp_;
    std::string pendingEffort() const {
        if (!combat || combat->pending().empty()) return {};
        return cloudjson::text(combat->pending().front(),"event");
    }
    double interval(double now) const {
        if (!channels_.empty() || pendingSends_) return 1;
        double delay = enabled_ ? 12 : 30;
        if (enabled_ && std::any_of(friends.begin(),friends.end(),[](const auto& f){return f.online;})) delay = 10;
        if (now < warmUntil_) delay = 5;
        if (panelInterval) delay = std::min(delay,panelInterval());
        if (wasRoaming_) delay=std::min(delay,cloudjson::integer(battle,"roamLease")==20 ? 15.0 : 2.0);
        return std::min(delay,battleInterval_);
    }
    void pollFailed() {
        static constexpr double seconds[] = {5,15,30,60};
        if (loggedIn && blockedUntil_.load() <= std::time(nullptr)) {
            retryAt_ = cloudjson::clock()+seconds[failures_];
            failures_ = std::min(failures_+1,3);
        }
    }
    std::map<std::string, Channel> channels_;
    void changed() {
        if (onChanged) onChanged();
    }
    static User parseUser(const Json& j) {
        return {cloudjson::integer(j, "id"), cloudjson::text(j, "username"), cloudjson::text(j, "nickname")};
    }
    void submit(const std::string& path, const Json& body, const std::string& token, Completion completion) {
        Job job{epoch_, path, body.dump().value_or("{}"), token, std::move(completion)};
        {
            std::lock_guard<std::mutex> lock(mutex_);
            jobs_.push_back(std::move(job));
        }
        ready_.notify_one();
    }
    void run() {
        for (;;) {
            Job job;
            {
                std::unique_lock<std::mutex> lock(mutex_);
                ready_.wait(lock, [this] { return stopping_ || !jobs_.empty(); });
                if (stopping_) return;
                job = std::move(jobs_.front());
                jobs_.pop_front();
            }
            Response response;
            try {
                // Stop even jobs queued before the first edge rejection. A PHP
                // per-action JSON limit must not stall unrelated visit traffic.
                if (blockedUntil_.load() > std::time(nullptr)) {
                    response.error = "小聚请求受限，稍后自动恢复";
                } else {
                    response = http_(job.path, job.body, job.token);
                    if (response.code==429 && (job.path=="poll" || !Json::parse(response.body))) {
                        auto now = std::time(nullptr);
                        blockedUntil_ = now + cooldown(response,now);
                        response.error = "小聚请求受限，稍后自动恢复";
                    }
                }
            } catch (...) {
                response.error = "网络请求失败，请稍后重试";
            }
            std::fill(job.body.begin(), job.body.end(), '\0');
            std::fill(job.token.begin(), job.token.end(), '\0');
            {
                std::lock_guard<std::mutex> lock(mutex_);
                done_.push_back({job.epoch, std::move(response), std::move(job.completion)});
            }
        }
    }
    std::optional<Json> decode(const Response& response, bool authenticated = true) {
        auto json = Json::parse(response.body);
        if (response.code >= 200 && response.code < 300 && json && json->isObject()) return json;
        std::string reason = json ? cloudjson::text(*json, "error") : "";
        if (reason.empty())
            reason =
                response.error.empty() ? "服务暂时不可用（" + std::to_string(response.code) + "）" : response.error;
        if (response.code == 401 && authenticated) reset();
        status = reason;
        return std::nullopt;
    }
    void action(const std::string& path, const Json& body, const std::string& success, std::function<void()> complete) {
        if (busy || !connected) return;
        busy = true;
        ++revision_;
        peopleStamp_.clear();
        submit(path, body, token_, [this, success, complete](const Response& response) {
            busy = false;
            ++revision_;
            if (decode(response)) {
                status = success;
                complete();
                refreshSocial();
            }
        });
    }
    void poll() {
        polling_ = true;
        lastDispatch_ = cloudjson::clock();
        urgent_ = false;
        lastEffort_ = pendingEffort();
        const auto revision = revision_;
        Json body = Json::object();
        body.set("peer_id", peerID_)
            .set("name", name_)
            .set("door", door_)
            .set("version", version_)
            .set("enabled", enabled_)
            .set("peopleStamp", peopleStamp_)
            .set("after", cursor_);
        if (arenaPower) body.set("arena", true);
        if (arenaPower && !battleCard) body.set("power", arenaPower());
        if (battleCard) {
            battleCard(body);
            body.set("conductVersion",combat ? combat->conductVersion() : 0);
            body.set("adaptiveSync",1);
            wasRoaming_ = cloudjson::boolean(body,"roaming");
            if (standingsSince_>0 && battle.find("leaders")) body.set("standingsSince",standingsSince_);
            if (combat && user.id > 0 && combat->uid() == user.id && !combat->pending().empty()) {
                const auto& list = combat->pending();
                Json::Array batch;
                for (const auto& item:list) {
                    if (!battle.find("conductPenalty") && item.find("day")) continue;
                    batch.push_back(item);
                    if (batch.size()==8) break;
                }
                body.set("efforts",std::move(batch));
            }
        }
        if (reportsClaw) body.set("claw", true);
        submit("poll", body, token_, [this, revision](const Response& response) {
            polling_ = false;
            if (revision != revision_) {
                urgent_ = true;
                return;
            }
            auto data = decode(response);
            if (!data) { pollFailed(); return; }
            auto stamp = cloudjson::text(*data,"peopleStamp");
            const bool reusePeople = cloudjson::boolean(*data,"reusePeople") && !stamp.empty() && stamp==peopleStamp_;
            if ((!reusePeople && !data->find("friends")) || !data->find("events") || !data->find("user")) {
                peopleStamp_.clear();
                pollFailed();
                status = "同步响应不正确";
                return;
            }
            failures_ = 0;
            retryAt_ = 0;
            const bool reconnect = !connected;
            connected = true;
            lastSuccess_ = cloudjson::clock();
            if (reconnect) status = "已连接小聚";
            user = parseUser(*data->find("user"));
            auto snapshot = data->find("battle") ? *data->find("battle") : Json{};
            if (cloudjson::boolean(snapshot,"reuseStandings")) {
                for (auto field : {"leaders","myRank","betBoard","championPeer","bulletins","weekStart","medals"})
                    if (auto value=battle.find(field)) snapshot.set(field,*value);
            } else if (!urgent_) {
                auto stamp=snapshot.find("now");
                standingsSince_ = stamp ? stamp->asDouble().value_or(0) : 0;
            }
            battle = std::move(snapshot);
            battleInterval_ = 30;
            for (const auto& m : cloudjson::array(battle,"matches")) {
                const auto phase=cloudjson::text(m,"phase");
                if (phase=="invite") battleInterval_=std::min(battleInterval_,2.0);
                if (phase=="sealed" || (phase=="done" && m.find("endsAt") && !m.find("winnerSide"))) battleInterval_=1;
            }
            if (auto breaker=battle.find("breaker"))
                for (const auto& m : cloudjson::array(*breaker,"matches")) {
                    const auto phase=cloudjson::text(m,"phase");
                    if (phase=="carInvite") battleInterval_=std::min(battleInterval_,2.0);
                    if (phase=="carOpen" || phase=="carLive") battleInterval_=1;
                }
            if (combat) {
                combat->signIn(user.id);
                combat->receive(user.id, battle);
            }
            if (battle.isObject() && onBattle) onBattle(battle);
            peopleStamp_ = std::move(stamp);
            if (!reusePeople) {
                friends.clear();
                directory.clear();
                supportsVisibility = data->find("visibility") != nullptr;
                visibility = cloudjson::text(*data, "visibility") == "public" ? "public" : "private";
                for (const auto& item : cloudjson::array(*data, "friends")) {
                    Friend f;
                    static_cast<User&>(f) = parseUser(item);
                    f.status = cloudjson::text(item, "status");
                    f.incoming = cloudjson::boolean(item, "incoming");
                    f.online = cloudjson::boolean(item, "online");
                    f.peerID = cloudjson::text(item, "peer_id");
                    f.name = cloudjson::text(item, "name");
                    f.door = cloudjson::text(item, "door");
                    f.version = static_cast<int>(cloudjson::integer(item, "version"));
                    f.ranked = cloudjson::boolean(item,"ranked");
                    f.arena = cloudjson::boolean(item, "arena");
                    f.claw = cloudjson::boolean(item, "claw");
                    if (const auto* s = item.find("stamina"); s && s->asInt())
                        f.stamina = Stamina::clamp(*s->asInt());
                    if (const auto* power = item.find("power"); f.arena && power && power->asInt64())
                        f.power = static_cast<int>(std::clamp<int64_t>(*power->asInt64(), 1, 100));
                    friends.push_back(std::move(f));
                }
                if (visibility == "public")
                    for (const auto& item : cloudjson::array(*data, "directory")) {
                        DirectoryUser u;
                        static_cast<User&>(u) = parseUser(item);
                        u.online = cloudjson::boolean(item, "online");
                        directory.push_back(std::move(u));
                    }
            }
            std::set<int64_t> allowed;
            for (const auto& f : friends)
                if (f.online && f.status == "accepted") allowed.insert(f.id);
            std::vector<std::string> stale;
            for (const auto& c : channels_)
                if (!allowed.count(c.second.peer)) stale.push_back(c.first);
            for (const auto& id : stale) end(id);
            if (enabled_)
                for (const auto& event : cloudjson::array(*data, "events")) {
                    const auto id = cloudjson::integer(event, "id");
                    if (id <= cursor_) continue;
                    cursor_ = id;
                    const auto peer = cloudjson::integer(event, "sender");
                    if (!allowed.count(peer)) continue;
                    const auto channel = cloudjson::text(event, "channel"), message = cloudjson::text(event, "message");
                    const bool closing = cloudjson::boolean(event, "closing");
                    auto it = channels_.find(channel);
                    if (it == channels_.end()) {
                        auto parsed = Json::parse(message);
                        // 新连接只能由敲门、下战书或放飞爪开头
                        if (!parsed || !(parsed->find("knock") || parsed->find("challenge") || parsed->find("grab")))
                            continue;
                        channels_[channel] = {peer, cloudjson::clock()};
                        if (onIncoming) onIncoming(channel, peer);
                        it = channels_.find(channel);
                    }
                    if (it == channels_.end() || it->second.peer != peer) continue;
                    if (onMessage && !message.empty()) onMessage(channel, message, closing);
                    if (closing) end(channel);
                }
            std::set<std::string> active;
            for (const auto& item : cloudjson::array(*data, "active_channels"))
                if (item.asString()) active.insert(*item.asString());
            stale.clear();
            for (const auto& c : channels_)
                if (!active.count(c.first) && cloudjson::clock() - c.second.created > 5 && pendingSends_ == 0)
                    stale.push_back(c.first);
            for (const auto& id : stale) end(id);
        });
    }
    void end(const std::string& id) {
        if (channels_.erase(id) && onClosed) onClosed(id);
    }
    void closeAll() {
        std::vector<std::string> ids;
        for (const auto& c : channels_) ids.push_back(c.first);
        for (const auto& id : ids) end(id);
    }
    void reset() {
        if (combat) combat->signOut();
        ++epoch_;
        ++revision_;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            jobs_.clear();
        }
        token_.clear();
        loggedIn = false;
        connected = false;
        busy = false;
        polling_ = false;
        pendingSends_ = failures_ = 0;
        retryAt_ = warmUntil_ = standingsSince_ = 0;
        urgent_ = true;
        battleInterval_ = 30;
        lastEffort_.clear();
        peopleStamp_.clear();
        wasRoaming_ = false;
        cursor_ = 0;
        battle = {};
        user = {};
        friends.clear();
        directory.clear();
        visibility = "private";
        supportsVisibility = false;
        closeAll();
        if (saveToken) saveToken("");
        changed();
    }
};
}  // namespace coolcat
