#pragma once
// Sources/ClaudeBridge.swift 里和平台无关的部分（数据类型在 ClaudeTypes.hpp）：
//   · ClaudeHookRelay：hook 进程读 stdin 的 JSON → 挑出无隐私的字段 → 交给平台发给常驻的小猫（macOS 是
//     DistributedNotification，Windows 是 WM_COPYDATA，见 win/ClaudeRelayWin.hpp）；AGY 的 stdout 回复
//   · ClaudeActivityTracker：按会话维护阶段、聚合成小猫的状态和气泡里的逐行明细（和 Swift 行为一致，时间由调用方传入）
//   · HookInstallState / AgentHookInstaller：把 CoolCat 的 hook 写进（或移出）各助手的 hook 配置文件
//     （~/.claude/settings.json、~/.codex/hooks.json、~/.gemini/config/hooks.json），同一份输入写出同样的字节
// 平台差异都走 AgentHookInstaller::platform() 里的口子：主目录（Windows：%USERPROFILE%）、可执行文件路径、
// hook 命令的写法（macOS 是 sh 脚本；Windows 直接调 exe，见 HookCommandStyle）。
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <initializer_list>
#include <locale>
#include <map>
#include <optional>
#include <sstream>
#include <string>
#include <system_error>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>
#include "ClaudeTypes.hpp"
#include "Json.hpp"
#include "Platform.hpp"

namespace coolcat {

namespace claudebridge_detail {

/// Windows 上路径分隔符也认反斜杠
#if defined(_WIN32)
constexpr bool kBackslashIsPathSeparator = true;
#else
constexpr bool kBackslashIsPathSeparator = false;
#endif

inline bool isSeparator(char c, bool backslash) { return c == '/' || (backslash && c == '\\'); }

/// NSString.lastPathComponent：去掉结尾的分隔符后取最后一段；"/" 还是 "/"，空串还是空串
inline std::string lastPathComponent(const std::string& path, bool backslash = kBackslashIsPathSeparator) {
    if (path.empty()) return path;
    size_t end = path.size();
    while (end > 1 && isSeparator(path[end - 1], backslash)) --end;
    if (end == 1 && isSeparator(path[0], backslash)) return path.substr(0, 1);
    size_t start = end;
    while (start > 0 && !isSeparator(path[start - 1], backslash)) --start;
    return path.substr(start, end - start);
}

/// String.localizedCaseInsensitiveContains（只做 ASCII 大小写折叠：这里比的都是英文文案）
inline bool caseInsensitiveContains(const std::string& haystack, const std::string& needle) {
    auto lower = [](std::string s) {
        for (char& c : s) {
            if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
        }
        return s;
    };
    return lower(haystack).find(lower(needle)) != std::string::npos;
}

inline bool contains(const std::string& haystack, const std::string& needle) {
    return haystack.find(needle) != std::string::npos;
}

/// `x as? String`
inline std::optional<std::string> asString(const Json* value) {
    if (!value || !value->isString()) return std::nullopt;
    return *value->asString();
}

/// `x as? [[String: Any]]`：数组且每个元素都是对象（空数组也算）
inline bool isArrayOfObjects(const Json* value) {
    if (!value || !value->isArray()) return false;
    for (const Json& item : *value->asArray()) {
        if (!item.isObject()) return false;
    }
    return true;
}

/// `x as? Bool`：JSON 布尔，或者正好是 0 / 1 的数字（NSNumber 桥接成 Bool 的规则）
inline std::optional<bool> asBool(const Json* value) {
    if (!value) return std::nullopt;
    if (value->isBool()) return value->asBool();
    if (value->isNumber()) {
        const double v = *value->asDouble();
        if (v == 0) return false;
        if (v == 1) return true;
    }
    return std::nullopt;
}

/// 字典删键（Swift 的 dict[key] = nil）
inline void erase(Json& object, const std::string& key) {
    if (Json::Object* members = object.asObject()) {
        members->erase(std::remove_if(members->begin(), members->end(),
                                      [&](const Json::Member& m) { return m.first == key; }),
                       members->end());
    }
}

/// [[String: Any]] → 逐个对象
inline std::vector<Json> objects(const Json* value) {
    if (!isArrayOfObjects(value)) return {};
    return *value->asArray();
}

// MARK: JSONSerialization 的写法

/// hook 配置文件是 JSONSerialization.data(withJSONObject:options:[.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
/// 写的，和 JSONEncoder（Json.hpp）有两处不一样：
///   · 小数照 "%.17g"（0.1 写成 0.10000000000000001），整数照原样
///   · .sortedKeys 按 localizedStandardCompare 排（Finder 的排法：不分大小写、数字按数值，"enabled" 排在 "PostToolUse" 前面）
/// 这里照着 ICU 根排序规则近似：标点符号 < 数字（按数值）< 字母（先不分大小写，再小写在前）< 其他文字（按码点）。
/// 配置文件里的键都是英文标识符，这一段和 macOS 逐字节一样；带重音、非拉丁文字的键排序可能和 macOS 有出入
namespace foundation {

struct KeyElement {
    /// 0 标点符号 1 数字 2 拉丁字母 3 其他文字
    int group = 0;
    /// 主权重：标点在表里的位置 / 字母的小写 / 其他文字的码点
    uint32_t primary = 0;
    /// 数字：去掉前导 0 的数字串
    std::string digits;
    /// 次权重：带重音（1）
    int accent = 0;
    /// 三级权重：大写（1）
    int upper = 0;
};

inline int punctuationRank(uint32_t cp) {
    static const std::string order = " \t\n\r_-,;:!?.'\"()[]{}@*/\\&#%`^+<=>|~$";
    const size_t at = cp < 0x80 ? order.find(static_cast<char>(cp)) : std::string::npos;
    return at == std::string::npos ? -1 : static_cast<int>(at);
}

/// Latin-1 带重音的字母 → 基本字母（小写），不是的返回 0
inline char latinBase(uint32_t cp, bool& upper) {
    static const char* table =
        "aaaaaaaceeeeiiiidnooooo_ouuuuyts"   // U+00C0..U+00DF（大写；_ = ×，ß 当 s）
        "aaaaaaaceeeeiiiidnooooo_ouuuuyty";  // U+00E0..U+00FF（小写；_ = ÷）
    if (cp < 0xC0 || cp > 0xFF) return 0;
    const char base = table[cp - 0xC0];
    if (base == '_') return 0;
    upper = cp < 0xE0 && cp != 0xDF;
    return base;
}

inline std::vector<KeyElement> keyElements(const std::string& key) {
    std::vector<KeyElement> out;
    const std::vector<uint32_t> cps = utf8CodePoints(key);
    for (size_t i = 0; i < cps.size(); ++i) {
        const uint32_t cp = cps[i];
        KeyElement e;
        if (cp >= '0' && cp <= '9') {
            e.group = 1;
            size_t j = i;
            while (j < cps.size() && cps[j] >= '0' && cps[j] <= '9') e.digits.push_back(static_cast<char>(cps[j++]));
            const size_t nonZero = e.digits.find_first_not_of('0');
            e.digits = nonZero == std::string::npos ? "0" : e.digits.substr(nonZero);
            i = j - 1;
        } else if ((cp >= 'a' && cp <= 'z') || (cp >= 'A' && cp <= 'Z')) {
            e.group = 2;
            e.primary = cp | 0x20;
            e.upper = cp <= 'Z' ? 1 : 0;
        } else if (bool upper = false; const char base = latinBase(cp, upper)) {
            e.group = 2;
            e.primary = static_cast<uint32_t>(base);
            e.accent = 1;
            e.upper = upper ? 1 : 0;
        } else if (const int rank = punctuationRank(cp); rank >= 0) {
            e.group = 0;
            e.primary = static_cast<uint32_t>(rank);
        } else {
            e.group = 3;
            e.primary = cp;
        }
        out.push_back(e);
    }
    return out;
}

/// localizedStandardCompare(a, b) == .orderedAscending 的近似
inline bool keyLess(const std::string& a, const std::string& b) {
    const std::vector<KeyElement> x = keyElements(a);
    const std::vector<KeyElement> y = keyElements(b);
    const size_t n = std::min(x.size(), y.size());
    // 一级：分组、主权重、数字按数值
    for (size_t i = 0; i < n; ++i) {
        if (x[i].group != y[i].group) return x[i].group < y[i].group;
        if (x[i].group == 1) {
            if (x[i].digits.size() != y[i].digits.size()) return x[i].digits.size() < y[i].digits.size();
            if (x[i].digits != y[i].digits) return x[i].digits < y[i].digits;
        } else if (x[i].primary != y[i].primary) {
            return x[i].primary < y[i].primary;
        }
    }
    if (x.size() != y.size()) return x.size() < y.size();
    // 二级：重音；三级：大小写（小写在前）
    for (size_t i = 0; i < n; ++i) {
        if (x[i].accent != y[i].accent) return x[i].accent < y[i].accent;
    }
    for (size_t i = 0; i < n; ++i) {
        if (x[i].upper != y[i].upper) return x[i].upper < y[i].upper;
    }
    return a < b;
}

/// NSNumber 的写法：整数原样，小数 "%.17g"（不受区域设置影响）
inline std::string number(const Json& value) {
    const double v = *value.asDouble();
    if (const std::optional<int64_t> i = value.asInt64(); i && std::fabs(v) < 1e17) return std::to_string(*i);
    std::ostringstream out;
    out.imbue(std::locale::classic());
    out.precision(17);
    out << v;
    return out.str();
}

inline void newline(std::string& out, int depth) {
    out.push_back('\n');
    out.append(static_cast<size_t>(depth) * 2, ' ');
}

/// [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]；NaN / 无穷大返回 false
inline bool write(std::string& out, const Json& value, int depth) {
    switch (value.type()) {
        case Json::Type::null: out += "null"; return true;
        case Json::Type::boolean: out += *value.asBool() ? "true" : "false"; return true;
        case Json::Type::number:
            if (!std::isfinite(*value.asDouble())) return false;
            out += number(value);
            return true;
        case Json::Type::string: Json::writeString(out, *value.asString(), false); return true;
        case Json::Type::array: {
            const Json::Array& items = *value.asArray();
            out.push_back('[');
            if (items.empty()) {
                out.push_back('\n');
                newline(out, depth);
            } else {
                for (size_t i = 0; i < items.size(); ++i) {
                    if (i > 0) out.push_back(',');
                    newline(out, depth + 1);
                    if (!write(out, items[i], depth + 1)) return false;
                }
                newline(out, depth);
            }
            out.push_back(']');
            return true;
        }
        case Json::Type::object: {
            std::vector<const Json::Member*> members;
            for (const Json::Member& m : *value.asObject()) members.push_back(&m);
            std::stable_sort(members.begin(), members.end(),
                             [](const Json::Member* a, const Json::Member* b) { return keyLess(a->first, b->first); });
            out.push_back('{');
            if (members.empty()) {
                out.push_back('\n');
                newline(out, depth);
            } else {
                for (size_t i = 0; i < members.size(); ++i) {
                    if (i > 0) out.push_back(',');
                    newline(out, depth + 1);
                    Json::writeString(out, members[i]->first, false);
                    out += " : ";
                    if (!write(out, members[i]->second, depth + 1)) return false;
                }
                newline(out, depth);
            }
            out.push_back('}');
            return true;
        }
    }
    return false;
}

inline std::optional<std::string> serialize(const Json& value) {
    std::string out;
    if (!write(out, value, 0)) return std::nullopt;
    return out;
}

}  // namespace foundation

}  // namespace claudebridge_detail

// MARK: - Hook Relay (runs inside the short-lived `CoolCat --claude-hook` process)

/// Claude Code / Codex / Antigravity hook → 运行中的小猫。
///
/// 每次触发 hook 都会短时启动 `CoolCat --<agent>-hook`，把事件 JSON 写进 stdin。
/// 这里只挑出无隐私的字段（事件名、会话 ID、工具名、项目目录名），交给平台发给常驻的小猫进程后立刻退出
/// （macOS：DistributedNotification；Windows：WM_COPYDATA 给小猫的隐藏窗口）。小猫没运行时没人接收，不影响宿主助手。
///
/// 注意：
/// - Claude UserPromptSubmit 的 stdout 会被注入到对话上下文，不能打印任何东西。
/// - AGY 的 PreToolUse 必须保持 stdout 为空（切勿输出 allow）；其余 AGY 事件返回合法 JSON（如 `{}` 或 `{"decision":""}`）。
struct ClaudeHookRelay {
    /// 发给小猫的一条事件（Swift 的 userInfo: [String: String]）
    using Info = std::map<std::string, std::string>;

