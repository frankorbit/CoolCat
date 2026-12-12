#pragma once
// Sources/FileKickCompanion.swift 逐段翻译（+ FinderBridge.swift 里和平台无关的结果类型）：「小猫踢飞（移到回收站）」的 App 这一侧。
// 和 Finder / 资源管理器打交道的几件事（取图标、一次移进回收站、自己删、放回原处、屏幕、鼠标位置）都走 FileKickPlatform 口子，
// Windows 实现在 win/FileKickWin.hpp。
//   · macOS 的 Finder 右键服务 kickFile(_:userData:error:) → kickFiles(paths)：资源管理器的「发送到」快捷方式
//     （CoolCat.exe --kick-file <路径>…）和菜单里的「踢资源管理器里选中的文件」都走它
//   · 全局监听右键（NSEvent.addGlobalMonitorForEvents）→ noteContextClick(point, now)：平台的鼠标钩子收到右键时调
#include <algorithm>
#include <functional>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include "CanvasImage.hpp"
#include "CatRenderer.hpp"
#include "CatRoam.hpp"
#include "FileKick.hpp"
#include "Platform.hpp"
#include "RoamScan.hpp"

namespace coolcat {

/// 被小猫踢的文件图标（屏幕坐标；角度逆时针为正，绕图标中心转）。Swift 里定义在 DeskOverlay.swift
struct FileKickSprite {
    Pt center;
    float angle = 0;
    float scale = 1;
    float opacity = 1;
    /// 图标边长（屏幕点）
    float size = 0;
    /// 飞行中的残影：最新的在最后
    std::vector<KickGhost> trail;
    /// 这个文件的图（和资源管理器里一样的图标）
    std::optional<CanvasImage> icon;
};

/// FinderBridge 的结果类型
struct FinderBridgeTrash {
    enum class Failure {
        /// 你没允许 CoolCat 控制 Finder（-1743；Windows 不会有）
        notAuthorized,
        failed,
    };

    /// 删一个文件的结果：删之前它在桌面上的位置（屏幕坐标，只有桌面上的才有）、在回收站里的位置
    struct Trashed {
        std::optional<Pt> desktopSpot;
        std::optional<std::string> inTrash;
        bool trashed = false;
    };

    /// Result<[Trashed], Failure>
    struct Outcome {
        std::vector<Trashed> items;
        std::optional<Failure> failure;
    };
};

/// 平台口子
struct FileKickPlatform {
    using Icons = std::vector<std::optional<CanvasImage>>;
    /// FinderBridge.thumbnails：和资源管理器里看到的一样的图标；拿到了（最多等 0.8 秒）在主线程调 completion
    std::function<void(const std::vector<std::string>&, float size, std::function<void(Icons)>)> thumbnails;
    /// 后台跑 work，跑完回主线程跑 done（Windows：std::thread + 主线程队列）；没装就在当前线程顺序跑
    std::function<void(std::function<void()> work, std::function<void()> done)> runInBackground;
    /// FinderBridge.trash：一次移进回收站（能「还原」），顺便给出桌面上的图标位置
    std::function<FinderBridgeTrash::Outcome(const std::vector<std::string>&)> trash;
    /// FileManager.trashItem：一个文件自己删；成功返回回收站里的位置（可能拿不到），失败把原因写进 error
    std::function<bool(const std::string& path, std::optional<std::string>& inTrash, std::string& error)> trashItem;
    /// FileManager.moveItem(at: inTrash, to: original)：从回收站放回原处
    std::function<bool(const std::string& inTrash, const std::string& original)> restore;
    /// NSScreen.screens
    std::function<std::vector<RoamScreen>()> screens;
    /// NSEvent.mouseLocation（屏幕坐标，y 向上）
    std::function<Pt()> mouseLocation;
    /// FileKickRules.validate 要的主目录、小猫自己在哪……
    std::function<FileKickRules::Environment()> rulesEnvironment;
};

// MARK: - File Kick Companion

/// 「小猫踢飞（移到回收站）」的 App 这一侧：接资源管理器「发送到」（和菜单里的「小猫踢飞文件…」），
/// 先把文件移进回收站，同时在每个文件原来的地方蹦出它的图标；每帧推进图标的物理、告诉漫游小猫下一个去踢哪个
/// （从近到远一个个踢）；踢中时让图标转着飞出屏幕。踢之前按 Esc 可以取消（还没踢的文件从回收站放回原处）。
///
/// 只移进回收站，绝不永久删除；系统目录、主目录、磁盘根目录、小猫自己都不让踢
class FileKickCompanion {
public:
    /// 提示气泡（踢进去了、没踢动、取消了）
    std::function<void(const std::string&)> onNotice;
    /// 小猫藏起来了：问调用方能不能踢（藏着就不踢，免得文件凭空消失）
    std::function<bool()> canKick;
    FileKickPlatform platform;

