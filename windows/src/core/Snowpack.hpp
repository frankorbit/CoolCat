#pragma once
// 从 Sources/Snowpack.swift 翻译：窗口顶上的积雪、脚印、飞出去的小雪块，以及画它们的路径。
// 纯逻辑（屏幕坐标，y 向上）。CGVector 用 CatPhysics.hpp 里的 Vector2；CGPath → Path。
// 和 Swift 的差别：
// - caps 是 std::unordered_map，遍历顺序和 Swift 的 Dictionary 一样不固定（Swift 每次启动也随机），
//   只影响同一帧里好几扇窗口一起滑落时取随机数的先后
// - Swift 里同一个参数列表 / 表达式里调好几次 random() 是从左到右求值；C++ 求值顺序不定，这里先按 Swift 的顺序取到局部变量里
#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include "CatPhysics.hpp"
#include "CatRoam.hpp"
#include "Geometry.hpp"
#include "Path.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Snowpack

/// 窗口顶上的积雪：下雪的季节里，能站的窗口上沿慢慢积一层雪；小猫走过留下一串脚印，
/// 落地溅起雪沫，抖爪子、甩身子时雪块飞出去；窗口一拖动，上面的雪整块滑落。
///
/// 纯逻辑，不碰窗口系统（屏幕坐标，y 向上），由调用方每帧喂窗口位置和小猫的状态，便于单测。
struct Snowpack {
    /// 一扇窗口顶上的雪
    struct Cap {
        /// 0…1：积了多厚
        float depth = 0;
        /// 上次看到时的窗口位置：挪了、改了大小，雪就滑下来
        Rect frame;
        /// 现在露在外面、能看到雪的那几段上沿（被前面的窗口挡住的部分不画）
        std::vector<RoamSurface> segments;
        /// 多久没看到这扇窗口了（切到别的桌面、最小化）：太久就忘掉
        float unseen = 0;
    };

    /// 一个脚印：跟着窗口走，记录相对窗口左边的位置；雪慢慢把它填平（越来越小）
    struct Print {
        int windowID = 0;
        float dx = 0;
        float age = 0;
        float size = 0;
    };

    /// 飞出去的小雪块：落地溅起的、抖下来的、窗口拖动时滑落的
    struct Clump {
        Pt pos;
        Vector2 vel;
        float size = 0;
        float age = 0;
        float life = 0;
    };

    enum class Shake {
        paw,
        body,
    };

    /// 真下雪时积满一层要多久（秒）
    static constexpr float growTime = 240;
    /// 不下雪了多久化完
    static constexpr float meltTime = 90;
    /// 预览时积得快、化得快
    static constexpr float previewGrowTime = 6;
    static constexpr float previewMeltTime = 8;
    /// 积到这么厚才算「踩得出脚印」「需要抖爪子」
    static constexpr float snowyDepth = 0.3f;
    /// 脚印多久被雪填平
    static constexpr float printLife = 40;
    static constexpr int maxPrints = 90;
    static constexpr int maxClumps = 160;
    /// 窗口太久没出现就不记了
    static constexpr float forgetAfter = 600;
    /// 雪块的重力（点/秒²）
    static constexpr float gravity = 900;

    /// Swift 是 private(set)：外部只读
    std::unordered_map<int, Cap> caps;
    std::vector<Print> prints;
    std::vector<Clump> clumps;
    /// 0…1：爪子上沾了多少雪（在雪里走就沾上，抖一抖就掉）
    float pawSnow = 0;

private:
    /// 每只猫各自的步态记录，避免多猫同场互相清零或重复踩脚印
    struct StepMark {
        int step = 0;
        int surface = 0;
    };

public:
    static constexpr const char* homeWalkerID = "home";
    /// 结构变了（窗口、段落、脚印增减）：画面要重建路径（Swift 是 private(set)：外部只读）
    int revision = 0;

private:
    std::unordered_map<std::string, StepMark> lastSteps;
    std::function<double()> random;

public:
    explicit Snowpack(std::function<double()> random = [] { return randomDouble(0, 1); })
        : random(std::move(random)) {}