    static constexpr const char* notificationName = "ai.today.coolcat.claude-event";
    static constexpr const char* argument = "--claude-hook";
    /// Codex 的 hooks.json 和 Claude Code 同格式，复用同一个中继，只多带一个 agent 字段
    static constexpr const char* codexArgument = "--codex-hook";
    /// Antigravity (AGY) 的 hooks.json 会在 command 后拼上事件名（例如 `--agy-hook PreToolUse`）
    static constexpr const char* agyArgument = "--agy-hook";

    static std::string argumentFor(CodingAgent agent) {
        switch (agent) {
            case CodingAgent::claude: return argument;
            case CodingAgent::codex: return codexArgument;
            case CodingAgent::agy: return agyArgument;
        }
        return argument;
    }

    /// run(agent:explicitEvent:) 的前半段：stdin 里的 JSON → 要广播的字段；没有事件名时 nullopt（不广播）
    static std::optional<Info> parse(const std::string& stdinData, CodingAgent agent,
                                     const std::optional<std::string>& explicitEvent) {
        using namespace claudebridge_detail;
        std::optional<Json> parsed = Json::parse(stdinData);
        const Json* json = parsed && parsed->isObject() ? &*parsed : nullptr;
        auto field = [&](const char* key) -> const Json* { return json ? json->find(key) : nullptr; };

        std::optional<std::string> event = asString(field("hookEventName"));
        if (!event) event = asString(field("hook_event_name"));
        if (!event) event = explicitEvent;
        if (!event) return std::nullopt;

        Info info{{"event", *event}, {"agent", rawValue(agent)}};
        std::optional<std::string> session = asString(field("conversationId"));
        if (!session) session = asString(field("session_id"));
        if (session) info["session"] = *session;

        std::optional<std::string> tool;
        if (const Json* toolCall = field("toolCall"); toolCall && toolCall->isObject()) {
            tool = asString(toolCall->find("name"));
        }
        if (!tool) tool = asString(field("tool_name"));
        if (tool) info["tool"] = *tool;

        const std::optional<std::string> cwd = asString(field("cwd"));
        if (cwd && !cwd->empty()) {
            info["project"] = lastPathComponent(*cwd);
        } else if (const Json* workspaces = field("workspacePaths"); workspaces && workspaces->isArray()) {
            // `as? [String]`：有一个不是字符串就整个不认
            const Json::Array& items = *workspaces->asArray();
            const bool allStrings =
                std::all_of(items.begin(), items.end(), [](const Json& item) { return item.isString(); });
            if (allStrings) {
                for (const Json& item : items) {
                    if (!item.asString()->empty()) {
                        info["project"] = lastPathComponent(*item.asString());
                        break;
                    }
                }
            }
        }
        const std::optional<std::string> reason = asString(field("terminationReason"));
        if (reason && !reason->empty()) info["terminationReason"] = *reason;

        if (const std::optional<std::string> type = asString(field("notification_type"))) {
            info["notificationType"] = *type;
        } else if (const std::optional<std::string> message = asString(field("message"))) {
            // 旧版本没有 notification_type，按文案兜底判断
            if (caseInsensitiveContains(*message, "permission")) {
                info["notificationType"] = "permission_prompt";
            } else if (caseInsensitiveContains(*message, "waiting for your input")) {
                info["notificationType"] = "idle_prompt";
            } else {
                info["notificationType"] = "other";
            }
        }
        return info;
    }

