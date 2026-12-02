#pragma once
// Sources/FileKick.swift 逐段翻译：踢飞的文件图标的物理（KickedFile）、哪些文件能踢（FileKickRules）、先踢哪个（FileKickOrder）。
// FileKickRules 的路径规则分两套：Style::posix 和 Swift 一字不差（macOS 的系统目录、~/.Trash）；
// Style::windows 换成 Windows 的系统目录、盘符根目录、$Recycle.Bin，比较不分大小写。
#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>
#include <string>
#include <unordered_set>
#include <vector>
#include "CatRoam.hpp"
#include "Geometry.hpp"
#include "Platform.hpp"

namespace coolcat {

/// CGFloat.random(in:) 的口子：默认走 randomFloat；测试里换成固定值，好和 Swift 逐帧对照
inline std::function<float(float, float)>& fileKickRandom() {
    static std::function<float(float, float)> source = [](float lo, float hi) { return randomFloat(lo, hi); };
    return source;
}

// MARK: - Kicked File

/// 飞行中的一个残影：那一帧图标的中心、角度、缩放
struct KickGhost {
    Pt center;
    float angle = 0;
    float scale = 1;

    friend bool operator==(const KickGhost& a, const KickGhost& b) {
        return a.center.x == b.center.x && a.center.y == b.center.y && a.angle == b.angle && a.scale == b.scale;
    }
};

/// 你让小猫踢飞的那个文件图标：从你右键的地方蹦出来 → 掉到下面的窗口顶 / 屏幕底，弹两下站稳 →
/// 等小猫跑来一脚踢中 → 转着圈、越飞越远地飞出屏幕。
///
/// 纯逻辑（屏幕坐标，y 向上；角度逆时针为正），由调用方每帧喂能落脚的面，便于单测
struct KickedFile {
    struct Phase {
        enum class Kind {
            /// 刚从原来的位置蹦起来（放大一下、抖一抖）
            popping,
            falling,
            /// 躺在某个面上，等小猫来踢
            resting,
            /// 被踢飞了
            flying,
            /// 飞出屏幕了（或者取消后淡出完了）
            gone,
        };
        Kind kind = Kind::popping;
        /// resting(surfaceID:)
        int surfaceID = 0;

        static Phase resting(int surfaceID) { return {Kind::resting, surfaceID}; }
        friend bool operator==(const Phase& a, const Phase& b) {
            return a.kind == b.kind && (a.kind != Kind::resting || a.surfaceID == b.surfaceID);
        }
        friend bool operator!=(const Phase& a, const Phase& b) { return !(a == b); }
    };

    static constexpr float popTime = 0.42f;
    static constexpr float gravity = 1500;
    /// 飞的时候重力小一点：踢出去的弧线又高又远，总能飞出屏幕
    static constexpr float flightGravity = 900;
    /// 飞着越来越远：最小缩到这么大
    static constexpr float farScale = 0.55f;
    static constexpr float fadeTime = 0.3f;
    /// 最多飞几秒（保险）
    static constexpr float maxFlight = 4;
    static constexpr int trailLength = 6;

    /// - Parameter center: 图标原来的中心（你右键的地方）
    KickedFile(Pt center, float size) : pos_{center.x, center.y - size / 2}, size_(size) {}

    /// 底边中点；飞起来之后是图标中心（绕中心翻跟头，轨迹才是一条干净的弧线）
    Pt pos() const { return pos_; }
    Pt vel() const { return vel_; }
    float angle() const { return angle_; }
    float spin() const { return spin_; }
    Phase phase() const { return phase_; }
    /// 图标边长（屏幕点）
    float size() const { return size_; }
    /// 这一阶段开始了多久
    float phaseTime() const { return phaseTime_; }
    /// 窗口顶上不去：只落在屏幕底
    bool onlyFloor() const { return onlyFloor_; }
    /// 取消了：原地缩小淡出
    bool cancelled() const { return cancelled_; }
    /// 踢中的那一点（画「砰」的冲击星）
    std::optional<Pt> impact() const { return impact_; }
    /// 飞行中最近几帧的位置（画残影）：最新的在最后
    const std::vector<KickGhost>& trail() const { return trail_; }

