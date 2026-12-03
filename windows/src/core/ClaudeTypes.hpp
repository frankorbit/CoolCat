#pragma once
// 从 Sources/ClaudeBridge.swift 翻译其中的数据类型：接入的助手（CodingAgent）、等你的类型（ClaudeWaitKind）、
// 小猫要表演的聚合状态（ClaudeStatus）、气泡里的一行（ClaudeSessionLine）。
// ClaudeBridge 其余部分（hook 中继、会话跟踪、hook 安装）是平台代码，第四期再移植；
// 所以这里破例不叫 ClaudeBridge.hpp。
#include <optional>
#include <string>
#include <vector>

namespace coolcat {

// MARK: - Public Status Model

/// 接入的 AI 编程助手。rawValue 用于会话键和持久化，别改。
enum class CodingAgent { claude, codex, agy };

inline const char* rawValue(CodingAgent v) {
    switch (v) {
        case CodingAgent::claude: return "claude";
        case CodingAgent::codex: return "codex";
        case CodingAgent::agy: return "agy";
    }
    return "claude";
}

inline const std::vector<CodingAgent>& CodingAgentAllCases() {
    static const std::vector<CodingAgent> all = {CodingAgent::claude, CodingAgent::codex, CodingAgent::agy};
    return all;
}

inline std::optional<CodingAgent> CodingAgentFromRaw(const std::string& raw) {
    for (auto v : CodingAgentAllCases()) {
        if (raw == rawValue(v)) return v;
    }
    return std::nullopt;
}

inline const char* displayName(CodingAgent agent) {
    switch (agent) {
        case CodingAgent::claude: return "Claude Code";
        case CodingAgent::codex: return "Codex";
        case CodingAgent::agy: return "Antigravity";
    }
    return "";
}

enum class ClaudeWaitKind {
    /// 弹出了权限确认（要你点"允许"）
    permission,
    /// 闲置等你回复 / 需要你回答问题
    input,
};

/// 多个 Claude Code 会话聚合后的、小猫要表演的状态。
struct ClaudeStatus {
    enum class Kind { idle, working, waiting, done };

    Kind kind = Kind::idle;
    /// working(tool:sessions:)
    std::optional<std::string> tool;
    int sessions = 0;
    /// waiting(_:)
    ClaudeWaitKind wait = ClaudeWaitKind::input;

    static ClaudeStatus idle() { return {}; }
    static ClaudeStatus working(std::optional<std::string> tool, int sessions) {
        return {Kind::working, std::move(tool), sessions, ClaudeWaitKind::input};
    }
    static ClaudeStatus waiting(ClaudeWaitKind wait) { return {Kind::waiting, std::nullopt, 0, wait}; }
    static ClaudeStatus done() { return {Kind::done, std::nullopt, 0, ClaudeWaitKind::input}; }

    bool isActive() const { return kind != Kind::idle; }

    friend bool operator==(const ClaudeStatus& a, const ClaudeStatus& b) {
        if (a.kind != b.kind) return false;
        switch (a.kind) {
            case Kind::working: return a.tool == b.tool && a.sessions == b.sessions;
            case Kind::waiting: return a.wait == b.wait;
            case Kind::idle:
            case Kind::done: return true;
        }
        return false;
    }
    friend bool operator!=(const ClaudeStatus& a, const ClaudeStatus& b) { return !(a == b); }
};

// MARK: - Session Line

/// 气泡里的一行：某个会话（项目）当前在干什么。
struct ClaudeSessionLine {
    enum class Kind { working, waiting, done };

    std::string project;
    std::string detail;
    Kind kind = Kind::working;
    /// 本轮提示词开始到现在的秒数（仅 working）
    std::optional<double> elapsed;
    /// 来自哪个助手（气泡里用不同的转圈图标区分）
    CodingAgent agent = CodingAgent::claude;

    friend bool operator==(const ClaudeSessionLine& a, const ClaudeSessionLine& b) {
        return a.project == b.project && a.detail == b.detail && a.kind == b.kind && a.elapsed == b.elapsed &&
               a.agent == b.agent;
    }
    friend bool operator!=(const ClaudeSessionLine& a, const ClaudeSessionLine& b) { return !(a == b); }
};

}  // namespace coolcat