    /// run(agent:explicitEvent:) 的后半段：AGY 要的 stdout（其他助手什么都不打印）
    static std::string reply(CodingAgent agent, const std::optional<std::string>& event,
                             const std::optional<std::string>& explicitEvent) {
        if (agent != CodingAgent::agy) return "";
        const std::string name = event ? *event : (explicitEvent ? *explicitEvent : "");
        if (name == "PreToolUse") return "";
        if (name == "Stop") return "{\"decision\":\"\"}\n";
        return "{}\n";
    }

    /// 整个中继：读 stdin → 发给小猫 → AGY 回 stdout。返回进程退出码（总是 0，hook 失败不能挡住助手）
    static int run(CodingAgent agent, const std::optional<std::string>& explicitEvent,
                   const std::function<std::string()>& readStandardInput, const std::function<void(const Info&)>& post,
                   const std::function<void(const std::string&)>& writeStandardOutput) {
        const std::optional<Info> info = parse(readStandardInput ? readStandardInput() : std::string(), agent,
                                               explicitEvent);
        if (info && post) post(*info);
        const std::optional<std::string> event = info ? std::optional<std::string>(info->at("event")) : std::nullopt;
        const std::string out = reply(agent, event, explicitEvent);
        if (!out.empty() && writeStandardOutput) writeStandardOutput(out);
        return 0;
    }

    /// 发给小猫时的线上格式：紧凑 JSON 对象，值都是字符串（Windows 的 WM_COPYDATA 里就是这段 UTF-8）
    static std::string encode(const Info& info) {
        Json object = Json::object();
        for (const auto& [key, value] : info) object.set(key, value);
        return object.dump().value_or("{}");
    }

    static std::optional<Info> decode(const std::string& text) {
        const std::optional<Json> json = Json::parse(text);
        if (!json || !json->isObject()) return std::nullopt;
        Info info;
        for (const auto& [key, value] : *json->asObject()) {
            if (value.isString()) info[key] = *value.asString();
        }
        return info;
    }
};

// MARK: - Session Tracker (runs inside the cat app)

/// 按 session_id 维护每个 Claude Code 会话的阶段，并聚合成一个 `ClaudeStatus` 和逐会话的 `lines`。
/// 只在主线程使用。
class ClaudeActivityTracker {
public:
    static ClaudeActivityTracker& shared() {
        static ClaudeActivityTracker instance;
        return instance;
    }

    /// 测试里每个剧本要一个干净的跟踪器（Swift 的 init 是 private，测试那边用 sed 放开）
    ClaudeActivityTracker() = default;

    double lastEventTime() const { return lastEventTime_; }

    /// handleEvent(_:)：平台收到中继发来的一条事件（Windows：win/ClaudeRelayWin.hpp 的接收窗口）
    void handleEvent(const ClaudeHookRelay::Info& info, double now = mediaTime()) {
        auto value = [&](const char* key) -> std::optional<std::string> {
            auto it = info.find(key);
            return it == info.end() ? std::nullopt : std::optional<std::string>(it->second);
        };
        const std::optional<std::string> event = value("event");
        if (!event) return;
        const std::optional<std::string> agentRaw = value("agent");
        const CodingAgent agent = agentRaw ? CodingAgentFromRaw(*agentRaw).value_or(CodingAgent::claude)
                                           : CodingAgent::claude;
        apply(*event, value("session").value_or("default"), value("tool"), value("notificationType"), now,
              value("project"), value("terminationReason"), agent);
        noteEventReceived(agent);
    }

    /// 某个助手最近一次真实事件的时间（墙上时间，持久化）：用来判断 hook 是否已经真正跑通
    /// （Codex 新 hook 需要用户在 /hooks 里信任后才会运行，写进文件不代表已生效）
    static std::optional<Date> lastEventDate(CodingAgent agent) {
        return Defaults::standard().number(std::string("CoolCat.LastHookEvent.") + rawValue(agent));
    }

    /// 单独暴露出来便于预览/测试直接喂事件。
    /// - Parameter agent: 不同助手的会话 ID 可能撞车，内部按「助手:会话」区分
    void apply(const std::string& event, const std::string& rawSession, const std::optional<std::string>& tool,
               const std::optional<std::string>& notificationType, double now,
               const std::optional<std::string>& project = std::nullopt,
               const std::optional<std::string>& terminationReason = std::nullopt,
               CodingAgent agent = CodingAgent::claude) {
        lastEventTime_ = now;
        const std::string session = agent == CodingAgent::claude ? rawSession
                                                                  : std::string(rawValue(agent)) + ":" + rawSession;
        if (event == "SessionEnd") {
            sessions_.erase(session);
            return;
        }
        Session state;
        if (auto it = sessions_.find(session); it != sessions_.end()) {
            state = it->second;
        } else {
            state.phase = Phase::idle();
            state.updatedAt = now;
            state.project = project ? *project : displayName(agent);
            state.agent = agent;
        }
        if (project && !project->empty()) state.project = *project;

        const bool isWaiting = state.phase.kind == Phase::Kind::waiting;

        if (event == "SessionStart") {
            // 自动压缩（source=compact）会在一轮中途触发 SessionStart，工作/等待中时忽略
            if (state.phase.kind == Phase::Kind::working || isWaiting) return;
            state.phase = Phase::idle();
        } else if (event == "UserPromptSubmit") {
            state.phase = Phase::working();
            state.promptStartedAt = now;
            state.inFlight.clear();
            state.currentTool.reset();
            state.lastTool.reset();
            state.waitingTool.reset();
        } else if (event == "PreInvocation") {
            if (state.phase.kind != Phase::Kind::working) {
                state.phase = Phase::working();
                state.promptStartedAt = now;
                state.inFlight.clear();
                state.currentTool.reset();
                state.lastTool.reset();
                state.waitingTool.reset();
            }
        } else if (event == "PreToolUse") {
            const std::string name = tool ? *tool : "工具";
            if (name == "ask_question" || name == "AskUserQuestion") {
                state.phase = Phase::waiting(ClaudeWaitKind::input, now);
                state.waitingTool = name;
            } else if (!isWaiting) {
                // 等批准期间其他（子代理的）工具照常计数，但不解除等待
                state.phase = Phase::working();
            }
            if (!state.promptStartedAt) state.promptStartedAt = now;
            state.inFlight[name] += 1;
            state.currentTool = name;
            state.lastTool = ToolMark{name, now};
            state.lastPreTool = name;
        } else if (event == "PostToolUse" || event == "PostToolUseFailure") {
            const std::string name = tool ? *tool : "工具";
            if (auto it = state.inFlight.find(name); it != state.inFlight.end()) {
                if (it->second > 1) {
                    it->second -= 1;
                } else {
                    state.inFlight.erase(it);
                }
            }
            if (state.currentTool == name && state.inFlight.count(name) == 0) {
                // 当前显示的工具结束了，退回到仍在跑的其他工具（如果有）
                state.currentTool = state.inFlight.empty() ? std::nullopt
                                                           : std::optional<std::string>(state.inFlight.begin()->first);
            }
            state.lastTool = ToolMark{name, now};
            if (isWaiting) {
                // 只有被卡住的那个工具结束，才说明权限已批准
                if (!state.waitingTool || *state.waitingTool == name) {
                    state.phase = Phase::working();
                    state.waitingTool.reset();
                }
            } else if (state.phase.kind == Phase::Kind::idle) {
                state.phase = Phase::working();
            }
        } else if (event == "Notification") {
            // 只认这三类；auth_success 等其他通知不该让小猫喊人
            if (notificationType == std::optional<std::string>("permission_prompt")) {
                state.phase = Phase::waiting(ClaudeWaitKind::permission, now);
                state.waitingTool = state.lastPreTool;
            } else if (notificationType == std::optional<std::string>("idle_prompt") ||
                       notificationType == std::optional<std::string>("elicitation_dialog")) {
                state.phase = Phase::waiting(ClaudeWaitKind::input, now);
            } else {
                return;
            }
        } else if (event == "PermissionRequest") {
            // Codex：要你批准某个工具调用（自带工具名，比按"最近一次 PreToolUse"猜更准）
            state.phase = Phase::waiting(ClaudeWaitKind::permission, now);
            state.waitingTool = tool ? tool : state.lastPreTool;
        } else if (event == "Interrupt") {
            // Codex：用户按 Esc 打断，这一轮不会再有 Stop
            resetToIdle(state);
        } else if (event == "Stop") {
            if (terminationReason == std::optional<std::string>("USER_CANCELED")) {
                resetToIdle(state);
            } else {
                state.phase = Phase::done(now);
                state.inFlight.clear();
                state.currentTool.reset();
                state.promptStartedAt.reset();
                state.waitingTool.reset();
            }
        } else {
            return;
        }
        state.assumed = false;  // 真实事件到达，不再是猜测状态
        state.updatedAt = now;
        sessions_[session] = state;
    }