    bool isGone() const { return phase_.kind == Phase::Kind::gone; }
    bool isFlying() const { return phase_.kind == Phase::Kind::flying; }
    /// 还没被踢出去（取消的时候用：已经飞出去的就来不及了）
    bool canCancel() const {
        switch (phase_.kind) {
            case Phase::Kind::popping:
            case Phase::Kind::falling:
            case Phase::Kind::resting: return !cancelled_;
            case Phase::Kind::flying:
            case Phase::Kind::gone: return false;
        }
        return false;
    }

    /// 画的时候的缩放：蹦出来时先放大一下；飞远了变小；取消时缩没
    float scale() const {
        if (cancelled_) return std::max(0.0f, 1 - phaseTime_ / fadeTime);
        switch (phase_.kind) {
            case Phase::Kind::popping: return 1 + 0.18f * std::sin(kPi * std::min(1.0f, phaseTime_ / popTime));
            case Phase::Kind::flying: return std::max(farScale, 1 - phaseTime_ * 0.4f);
            default: return 1;
        }
    }

    float opacity() const { return cancelled_ ? std::max(0.0f, 1 - phaseTime_ / fadeTime) : 1; }

    /// 画的时候的角度：蹦出来时抖一抖；小猫逼近时（nervous）瑟瑟发抖
    float displayAngle(bool nervous, float time) const {
        switch (phase_.kind) {
            case Phase::Kind::popping:
                return angle_ + 0.16f * std::sin(phaseTime_ * 38) * (1 - std::min(1.0f, phaseTime_ / popTime));
            case Phase::Kind::resting:
                if (nervous && !cancelled_) return angle_ + 0.05f * std::sin(time * 46);
                return angle_;
            default: return angle_;
        }
    }

    /// 图标中心（画的时候绕中心转）
    Pt center() const {
        if (phase_.kind == Phase::Kind::flying || phase_.kind == Phase::Kind::gone) return pos_;
        const float s = scale();
        return {pos_.x - std::sin(angle_) * size_ / 2 * s, pos_.y + std::cos(angle_) * size_ / 2 * s};
    }

    /// 小猫该去的地方：躺着的那个面；还在蹦、在掉时预计会落在的那个面（先跑过去等着）
    /// - Parameter minWidth: 窗口上沿至少这么宽才落得住（小猫要能站在文件旁边踢）
    std::optional<RoamKickTarget> kickTarget(const std::vector<RoamSurface>& surfaces, const RoamSurface& floor,
                                             float minWidth) const {
        if (cancelled_) return std::nullopt;
        switch (phase_.kind) {
            case Phase::Kind::resting: return RoamKickTarget{phase_.surfaceID, pos_.x, size_ / 2, true};
            case Phase::Kind::popping:
            case Phase::Kind::falling: {
                const RoamSurface landing = landingSurface(pos_.y, surfaces, floor, minWidth);
                return RoamKickTarget{landing.id, clampX(pos_.x, landing), size_ / 2, false};
            }
            case Phase::Kind::flying:
            case Phase::Kind::gone: return std::nullopt;
        }
        return std::nullopt;
    }

    /// 窗口顶上不去：从那儿掉下来，落到屏幕底
    void dropToFloor() {
        if (onlyFloor_) return;
        onlyFloor_ = true;
        if (phase_.kind == Phase::Kind::resting && phase_.surfaceID != 0) enter({Phase::Kind::falling, 0});
    }

    /// 你按了 Esc：原地缩小淡出（已经踢出去的来不及了）
    void cancel() {
        if (!canCancel()) return;
        cancelled_ = true;
        phaseTime_ = 0;
    }

    /// 一脚踢中：往 dir 那边、仰角 angle 飞出去，边飞边转（往右踢顺时针翻跟头）
    void kick(float launch, float dir, float speed, float newSpin) {
        if (!canCancel()) return;
        impact_ = Pt{pos_.x - dir * size_ * 0.42f, pos_.y + size_ * 0.35f};
        pos_ = center();
        vel_ = Pt{std::cos(launch) * speed * dir, std::sin(launch) * speed};
        spin_ = -dir * std::fabs(newSpin);
        enter({Phase::Kind::flying, 0});
    }

