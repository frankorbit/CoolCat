#pragma once
// 机械飞爪（Swift 的 VisitClaw.swift）：飞爪的一趟动作（ClawRig）、抓的一方正在进行的那一趟（ClawGrabPlan）、
// 飞爪在哪块屏幕上飞（ClawScene）、记住同事的猫长什么样（VisitLookbook）、飞爪的画法（ClawArt）。纯逻辑 + Canvas 画法，不碰窗口
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include "Canvas.hpp"
#include "Color.hpp"
#include "Geometry.hpp"
#include "Json.hpp"
#include "Platform.hpp"
#include "VisitProtocol.hpp"

namespace coolcat {

// MARK: - Claw Rig

/// 机械飞爪的一趟动作：爪尖这一帧在哪、爪子张开多少、手里有没有猫。纯逻辑，时间由调用方传入。
/// 爪尖 = 拎猫时揪住后颈的那一点；飞爪从屏幕顶外面进出（offscreen 是飞出屏幕顶要再往上飞多远，装得下整只吊着的猫）
struct ClawRig {
    enum class Mission {
        /// 被抓的一方：从屏幕顶飞到猫头上 → 合爪揪住后颈 → 拎着猫飞出屏幕顶
        snatch,
        /// 抓的一方出发：从屏幕顶飞到自家猫头顶上方 → 张合两下 → 嗖地飞出屏幕顶去抓
        launch,
        /// 抓的一方送货：拎着抓来的猫从屏幕顶飞到落点 → 松爪 → 飞回屏幕顶外
        deliver,
        /// 扑空：空爪从屏幕顶降下来一截，摇摇头，飞回去
        miss,
    };

    struct Frame {
        Pt tip;
        /// 0 = 合拢，1 = 完全张开
        float open = 0;
        /// 爪子里拎着猫
        bool holding = false;
        /// 左右晃（扑空时摇头、拎着猫时荡一荡），弧度
        float sway = 0;
        /// 这一趟演完了
        bool done = false;
    };

    Mission mission = Mission::snatch;
    double start = 0;
    /// 屏幕顶（飞爪从这儿进出）
    float top = 0;
    /// 爪尖要到的地方
    Pt target;
    /// 飞出屏幕顶以后爪尖还要再往上多少才算整只（连吊着的猫）看不见
    float offscreen = 0;

    static constexpr double descend = 0.9;
    static constexpr double grip = 0.35;
    static constexpr double lift = 1.0;
    static constexpr double deliverDescend = 1.1;
    static constexpr double release = 0.35;

    /// 拎着猫时：揪住的后颈离脚底多远（侧身小猫画布单位）。脚底 = 爪尖往下这么多、往背后挪一点
    static constexpr float gripAboveFeet = 92;
    static constexpr float gripBehind = 6;

    /// 屏幕顶外面、正对着目标的那个点
    Pt outside() const { return Pt{target.x, top + offscreen}; }

    double duration() const {
        switch (mission) {
            case Mission::snatch: return descend + grip + lift;
            case Mission::launch: return 0.6 + 0.55 + 0.4;
            case Mission::deliver: return deliverDescend + release + 0.7;
            case Mission::miss: return 0.7 + 0.9 + 0.5;
        }
        return 0;
    }

    bool isDone(double now) const { return now - start >= duration(); }

    Frame frame(double now) const {
        const double t = std::max(0.0, now - start);
        switch (mission) {
            case Mission::snatch: return snatchFrame(t);
            case Mission::launch: return launchFrame(t);
            case Mission::deliver: return deliverFrame(t);
            case Mission::miss: return missFrame(t);
        }
        return Frame{};
    }

    /// 爪尖在 tip、猫朝 facing 时，猫脚底在哪（unit = 侧身小猫画布单位对应的屏幕像素）
    static Pt feet(Pt tip, float facing, float unit) {
        return Pt{tip.x + facing * gripBehind * unit, tip.y - gripAboveFeet * unit};
    }