    enum class UserResponse {
        /// 回车 / 1 / 2 / 点击：大概率批准
        approve,
        /// Esc / 3：拒绝或打断
        reject,
        /// 用方向键挑过选项再回车：不知道选了什么
        uncertain,
    };

    /// 用户回应了弹窗（调用方需确保前台是终端/IDE 且没按修饰键）。只作用于最近开始等待的那个会话：
    /// - 批准：权限 → 回到工作态（工具可能要跑很久，不能一直喊）
    /// - 拒绝：Claude 不会再发 Stop，直接回空闲
    /// - 不确定：先回工作态，但标记为猜测，10 分钟没真实事件就收起
    /// - "等回复"被回应：回空闲
    void acknowledgeWaiting(double time, UserResponse response) {
        std::optional<std::pair<std::string, double>> target;
        for (const auto& [id, state] : sessions_) {
            if (state.phase.kind != Phase::Kind::waiting || !(time - state.phase.since > 0.6)) continue;
            if (!target || state.phase.since > target->second) target = std::make_pair(id, state.phase.since);
        }
        if (!target) return;
        auto it = sessions_.find(target->first);
        if (it == sessions_.end() || it->second.phase.kind != Phase::Kind::waiting) return;
        Session state = it->second;
        const ClaudeWaitKind kind = state.phase.wait;
        const double since = state.phase.since;
        if (response == UserResponse::approve && lastNavigationAt_ && *lastNavigationAt_ > since) {
            response = UserResponse::uncertain;
        }
        if (kind == ClaudeWaitKind::permission && response != UserResponse::reject) {
            state.phase = Phase::working();
            state.assumed = (response == UserResponse::uncertain);
        } else {
            resetToIdle(state);
        }
        state.waitingTool.reset();
        state.updatedAt = time;
        sessions_[target->first] = state;
    }

    /// 等待期间用方向键挑过选项：之后的回车只能算"不确定"
    void noteSelectionNavigation(double time) { lastNavigationAt_ = time; }

    /// 终端里按了 Esc：只针对最近活跃的那个工作中会话，3 秒内它没有新事件就判定为被打断。
    void userPressedEscape(double time) {
        const Session* best = nullptr;
        const std::string* bestID = nullptr;
        for (const auto& [id, state] : sessions_) {
            if (state.phase.kind != Phase::Kind::working) continue;
            if (!best || best->updatedAt < state.updatedAt) {
                best = &state;
                bestID = &id;
            }
        }
        escapeProbe_ = bestID ? std::optional<EscapeProbe>(EscapeProbe{*bestID, time}) : std::nullopt;
    }

    bool hasUnacknowledgedWaiting() const {
        return std::any_of(sessions_.begin(), sessions_.end(),
                           [](const auto& entry) { return entry.second.phase.kind == Phase::Kind::waiting; });
    }

    /// 给小猫做动作用的聚合状态：等你 > 干活 > 搞定 > 空闲
    ClaudeStatus status(double now, const std::unordered_set<CodingAgent>& agents = allAgents()) {
        expire(now);
        std::optional<ClaudeWaitKind> waitingKind;
        std::vector<const Session*> working;
        bool anyDone = false;
        for (const auto& [id, state] : sessions_) {
            if (!agents.count(state.agent)) continue;
            switch (state.phase.kind) {
                case Phase::Kind::waiting:
                    if (waitingKind != ClaudeWaitKind::permission) waitingKind = state.phase.wait;
                    break;
                case Phase::Kind::working: working.push_back(&state); break;
                case Phase::Kind::done: anyDone = true; break;
                case Phase::Kind::idle: break;
            }
        }
        if (waitingKind) return ClaudeStatus::waiting(*waitingKind);
        if (!working.empty()) {
            const Session* latest = working.front();
            for (const Session* s : working) {
                if (latest->updatedAt < s->updatedAt) latest = s;
            }
            return ClaudeStatus::working(toolName(*latest, now), static_cast<int>(working.size()));
        }
        return anyDone ? ClaudeStatus::done() : ClaudeStatus::idle();
    }

    /// 给气泡用的逐会话明细：等你的排最前，其次按开始时间
    std::vector<ClaudeSessionLine> lines(double now, const std::unordered_set<CodingAgent>& agents = allAgents()) {
        expire(now);
        struct Entry {
            int order;
            double start;
            ClaudeSessionLine line;
        };
        std::vector<Entry> result;
        for (const auto& [id, state] : sessions_) {
            if (!agents.count(state.agent)) continue;
            switch (state.phase.kind) {
                case Phase::Kind::waiting: {
                    const std::string detail = state.phase.wait == ClaudeWaitKind::permission ? "等你批准" : "等你回复";
                    result.push_back({0, state.phase.since,
                                      ClaudeSessionLine{state.project, detail, ClaudeSessionLine::Kind::waiting,
                                                        std::nullopt, state.agent}});
                    break;
                }
                case Phase::Kind::working: {
                    const double start = state.promptStartedAt ? *state.promptStartedAt : state.updatedAt;
                    const std::string detail = label(toolName(state, now));
                    result.push_back({1, start,
                                      ClaudeSessionLine{state.project, detail, ClaudeSessionLine::Kind::working,
                                                        now - start, state.agent}});
                    break;
                }
                case Phase::Kind::done:
                    result.push_back({2, state.phase.since,
                                      ClaudeSessionLine{state.project, "搞定", ClaudeSessionLine::Kind::done,
                                                        std::nullopt, state.agent}});
                    break;
                case Phase::Kind::idle: break;
            }
        }
        std::stable_sort(result.begin(), result.end(), [](const Entry& a, const Entry& b) {
            return a.order != b.order ? a.order < b.order : a.start < b.start;
        });
        std::vector<ClaudeSessionLine> out;
        out.reserve(result.size());
        for (Entry& e : result) out.push_back(std::move(e.line));
        return out;
    }