    /// 窗口上沿的 id = 窗口号 × 8 + 段号 + 1；0 是屏幕底部
    static std::optional<int> windowID(int surfaceID) {
        if (surfaceID > 0) return (surfaceID - 1) / 8;
        return std::nullopt;
    }

    bool isEmpty() const { return caps.empty() && clumps.empty(); }

    /// 有雪可画（积了一点就算）
    bool hasVisibleSnow() const {
        for (const auto& entry : caps) {
            if (entry.second.depth > 0.02f && !entry.second.segments.empty()) return true;
        }
        return !clumps.empty();
    }

    /// 雪厚到会踩出脚印的那些面（给漫游逻辑：在这些面上走久了会抖爪子）
    std::unordered_set<int> snowySurfaces() const {
        std::unordered_set<int> out;
        for (const auto& entry : caps) {
            if (!(entry.second.depth >= snowyDepth)) continue;
            for (const auto& seg : entry.second.segments) out.insert(seg.id);
        }
        return out;
    }

    float depth(int onSurface) const {
        const std::optional<int> window = windowID(onSurface);
        if (!window) return 0;
        const auto it = caps.find(*window);
        return it == caps.end() ? 0 : it->second.depth;
    }

    // MARK: Per Frame

    /// - snowing: 现在该不该积雪
    /// - surfaces: 这次扫描到的能站的窗口上沿（已经去掉被挡住的部分）
    /// - frames: 这块屏幕上所有窗口的位置（挪没挪、关没关）
    /// - floorY: 屏幕底：雪块掉到这里就没了
    /// （Swift 里 growTime / meltTime 是夹在中间的默认参数；C++ 默认参数只能放末尾，所以拆成两个重载，参数顺序不变）
    void update(float dt, bool snowing, const std::vector<RoamSurface>& surfaces,
                const std::unordered_map<int, Rect>& frames, float floorY) {
        update(dt, snowing, Snowpack::growTime, Snowpack::meltTime, surfaces, frames, floorY);
    }

    void update(float dt, bool snowing, float growTime, float meltTime, const std::vector<RoamSurface>& surfaces,
                const std::unordered_map<int, Rect>& frames, float floorY) {
        std::unordered_map<int, std::vector<RoamSurface>> byWindow;
        for (const auto& surface : surfaces) {
            const std::optional<int> id = windowID(surface.id);
            if (!id) continue;
            byWindow[*id].push_back(surface);
        }
        reconcile(byWindow, frames, dt);
        // 新出现的窗口：从零开始积
        if (snowing) {
            for (const auto& entry : byWindow) {
                const int id = entry.first;
                if (caps.count(id) > 0) continue;
                const auto frame = frames.find(id);
                if (frame == frames.end()) continue;
                caps[id] = Cap{0, frame->second, entry.second, 0};
                revision += 1;
            }
        }
        accumulate(dt, snowing, growTime, meltTime);
        // 脚印慢慢被填平
        const size_t before = prints.size();
        for (auto& print : prints) print.age += dt;
        prints.erase(std::remove_if(prints.begin(), prints.end(),
                                    [&](const Print& p) { return p.age >= printLife || caps.count(p.windowID) == 0; }),
                     prints.end());
        if (prints.size() != before) revision += 1;
        pawSnow = std::max(0.0f, pawSnow - dt / 45);
        stepClumps(dt, floorY);
    }

private:
    /// 已经记着的窗口：挪了、改了大小就滑落；看不到了（切桌面、最小化）就先藏着
    void reconcile(const std::unordered_map<int, std::vector<RoamSurface>>& byWindow,
                   const std::unordered_map<int, Rect>& frames, float dt) {
        // Swift 遍历的是字典的副本：循环里改 caps 不影响这一轮遍历
        const std::unordered_map<int, Cap> snapshot = caps;
        for (const auto& entry : snapshot) {
            const int id = entry.first;
            Cap cap = entry.second;
            const auto frame = frames.find(id);
            if (frame != frames.end()) {
                if (moved(cap.frame, frame->second)) {
                    // 没看着它挪（藏着的时候挪的）：不凭空掉雪块，悄悄清零
                    if (cap.unseen == 0) shed(cap);
                    cap.depth = 0;
                    cap.frame = frame->second;
                    prints.erase(std::remove_if(prints.begin(), prints.end(),
                                                [&](const Print& p) { return p.windowID == id; }),
                                 prints.end());
                    revision += 1;
                }
                cap.unseen = 0;
            } else {
                cap.unseen += dt;
            }
            std::vector<RoamSurface> segments;
            if (frame != frames.end()) {
                const auto found = byWindow.find(id);
                if (found != byWindow.end()) segments = found->second;
            }
            if (segments != cap.segments) {
                cap.segments = segments;
                revision += 1;
            }
            caps[id] = cap;
        }
    }