    /// 图标边长（侧身小猫画布单位，乘体型缩放）：比猫身子略小一点
    static constexpr float iconUnits = 46;
    /// 右键多久之内调起的服务，算是从右键的地方蹦出来
    static constexpr double contextClickMaxAge = 15;
    /// 一次最多踢几个：再多屏幕上就乱成一锅粥了
    static constexpr int maxFiles = 20;
    /// 相邻两个文件蹦出来错开多久
    static constexpr float spawnStagger = 0.06f;

    bool isBusy() const { return !items_.empty() || trashing_; }
    /// 屏幕上有文件图标（扫窗口勤快点，文件要跟着窗口走）
    bool hasFiles() const {
        return std::any_of(items_.begin(), items_.end(), [](const Kickable& k) { return k.file.has_value(); });
    }
    /// 文件在哪块屏幕上（你右键的地方）：小猫这一趟去那块屏幕；nil = 小猫自己那块（菜单里选的文件）
    const std::optional<RoamScreen>& targetScreen() const { return targetScreen_; }

    /// 平台的鼠标钩子收到右键（或 Ctrl + 左键）时调：Swift 的全局鼠标监听
    void noteContextClick(Pt point, double now = mediaTime()) { lastContextClick_ = ContextClick{point, now}; }

    // MARK: Requests

    /// Finder 右键服务 kickFile 的 Windows 版：资源管理器「发送到 → CoolCat 小猫踢飞」、菜单里的「踢选中的文件」
    void kickFiles(const std::vector<std::string>& paths) {
        if (paths.empty()) {
            if (onNotice) onNotice("请先在资源管理器里选中要踢的文件");
            return;
        }
        std::optional<Pt> recent;
        if (lastContextClick_ && mediaTime() - lastContextClick_->at < contextClickMaxAge) {
            recent = lastContextClick_->point;
        }
        request(paths, recent ? recent : mouseLocation());
    }

    /// 踢这些文件。point = 你右键的地方（屏幕坐标）：桌面上的文件从各自的位置蹦出来，其余的以这里为中心排开；
    /// nil = 从屏幕顶上掉下来（菜单里选的文件）
    void request(const std::vector<std::string>& urls, std::optional<Pt> point) {
        if (isBusy()) {
            if (onNotice) onNotice("小猫正忙着踢上一批呢");
            return;
        }
        if (canKick && !canKick()) {
            if (onNotice) onNotice("小猫藏起来了，先显示小猫再让它踢吧");
            return;
        }
        const FileKickRules::Result result =
            FileKickRules::validate(urls, platform.rulesEnvironment ? platform.rulesEnvironment() : FileKickRules::Environment{});
        if (!result) {
            if (onNotice) onNotice(result.failure->message());
            return;
        }
        std::vector<std::string> targets = result.valid;
        if (static_cast<int>(targets.size()) > maxFiles) {
            targets.resize(maxFiles);
            if (onNotice) {
                onNotice("一次最多踢 " + std::to_string(maxFiles) + " 个，先踢前 " + std::to_string(maxFiles) + " 个");
            }
        }
        targetScreen_.reset();
        if (point && platform.screens) {
            for (const RoamScreen& screen : platform.screens()) {
                if (screen.frame.contains(*point)) {
                    targetScreen_ = screen;
                    break;
                }
            }
        }
        trashing_ = true;
        targetsByCat_.clear();
        kickedNames_.clear();
        assistedByVisitor_ = false;
        size_ = iconUnits * CatSettings::shared().scale * CatRenderer::walkerArtScale * screenPixelsPerPoint();
        // 先照资源管理器的样子拿图标（文件还在原处才拿得到），再移进回收站
        auto proceed = [this, targets, point](FileKickPlatform::Icons icons) {
            icons.resize(targets.size());
            moveToTrash(targets, icons, point);
        };
        if (platform.thumbnails) {
            platform.thumbnails(targets, size_, proceed);
        } else {
            proceed(FileKickPlatform::Icons(targets.size()));
        }
    }