    /// 工具名 → 小猫气泡里的中文动作
    static std::string label(const std::optional<std::string>& toolName) {
        if (!toolName) return "思考中";
        const std::string& tool = *toolName;
        auto isAny = [&](std::initializer_list<const char*> names) {
            for (const char* name : names) {
                if (tool == name) return true;
            }
            return false;
        };
        auto hasPrefix = [&](const std::string& prefix) { return tool.compare(0, prefix.size(), prefix) == 0; };
        // String.components(separatedBy:)
        auto components = [&](const std::string& separator) {
            std::vector<std::string> parts;
            size_t start = 0;
            while (true) {
                const size_t found = tool.find(separator, start);
                if (found == std::string::npos) {
                    parts.push_back(tool.substr(start));
                    break;
                }
                parts.push_back(tool.substr(start, found - start));
                start = found + separator.size();
            }
            return parts;
        };
        if (isAny({"Bash", "BashOutput", "KillShell", "KillBash", "shell", "exec_command", "unified_exec",
                   "run_command", "command_status", "send_command_input", "manage_task"})) {
            return "跑命令";
        }
        if (isAny({"Edit", "MultiEdit", "Write", "NotebookEdit", "apply_patch", "edit_file", "write_file",
                   "write_to_file", "replace_file_content", "multi_replace_file_content"})) {
            return "写代码";
        }
        if (isAny({"Read", "read_file", "view_file", "view_file_outline", "view_code_item", "read_resource"})) {
            return "读代码";
        }
        if (isAny({"Grep", "Glob", "LS", "grep_search", "find_by_name", "list_dir", "list_resources"})) return "翻文件";
        if (isAny({"WebFetch", "WebSearch", "search_web", "read_url_content", "browser_subagent"})) return "上网查";
        if (isAny({"Task", "Agent", "invoke_subagent", "define_subagent", "manage_subagents", "send_message",
                   "run_workflow", "swarm"})) {
            return "派小弟";
        }
        if (isAny({"TodoWrite", "update_steps", "enter_plan_mode", "exit_plan_mode"})) return "列计划";
        if (isAny({"AskUserQuestion", "ask_question"})) return "有问题问你";
        if (isAny({"call_mcp_tool"})) return "用工具";
        if (hasPrefix("browser_")) return "上网查";
        if (hasPrefix("mcp__")) {
            // mcp__server__tool → 显示 server 名
            const std::vector<std::string> parts = components("__");
            return parts.size() >= 2 ? "用 " + parts[1] : "用工具";
        }
        if (hasPrefix("mcp_")) {
            const std::vector<std::string> parts = components("_");
            return parts.size() >= 2 && !parts[1].empty() ? "用 " + parts[1] : "用工具";
        }
        return tool;
    }

    /// "12s" / "3m" / "1h05m"
    static std::string formatElapsed(double seconds) {
        const int s = static_cast<int>(std::max(0.0, seconds));
        if (s < 60) return std::to_string(s) + "s";
        if (s < 3600) return std::to_string(s / 60) + "m";
        char buffer[32];
        std::snprintf(buffer, sizeof(buffer), "%dh%02dm", s / 3600, (s % 3600) / 60);
        return buffer;
    }

    static const std::unordered_set<CodingAgent>& allAgents() {
        static const std::unordered_set<CodingAgent> all(CodingAgentAllCases().begin(), CodingAgentAllCases().end());
        return all;
    }

private:
    struct Phase {
        enum class Kind { idle, working, waiting, done };
        Kind kind = Kind::idle;
        /// waiting(_:since:)
        ClaudeWaitKind wait = ClaudeWaitKind::input;
        /// waiting 的 since / done 的 at
        double since = 0;

        static Phase idle() { return {}; }
        static Phase working() { return {Kind::working, ClaudeWaitKind::input, 0}; }
        static Phase waiting(ClaudeWaitKind kind, double since) { return {Kind::waiting, kind, since}; }
        static Phase done(double at) { return {Kind::done, ClaudeWaitKind::input, at}; }
    };

    struct ToolMark {
        std::string name;
        double at = 0;
    };

    struct Session {
        Phase phase;
        double updatedAt = 0;
        std::string project;
        CodingAgent agent = CodingAgent::claude;
        std::optional<double> promptStartedAt;
        /// 并行工具调用：工具名 -> 未结束的次数。PostToolUse 只减自己那一个，不清空别人
        /// （std::map 按键排好序：退回到「仍在跑的其他工具」时取最小的那个，和 Swift 的 keys.sorted().first 一致）
        std::map<std::string, int> inFlight;
        /// 最近开始的、仍在跑的工具
        std::optional<std::string> currentTool;
        /// 最近一次工具事件；Read/Edit 只跑几十毫秒，靠它让标签至少停留一会儿
        std::optional<ToolMark> lastTool;
        /// 权限弹窗对应的工具（发 Notification 前最近一次 PreToolUse）。只有它结束才算批准完成，
        /// 并行子代理的其他工具事件不能把等待态冲掉
        std::optional<std::string> waitingTool;
        /// 最近一次 PreToolUse 的工具名
        std::optional<std::string> lastPreTool;
        /// 状态来自"猜测用户已回应"（按键/点击），而非真实 hook 事件：用短超时兜底
        bool assumed = false;

        bool hasToolInFlight() const { return !inFlight.empty(); }
    };

    struct EscapeProbe {
        std::string session;
        double at = 0;
    };

    /// 会话表（按键排序，遍历顺序固定；Swift 的字典顺序是乱的，只有并列时才会有差别）
    std::map<std::string, Session> sessions_;
    /// 庆祝动画持续时长
    static constexpr double doneDuration = 3.2;
    /// 工具标签在工具结束后继续显示的时长
    static constexpr double toolLabelLinger = 2.5;
    /// 收不到 Stop/SessionEnd（进程被杀等）时的兜底：没有工具在跑、10 分钟无事件 → 视为结束。
    /// 有工具在跑（长构建）则放宽到 60 分钟
    static constexpr double staleIdleTimeout = 10 * 60;
    static constexpr double staleToolTimeout = 60 * 60;

    double lastEventTime_ = 0;
    /// 用户在终端里按 Esc：Esc 打断不会触发 Stop，用它探测"已被打断"（只针对一个会话，判定后清除）
    std::optional<EscapeProbe> escapeProbe_;
    std::optional<double> lastNavigationAt_;
    /// 猜测状态（按键/点击推断）的兜底超时
    static constexpr double assumedTimeout = 10 * 60;
    static constexpr double interruptProbeWindow = 3;

    void noteEventReceived(CodingAgent agent) {
        const std::string key = std::string("CoolCat.LastHookEvent.") + rawValue(agent);
        // 每分钟最多写一次，别每个工具事件都写盘
        const Date current = now();
        if (const std::optional<double> last = Defaults::standard().number(key); last && current - *last < 60) return;
        Defaults::standard().setNumber(key, current);
    }

    static void resetToIdle(Session& state) {
        state.phase = Phase::idle();
        state.inFlight.clear();
        state.currentTool.reset();
        state.promptStartedAt.reset();
        state.waitingTool.reset();
        state.assumed = false;
    }

    /// 过期清理：每帧调用 status/lines 前先做一遍
    void expire(double now) {
        std::vector<std::string> ids;
        ids.reserve(sessions_.size());
        for (const auto& entry : sessions_) ids.push_back(entry.first);
        for (const std::string& id : ids) {
            auto it = sessions_.find(id);
            if (it == sessions_.end()) continue;
            const Session state = it->second;
            switch (state.phase.kind) {
                case Phase::Kind::waiting:
                    // "等你回复"5 分钟没人理就收起，人走开了别一直喊；权限请求一直保留
                    if (state.phase.wait == ClaudeWaitKind::input && now - state.phase.since > 300) {
                        it->second.phase = Phase::idle();
                    }
                    break;
                case Phase::Kind::working: {
                    bool interrupted = false;
                    if (escapeProbe_ && escapeProbe_->session == id && now - escapeProbe_->at > interruptProbeWindow) {
                        interrupted = state.updatedAt < escapeProbe_->at;
                        escapeProbe_.reset();  // 只判定一次
                    }
                    const double timeout =
                        state.assumed ? assumedTimeout : (state.hasToolInFlight() ? staleToolTimeout : staleIdleTimeout);
                    if (interrupted || now - state.updatedAt >= timeout) resetToIdle(it->second);
                    break;
                }
                case Phase::Kind::done:
                    if (now - state.phase.since >= doneDuration) it->second.phase = Phase::idle();
                    break;
                case Phase::Kind::idle: break;
            }
        }
    }