    /// - Parameters:
    ///   - surfaces: 能落脚的窗口上沿（不含屏幕底）
    ///   - floor: 屏幕底
    ///   - bounds: 小猫这块屏幕：飞出去就算没了
    void update(float dt, const std::vector<RoamSurface>& surfaces, const RoamSurface& floor, float minWidth,
                const Rect& bounds) {
        phaseTime_ += dt;
        if (cancelled_) {
            if (phaseTime_ >= fadeTime) phase_ = {Phase::Kind::gone, 0};
            return;
        }
        switch (phase_.kind) {
            case Phase::Kind::popping:
                if (phaseTime_ >= popTime) {
                    // 从原来的位置往上一蹦，再掉下去
                    vel_ = Pt{0, 240};
                    spin_ = fileKickRandom()(-1.6f, 1.6f);
                    enter({Phase::Kind::falling, 0});
                }
                break;
            case Phase::Kind::falling: stepFalling(dt, surfaces, floor, minWidth); break;
            case Phase::Kind::resting: stepResting(phase_.surfaceID, dt, surfaces, floor); break;
            case Phase::Kind::flying: stepFlying(dt, bounds); break;
            case Phase::Kind::gone: break;
        }
    }

private:
    Pt pos_;
    Pt vel_{0, 0};
    float angle_ = 0;
    float spin_ = 0;
    Phase phase_;
    float size_ = 0;
    float phaseTime_ = 0;
    bool onlyFloor_ = false;
    bool cancelled_ = false;
    int bounces_ = 0;
    /// 躺在面上时离这段上沿左端多远：窗口挪动时跟着走
    float restDX_ = 0;
    std::optional<Pt> impact_;
    std::vector<KickGhost> trail_;

    void enter(Phase next) {
        phase_ = next;
        phaseTime_ = 0;
    }

    /// 脚下最高的那个面：够宽的窗口上沿（onlyFloor 时只算屏幕底），都没有就是屏幕底
    RoamSurface landingSurface(float height, const std::vector<RoamSurface>& surfaces, const RoamSurface& floor,
                               float minWidth) const {
        if (onlyFloor_) return floor;
        const RoamSurface* best = nullptr;
        for (const RoamSurface& s : surfaces) {
            if (s.id == floor.id || !(s.width() >= minWidth) || !s.contains(pos_.x) || !(s.y <= height + 0.5f)) continue;
            // max(by:) 并列时取第一个
            if (!best || best->y < s.y) best = &s;
        }
        return best ? *best : floor;
    }

    /// 落在面上时不探出边：整个图标都在面上
    float clampX(float value, const RoamSurface& surface) const {
        const float half = size_ / 2;
        if (!(surface.width() > size_)) return (surface.minX + surface.maxX) / 2;
        return std::min(std::max(value, surface.minX + half), surface.maxX - half);
    }

    void stepFalling(float dt, const std::vector<RoamSurface>& surfaces, const RoamSurface& floor, float minWidth) {
        vel_.y -= gravity * dt;
        const float newY = pos_.y + vel_.y * dt;
        angle_ += spin_ * dt;
        const RoamSurface landing = landingSurface(pos_.y, surfaces, floor, minWidth);
        if (!(newY <= landing.y)) {
            pos_.y = newY;
            return;
        }
        pos_.y = landing.y;
        pos_.x = clampX(pos_.x, landing);
        if (-vel_.y > 220 && bounces_ < 2) {
            // 弹起来：一次比一次低
            vel_.y = -vel_.y * 0.3f;
            spin_ *= -0.5f;
            bounces_ += 1;
        } else {
            vel_ = Pt{0, 0};
            spin_ = 0;
            restDX_ = pos_.x - landing.minX;
            enter(Phase::resting(landing.id));
        }
    }

    void stepResting(int id, float dt, const std::vector<RoamSurface>& surfaces, const RoamSurface& floor) {
        // 站正：转回 0
        angle_ += (0 - angle_) * std::min(1.0f, dt * 14);
        if (id == floor.id) {
            pos_.y = floor.y;
            pos_.x = clampX(pos_.x, floor);
            return;
        }
        // 窗口挪了就跟着挪；关了、被挡住了就接着往下掉
        auto here = std::find_if(surfaces.begin(), surfaces.end(), [&](const RoamSurface& s) { return s.id == id; });
        if (here == surfaces.end()) {
            vel_ = Pt{0, 0};
            bounces_ = 0;
            enter({Phase::Kind::falling, 0});
            return;
        }
        pos_ = Pt{clampX(here->minX + restDX_, *here), here->y};
    }