    /// 猫脚底在 feet、朝 facing 时，飞爪要揪的后颈在哪
    static Pt gripPoint(Pt feet, float facing, float unit) {
        return Pt{feet.x - facing * gripBehind * unit, feet.y + gripAboveFeet * unit};
    }

    /// 飞出屏幕顶要再往上飞多远：飞爪本身加上吊着的一整只猫
    static float offscreenMargin(float unit) { return (gripAboveFeet + 80) * unit; }

private:
    static Frame make(Pt tip, float open, bool holding, float sway, bool done) {
        Frame f;
        f.tip = tip;
        f.open = open;
        f.holding = holding;
        f.sway = sway;
        f.done = done;
        return f;
    }

    Frame snatchFrame(double t) const {
        if (t < descend) return make(mix(outside(), target, ease(t / descend)), 1, false, 0, false);
        if (t < descend + grip) {
            const float p = static_cast<float>((t - descend) / grip);
            return make(target, 1 - p, p > 0.5f, 0, false);
        }
        const float p = ease(std::min(1.0, (t - descend - grip) / lift));
        const float swing = std::sin(static_cast<float>(t) * 9) * 0.12f * (1 - p);
        return make(mix(target, outside(), p), 0, true, swing, t >= duration());
    }

    Frame launchFrame(double t) const {
        if (t < 0.6) return make(mix(outside(), target, ease(t / 0.6)), 0.3f, false, 0, false);
        if (t < 1.15) {
            // 原地张合两下：瞄准、热身
            const double p = (t - 0.6) / 0.55;
            const float open = 0.5f + 0.5f * std::sin(static_cast<float>(p) * kPi * 4 - kPi / 2);
            return make(target, open, false, 0, false);
        }
        const float p = ease(std::min(1.0, (t - 1.15) / 0.4));
        return make(mix(target, outside(), p), 0.3f, false, 0, t >= duration());
    }

    Frame deliverFrame(double t) const {
        if (t < deliverDescend) {
            const float p = ease(t / deliverDescend);
            const float swing = std::sin(static_cast<float>(t) * 8) * 0.14f * p;
            return make(mix(outside(), target, p), 0, true, swing, false);
        }
        if (t < deliverDescend + release) {
            const float p = static_cast<float>((t - deliverDescend) / release);
            return make(target, p, p < 0.3f, 0, false);
        }
        const float p = ease(std::min(1.0, (t - deliverDescend - release) / 0.7));
        return make(mix(target, outside(), p), 1, false, 0, t >= duration());
    }

    Frame missFrame(double t) const {
        if (t < 0.7) return make(mix(outside(), target, ease(t / 0.7)), 1, false, 0, false);
        if (t < 1.6) {
            // 空着爪子合上、摇头：没抓着
            const float p = static_cast<float>((t - 0.7) / 0.9);
            return make(target, std::max(0.0f, 1 - p * 3), false, std::sin(p * kPi * 6) * 0.3f * (1 - p), false);
        }
        const float p = ease(std::min(1.0, (t - 1.6) / 0.5));
        return make(mix(target, outside(), p), 0, false, 0, t >= duration());
    }

    static constexpr float kPi = 3.14159265358979323846f;

    static Pt mix(Pt a, Pt b, float p) { return Pt{a.x + (b.x - a.x) * p, a.y + (b.y - a.y) * p}; }

    static float ease(double x) {
        const float c = static_cast<float>(std::min(1.0, std::max(0.0, x)));
        return c * c * (3 - 2 * c);
    }
};

// MARK: - Claw Grab (grabber side)

/// 抓的一方正在进行的一趟飞爪（同一时间只抓一只）
struct ClawGrabPlan {
    enum class Stage {
        /// 飞爪出发（飞出屏幕顶去抓）
        launching,
        /// 飞出去了，等对方那边拎起猫（旧版本 / 连不上的直接抓分身，不用等）
        fishing,
        /// 拎着猫飞回来
        delivering,
        /// 扑空了，空爪飞回来摇摇头
        missing,
    };

