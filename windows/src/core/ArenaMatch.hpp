#pragma once

// 对应 Sources/ArenaWindow.swift 里的 ArenaMatch：一场八角笼要画的全部东西（两边屏幕各画各的）

#include <string>
#include <vector>

#include "ArenaScript.hpp"
#include "CombatPower.hpp"
#include "VisitProtocol.hpp"

namespace coolcat {

// MARK: - Arena Match

/// 一场八角笼：剧本、我是哪一方、对手的名片、两边的战斗力涨跌。两边屏幕各画各的：自家猫永远在左边
struct ArenaMatch {
    ArenaScript script;
    ArenaScript::Side mySide = ArenaScript::Side::challenger;
    std::string myName;
    CatProfile opponent;
    PowerChange myPower;
    PowerChange theirPower;

    bool iWon() const { return script.winner() == mySide; }
    /// 被挑战方看的时候整场左右翻过来（剧本里发起方在左）
    float mirror() const { return mySide == ArenaScript::Side::challenger ? 1.0f : -1.0f; }

    /// 结果牌上的两行
    std::vector<std::string> resultLines() const {
        auto line = [](const std::string& name, PowerChange power) {
            return name + "  ⚔️ " + std::to_string(power.before) + " → " + std::to_string(power.after) + "（" +
                   CombatPower::describe(power.after - power.before) + "）";
        };
        return {line(myName, myPower), line("「" + opponent.displayName() + "」", theirPower)};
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
