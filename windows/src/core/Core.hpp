#pragma once
// 公共层的总入口：把所有模块 include 进来，bootstrapCore() 在启动时调一次，接好模块之间的线
// （各模块为了不互相 include，有几处要在这里装上）。Windows 的 main.cpp 和 Mac 上的测试都从这里进。
#include "BuiltInPets.hpp"
#include "CatRenderer.hpp"
#include "CatProfileMine.hpp"
#include "NotebookArt.hpp"
#include "NotebookWindow.hpp"
#include "RoamScan.hpp"
#include "Snowpack.hpp"
#include "VisitBubbleArt.hpp"
#include "VisitNoteArt.hpp"
#include "VisitNotebook.hpp"
#include "VisitTripLog.hpp"
#include "VisitTripReport.hpp"
#include "VisitUrgentArt.hpp"

namespace coolcat {

inline void bootstrapCore() {
    // 选品种时同时改内存里的 CatSettings（PetSpec.hpp 看不见 CatSettings，默认只写偏好设置）
    PetLibrary::shared().selection = PetLibrary::settingsSelection<CatSettings>();
    // 内置品种猫编进了程序里（Resources/pets/*.json 生成的）
    PetLibrary::shared().setBuiltInTexts(builtInPetJSON());
}

}  // namespace coolcat