    /// 抓来的为什么是分身
    enum class StandIn {
        /// 对方版本旧，不认得飞爪
        oldVersion,
        /// 连不上对方的电脑（防火墙挡着）
        unreachable,
        /// 演示（`--claw-demo`）
        demo,
    };

    std::string peerID;
    std::string peerName;
    Stage stage = Stage::launching;
    double since = 0;
    /// 抓到的猫（本尊的名片，或分身的样子）
    std::optional<CatProfile> prey;
    /// 抓来的是分身（nullopt = 本尊：对方回了 grabbed，之后这条连接接着当串门连接用）
    std::optional<StandIn> standIn;
    /// 对方的协议版本（抓到本尊时对方说的）
    int version = VisitService::protocolVersion;
    /// 抓的是公网好友：消息经小聚转发，来回各要一两秒，等对方拎起猫要多等一会儿
    bool relayed = false;
    /// 扑空了：对方回了 busy（reason 是原始值），或者本尊半路挣脱了（escaped）
    bool missed = false;
    std::optional<std::string> missReason;
    bool escaped = false;
    /// 送货时挂在爪子上的那只客人猫
    std::optional<std::string> visitorID;

    ClawGrabPlan(std::string peerID, std::string peerName, double since, Stage stage = Stage::launching)
        : peerID(std::move(peerID)), peerName(std::move(peerName)), stage(stage), since(since) {}

    /// 飞出去以后最多等多久对方拎起猫（对方那边飞爪下降、合爪、拎走要两秒多，加上网络）
    static constexpr double fishTimeout = 9;
    /// 公网好友：两头各约 1 秒同步，再加对方那边拎猫的两秒多
    static constexpr double relayFishTimeout = 16;
    /// 这一趟最多等多久对方拎起猫
    double fishPatience() const { return relayed ? relayFishTimeout : fishTimeout; }
    /// 飞出去以后这么久还没连上对方的电脑：当作被防火墙挡了
    static constexpr double connectTimeout = 3;
    /// 飞爪出发的动画演完、至少在屏幕外等多久再回来（分身也装模作样地抓一会儿）
    static constexpr double minFishing = 1.2;
};

/// 抓的一方这一帧飞爪在哪块屏幕上飞
struct ClawScene {
    /// 侧身小猫画布单位对应的屏幕像素（飞爪跟着猫一起缩放）
    float unit = 1;
    /// 屏幕顶（飞爪从这儿进出）
    float top = 0;
    /// 出发时爪尖悬在哪（自家猫头顶上方）
    Pt launchSpot;
    /// 送货时在哪松爪（爪尖）
    Pt dropSpot;
    /// 螺旋桨转的时钟
    float time = 0;

    float offscreen() const { return ClawRig::offscreenMargin(unit); }
};

// MARK: - Lookbook

/// 记住同事的猫长什么样（来串过门、被飞爪抓来过的）：飞爪抓旧版本同事的猫时照着画分身。
/// 按名字记（对方的编号每次启动都变）；存在偏好里（Windows 是注册表），最多记 24 位，最久没见的先忘
struct VisitLookbook {
    struct Entry {
        CatProfile profile;
        Date seen = 0;
    };

    std::map<std::string, Entry> looks;

    static constexpr size_t limit = 24;
    static constexpr const char* defaultsKey = "visitLookbook";

    void remember(const CatProfile& profile, const std::string& name, Date date) {
        CatProfile card = profile;
        // 伤是那一次的，下次画分身不带
        card.injuries = std::nullopt;
        looks[name] = Entry{card, date};
        while (looks.size() > limit) {
            auto oldest = std::min_element(looks.begin(), looks.end(), [](const auto& a, const auto& b) {
                return a.second.seen < b.second.seen;
            });
            looks.erase(oldest);
        }
    }

    std::optional<CatProfile> look(const std::string& name) const {
        auto it = looks.find(name);
        if (it == looks.end()) return std::nullopt;
        return it->second.profile;
    }

