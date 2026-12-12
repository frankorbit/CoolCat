// 由 scripts/generate-builtin-pets.py 从 Resources/pets/*.json 生成，别手改。
#pragma once
#include <string>
#include <utility>
#include <vector>

namespace coolcat {

/// 内置品种猫的 JSON 原文（文件名去掉 .json 当 id）
inline const std::vector<std::pair<std::string, std::string>>& builtInPetJSON() {
    static const std::vector<std::pair<std::string, std::string>> pets = {
        {"american-shorthair", R"PETJSON({
  "accent" : "#423C40",
  "eye" : "#B96A23",
  "id" : "american-shorthair",
  "main" : "#C9C7CE",
  "name" : "美短",
  "secondary" : "#FFFBF4",
  "shape" : {
    "bodyWidth" : 1.13,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.12,
    "earStyle" : "pointed",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.22,
    "limbWidth" : 1.24,
    "tailWidth" : 1.43,
    "wavyCoat" : false
  },
  "style" : "tabby"
}
)PETJSON"},
        {"bengal", R"PETJSON({
  "accent" : "#512C20",
  "eye" : "#31BC79",
  "id" : "bengal",
  "main" : "#D78A34",
  "name" : "孟加拉豹猫",
  "secondary" : "#FAD188",
  "shape" : {
    "bodyWidth" : 0.95,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.15,
    "earStyle" : "pointed",
    "eyeScale" : 1.09,
    "fluffy" : false,
    "headShape" : "wedge",
    "headSize" : 0.915,
    "headWidth" : 1.1,
    "limbWidth" : 1.01,
    "tailWidth" : 1.09,
    "wavyCoat" : false
  },
  "style" : "tabby"
}
)PETJSON"},
        {"british-bicolor", R"PETJSON({
  "accent" : "#393347",
  "eye" : "#F1A135",
  "id" : "british-bicolor",
  "main" : "#757994",
  "name" : "英短蓝白",
  "secondary" : "#FFFAF5",
  "shape" : {
    "bodyWidth" : 1.24,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 0.8,
    "earStyle" : "round",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.34,
    "limbWidth" : 1.42,
    "tailWidth" : 1.78,
    "wavyCoat" : false
  },
  "style" : "bicolor",
  "whiteFace" : true,
  "whiteLegs" : true
}
)PETJSON"},
        {"british-blue", R"PETJSON({
  "accent": "#271D2B",
  "eye": "#F29E3B",
  "id": "british-blue",
  "main": "#7D7C90",
  "name": "英短蓝猫",
  "secondary": "#565062",
  "shape": {
    "bodyWidth": 1.24,
    "earSize": 0.8,
    "earStyle": "round",
    "headWidth": 1.34,
    "limbWidth": 1.42,
    "tailWidth": 1.78
  },
  "style": "solid"
}
)PETJSON"},
        {"calico", R"PETJSON({
  "accent" : "#382729",
  "eye" : "#D5882D",
  "id" : "calico",
  "main" : "#E69544",
  "name" : "三花",
  "secondary" : "#FFF9F1",
  "shape" : {
    "bodyWidth" : 1.1,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.09,
    "earStyle" : "pointed",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.22,
    "limbWidth" : 1.16,
    "tailWidth" : 1.44,
    "wavyCoat" : false
  },
  "style" : "bicolor",
  "tricolor" : true,
  "whiteFace" : true,
  "whiteLegs" : true
}
)PETJSON"},
        {"caramel-devon", R"PETJSON({
  "accent" : "#62361F",
  "eye" : "#54CED3",
  "id" : "caramel-devon",
  "main" : "#98613A",
  "name" : "焦糖重点德文",
  "secondary" : "#F8DEB9",
  "shape" : {
    "bodyWidth" : 0.78,
    "curlyWhiskers" : true,
    "earFlare" : 0.62,
    "earSize" : 1.46,
    "earStyle" : "pointed",
    "eyeScale" : 1.12,
    "fluffy" : false,
    "headShape" : "wedge",
    "headSize" : 0.94,
    "headWidth" : 1.05,
    "limbWidth" : 0.89,
    "tailWidth" : 0.84,
    "wavyCoat" : true
  },
  "style" : "colorpoint"
}
)PETJSON"},
        {"classic-black", R"PETJSON({
  "accent" : "#10121D",
  "eye" : "#B5E553",
  "id" : "classic-black",
  "main" : "#242738",
  "name" : "小黑猫",
  "secondary" : "#44495F",
  "shape" : {
    "bodyWidth" : 1.04,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.13,
    "earStyle" : "pointed",
    "eyeScale" : 1.09,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 0.965,
    "headWidth" : 1.14,
    "limbWidth" : 1.19,
    "tailWidth" : 1.35,
    "wavyCoat" : false
  },
  "style" : "solid"
}
)PETJSON"},
        {"cream-munchkin", R"PETJSON({
  "accent" : "#D78A59",
  "eye" : "#B96A34",
  "id" : "cream-munchkin",
  "main" : "#F9CF9C",
  "name" : "奶油小短腿",
  "secondary" : "#FFEBD0",
  "shape" : {
    "bodyWidth" : 1.14,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 0.82,
    "earStyle" : "pointed",
    "eyeScale" : 1,
    "fluffy" : true,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.31,
    "limbWidth" : 1.31,
    "tailWidth" : 1.62,
    "wavyCoat" : false
  },
  "style" : "tabby"
}
)PETJSON"},
        {"devon-rex", R"PETJSON({
  "accent" : "#CB956B",
  "eye" : "#69BCE4",
  "id" : "devon-rex",
  "main" : "#F7DEB7",
  "name" : "德文卷毛",
  "secondary" : "#FFF1DB",
  "shape" : {
    "bodyWidth" : 0.78,
    "curlyWhiskers" : true,
    "earFlare" : 0.62,
    "earSize" : 1.46,
    "earStyle" : "pointed",
    "eyeScale" : 1.12,
    "fluffy" : false,
    "headShape" : "wedge",
    "headSize" : 0.94,
    "headWidth" : 1.05,
    "limbWidth" : 0.89,
    "tailWidth" : 0.84,
    "wavyCoat" : true
  },
  "style" : "solid"
}
)PETJSON"},
        {"dragon-li", R"PETJSON({
  "accent" : "#48332A",
  "eye" : "#9BA444",
  "id" : "dragon-li",
  "main" : "#B18B61",
  "name" : "狸花猫",
  "secondary" : "#F2D7AD",
  "shape" : {
    "bodyWidth" : 1.14,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.1,
    "earStyle" : "pointed",
    "eyeScale" : 1.09,
    "fluffy" : false,
    "headShape" : "wedge",
    "headSize" : 0.915,
    "headWidth" : 1.19,
    "limbWidth" : 1.19,
    "tailWidth" : 1.09,
    "wavyCoat" : false
  },
  "style" : "tabby"
}
)PETJSON"},
        {"exotic-shorthair", R"PETJSON({
  "accent" : "#A84621",
  "eye" : "#B55724",
  "id" : "exotic-shorthair",
  "main" : "#F3AD5E",
  "name" : "加菲猫",
  "secondary" : "#FFE0AE",
  "shape" : {
    "bodyWidth" : 1.36,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 0.62,
    "earStyle" : "round",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.45,
    "limbWidth" : 1.47,
    "tailWidth" : 1.63,
    "wavyCoat" : false
  },
  "style" : "tabby"
}
)PETJSON"},
        {"golden", R"PETJSON({
  "accent" : "#995827",
  "eye" : "#45A570",
  "id" : "golden",
  "main" : "#E2A25B",
  "name" : "金渐层",
  "secondary" : "#FFE8BC",
  "shape" : {
    "bodyWidth" : 1.24,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 0.8,
    "earStyle" : "round",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.35,
    "limbWidth" : 1.37,
    "tailWidth" : 1.68,
    "wavyCoat" : false
  },
  "style" : "solid"
}
)PETJSON"},
        {"maine-coon", R"PETJSON({
  "accent" : "#422B26",
  "eye" : "#D8A337",
  "id" : "maine-coon",
  "main" : "#895A38",
  "name" : "缅因猫",
  "secondary" : "#EBC798",
  "shape" : {
    "bodyWidth" : 1.3,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.43,
    "earStyle" : "pointed",
    "eyeScale" : 1.09,
    "fluffy" : true,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.19,
    "limbWidth" : 1.3,
    "tailWidth" : 1.8,
    "wavyCoat" : false
  },
  "style" : "tabby"
}
)PETJSON"},
        {"orange-tabby", R"PETJSON({
  "accent" : "#C1642C",
  "eye" : "#BD7224",
  "id" : "orange-tabby",
  "main" : "#F3AE57",
  "name" : "大橘",
  "secondary" : "#FFE4AC",
  "shape" : {
    "bodyWidth" : 1.29,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 0.8,
    "earStyle" : "pointed",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.27,
    "limbWidth" : 1.36,
    "tailWidth" : 1.64,
    "wavyCoat" : false
  },
  "style" : "tabby"
}
)PETJSON"},
        {"orange-white", R"PETJSON({
  "accent" : "#BD5D28",
  "eye" : "#C8752B",
  "id" : "orange-white",
  "main" : "#F2A14D",
  "name" : "橘白",
  "secondary" : "#FFF8EF",
  "shape" : {
    "bodyWidth" : 1.12,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.12,
    "earStyle" : "pointed",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.19,
    "limbWidth" : 1.19,
    "tailWidth" : 1.43,
    "wavyCoat" : false
  },
  "style" : "bicolor",
  "whiteFace" : true,
  "whiteLegs" : true
}
)PETJSON"},
        {"persian", R"PETJSON({
  "accent" : "#CCBFC2",
  "eye" : "#6FB9EC",
  "id" : "persian",
  "main" : "#FFFAF6",
  "name" : "波斯猫",
  "secondary" : "#FFFDFB",
  "shape" : {
    "bodyWidth" : 1.3,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 0.82,
    "earStyle" : "round",
    "eyeScale" : 1,
    "fluffy" : true,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.36,
    "limbWidth" : 1.4,
    "tailWidth" : 1.8,
    "wavyCoat" : false
  },
  "style" : "solid"
}
)PETJSON"},
        {"ragdoll", R"PETJSON({
  "accent" : "#4F3943",
  "eye" : "#439EEF",
  "id" : "ragdoll",
  "main" : "#846B72",
  "name" : "海双布偶",
  "secondary" : "#FFF8F0",
  "shape" : {
    "bodyWidth" : 1.24,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1,
    "earStyle" : "pointed",
    "eyeScale" : 1.09,
    "fluffy" : true,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.19,
    "limbWidth" : 1.32,
    "tailWidth" : 1.8,
    "wavyCoat" : false
  },
  "style" : "colorpoint",
  "whiteFace" : true,
  "whiteLegs" : true
}
)PETJSON"},
        {"russian-blue", R"PETJSON({
  "accent" : "#354761",
  "eye" : "#44CC97",
  "id" : "russian-blue",
  "main" : "#788BA5",
  "name" : "俄罗斯蓝猫",
  "secondary" : "#D9E3EB",
  "shape" : {
    "bodyWidth" : 0.91,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.29,
    "earStyle" : "pointed",
    "eyeScale" : 1.09,
    "fluffy" : false,
    "headShape" : "wedge",
    "headSize" : 0.915,
    "headWidth" : 1.04,
    "limbWidth" : 0.98,
    "tailWidth" : 1.12,
    "wavyCoat" : false
  },
  "style" : "solid"
}
)PETJSON"},
        {"scottish-fold", R"PETJSON({
  "accent" : "#665452",
  "eye" : "#DB903C",
  "id" : "scottish-fold",
  "main" : "#B8B1AE",
  "name" : "折耳猫",
  "secondary" : "#FCF1DF",
  "shape" : {
    "bodyWidth" : 1.21,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 0.62,
    "earStyle" : "folded",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.34,
    "limbWidth" : 1.36,
    "tailWidth" : 1.53,
    "wavyCoat" : false
  },
  "style" : "tabby"
}
)PETJSON"},
        {"siamese", R"PETJSON({
  "accent" : "#341E20",
  "eye" : "#6FBCFC",
  "id" : "siamese",
  "main" : "#51352A",
  "name" : "暹罗",
  "secondary" : "#FAE8CF",
  "shape" : {
    "bodyWidth" : 0.88,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.36,
    "earStyle" : "pointed",
    "eyeScale" : 1.09,
    "fluffy" : false,
    "headShape" : "wedge",
    "headSize" : 0.915,
    "headWidth" : 1.08,
    "limbWidth" : 0.94,
    "tailWidth" : 1.12,
    "wavyCoat" : false
  },
  "style" : "colorpoint"
}
)PETJSON"},
        {"silver-shaded", R"PETJSON({
  "accent" : "#939298",
  "eye" : "#42AD87",
  "id" : "silver-shaded",
  "main" : "#EAE8E7",
  "name" : "银渐层",
  "secondary" : "#FFFFFB",
  "shape" : {
    "bodyWidth" : 1.24,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 0.8,
    "earStyle" : "round",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.35,
    "limbWidth" : 1.37,
    "tailWidth" : 1.65,
    "wavyCoat" : false
  },
  "style" : "solid"
}
)PETJSON"},
        {"smoke-devon", R"PETJSON({
  "accent" : "#332F36",
  "eye" : "#E49B46",
  "id" : "smoke-devon",
  "main" : "#655F66",
  "name" : "烟灰双色德文",
  "secondary" : "#FFF9F5",
  "shape" : {
    "bodyWidth" : 0.78,
    "curlyWhiskers" : true,
    "earFlare" : 0.62,
    "earSize" : 1.46,
    "earStyle" : "pointed",
    "eyeScale" : 1.12,
    "fluffy" : false,
    "headShape" : "wedge",
    "headSize" : 0.94,
    "headWidth" : 1.05,
    "limbWidth" : 0.89,
    "tailWidth" : 0.84,
    "wavyCoat" : true
  },
  "style" : "bicolor",
  "whiteFace" : true,
  "whiteLegs" : true
}
)PETJSON"},
        {"sphynx", R"PETJSON({
  "accent" : "#9A4C41",
  "eye" : "#69D5A1",
  "id" : "sphynx",
  "main" : "#EAA185",
  "name" : "斯芬克斯无毛",
  "secondary" : "#FFD1A8",
  "shape" : {
    "bodyWidth" : 0.74,
    "curlyWhiskers" : false,
    "earFlare" : 0.62,
    "earSize" : 1.62,
    "earStyle" : "pointed",
    "eyeScale" : 1.12,
    "fluffy" : false,
    "headShape" : "wedge",
    "headSize" : 0.94,
    "headWidth" : 1,
    "limbWidth" : 0.84,
    "tailWidth" : 0.65,
    "wavyCoat" : false
  },
  "style" : "solid"
}
)PETJSON"},
        {"tortoiseshell", R"PETJSON({
  "accent" : "#201A23",
  "eye" : "#E39B36",
  "id" : "tortoiseshell",
  "main" : "#382C2D",
  "name" : "玳瑁猫",
  "secondary" : "#CF874A",
  "shape" : {
    "bodyWidth" : 1.08,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.06,
    "earStyle" : "pointed",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.18,
    "limbWidth" : 1.15,
    "tailWidth" : 1.37,
    "wavyCoat" : false
  },
  "style" : "solid"
}
)PETJSON"},
        {"tuxedo", R"PETJSON({
  "accent" : "#14141B",
  "eye" : "#F6C145",
  "id" : "tuxedo",
  "main" : "#262430",
  "name" : "奶牛猫",
  "secondary" : "#FFFBF6",
  "shape" : {
    "bodyWidth" : 1.13,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.1,
    "earStyle" : "pointed",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 1,
    "headWidth" : 1.18,
    "limbWidth" : 1.23,
    "tailWidth" : 1.46,
    "wavyCoat" : false
  },
  "style" : "bicolor",
  "whiteFace" : true,
  "whiteLegs" : true
}
)PETJSON"},
        {"white", R"PETJSON({
  "accent" : "#D2C2BB",
  "eye" : "#5DBBFA",
  "eye2" : "#E6A041",
  "id" : "white",
  "main" : "#FFFBF6",
  "name" : "异瞳小白",
  "secondary" : "#FFFFFF",
  "shape" : {
    "bodyWidth" : 1.07,
    "curlyWhiskers" : false,
    "earFlare" : 0,
    "earSize" : 1.1,
    "earStyle" : "pointed",
    "eyeScale" : 1,
    "fluffy" : false,
    "headShape" : "round",
    "headSize" : 0.965,
    "headWidth" : 1.17,
    "limbWidth" : 1.09,
    "tailWidth" : 1.34,
    "wavyCoat" : false
  },
  "style" : "solid"
}
)PETJSON"},
    };
    return pets;
}

}  // namespace coolcat
