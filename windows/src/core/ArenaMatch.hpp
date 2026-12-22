#pragma once

// 对应 Sources/ArenaWindow.swift 里的 ArenaMatch：一场八角笼要画的全部东西（两边屏幕各画各的）

#include <optional>
#include <string>
#include <vector>

#include "ArenaScript.hpp"
#include "CombatPower.hpp"
#include "VisitProtocol.hpp"

namespace coolcat {

// MARK: - Arena Match

/// 围观时结果牌上写什么
struct SpectatorResult {
    std::string title;
    /// 金边（押中了、没押）还是红边（押错了）
    bool good = true;
    std::optional<std::string> line;
};

/// 一场八角笼：剧本、我是哪一方、对手的名片、两边的战斗力涨跌。两边屏幕各画各的：自家猫永远在左边
struct ArenaMatch {
    ArenaScript script;
    ArenaScript::Side mySide = ArenaScript::Side::challenger;
    std::string myName;
    CatProfile opponent;
    PowerChange myPower;
    PowerChange theirPower;
    /// 围观别人打（左边那只是发起方，不是自家猫）：左边那只的名片；nullopt = 左边是自家猫
    std::optional<CatProfile> leftCat;
    /// 围观时结果牌的标题（谁赢了、押没押中）和多出来的一行；nullopt = 照「你赢了 / 你输了」
    std::optional<SpectatorResult> spectatorResult;
    /// 准备时间里血条下面那行字
    std::string prepCaption = "同事们正在押注";

    std::optional<CatProfile> localCard;
    Json skills;
    const std::optional<CatProfile>& homeCard() const { return leftCat ? leftCat : localCard; }

    bool iWon() const { return script.winner() == mySide; }
    /// 被挑战方看的时候整场左右翻过来（剧本里发起方在左）
    float mirror() const { return mySide == ArenaScript::Side::challenger ? 1.0f : -1.0f; }

    /// 结果牌上的两行
    std::vector<std::string> resultLines() const {
        auto line = [](const std::string& name, PowerChange power) {
            return name + "  战力 " + std::to_string(power.before) + " → " + std::to_string(power.after) + "（" +
                   CombatPower::describe(power.after - power.before) + "）";
        };
        // 围观时左边也是同事的猫：两边都加引号
        const std::string left = leftCat ? "「" + myName + "」" : myName;
        if (script.ranked()) {
            auto result = [&](const std::string& name, PowerChange power, ArenaScript::Side side) {
                return name+" · 战力 "+std::to_string(power.after)+" · 剩余 "+
                    std::to_string(static_cast<int>(script.health(side,script.fightEnd())))+" HP";
            };
            std::vector<std::string> rows{result(left,myPower,mySide),
                result("「"+opponent.displayName()+"」",theirPower,ArenaScript::other(mySide))};
            if (spectatorResult && spectatorResult->line) rows.push_back(*spectatorResult->line);
            return rows;
        }
        std::vector<std::string> lines{line(left, myPower), line("「" + opponent.displayName() + "」", theirPower)};
        if (spectatorResult && spectatorResult->line) lines.push_back(*spectatorResult->line);
        return lines;
    }
};

}  // namespace coolcat

namespace coolcat {

/// 八角笼这一帧要 main.cpp 怎么摆自家猫
struct ArenaCatControl {
    enum class Kind {
        /// 没在打
        none,
        /// 猫在笼子里（Mac 屏幕坐标）：座位空着、桌面上的猫藏起来
        hold,
        /// 散场：从这儿跳出笼子，自己走回座位
        release,
    };
    Kind kind = Kind::none;
    Pt point{};
};

}  // namespace coolcat