    /// Esc：还没踢出去的不踢了，从回收站放回原处（已经飞出去的来不及了）
    void cancel() {
        std::vector<Kickable> pending;
        for (const Kickable& item : items_) {
            if (!item.launched && (item.file ? item.file->canCancel() : true)) pending.push_back(item);
        }
        if (pending.empty()) return;
        std::vector<std::string> failed;
        for (const Kickable& item : pending) {
            if (!item.inTrash) {
                failed.push_back(lastPathComponent(item.original));
                continue;
            }
            if (!(platform.restore && platform.restore(*item.inTrash, item.original))) {
                failed.push_back(lastPathComponent(item.original));
            }
        }
        std::unordered_set<int> pendingIDs;
        for (const Kickable& item : pending) pendingIDs.insert(item.id);
        // 已经蹦出来的缩小淡出；还没蹦出来的直接不要了
        std::vector<Kickable> kept;
        for (Kickable item : items_) {
            if (!pendingIDs.count(item.id)) {
                kept.push_back(std::move(item));
                continue;
            }
            if (!item.file) continue;
            item.file->cancel();
            kept.push_back(std::move(item));
        }
        items_ = std::move(kept);
        targetsByCat_.clear();
        assistedByVisitor_ = false;
        if (onNotice) {
            onNotice(failed.empty() ? "好吧，不踢了，放回去啦"
                                    : "「" + failed[0] + "」没放回去，去" + FileKickRules::trashWord() + "里「" +
                                          (FileKickRules::defaultStyle() == FileKickRules::Style::windows ? "还原" : "放回原处") +
                                          "」吧");
        }
    }

    // MARK: Roam Hooks

    /// 小猫一脚踢中：正在踢的那个往那个角度飞出去；全踢完了冒个气泡
    void kicked(float angle, float dir, const std::string& catID = "home") {
        auto claim = targetsByCat_.find(catID);
        if (claim == targetsByCat_.end()) return;
        const int id = claim->second;
        targetsByCat_.erase(claim);
        auto it = std::find_if(items_.begin(), items_.end(), [&](const Kickable& k) { return k.id == id; });
        if (it == items_.end() || !it->file || !it->file->canCancel()) return;
        if (catID != "home") assistedByVisitor_ = true;
        it->file->kick(angle, dir, fileKickRandom()(1500, 1900), fileKickRandom()(9, 14));
        it->launched = true;
        kickedNames_.push_back(lastPathComponent(it->original));
        const bool remaining = std::any_of(items_.begin(), items_.end(), [](const Kickable& k) {
            return !k.launched && (k.file ? k.file->canCancel() : true);
        });
        if (remaining) return;
        const size_t count = kickedNames_.size();
        const std::string trash = FileKickRules::trashWord();
        if (!onNotice) return;
        if (count == 1) {
            onNotice("🗑️ 把「" + kickedNames_[0] + "」踢进" + trash + "啦");
        } else if (assistedByVisitor_) {
            onNotice("🗑️ 小猫们一起把 " + std::to_string(count) + " 个文件踢进" + trash + "啦");
        } else {
            onNotice("🗑️ 把 " + std::to_string(count) + " 个文件踢进" + trash + "啦");
        }
    }