    /// 正在跑的工具优先；刚结束的工具标签再停留 2.5 秒；否则视为在思考
    static std::optional<std::string> toolName(const Session& state, double now) {
        if (state.currentTool) return state.currentTool;
        if (state.lastTool && now - state.lastTool->at < toolLabelLinger) return state.lastTool->name;
        return std::nullopt;
    }
};

// MARK: - Hook Installer (~/.claude/settings.json, ~/.codex/hooks.json)

enum class HookInstallState {
    notInstalled,
    installed,
    /// 已安装，但指向的 CoolCat 路径和当前运行的不一致（App 被挪过位置），或事件列表变了
    outdated,
};

/// hook 命令怎么写
enum class HookCommandStyle {
    /// macOS：sh 脚本，可执行文件不在了就吞掉 stdin 静默退出 0（和 Swift 逐字节一样）
    posixShell,
    /// Windows：直接调 exe（`"C:/.../CoolCat.exe" --claude-hook`）。cmd、Git Bash、PowerShell 都认：
    /// 路径用正斜杠，目录里有空格时先换成 8.3 短路径，还有空格才加双引号
    windows,
};

/// 把 CoolCat 的 hook 写进（或移出）某个助手的 hook 配置文件。Claude Code 和 Codex 的格式相同：
/// `{ "hooks": { 事件名: [ { "matcher": "*", "hooks": [ { "type": "command", "command": ... } ] } ] } }`
///
/// - 只增删 command 里带本助手中继参数的条目，其他 hook 和配置原样保留。
/// - 第一次修改前备份为 `<文件>.coolcat-backup`。
/// - 文件不是合法 JSON（例如手写了注释）时拒绝修改，交给用户处理。
struct AgentHookInstaller {
    using Path = std::filesystem::path;

    struct InstallError {
        enum class Kind { unreadableSettings, writeFailed, translocated, unexpectedShape };
        Kind kind = Kind::writeFailed;
        std::string path;
        std::string detail;

        std::string errorDescription() const {
            switch (kind) {
                case Kind::unreadableSettings: return "无法解析 " + path + "：" + detail;
                case Kind::writeFailed: return "写入 " + path + " 失败：" + detail;
                case Kind::translocated:
                    return "CoolCat 正在 macOS 的临时隔离目录里运行，路径重启后会失效。请先把 CoolCat.app 拖进「应用程序」文件夹再打开。";
                case Kind::unexpectedShape:
                    return path + " 里的 hooks 格式不符合预期（" + detail + "），为避免覆盖你的配置，已放弃修改。";
            }
            return detail;
        }
    };

    /// Swift 的 throws：成功时 nullopt
    using Failure = std::optional<InstallError>;

    struct ConfigFormat {
        enum class Kind { nestedHooks, namedEntry };
        Kind kind = Kind::nestedHooks;
        /// namedEntry(String) 的键
        std::string key;

        static ConfigFormat nestedHooks() { return {}; }
        static ConfigFormat namedEntry(std::string key) { return {Kind::namedEntry, std::move(key)}; }
    };

    /// 平台口子：Windows 上主目录是 %USERPROFILE%，命令直接调 exe
    struct Platform {
        std::function<Path()> homeDirectory;
        std::function<std::string()> executablePath;
        HookCommandStyle commandStyle = HookCommandStyle::posixShell;
        /// commandStyle == windows 时把 exe 路径变成命令里的写法（8.3 短路径之类，win/ 装上）；默认只换正斜杠
        std::function<std::string(const std::string&)> windowsCommandPath;
        /// 显示给用户的路径前缀（"~" / "%USERPROFILE%"）和分隔符
        std::string displayHome = "~";
        char displaySeparator = '/';
    };

    static Platform& platform() {
        static Platform p = defaultPlatform();
        return p;
    }

    CodingAgent agent = CodingAgent::claude;
    Path settingsURL;
    /// 给用户看的路径（~ 开头）
    std::string displayPath;
    std::vector<std::string> events;
    /// 这些事件支持按工具名匹配，需要 matcher
    std::unordered_set<std::string> toolEvents;
    /// 有些事件有更短的超时上限（Codex 的 SessionEnd / Interrupt 最多 3 秒）
    std::unordered_map<std::string, int> timeouts;
    /// Codex 设置页用它当 hook 标题（不写就只显示「Hook 1」，用户认不出是谁的）
    std::optional<std::string> statusMessage = std::nullopt;
    ConfigFormat format = ConfigFormat::nestedHooks();
    std::vector<Path> presenceURLs = {};

    /// 相对主目录的路径（"/" 分隔）→ settingsURL / displayPath
    static AgentHookInstaller make(CodingAgent agent, const std::string& relative) {
        AgentHookInstaller installer;
        installer.agent = agent;
        installer.settingsURL = homeURL(relative);
        std::string display = relative;
        for (char& c : display) {
            if (c == '/') c = platform().displaySeparator;
        }
        installer.displayPath = platform().displayHome + platform().displaySeparator + display;
        return installer;
    }

