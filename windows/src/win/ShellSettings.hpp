#pragma once
// Windows 外壳（main.cpp 的菜单、窗口）用的设置：字段名沿用旧版 Windows 的 CatSettings，菜单代码改得少。
// 和猫有关的项是公共层 CatSettings::shared() 的镜像（loadFromRegistry 读进来，saveToRegistry 写回去，键名和 macOS 一样）；
// 只有 Windows 外壳才有的几项（置顶、以管理员身份运行、窗口位置）存在 "CoolCat.Win.*" 下。
#include "../core/CatPhysics.hpp"

namespace coolcat {

struct ShellSettings {
    bool showKeyBadges = true;
    bool showMouseBadges = true;
    bool showKeyLegends = true;
    bool footEasterEgg = true;
    bool petInteraction = true;
    bool fullClickThrough = false;
    bool alwaysOnTop = true;
    /// 以管理员身份重新启动：管理员权限的游戏里按的键普通进程收不到（UIPI）
    bool runAsAdmin = false;
    float scale = 1.0f;
    CatCoatTheme coatTheme = CatCoatTheme::classicBlack;
    KeyboardTheme keyboardTheme = KeyboardTheme::classicMilk;
    EyeColorTheme eyeTheme = EyeColorTheme::neonChartreuse;
    /// 窗口左上角（屏幕像素）；-99999 = 没存过，放到默认位置
    int posX = -99999;
    int posY = -99999;

    void loadFromRegistry() {
        const CatSettings& cat = CatSettings::shared();
        showKeyBadges = cat.showKeyBadges;
        showMouseBadges = cat.showMouseBadges;
        showKeyLegends = cat.showKeyLegends;
        footEasterEgg = cat.footEasterEgg;
        petInteraction = cat.petInteraction;
        fullClickThrough = cat.fullClickThrough;
        scale = cat.scale;
        coatTheme = cat.coatTheme;
        keyboardTheme = cat.keyboardTheme;
        eyeTheme = cat.eyeTheme;
        DefaultsStore& d = Defaults::standard();
        alwaysOnTop = d.boolean("CoolCat.Win.AlwaysOnTop").value_or(true);
        runAsAdmin = d.boolean("CoolCat.Win.RunAsAdmin").value_or(false);
        posX = static_cast<int>(d.number("CoolCat.Win.PosX").value_or(-99999));
        posY = static_cast<int>(d.number("CoolCat.Win.PosY").value_or(-99999));
    }

    /// 改了哪项都整体写回一遍：CatSettings 的 setter 只在值变了时有副作用
    void saveToRegistry() const {
        CatSettings& cat = CatSettings::shared();
        if (cat.showKeyBadges != showKeyBadges) cat.setShowKeyBadges(showKeyBadges);
        if (cat.showMouseBadges != showMouseBadges) cat.setShowMouseBadges(showMouseBadges);
        if (cat.showKeyLegends != showKeyLegends) cat.setShowKeyLegends(showKeyLegends);
        if (cat.footEasterEgg != footEasterEgg) cat.setFootEasterEgg(footEasterEgg);
        if (cat.petInteraction != petInteraction) cat.setPetInteraction(petInteraction);
        if (cat.fullClickThrough != fullClickThrough) cat.setFullClickThrough(fullClickThrough);
        if (cat.scale != scale) cat.setScale(scale);
        if (cat.coatTheme != coatTheme) cat.setCoatTheme(coatTheme);
        if (cat.keyboardTheme != keyboardTheme) cat.setKeyboardTheme(keyboardTheme);
        if (cat.eyeTheme != eyeTheme) cat.setEyeTheme(eyeTheme);
        DefaultsStore& d = Defaults::standard();
        d.setBool("CoolCat.Win.AlwaysOnTop", alwaysOnTop);
        d.setBool("CoolCat.Win.RunAsAdmin", runAsAdmin);
        d.setNumber("CoolCat.Win.PosX", posX);
        d.setNumber("CoolCat.Win.PosY", posY);
    }
};

}  // namespace coolcat