    /// 正在踢的那个落在小猫上不去的窗口顶上：让它掉到屏幕底
    void targetUnreachable(const std::string& catID = "home") {
        auto claim = targetsByCat_.find(catID);
        if (claim == targetsByCat_.end()) return;
        auto it = std::find_if(items_.begin(), items_.end(), [&](const Kickable& k) { return k.id == claim->second; });
        if (it != items_.end() && it->file) it->file->dropToFloor();
    }

    /// 客人猫要走了或消失了：释放它占住的那个文件，让别的猫去踢
    void releaseClaim(const std::string& catID) { targetsByCat_.erase(catID); }

    // MARK: Per Frame

    /// 每帧：一个个放出等着的图标、推进物理；全飞出屏幕就收工
    /// - Parameter screen: 小猫这一帧在哪块屏幕上活动（surfaces、floor 都是这块屏幕的）
    void update(float dt, const std::vector<RoamSurface>& surfaces, const RoamSurface& floor, const RoamScreen& screen,
                float scale) {
        time_ += dt;
        // 文件在另一块屏幕上、小猫还没回座位换过去：图标先别蹦（这一帧的窗口、地面都是另一块屏幕的）
        const bool screenReady = targetScreen_ ? *targetScreen_ == screen : true;
        const float minWidth = landingWidth(size_, scale);
        for (Kickable& item : items_) {
            if (!item.file) {
                if (!screenReady) continue;
                item.delay -= dt;
                if (!(item.delay <= 0)) continue;
                item.file = KickedFile(spawnPoint(item.origin, size_, screen), size_);
            }
            item.file->update(dt, surfaces, floor, minWidth, screen.frame);
        }
        items_.erase(std::remove_if(items_.begin(), items_.end(),
                                    [](const Kickable& k) { return k.file && k.file->isGone(); }),
                     items_.end());
        if (items_.empty() && !trashing_) {
            targetScreen_.reset();
            targetsByCat_.clear();
            assistedByVisitor_ = false;
        }
    }

    /// 这只猫下一个去踢哪个：选定了就一直是它；踢完了挑剩下里没被别的猫认领、且离它最近的（还在掉的按它会落到的地方算）
    /// - Parameter cat: 小猫现在在哪（在座位上就是座位）
    std::optional<RoamKickTarget> kickTarget(const std::vector<RoamSurface>& surfaces, const RoamSurface& floor,
                                             float scale, Pt cat, const std::string& catID = "home") {
        // 还有没蹦出来的：等全都出来了再挑（不然先蹦出来的那个总被挑中，不一定是最近的）
        if (std::any_of(items_.begin(), items_.end(), [](const Kickable& k) { return !k.file; })) return std::nullopt;
        const float minWidth = landingWidth(size_, scale);
        std::vector<std::pair<int, RoamKickTarget>> targets;
        for (const Kickable& item : items_) {
            if (item.launched || !item.file) continue;
            if (const std::optional<RoamKickTarget> t = item.file->kickTarget(surfaces, floor, minWidth)) {
                targets.emplace_back(item.id, *t);
            }
        }
        auto targetFor = [&](int id) -> const RoamKickTarget* {
            for (const auto& entry : targets) {
                if (entry.first == id) return &entry.second;
            }
            return nullptr;
        };
        for (auto it = targetsByCat_.begin(); it != targetsByCat_.end();) {
            it = targetFor(it->second) ? std::next(it) : targetsByCat_.erase(it);
        }
        if (auto locked = targetsByCat_.find(catID); locked != targetsByCat_.end()) {
            if (const RoamKickTarget* t = targetFor(locked->second)) return *t;
        }
        std::unordered_set<int> claimed;
        for (const auto& entry : targetsByCat_) claimed.insert(entry.second);
        auto surfaceY = [&](int id) {
            if (floor.id == id) return floor.y;
            for (const RoamSurface& s : surfaces) {
                if (s.id == id) return s.y;
            }
            return floor.y;
        };
        std::vector<FileKickOrder::Candidate> candidates;
        for (const auto& [id, target] : targets) {
            if (!claimed.count(id)) candidates.push_back({id, Pt{target.x, surfaceY(target.surfaceID)}});
        }
        const std::optional<int> picked = FileKickOrder::nearest(candidates, cat);
        if (!picked) return std::nullopt;
        targetsByCat_[catID] = *picked;
        return *targetFor(*picked);
    }