    /// 积 / 化；化完了、或者太久没见到的窗口就忘掉
    void accumulate(float dt, bool snowing, float growTime, float meltTime) {
        const std::unordered_map<int, Cap> snapshot = caps;
        for (const auto& entry : snapshot) {
            const int id = entry.first;
            Cap cap = entry.second;
            if (snowing) {
                if (!cap.segments.empty()) cap.depth = std::min(1.0f, cap.depth + dt / std::max(0.1f, growTime));
            } else {
                cap.depth = std::max(0.0f, cap.depth - dt / std::max(0.1f, meltTime));
            }
            if ((cap.depth <= 0 && !snowing) || cap.unseen > forgetAfter) {
                caps.erase(id);
                prints.erase(std::remove_if(prints.begin(), prints.end(),
                                            [&](const Print& p) { return p.windowID == id; }),
                             prints.end());
                revision += 1;
            } else {
                caps[id] = cap;
            }
        }
    }

public:
    /// 这一帧小猫在干什么（踩脚印用）
    struct Walker {
        Pt pos;
        std::optional<int> surfaceID;
        /// 在走 / 跑 / 潜伏（站着、坐着不算）
        bool moving = false;
        bool running = false;
        /// 步态相位（弧度），每过半个周期落一步
        float gaitPhase = 0;
        float facing = 1;
    };

    /// 客人猫离开时清除步态缓存
    void forgetWalker(const std::string& id) { lastSteps.erase(id); }

    /// 小猫在窗口顶上走：每落一步踩一个脚印，跑起来往后踢雪沫
    /// - id: 小猫标识，默认主猫；客人猫用各自 ID，避免多猫同场互清步态
    /// - k: 小猫的体型缩放
    /// （Swift 里 id 是夹在中间的默认参数；C++ 默认参数只能放末尾，所以拆成两个重载，参数顺序不变）
    void track(const Walker& cat, float k) { track(cat, homeWalkerID, k); }