    static VisitLookbook load(const DefaultsStore& defaults = Defaults::standard()) {
        VisitLookbook book;
        const std::optional<std::string> text = defaults.string(defaultsKey);
        if (!text) return book;
        const std::optional<Json> json = Json::parse(*text);
        if (!json || !json->isObject()) return book;
        for (const auto& member : *json->asObject()) {
            const Json* profile = member.second.find("profile");
            const Json* seen = member.second.find("seen");
            if (!profile || !seen) continue;
            std::optional<CatProfile> decoded = CatProfile::decode(*profile);
            const std::optional<double> date = seen->asDouble();
            if (!decoded || !date) continue;
            book.looks[member.first] = Entry{*decoded, *date};
        }
        return book;
    }

    void save(DefaultsStore& defaults = Defaults::standard()) const {
        Json out = Json::object();
        for (const auto& entry : looks) {
            Json item = Json::object();
            item.set("profile", entry.second.profile.encode());
            item.set("seen", Json(entry.second.seen));
            out.set(entry.first, item);
        }
        if (const std::optional<std::string> text = out.dump()) defaults.setString(defaultsKey, *text);
    }

    /// 稳定的小哈希（FNV-1a，按 Unicode 标量算，和 Swift 一样）：同一个名字每次抓来的分身都长一个样
    static int stableIndex(const std::string& name, int count) {
        if (count <= 0) return 0;
        uint32_t hash = 2166136261u;
        for (const uint32_t scalar : scalars(name)) {
            hash ^= scalar;
            hash *= 16777619u;
        }
        return static_cast<int>(hash % static_cast<uint32_t>(count));
    }

private:
    /// UTF-8 → Unicode 标量（坏字节按 U+FFFD 算，和 Swift 的 String 解码一样）
    static std::vector<uint32_t> scalars(const std::string& s) {
        std::vector<uint32_t> out;
        size_t i = 0;
        while (i < s.size()) {
            const auto byte = static_cast<unsigned char>(s[i]);
            int extra = 0;
            uint32_t value = 0;
            if (byte < 0x80) {
                value = byte;
            } else if ((byte & 0xE0) == 0xC0) {
                extra = 1;
                value = byte & 0x1F;
            } else if ((byte & 0xF0) == 0xE0) {
                extra = 2;
                value = byte & 0x0F;
            } else if ((byte & 0xF8) == 0xF0) {
                extra = 3;
                value = byte & 0x07;
            } else {
                out.push_back(0xFFFD);
                ++i;
                continue;
            }
            if (i + static_cast<size_t>(extra) >= s.size()) {
                // 截断的多字节序列
                out.push_back(0xFFFD);
                break;
            }
            bool ok = true;
            for (int k = 1; k <= extra; ++k) {
                const auto next = static_cast<unsigned char>(s[i + static_cast<size_t>(k)]);
                if ((next & 0xC0) != 0x80) {
                    ok = false;
                    break;
                }
                value = (value << 6) | (next & 0x3F);
            }
            if (!ok) {
                out.push_back(0xFFFD);
                ++i;
                continue;
            }
            out.push_back(value);
            i += static_cast<size_t>(extra) + 1;
        }
        return out;
    }
};

// MARK: - Claw Art

/// 飞爪的画法（画布单位，y 朝上；和侧身小猫同一套单位，跟着猫一起缩放）
struct ClawArt {
    struct State {
        /// 0 = 合拢，1 = 张开
        float open = 1;
        /// 绕爪尖左右晃（弧度）
        float sway = 0;
        /// 螺旋桨转的时钟
        float time = 0;
    };

    static constexpr float canvasWidth = 130;
    static constexpr float canvasHeight = 120;
    /// 爪尖（揪后颈的那一点）在画布上的位置
    static constexpr float tipX = 65;
    static constexpr float tipY = 34;

    static void draw(Canvas& ctx, const State& state) {
        ctx.saveGState();
        ctx.translateBy(tipX, tipY);
        ctx.rotate(state.sway);
        drawBody(ctx, state.time);
        drawProng(ctx, Pt{-11, 20}, -1, state.open, steelDark());
        drawProng(ctx, Pt{11, 20}, 1, state.open, steelDark());
        ctx.restoreGState();
    }

private:
    static Color steel() { return Color{0.36f, 0.39f, 0.44f, 1}; }
    static Color steelDark() { return Color{0.2f, 0.22f, 0.26f, 1}; }
    static Color steelLight() { return Color{0.78f, 0.81f, 0.86f, 1}; }
    static Color stripe() { return Color{1, 0.55f, 0.16f, 1}; }
    static Color eye() { return Color{0.35f, 0.95f, 1, 1}; }