    void stepFlying(float dt, const Rect& bounds) {
        trail_.push_back(KickGhost{pos_, angle_, scale()});
        if (static_cast<int>(trail_.size()) > trailLength) {
            trail_.erase(trail_.begin(), trail_.begin() + (static_cast<long>(trail_.size()) - trailLength));
        }
        vel_.y -= flightGravity * dt;
        pos_.x += vel_.x * dt;
        pos_.y += vel_.y * dt;
        angle_ += spin_ * dt;
        // 整个图标（连同残影）都出了屏幕才算没了
        const float reach = size_ * scale();
        const bool out = pos_.x + reach < bounds.minX() || pos_.x - reach > bounds.maxX() ||
                         pos_.y - reach > bounds.maxY() || pos_.y + reach < bounds.minY();
        const Rect grown = bounds.insetBy(-size_, -size_);
        const bool trailOut =
            std::all_of(trail_.begin(), trail_.end(), [&](const KickGhost& g) { return !grown.contains(g.center); });
        if ((out && trailOut) || phaseTime_ > maxFlight) phase_ = {Phase::Kind::gone, 0};
    }
};

// MARK: - Rules

/// 哪些文件能让小猫踢：只移进废纸篓，系统要用的、整个主目录 / 磁盘、废纸篓里的、小猫自己都不踢
struct FileKickRules {
    struct Rejection {
        enum class Kind { nothing, notLocal, missing, protectedPath, alreadyInTrash, itsMe };
        Kind kind = Kind::nothing;
        /// missing / protected 的文件名
        std::string name;

        std::string message() const {
            switch (kind) {
                case Kind::nothing: return "没有选中文件";
                case Kind::notLocal: return "只能踢本机上的文件";
                case Kind::missing: return "「" + name + "」已经不在了";
                case Kind::protectedPath: return "「" + name + "」是系统要用的，小猫不敢踢";
                case Kind::alreadyInTrash: return trashWord() == "回收站" ? "已经在回收站里啦" : "已经在废纸篓里啦";
                case Kind::itsMe: return "小猫不踢自己 🙀";
            }
            return "";
        }

        friend bool operator==(const Rejection& a, const Rejection& b) { return a.kind == b.kind && a.name == b.name; }
    };

    /// Result<[URL], Rejection>
    struct Result {
        std::vector<std::string> valid;
        std::optional<Rejection> failure;
        explicit operator bool() const { return !failure.has_value(); }
    };

    enum class Style { posix, windows };

    /// 平台给的东西：主目录、小猫自己在哪（macOS 是 .app，Windows 是 exe）、文件在不在、Finder / 资源管理器里显示的名字
    struct Environment {
        std::string home;
        std::string app;
        std::function<bool(const std::string&)> fileExists;
        std::function<std::string(const std::string&)> displayName;
        Style style = defaultStyle();
        /// Windows：系统盘的几个目录（%SystemRoot%、Program Files……），平台装；posix 不用
        std::vector<std::string> windowsSystemPaths;
    };

    static Style defaultStyle() {
#if defined(_WIN32)
        return Style::windows;
#else
        return Style::posix;
#endif
    }

    /// 废纸篓在这个平台上叫什么（提示语里用）
    static std::string trashWord() { return defaultStyle() == Style::windows ? "回收站" : "废纸篓"; }

    /// 能不能踢：本机、存在、不是系统 / 主目录 / 磁盘根目录、不在废纸篓里、不是小猫自己
    static Result validate(const std::vector<std::string>& urls, const Environment& env) {
        if (urls.empty()) return {{}, Rejection{Rejection::Kind::nothing, {}}};
        return env.style == Style::windows ? validateWindows(urls, env) : validatePosix(urls, env);
    }