    /// 覆盖层上画的图标；任意一只小猫靠近时瑟瑟发抖
    std::vector<FileKickSprite> sprites(const std::vector<float>& catXs, float scale) const {
        std::vector<FileKickSprite> out;
        for (const Kickable& item : items_) {
            if (!item.file) continue;
            const KickedFile& file = *item.file;
            const bool nervous = std::any_of(catXs.begin(), catXs.end(),
                                             [&](float x) { return std::fabs(x - file.pos().x) < 150 * scale; });
            out.push_back(FileKickSprite{file.center(), file.displayAngle(nervous, time_), file.scale(), file.opacity(),
                                         file.size(), file.isFlying() ? file.trail() : std::vector<KickGhost>{},
                                         item.icon});
        }
        return out;
    }

private:
    /// 一个要踢的文件：图标、物理、在回收站里的位置
    struct Kickable {
        int id = 0;
        std::string original;
        std::optional<std::string> inTrash;
        std::optional<CanvasImage> icon;
        /// 图标从哪儿蹦出来（屏幕坐标）；nil = 从屏幕顶上掉下来（菜单里选的文件）
        std::optional<Pt> origin;
        /// 还要等多久才蹦出来：几个文件错开一点，不在同一帧
        float delay = 0;
        std::optional<KickedFile> file;
        /// 已经被踢出去了
        bool launched = false;
    };

    /// 进了回收站的一个文件：它是第几个、在回收站里的位置、删之前在桌面上的位置
    struct Moved {
        size_t index = 0;
        std::optional<std::string> inTrash;
        std::optional<Pt> spot;
    };

    struct ContextClick {
        Pt point;
        double at = 0;
    };

    std::vector<Kickable> items_;
    /// 每只猫正在去踢的那个（猫标识 → 文件编号）：选定了就不换，免得半路改主意来回跑，也不会两只猫抢同一个
    std::unordered_map<std::string, int> targetsByCat_;
    /// 这一批里已经踢出去的
    std::vector<std::string> kickedNames_;
    /// 这一批是否有客人猫帮忙一起踢
    bool assistedByVisitor_ = false;
    std::optional<RoamScreen> targetScreen_;
    /// 正在取图标、移进回收站（后台）
    bool trashing_ = false;
    float size_ = 0;
    float time_ = 0;
    /// 最近一次右键（或 Control + 左键）的位置和时刻：拿不到图标位置时就从这里蹦出来
    std::optional<ContextClick> lastContextClick_;

    std::optional<Pt> mouseLocation() const {
        return platform.mouseLocation ? std::optional<Pt>(platform.mouseLocation()) : std::nullopt;
    }

    /// URL.lastPathComponent（两种分隔符都认）
    static std::string lastPathComponent(const std::string& path) {
        const size_t slash = path.find_last_of("/\\");
        return slash == std::string::npos ? path : path.substr(slash + 1);
    }

