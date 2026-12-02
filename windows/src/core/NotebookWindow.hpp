#pragma once
// Sources/NotebookWindow.swift 里和平台无关的部分：效果图（renderPreview）用的两页样本数据。
// NotebookWindow（NSPanel：摊开、拖动、Esc / 点别处合上、每秒重画）和 NotebookView（鼠标悬停关闭钮、拖着走）
// 归 Windows 外壳（win/），这里不翻译；renderPreview 本身（写 PNG 文件）也不移植。
// samplePage / emptyPage 在 Swift 里取 Date()，这里把「现在」作为参数传进来（测试里用固定的时刻，两边画得一样）。
// 本文件只由 NotebookArt.hpp 在末尾 include；成员声明在 struct NotebookArt 里。
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>
#include "CatBond.hpp"
#include "CatPhysics.hpp"
#include "PetSpec.hpp"
#include "Platform.hpp"
#include "VisitInteraction.hpp"
#include "VisitNotebook.hpp"
#include "VisitProtocol.hpp"
#include "VisitTripLog.hpp"

namespace coolcat {

// MARK: - Preview

inline CatProfile NotebookArt::sampleCat(const std::string& name, const std::string& petID, CatAccessory accessory) {
    const std::optional<PetSpec> pet = PetLibrary::shared().pet(petID);
    CatProfile profile;
    profile.name = name;
    profile.breed = pet ? pet->name : "";
    profile.coat = rawValue(pet ? baseCoat(pet->style) : CatCoatTheme::orangeWhite);
    profile.eye = rawValue(EyeColorTheme::warmAmber);
    profile.petID = pet ? std::optional<std::string>(pet->id) : std::nullopt;
    profile.accessory = rawValue(accessory);
    return profile;
}

/// 效果图里自家的猫：暹罗「团子」（不用你设置里的猫）
inline CatProfile NotebookArt::host() {
    CatProfile profile;
    profile.name = "团子";
    profile.breed = "暹罗";
    profile.coat = rawValue(CatCoatTheme::siamese);
    profile.eye = rawValue(EyeColorTheme::siameseBlue);
    profile.petID = std::nullopt;
    profile.accessory = rawValue(CatAccessory::none);
    return profile;
}

inline NotebookPage NotebookArt::emptyPage(Date now) {
    NotebookPage page;
    page.catName = "团子";
    page.date = now;
    page.myLook = host();
    return page;
}

inline NotebookPage NotebookArt::samplePage(Date now) {
    const CatProfile orange = sampleCat("阿橘", "orange-tabby", CatAccessory::scarf);
    const CatProfile coal = sampleCat("煤球", "tuxedo", CatAccessory::bell);
    const CatProfile snow = sampleCat("蓝胖", "british-blue", CatAccessory::none);
    VisitNotebook book;
    for (int i = 0; i < 3; ++i) book.guestArrived(orange, now - 600);
    book.guestArrived(coal, now - 300);
    book.guestArrived(snow, now);
    book.did(VisitEvent::hit, "阿橘");
    book.did(VisitEvent::leash, "阿橘");
    book.did(VisitEvent::feed, "煤球");
    book.did(VisitEvent::feed, "煤球");
    book.did(VisitEvent::bully, "蓝胖");
    book.fought(true, std::string("阿橘"));
    book.fought(true, std::nullopt);
    book.fought(false, std::nullopt);
    const std::vector<VisitMemory::Friend> friends = {
        VisitMemory::Friend{"a", "阿橘", 42, 0, VisitMemory::grudgeWeight},
        VisitMemory::Friend{"b", "煤球", std::nullopt, 3, 3.25},
        VisitMemory::Friend{"c", "大黄", std::nullopt, 1, 1.75}};
    const std::vector<VisitTripRecord> diary = {
        VisitTripRecord{now - 900, "阿橘", {"👊 挨了一拳", "🪢 被拴了 2 分钟"}, true},
        VisitTripRecord{now - 3000, "煤球", {"🐟 吃了 2 条小鱼干", "🏆 和它家的猫打了一架，打赢了"}, false}};
    std::unordered_map<std::string, CatProfile> looks;
    for (const VisitGuestEntry& guest : book.recentGuests()) looks[guest.name()] = guest.profile;
    NotebookPage page;
    page.catName = "团子";
    page.date = now;
    page.injuries = {FightInjury::bump, FightInjury::limp};
    page.healMinutes = 12;
    page.friends = friends;
    page.guests = book.recentGuests();
    page.fightsWon = 7;
    page.fightsLost = 3;
    page.diary = diary;
    page.looks = looks;
    page.myLook = host();
    return page;
}

}  // namespace coolcat
