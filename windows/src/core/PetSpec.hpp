#pragma once
// 从 Sources/PetSpec.swift 翻译：猫的外观数据（PetSpec）、十六进制颜色小工具（HexColor）、猫库（PetLibrary）。
// 和 Swift 版的差别（都是平台原因）：
//   · 内置猫：Swift 从 App 包里的 Resources/pets 读；这里由平台把 JSON 文本交给 PetLibrary::setBuiltInTexts
//     （Windows 打进 exe 资源），设了环境变量 COOLCAT_BUILTIN_PETS_DIR 时照旧从那个目录读
//   · 数据目录：Swift 用 ~/Library/Application Support/CoolCat；这里由平台用 PetLibrary::installDataDirectory 装上
//     （Windows：%APPDATA%\CoolCat），环境变量 COOLCAT_DATA_DIR 照旧优先
//   · 选中哪只猫：Swift 直接改 CatSettings.shared；CatSettings 在 CatPhysics.hpp 里，而它（经 VisitProtocol.hpp）
//     include 本文件，这里不能反过来 include。默认直接读写 Defaults 的同名键，CatSettings 可以装上
//     PetLibrary::Selection 改成走它的 setter（保持内存里的设置同步）
//   · Swift 的 throws → 返回 PetLibraryResult（带 PetLibraryError）
#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <optional>
#include <sstream>
#include <string>
#include <system_error>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>
#include "Color.hpp"
#include "Json.hpp"
#include "Platform.hpp"

namespace coolcat {

/// CatPhysics.hpp 里定义（enum class CatCoatTheme { classicBlack, siamese, shorthair, orangeWhite }）
enum class CatCoatTheme;

// MARK: - Pet Spec

/// 一只猫的外观数据：配色 + 形状参数。渲染时借用一只内置猫的画法（style.baseCoat），再按这里的数据重新上色、调形状。
/// 内置的新猫和以后用户自定义的猫都用这个格式（Codable，可存成 JSON）。
struct PetSpec {
    /// 借用哪只内置猫的画法
    enum class Style {
        /// 纯色（借小黑猫）
        solid,
        /// 虎斑 + 白肚皮（借美短）
        tabby,
        /// 白底 + 色块（借橘白）
        bicolor,
        /// 浅色身体 + 深色脸/耳/爪/尾（借暹罗）
        colorpoint,
    };

    enum class HeadShape {
        /// 圆脸（大多数猫）
        round,
        /// 楔形 / 倒三角（德文、东方短毛）：头顶平、颧骨宽、小尖下巴
        wedge,
    };

    enum class EarStyle {
        /// 普通立耳
        pointed,
        /// 折耳（苏格兰折耳）
        folded,
        /// 小圆耳
        round,
        /// 垂耳（狗、垂耳兔）
        floppy,
    };

    struct Shape {
        EarStyle earStyle = EarStyle::pointed;
        /// 耳朵大小系数
        double earSize = 1;
        /// 身体宽度系数（胖瘦）
        double bodyWidth = 1;
        /// 尾巴粗细系数
        double tailWidth = 1;
        /// 脸宽系数（胖脸猫两颊更鼓）
        double headWidth = 1;
        /// 长毛：两颊蓬毛
        bool fluffy = false;
        /// 耳朵向外撇的角度（弧度）：德文卷毛那种招风耳
        double earFlare = 0;
        /// 眼睛大小系数
        double eyeScale = 1;
        /// 卷胡须（德文、柯尼斯卷毛猫）
        bool curlyWhiskers = false;
        /// 身上的卷毛纹理
        bool wavyCoat = false;
        /// 头部大小系数（整颗头连同五官、耳朵等比缩放）
        double headSize = 1;
        /// 腿粗细系数（伸出去打字、拿鼠标时的前腿）
        double limbWidth = 1;
        HeadShape headShape = HeadShape::round;

        Json encode() const;
        static std::optional<Shape> decode(const Json& json);
    };

    std::string id;
    std::string name;
    Style style = Style::solid;
    /// 主色：纯色的毛色 / 虎斑的底色 / 双色的色块 / 重点色的脸耳爪尾
    std::string main;
    /// 副色：虎斑和双色的白肚皮 / 重点色的身体
    std::string secondary;
    /// 点缀色：虎斑条纹、色块上的花纹
    std::string accent;
    std::string eye;
    /// 鸳鸯眼：左眼的颜色（nil = 两只眼一样）
    std::optional<std::string> eye2;
    Shape shape = Shape();
    /// 三花：双色基础上再加黑色色块（只对 bicolor 生效）
    std::optional<bool> tricolor;
    /// 大白脸：白斑从额头一道细线往下张开，盖住两眼之间和整个下半张脸（黑白德文、奶牛猫那种）
    std::optional<bool> whiteFace;
    /// 白腿：伸出去的前腿整条用副色（白），不画深色腿
    std::optional<bool> whiteLegs;
    std::optional<std::string> seatedForm=std::nullopt, faceStyle=std::nullopt;
    std::optional<std::string> innerEar=std::nullopt, nose=std::nullopt;

    Color mainColor() const;
    Color secondaryColor() const;
    Color accentColor() const;
    Color eyeColor() const;
    std::optional<Color> secondEyeColor() const;

    static bool isValidID(const std::string& id);

