#pragma once
// 小本本里的客人名册和打架战绩：Sources/VisitNotebook.swift 逐段翻译（纯逻辑）。
#include <algorithm>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>
#include "Platform.hpp"
#include "VisitInteraction.hpp"
#include "VisitProtocol.hpp"

namespace coolcat {

// MARK: - Guest Book

/// 小本本里记的一位客人：长什么样（画头像）、来过几次、在我家遭遇了什么
struct VisitGuestEntry {
    CatProfile profile;
    int visits = 0;
    int hits = 0;
    int bullies = 0;
    int fish = 0;
    int leashes = 0;
    /// 和我家猫打架：被打赢 / 打赢了我家猫
    int beaten = 0;
    int beatUs = 0;
    Date lastSeen = 0;

    std::string name() const { return profile.displayName(); }

    /// 头像下面的几句小字（我家猫的口气）
    std::vector<std::string> notes() const {
        std::vector<std::string> notes = {visits <= 1 ? "来玩过 1 次" : "来玩过 " + std::to_string(visits) + " 次"};
        if (hits > 0) notes.push_back("挨过我 " + std::to_string(hits) + " 拳");
        if (bullies > 0) notes.push_back("被揪过 " + std::to_string(bullies) + " 次尾巴");
        if (leashes > 0) notes.push_back("被拴过 " + std::to_string(leashes) + " 回");
        if (fish > 0) notes.push_back("蹭了 " + std::to_string(fish) + " 条鱼");
        return notes;
    }

    /// 盖个章：打架的手下败将 / 打不过的冤家 / 饭友
    std::optional<std::string> stamp() const {
        if (beatUs > beaten) return std::string("冤家");
        if (beaten > 0) return std::string("手下败将");
        if (fish >= 2) return std::string("饭友");
        return std::nullopt;
    }

    friend bool operator==(const VisitGuestEntry& a, const VisitGuestEntry& b) {
        return a.profile == b.profile && a.visits == b.visits && a.hits == b.hits && a.bullies == b.bullies &&
               a.fish == b.fish && a.leashes == b.leashes && a.beaten == b.beaten && a.beatUs == b.beatUs &&
               a.lastSeen == b.lastSeen;
    }
    friend bool operator!=(const VisitGuestEntry& a, const VisitGuestEntry& b) { return !(a == b); }
};

/// 小本本：来我家玩过的客人、打架战绩。记仇记恩在 VisitMemory，串门日记在 tripHistory。只在内存里，退出就忘
/// Swift 里的字段都是 private(set)：只在本类里写
struct VisitNotebook {
    /// 按客人的名字记（名片上只有名字能对上：串门时对方主人家只告诉我们名字）
    std::unordered_map<std::string, VisitGuestEntry> guests;
    int fightsWon = 0;
    int fightsLost = 0;
    /// 最多记几位客人（最久没来的先忘）
    static constexpr int guestLimit = 12;

    void guestArrived(const CatProfile& profile, Date date) {
        const std::string key = profile.displayName();
        auto found = guests.find(key);
        VisitGuestEntry entry;
        if (found != guests.end()) {
            entry = found->second;
        } else {
            entry.profile = profile;
            entry.lastSeen = date;
        }
        entry.profile = profile;
        entry.visits += 1;
        entry.lastSeen = date;
        guests[key] = entry;
        if (static_cast<int>(guests.size()) > guestLimit) {
            auto oldest = std::min_element(guests.begin(), guests.end(), [](const auto& a, const auto& b) {
                return a.second.lastSeen < b.second.lastSeen;
            });
            if (oldest != guests.end()) guests.erase(oldest->second.name());
        }
    }

    /// 我家对客人做了什么（真的演出来那一刻才记，排着没演的不算）
    void did(VisitEvent event, const std::string& name) {
        auto found = guests.find(name);
        if (found == guests.end()) return;
        VisitGuestEntry entry = found->second;
        switch (event) {
            case VisitEvent::hit: entry.hits += 1; break;
            case VisitEvent::bully: entry.bullies += 1; break;
            case VisitEvent::feed: entry.fish += 1; break;
            case VisitEvent::leash: entry.leashes += 1; break;
            case VisitEvent::unleash: return;
        }
        guests[name] = entry;
    }

    /// 打了一架（在家和客人打、去同事家打都算）
    /// - guest: 在自己家和哪位客人打的（去别人家打的是 nil）
    void fought(bool won, const std::optional<std::string>& guest) {
        if (won) {
            fightsWon += 1;
        } else {
            fightsLost += 1;
        }
        if (!guest) return;
        auto found = guests.find(*guest);
        if (found == guests.end()) return;
        VisitGuestEntry entry = found->second;
        if (won) {
            entry.beaten += 1;
        } else {
            entry.beatUs += 1;
        }
        guests[*guest] = entry;
    }

    /// 这只猫长什么样（来过我家才知道；去别人家只知道名字）
    std::optional<CatProfile> look(const std::string& name) const {
        auto found = guests.find(name);
        if (found == guests.end()) return std::nullopt;
        return found->second.profile;
    }

    /// 最近来过的在前面
    std::vector<VisitGuestEntry> recentGuests() const {
        std::vector<VisitGuestEntry> out;
        out.reserve(guests.size());
        for (const auto& item : guests) out.push_back(item.second);
        std::sort(out.begin(), out.end(),
                  [](const VisitGuestEntry& a, const VisitGuestEntry& b) { return a.lastSeen > b.lastSeen; });
        return out;
    }

    friend bool operator==(const VisitNotebook& a, const VisitNotebook& b) {
        return a.guests == b.guests && a.fightsWon == b.fightsWon && a.fightsLost == b.fightsLost;
    }
    friend bool operator!=(const VisitNotebook& a, const VisitNotebook& b) { return !(a == b); }
};

/// 打架战绩写成「正」字：每 5 次一个完整的正，剩下的按笔画数（0...4）
struct TallyMarks {
    /// Swift 里返回具名元组 (full:, strokes:)
    struct Groups {
        int full = 0;
        int strokes = 0;
    };

    static Groups groups(int count) { return Groups{std::max(0, count) / 5, std::max(0, count) % 5}; }
};

}  // namespace coolcat
