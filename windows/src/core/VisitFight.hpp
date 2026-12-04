#pragma once
// 打架：Sources/VisitFight.swift 逐段翻译（纯逻辑）。伤的种类（原始值走网络）、伤什么时候好、一场架的时间轴。
#include <algorithm>
#include <functional>
#include <optional>
#include <string>
#include <unordered_set>
#include <vector>
#include "Geometry.hpp"
#include "Platform.hpp"

namespace coolcat {

// MARK: - Injuries

/// 打输了会落下的伤（可以叠好几种）。原始值走网络（打架结果、串门名片），只加不改
enum class FightInjury {
    /// 头上肿了个大包
    bump,
    /// 脸肿了，贴着创可贴
    swollenFace,
    /// 熊猫眼
    blackEye,
    /// 耳朵破了，缠着纱布
    tornEar,
    /// 身上挂彩：几道抓痕 + 一大块创可贴
    bodyWound,
    /// 腿瘸了：前腿缠绷带，走路一瘸一拐，站着拄小拐杖
    limp,
    /// 脑袋缠一圈纱布
    headBandage,
};

inline const char* rawValue(FightInjury v) {
    switch (v) {
        case FightInjury::bump: return "bump";
        case FightInjury::swollenFace: return "swollenFace";
        case FightInjury::blackEye: return "blackEye";
        case FightInjury::tornEar: return "tornEar";
        case FightInjury::bodyWound: return "bodyWound";
        case FightInjury::limp: return "limp";
        case FightInjury::headBandage: return "headBandage";
    }
    return "";
}

inline const std::vector<FightInjury>& FightInjuryAllCases() {
    static const std::vector<FightInjury> all = {FightInjury::bump,      FightInjury::swollenFace, FightInjury::blackEye,
                                                 FightInjury::tornEar,   FightInjury::bodyWound,   FightInjury::limp,
                                                 FightInjury::headBandage};
    return all;
}

inline std::optional<FightInjury> FightInjuryFromRaw(const std::string& raw) {
    for (FightInjury injury : FightInjuryAllCases()) {
        if (raw == rawValue(injury)) return injury;
    }
    return std::nullopt;
}

/// 气泡里怎么说
inline std::string phrase(FightInjury v) {
    switch (v) {
        case FightInjury::bump: return "头上肿了个大包";
        case FightInjury::swollenFace: return "脸肿了";
        case FightInjury::blackEye: return "成了熊猫眼";
        case FightInjury::tornEar: return "耳朵破了";
        case FightInjury::bodyWound: return "身上挂了彩";
        case FightInjury::limp: return "腿瘸了";
        case FightInjury::headBandage: return "脑袋缠上了纱布";
    }
    return "";
}

/// FightInjury.describe(_:)：几处伤连成一句：「头上肿了个大包、腿瘸了」
inline std::string FightInjuryDescribe(const std::vector<FightInjury>& injuries) {
    std::string out;
    for (size_t i = 0; i < injuries.size(); ++i) {
        if (i > 0) out += "、";
        out += phrase(injuries[i]);
    }
    return out;
}

/// 一只猫身上的伤：哪些、什么时候好（一起好，绷带一起拆）
struct InjuryState {
    /// 伤多久好
    static constexpr double healTime = 15 * 60;

    /// Swift 里是 private(set)：只在本类里写
    std::unordered_set<FightInjury> injuries;
    std::optional<Date> healAt;

    /// 又添了伤：伤叠上去，从现在起重新算多久好
    void add(const std::vector<FightInjury>& added, Date date) {
        if (added.empty()) return;
        injuries.insert(added.begin(), added.end());
        healAt = date + healTime;
    }

    /// 现在身上还有哪些伤（到点了就没了）
    std::unordered_set<FightInjury> current(Date date) const {
        if (!healAt || !(date < *healAt)) return {};
        return injuries;
    }