    void track(const Walker& cat, const std::string& id, float k) {
        const Pt pos = cat.pos;
        const float facing = cat.facing;
        const bool running = cat.running;
        const std::optional<int> window = cat.surfaceID ? windowID(*cat.surfaceID) : std::nullopt;
        const auto capIt = window ? caps.find(*window) : caps.end();
        const RoamSurface* seg = nullptr;
        if (cat.moving && cat.surfaceID && window && capIt != caps.end() && capIt->second.depth >= snowyDepth * 0.6f) {
            for (const auto& s : capIt->second.segments) {
                if (s.id == *cat.surfaceID) {
                    seg = &s;
                    break;
                }
            }
            if (seg && !seg->contains(pos.x, 2)) seg = nullptr;
        }
        if (!seg) {
            lastSteps.erase(id);
            return;
        }
        const int surface = *cat.surfaceID;
        const Cap cap = capIt->second;
        const RoamSurface segment = *seg;
        const int step = static_cast<int>(std::floor(cat.gaitPhase / kPi));
        // Swift 的 defer：不管从哪儿返回，最后都记下这一步
        const auto last = lastSteps.find(id);
        const bool fresh = last != lastSteps.end() && last->second.surface == surface && step != last->second.step;
        lastSteps[id] = StepMark{step, surface};
        if (!fresh) return;
        // 前后脚交替落在身体前后两侧
        const float spread = (step % 2 == 0 ? 14.0f : -14.0f) * k;
        const float x = std::min(std::max(pos.x + spread * facing, segment.minX + 2), segment.maxX - 2);
        prints.push_back(Print{*window, x - cap.frame.minX(), 0,
                               (running ? 1.15f : 1.0f) * (0.85f + static_cast<float>(random()) * 0.3f)});
        if (static_cast<int>(prints.size()) > maxPrints) {
            prints.erase(prints.begin(), prints.begin() + (static_cast<int>(prints.size()) - maxPrints));
        }
        if (id == homeWalkerID) {
            pawSnow = std::min(1.0f, pawSnow + 0.06f * cap.depth);
        }
        revision += 1;
        if (running) {
            // 往后踢起一两块雪沫
            const float top = segment.y + capHeight(cap.depth);
            for (int i = 0; i < 2; ++i) {
                const float vx = -facing * static_cast<float>(60 + random() * 90);
                const float vy = static_cast<float>(80 + random() * 120);
                const float clumpSize = static_cast<float>(1.2 + random() * 1.4);
                spawn(Pt{x, top}, vx, vy, clumpSize, 0.9f);
            }
        }
    }

    /// 落在积雪的窗口顶上：溅起一圈雪沫
    void puff(Pt pos, std::optional<int> surfaceID, bool affectHomePaw = true) {
        if (!surfaceID || !(depth(*surfaceID) >= snowyDepth * 0.6f)) return;
        const int surface = *surfaceID;
        const float top = pos.y + capHeight(depth(surface));
        for (int i = 0; i < 10; ++i) {
            const float side = i % 2 == 0 ? 1.0f : -1.0f;
            const float px = pos.x + side * static_cast<float>(random() * 12);
            const float vx = side * static_cast<float>(50 + random() * 110);
            const float vy = static_cast<float>(90 + random() * 140);
            const float clumpSize = static_cast<float>(1.3 + random() * 1.8);
            spawn(Pt{px, top}, vx, vy, clumpSize, 1.1f);
        }
        if (affectHomePaw) {
            pawSnow = std::min(1.0f, pawSnow + 0.15f);
        }
    }

    /// 抖爪子：爪子前面甩出几粒雪；甩身子：全身往四周飞雪
    void shakeOff(Shake kind, Pt pos, float facing, float k, std::optional<float> pawSnowLevel = std::nullopt) {
        switch (kind) {
            case Shake::paw: {
                const Pt paw{pos.x + facing * 24 * k, pos.y + 14 * k};
                const float level = pawSnowLevel.value_or(pawSnow);
                const int amount = 3 + static_cast<int>(level * 6);
                for (int i = 0; i < amount; ++i) {
                    const float vxForward = facing * static_cast<float>(40 + random() * 100);
                    const float vxJitter = static_cast<float>(random() - 0.5) * 60;
                    const float vy = static_cast<float>(40 + random() * 110);
                    const float clumpSize = static_cast<float>(1.1 + random() * 1.2);
                    spawn(paw, vxForward + vxJitter, vy, clumpSize, 1);
                }
                if (!pawSnowLevel) pawSnow *= 0.3f;
                break;
            }
            case Shake::body: {
                const Pt center{pos.x, pos.y + 45 * k};
                for (int i = 0; i < 22; ++i) {
                    const float angle = static_cast<float>(i) / 22 * 2 * kPi + static_cast<float>(random()) * 0.3f;
                    const float speed = static_cast<float>(110 + random() * 130);
                    const float clumpSize = static_cast<float>(1.2 + random() * 1.6);
                    spawn(Pt{center.x + std::cos(angle) * 24 * k, center.y + std::sin(angle) * 14 * k},
                          std::cos(angle) * speed, std::max(20.0f, std::sin(angle) * speed + 90), clumpSize, 1.2f);
                }
                if (!pawSnowLevel) pawSnow = 0;
                break;
            }
        }
    }

