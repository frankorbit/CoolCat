#pragma once
// 公共层用到的「平台」小工具：时钟、日期、随机数、偏好设置、UTF-8 字符串。
// 对应 Swift 里的 CACurrentMediaTime()、Date()、CGFloat.random、UserDefaults、String.count。
// 不 include <windows.h>：Windows 上偏好设置的注册表实现在 win/ 里，通过 Defaults::install 装上。
#include <chrono>
#include <cstdint>
#include <ctime>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <random>
#include <string>
#include <vector>

namespace coolcat {

// MARK: - 时间

/// CACurrentMediaTime()：单调时钟，秒
inline double mediaTime() {
    using namespace std::chrono;
    return duration<double>(steady_clock::now().time_since_epoch()).count();
}

/// Swift 的 Date：从 1970 年起的秒数
using Date = double;

/// Date()；测试里可以拨钟
inline std::function<Date()>& dateProvider() {
    static std::function<Date()> provider = [] {
        using namespace std::chrono;
        return duration<double>(system_clock::now().time_since_epoch()).count();
    };
    return provider;
}

inline Date now() { return dateProvider()(); }

/// 本地时间的年、月、日、时、分、星期（1 = 周日，和 Calendar.component(.weekday) 一致）
struct LocalTime {
    int year = 1970;
    int month = 1;
    int day = 1;
    int hour = 0;
    int minute = 0;
    int weekday = 1;
};

inline LocalTime localTime(Date date) {
    const std::time_t t = static_cast<std::time_t>(date);
    std::tm parts{};
#if defined(_WIN32)
    localtime_s(&parts, &t);
#else
    localtime_r(&t, &parts);
#endif
    LocalTime out;
    out.year = parts.tm_year + 1900;
    out.month = parts.tm_mon + 1;
    out.day = parts.tm_mday;
    out.hour = parts.tm_hour;
    out.minute = parts.tm_min;
    out.weekday = parts.tm_wday + 1;
    return out;
}

// MARK: - 屏幕缩放

/// 屏幕上一个「点」占几个像素：macOS 坐标本来就是点，恒为 1；Windows 坐标是物理像素，
/// 由外壳每帧按小猫所在屏幕的 DPI 设（150% 缩放就是 1.5）。按「点」算大小的地方（踢文件的图标、举牌边距）乘上它
inline float& screenPixelsPerPoint() {
    static float value = 1;
    return value;
}

// MARK: - 随机数

/// 全局随机源（测试里 seed 固定，结果可复现）
inline std::mt19937& randomEngine() {
    static std::mt19937 engine{std::random_device{}()};
    return engine;
}

inline void seedRandom(uint32_t seed) { randomEngine().seed(seed); }

/// CGFloat.random(in: lo...hi)
inline float randomFloat(float lo, float hi) {
    if (hi <= lo) return lo;
    std::uniform_real_distribution<float> dist(lo, hi);
    return dist(randomEngine());
}

/// Double.random(in: lo..<hi)
inline double randomDouble(double lo, double hi) {
    if (hi <= lo) return lo;
    std::uniform_real_distribution<double> dist(lo, hi);
    return dist(randomEngine());
}

/// Int.random(in: lo...hi)（两头都含）
inline int randomInt(int lo, int hi) {
    if (hi <= lo) return lo;
    std::uniform_int_distribution<int> dist(lo, hi);
    return dist(randomEngine());
}

/// Bool.random()
inline bool randomBool() { return randomInt(0, 1) == 1; }

/// array.randomElement()
template <typename T>
std::optional<T> randomElement(const std::vector<T>& items) {
    if (items.empty()) return std::nullopt;
    return items[static_cast<size_t>(randomInt(0, static_cast<int>(items.size()) - 1))];
}

// MARK: - 偏好设置（UserDefaults）

/// 键名和 macOS 版完全一样（"CoolCat.CoatTheme" 之类）。Windows 上存注册表 HKCU\Software\CoolCat，Mac 测试里存内存。
class DefaultsStore {
public:
    virtual ~DefaultsStore() = default;
    virtual std::optional<std::string> string(const std::string& key) const = 0;
    virtual std::optional<double> number(const std::string& key) const = 0;
    virtual std::optional<bool> boolean(const std::string& key) const = 0;
    virtual void setString(const std::string& key, const std::string& value) = 0;
    virtual void setNumber(const std::string& key, double value) = 0;
    virtual void setBool(const std::string& key, bool value) = 0;
    virtual void remove(const std::string& key) = 0;
};

/// 内存里的偏好（测试用，也是没装注册表实现时的默认）
class MemoryDefaults final : public DefaultsStore {
public:
    std::optional<std::string> string(const std::string& key) const override {
        auto it = strings_.find(key);
        return it == strings_.end() ? std::nullopt : std::optional<std::string>(it->second);
    }
    std::optional<double> number(const std::string& key) const override {
        auto it = numbers_.find(key);
        return it == numbers_.end() ? std::nullopt : std::optional<double>(it->second);
    }
    std::optional<bool> boolean(const std::string& key) const override {
        auto it = numbers_.find(key);
        return it == numbers_.end() ? std::nullopt : std::optional<bool>(it->second != 0);
    }
    void setString(const std::string& key, const std::string& value) override { strings_[key] = value; }
    void setNumber(const std::string& key, double value) override { numbers_[key] = value; }
    void setBool(const std::string& key, bool value) override { numbers_[key] = value ? 1 : 0; }
    void remove(const std::string& key) override {
        strings_.erase(key);
        numbers_.erase(key);
    }

private:
    std::map<std::string, std::string> strings_;
    std::map<std::string, double> numbers_;
};

/// UserDefaults.standard
class Defaults {
public:
    static DefaultsStore& standard() { return *slot(); }
    /// 启动时装上平台实现（Windows：注册表）
    static void install(std::unique_ptr<DefaultsStore> store) { slot() = std::move(store); }

private:
    static std::unique_ptr<DefaultsStore>& slot() {
        static std::unique_ptr<DefaultsStore> store = std::make_unique<MemoryDefaults>();
        return store;
    }
};

// MARK: - UTF-8 字符串

/// Swift String.count 的近似：按 Unicode 码点数（不合并组合字符和 emoji 序列）
inline size_t utf8Count(const std::string& s) {
    size_t count = 0;
    for (unsigned char ch : s) {
        if ((ch & 0xC0) != 0x80) ++count;
    }
    return count;
}

/// String(s.prefix(n))：按码点截前 n 个
inline std::string utf8Prefix(const std::string& s, size_t n) {
    size_t count = 0;
    for (size_t i = 0; i < s.size(); ++i) {
        if ((static_cast<unsigned char>(s[i]) & 0xC0) != 0x80) {
            if (count == n) return s.substr(0, i);
            ++count;
        }
    }
    return s;
}

/// 拆成码点（UTF-8 片段）
inline std::vector<std::string> utf8Scalars(const std::string& s) {
    std::vector<std::string> out;
    for (size_t i = 0; i < s.size(); ++i) {
        if ((static_cast<unsigned char>(s[i]) & 0xC0) != 0x80) {
            out.emplace_back();
        }
        if (!out.empty()) out.back().push_back(s[i]);
    }
    return out;
}

}  // namespace coolcat