    /// URL.standardizedFileURL.path：去掉 "."、".."、重复的 "/" 和结尾的 "/"
    static std::string standardizedPosix(const std::string& path) {
        std::vector<std::string> parts;
        size_t start = 0;
        while (start <= path.size()) {
            const size_t slash = path.find('/', start);
            const std::string part = path.substr(start, slash == std::string::npos ? std::string::npos : slash - start);
            if (part == "..") {
                if (!parts.empty()) parts.pop_back();
            } else if (!part.empty() && part != ".") {
                parts.push_back(part);
            }
            if (slash == std::string::npos) break;
            start = slash + 1;
        }
        std::string out;
        for (const std::string& part : parts) out += "/" + part;
        return out.empty() ? "/" : out;
    }

    /// Windows 的规范路径：反斜杠、去掉 "." ".."、盘符大写；根目录保留结尾的 "\"（"C:\"），其余去掉
    static std::string standardizedWindows(const std::string& path) {
        std::string p = path;
        for (char& c : p) {
            if (c == '/') c = '\\';
        }
        std::string prefix;
        size_t i = 0;
        if (p.size() >= 2 && p[0] == '\\' && p[1] == '\\') {
            // UNC：\\server\share 当作根
            size_t server = p.find('\\', 2);
            size_t share = server == std::string::npos ? std::string::npos : p.find('\\', server + 1);
            prefix = p.substr(0, share);
            i = share == std::string::npos ? p.size() : share;
        } else if (p.size() >= 2 && p[1] == ':') {
            prefix = p.substr(0, 2);
            if (prefix[0] >= 'a' && prefix[0] <= 'z') prefix[0] = static_cast<char>(prefix[0] - 'a' + 'A');
            i = 2;
        }
        std::vector<std::string> parts;
        while (i <= p.size()) {
            const size_t slash = p.find('\\', i);
            const std::string part = p.substr(i, slash == std::string::npos ? std::string::npos : slash - i);
            if (part == "..") {
                if (!parts.empty()) parts.pop_back();
            } else if (!part.empty() && part != ".") {
                parts.push_back(part);
            }
            if (slash == std::string::npos) break;
            i = slash + 1;
        }
        std::string out = prefix;
        for (const std::string& part : parts) out += "\\" + part;
        if (parts.empty()) out += "\\";
        return out;
    }

private:
    static bool hasPrefix(const std::string& s, const std::string& prefix) {
        return s.compare(0, prefix.size(), prefix) == 0;
    }

    static std::string lower(std::string s) {
        for (char& c : s) {
            if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
        }
        return s;
    }

    static std::string nameOf(const Environment& env, const std::string& path) {
        if (env.displayName) return env.displayName(path);
        const size_t slash = path.find_last_of(env.style == Style::windows ? "\\/" : "/");
        return slash == std::string::npos ? path : path.substr(slash + 1);
    }

    /// URL.standardizedFileURL.path：再去掉开头的 /private（/private/var/… → /var/…），前提是去掉后的路径存在
    static std::string standardizedFile(const std::string& raw, const Environment& env) {
        const std::string path = standardizedPosix(raw);
        if (hasPrefix(path, "/private/") && env.fileExists && env.fileExists(path.substr(8))) return path.substr(8);
        return path;
    }

    static bool looksRemote(const std::string& url) { return url.find("://") != std::string::npos; }

    static Result validatePosix(const std::vector<std::string>& urls, const Environment& env) {
        const std::string homePath = standardizedFile(env.home, env);
        const std::string trashPath = homePath + "/.Trash";
        const std::unordered_set<std::string> protectedPaths = {
            "/",      "/System", "/Library", "/Applications", "/Users", "/Volumes",
            "/private", "/usr",  "/bin",     "/sbin",         "/etc",   "/var",
            "/opt",   "/cores",  homePath,   trashPath,       homePath + "/Library",
            homePath + "/Desktop", homePath + "/Documents", homePath + "/Downloads"};
        std::vector<std::string> valid;
        for (const std::string& url : urls) {
            if (looksRemote(url)) return {{}, Rejection{Rejection::Kind::notLocal, {}}};
            const std::string path = standardizedFile(url, env);
            const std::string name = nameOf(env, path);
            if (!(env.fileExists && env.fileExists(path))) return {{}, Rejection{Rejection::Kind::missing, name}};
            // pathComponents：["/", "Volumes", "盘名"]
            size_t slashes = static_cast<size_t>(std::count(path.begin(), path.end(), '/'));
            const bool volumeRoot = path != "/" && slashes == 2 && hasPrefix(path, "/Volumes/");
            if (protectedPaths.count(path) || volumeRoot) return {{}, Rejection{Rejection::Kind::protectedPath, name}};
            if (hasPrefix(path, trashPath + "/") || path.find("/.Trashes/") != std::string::npos) {
                return {{}, Rejection{Rejection::Kind::alreadyInTrash, {}}};
            }
            if (path == standardizedFile(env.app, env)) return {{}, Rejection{Rejection::Kind::itsMe, {}}};
            valid.push_back(path);
        }
        return {valid, std::nullopt};
    }

