#pragma once
// 从 Sources/CatBond.swift 翻译：装扮（CatAccessory）、亲密度（BondSource / BondLevel / BondGain / BondLog）。
// 和 Swift 版的差别：
//   · UserDefaults → DefaultsStore（键名不变）。store 传 nullptr = 每次都用 Defaults::standard()
//     （不存引用：平台启动时 Defaults::install 会换掉默认的内存实现）
//   · 今天各来源的分 [String: Int] 存成 JSON 对象字符串（Defaults 只有字符串 / 数字 / 布尔）
//   · daysKnown 的 calendar 参数去掉：按公历算两个 "yyyy-MM-dd" 之间差几天
#include <algorithm>
#include <cstdint>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>
#include "Json.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Accessory

/// 亲密度解锁的装扮。rawValue 用于持久化，别改。
enum class CatAccessory { none, bell, scarf, bow, shades };

inline const char* rawValue(CatAccessory v) {
    switch (v) {
        case CatAccessory::none: return "none";
        case CatAccessory::bell: return "bell";
        case CatAccessory::scarf: return "scarf";
        case CatAccessory::bow: return "bow";
        case CatAccessory::shades: return "shades";
    }
    return "none";
}

inline const std::vector<CatAccessory>& CatAccessoryAllCases() {
    static const std::vector<CatAccessory> all = {CatAccessory::none, CatAccessory::bell, CatAccessory::scarf,
                                                  CatAccessory::bow, CatAccessory::shades};
    return all;
}

