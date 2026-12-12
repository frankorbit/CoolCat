#pragma once
// 小巧的 JSON：值类型（null / bool / 数字 / 字符串 / 数组 / 对象，对象的键保留插入顺序）、解析、序列化。
// 目标是和 macOS 版 Foundation 的 JSONEncoder / JSONDecoder 收发同样的字节：
//   · 序列化默认紧凑无空格；字符串转义 `"`、`\`、控制字符，`/` 写成 `\/`（JSONEncoder 默认就这样）；
//     非 ASCII 原样输出 UTF-8
//   · 浮点数照 Swift 的 Double.description（最短可往返的十进制，2^53 以上或 1e-4 以下用 1e+16 / 1e-05 这种写法），
//     再去掉结尾的 ".0"（JSONEncoder 把 120.0 写成 120）；NaN / 无穷大序列化失败，和 JSONEncoder 抛错一致
//   · 注意：macOS 上 JSONEncoder 紧凑输出时对象键的顺序是按哈希打乱的（每个进程都不一样），
//     所以两边只能保证「同一份数据」，键顺序不可能逐字节一致；这里按插入顺序（= Codable 的 CodingKeys 顺序）输出，
//     WriteOptions.sortedKeys 时和 JSONEncoder 的 .sortedKeys 逐字节一致
//   · 解析按 RFC 8259：UTF-8 校验、\u 转义（含代理对，落单的代理视为非法）、嵌套深度上限、尾随垃圾报错；
//     和 JSONDecoder 一样宽松的两处：非空数组 / 对象最后多一个逗号也认，对象里重复的键取第一个
// 不用第三方库。浮点数的读写一律走 classic locale，不受系统区域设置（小数点是逗号之类）影响。
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <clocale>
#include <cstdio>
#include <cstdlib>
#include <limits>
#include <locale>
#include <optional>
#include <sstream>
#include <string>
#include <string_view>
#include <type_traits>
#include <utility>
#include <vector>