    static void drawBody(Canvas& ctx, float time) {
        // 桅杆 + 螺旋桨
        ctx.setFillColor(steelDark());
        ctx.fill(Rect{-2.5f, 50, 5, 12});
        const float spin = std::cos(time * 42);
        ctx.setFillColor(steelLight().withAlpha(0.28f));
        ctx.fillEllipse(Rect{-36, 60, 72, 7});
        ctx.setStrokeColor(steelDark());
        ctx.setLineWidth(3);
        ctx.setLineCap(LineCap::Round);
        ctx.beginPath();
        ctx.move(Pt{-34 * spin, 63.5f});
        ctx.addLine(Pt{34 * spin, 63.5f});
        ctx.strokePath();
        ctx.setFillColor(stripe());
        ctx.fillEllipse(Rect{-4, 60, 8, 7});

        // 机身：圆角铁盒，橙色腰带，两只青色电子眼
        const Path body = Path::roundedRectIn(Rect{-22, 18, 44, 33}, 11, 11);
        ctx.beginPath();
        ctx.addPath(body);
        ctx.setFillColor(steel());
        ctx.fillPath();
        ctx.saveGState();
        ctx.beginPath();
        ctx.addPath(body);
        ctx.clip();
        ctx.setFillColor(steelLight().withAlpha(0.35f));
        ctx.fill(Rect{-22, 40, 44, 11});
        ctx.setFillColor(stripe());
        ctx.fill(Rect{-22, 22, 44, 5});
        ctx.restoreGState();
        ctx.beginPath();
        ctx.addPath(body);
        ctx.setStrokeColor(steelDark());
        ctx.setLineWidth(2);
        ctx.strokePath();
        for (const float x : {-8.5f, 8.5f}) {
            ctx.setFillColor(steelDark());
            ctx.fillEllipse(Rect{x - 5, 30, 10, 10});
            ctx.setFillColor(eye());
            ctx.fillEllipse(Rect{x - 3.2f, 31.8f, 6.4f, 6.4f});
            ctx.setFillColor(Color{1, 1, 1, 1});
            ctx.fillEllipse(Rect{x - 1.6f, 35, 2.2f, 2.2f});
        }
    }

    /// 一根钢爪：上一节从机身往下（张开时往外撇），下一节往里勾；side 是哪一边（-1 左、1 右）
    static void drawProng(Canvas& ctx, Pt pivot, float side, float open, const Color& color) {
        const float spread = side * (0.22f + 0.75f * open);
        const float upper = 17;
        const float lower = 15;
        // 角度从正下方量起，往外为正
        const float a1 = -3.14159265358979323846f / 2 + spread;
        const Pt knee{pivot.x + std::cos(a1) * upper, pivot.y + std::sin(a1) * upper};
        const float curl = -side * (0.95f - 0.35f * open);
        const float a2 = a1 + curl;
        const Pt end{knee.x + std::cos(a2) * lower, knee.y + std::sin(a2) * lower};
        ctx.setStrokeColor(color);
        ctx.setLineCap(LineCap::Round);
        ctx.setLineJoin(LineJoin::Round);
        ctx.setLineWidth(5);
        ctx.beginPath();
        ctx.move(pivot);
        ctx.addLine(knee);
        ctx.addLine(end);
        ctx.strokePath();
        ctx.setFillColor(steelDark());
        ctx.fillEllipse(Rect{knee.x - 3.5f, knee.y - 3.5f, 7, 7});
        ctx.setFillColor(steelLight());
        ctx.fillEllipse(Rect{knee.x - 1.5f, knee.y - 1.5f, 3, 3});
    }
};

}  // namespace coolcat