    /// 校验规格合法性，返回人类可读的错误列表（空数组 = 合法）
    std::vector<std::string> validate() const;

    PetSpec normalizedForStorage() const;

    /// Codable：键的顺序照 Swift 合成的 CodingKeys（id, name, style, main, … whiteLegs），nil 的可选字段不写
    Json encode() const;
    /// 必填字段（id、name、style、四个颜色）缺了或类型不对返回 nullopt；其余缺省用默认值，多出来的键不管
    static std::optional<PetSpec> decode(const Json& json);
};

// MARK: 枚举原始值

inline const char* rawValue(PetSpec::Style v) {
    switch (v) {
        case PetSpec::Style::solid: return "solid";
        case PetSpec::Style::tabby: return "tabby";
        case PetSpec::Style::bicolor: return "bicolor";
        case PetSpec::Style::colorpoint: return "colorpoint";
    }
    return "solid";
}

inline const std::vector<PetSpec::Style>& StyleAllCases() {
    static const std::vector<PetSpec::Style> all = {PetSpec::Style::solid, PetSpec::Style::tabby,
                                                    PetSpec::Style::bicolor, PetSpec::Style::colorpoint};
    return all;
}

inline std::optional<PetSpec::Style> StyleFromRaw(const std::string& raw) {
    for (auto v : StyleAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

inline const char* rawValue(PetSpec::HeadShape v) {
    switch (v) {
        case PetSpec::HeadShape::round: return "round";
        case PetSpec::HeadShape::wedge: return "wedge";
    }
    return "round";
}

inline const std::vector<PetSpec::HeadShape>& HeadShapeAllCases() {
    static const std::vector<PetSpec::HeadShape> all = {PetSpec::HeadShape::round, PetSpec::HeadShape::wedge};
    return all;
}

inline std::optional<PetSpec::HeadShape> HeadShapeFromRaw(const std::string& raw) {
    for (auto v : HeadShapeAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

inline const char* rawValue(PetSpec::EarStyle v) {
    switch (v) {
        case PetSpec::EarStyle::pointed: return "pointed";
        case PetSpec::EarStyle::folded: return "folded";
        case PetSpec::EarStyle::round: return "round";
        case PetSpec::EarStyle::floppy: return "floppy";
    }
    return "pointed";
}

inline const std::vector<PetSpec::EarStyle>& EarStyleAllCases() {
    static const std::vector<PetSpec::EarStyle> all = {PetSpec::EarStyle::pointed, PetSpec::EarStyle::folded,
                                                       PetSpec::EarStyle::round, PetSpec::EarStyle::floppy};
    return all;
}

inline std::optional<PetSpec::EarStyle> EarStyleFromRaw(const std::string& raw) {
    for (auto v : EarStyleAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

/// Style.baseCoat：借用哪只经典猫的画法。
/// CatCoatTheme 在 CatPhysics.hpp 里（它间接 include 本文件），所以写成模板：用到时那边的定义已经可见
template <typename Coat = CatCoatTheme>
inline Coat baseCoat(PetSpec::Style style) {
    switch (style) {
        case PetSpec::Style::solid: return Coat::classicBlack;
        case PetSpec::Style::tabby: return Coat::shorthair;
        case PetSpec::Style::bicolor: return Coat::orangeWhite;
        case PetSpec::Style::colorpoint: return Coat::siamese;
    }
    return Coat::classicBlack;
}

/// baseCoat(style) 的 CatCoatTheme 原始值（存到 "CoolCat.CoatTheme" 用）。必须和 CatPhysics.hpp 里的 rawValue 一字不差
inline const char* baseCoatRawValue(PetSpec::Style style) {
    switch (style) {
        case PetSpec::Style::solid: return "经典小黑猫 (原版)";
        case PetSpec::Style::tabby: return "美短（银虎斑加白）";
        case PetSpec::Style::bicolor: return "橘白猫";
        case PetSpec::Style::colorpoint: return "挖煤暹罗猫";
    }
    return "经典小黑猫 (原版)";
}

inline bool operator==(const PetSpec::Shape& a, const PetSpec::Shape& b) {
    return a.earStyle == b.earStyle && a.earSize == b.earSize && a.bodyWidth == b.bodyWidth &&
           a.tailWidth == b.tailWidth && a.headWidth == b.headWidth && a.fluffy == b.fluffy &&
           a.earFlare == b.earFlare && a.eyeScale == b.eyeScale && a.curlyWhiskers == b.curlyWhiskers &&
           a.wavyCoat == b.wavyCoat && a.headSize == b.headSize && a.limbWidth == b.limbWidth &&
           a.headShape == b.headShape;
}
inline bool operator!=(const PetSpec::Shape& a, const PetSpec::Shape& b) { return !(a == b); }

inline bool operator==(const PetSpec& a, const PetSpec& b) {
    return a.id == b.id && a.name == b.name && a.style == b.style && a.main == b.main &&
           a.secondary == b.secondary && a.accent == b.accent && a.eye == b.eye && a.eye2 == b.eye2 &&
           a.shape == b.shape && a.tricolor == b.tricolor && a.whiteFace == b.whiteFace &&
           a.whiteLegs == b.whiteLegs && a.seatedForm==b.seatedForm && a.faceStyle==b.faceStyle &&
           a.innerEar==b.innerEar && a.nose==b.nose;
}
inline bool operator!=(const PetSpec& a, const PetSpec& b) { return !(a == b); }

// MARK: - Codable 小工具

/// 照 Swift 合成 / 手写的 Codable 解码语义：decode 缺键或 null 都失败；decodeIfPresent 缺键或 null 是 nil，
/// 有值但类型不对就失败（整条消息解不开）。失败时把 ok 置 false
namespace codable {

inline const std::string* requireString(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    const std::string* s = v ? v->asString() : nullptr;
    if (!s) ok = false;
    return s;
}

inline std::optional<std::string> optionalString(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    if (const std::string* s = v->asString()) return *s;
    ok = false;
    return std::nullopt;
}

inline std::optional<double> optionalDouble(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    if (auto d = v->asDouble()) return d;
    ok = false;
    return std::nullopt;
}

inline std::optional<int> optionalInt(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    if (auto i = v->asInt()) return i;
    ok = false;
    return std::nullopt;
}

inline std::optional<bool> optionalBool(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    if (auto b = v->asBool()) return b;
    ok = false;
    return std::nullopt;
}

inline std::optional<std::vector<std::string>> optionalStringArray(const Json& obj, const char* key, bool& ok) {
    const Json* v = obj.find(key);
    if (!v || v->isNull()) return std::nullopt;
    const Json::Array* items = v->asArray();
    if (!items) {
        ok = false;
        return std::nullopt;
    }
    std::vector<std::string> out;
    out.reserve(items->size());
    for (const Json& item : *items) {
        const std::string* s = item.asString();
        if (!s) {
            ok = false;
            return std::nullopt;
        }
        out.push_back(*s);
    }
    return out;
}

inline Json stringArray(const std::vector<std::string>& items) {
    Json::Array out;
    out.reserve(items.size());
    for (const auto& s : items) out.emplace_back(s);
    return Json(std::move(out));
}

}  // namespace codable

// MARK: - Color Helpers

struct HexColor {
private:
    static std::optional<std::string> parseHexDigits(const std::string& hex) {
        std::string s = charset::trimmingWhitespacesAndNewlines(hex);
        if (!s.empty() && s[0] == '#') s.erase(0, 1);
        if (utf8Count(s) != 6 || s.size() != 6) return std::nullopt;
        for (char c : s) {
            const bool isHex = (c >= '0' && c <= '9') || (c >= 'A' && c <= 'F') || (c >= 'a' && c <= 'f');
            if (!isHex) return std::nullopt;
        }
        return s;
    }

public:
    /// 是否是合法的 6 位十六进制颜色（允许带或不带一个前导 #）
    static bool isValid(const std::string& hex) { return parseHexDigits(hex).has_value(); }

    /// 规范化为 "#RRGGBB" 大写形式（非法值原样返回）
    static std::string normalized(const std::string& hex) {
        auto digits = parseHexDigits(hex);
        if (!digits) return hex;
        std::string out = "#";
        for (char c : *digits) out.push_back(c >= 'a' && c <= 'f' ? static_cast<char>(c - 'a' + 'A') : c);
        return out;
    }

    /// "#RRGGBB" / "RRGGBB" → Color；格式不对返回品红，一眼能看出配置写错了
    static Color color(const std::string& hex) {
        auto digits = parseHexDigits(hex);
        if (!digits) return Color{1, 0, 1, 1};
        const auto value = static_cast<uint32_t>(std::stoul(*digits, nullptr, 16));
        return Color{static_cast<float>((value >> 16) & 255) / 255, static_cast<float>((value >> 8) & 255) / 255,
                     static_cast<float>(value & 255) / 255, 1};
    }

    /// 线性混色：t = 0 → a，t = 1 → b
    /// 线性混色：t = 0 → a，t = 1 → b。
    /// Swift 版先把两种颜色换到 deviceRGB（Generic RGB 是 gamma 1.8，设备约 2.2，每个通道相当于取 1.8/2.2 次方）再插值，
    /// 插出来的数又当成 Generic RGB 用，所以混出来的颜色会亮一点。这里照着做同样的换算，Windows 上的颜色才和 Mac 一样
    static Color mix(const Color& a, const Color& b, float t, float alpha = 1) {
        auto toDevice = [](float v) { return std::pow(std::max(0.0f, v), 1.8f / 2.2f); };
        const Color da{toDevice(a.r), toDevice(a.g), toDevice(a.b), a.a};
        const Color db{toDevice(b.r), toDevice(b.g), toDevice(b.b), b.a};
        return Color::mix(da, db, t, alpha);
    }

    /// 相对亮度（0 黑 … 1 白）：决定描线、胡须用深色还是浅色
    static float luminance(const Color& color) { return color.luminance(); }
};

// MARK: - PetSpec 实现

inline Color PetSpec::mainColor() const { return HexColor::color(main); }
inline Color PetSpec::secondaryColor() const { return HexColor::color(secondary); }
inline Color PetSpec::accentColor() const { return HexColor::color(accent); }
inline Color PetSpec::eyeColor() const { return HexColor::color(eye); }
inline std::optional<Color> PetSpec::secondEyeColor() const {
    if (!eye2) return std::nullopt;
    return HexColor::color(*eye2);
}

inline bool PetSpec::isValidID(const std::string& id) {
    if (id.empty() || utf8Count(id) > 48) return false;
    const auto isStart = [](unsigned char c) { return (c >= 97 && c <= 122) || (c >= 48 && c <= 57); };
    if (!isStart(static_cast<unsigned char>(id[0]))) return false;
    return std::all_of(id.begin(), id.end(), [](char ch) {
        const auto c = static_cast<unsigned char>(ch);
        return (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 95 || c == 45;
    });
}

inline std::vector<std::string> PetSpec::validate() const {
    std::vector<std::string> errors;
    if (!isValidID(id)) {
        errors.emplace_back("id 长度必须在 1...48 之间，只能包含小写字母、数字、'-'、'_'，且必须以小写字母或数字开头");
    }

    const std::string trimmedName = charset::trimmingWhitespacesAndNewlines(name);
    if (trimmedName.empty() || utf8Count(trimmedName) > 24) {
        errors.emplace_back("name 不能为空且长度不超过 24 个字符");
    }

    const std::pair<const char*, const std::string*> colors[] = {
        {"main", &main}, {"secondary", &secondary}, {"accent", &accent}, {"eye", &eye}};
    for (const auto& [label, hex] : colors) {
        if (!HexColor::isValid(*hex)) {
            errors.push_back(std::string(label) + " 必须是 6 位十六进制颜色（例如 \"#E9A15B\"）");
        }
    }
    if(innerEar && !HexColor::isValid(*innerEar)) errors.emplace_back("innerEar 必须是 6 位十六进制颜色");
    if(nose && !HexColor::isValid(*nose)) errors.emplace_back("nose 必须是 6 位十六进制颜色");
    if (eye2 && !HexColor::isValid(*eye2)) {
        errors.emplace_back("eye2 必须是 6 位十六进制颜色（例如 \"#E8B64A\"）");
    }

    struct Rule {
        const char* field;
        double value;
        double lo;
        double hi;
    };
    const Rule numericRules[] = {
        {"shape.earSize", shape.earSize, 0.5, 2.0},       {"shape.bodyWidth", shape.bodyWidth, 0.5, 1.6},
        {"shape.tailWidth", shape.tailWidth, 0.5, 1.8},   {"shape.headWidth", shape.headWidth, 0.7, 1.5},
        {"shape.earFlare", shape.earFlare, -0.3, 0.9},    {"shape.eyeScale", shape.eyeScale, 0.6, 1.5},
        {"shape.headSize", shape.headSize, 0.65, 1.35},   {"shape.limbWidth", shape.limbWidth, 0.5, 1.5},
    };
    for (const auto& rule : numericRules) {
        if (!std::isfinite(rule.value) || rule.value < rule.lo || rule.value > rule.hi) {
            // 范围写法照 Swift 的 Double.description（"0.5...2.0"）
            errors.push_back(std::string(rule.field) + " 必须在 " + swiftDoubleDescription(rule.lo) + "..." +
                             swiftDoubleDescription(rule.hi) + " 范围内");
        }
    }
    return errors;
}

inline PetSpec PetSpec::normalizedForStorage() const {
    PetSpec copy = *this;
    copy.name = charset::trimmingWhitespacesAndNewlines(name);
    copy.main = HexColor::normalized(main);
    copy.secondary = HexColor::normalized(secondary);
    copy.accent = HexColor::normalized(accent);
    copy.eye = HexColor::normalized(eye);
    if (eye2) copy.eye2 = HexColor::normalized(*eye2);
    return copy;
}

inline Json PetSpec::Shape::encode() const {
    Json out = Json::object();
    out.set("earStyle", rawValue(earStyle));
    out.set("earSize", earSize);
    out.set("bodyWidth", bodyWidth);
    out.set("tailWidth", tailWidth);
    out.set("headWidth", headWidth);
    out.set("fluffy", fluffy);
    out.set("earFlare", earFlare);
    out.set("eyeScale", eyeScale);
    out.set("curlyWhiskers", curlyWhiskers);
    out.set("wavyCoat", wavyCoat);
    out.set("headSize", headSize);
    out.set("limbWidth", limbWidth);
    out.set("headShape", rawValue(headShape));
    return out;
}

inline std::optional<PetSpec::Shape> PetSpec::Shape::decode(const Json& json) {
    if (!json.isObject()) return std::nullopt;
    bool ok = true;
    Shape s;
    if (auto raw = codable::optionalString(json, "earStyle", ok)) {
        auto v = EarStyleFromRaw(*raw);
        if (!v) return std::nullopt;
        s.earStyle = *v;
    }
    s.earSize = codable::optionalDouble(json, "earSize", ok).value_or(1);
    s.bodyWidth = codable::optionalDouble(json, "bodyWidth", ok).value_or(1);
    s.tailWidth = codable::optionalDouble(json, "tailWidth", ok).value_or(1);
    s.headWidth = codable::optionalDouble(json, "headWidth", ok).value_or(1);
    s.fluffy = codable::optionalBool(json, "fluffy", ok).value_or(false);
    s.earFlare = codable::optionalDouble(json, "earFlare", ok).value_or(0);
    s.eyeScale = codable::optionalDouble(json, "eyeScale", ok).value_or(1);
    s.curlyWhiskers = codable::optionalBool(json, "curlyWhiskers", ok).value_or(false);
    s.wavyCoat = codable::optionalBool(json, "wavyCoat", ok).value_or(false);
    s.headSize = codable::optionalDouble(json, "headSize", ok).value_or(1);
    s.limbWidth = codable::optionalDouble(json, "limbWidth", ok).value_or(1);
    if (auto raw = codable::optionalString(json, "headShape", ok)) {
        auto v = HeadShapeFromRaw(*raw);
        if (!v) return std::nullopt;
        s.headShape = *v;
    }
    if (!ok) return std::nullopt;
    return s;
}

inline Json PetSpec::encode() const {
    Json out = Json::object();
    out.set("id", id);
    out.set("name", name);
    out.set("style", rawValue(style));
    out.set("main", main);
    out.set("secondary", secondary);
    out.set("accent", accent);
    out.set("eye", eye);
    if (eye2) out.set("eye2", *eye2);
    out.set("shape", shape.encode());
    if (tricolor) out.set("tricolor", *tricolor);
    if (whiteFace) out.set("whiteFace", *whiteFace);
    if(seatedForm) out.set("seatedForm",*seatedForm);
    if(faceStyle) out.set("faceStyle",*faceStyle);
    if(innerEar) out.set("innerEar",*innerEar);
    if(nose) out.set("nose",*nose);
    if (whiteLegs) out.set("whiteLegs", *whiteLegs);
    return out;
}

inline std::optional<PetSpec> PetSpec::decode(const Json& json) {
    if (!json.isObject()) return std::nullopt;
    bool ok = true;
    PetSpec spec;
    const std::string* idValue = codable::requireString(json, "id", ok);
    const std::string* nameValue = codable::requireString(json, "name", ok);
    const std::string* styleValue = codable::requireString(json, "style", ok);
    const std::string* mainValue = codable::requireString(json, "main", ok);
    const std::string* secondaryValue = codable::requireString(json, "secondary", ok);
    const std::string* accentValue = codable::requireString(json, "accent", ok);
    const std::string* eyeValue = codable::requireString(json, "eye", ok);
    if (!ok) return std::nullopt;
    auto styleCase = StyleFromRaw(*styleValue);
    if (!styleCase) return std::nullopt;
    spec.id = *idValue;
    spec.name = *nameValue;
    spec.style = *styleCase;
    spec.main = *mainValue;
    spec.secondary = *secondaryValue;
    spec.accent = *accentValue;
    spec.eye = *eyeValue;
    spec.eye2 = codable::optionalString(json, "eye2", ok);
    if (const Json* shapeJson = json.find("shape"); shapeJson && !shapeJson->isNull()) {
        auto shape = Shape::decode(*shapeJson);
        if (!shape) return std::nullopt;
        spec.shape = *shape;
    }
    spec.seatedForm=codable::optionalString(json,"seatedForm",ok);
    spec.faceStyle=codable::optionalString(json,"faceStyle",ok);
    spec.innerEar=codable::optionalString(json,"innerEar",ok);
    spec.nose=codable::optionalString(json,"nose",ok);
    if((spec.seatedForm && *spec.seatedForm!="xiaoheiHuman") || (spec.faceStyle && *spec.faceStyle!="minimal")) return std::nullopt;
    spec.tricolor = codable::optionalBool(json, "tricolor", ok);
    spec.whiteFace = codable::optionalBool(json, "whiteFace", ok);
    spec.whiteLegs = codable::optionalBool(json, "whiteLegs", ok);
    if (!ok) return std::nullopt;
    return spec;
}

// MARK: - Library

struct PetLibraryError {
    enum class Kind { validationFailed, reservedBuiltInID, cannotDeleteBuiltIn, ioError };
    Kind kind = Kind::ioError;
    /// validationFailed 的错误列表
    std::vector<std::string> errors;
    /// reservedBuiltInID / cannotDeleteBuiltIn 的 id，ioError 的细节
    std::string detail;

    static PetLibraryError validationFailed(std::vector<std::string> errors) {
        return {Kind::validationFailed, std::move(errors), {}};
    }
    static PetLibraryError reservedBuiltInID(std::string id) { return {Kind::reservedBuiltInID, {}, std::move(id)}; }
    static PetLibraryError cannotDeleteBuiltIn(std::string id) {
        return {Kind::cannotDeleteBuiltIn, {}, std::move(id)};
    }
    static PetLibraryError ioError(std::string detail) { return {Kind::ioError, {}, std::move(detail)}; }

    std::string errorDescription() const {
        switch (kind) {
            case Kind::validationFailed: {
                std::string joined;
                for (size_t i = 0; i < errors.size(); ++i) {
                    if (i > 0) joined += "；";
                    joined += errors[i];
                }
                return "猫咪配置不合法：" + joined;
            }
            case Kind::reservedBuiltInID: return "id '" + detail + "' 是内置猫咪保留 ID，请换一个自定义 id";
            case Kind::cannotDeleteBuiltIn: return "'" + detail + "' 是内置猫咪，不能删除";
            case Kind::ioError: return "读写自定义猫咪文件失败：" + detail;
        }
        return detail;
    }
};

/// Swift 的 `throws -> T`：成功时 value 有值，失败时 error 有值
template <typename T>
struct PetLibraryResult {
    std::optional<T> value;
    std::optional<PetLibraryError> error;

    explicit operator bool() const { return !error.has_value(); }
    static PetLibraryResult success(T v) { return {std::move(v), std::nullopt}; }
    static PetLibraryResult failure(PetLibraryError e) { return {std::nullopt, std::move(e)}; }
};

/// 可选的猫：内置的 4 只经典猫（不走 PetSpec，画面和以前逐像素一致）+ 内置新猫 + 外部自定义 JSON 猫。
class PetLibrary {
public:
    using Path = std::filesystem::path;

    /// 一份内置猫 JSON：文件名（只用来排序，和 Swift 按文件名读目录一致）+ 内容
    struct BuiltInText {
        std::string fileName;
        std::string json;
    };

    /// 选中哪只猫（CatSettings.shared.customPetID / coatTheme）的读写口子。默认直接读写 Defaults 的同名键；
    /// CatSettings 装上自己的实现后，PetLibrary 改走它（它那边同时会更新内存里的设置）
    struct Selection {
        /// 当前选的 PetSpec 猫 id（CatSettings.customPetID）；nil = 经典猫
        std::function<std::optional<std::string>()> customPetID;
        /// select(pet)：非 nil 时 coatTheme = pet.style.baseCoat、customPetID = pet.id；nil 时 customPetID = nil
        std::function<void(const PetSpec* pet)> select;
    };

    static PetLibrary& shared() {
        static PetLibrary instance;
        return instance;
    }

    /// 平台在启动时装上数据目录（Windows：%APPDATA%\CoolCat）。要在第一次用 PetLibrary::shared() 之前装
    static void installDataDirectory(Path dir) { dataDirectorySlot() = std::move(dir); }

    static Path dataDirectoryURL() {
        if (auto dir = environment("COOLCAT_DATA_DIR"); dir && !dir->empty()) return Path(*dir);
        return dataDirectorySlot();
    }

    static Path customDirectoryURL() {
        const Path data = dataDirectoryURL();
        if (data.empty()) return {};
        return data / "pets";
    }

    /// 内置猫目录：只认环境变量 COOLCAT_BUILTIN_PETS_DIR（开发时用）；否则用 setBuiltInTexts 交进来的 JSON
    static std::optional<Path> builtInDirectoryURL() {
        if (auto dir = environment("COOLCAT_BUILTIN_PETS_DIR"); dir && !dir->empty()) return Path(*dir);
        return std::nullopt;
    }

    static const std::vector<PetSpec>& builtIns() { return shared().builtInPets(); }

    const std::vector<PetSpec>& builtInPets() const { return builtInPets_; }
    const std::vector<PetSpec>& customPets() const { return customPets_; }

    /// 离屏单猫预览时的临时覆盖（不读写 CatSettings）
    const std::optional<PetSpec>& previewOverride() const { return previewOverride_; }
    void setPreviewOverride(std::optional<PetSpec> spec) {
        previewOverride_ = std::move(spec);
        activeCache_.reset();
    }

    Selection selection = defaultSelection();

    /// 平台交进内置猫的 JSON 文本（Windows：exe 资源里的 Resources/pets/*.json），然后重读内置猫和自定义猫
    void setBuiltInTexts(std::vector<BuiltInText> texts) {
        builtInTexts_ = std::move(texts);
        reloadBuiltInPets();
        reloadCustomPets();
    }

    /// 同上，收 (id, JSON) 对（BuiltInPets.hpp 的 builtInPetJSON() 就是这个形状：id = 文件名去掉 .json）
    void setBuiltInTexts(const std::vector<std::pair<std::string, std::string>>& pets) {
        std::vector<BuiltInText> texts;
        texts.reserve(pets.size());
        for (const auto& [id, json] : pets) texts.push_back(BuiltInText{id + ".json", json});
        setBuiltInTexts(std::move(texts));
    }

    std::vector<PetSpec> all() const {
        std::vector<PetSpec> out = builtInPets_;
        out.insert(out.end(), customPets_.begin(), customPets_.end());
        return out;
    }

    bool isBuiltIn(const std::string& id) const {
        return std::any_of(builtInPets_.begin(), builtInPets_.end(), [&](const PetSpec& p) { return p.id == id; });
    }

    Path customFileURL(const std::string& id) const {
        auto it = customFileURLs_.find(id);
        if (it != customFileURLs_.end()) return it->second;
        return customDirectoryURL() / (id + ".json");
    }

    std::optional<PetSpec> pet(const std::string& id) const {
        for (const auto& p : builtInPets_) {
            if (p.id == id) return p;
        }
        for (const auto& p : customPets_) {
            if (p.id == id) return p;
        }
        return std::nullopt;
    }

    void reloadBuiltInPets() {
        std::vector<PetSpec> loaded;
        if (auto dir = builtInDirectoryURL()) {
            loaded = loadSpecs(*dir).first;
        } else {
            loaded = loadTexts(builtInTexts_);
        }
        std::unordered_map<std::string, size_t> orderIndex;
        for (size_t i = 0; i < defaultBuiltInOrder().size(); ++i) orderIndex[defaultBuiltInOrder()[i]] = i;
        const auto indexOf = [&](const std::string& id) {
            auto it = orderIndex.find(id);
            return it == orderIndex.end() ? static_cast<size_t>(-1) : it->second;
        };
        std::sort(loaded.begin(), loaded.end(), [&](const PetSpec& a, const PetSpec& b) {
            const size_t ia = indexOf(a.id);
            const size_t ib = indexOf(b.id);
            return ia != ib ? ia < ib : a.id < b.id;
        });
        builtInPets_ = std::move(loaded);
        activeCache_.reset();
    }

    void reloadCustomPets() {
        std::unordered_set<std::string> reserved;
        for (const auto& p : builtInPets_) reserved.insert(p.id);
        auto [loaded, fileMap] = loadSpecs(customDirectoryURL(), reserved);
        customPets_ = std::move(loaded);
        customFileURLs_ = std::move(fileMap);
        activeCache_.reset();
    }

    PetLibraryResult<Path> saveCustomPet(const PetSpec& spec) {
        if (isBuiltIn(spec.id)) return PetLibraryResult<Path>::failure(PetLibraryError::reservedBuiltInID(spec.id));
        if (customDirectoryURL().empty()) {
            return PetLibraryResult<Path>::failure(PetLibraryError::ioError("没有数据目录"));
        }
        const Path url = customFileURL(spec.id);
        if (auto error = writeSpec(spec, url)) return PetLibraryResult<Path>::failure(*error);
        reloadCustomPets();
        return PetLibraryResult<Path>::success(url);
    }

    PetLibraryResult<Path> saveBuiltInPet(const PetSpec& spec, const Path& directory) {
        const Path url = directory / (spec.id + ".json");
        if (auto error = writeSpec(spec, url)) return PetLibraryResult<Path>::failure(*error);
        return PetLibraryResult<Path>::success(url);
    }

    PetLibraryResult<bool> deleteCustomPet(const std::string& id) {
        if (isBuiltIn(id)) return PetLibraryResult<bool>::failure(PetLibraryError::cannotDeleteBuiltIn(id));
        if (!PetSpec::isValidID(id)) {
            return PetLibraryResult<bool>::failure(PetLibraryError::validationFailed(
                {"id 长度必须在 1...48 之间，只能包含小写字母、数字、'-'、'_'，且必须以小写字母或数字开头"}));
        }
        reloadCustomPets();
        const Path url = customFileURL(id).lexically_normal();
        if (customDirectoryURL().empty() || url.parent_path() != customDirectoryURL().lexically_normal()) {
            return PetLibraryResult<bool>::failure(PetLibraryError::validationFailed({"非法路径"}));
        }
        std::error_code ec;
        if (!std::filesystem::exists(url, ec)) return PetLibraryResult<bool>::success(false);
        std::filesystem::remove(url, ec);
        if (ec) return PetLibraryResult<bool>::failure(PetLibraryError::ioError(ec.message()));
        reloadCustomPets();
        if (selection.customPetID && selection.customPetID() == id) select(nullptr);
        return PetLibraryResult<bool>::success(true);
    }

    /// 当前选中的 PetSpec 猫；选的是经典猫时为 nil
    std::optional<PetSpec> active() {
        if (previewOverride_) return previewOverride_;
        const auto id = selection.customPetID ? selection.customPetID() : std::nullopt;
        if (!id) return std::nullopt;
        if (activeCache_ && activeCache_->id == *id) return activeCache_;
        activeCache_ = pet(*id);
        return activeCache_;
    }

    /// 切换到某只猫：PetSpec 猫同时把 coatTheme 切到它借用的那只（渲染器靠这个选画法）
    void select(const PetSpec* pet) {
        if (selection.select) selection.select(pet);
    }
    void select(const std::optional<PetSpec>& pet) { select(pet ? &*pet : nullptr); }

    /// 默认的选择读写：直接用 Defaults 里和 macOS 版同名的键
    static Selection defaultSelection() {
        Selection s;
        s.customPetID = [] { return Defaults::standard().string("CoolCat.CustomPetID"); };
        s.select = [](const PetSpec* pet) {
            auto& d = Defaults::standard();
            if (pet) {
                d.setString("CoolCat.CoatTheme", baseCoatRawValue(pet->style));
                d.setString("CoolCat.CustomPetID", pet->id);
            } else {
                d.remove("CoolCat.CustomPetID");
            }
        };
        return s;
    }

    /// 走 CatSettings 的选择读写（在能看到 CatSettings 定义的地方装一次，内存里的设置和 Defaults 一起更新）：
    ///     PetLibrary::shared().selection = PetLibrary::settingsSelection<CatSettings>();
    template <typename Settings>
    static Selection settingsSelection() {
        Selection s;
        s.customPetID = [] { return Settings::shared().customPetID; };
        s.select = [](const PetSpec* pet) {
            auto& settings = Settings::shared();
            if (pet) {
                settings.setCoatTheme(baseCoat(pet->style));
                settings.setCustomPetID(pet->id);
            } else {
                settings.setCustomPetID(std::nullopt);
            }
        };
        return s;
    }

    /// 从目录读 *.json（按文件名排序；解不开、不合法、id 重复的跳过）
    static std::pair<std::vector<PetSpec>, std::unordered_map<std::string, Path>> loadSpecs(
        const Path& dir, std::unordered_set<std::string> reservedIDs = {}) {
        std::vector<PetSpec> loaded;
        std::unordered_map<std::string, Path> fileMap;
        if (dir.empty()) return {loaded, fileMap};
        std::error_code ec;
        std::vector<Path> urls;
        for (std::filesystem::directory_iterator it(dir, ec), end; !ec && it != end; it.increment(ec)) {
            const Path& url = it->path();
            const std::string fileName = url.filename().u8string();
            if (fileName.empty() || fileName[0] == '.') continue;  // .skipsHiddenFiles
            urls.push_back(url);
        }
        if (ec) return {loaded, fileMap};
        std::sort(urls.begin(), urls.end(),
                  [](const Path& a, const Path& b) { return a.filename().u8string() < b.filename().u8string(); });
        std::unordered_set<std::string> seenIDs = std::move(reservedIDs);
        for (const Path& url : urls) {
            std::string ext = url.extension().u8string();
            std::transform(ext.begin(), ext.end(), ext.begin(),
                           [](char c) { return c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c; });
            if (ext != ".json") continue;
            auto text = readFile(url);
            if (!text) continue;
            auto spec = decodeValid(*text);
            if (!spec || seenIDs.count(spec->id)) continue;
            seenIDs.insert(spec->id);
            fileMap[spec->id] = url;
            loaded.push_back(std::move(*spec));
        }
        return {loaded, fileMap};
    }

private:
    std::vector<PetSpec> builtInPets_;
    std::vector<PetSpec> customPets_;
    std::unordered_map<std::string, Path> customFileURLs_;
    std::vector<BuiltInText> builtInTexts_;
    std::optional<PetSpec> previewOverride_;
    std::optional<PetSpec> activeCache_;

    PetLibrary() {
        reloadBuiltInPets();
        reloadCustomPets();
    }
    PetLibrary(const PetLibrary&) = delete;
    PetLibrary& operator=(const PetLibrary&) = delete;

    /// 保持既有 10 只内置猫在设置页与展示图里的顺序；新增内置猫按 id 排在后面
    static const std::vector<std::string>& defaultBuiltInOrder() {
        static const std::vector<std::string> order = {
            "orange-tabby", "dragon-li", "tuxedo", "calico", "british-blue",
            "scottish-fold", "ragdoll", "white", "golden", "devon-rex",
        };
        return order;
    }

    static Path& dataDirectorySlot() {
        static Path dir;
        return dir;
    }

    static std::optional<std::string> environment(const char* name) {
#if defined(_MSC_VER)
        char* value = nullptr;
        size_t length = 0;
        if (_dupenv_s(&value, &length, name) != 0 || value == nullptr) return std::nullopt;
        std::string out(value);
        std::free(value);
        return out;
#else
        const char* value = std::getenv(name);
        if (!value) return std::nullopt;
        return std::string(value);
#endif
    }

    static std::optional<std::string> readFile(const Path& url) {
        std::ifstream in(url, std::ios::binary);
        if (!in) return std::nullopt;
        std::ostringstream buffer;
        buffer << in.rdbuf();
        if (in.bad()) return std::nullopt;
        return buffer.str();
    }

    static std::optional<PetSpec> decodeValid(const std::string& text) {
        auto json = Json::parse(text);
        if (!json) return std::nullopt;
        auto spec = PetSpec::decode(*json);
        if (!spec || !spec->validate().empty()) return std::nullopt;
        return spec;
    }

    static std::vector<PetSpec> loadTexts(std::vector<BuiltInText> texts) {
        std::sort(texts.begin(), texts.end(),
                  [](const BuiltInText& a, const BuiltInText& b) { return a.fileName < b.fileName; });
        std::vector<PetSpec> loaded;
        std::unordered_set<std::string> seenIDs;
        for (const auto& text : texts) {
            auto spec = decodeValid(text.json);
            if (!spec || seenIDs.count(spec->id)) continue;
            seenIDs.insert(spec->id);
            loaded.push_back(std::move(*spec));
        }
        return loaded;
    }

    /// 校验 → 规范化 → 漂亮打印 + 键排序 + 结尾换行（和 Swift 版写出来的文件逐字节一样）→ 先写临时文件再换过去
    static std::optional<PetLibraryError> writeSpec(const PetSpec& spec, const Path& url) {
        const auto errors = spec.validate();
        if (!errors.empty()) return PetLibraryError::validationFailed(errors);
        const PetSpec normalized = spec.normalizedForStorage();
        JsonWriteOptions options;
        options.prettyPrinted = true;
        options.sortedKeys = true;
        auto text = normalized.encode().dump(options);
        if (!text) return PetLibraryError::ioError("编码失败");
        text->push_back('\n');
        std::error_code ec;
        std::filesystem::create_directories(url.parent_path(), ec);
        if (ec) return PetLibraryError::ioError(ec.message());
        Path temp = url;
        temp += ".tmp";
        {
            std::ofstream out(temp, std::ios::binary | std::ios::trunc);
            if (!out) return PetLibraryError::ioError("无法写入 " + temp.u8string());
            out.write(text->data(), static_cast<std::streamsize>(text->size()));
            if (!out) return PetLibraryError::ioError("无法写入 " + temp.u8string());
        }
        std::filesystem::rename(temp, url, ec);
        if (ec) {
            std::filesystem::remove(temp, ec);
            return PetLibraryError::ioError("无法写入 " + url.u8string());
        }
        return std::nullopt;
    }
};

}  // namespace coolcat