namespace coolcat {

// MARK: - UTF-8

/// 把一个码点编码成 UTF-8 追加到 out（码点不合法时写 U+FFFD）
inline void utf8Append(std::string& out, uint32_t cp) {
    if (cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) cp = 0xFFFD;
    if (cp < 0x80) {
        out.push_back(static_cast<char>(cp));
    } else if (cp < 0x800) {
        out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
        out.push_back(static_cast<char>(0xF0 | (cp >> 18)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
}

/// 从 s[i] 开始解一个 UTF-8 码点，成功时把 i 挪到下一个码点；
/// 不合法（截断、过长编码、代理区、超出 U+10FFFF）返回 false，i 不动
inline bool utf8Next(std::string_view s, size_t& i, uint32_t& cp) {
    if (i >= s.size()) return false;
    const auto byte = [&](size_t k) { return static_cast<unsigned char>(s[k]); };
    const unsigned char b0 = byte(i);
    if (b0 < 0x80) {
        cp = b0;
        i += 1;
        return true;
    }
    size_t len = 0;
    uint32_t minValue = 0;
    if ((b0 & 0xE0) == 0xC0) {
        len = 2;
        cp = b0 & 0x1F;
        minValue = 0x80;
    } else if ((b0 & 0xF0) == 0xE0) {
        len = 3;
        cp = b0 & 0x0F;
        minValue = 0x800;
    } else if ((b0 & 0xF8) == 0xF0) {
        len = 4;
        cp = b0 & 0x07;
        minValue = 0x10000;
    } else {
        return false;
    }
    if (i + len > s.size()) return false;
    for (size_t k = 1; k < len; ++k) {
        const unsigned char b = byte(i + k);
        if ((b & 0xC0) != 0x80) return false;
        cp = (cp << 6) | (b & 0x3F);
    }
    if (cp < minValue || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) return false;
    i += len;
    return true;
}

/// 拆成码点（不合法的字节当 U+FFFD，跳过一个字节）
inline std::vector<uint32_t> utf8CodePoints(std::string_view s) {
    std::vector<uint32_t> out;
    out.reserve(s.size());
    size_t i = 0;
    while (i < s.size()) {
        uint32_t cp = 0;
        if (utf8Next(s, i, cp)) {
            out.push_back(cp);
        } else {
            out.push_back(0xFFFD);
            ++i;
        }
    }
    return out;
}

inline std::string utf8FromCodePoints(const std::vector<uint32_t>& cps) {
    std::string out;
    out.reserve(cps.size());
    for (uint32_t cp : cps) utf8Append(out, cp);
    return out;
}

// MARK: - Foundation CharacterSet

/// 对应 Foundation 的几个 CharacterSet（区间表是从 macOS 上的 Foundation 逐码点导出来的）
namespace charset {

struct ScalarRange {
    uint32_t lo;
    uint32_t hi;
};

template <size_t N>
inline bool inRanges(const ScalarRange (&table)[N], uint32_t cp) {
    for (const auto& r : table) {
        if (cp < r.lo) return false;
        if (cp <= r.hi) return true;
    }
    return false;
}

/// CharacterSet.controlCharacters（Unicode Cc + Cf，注意 U+200D 零宽连字也在里面）
inline bool isControl(uint32_t cp) {
    static const ScalarRange table[] = {
        {0x0, 0x1F},       {0x7F, 0x9F},       {0xAD, 0xAD},       {0x600, 0x605},     {0x61C, 0x61C},
        {0x6DD, 0x6DD},    {0x70F, 0x70F},     {0x890, 0x891},     {0x8E2, 0x8E2},     {0x180E, 0x180E},
        {0x200B, 0x200F},  {0x202A, 0x202E},   {0x2060, 0x2064},   {0x2066, 0x206F},   {0xFEFF, 0xFEFF},
        {0xFFF9, 0xFFFB},  {0x110BD, 0x110BD}, {0x110CD, 0x110CD}, {0x13430, 0x1343F}, {0x1BCA0, 0x1BCA3},
        {0x1D173, 0x1D17A}, {0xE0001, 0xE0001}, {0xE0020, 0xE007F},
    };
    return inRanges(table, cp);
}

/// CharacterSet.whitespaces（Zs + 制表符，Foundation 里还带着 U+200B）
inline bool isWhitespace(uint32_t cp) {
    static const ScalarRange table[] = {
        {0x9, 0x9},       {0x20, 0x20},     {0xA0, 0xA0},     {0x1680, 0x1680},
        {0x2000, 0x200B}, {0x202F, 0x202F}, {0x205F, 0x205F}, {0x3000, 0x3000},
    };
    return inRanges(table, cp);
}

/// CharacterSet.whitespacesAndNewlines
inline bool isWhitespaceOrNewline(uint32_t cp) {
    static const ScalarRange table[] = {
        {0x9, 0xD},       {0x20, 0x20},     {0x85, 0x85},     {0xA0, 0xA0},     {0x1680, 0x1680},
        {0x2000, 0x200B}, {0x2028, 0x2029}, {0x202F, 0x202F}, {0x205F, 0x205F}, {0x3000, 0x3000},
    };
    return inRanges(table, cp);
}

/// String.trimmingCharacters(in:)：去掉首尾属于集合的码点
template <typename Pred>
inline std::string trimming(std::string_view s, Pred inSet) {
    const std::vector<uint32_t> cps = utf8CodePoints(s);
    size_t lo = 0;
    size_t hi = cps.size();
    while (lo < hi && inSet(cps[lo])) ++lo;
    while (hi > lo && inSet(cps[hi - 1])) --hi;
    return utf8FromCodePoints(std::vector<uint32_t>(cps.begin() + static_cast<std::ptrdiff_t>(lo),
                                                    cps.begin() + static_cast<std::ptrdiff_t>(hi)));
}

inline std::string trimmingWhitespaces(std::string_view s) { return trimming(s, isWhitespace); }
inline std::string trimmingWhitespacesAndNewlines(std::string_view s) { return trimming(s, isWhitespaceOrNewline); }

}  // namespace charset

// MARK: - 数字格式

namespace jsondetail {

/// 按 classic 格式（小数点是 '.'）读一个浮点数：strtod 跟着 C 区域设置走，先把 '.' 换成当前区域的小数点。
/// 下溢（非常小的数、次正规数）照常返回，上溢到无穷大返回 nullopt
inline std::optional<double> parseClassicDouble(const std::string& text) {
    std::string local = text;
    const char* point = std::localeconv()->decimal_point;
    if (point && point[0] && !(point[0] == '.' && point[1] == 0)) {
        const size_t dot = local.find('.');
        if (dot != std::string::npos) local.replace(dot, 1, point);
    }
    char* end = nullptr;
    const double value = std::strtod(local.c_str(), &end);
    if (end != local.c_str() + local.size() || !std::isfinite(value)) return std::nullopt;
    return value;
}

/// 最短能原样读回来的十进制：digits 是有效数字（不带小数点、不带结尾的 0），value = 0.digits × 10^exponent
/// （和 swift_dtoa 的约定一样）。value 必须是有限的非零数
inline void shortestDigits(double value, std::string& digits, int& exponent) {
    const double magnitude = std::fabs(value);
    std::string text;
    for (int precision = 0; precision <= 16; ++precision) {
        std::ostringstream out;
        out.imbue(std::locale::classic());
        out << std::scientific;
        out.precision(precision);
        out << magnitude;
        text = out.str();
        const auto back = parseClassicDouble(text);
        if (back && *back == magnitude) break;
    }
    // text 形如 "d.ddde+XX" / "de-XXX"
    const size_t ePos = text.find_first_of("eE");
    const std::string mantissa = text.substr(0, ePos);
    const int sciExponent = std::stoi(text.substr(ePos + 1));
    digits.clear();
    for (char ch : mantissa) {
        if (ch >= '0' && ch <= '9') digits.push_back(ch);
    }
    while (digits.size() > 1 && digits.back() == '0') digits.pop_back();
    exponent = sciExponent + 1;
}

}  // namespace jsondetail

/// Swift 的 Double.description："1.0"、"0.5"、"120.0"、"1e+16"、"1e-05"、"-0.0"、"inf"、"nan"
inline std::string swiftDoubleDescription(double value) {
    if (std::isnan(value)) return "nan";
    if (std::isinf(value)) return value < 0 ? "-inf" : "inf";
    const std::string sign = std::signbit(value) ? "-" : "";
    if (value == 0) return sign + "0.0";
    std::string digits;
    int exponent = 0;
    jsondetail::shortestDigits(value, digits, exponent);
    const int n = static_cast<int>(digits.size());
    // swift_dtoa：指数 < -3（也就是小于 1e-4）或绝对值超过 2^53 时用科学计数法
    if (exponent < -3 || std::fabs(value) > 9007199254740992.0) {
        std::string out = sign + digits.substr(0, 1);
        if (n > 1) out += "." + digits.substr(1);
        const int sci = exponent - 1;
        char buf[16];
        std::snprintf(buf, sizeof buf, "e%c%02d", sci < 0 ? '-' : '+', sci < 0 ? -sci : sci);
        return out + buf;
    }
    if (exponent <= 0) return sign + "0." + std::string(static_cast<size_t>(-exponent), '0') + digits;
    if (exponent < n) return sign + digits.substr(0, static_cast<size_t>(exponent)) + "." + digits.substr(static_cast<size_t>(exponent));
    return sign + digits + std::string(static_cast<size_t>(exponent - n), '0') + ".0";
}

/// JSONEncoder 写 Double：description 去掉结尾的 ".0"（120.0 → 120，-0.0 → -0）；不是有限数时返回 nullopt
inline std::optional<std::string> swiftJSONNumber(double value) {
    if (!std::isfinite(value)) return std::nullopt;
    std::string text = swiftDoubleDescription(value);
    if (text.size() >= 2 && text.compare(text.size() - 2, 2, ".0") == 0) text.resize(text.size() - 2);
    return text;
}

// MARK: - Json

/// 序列化选项，名字照 JSONEncoder.OutputFormatting
struct JsonWriteOptions {
    /// 两格缩进、"key" : value（和 JSONEncoder .prettyPrinted 一样的排版）
    bool prettyPrinted = false;
    /// 键按字节序排（和 .sortedKeys 一致：这里只出现 ASCII 键）
    bool sortedKeys = false;
    /// `/` 不转义（.withoutEscapingSlashes）；默认和 JSONEncoder 一样写成 `\/`
    bool withoutEscapingSlashes = false;
};

class Json {
public:
    enum class Type { null, boolean, number, string, array, object };
    using Array = std::vector<Json>;
    using Member = std::pair<std::string, Json>;
    /// 对象：保留插入顺序（序列化时按这个顺序写键）
    using Object = std::vector<Member>;

    using WriteOptions = JsonWriteOptions;

    /// 嵌套深度上限：局域网里别人发来的，防止恶意的深嵌套把栈撑爆
    static constexpr int maxDepth = 64;

    Json() = default;
    Json(std::nullptr_t) {}
    Json(bool value) : type_(Type::boolean), bool_(value) {}
    template <typename T, std::enable_if_t<std::is_integral_v<T> && !std::is_same_v<T, bool>, int> = 0>
    Json(T value)
        : type_(Type::number), isInteger_(true), integer_(static_cast<int64_t>(value)),
          number_(static_cast<double>(value)) {}
    template <typename T, std::enable_if_t<std::is_floating_point_v<T>, int> = 0>
    Json(T value) : type_(Type::number), number_(static_cast<double>(value)) {}
    Json(const char* value) : type_(Type::string), string_(value) {}
    Json(std::string value) : type_(Type::string), string_(std::move(value)) {}
    Json(std::string_view value) : type_(Type::string), string_(value) {}
    Json(Array value) : type_(Type::array), array_(std::move(value)) {}
    Json(Object value) : type_(Type::object), object_(std::move(value)) {}

    static Json array() { return Json(Array{}); }
    static Json object() { return Json(Object{}); }

    Type type() const { return type_; }
    bool isNull() const { return type_ == Type::null; }
    bool isBool() const { return type_ == Type::boolean; }
    bool isNumber() const { return type_ == Type::number; }
    bool isString() const { return type_ == Type::string; }
    bool isArray() const { return type_ == Type::array; }
    bool isObject() const { return type_ == Type::object; }

    std::optional<bool> asBool() const {
        return type_ == Type::boolean ? std::optional<bool>(bool_) : std::nullopt;
    }
    std::optional<double> asDouble() const {
        return type_ == Type::number ? std::optional<double>(number_) : std::nullopt;
    }
    /// 整数：和 JSONDecoder 解 Int 一样，7、7.0、1e2 都认，7.5 和超出范围的不认
    std::optional<int64_t> asInt64() const {
        if (type_ != Type::number) return std::nullopt;
        if (isInteger_) return integer_;
        if (!std::isfinite(number_) || std::floor(number_) != number_) return std::nullopt;
        if (number_ < -9223372036854775808.0 || number_ >= 9223372036854775808.0) return std::nullopt;
        return static_cast<int64_t>(number_);
    }
    std::optional<int> asInt() const {
        const auto v = asInt64();
        if (!v || *v < std::numeric_limits<int>::min() || *v > std::numeric_limits<int>::max()) return std::nullopt;
        return static_cast<int>(*v);
    }
    const std::string* asString() const { return type_ == Type::string ? &string_ : nullptr; }
    const Array* asArray() const { return type_ == Type::array ? &array_ : nullptr; }
    const Object* asObject() const { return type_ == Type::object ? &object_ : nullptr; }
    Array* asArray() { return type_ == Type::array ? &array_ : nullptr; }
    Object* asObject() { return type_ == Type::object ? &object_ : nullptr; }

    /// 对象里找键（重复的键取第一个）；不是对象或没有这个键返回 nullptr
    const Json* find(std::string_view key) const {
        if (type_ != Type::object) return nullptr;
        for (const auto& member : object_) {
            if (member.first == key) return &member.second;
        }
        return nullptr;
    }

    /// 对象里设一个键：已有就替换，没有就追加到最后（保持插入顺序）。不是对象时先变成空对象
    Json& set(std::string key, Json value) {
        if (type_ != Type::object) *this = object();
        for (auto& member : object_) {
            if (member.first == key) {
                member.second = std::move(value);
                return *this;
            }
        }
        object_.emplace_back(std::move(key), std::move(value));
        return *this;
    }

    /// 数组追加。不是数组时先变成空数组
    Json& append(Json value) {
        if (type_ != Type::array) *this = array();
        array_.push_back(std::move(value));
        return *this;
    }

    size_t size() const {
        if (type_ == Type::array) return array_.size();
        if (type_ == Type::object) return object_.size();
        return 0;
    }

    friend bool operator==(const Json& a, const Json& b) {
        if (a.type_ != b.type_) return false;
        switch (a.type_) {
            case Type::null: return true;
            case Type::boolean: return a.bool_ == b.bool_;
            case Type::number:
                if (a.isInteger_ && b.isInteger_) return a.integer_ == b.integer_;
                return a.number_ == b.number_;
            case Type::string: return a.string_ == b.string_;
            case Type::array: return a.array_ == b.array_;
            case Type::object: return a.object_ == b.object_;
        }
        return false;
    }
    friend bool operator!=(const Json& a, const Json& b) { return !(a == b); }

    // MARK: 解析

    /// 解析一段 UTF-8 JSON；不合法返回 nullopt，error 里写原因（可选）
    static std::optional<Json> parse(std::string_view text, std::string* error = nullptr) {
        Parser parser{text, 0, {}};
        Json value;
        if (!parser.skipBOM() || !parser.parseValue(value, 0)) {
            if (error) *error = parser.error;
            return std::nullopt;
        }
        parser.skipWhitespace();
        if (parser.pos != text.size()) {
            if (error) *error = "trailing characters at offset " + std::to_string(parser.pos);
            return std::nullopt;
        }
        return value;
    }

    // MARK: 序列化

    /// 序列化；里面有 NaN / 无穷大时返回 nullopt（JSONEncoder 这时也会抛错）
    std::optional<std::string> dump(const WriteOptions& options = {}) const {
        std::string out;
        if (!write(out, options, 0)) return std::nullopt;
        return out;
    }

    /// 把字符串按 JSONEncoder 的规则转义并加上引号，追加到 out
    static void writeString(std::string& out, std::string_view s, bool escapeSlashes = true) {
        static const char* hex = "0123456789abcdef";
        out.push_back('"');
        for (char c : s) {
            const auto ch = static_cast<unsigned char>(c);
            switch (ch) {
                case '"': out += "\\\""; break;
                case '\\': out += "\\\\"; break;
                case '/':
                    if (escapeSlashes) {
                        out += "\\/";
                    } else {
                        out.push_back('/');
                    }
                    break;
                case '\b': out += "\\b"; break;
                case '\f': out += "\\f"; break;
                case '\n': out += "\\n"; break;
                case '\r': out += "\\r"; break;
                case '\t': out += "\\t"; break;
                default:
                    if (ch < 0x20) {
                        out += "\\u00";
                        out.push_back(hex[ch >> 4]);
                        out.push_back(hex[ch & 0xF]);
                    } else {
                        out.push_back(c);
                    }
            }
        }
        out.push_back('"');
    }

private:
    Type type_ = Type::null;
    bool bool_ = false;
    /// 整数（解析到的不带小数点 / 指数、放得进 int64 的数，或者用整数构造的）原样写出，不走浮点格式
    bool isInteger_ = false;
    int64_t integer_ = 0;
    double number_ = 0;
    std::string string_;
    Array array_;
    Object object_;

    static void newline(std::string& out, int depth) {
        out.push_back('\n');
        out.append(static_cast<size_t>(depth) * 2, ' ');
    }

    bool write(std::string& out, const WriteOptions& options, int depth) const {
        switch (type_) {
            case Type::null: out += "null"; return true;
            case Type::boolean: out += bool_ ? "true" : "false"; return true;
            case Type::number: {
                if (isInteger_) {
                    out += std::to_string(integer_);
                    return true;
                }
                const auto text = swiftJSONNumber(number_);
                if (!text) return false;
                out += *text;
                return true;
            }
            case Type::string: writeString(out, string_, !options.withoutEscapingSlashes); return true;
            case Type::array: {
                out.push_back('[');
                if (array_.empty() && options.prettyPrinted) {
                    // JSONEncoder 的空数组：中间空一行
                    out.push_back('\n');
                    newline(out, depth);
                } else {
                    for (size_t i = 0; i < array_.size(); ++i) {
                        if (i > 0) out.push_back(',');
                        if (options.prettyPrinted) newline(out, depth + 1);
                        if (!array_[i].write(out, options, depth + 1)) return false;
                    }
                    if (options.prettyPrinted) newline(out, depth);
                }
                out.push_back(']');
                return true;
            }
            case Type::object: {
                std::vector<const Member*> members;
                members.reserve(object_.size());
                for (const auto& member : object_) members.push_back(&member);
                if (options.sortedKeys) {
                    std::stable_sort(members.begin(), members.end(),
                                     [](const Member* a, const Member* b) { return a->first < b->first; });
                }
                out.push_back('{');
                if (members.empty() && options.prettyPrinted) {
                    out.push_back('\n');
                    newline(out, depth);
                } else {
                    for (size_t i = 0; i < members.size(); ++i) {
                        if (i > 0) out.push_back(',');
                        if (options.prettyPrinted) newline(out, depth + 1);
                        writeString(out, members[i]->first, !options.withoutEscapingSlashes);
                        out += options.prettyPrinted ? " : " : ":";
                        if (!members[i]->second.write(out, options, depth + 1)) return false;
                    }
                    if (options.prettyPrinted) newline(out, depth);
                }
                out.push_back('}');
                return true;
            }
        }
        return false;
    }

    struct Parser {
        std::string_view text;
        size_t pos = 0;
        std::string error;

        bool fail(const std::string& message) {
            if (error.empty()) error = message + " at offset " + std::to_string(pos);
            return false;
        }

        bool skipBOM() {
            if (text.size() >= 3 && static_cast<unsigned char>(text[0]) == 0xEF &&
                static_cast<unsigned char>(text[1]) == 0xBB && static_cast<unsigned char>(text[2]) == 0xBF) {
                pos = 3;
            }
            return true;
        }

        void skipWhitespace() {
            while (pos < text.size()) {
                const char c = text[pos];
                if (c != ' ' && c != '\t' && c != '\n' && c != '\r') break;
                ++pos;
            }
        }

        bool literal(std::string_view word) {
            if (text.substr(pos, word.size()) != word) return fail("invalid literal");
            pos += word.size();
            return true;
        }

        bool parseValue(Json& out, int depth) {
            skipWhitespace();
            if (pos >= text.size()) return fail("unexpected end of input");
            const char c = text[pos];
            switch (c) {
                case 'n':
                    out = Json();
                    return literal("null");
                case 't':
                    out = Json(true);
                    return literal("true");
                case 'f':
                    out = Json(false);
                    return literal("false");
                case '"': {
                    std::string s;
                    if (!parseString(s)) return false;
                    out = Json(std::move(s));
                    return true;
                }
                case '[': return parseArray(out, depth + 1);
                case '{': return parseObject(out, depth + 1);
                default:
                    if (c == '-' || (c >= '0' && c <= '9')) return parseNumber(out);
                    return fail("unexpected character");
            }
        }

        bool parseArray(Json& out, int depth) {
            if (depth > maxDepth) return fail("nesting too deep");
            ++pos;  // [
            Array items;
            skipWhitespace();
            if (pos < text.size() && text[pos] == ']') {
                ++pos;
                out = Json(std::move(items));
                return true;
            }
            while (true) {
                Json item;
                if (!parseValue(item, depth)) return false;
                items.push_back(std::move(item));
                skipWhitespace();
                if (pos >= text.size()) return fail("unterminated array");
                if (text[pos] == ',') {
                    ++pos;
                    // JSONDecoder 容忍非空数组最后多一个逗号：[1,2,]
                    skipWhitespace();
                    if (pos < text.size() && text[pos] == ']') {
                        ++pos;
                        out = Json(std::move(items));
                        return true;
                    }
                    continue;
                }
                if (text[pos] == ']') {
                    ++pos;
                    out = Json(std::move(items));
                    return true;
                }
                return fail("expected ',' or ']'");
            }
        }

        bool parseObject(Json& out, int depth) {
            if (depth > maxDepth) return fail("nesting too deep");
            ++pos;  // {
            Object members;
            skipWhitespace();
            if (pos < text.size() && text[pos] == '}') {
                ++pos;
                out = Json(std::move(members));
                return true;
            }
            while (true) {
                skipWhitespace();
                if (pos >= text.size() || text[pos] != '"') return fail("expected object key");
                std::string key;
                if (!parseString(key)) return false;
                skipWhitespace();
                if (pos >= text.size() || text[pos] != ':') return fail("expected ':'");
                ++pos;
                Json value;
                if (!parseValue(value, depth)) return false;
                members.emplace_back(std::move(key), std::move(value));
                skipWhitespace();
                if (pos >= text.size()) return fail("unterminated object");
                if (text[pos] == ',') {
                    ++pos;
                    // 同上：非空对象最后多一个逗号也认 {"a":1,}
                    skipWhitespace();
                    if (pos < text.size() && text[pos] == '}') {
                        ++pos;
                        out = Json(std::move(members));
                        return true;
                    }
                    continue;
                }
                if (text[pos] == '}') {
                    ++pos;
                    out = Json(std::move(members));
                    return true;
                }
                return fail("expected ',' or '}'");
            }
        }

        bool hex4(uint32_t& value) {
            if (pos + 4 > text.size()) return fail("truncated \\u escape");
            value = 0;
            for (int k = 0; k < 4; ++k) {
                const char h = text[pos + static_cast<size_t>(k)];
                value <<= 4;
                if (h >= '0' && h <= '9') {
                    value |= static_cast<uint32_t>(h - '0');
                } else if (h >= 'a' && h <= 'f') {
                    value |= static_cast<uint32_t>(h - 'a' + 10);
                } else if (h >= 'A' && h <= 'F') {
                    value |= static_cast<uint32_t>(h - 'A' + 10);
                } else {
                    return fail("invalid \\u escape");
                }
            }
            pos += 4;
            return true;
        }

        bool parseString(std::string& out) {
            ++pos;  // "
            while (true) {
                if (pos >= text.size()) return fail("unterminated string");
                const auto ch = static_cast<unsigned char>(text[pos]);
                if (ch == '"') {
                    ++pos;
                    return true;
                }
                if (ch < 0x20) return fail("unescaped control character in string");
                if (ch == '\\') {
                    ++pos;
                    if (pos >= text.size()) return fail("unterminated escape");
                    const char e = text[pos++];
                    switch (e) {
                        case '"': out.push_back('"'); break;
                        case '\\': out.push_back('\\'); break;
                        case '/': out.push_back('/'); break;
                        case 'b': out.push_back('\b'); break;
                        case 'f': out.push_back('\f'); break;
                        case 'n': out.push_back('\n'); break;
                        case 'r': out.push_back('\r'); break;
                        case 't': out.push_back('\t'); break;
                        case 'u': {
                            uint32_t cp = 0;
                            if (!hex4(cp)) return false;
                            if (cp >= 0xD800 && cp <= 0xDBFF) {
                                // 高代理：后面必须紧跟一个 \u 低代理
                                if (pos + 2 > text.size() || text[pos] != '\\' || text[pos + 1] != 'u') {
                                    return fail("unpaired surrogate");
                                }
                                pos += 2;
                                uint32_t low = 0;
                                if (!hex4(low)) return false;
                                if (low < 0xDC00 || low > 0xDFFF) return fail("unpaired surrogate");
                                cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00);
                            } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
                                return fail("unpaired surrogate");
                            }
                            utf8Append(out, cp);
                            break;
                        }
                        default: return fail("invalid escape");
                    }
                    continue;
                }
                if (ch < 0x80) {
                    out.push_back(static_cast<char>(ch));
                    ++pos;
                    continue;
                }
                // 非 ASCII：校验一个完整的 UTF-8 码点，原样拷过去
                const size_t start = pos;
                uint32_t cp = 0;
                if (!utf8Next(text, pos, cp)) return fail("invalid UTF-8");
                out.append(text.data() + start, pos - start);
            }
        }

        bool parseNumber(Json& out) {
            const size_t start = pos;
            bool integral = true;
            if (text[pos] == '-') ++pos;
            if (pos >= text.size()) return fail("invalid number");
            if (text[pos] == '0') {
                ++pos;
            } else if (text[pos] >= '1' && text[pos] <= '9') {
                while (pos < text.size() && text[pos] >= '0' && text[pos] <= '9') ++pos;
            } else {
                return fail("invalid number");
            }
            if (pos < text.size() && text[pos] == '.') {
                integral = false;
                ++pos;
                if (pos >= text.size() || text[pos] < '0' || text[pos] > '9') return fail("invalid number");
                while (pos < text.size() && text[pos] >= '0' && text[pos] <= '9') ++pos;
            }
            if (pos < text.size() && (text[pos] == 'e' || text[pos] == 'E')) {
                integral = false;
                ++pos;
                if (pos < text.size() && (text[pos] == '+' || text[pos] == '-')) ++pos;
                if (pos >= text.size() || text[pos] < '0' || text[pos] > '9') return fail("invalid number");
                while (pos < text.size() && text[pos] >= '0' && text[pos] <= '9') ++pos;
            }
            const std::string literalText(text.substr(start, pos - start));
            const size_t digitCount = literalText.size() - (literalText[0] == '-' ? 1 : 0);
            // "-0" 按 Double 的 -0.0 存（JSONDecoder 解 Double 是 -0.0，再编码写成 -0）
            const bool negativeZero = integral && literalText[0] == '-' && literalText.find_first_not_of("-0") == std::string::npos;
            if (integral && digitCount <= 18 && !negativeZero) {
                // 18 位以内一定放得进 int64；更长的走下面的浮点（和 JSONDecoder 一样，解 Int 时要求是整数值）
                int64_t value = 0;
                size_t k = literalText[0] == '-' ? 1 : 0;
                for (; k < literalText.size(); ++k) value = value * 10 + (literalText[k] - '0');
                if (literalText[0] == '-') value = -value;
                out = Json(value);
                return true;
            }
            const auto value = jsondetail::parseClassicDouble(literalText);
            if (!value) return fail("number out of range");
            out = Json(*value);
            return true;
        }
    };
};

}  // namespace coolcat