    static AgentHookInstaller claude() {
        AgentHookInstaller installer = make(CodingAgent::claude, ".claude/settings.json");
        // PostToolUseFailure：工具失败时不发 PostToolUse，漏掉它会让工具计数一直挂着
        installer.events = {"SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                            "Notification", "Stop", "SessionEnd"};
        installer.toolEvents = {"PreToolUse", "PostToolUse", "PostToolUseFailure"};
        return installer;
    }

    static AgentHookInstaller codex() {
        AgentHookInstaller installer = make(CodingAgent::codex, ".codex/hooks.json");
        // PermissionRequest = 等你批准；Interrupt = 按 Esc 打断（不会再有 Stop）
        installer.events = {"SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse",
                            "Stop", "Interrupt", "SessionEnd"};
        installer.toolEvents = {"PreToolUse", "PermissionRequest", "PostToolUse"};
        installer.timeouts = {{"SessionEnd", 2}, {"Interrupt", 2}};
        installer.statusMessage = "CoolCat 桌面小猫";
        return installer;
    }

    static AgentHookInstaller agy() {
        AgentHookInstaller installer = make(CodingAgent::agy, ".gemini/config/hooks.json");
        installer.events = {"SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "Stop"};
        installer.toolEvents = {"PreToolUse", "PostToolUse"};
        installer.format = ConfigFormat::namedEntry("coolcat");
        installer.presenceURLs = {homeURL(".gemini/config"), homeURL(".gemini/antigravity-cli"),
                                  homeURL(".gemini/antigravity")};
        return installer;
    }

    static AgentHookInstaller installer(CodingAgent agent) {
        switch (agent) {
            case CodingAgent::claude: return claude();
            case CodingAgent::codex: return codex();
            case CodingAgent::agy: return agy();
        }
        return claude();
    }

    static std::string executablePath() {
        return platform().executablePath ? platform().executablePath() : std::string();
    }

    /// 从"下载"等目录直接双击运行时，系统会把 App 随机挪进 AppTranslocation 只读目录，这个路径重启就失效（Windows 没有这回事）
    static bool isTranslocated() { return claudebridge_detail::contains(executablePath(), "/AppTranslocation/"); }

    std::string relayArgument() const { return ClaudeHookRelay::argumentFor(agent); }

    /// App 被移走/删除后不能让助手每个事件都报 127：可执行文件不存在时吞掉 stdin 并静默退出 0
    /// （Windows 的写法做不到这一点：exe 不在了助手会报一次非零退出，不挡事）
    std::string hookCommand() const { return hookCommand(events.empty() ? std::string() : events.front()); }

    std::string hookCommand(const std::string& event) const {
        if (platform().commandStyle == HookCommandStyle::windows) {
            const std::string exe = windowsCommandPath(executablePath());
            if (format.kind == ConfigFormat::Kind::nestedHooks) return exe + " " + relayArgument();
            return exe + " " + relayArgument() + " " + event;
        }
        const std::string quoted = shellQuote(executablePath());
        switch (format.kind) {
            case ConfigFormat::Kind::nestedHooks:
                return "[ -x " + quoted + " ] && exec " + quoted + " " + relayArgument() + "; cat >/dev/null; exit 0";
            case ConfigFormat::Kind::namedEntry: {
                std::string fallback;
                if (event == "PreToolUse") {
                    fallback = "";
                } else if (event == "Stop") {
                    fallback = "printf '{\"decision\":\"\"}\\n'; ";
                } else {
                    fallback = "printf '{}\\n'; ";
                }
                return "[ -x " + quoted + " ] && exec " + quoted + " " + relayArgument() + " " + event + "; " +
                       fallback + "cat >/dev/null; exit 0";
            }
        }
        return "";
    }

    /// 这个助手是否装在这台机器上（有配置目录）
    bool isAgentPresent() const {
        std::vector<Path> urls = presenceURLs;
        if (urls.empty()) urls.push_back(settingsURL.parent_path());
        std::error_code ec;
        return std::any_of(urls.begin(), urls.end(), [&](const Path& url) { return std::filesystem::exists(url, ec); });
    }

    HookInstallState state() const {
        using namespace claudebridge_detail;
        Json root;
        if (loadSettings(settingsURL, root)) return HookInstallState::notInstalled;
        switch (format.kind) {
            case ConfigFormat::Kind::nestedHooks: {
                const Json* hooks = root.find("hooks");
                if (!hooks || !hooks->isObject()) return HookInstallState::notInstalled;
                auto ourHandlers = [&](const std::string& event) {
                    std::vector<Json> out;
                    for (const Json& group : objects(hooks->find(event))) {
                        for (const Json& handler : objects(group.find("hooks"))) {
                            if (isOurCommand(asString(handler.find("command")).value_or(""))) out.push_back(handler);
                        }
                    }
                    return out;
                };
                std::vector<Json> all;
                for (const auto& member : *hooks->asObject()) {
                    std::vector<Json> mine = ourHandlers(member.first);
                    all.insert(all.end(), mine.begin(), mine.end());
                }
                if (all.empty()) return HookInstallState::notInstalled;
                // 路径变了、新版本多了要监听的事件、或标题（statusMessage）变了，都需要重写
                const bool complete = std::all_of(events.begin(), events.end(),
                                                  [&](const std::string& e) { return !ourHandlers(e).empty(); });
                const std::string command = hookCommand();
                const bool current = std::all_of(all.begin(), all.end(), [&](const Json& handler) {
                    return asString(handler.find("command")) == std::optional<std::string>(command) &&
                           asString(handler.find("statusMessage")) == statusMessage;
                });
                return (complete && current) ? HookInstallState::installed : HookInstallState::outdated;
            }
            case ConfigFormat::Kind::namedEntry: {
                const Json* entry = root.find(format.key);
                if (!entry || !entry->isObject()) return HookInstallState::notInstalled;
                if (const std::optional<bool> enabled = asBool(entry->find("enabled")); enabled && !*enabled) {
                    return HookInstallState::outdated;
                }
                std::unordered_set<std::string> entryEvents;
                for (const auto& member : *entry->asObject()) {
                    if (member.first != "enabled") entryEvents.insert(member.first);
                }
                if (entryEvents != std::unordered_set<std::string>(events.begin(), events.end())) {
                    return HookInstallState::outdated;
                }
                auto handlers = [&](const std::string& event) {
                    if (toolEvents.count(event)) {
                        std::vector<Json> out;
                        for (const Json& group : objects(entry->find(event))) {
                            for (const Json& handler : objects(group.find("hooks"))) out.push_back(handler);
                        }
                        return out;
                    }
                    return objects(entry->find(event));
                };
                const bool complete = std::all_of(events.begin(), events.end(), [&](const std::string& event) {
                    const std::vector<Json> list = handlers(event);
                    const std::string command = hookCommand(event);
                    return !list.empty() && std::all_of(list.begin(), list.end(), [&](const Json& handler) {
                        return asString(handler.find("command")) == std::optional<std::string>(command);
                    });
                });
                return complete ? HookInstallState::installed : HookInstallState::outdated;
            }
        }
        return HookInstallState::notInstalled;
    }

    Failure install() const {
        if (isTranslocated()) return InstallError{InstallError::Kind::translocated, {}, {}};
        return mutateSettings([&](Json& root, Failure& failure) {
            switch (format.kind) {
                case ConfigFormat::Kind::nestedHooks: {
                    Json validated;
                    if ((failure = validatedHooks(root, validated))) return false;
                    Json hooks = removingOurHooks(validated).first;
                    for (const std::string& event : events) {
                        Json handler = Json::object();
                        handler.set("type", "command");
                        handler.set("command", hookCommand());
                        auto timeout = timeouts.find(event);
                        handler.set("timeout", timeout == timeouts.end() ? 5 : timeout->second);
                        if (statusMessage) handler.set("statusMessage", *statusMessage);
                        Json group = Json::object();
                        group.set("hooks", Json(Json::Array{handler}));
                        if (toolEvents.count(event)) group.set("matcher", "*");
                        const Json* existing = hooks.find(event);
                        Json groups = claudebridge_detail::isArrayOfObjects(existing) ? *existing : Json::array();
                        groups.append(group);
                        hooks.set(event, groups);
                    }
                    root.set("hooks", hooks);
                    return true;
                }
                case ConfigFormat::Kind::namedEntry: {
                    Json entry = Json::object();
                    entry.set("enabled", true);
                    for (const std::string& event : events) {
                        Json handler = Json::object();
                        handler.set("type", "command");
                        handler.set("command", hookCommand(event));
                        auto timeout = timeouts.find(event);
                        handler.set("timeout", timeout == timeouts.end() ? 5 : timeout->second);
                        if (toolEvents.count(event)) {
                            Json group = Json::object();
                            group.set("matcher", "*");
                            group.set("hooks", Json(Json::Array{handler}));
                            entry.set(event, Json(Json::Array{group}));
                        } else {
                            entry.set(event, Json(Json::Array{handler}));
                        }
                    }
                    root.set(format.key, entry);
                    return true;
                }
            }
            return false;
        });
    }

    Failure uninstall() const {
        const Path target = resolvingSymlinks(settingsURL);
        std::error_code ec;
        if (!std::filesystem::exists(target, ec)) return std::nullopt;
        return mutateSettings([&](Json& root, Failure& failure) {
            switch (format.kind) {
                case ConfigFormat::Kind::nestedHooks: {
                    if (!root.find("hooks")) return false;
                    Json validated;
                    if ((failure = validatedHooks(root, validated))) return false;
                    auto [cleaned, removed] = removingOurHooks(validated);
                    if (!removed) return false;
                    if (cleaned.size() == 0) {
                        claudebridge_detail::erase(root, "hooks");
                    } else {
                        root.set("hooks", cleaned);
                    }
                    return true;
                }
                case ConfigFormat::Kind::namedEntry:
                    if (!root.find(format.key)) return false;
                    claudebridge_detail::erase(root, format.key);
                    return true;
            }
            return false;
        });
    }

    /// 启动时调用：已安装但路径指向别处（App 被挪过）时自动改成当前路径。失败静默，设置面板里仍会提示。
    void repairIfOutdated() const {
        if (isTranslocated() || state() != HookInstallState::outdated) return;
        (void)install();
    }

    // MARK: Helpers

    static Path homeURL(const std::string& relative) {
        Path home = platform().homeDirectory ? platform().homeDirectory() : Path();
        size_t start = 0;
        while (start <= relative.size()) {
            const size_t slash = relative.find('/', start);
            const std::string part = relative.substr(start, slash == std::string::npos ? std::string::npos : slash - start);
            if (!part.empty()) home /= std::filesystem::u8path(part);
            if (slash == std::string::npos) break;
            start = slash + 1;
        }
        return home;
    }

private:
    static Platform defaultPlatform() {
        Platform p;
        p.homeDirectory = [] {
            for (const char* name : {"HOME", "USERPROFILE"}) {
                if (const std::optional<std::string> value = environment(name); value && !value->empty()) {
                    return std::filesystem::u8path(*value);
                }
            }
            return Path();
        };
#if defined(_WIN32)
        p.commandStyle = HookCommandStyle::windows;
        p.displayHome = "%USERPROFILE%";
        p.displaySeparator = '\\';
#endif
        return p;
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

    /// Windows 命令里的 exe：平台装的转换（8.3 短路径），否则只换正斜杠；还有空格就加双引号
    static std::string windowsCommandPath(const std::string& exe) {
        std::string path = platform().windowsCommandPath ? platform().windowsCommandPath(exe) : exe;
        for (char& c : path) {
            if (c == '\\') c = '/';
        }
        if (path.find(' ') != std::string::npos) path = "\"" + path + "\"";
        return path;
    }

    /// hooks 必须是 { 事件名: [对象] }；形状不对就拒绝修改，避免覆盖用户手写的配置
    Failure validatedHooks(const Json& root, Json& out) const {
        const Json* raw = root.find("hooks");
        if (!raw) {
            out = Json::object();
            return std::nullopt;
        }
        if (!raw->isObject()) return InstallError{InstallError::Kind::unexpectedShape, displayPath, "hooks 不是对象"};
        for (const std::string& event : events) {
            const Json* value = raw->find(event);
            if (value && !claudebridge_detail::isArrayOfObjects(value)) {
                return InstallError{InstallError::Kind::unexpectedShape, displayPath, event + " 不是数组"};
            }
        }
        out = *raw;
        return std::nullopt;
    }

    using FileTime = std::filesystem::file_time_type;

    static std::optional<FileTime> modificationDate(const Path& url) {
        std::error_code ec;
        const FileTime time = std::filesystem::last_write_time(url, ec);
        if (ec) return std::nullopt;
        return time;
    }

    /// URL.resolvingSymlinksInPath()：存在就解析软链接，不存在原样返回
    static Path resolvingSymlinks(const Path& url) {
        std::error_code ec;
        const Path resolved = std::filesystem::weakly_canonical(url, ec);
        return ec ? url : resolved;
    }

    /// 读-改-写：解析软链接写到真实文件；写之前比对修改时间，期间被别人（例如助手自己）改过就重来
    template <typename Body>
    Failure mutateSettings(Body body) const {
        const Path target = resolvingSymlinks(settingsURL);
        for (int attempt = 0; attempt < 3; ++attempt) {
            const std::optional<FileTime> before = modificationDate(target);
            Json root;
            if (Failure failure = loadSettings(target, root)) return failure;
            Failure failure;
            const bool changed = body(root, failure);
            if (failure) return failure;
            if (modificationDate(target) != before) continue;
            if (!changed) return std::nullopt;
            return save(root, target);
        }
        return InstallError{InstallError::Kind::writeFailed, displayPath, "文件在修改过程中被其他程序反复改动，请稍后重试"};
    }

    bool isOurCommand(const std::string& command) const {
        using claudebridge_detail::contains;
        // 也认改名前旧版留下的 hook，这样升级后能自动替换掉旧路径（LegacyMigration.legacyName = "KuroCat"）
        return contains(command, relayArgument()) && (contains(command, "CoolCat") || contains(command, "KuroCat"));
    }

    std::pair<Json, bool> removingOurHooks(const Json& hooks) const {
        using namespace claudebridge_detail;
        Json result = Json::object();
        bool removed = false;
        for (const auto& [event, value] : *hooks.asObject()) {
            if (!isArrayOfObjects(&value)) {
                result.set(event, value);
                continue;
            }
            Json kept = Json::array();
            for (const Json& group : *value.asArray()) {
                const Json* handlers = group.find("hooks");
                if (!isArrayOfObjects(handlers)) {
                    kept.append(group);
                    continue;
                }
                Json remaining = Json::array();
                for (const Json& handler : *handlers->asArray()) {
                    if (!isOurCommand(asString(handler.find("command")).value_or(""))) remaining.append(handler);
                }
                if (remaining.size() != handlers->size()) removed = true;
                if (remaining.size() == 0) continue;
                Json copy = group;
                copy.set("hooks", remaining);
                kept.append(copy);
            }
            if (kept.size() > 0) result.set(event, kept);
        }
        return {result, removed};
    }

    static std::optional<std::string> readFile(const Path& url) {
        std::ifstream in(url, std::ios::binary);
        if (!in) return std::nullopt;
        std::ostringstream buffer;
        buffer << in.rdbuf();
        if (in.bad()) return std::nullopt;
        return buffer.str();
    }

    Failure loadSettings(const Path& url, Json& out) const {
        out = Json::object();
        std::error_code ec;
        if (!std::filesystem::exists(url, ec)) return std::nullopt;
        const std::optional<std::string> data = readFile(url);
        if (!data) return InstallError{InstallError::Kind::unreadableSettings, displayPath, "无法读取文件"};
        if (std::all_of(data->begin(), data->end(),
                        [](char c) { return c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09; })) {
            return std::nullopt;
        }
        std::string error;
        const std::optional<Json> json = Json::parse(*data, &error);
        if (!json) return InstallError{InstallError::Kind::unreadableSettings, displayPath, error};
        if (!json->isObject()) {
            return InstallError{InstallError::Kind::unreadableSettings, displayPath, "顶层不是 JSON 对象"};
        }
        out = *json;
        return std::nullopt;
    }

    Failure save(const Json& root, const Path& url) const {
        auto fail = [&](const std::string& detail) {
            return InstallError{InstallError::Kind::writeFailed, displayPath, detail};
        };
        std::error_code ec;
        std::filesystem::create_directories(url.parent_path(), ec);
        if (ec) return fail(ec.message());
        // 只保留第一次修改前的原始文件；之后的安装/卸载不再覆盖它
        Path backup = url;
        backup += ".coolcat-backup";
        // 改名前的旧版已经留过原始备份，就不再另存（那份才是最原始的）
        Path legacyBackup = url;
        legacyBackup += ".kurocat-backup";
        if (std::filesystem::exists(url, ec) && !std::filesystem::exists(backup, ec) &&
            !std::filesystem::exists(legacyBackup, ec)) {
            std::filesystem::copy_file(url, backup, ec);
            if (ec) return fail(ec.message());
        }
        const std::optional<std::string> data = claudebridge_detail::foundation::serialize(root);
        if (!data) return fail("JSON 编码失败");
        // .atomic：先写临时文件再换过去
        Path temp = url;
        temp += ".coolcat-tmp";
        {
            std::ofstream out(temp, std::ios::binary | std::ios::trunc);
            if (!out) return fail("无法写入临时文件");
            out.write(data->data(), static_cast<std::streamsize>(data->size()));
            if (!out) return fail("无法写入临时文件");
        }
        std::filesystem::rename(temp, url, ec);
        if (ec) {
            std::filesystem::remove(temp, ec);
            return fail("无法替换原文件");
        }
        return std::nullopt;
    }

    static std::string shellQuote(const std::string& s) {
        std::string out = "'";
        for (char c : s) {
            if (c == '\'') {
                out += "'\\''";
            } else {
                out.push_back(c);
            }
        }
        return out + "'";
    }
};

}  // namespace coolcat
