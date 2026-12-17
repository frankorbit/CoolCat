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
        {"calico-v2", R"PETJSON({
  "id": "calico-v2",
  "name": "新版三花猫",
  "style": "bicolor",
  "tricolor": true,
  "main": "#E98838",
  "secondary": "#FFF9ED",
  "accent": "#393344",
  "innerEar": "#ED998C",
  "eye": "#F4AF36",
  "nose": "#DD7974"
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
        {"siamese-v2", R"PETJSON({
  "id": "siamese-v2",
  "name": "新版暹罗猫",
  "style": "colorpoint",
  "main": "#553135",
  "secondary": "#FFF0CF",
  "accent": "#8A5551",
  "innerEar": "#ED998C",
  "eye": "#61BEEB",
  "nose": "#422126"
}
)PETJSON"},
        {"tiger-v2", R"PETJSON({
  "id": "tiger-v2",
  "name": "小老虎",
  "style": "tabby",
  "main": "#FFA45B",
  "secondary": "#FFFAE9",
  "accent": "#48242C",
  "innerEar": "#F38D72",
  "eye": "#51B8ED",
  "nose": "#C26154",
  "whiteLegs": true,
  "shape": { "earSize": 0.78, "headWidth": 1.08, "tailWidth": 1.12 }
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
        {"xiaohei-vector", R"PETJSON({
  "id": "xiaohei-vector",
  "name": "罗小黑·纯代码",
  "style": "solid",
  "main": "#090C0A",
  "secondary": "#090C0A",
  "accent": "#49382F",
  "eye": "#F3F0DC",
  "innerEar": "#B6CF9D",
  "nose": "#7EBECF",
  "faceStyle": "minimal"
}
)PETJSON"},
    };
    return pets;
}

}  // namespace coolcat
