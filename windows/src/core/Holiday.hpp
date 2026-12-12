#pragma once
// 从 Sources/Holiday.swift 翻译：节日季（HolidaySeason）和小雪（Snowfall）的纯逻辑。
// 画圣诞帽、雪花、礼物的 `extension CatRenderer` 部分在渲染器那边翻译，不在这里。
// 和 Swift 版的差别：Calendar 参数去掉（用本机本地时间）；`union` 是 C++ 关键字，改名 union_；
// 雪花的随机数走 Platform.hpp 的全局随机源（Swift 用 SystemRandomNumberGenerator）。
#include <algorithm>
#include <vector>
#include "Geometry.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Calendar

/// 节日季：12 月戴圣诞帽、送圣诞礼物，冬天下小雪，平安夜和圣诞节当天打个招呼。纯逻辑，便于单测。
struct HolidaySeason {
    /// 12/1–12/26：戴圣诞帽、礼物换成圣诞礼物
    bool christmas = false;
    /// 12 月到 2 月：下小雪
    bool snow = false;
    /// 12/24、12/25：平安夜 / 圣诞节当天的彩蛋
    bool christmasDay = false;

    static const HolidaySeason none;
    /// 设置里「预览 30 秒」用：帽子、雪、礼物都有
    static const HolidaySeason preview;

    static HolidaySeason on(Date date) {
        const LocalTime parts = localTime(date);
        const int month = parts.month;
        const int day = parts.day;
        return HolidaySeason{month == 12 && day <= 26, month == 12 || (month >= 1 && month <= 2),
                             month == 12 && (day == 24 || day == 25)};
    }

    /// 合并两份（预览叠在真实日期上）
    HolidaySeason union_(const HolidaySeason& other) const {
        return HolidaySeason{christmas || other.christmas, snow || other.snow, christmasDay || other.christmasDay};
    }

    friend bool operator==(const HolidaySeason& a, const HolidaySeason& b) {
        return a.christmas == b.christmas && a.snow == b.snow && a.christmasDay == b.christmasDay;
    }
    friend bool operator!=(const HolidaySeason& a, const HolidaySeason& b) { return !(a == b); }
};

inline const HolidaySeason HolidaySeason::none = HolidaySeason{false, false, false};
inline const HolidaySeason HolidaySeason::preview = HolidaySeason{true, true, false};

// MARK: - Snow

/// 小猫身后飘的小雪：稀疏、慢、左右轻轻晃，落到桌面以下就从顶上重新飘
struct Snowfall {
    struct Flake {
        float x = 0;
        float y = 0;
        float size = 0;
        float speed = 0;
        float phase = 0;
    };

    static constexpr int count = 22;
    /// Swift 里是 private(set)：只由 step 改，外面只读（渲染器直接读这两个成员）
    std::vector<Flake> flakes;
    /// 0..1 雪下得多大（进出时淡入淡出）
    float amount = 0;

    /// - on: 现在该不该下雪
    /// - bounds: 雪花活动的范围（画布坐标）
    void step(float dt, bool on, const Rect& bounds) {
        amount += ((on ? 1.0f : 0.0f) - amount) * std::min(1.0f, dt * (on ? 0.6f : 1.5f));
        if (!(amount > 0.01f)) {
            flakes.clear();
            return;
        }
        while (static_cast<int>(flakes.size()) < count) {
            // 一开始撒满整个范围，之后都从顶上飘下来
            const float y = flakes.empty() || amount < 0.5f ? randomFloat(bounds.minY(), bounds.maxY())
                                                              : bounds.minY() - 6;
            flakes.push_back(newFlake(y, bounds));
        }
        for (auto& flake : flakes) {
            flake.y += flake.speed * dt;
            flake.phase += dt;
            if (flake.y > bounds.maxY() + 6) flake = newFlake(bounds.minY() - 6, bounds);
        }
    }

private:
    static Flake newFlake(float y, const Rect& bounds) {
        // 参数求值顺序在 C++ 里不确定，逐个取随机数，和 Swift 的取数顺序一致（x、size、speed、phase）
        Flake flake;
        flake.x = randomFloat(bounds.minX(), bounds.maxX());
        flake.y = y;
        flake.size = randomFloat(1.6f, 3.4f);
        flake.speed = randomFloat(12, 24);
        flake.phase = randomFloat(0, 2 * kPi);
        return flake;
    }
};

}  // namespace coolcat
