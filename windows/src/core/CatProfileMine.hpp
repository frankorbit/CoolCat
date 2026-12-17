#pragma once
// 自己这只猫的名片：Sources/CatProfileMine.swift 逐段翻译。
// Swift 里是 extension CatCoatTheme { var breedName } 和 extension CatProfile { static var mine }：
// 实例计算属性 → 以枚举值为参数的自由函数 breedName(theme)；类型上的 static 成员 → CatProfileMine() / CatProfileInjuriesOnCard()
// （照 FightInjuryDescribe 的写法）。
#include <algorithm>
#include <optional>
#include <string>
#include <vector>
#include "CatPhysics.hpp"
#include "PetSpec.hpp"
#include "Platform.hpp"
#include "VisitFight.hpp"
#include "VisitProtocol.hpp"

namespace coolcat {

// MARK: - Profile

/// 没取名字时顶在头上的品种名
inline std::string breedName(CatCoatTheme theme) {
    switch (theme) {
        case CatCoatTheme::classicBlack: return "小黑猫";
        case CatCoatTheme::siamese: return "暹罗";
        case CatCoatTheme::shorthair: return "美短";
        case CatCoatTheme::orangeWhite: return "橘白";
    }
    return "小黑猫";
}

/// 身上还没好的伤（打输了的猫去串门，对方也看得到）；没伤就不带这个字段。Swift 里是 private static var
inline std::optional<std::vector<std::string>> CatProfileInjuriesOnCard() {
    const std::unordered_set<FightInjury> current = MyInjuries::shared().state.current(now());
    if (current.empty()) return std::nullopt;
    std::vector<std::string> raw;
    raw.reserve(current.size());
    for (FightInjury injury : current) raw.emplace_back(rawValue(injury));
    std::sort(raw.begin(), raw.end());
    return raw;
}

/// CatProfile.mine：自己这只猫的名片：设置里的名字、毛色、瞳色、品种、装扮
inline CatProfile CatProfileMine() {
    const CatSettings& settings = CatSettings::shared();
    const std::optional<PetSpec> pet = PetLibrary::shared().active();
    CatProfile profile;
    profile.name = CatProfile::cleanName(settings.catName);
    profile.breed = pet ? pet->name : breedName(settings.coatTheme);
    profile.coat = rawValue(settings.coatTheme);
    profile.eye = rawValue(settings.eyeTheme);
    profile.petID = pet ? std::optional<std::string>(pet->id) : std::nullopt;
    profile.accessory = rawValue(settings.accessory);
    profile.petSpec = pet;
    profile.injuries = CatProfileInjuriesOnCard();
    if((profile.petID=="siamese-v2" || profile.petID=="calico-v2" || profile.petID=="tiger-v2") && settings.holidayDecor && HolidaySeason::on(now()).christmas) profile.siameseSanta=true;
    // 战斗力、体力：同事那边算胜率、下战书前心里有数
    if (AccountCombat::shared().active()) profile.accountCombat = true;
    profile.power = MyCombatPower::shared().value();
    profile.stamina = MyStamina::shared().value();
    return profile;
}

}  // namespace coolcat