inline std::optional<CatAccessory> CatAccessoryFromRaw(const std::string& raw) {
    for (auto v : CatAccessoryAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

inline const char* title(CatAccessory accessory) {
    switch (accessory) {
        case CatAccessory::none: return "不戴";
        case CatAccessory::bell: return "🔔 铃铛项圈";
        case CatAccessory::scarf: return "🧣 毛线围巾";
        case CatAccessory::bow: return "🎀 蝴蝶结";
        case CatAccessory::shades: return "🕶️ 墨镜";
    }
    return "";
}

// MARK: - Bond

/// 亲密度来源：每种来源单独计每日上限，防止靠某一种互动刷分
enum class BondSource {
    /// 今天第一次见面
    visit,
    /// 摸摸（一次完整的抚摸）
    pet,
    /// 逗猫抓到光标
    catchToy,
    /// 喂了一条小鱼干
    feed,
    /// 一起听歌（每 5 分钟）
    music,
    /// 陪着 Claude Code 干完一件活
    claude,
    /// 收下小猫送的礼物
    gift,
    /// 陪你专注完成一个番茄
    focus,
};

inline const char* rawValue(BondSource v) {
    switch (v) {
        case BondSource::visit: return "visit";
        case BondSource::pet: return "pet";
        case BondSource::catchToy: return "catchToy";
        case BondSource::feed: return "feed";
        case BondSource::music: return "music";
        case BondSource::claude: return "claude";
        case BondSource::gift: return "gift";
        case BondSource::focus: return "focus";
    }
    return "visit";
}

inline const std::vector<BondSource>& BondSourceAllCases() {
    static const std::vector<BondSource> all = {BondSource::visit, BondSource::pet,    BondSource::catchToy,
                                                BondSource::feed,  BondSource::music,  BondSource::claude,
                                                BondSource::gift,  BondSource::focus};
    return all;
}

inline std::optional<BondSource> BondSourceFromRaw(const std::string& raw) {
    for (auto v : BondSourceAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

/// 每次得分
inline int award(BondSource source) {
    switch (source) {
        case BondSource::visit: return 5;
        case BondSource::pet: return 3;
        case BondSource::catchToy: return 1;
        case BondSource::feed: return 5;
        case BondSource::music: return 1;
        case BondSource::claude: return 1;
        case BondSource::gift: return 3;
        case BondSource::focus: return 3;
    }
    return 0;
}

/// 每天这种来源最多得多少分
inline int dailyCap(BondSource source) {
    switch (source) {
        case BondSource::visit: return 5;
        case BondSource::pet: return 30;
        case BondSource::catchToy: return 20;
        case BondSource::feed: return 30;
        case BondSource::music: return 12;
        case BondSource::claude: return 10;
        case BondSource::gift: return 3;
        case BondSource::focus: return 12;
    }
    return 0;
}

struct BondLevel {
    int level = 1;
    std::string title;
    /// 达到这一级需要的累计分数
    int threshold = 0;
    /// 这一级解锁的装扮
    std::optional<CatAccessory> unlock;

    friend bool operator==(const BondLevel& a, const BondLevel& b) {
        return a.level == b.level && a.title == b.title && a.threshold == b.threshold && a.unlock == b.unlock;
    }
    friend bool operator!=(const BondLevel& a, const BondLevel& b) { return !(a == b); }
};

/// 一次得分的结果
struct BondGain {
    int points = 0;
    /// 非 nil = 这次升级了
    std::optional<BondLevel> levelUp;

    friend bool operator==(const BondGain& a, const BondGain& b) {
        return a.points == b.points && a.levelUp == b.levelUp;
    }
    friend bool operator!=(const BondGain& a, const BondGain& b) { return !(a == b); }
};

/// 亲密度与成长：只增不减（不理它也不会变冷淡），按天、按来源封顶。纯逻辑 + Defaults 持久化，便于单测。
struct BondLog {
    static inline const std::vector<BondLevel> levels = {
        BondLevel{1, "初次见面", 0, std::nullopt},
        BondLevel{2, "熟悉起来", 60, CatAccessory::bell},
        BondLevel{3, "好朋友", 180, CatAccessory::scarf},
        BondLevel{4, "亲密伙伴", 400, CatAccessory::bow},
        BondLevel{5, "黏人精", 800, CatAccessory::shades},
    };

private:
    struct Key {
        static constexpr const char* points = "CoolCat.Bond.Points";
        static constexpr const char* firstDay = "CoolCat.Bond.FirstDay";
        static constexpr const char* day = "CoolCat.Bond.Day";
        static constexpr const char* today = "CoolCat.Bond.TodayBySource";
        static constexpr const char* pets = "CoolCat.Bond.Pets";
        static constexpr const char* catches = "CoolCat.Bond.Catches";
        static constexpr const char* fish = "CoolCat.Bond.Fish";
        static constexpr const char* giftDay = "CoolCat.Bond.GiftDay";
    };

    int points_ = 0;
    std::string firstDay_;
    std::string day_;
    std::unordered_map<std::string, int> todayBySource_;
    int pets_ = 0;
    int catches_ = 0;
    int fish_ = 0;
    std::optional<std::string> giftDay_;
    /// nullptr = Defaults::standard()
    DefaultsStore* store_ = nullptr;

    DefaultsStore& store() const { return store_ ? *store_ : Defaults::standard(); }

    static int integer(const DefaultsStore& store, const char* key) {
        const auto v = store.number(key);
        return v ? static_cast<int>(*v) : 0;
    }

public:
    explicit BondLog(const std::string& today, DefaultsStore* store = nullptr) : store_(store) {
        DefaultsStore& d = this->store();
        points_ = integer(d, Key::points);
        firstDay_ = d.string(Key::firstDay).value_or(today);
        const auto savedDay = d.string(Key::day);
        day_ = today;
        if (savedDay == today) todayBySource_ = decodeToday(d.string(Key::today));
        pets_ = integer(d, Key::pets);
        catches_ = integer(d, Key::catches);
        fish_ = integer(d, Key::fish);
        giftDay_ = d.string(Key::giftDay);
        if (!d.string(Key::firstDay)) d.setString(Key::firstDay, firstDay_);
    }

    int points() const { return points_; }
    /// 第一次见面的日期 "yyyy-MM-dd"
    const std::string& firstDay() const { return firstDay_; }
    const std::string& day() const { return day_; }
    /// 今天各来源已得的分
    const std::unordered_map<std::string, int>& todayBySource() const { return todayBySource_; }
    int pets() const { return pets_; }
    int catches() const { return catches_; }
    int fish() const { return fish_; }
    /// 最近一次送礼物的日期（一天最多送一次）
    const std::optional<std::string>& giftDay() const { return giftDay_; }

    // MARK: Queries

    BondLevel level() const {
        for (auto it = levels.rbegin(); it != levels.rend(); ++it) {
            if (points_ >= it->threshold) return *it;
        }
        return levels[0];
    }

    std::optional<BondLevel> nextLevel() const {
        for (const auto& l : levels) {
            if (l.threshold > points_) return l;
        }
        return std::nullopt;
    }

    bool isUnlocked(CatAccessory accessory) const {
        if (accessory == CatAccessory::none) return true;
        for (const auto& need : levels) {
            if (need.unlock == accessory) return level().level >= need.level;
        }
        return false;
    }

    /// 今天是否已经打过招呼
    bool hasVisitedToday() const {
        auto it = todayBySource_.find(rawValue(BondSource::visit));
        return it != todayBySource_.end() && it->second > 0;
    }

    bool hasGiftedToday() const { return giftDay_ == day_; }

    /// 认识第几天（第一天 = 1）
    int daysKnown() const {
        const auto from = dayNumber(firstDay_);
        const auto to = dayNumber(day_);
        if (!from || !to) return 1;
        return static_cast<int>(std::max<int64_t>(1, *to - *from + 1));
    }

    // MARK: Mutations

    /// 新的一天：清空每日上限
    void roll(const std::string& today) {
        if (today == day_) return;
        day_ = today;
        todayBySource_.clear();
        save();
    }

    /// 记一次互动。统计数一直累加；分数受每日上限约束。
    /// - bonus: 额外加分（例如连抓三下），同样计入该来源的每日上限
    BondGain record(BondSource source, const std::string& today, int bonus = 0) {
        roll(today);
        switch (source) {
            case BondSource::pet: pets_ += 1; break;
            case BondSource::catchToy: catches_ += 1; break;
            case BondSource::feed: fish_ += 1; break;
            case BondSource::gift: giftDay_ = today; break;
            case BondSource::visit:
            case BondSource::music:
            case BondSource::claude:
            case BondSource::focus: break;
        }
        const std::string key = rawValue(source);
        const int used = todayBySource_.count(key) ? todayBySource_[key] : 0;
        const int gained = std::max(0, std::min(award(source) + bonus, dailyCap(source) - used));
        const BondLevel before = level();
        points_ += gained;
        todayBySource_[key] = used + gained;
        save();
        const BondLevel after = level();
        return BondGain{gained, after.level > before.level ? std::optional<BondLevel>(after) : std::nullopt};
    }

    /// 标记今天已经送过礼物（礼物没被收下也算送过）
    void markGiftOffered(const std::string& today) {
        roll(today);
        giftDay_ = today;
        save();
    }

private:
    void save() {
        DefaultsStore& d = store();
        d.setNumber(Key::points, points_);
        d.setString(Key::firstDay, firstDay_);
        d.setString(Key::day, day_);
        d.setString(Key::today, encodeToday(todayBySource_));
        d.setNumber(Key::pets, pets_);
        d.setNumber(Key::catches, catches_);
        d.setNumber(Key::fish, fish_);
        if (giftDay_) {
            d.setString(Key::giftDay, *giftDay_);
        } else {
            d.remove(Key::giftDay);
        }
    }

    static std::string encodeToday(const std::unordered_map<std::string, int>& today) {
        // 键排一下序，存出来的字符串稳定
        std::vector<std::pair<std::string, int>> items(today.begin(), today.end());
        std::sort(items.begin(), items.end());
        Json obj = Json::object();
        for (const auto& [key, value] : items) obj.set(key, value);
        return obj.dump().value_or("{}");
    }

    static std::unordered_map<std::string, int> decodeToday(const std::optional<std::string>& text) {
        std::unordered_map<std::string, int> out;
        if (!text) return out;
        const auto json = Json::parse(*text);
        const Json::Object* obj = json ? json->asObject() : nullptr;
        if (!obj) return out;
        // Swift 的 `as? [String: Int]`：有一个值不是整数就整个不认
        for (const auto& [key, value] : *obj) {
            const auto v = value.asInt();
            if (!v) return {};
            out.emplace(key, *v);
        }
        return out;
    }

    /// Swift 的 Int(String)：可选的正负号 + 十进制数字
    static std::optional<int64_t> parseInt(const std::string& s) {
        if (s.empty()) return std::nullopt;
        size_t i = 0;
        bool negative = false;
        if (s[0] == '+' || s[0] == '-') {
            negative = s[0] == '-';
            i = 1;
        }
        if (i >= s.size() || s.size() - i > 18) return std::nullopt;
        int64_t value = 0;
        for (; i < s.size(); ++i) {
            if (s[i] < '0' || s[i] > '9') return std::nullopt;
            value = value * 10 + (s[i] - '0');
        }
        return negative ? -value : value;
    }

    /// "yyyy-MM-dd" → 从 1970-01-01 起的天数（公历，Howard Hinnant 的 days_from_civil）；格式不对返回 nil
    static std::optional<int64_t> dayNumber(const std::string& key) {
        std::vector<int64_t> parts;
        size_t start = 0;
        while (start <= key.size()) {
            const size_t dash = key.find('-', start);
            const std::string piece = key.substr(start, dash == std::string::npos ? std::string::npos : dash - start);
            // split(separator:) 丢掉空段；compactMap { Int($0) } 丢掉解不开的段
            if (!piece.empty()) {
                if (auto v = parseInt(piece)) parts.push_back(*v);
            }
            if (dash == std::string::npos) break;
            start = dash + 1;
        }
        if (parts.size() != 3) return std::nullopt;
        // 和 Calendar.date(from:) 一样宽松：月份超出范围就进位到年
        int64_t y = parts[0];
        int64_t m = parts[1] - 1;
        y += m >= 0 ? m / 12 : -((11 - m) / 12);
        m = ((m % 12) + 12) % 12 + 1;
        const int64_t d = parts[2];
        y -= m <= 2 ? 1 : 0;
        const int64_t era = (y >= 0 ? y : y - 399) / 400;
        const int64_t yoe = y - era * 400;
        const int64_t doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5;
        const int64_t doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
        return era * 146097 + doe - 719468 + (d - 1);
    }
};

}  // namespace coolcat