    // MARK: Geometry

    /// 雪层厚度（点）：薄薄一层到厚厚一层
    static float capHeight(float depth) { return depth <= 0.02f ? 0 : 2.5f + depth * 9; }

    /// 雪带底边压进窗口上沿多少点：盖住窗口边框，不留缝
    static constexpr float capOverlap = 2;

    /// 窗口挪动、改大小超过一点点才算（扫描坐标有半点的抖动）
    static bool moved(const Rect& a, const Rect& b) {
        return std::fabs(a.minX() - b.minX()) > 1.5f || std::fabs(a.minY() - b.minY()) > 1.5f ||
               std::fabs(a.width - b.width) > 1.5f || std::fabs(a.height - b.height) > 1.5f;
    }

private:
    // MARK: Private

    /// 窗口挪走了：雪按厚度碎成一串雪块掉下去
    void shed(const Cap& cap) {
        if (!(cap.depth > 0.05f)) return;
        const float top = capHeight(cap.depth);
        for (const auto& seg : cap.segments) {
            const int count = std::min(26, static_cast<int>(seg.width() / 16 * cap.depth) + 2);
            for (int i = 0; i < count; ++i) {
                const float x = seg.minX + static_cast<float>(random()) * seg.width();
                const float y = seg.y + static_cast<float>(random()) * top;
                const float vx = static_cast<float>(random() - 0.5) * 50;
                const float vy = static_cast<float>(random() * 60);
                const float clumpSize = static_cast<float>(1.6 + random() * 2.2 * cap.depth);
                spawn(Pt{x, y}, vx, vy, clumpSize, 2.2f);
            }
        }
    }

    void spawn(Pt pos, float vx, float vy, float size, float life) {
        if (!(static_cast<int>(clumps.size()) < maxClumps)) return;
        clumps.push_back(Clump{pos, Vector2{vx, vy}, size, 0, life});
    }

    void stepClumps(float dt, float floorY) {
        if (clumps.empty()) return;
        for (auto& clump : clumps) {
            clump.vel.dy -= gravity * dt;
            // 空气阻力：横着飞的很快慢下来
            clump.vel.dx *= std::max(0.0f, 1 - dt * 1.8f);
            clump.pos.x += clump.vel.dx * dt;
            clump.pos.y += clump.vel.dy * dt;
            clump.age += dt;
        }
        clumps.erase(std::remove_if(clumps.begin(), clumps.end(),
                                    [&](const Clump& c) { return c.age >= c.life || c.pos.y < floorY; }),
                     clumps.end());
    }

    // MARK: - Paths

public:
    /// 积雪层：每段上沿一条白色雪带。底边压住窗口上沿一点（不留缝），两端从窗口圆角上耷拉下来，
    /// 顶上一个个圆鼓包（同一扇窗口每次起伏都一样）
    /// - origin: 画布原点在屏幕上的位置（返回的路径在画布坐标里，y 向上）
    Path capPath(Pt origin) const { return capOutline(origin, false); }