    /// Windows：盘符 / 共享根目录、系统目录、主目录和它下面的几个大目录、回收站里的、CoolCat.exe 和它所在的目录都不踢
    static Result validateWindows(const std::vector<std::string>& urls, const Environment& env) {
        const std::string home = standardizedWindows(env.home);
        std::unordered_set<std::string> protectedPaths;
        for (const std::string& p : {home, home + "\\AppData", home + "\\Desktop", home + "\\Documents",
                                     home + "\\Downloads", home + "\\OneDrive"}) {
            protectedPaths.insert(lower(p));
        }
        for (const std::string& p : env.windowsSystemPaths) protectedPaths.insert(lower(standardizedWindows(p)));
        const std::string app = lower(standardizedWindows(env.app));
        const size_t appSlash = app.find_last_of('\\');
        const std::string appDir = appSlash == std::string::npos ? std::string() : app.substr(0, appSlash);
        std::vector<std::string> valid;
        for (const std::string& url : urls) {
            if (looksRemote(url)) return {{}, Rejection{Rejection::Kind::notLocal, {}}};
            const std::string path = standardizedWindows(url);
            const std::string key = lower(path);
            const std::string name = nameOf(env, path);
            if (!(env.fileExists && env.fileExists(path))) return {{}, Rejection{Rejection::Kind::missing, name}};
            const bool driveRoot = !key.empty() && key.back() == '\\';
            if (protectedPaths.count(key) || driveRoot) return {{}, Rejection{Rejection::Kind::protectedPath, name}};
            const std::string recycle = "\\$recycle.bin";
            const bool endsInRecycle =
                key.size() >= recycle.size() && key.compare(key.size() - recycle.size(), recycle.size(), recycle) == 0;
            if (key.find(recycle + "\\") != std::string::npos || endsInRecycle) {
                return {{}, Rejection{Rejection::Kind::alreadyInTrash, {}}};
            }
            if (key == app || key == appDir) return {{}, Rejection{Rejection::Kind::itsMe, {}}};
            valid.push_back(path);
        }
        return {valid, std::nullopt};
    }
};

// MARK: - Order

/// 好几个文件一起踢：小猫先踢离它最近的那个，踢完再挑剩下里最近的
struct FileKickOrder {
    struct Candidate {
        int id = 0;
        Pt spot;
    };

    /// - Parameters:
    ///   - candidates: 还能踢的文件：编号和它落脚的那一点
    ///   - cat: 小猫现在在哪
    /// - Returns: 最近那个的编号；没有就是 nil
    static std::optional<int> nearest(const std::vector<Candidate>& candidates, Pt cat) {
        const Candidate* best = nullptr;
        float bestDistance = 0;
        for (const Candidate& c : candidates) {
            const float distance = std::hypot(c.spot.x - cat.x, c.spot.y - cat.y);
            // min(by:)：并列时取第一个
            if (!best || distance < bestDistance) {
                best = &c;
                bestDistance = distance;
            }
        }
        return best ? std::optional<int>(best->id) : std::nullopt;
    }

    /// 没有各自位置的文件（资源管理器窗口里的、列表视图里的）：以你右键的地方为中心横着排开，间距是 1.3 个图标
    static std::vector<Pt> clusterSpots(int count, Pt point, float size) {
        std::vector<Pt> out;
        for (int index = 0; index < count; ++index) {
            out.push_back(Pt{point.x + (static_cast<float>(index) - static_cast<float>(count - 1) / 2) * size * 1.3f,
                             point.y});
        }
        return out;
    }
};

}  // namespace coolcat