    /// 到点了把伤清掉；刚刚好的这一下返回 true（冒个「伤好了」）
    bool healIfDue(Date date) {
        if (!healAt || !(date >= *healAt)) return false;
        injuries.clear();
        healAt = std::nullopt;
        return true;
    }

    bool operator==(const InjuryState& other) const {
        return injuries == other.injuries && healAt == other.healAt;
    }
    bool operator!=(const InjuryState& other) const { return !(*this == other); }
};

/// 自家猫身上的伤：在家打输了、去同事家打输了都记在这儿，串门名片里也带上。只在内存里，退出就好了
class MyInjuries {
public:
    static MyInjuries& shared() {
        static MyInjuries instance;
        return instance;
    }
    InjuryState state;

private:
    MyInjuries() = default;
};

// MARK: - Fight

/// 一场架：自家猫和哪只客人猫、在哪、谁赢、输的落下哪些伤。按时间分三幕：对峙 → 扭打 → 结果
struct VisitFight {
    /// Swift 里是 Int 原始值 + Comparable：enum class 自带按声明顺序的比较
    enum class Phase { faceOff, brawl, aftermath, over };

    /// Swift 里是 UUID：公共层统一用 uuidString
    std::string visitorID;
    double start = 0;
    /// 自家猫赢了
    bool hostWins = false;
    /// 输的那只落下的伤
    std::vector<FightInjury> injuries;
    /// 开打时两只猫脚底在哪（打的时候都定在原地）
    Pt hostFeet;
    Pt guestFeet;
    /// 已经演到哪一幕（每一幕开头的事只做一次）
    Phase reached = Phase::faceOff;

    static constexpr double faceOffTime = 1.6;
    static constexpr double brawlTime = 3.0;
    static constexpr double aftermathTime = 2.6;
    /// 两只猫一起玩、凑得多近才可能打起来（侧身小猫画布单位）
    static constexpr float range = 170;
    /// 也不能挨得太近：对峙时两只猫叠在一起看不清
    static constexpr float minGap = 70;
    /// 每只客人猫每次来串门，凑近时打起来的机会
    static constexpr double chance = 0.15;
    /// 飞爪抓来的猫在人家地盘上：自家猫赢的机会
    static constexpr double clawHostEdge = 0.7;
    /// 菜单里点了「打一架」，自家猫多久还没冲到客人跟前就算了
    static constexpr double requestTimeout = 25;

    Phase phase(double now) const {
        const double elapsed = now - start;
        if (elapsed < faceOffTime) return Phase::faceOff;
        if (elapsed < faceOffTime + brawlTime) return Phase::brawl;
        if (elapsed < faceOffTime + brawlTime + aftermathTime) return Phase::aftermath;
        return Phase::over;
    }

    /// 自家猫冲着客人那边
    float hostFacing() const { return guestFeet.x >= hostFeet.x ? 1.0f : -1.0f; }
    float guestFacing() const { return -hostFacing(); }

    /// 扭打的那团烟尘在两只猫中间
    Pt cloudCenter(float lift) const {
        return Pt{(hostFeet.x + guestFeet.x) / 2, (hostFeet.y + guestFeet.y) / 2 + lift};
    }

    /// 输的那只落下一两处伤
    /// - roll: 0..<1 的随机数（测试里传固定的）
    static std::vector<FightInjury> pickInjuries(const std::function<double()>& roll) {
        std::vector<FightInjury> pool = FightInjuryAllCases();
        const int count = roll() < 0.55 ? 1 : 2;
        std::vector<FightInjury> picked;
        for (int i = 0; i < count; ++i) {
            if (pool.empty()) continue;
            const int index = std::min(static_cast<int>(pool.size()) - 1,
                                       static_cast<int>(roll() * static_cast<double>(pool.size())));
            picked.push_back(pool[static_cast<size_t>(index)]);
            pool.erase(pool.begin() + index);
        }
        return picked;
    }
};

}  // namespace coolcat