    /// 移进回收站放到后台（网络盘可能要一会儿）；移完了图标才蹦出来：原来的图标消失、这个蹦出来，像它自己跳出来的
    void moveToTrash(const std::vector<std::string>& targets, const FileKickPlatform::Icons& icons,
                     std::optional<Pt> point) {
        struct Work {
            std::vector<Moved> moved;
            std::optional<std::string> failure;
            bool finderDenied = false;
        };
        auto work = std::make_shared<Work>();
        FileKickPlatform platformCopy = platform;
        auto background = [work, targets, platformCopy] {
            // 先请资源管理器一次删完（顺便问桌面上的图标在哪）
            std::vector<FinderBridgeTrash::Trashed> results;
            if (platformCopy.trash) {
                FinderBridgeTrash::Outcome outcome = platformCopy.trash(targets);
                if (outcome.failure) {
                    work->finderDenied = *outcome.failure == FinderBridgeTrash::Failure::notAuthorized;
                } else {
                    results = std::move(outcome.items);
                }
            }
            results.resize(targets.size());
            for (size_t index = 0; index < targets.size(); ++index) {
                const FinderBridgeTrash::Trashed& result = results[index];
                if (result.trashed) {
                    work->moved.push_back(Moved{index, result.inTrash, result.desktopSpot});
                    continue;
                }
                // 没删成：自己删
                std::optional<std::string> resulting;
                std::string error = "无法移到回收站";
                if (platformCopy.trashItem && platformCopy.trashItem(targets[index], resulting, error)) {
                    work->moved.push_back(Moved{index, resulting, std::nullopt});
                } else if (!work->failure) {
                    work->failure = "没踢动「" + lastPathComponent(targets[index]) + "」：" + error;
                }
            }
        };
        auto done = [this, work, targets, icons, point] {
            trashing_ = false;
            if (work->finderDenied && onNotice) {
                onNotice("在「隐私与安全性 → 自动化」里允许 CoolCat 控制 Finder，原图标就会马上消失");
            }
            // 没进回收站的不演；进去了的照样踢
            if (work->failure && onNotice) onNotice(*work->failure);
            if (work->moved.empty()) {
                targetScreen_.reset();
                return;
            }
            std::optional<std::vector<Pt>> cluster;
            if (point) cluster = FileKickOrder::clusterSpots(static_cast<int>(work->moved.size()), *point, size_);
            items_.clear();
            for (size_t order = 0; order < work->moved.size(); ++order) {
                const Moved& entry = work->moved[order];
                Kickable item;
                item.id = static_cast<int>(order);
                item.original = targets[entry.index];
                item.inTrash = entry.inTrash;
                item.icon = entry.index < icons.size() ? icons[entry.index] : std::nullopt;
                item.origin = entry.spot ? entry.spot : (cluster ? std::optional<Pt>((*cluster)[order]) : std::nullopt);
                item.delay = static_cast<float>(order) * spawnStagger;
                items_.push_back(std::move(item));
            }
        };
        if (platform.runInBackground) {
            platform.runInBackground(background, done);
        } else {
            background();
            done();
        }
    }

    /// 窗口上沿至少这么宽，文件才落得住：小猫要能站在文件任意一边踢
    static float landingWidth(float size, float scale) {
        return 2 * (RoamDirector::kickReach * scale + size / 2 + 30 * scale) + 4;
    }

    /// 图标从哪儿蹦出来：原来的地方（挪进可用区域里）；不在小猫这块屏幕上、或者没有位置，就从屏幕顶上掉下来
    static Pt spawnPoint(const std::optional<Pt>& point, float size, const RoamScreen& screen) {
        const Rect& visible = screen.visibleFrame;
        const float half = size / 2;
        if (!point || !screen.frame.contains(*point)) {
            const float spread = visible.width * 0.25f;
            return Pt{visible.midX() + fileKickRandom()(-spread, spread), visible.maxY() - half};
        }
        return Pt{std::min(std::max(point->x, visible.minX() + half), visible.maxX() - half),
                  std::min(std::max(point->y, visible.minY() + half), visible.maxY() - half)};
    }
};

}  // namespace coolcat
