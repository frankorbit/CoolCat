// 由 scripts/generate-builtin-pets.py 从 Resources/pets/*.json 生成，别手改。
#pragma once
#include <string>
#include <utility>
#include <vector>

namespace coolcat {

/// 内置品种猫的 JSON 原文（文件名去掉 .json 当 id）
inline const std::vector<std::pair<std::string, std::string>>& builtInPetJSON() {
    static const std::vector<std::pair<std::string, std::string>> pets = {
        {"british-blue", R"PETJSON({
  "accent": "#6E7887",
  "eye": "#E8A13A",
  "id": "british-blue",
  "main": "#8C97A6",
  "name": "英短蓝猫",
  "secondary": "#A9B2BE",
  "shape": {
    "bodyWidth": 1.12,
    "earSize": 0.8,
    "headWidth": 1.16
  },
  "style": "solid"
}
)PETJSON"},
        {"calico", R"PETJSON({
  "accent": "#2E2A28",
  "eye": "#D9A43B",
  "id": "calico",
  "main": "#E39A4F",
  "name": "三花",
  "secondary": "#FAF6EE",
  "style": "bicolor",
  "tricolor": true
}
)PETJSON"},
        {"chi", R"PETJSON({
  "accent" : "#43464E",
  "eye" : "#202226",
  "eye2" : "#202226",
  "id" : "chi",
  "main" : "#92959C",
  "name" : "小起 · Chi",
  "secondary" : "#FCFCFA",
  "shape" : {
    "bodyWidth" : 0.94,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.05,
    "earStyle" : "pointed",
    "eyeScale" : 1.25,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1.06,
    "headWidth" : 1.06,
    "limbWidth" : 1,
    "tailWidth" : 1.05,
    "wavyCoat" : false
  },
  "style" : "tabby",
  "whiteFace" : true,
  "whiteLegs" : true
}
)PETJSON"},
        {"devon-rex", R"PETJSON({
  "accent": "#2A2527",
  "eye": "#4C6787",
  "id": "devon-rex",
  "main": "#2A2527",
  "name": "德文卷毛",
  "secondary": "#FBF8F4",
  "shape": {
    "bodyWidth": 0.64,
    "curlyWhiskers": true,
    "earFlare": 0.62,
    "earSize": 1.65,
    "eyeScale": 0.94,
    "headShape": "wedge",
    "headSize": 0.84,
    "headWidth": 1.0,
    "limbWidth": 0.68,
    "tailWidth": 0.78,
    "wavyCoat": true
  },
  "style": "bicolor",
  "whiteFace": true,
  "whiteLegs": true
}
)PETJSON"},
        {"dragon-li", R"PETJSON({
  "accent": "#3E352B",
  "eye": "#C9D85A",
  "id": "dragon-li",
  "main": "#9C8A6E",
  "name": "狸花猫",
  "secondary": "#EFE6D6",
  "shape": {
    "earSize": 1.1,
    "headWidth": 0.96
  },
  "style": "tabby"
}
)PETJSON"},
        {"golden", R"PETJSON({
  "accent": "#B98A4C",
  "eye": "#6FB86A",
  "id": "golden",
  "main": "#DDB070",
  "name": "金渐层",
  "secondary": "#F1D9A8",
  "shape": {
    "bodyWidth": 1.08,
    "earSize": 0.9,
    "fluffy": true,
    "headWidth": 1.06
  },
  "style": "solid"
}
)PETJSON"},
        {"luo-xiaohei", R"PETJSON({
  "accent" : "#30343C",
  "eye" : "#F5F8ED",
  "faceStyle" : "minimal",
  "id" : "luo-xiaohei",
  "innerEar" : "#A9CB8A",
  "main" : "#14161B",
  "name" : "罗小黑",
  "nose" : "#435362",
  "seatedForm" : "xiaoheiHuman",
  "secondary" : "#14161B",
  "shape" : {
    "bodyWidth" : 1,
    "curlyWhiskers" : false,
    "earFlare" : 0.06,
    "earSize" : 1.08,
    "earStyle" : "pointed",
    "eyeScale" : 1.3,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1.16,
    "headWidth" : 1.24,
    "limbWidth" : 0.88,
    "tailWidth" : 0.92,
    "wavyCoat" : false
  },
  "style" : "solid",
  "whiteFace" : false,
  "whiteLegs" : false
}
)PETJSON"},
        {"nailong", R"PETJSON({
  "id": "nailong",
  "name": "奶龙",
  "style": "solid",
  "main": "#FFD34C",
  "secondary": "#FFF0BA",
  "accent": "#B77B36",
  "eye": "#64AC28",
  "faceStyle": "minimal",
  "innerEar": "#FFD34C",
  "nose": "#633311",
  "shape": {
    "earStyle": "round",
    "earSize": 0.5,
    "headShape": "round",
    "headSize": 1.1,
    "headWidth": 1.12,
    "bodyWidth": 1.35,
    "limbWidth": 1.15,
    "tailWidth": 1.2,
    "eyeScale": 1.15
  }
}
)PETJSON"},
        {"orange-tabby", R"PETJSON({
  "accent": "#C0702F",
  "eye": "#7BC96F",
  "id": "orange-tabby",
  "main": "#E9A15B",
  "name": "大橘",
  "secondary": "#FBF3E6",
  "shape": {
    "bodyWidth": 1.14,
    "headWidth": 1.1,
    "tailWidth": 1.1
  },
  "style": "tabby"
}
)PETJSON"},
        {"ragdoll", R"PETJSON({
  "accent": "#5E5463",
  "eye": "#5FA8F0",
  "id": "ragdoll",
  "main": "#7E7280",
  "name": "布偶猫",
  "secondary": "#F7F2EC",
  "shape": {
    "bodyWidth": 1.06,
    "tailWidth": 1.12
  },
  "style": "colorpoint"
}
)PETJSON"},
        {"scottish-fold", R"PETJSON({
  "accent": "#6F747C",
  "eye": "#E2B04A",
  "id": "scottish-fold",
  "main": "#C9CDD3",
  "name": "折耳猫",
  "secondary": "#F6F4F0",
  "shape": {
    "earStyle": "folded",
    "headWidth": 1.08
  },
  "style": "tabby"
}
)PETJSON"},
        {"shiro", R"PETJSON({
  "accent": "#555555",
  "eye": "#171717",
  "faceStyle": "minimal",
  "id": "shiro",
  "innerEar": "#FFFFFF",
  "main": "#FFFFFF",
  "name": "小白 · Shiro",
  "nose": "#171717",
  "secondary": "#FFFFFF",
  "shape": {
    "bodyWidth": 1.05,
    "curlyWhiskers": false,
    "earFlare": 0,
    "earSize": 1.1,
    "earStyle": "floppy",
    "eyeScale": 0.6,
    "fluffy": false,
    "headShape": "round",
    "headSize": 1.08,
    "headWidth": 1.2,
    "limbWidth": 1,
    "tailWidth": 0.65,
    "wavyCoat": false
  },
  "style": "solid"
}
)PETJSON"},
        {"siamese-mocha", R"PETJSON({
  "accent": "#38271F",
  "eye": "#418DD1",
  "eye2": "#418DD1",
  "id": "siamese-mocha",
  "main": "#563B31",
  "name": "摩卡 · 暹罗",
  "secondary": "#F3DFC3",
  "shape": {
    "bodyWidth": 1.0,
    "curlyWhiskers": false,
    "earFlare": 0,
    "earSize": 1.04,
    "earStyle": "pointed",
    "eyeScale": 1.2,
    "fluffy": false,
    "headShape": "round",
    "headSize": 1.08,
    "headWidth": 1.1,
    "limbWidth": 1,
    "tailWidth": 1.05,
    "wavyCoat": false
  },
  "style": "colorpoint",
  "whiteFace": false,
  "whiteLegs": false,
  "innerEar": "#BA8775",
  "nose": "#493026"
}
)PETJSON"},
        {"tuxedo", R"PETJSON({
  "accent": "#232326",
  "eye": "#E9C84A",
  "id": "tuxedo",
  "main": "#232326",
  "name": "奶牛猫",
  "secondary": "#F7F5F0",
  "style": "bicolor"
}
)PETJSON"},
        {"white", R"PETJSON({
  "accent": "#D9D3C9",
  "eye": "#7FC4F2",
  "eye2": "#E8B64A",
  "id": "white",
  "main": "#F4F1EB",
  "name": "小白",
  "secondary": "#FFFFFF",
  "style": "solid"
}
)PETJSON"},
    };
    return pets;
}

}  // namespace coolcat