    /// 雪带底部的阴影（淡蓝灰）：让一层雪看起来有厚度
    Path capShadePath(Pt origin) const { return capOutline(origin, true); }

private:
    Path capOutline(Pt origin, bool shade) const {
        Path path;
        for (const auto& entry : caps) {
            const int id = entry.first;
            const Cap& cap = entry.second;
            if (!(cap.depth > 0.02f)) continue;
            const float full = capHeight(cap.depth);
            for (const auto& seg : cap.segments) {
                if (!(seg.width() > 12)) continue;
                const float minX = seg.minX - origin.x;
                const float maxX = seg.maxX - origin.x;
                const float base = seg.y - origin.y - capOverlap;
                // 阴影只占雪带下面四成
                const float h = shade ? full * 0.4f + capOverlap : full + capOverlap;
                const float drape = std::min(full * 0.6f + 2, 6.0f);
                const float end = std::min(full * 1.3f + 4, seg.width() / 4);
                // 左端：从圆角外侧耷拉下来，再鼓上去
                path.move(Pt{minX + 1, base - drape});
                path.addCurve(Pt{minX + end, base + h * 0.9f}, Pt{minX - 1.5f, base + h * 0.5f},
                              Pt{minX + end * 0.35f, base + h * 1.05f});
                // 顶上的鼓包：每 16–24 点一个
                float x = minX + end;
                const float seed = static_cast<float>(id % 97);
                int i = 0;
                while (x < maxX - end - 1) {
                    const float width = 16 + 8 * (0.5f + 0.5f * std::sin(static_cast<float>(i) * 1.7f + seed));
                    const float next = std::min(maxX - end, x + width);
                    const float bump = 0.75f + 0.25f * std::sin((x + seg.minX) * 0.05f + seed);
                    path.addQuadCurve(Pt{next, base + h * 0.9f}, Pt{(x + next) / 2, base + h * (0.9f + 0.32f * bump)});
                    x = next;
                    i += 1;
                }
                // 右端
                path.addCurve(Pt{maxX - 1, base - drape}, Pt{maxX - end * 0.35f, base + h * 1.05f},
                              Pt{maxX + 1.5f, base + h * 0.5f});
                // 底边：贴着窗口上沿，中间稍微往下压一点
                path.addQuadCurve(Pt{minX + 1, base - drape}, Pt{(minX + maxX) / 2, base - 0.5f});
                path.closeSubpath();
            }
        }
        return path;
    }

public:
    /// 脚印：雪面上一个个浅浅的小坑，越来越浅（被新雪填平）
    Path printPath(Pt origin) const {
        Path path;
        for (const auto& print : prints) {
            const auto capIt = caps.find(print.windowID);
            if (capIt == caps.end() || !(capIt->second.depth > 0.15f)) continue;
            const Cap& cap = capIt->second;
            const float x = cap.frame.minX() + print.dx;
            const auto seg = std::find_if(cap.segments.begin(), cap.segments.end(),
                                          [&](const RoamSurface& s) { return s.contains(x, 3); });
            if (seg == cap.segments.end()) continue;
            const float h = capHeight(cap.depth);
            const float fill = std::pow(std::max(0.0f, 1 - print.age / printLife), 0.7f);
            const float w = 6.5f * print.size * fill;
            const float ph = 2.4f * print.size * fill;
            if (!(w > 0.8f)) continue;
            const Pt center{x - origin.x, seg->y - origin.y + h * 0.6f};
            path.addEllipse(Rect{center.x - w / 2, center.y - ph / 2, w, ph});
        }
        return path;
    }

    /// 飞着的雪块：一个个小圆，快消失时缩小
    Path clumpPath(Pt origin) const {
        Path path;
        for (const auto& clump : clumps) {
            const float r = clump.size * std::min(1.0f, (clump.life - clump.age) / 0.35f + 0.2f);
            if (!(r > 0.3f)) continue;
            const Pt center{clump.pos.x - origin.x, clump.pos.y - origin.y};
            path.addEllipse(Rect{center.x - r, center.y - r, r * 2, r * 2});
        }
        return path;
    }
};

}  // namespace coolcat
