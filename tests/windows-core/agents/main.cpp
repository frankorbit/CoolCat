// tests/windows-core/agents 的 C++ 那一半：和 main.swift 跑一模一样的调用、打印一模一样格式的结果，run.sh 逐行比；
// JSON 文件写进 <输出目录>/files，run.sh 逐字节比。
// 用法：agents-cpp logic <输出目录> | ctl <参数…>
#include <sys/stat.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <optional>
#include <sstream>
#include <string>
#include <utility>
#include <vector>
#include "Core.hpp"
#include "AgentControl.hpp"
#include "ClaudeBridge.hpp"
#include "FileKick.hpp"
#include "FocusTimer.hpp"
#include "MeetingMonitor.hpp"

using namespace coolcat;
namespace fs = std::filesystem;

namespace {

std::string d(double value) {
    char text[64];
    std::snprintf(text, sizeof(text), "%.4f", value);
    return text;
}
std::string f(float value) { return d(static_cast<double>(value)); }
std::string opt(const std::optional<std::string>& value) { return value ? *value : "nil"; }
std::string flag(bool value) { return value ? "1" : "0"; }
std::string escaped(const std::string& s) {
    std::string out;
    for (char c : s) {
        if (c == '\n') {
            out += "\\n";
        } else {
            out.push_back(c);
        }
    }
    return out;
}

/// Swift 的 print(a, b, c)：空格隔开
void say(const std::vector<std::string>& parts) {
    std::string line;
    for (size_t i = 0; i < parts.size(); ++i) {
        if (i > 0) line += " ";
        line += parts[i];
    }
    std::printf("%s\n", line.c_str());
}

std::string replaceAll(std::string s, const std::string& from, const std::string& to) {
    if (from.empty()) return s;
    size_t pos = 0;
    while ((pos = s.find(from, pos)) != std::string::npos) {
        s.replace(pos, from.size(), to);
        pos += to.size();
    }
    return s;
}

void writeFile(const std::string& path, const std::string& data) {
    std::ofstream out(fs::u8path(path), std::ios::binary | std::ios::trunc);
    out.write(data.data(), static_cast<std::streamsize>(data.size()));
}

std::optional<std::string> readFile(const fs::path& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) return std::nullopt;
    std::ostringstream buffer;
    buffer << in.rdbuf();
    return buffer.str();
}

// MARK: - ClaudeHookRelay

void runRelay() {
    std::printf("# ClaudeHookRelay\n");
    struct Case {
        CodingAgent agent;
        std::optional<std::string> explicitEvent;
        std::string input;
    };
    const std::vector<Case> cases = {
        {CodingAgent::claude, std::nullopt,
         R"({"hook_event_name":"PreToolUse","session_id":"s1","tool_name":"Bash","cwd":"/Users/me/proj/"})"},
        {CodingAgent::claude, std::nullopt,
         R"({"hook_event_name":"Notification","session_id":"s1","message":"Claude needs your PERMISSION to use Bash"})"},
        {CodingAgent::claude, std::nullopt,
         R"({"hook_event_name":"Notification","session_id":"s1","message":"Claude is Waiting For Your Input"})"},
        {CodingAgent::claude, std::nullopt, R"({"hook_event_name":"Notification","message":"Auth ok"})"},
        {CodingAgent::claude, std::nullopt,
         R"({"hook_event_name":"Notification","notification_type":"idle_prompt","message":"permission"})"},
        {CodingAgent::claude, std::nullopt,
         R"({"hook_event_name":"UserPromptSubmit","session_id":"s2","cwd":"/Users/me/项目","prompt":"secret"})"},
        {CodingAgent::claude, std::nullopt,
         R"({"hook_event_name":"Stop","terminationReason":"USER_CANCELED","session_id":5,"cwd":"/"})"},
        {CodingAgent::claude, std::nullopt,
         R"({"hook_event_name":"PostToolUse","toolCall":"x","tool_name":"Edit","cwd":"relative/dir"})"},
        {CodingAgent::claude, std::nullopt, R"([1,2,3])"},
        {CodingAgent::claude, std::nullopt, R"({"session_id":"s1"})"},
        {CodingAgent::codex, std::nullopt,
         R"({"hook_event_name":"PermissionRequest","session_id":"x","tool_name":"shell","cwd":""})"},
        {CodingAgent::codex, std::nullopt, R"({"hook_event_name":"Interrupt","session_id":"x","terminationReason":""})"},
        {CodingAgent::agy, "PreToolUse",
         R"({"hookEventName":"PreToolUse","conversationId":"c1","toolCall":{"name":"run_command"},"workspacePaths":["","/w/a"]})"},
        {CodingAgent::agy, "Stop", "not json"},
        {CodingAgent::agy, std::nullopt, ""},
        {CodingAgent::agy, "SessionStart", R"({"workspacePaths":[1,"/x"],"cwd":""})"},
        {CodingAgent::agy, "PostToolUse",
         R"({"hookEventName":"PostToolUse","toolCall":{"name":7},"tool_name":"view_file"})"},
        {CodingAgent::agy, "PreInvocation", R"({"conversationId":"c2","workspacePaths":["/w/b/"]})"},
    };
    for (const Case& c : cases) {
        std::optional<ClaudeHookRelay::Info> posted;
        std::string output;
        ClaudeHookRelay::run(
            c.agent, c.explicitEvent, [&] { return c.input; },
            [&](const ClaudeHookRelay::Info& info) { posted = info; }, [&](const std::string& text) { output += text; });
        std::string postedText = "nil";
        if (posted) {
            postedText.clear();
            for (const auto& [key, value] : *posted) {
                if (!postedText.empty()) postedText += ",";
                postedText += key + "=" + value;
            }
        }
        say({"relay", rawValue(c.agent), opt(c.explicitEvent), "|", postedText, "|", escaped(output)});
    }
}

// MARK: - ClaudeActivityTracker

std::string describe(const ClaudeStatus& status) {
    switch (status.kind) {
        case ClaudeStatus::Kind::idle: return "idle";
        case ClaudeStatus::Kind::working:
            return "working(" + opt(status.tool) + "," + std::to_string(status.sessions) + ")";
        case ClaudeStatus::Kind::waiting:
            return std::string("waiting(") + (status.wait == ClaudeWaitKind::permission ? "permission" : "input") + ")";
        case ClaudeStatus::Kind::done: return "done";
    }
    return "?";
}

std::string describe(const std::vector<ClaudeSessionLine>& lines) {
    std::string out;
    for (size_t i = 0; i < lines.size(); ++i) {
        const ClaudeSessionLine& line = lines[i];
        if (i > 0) out += " ; ";
        const char* kind = line.kind == ClaudeSessionLine::Kind::working   ? "working"
                           : line.kind == ClaudeSessionLine::Kind::waiting ? "waiting"
                                                                           : "done";
        out += line.project + "|" + line.detail + "|" + kind + "|" + (line.elapsed ? d(*line.elapsed) : "nil") + "|" +
               rawValue(line.agent);
    }
    return out;
}

using Agents = std::unordered_set<CodingAgent>;

void show(ClaudeActivityTracker& tracker, const std::string& label, double now,
          const Agents& agents = ClaudeActivityTracker::allAgents()) {
    const ClaudeStatus status = tracker.status(now, agents);
    const std::vector<ClaudeSessionLine> lines = tracker.lines(now, agents);
    say({label, d(now), describe(status), "[", describe(lines), "]", flag(tracker.hasUnacknowledgedWaiting()),
         d(tracker.lastEventTime())});
}

const std::optional<std::string> none;

void runTracker() {
    std::printf("# ClaudeActivityTracker\n");
    using UR = ClaudeActivityTracker::UserResponse;
    const CodingAgent claude = CodingAgent::claude;
    const CodingAgent codex = CodingAgent::codex;
    const CodingAgent agy = CodingAgent::agy;
    auto t = std::make_unique<ClaudeActivityTracker>();
    t->apply("SessionStart", "s1", none, none, 0, std::string("app"));
    show(*t, "A0", 0.5);
    t->apply("UserPromptSubmit", "s1", none, none, 1);
    t->apply("PreToolUse", "s1", std::string("Read"), none, 2);
    show(*t, "A1", 2.05);
    t->apply("PostToolUse", "s1", std::string("Read"), none, 2.1);
    show(*t, "A2", 3);
    show(*t, "A3", 5);
    t->apply("PreToolUse", "s1", std::string("Bash"), none, 6);
    t->apply("PreToolUse", "s1", std::string("Edit"), none, 6.5);
    t->apply("PreToolUse", "s1", std::string("Bash"), none, 6.7);
    show(*t, "A4", 6.8);
    t->apply("PostToolUse", "s1", std::string("Bash"), none, 7);
    show(*t, "A5", 7.1);
    t->apply("PostToolUse", "s1", std::string("Bash"), none, 7.2);
    t->apply("PostToolUseFailure", "s1", std::string("Bash"), none, 7.3);
    show(*t, "A6", 7.4);
    t->apply("Notification", "s1", none, std::string("permission_prompt"), 9);
    show(*t, "A7", 9.5);
    t->apply("PreToolUse", "s1", std::string("Grep"), none, 10);
    t->apply("PostToolUse", "s1", std::string("Grep"), none, 10.5);
    show(*t, "A8", 10.6);
    t->apply("PostToolUse", "s1", std::string("Edit"), none, 11);
    show(*t, "A9", 11.2);
    t->apply("Notification", "s1", none, std::string("auth_success"), 11.5);
    t->apply("Whatever", "s1", none, none, 11.6);
    t->apply("Stop", "s1", none, none, 12);
    show(*t, "A10", 13);
    show(*t, "A11", 15.3);
    t->apply("SessionEnd", "s1", none, none, 16);
    show(*t, "A12", 16);

    t = std::make_unique<ClaudeActivityTracker>();
    t->apply("UserPromptSubmit", "s1", none, none, 100, std::string("web"));
    t->apply("UserPromptSubmit", "s1", none, none, 101, std::string("srv"), none, codex);
    t->apply("PreToolUse", "s1", std::string("shell"), none, 102, none, none, codex);
    t->apply("PreInvocation", "c9", none, none, 103, std::string(""), none, agy);
    t->apply("PreToolUse", "c9", std::string("ask_question"), none, 104, none, none, agy);
    t->apply("PermissionRequest", "s2", std::string("apply_patch"), none, 105, std::string("ops"), none, codex);
    t->apply("UserPromptSubmit", "s3", none, none, 99, std::string("docs"));
    t->apply("PreToolUse", "s3", std::string("mcp__github__create_pr"), none, 106);
    show(*t, "B0", 107);
    show(*t, "B1", 107, Agents{claude});
    show(*t, "B2", 107, Agents{codex});
    show(*t, "B3", 107, Agents{agy, claude});
    show(*t, "B4", 107, Agents{});
    t->apply("PostToolUse", "s2", std::string("apply_patch"), none, 108, none, none, codex);
    t->apply("PostToolUse", "c9", std::string("ask_question"), none, 109, none, none, agy);
    show(*t, "B5", 110);
    t->apply("Interrupt", "s1", none, none, 111, none, none, codex);
    t->apply("Stop", "c9", none, none, 112, none, std::string("USER_CANCELED"), agy);
    t->apply("SessionStart", "s3", none, none, 113);
    show(*t, "B6", 113);

    t = std::make_unique<ClaudeActivityTracker>();
    t->apply("UserPromptSubmit", "p", none, none, 0, std::string("p"));
    t->apply("PreToolUse", "p", std::string("Bash"), none, 1);
    t->apply("Notification", "p", none, std::string("permission_prompt"), 2);
    t->acknowledgeWaiting(2.5, UR::approve);
    show(*t, "C0", 2.5);
    t->noteSelectionNavigation(3);
    t->acknowledgeWaiting(4, UR::approve);
    show(*t, "C1", 4);
    show(*t, "C2", 4 + 599);
    show(*t, "C3", 4 + 600);
    t->apply("UserPromptSubmit", "q", none, none, 700, std::string("q"));
    t->apply("Notification", "q", none, std::string("permission_prompt"), 701);
    t->apply("Notification", "p", none, std::string("elicitation_dialog"), 702);
    t->acknowledgeWaiting(703, UR::reject);
    show(*t, "C4", 703);
    t->acknowledgeWaiting(704, UR::approve);
    show(*t, "C5", 704);
    t->apply("Notification", "q", none, std::string("idle_prompt"), 800);
    show(*t, "C6", 1100);
    show(*t, "C7", 1100.5);
    t->apply("Notification", "q", none, std::string("permission_prompt"), 1200);
    show(*t, "C8", 5000);
    t->acknowledgeWaiting(5001, UR::uncertain);
    show(*t, "C9", 5001);

    t = std::make_unique<ClaudeActivityTracker>();
    t->apply("UserPromptSubmit", "e1", none, none, 10, std::string("e1"));
    t->apply("UserPromptSubmit", "e2", none, none, 9, std::string("e2"));
    t->userPressedEscape(11);
    show(*t, "D0", 13);
    show(*t, "D1", 14.5);
    t->apply("UserPromptSubmit", "e1", none, none, 20);
    t->userPressedEscape(21);
    t->apply("PreToolUse", "e1", std::string("Glob"), none, 22);
    show(*t, "D2", 25);
    show(*t, "D3", 22 + 3599);
    show(*t, "D4", 22 + 3600);
    show(*t, "D5", 9 + 600);

    std::printf("# labels\n");
    const std::vector<std::optional<std::string>> tools = {
        std::nullopt,      "Bash",          "KillShell",      "exec_command",    "Edit",
        "write_to_file",   "Read",          "view_file",      "Grep",            "find_by_name",
        "WebSearch",       "browser_subagent", "Task",        "swarm",           "TodoWrite",
        "exit_plan_mode",  "AskUserQuestion", "call_mcp_tool", "browser_click",  "mcp__github__create_pr",
        "mcp__solo",       "mcp_jira_search", "mcp__",         "mcp_",           "mcp__x__",
        "CustomThing",     "工具"};
    for (const auto& tool : tools) say({"label", opt(tool), ClaudeActivityTracker::label(tool)});
    for (double seconds : {-5.0, 0.0, 0.9, 59.9, 60.0, 61.0, 3599.0, 3600.0, 3661.0, 7325.7, 360000.0}) {
        say({"elapsed", d(seconds), ClaudeActivityTracker::formatElapsed(seconds)});
    }
}

// MARK: - FocusTimer

std::string describe(const std::vector<FocusTimer::Event>& events) {
    std::string out;
    for (size_t i = 0; i < events.size(); ++i) {
        if (i > 0) out += ",";
        if (events[i].kind == FocusTimer::Event::Kind::focusDone) {
            out += "focusDone(" + std::to_string(events[i].count) + "," + std::to_string(events[i].restMinutes) + ")";
        } else {
            out += "restDone";
        }
    }
    return out;
}

void show(const FocusTimer& timer, const std::string& label, double now) {
    say({label, apiName(timer.phase()), d(timer.startedAt()), d(timer.endsAt()), d(timer.focusDuration()),
         std::to_string(timer.completedToday()), timer.day(), flag(timer.isRunning()), d(timer.remaining(now)),
         d(timer.fractionLeft(now))});
}

void runFocus() {
    std::printf("# FocusTimer\n");
    std::string choices;
    for (int c : FocusTimer::choices()) choices += (choices.empty() ? "" : ",") + std::to_string(c);
    say({"choices", choices, std::to_string(FocusTimer::longRestEvery)});
    FocusTimer timer("2026-01-01", 3);
    show(timer, "F0", 0);
    timer.startFocus(1500, 0);
    show(timer, "F1", 100);
    say({"F2", describe(timer.update(1499, "2026-01-01"))});
    say({"F3", describe(timer.update(1500, "2026-01-01"))});
    show(timer, "F4", 1600);
    say({"F5", describe(timer.update(2399, "2026-01-01"))});
    say({"F6", describe(timer.update(2400, "2026-01-01"))});
    show(timer, "F7", 2400);
    timer.startFocus(60, 5000);
    say({"F8", describe(timer.update(10000, "2026-01-01"))});
    show(timer, "F9", 10000);
    timer.restDuration = 90;
    timer.startFocus(0, 20000);
    show(timer, "F10", 20000.5);
    say({"F11", describe(timer.update(20001, "2026-01-02"))});
    timer.skipRest(20010);
    show(timer, "F12", 20010);
    timer.restDuration = 29;
    say({"F13", describe(timer.update(20011, "2026-01-02"))});
    timer.skipRest(20020);
    show(timer, "F14", 20020);
    timer.skipRest(20030);
    show(timer, "F15", 20030);
    timer.stop();
    show(timer, "F16", 20031);
    timer.skipRest(20032);
    show(timer, "F17", 20032);
    say({"F18", describe(timer.update(99999, "2026-01-03"))});
    show(timer, "F19", 99999);
    for (double seconds : {0.0, 0.2, 59.01, 60.0, 1499.5, 1500.0, 3599.2, 3600.0, 3725.3, 86399.0}) {
        say({"clock", d(seconds), FocusTimer::clock(seconds)});
    }
}

// MARK: - MeetingMonitor

void runMeeting() {
    std::printf("# MeetingMonitor\n");
    const std::vector<std::vector<std::string>> lists = {
        {},
        {"com.apple.Siri.agent"},
        {"us.zoom.xos"},
        {"com.google.Chrome.helper"},
        {"com.foo.bar"},
        {"com.apple.corespeech", "com.tencent.meeting"},
        {"com.microsoft.teams2", "us.zoom.xos"},
        {"com.brave.Browser"},
        {"com.apple.controlcenter", "com.apple.dictation"},
        {"COM.TENCENT.XINWECHAT"},
        {"company.thebrowser.Browser"},
        {"com.electron.lark", "ru.keepcoder.Telegram"},
    };
    for (const auto& ids : lists) {
        const MicReading reading = MeetingMonitor::classifyMic(ids);
        std::string joined;
        for (size_t i = 0; i < ids.size(); ++i) joined += (i ? "," : "") + ids[i];
        say({"mic", joined, flag(reading.active), opt(reading.app)});
    }
    MeetingMonitor monitor;
    int changes = 0;
    monitor.onChange = [&](const MeetingState&) { changes += 1; };
    struct Step {
        bool mic;
        std::optional<std::string> app;
        bool camera;
    };
    const std::vector<Step> script = {
        {false, none, false}, {true, "Zoom", false}, {true, "Zoom", false}, {true, none, true},
        {true, none, true},   {false, none, true},   {true, none, false},   {false, none, false},
        {false, none, false}, {false, none, false},  {false, none, false},  {true, none, true},
        {true, "Teams", true}, {true, "Teams", true}, {true, none, false},  {true, none, false},
        {true, none, false},  {false, none, false},  {false, none, false},  {false, none, false},
        {false, none, false},
    };
    for (size_t index = 0; index < script.size(); ++index) {
        const double now = 1.5 * static_cast<double>(index);
        monitor.poll(now, MicReading{script[index].mic, script[index].app}, script[index].camera);
        const MeetingState& s = monitor.state();
        say({"poll", d(now), flag(s.micActive), opt(s.micApp), flag(s.cameraActive), std::to_string(changes)});
    }
}

// MARK: - FileKick

std::string describe(const KickedFile::Phase& phase) {
    switch (phase.kind) {
        case KickedFile::Phase::Kind::popping: return "popping";
        case KickedFile::Phase::Kind::falling: return "falling";
        case KickedFile::Phase::Kind::resting: return "resting(" + std::to_string(phase.surfaceID) + ")";
        case KickedFile::Phase::Kind::flying: return "flying";
        case KickedFile::Phase::Kind::gone: return "gone";
    }
    return "?";
}

void show(const KickedFile& file, const std::string& label, const std::vector<RoamSurface>& surfaces,
          const RoamSurface& floor, float time) {
    const auto target = file.kickTarget(surfaces, floor, 200);
    const std::string targetText = target ? std::to_string(target->surfaceID) + "," + f(target->x) + "," +
                                                f(target->halfWidth) + "," + flag(target->ready)
                                          : "nil";
    const auto impact = file.impact();
    say({label, describe(file.phase()), f(file.pos().x), f(file.pos().y), f(file.angle()), f(file.phaseTime()),
         f(file.scale()), f(file.opacity()), f(file.center().x), f(file.center().y), f(file.displayAngle(true, time)),
         flag(file.canCancel()), flag(file.onlyFloor()), targetText, std::to_string(file.trail().size()),
         impact ? f(impact->x) + "," + f(impact->y) : "nil"});
}

void runFileKick(const std::string& dir) {
    fileKickRandom() = [](float, float) { return 0.7f; };
    std::printf("# KickedFile\n");
    const RoamSurface floor{0, 0, 1440, 0};
    std::vector<RoamSurface> surfaces = {{9, 300, 700, 400}, {17, 380, 460, 600}, {25, 900, 1300, 300}};
    const Rect bounds{0, 0, 1440, 900};
    KickedFile file(Pt{420, 760}, 58);
    float time = 0;
    const float dt = 1.0f / 60;
    for (int frame = 0; frame < 150; ++frame) {
        file.update(dt, surfaces, floor, 200, bounds);
        time += dt;
        if (frame % 5 == 0) show(file, "k" + std::to_string(frame), surfaces, floor, time);
    }
    surfaces[0] = RoamSurface{9, 340, 740, 420};
    for (int frame = 0; frame < 10; ++frame) {
        file.update(dt, surfaces, floor, 200, bounds);
        if (frame % 3 == 0) show(file, "m" + std::to_string(frame), surfaces, floor, time);
    }
    file.dropToFloor();
    for (int frame = 0; frame < 80; ++frame) {
        file.update(dt, surfaces, floor, 200, bounds);
        if (frame % 8 == 0) show(file, "d" + std::to_string(frame), surfaces, floor, time);
    }
    file.kick(0.9f, 1, 1700, 11);
    for (int frame = 0; frame < 260; ++frame) {
        file.update(dt, surfaces, floor, 200, bounds);
        if (frame % 10 == 0 || file.isGone()) show(file, "f" + std::to_string(frame), surfaces, floor, time);
        if (file.isGone()) break;
    }
    std::string ghosts;
    for (size_t i = 0; i < file.trail().size(); ++i) {
        const KickGhost& g = file.trail()[i];
        if (i > 0) ghosts += ";";
        ghosts += f(g.center.x) + "," + f(g.center.y) + "," + f(g.angle) + "," + f(g.scale);
    }
    say({"ghosts", ghosts});
    KickedFile cancelled(Pt{1000, 500}, 40);
    for (int i = 0; i < 40; ++i) cancelled.update(dt, surfaces, floor, 200, bounds);
    show(cancelled, "c0", surfaces, floor, 0);
    cancelled.cancel();
    cancelled.kick(1, -1, 100, 1);
    for (int frame = 0; frame < 25; ++frame) {
        cancelled.update(dt, surfaces, floor, 200, bounds);
        if (frame % 6 == 0) show(cancelled, "c" + std::to_string(frame + 1), surfaces, floor, 0);
    }
    KickedFile narrow(Pt{395, 800}, 100);
    for (int i = 0; i < 120; ++i) narrow.update(dt, surfaces, floor, 60, bounds);
    say({"narrow", describe(narrow.phase()), f(narrow.pos().x), f(narrow.pos().y)});
    KickedFile edge(Pt{1299, 800}, 50);
    for (int i = 0; i < 120; ++i) edge.update(dt, surfaces, floor, 60, bounds);
    say({"edge", describe(edge.phase()), f(edge.pos().x), f(edge.pos().y)});

    std::printf("# FileKickOrder\n");
    const std::vector<FileKickOrder::Candidate> candidates = {{3, {100, 0}}, {5, {400, 300}}, {7, {-100, 0}}, {9, {100, 0}}};
    for (Pt cat : {Pt{0, 0}, Pt{390, 200}, Pt{100, 0}, Pt{-1000, 50}}) {
        const auto id = FileKickOrder::nearest(candidates, cat);
        say({"nearest", f(cat.x), f(cat.y), id ? std::to_string(*id) : "nil"});
    }
    say({"nearest-empty", FileKickOrder::nearest({}, Pt{0, 0}) ? "?" : "nil"});
    for (int count : {0, 1, 2, 5}) {
        std::string text;
        for (const Pt& p : FileKickOrder::clusterSpots(count, Pt{500, 320}, 46)) {
            text += (text.empty() ? "" : ";") + f(p.x) + "," + f(p.y);
        }
        say({"cluster", std::to_string(count), text});
    }

    std::printf("# FileKickRules\n");
    FileKickRules::Environment env;
    env.style = FileKickRules::Style::posix;
    env.home = dir + "/home";
    env.app = dir + "/home/Apps/CoolCat.app";
    env.fileExists = [](const std::string& path) {
        struct stat info;
        return ::stat(path.c_str(), &info) == 0;
    };
    auto path = [&](const std::string& p) { return p.rfind("/", 0) == 0 ? p : dir + "/" + p; };
    const std::vector<std::vector<std::string>> cases = {
        {},
        {path("home/a.txt")},
        {path("home/a.txt"), path("home/sub/b.txt")},
        {path("home/./sub/../a.txt")},
        {path("home/missing.txt")},
        {path("home/a.txt"), path("home/missing2.txt")},
        {"https://example.com/a.txt"},
        {path("home")},
        {path("home/Desktop")},
        {path("home/Downloads/")},
        {path("home/Library")},
        {path("home/.Trash")},
        {path("home/.Trash/old.txt")},
        {path("home/vol/.Trashes/501/x.txt")},
        {path("home/Apps/CoolCat.app")},
        {path("home/Apps/CoolCat.app/Contents")},
        {path("/System")},
        {path("/private")},
        {path("/usr")},
        {path("home/Desktop/note.txt")},
    };
    // 临时目录在 /private/var 下：standardizedFileURL 会去掉 /private，两种写法都换成 $DIR
    auto shown = [&](const std::string& p) {
        std::string text = replaceAll(p, dir, "$DIR");
        if (dir.rfind("/private/", 0) == 0) text = replaceAll(text, dir.substr(8), "$DIR");
        return text;
    };
    for (const auto& urls : cases) {
        std::string names;
        for (const std::string& u : urls) {
            // URL(fileURLWithPath:).path 去掉结尾的 "/"
            std::string text = u;
            if (text.size() > 1 && text.back() == '/' && text.find("://") == std::string::npos) text.pop_back();
            names += (names.empty() ? "" : ",") + shown(text);
        }
        const FileKickRules::Result result = FileKickRules::validate(urls, env);
        if (result) {
            std::string valid;
            for (const std::string& v : result.valid) valid += (valid.empty() ? "" : ",") + shown(v);
            say({"rules", names, "ok", valid});
        } else {
            say({"rules", names, "fail", result.failure->message()});
        }
    }
}

// MARK: - AgentHookInstaller

const char* stateName(HookInstallState state) {
    switch (state) {
        case HookInstallState::notInstalled: return "notInstalled";
        case HookInstallState::installed: return "installed";
        case HookInstallState::outdated: return "outdated";
    }
    return "?";
}

std::string errorName(const AgentHookInstaller::InstallError& error) {
    using K = AgentHookInstaller::InstallError::Kind;
    switch (error.kind) {
        case K::unreadableSettings: return "unreadableSettings";
        case K::writeFailed: return "writeFailed";
        case K::translocated: return "translocated";
        case K::unexpectedShape: return "unexpectedShape: " + error.errorDescription();
    }
    return "other";
}

void snapshotFile(const fs::path& url, const std::string& out) {
    const std::optional<std::string> data = readFile(url);
    writeFile(out, data ? *data : "<missing>");
}

AgentHookInstaller installerFor(CodingAgent agent, const fs::path& url) {
    AgentHookInstaller installer = AgentHookInstaller::installer(agent);
    installer.settingsURL = url;
    installer.presenceURLs = {};
    return installer;
}

void runInstaller(const std::string& dir, const std::string& files) {
    std::printf("# AgentHookInstaller\n");
    AgentHookInstaller::Platform& platform = AgentHookInstaller::platform();
    platform.commandStyle = HookCommandStyle::posixShell;
    platform.executablePath = [] {
        const char* exe = std::getenv("COOLCAT_TEST_EXE");
        return std::string(exe ? exe : "");
    };
    const std::vector<std::pair<std::string, std::optional<std::string>>> inputs = {
        {"missing", std::nullopt},
        {"empty", std::string("")},
        {"blank", std::string(" \n\t\r\n")},
        {"user", std::string(R"J({"model":"opus","env":{"PATH":"/usr/bin:/bin","中文键":"值\t带制表符"},"numbers":[0.1,1.5,3.0,100,-7,1e3,2.5e-3],
 "hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"/usr/local/bin/guard.sh","timeout":30}]}],
          "Stop":[],"Custom":"keep me","Notification":[{"hooks":"not-an-array"}],
          "SessionEnd":[{"hooks":[{"type":"command","command":"'/Applications/KuroCat.app/Contents/MacOS/KuroCat' --claude-hook; exit 0"}]}]},
 "permissions":{"allow":["Bash(ls:*)"],"deny":[]},"nested":{"empty":{},"flag":true,"nothing":null}})J")},
        {"agyUser", std::string(R"({"other":{"enabled":true,"Stop":[{"type":"command","command":"x"}]},"coolcat":{"enabled":false}})")},
        {"invalid", std::string("{\"hooks\": {,}")},
        {"array", std::string("[1,2]")},
        {"hooksNotObject", std::string("{\"hooks\":[1]}")},
        {"eventNotArray", std::string("{\"hooks\":{\"Stop\":{\"a\":1}}}")},
    };
    const std::string exeA = "/Applications/Cool Cat's/CoolCat.app/Contents/MacOS/CoolCat";
    const std::string exeB = "/Applications/CoolCat.app/Contents/MacOS/CoolCat";
    for (CodingAgent agent : CodingAgentAllCases()) {
        for (const auto& [name, text] : inputs) {
            const std::string tag = std::string(rawValue(agent)) + "-" + name;
            const std::string caseDir = dir + "/hooks/" + tag;
            fs::create_directories(fs::u8path(caseDir));
            const fs::path url = fs::u8path(caseDir + "/settings.json");
            if (text) writeFile(caseDir + "/settings.json", *text);
            const AgentHookInstaller installer = installerFor(agent, url);
            setenv("COOLCAT_TEST_EXE", exeA.c_str(), 1);
            say({"hook", tag, "present", flag(installer.isAgentPresent()), "command", installer.hookCommand()});
            say({"hook", tag, "state0", stateName(installer.state())});
            if (const auto failure = installer.install()) {
                say({"hook", tag, "install", errorName(*failure)});
            } else {
                say({"hook", tag, "install ok", stateName(installer.state())});
            }
            snapshotFile(url, files + "/" + tag + "-1-install.json");
            fs::path backup = url;
            backup += ".coolcat-backup";
            snapshotFile(backup, files + "/" + tag + "-1-backup.json");
            (void)installer.install();
            snapshotFile(url, files + "/" + tag + "-2-reinstall.json");
            setenv("COOLCAT_TEST_EXE", exeB.c_str(), 1);
            say({"hook", tag, "moved", stateName(installer.state())});
            installer.repairIfOutdated();
            say({"hook", tag, "repaired", stateName(installer.state())});
            snapshotFile(url, files + "/" + tag + "-3-repaired.json");
            if (const auto failure = installer.uninstall()) {
                say({"hook", tag, "uninstall", errorName(*failure)});
            } else {
                say({"hook", tag, "uninstall ok", stateName(installer.state())});
            }
            snapshotFile(url, files + "/" + tag + "-4-uninstalled.json");
            (void)installer.uninstall();
            snapshotFile(url, files + "/" + tag + "-5-uninstalled-again.json");
        }
        const AgentHookInstaller probe = installerFor(agent, "/x");
        for (const std::string& event : probe.events) {
            say({"hook", rawValue(agent), "event", event, probe.hookCommand(event)});
        }
    }
}

// MARK: - State snapshot, control message, schema

void writeJSON(const Json& value, const std::string& path, bool newline = true) {
    JsonWriteOptions options;
    options.prettyPrinted = true;
    options.sortedKeys = true;
    std::optional<std::string> text = value.dump(options);
    if (!text) {
        writeFile(path, "<encode failed>");
        return;
    }
    if (newline) text->push_back('\n');
    writeFile(path, *text);
}

void runSnapshots(const std::string& files) {
    std::printf("# CatStateSnapshot\n");
    using A = CatStateSnapshot::Appearance;
    const A classic = CatStateSnapshot::buildAppearance("  小黑\n", CatCoatTheme::siamese, EyeColorTheme::iceCyan,
                                                        KeyboardTheme::midnightHacker, CatAccessory::bell, 1.2345,
                                                        std::nullopt, false);
    const PetSpec pet = *PetLibrary::shared().pet("orange-tabby");
    const A petLook = CatStateSnapshot::buildAppearance("", baseCoat(pet.style), EyeColorTheme::softAmber,
                                                        KeyboardTheme::retroCream, CatAccessory::none, 0.85, pet, true);
    const A custom = CatStateSnapshot::buildAppearance("这是一个非常非常长的猫咪名字超过十二个字", CatCoatTheme::orangeWhite,
                                                       EyeColorTheme::warmAmber, KeyboardTheme::classicMilk,
                                                       CatAccessory::shades, 2, pet, false);
    int index = 0;
    for (const A& look : {classic, petLook, custom}) {
        say({"appearance", std::to_string(index++), look.displayName, look.mode, look.eyeThemeTitle, d(look.scale)});
    }
    CatStateSnapshot::Activity activity;
    activity.visible = true;
    activity.mode = "roaming";
    activity.roamPose = std::string(apiName(RoamPose::knockTap));
    activity.holdingSign = false;
    activity.dancing = true;
    activity.danceMove = std::string(apiName(DanceMove::raiseTheRoof));
    activity.idleAction = std::string(apiName(IdleAction::slowBlink));
    activity.listening = true;
    activity.inMeeting = false;
    activity.micActive = false;
    activity.cameraActive = true;
    activity.sleepy = false;
    activity.focus = {apiName(FocusTimer::Phase::focusing), 1234, 2};
    activity.codingAgents = {{"claude", "web/app", "working", "跑命令", 75}, {"codex", "srv", "waiting", "等你批准", std::nullopt}};
    activity.visitorsCount = 1;
    CatStateSnapshot::BondState bond{3, "好朋友", 420, 600, 77, 2, 6};

    CatStateSnapshot running;
    running.running = true;
    running.pid = 4242;
    running.updatedAt = "2026-12-02T08:30:00Z";
    running.appearance = classic;
    running.activity = activity;
    running.bond = bond;
    CatStateSnapshot stopped;
    stopped.running = false;
    stopped.updatedAt = "2026-12-02T08:31:05Z";
    stopped.appearance = petLook;
    CatStateSnapshot::BondState maxed = bond;
    maxed.nextLevelPoints.reset();
    CatStateSnapshot custom2;
    custom2.running = true;
    custom2.pid = -1;
    custom2.updatedAt = "x";
    custom2.appearance = custom;
    custom2.bond = maxed;
    writeJSON(running.encode(), files + "/state-running.json");
    writeJSON(stopped.encode(), files + "/state-stopped.json");
    writeJSON(custom2.encode(), files + "/state-custom.json");
    // C++ 自己的往返：编码 → 解码 → 编码一致（不打印，失败就让 run.sh 的文件比对挂掉）
    for (const CatStateSnapshot* s : {&running, &stopped, &custom2}) {
        const auto again = CatStateSnapshot::decode(*s->encode().dump());
        if (!again || again->encode() != s->encode()) writeFile(files + "/roundtrip-failed.json", "x");
    }

    AgentControlMessage message;
    writeJSON(message.encode(), files + "/message-empty.json");
    message.reloadPets = true;
    message.invalidatedPetID = "mint";
    message.selectClassicCoat = "siamese";
    message.catName = "a/b";
    message.accessory = "bell";
    message.eyeTheme = "iceCyan";
    message.keyboardTheme = "retroCream";
    message.scale = 1.25;
    writeJSON(message.encode(), files + "/message-full.json");
    const auto decoded = AgentControlMessage::decode(*message.encode().dump());
    if (!decoded || decoded->encode() != message.encode()) writeFile(files + "/roundtrip-failed.json", "x");
    writeJSON(PetSpecSchema::build(), files + "/schema.json");

    std::printf("# parsers\n");
    for (const char* raw : {"classicBlack", " SIAMESE \n", "美短（银虎斑加白）", "橘白", "orangewhite", "暹罗", "nope", ""}) {
        const auto coat = CatCoatThemeParse(raw);
        say({"coat", "[" + std::string(raw) + "]", coat ? apiName(*coat) : "nil"});
    }
    for (const char* raw : {"iceCyan", "ICECYAN", "冰晶浅蓝", "referencehazel", "nope"}) {
        const auto eye = EyeColorThemeParse(raw);
        say({"eye", "[" + std::string(raw) + "]", eye ? apiName(*eye) : "nil"});
    }
    for (const char* raw : {"retroCream", "MIDNIGHTHACKER", "经典奶白暖黄 (原版)", "nope"}) {
        const auto kb = KeyboardThemeParse(raw);
        say({"keyboard", "[" + std::string(raw) + "]", kb ? apiName(*kb) : "nil"});
    }
    for (const char* raw : {"bell", " Shades ", "NONE", "hat"}) {
        const auto acc = CatAccessoryParse(raw);
        say({"accessory", "[" + std::string(raw) + "]", acc ? rawValue(*acc) : "nil"});
    }
    for (CatCoatTheme coat : CatCoatThemeAllCases()) say({"signature", apiName(coat), apiName(signatureEye(coat))});
    for (RoamPose pose : {RoamPose::stand, RoamPose::walk, RoamPose::run, RoamPose::crouch, RoamPose::air, RoamPose::land,
                          RoamPose::sit, RoamPose::peek, RoamPose::stalk, RoamPose::wiggle, RoamPose::climb,
                          RoamPose::sign, RoamPose::curl, RoamPose::pawShake, RoamPose::bodyShake, RoamPose::knockTap,
                          RoamPose::kick}) {
        say({"pose", apiName(pose)});
    }
    for (DanceMove move : DanceMoveAllCases()) say({"dance", apiName(move)});
    for (IdleAction action : IdleActionAllCases()) say({"idle", apiName(action)});
}

/// `ctl` 测试用的偏好：存成一个 JSON 文件，几条命令之间接得上（Swift 那边是 COOLCAT_DEFAULTS_SUITE 的 UserDefaults 域）
class FileDefaults final : public DefaultsStore {
public:
    explicit FileDefaults(std::string path) : path_(std::move(path)) {
        if (auto text = readFile(fs::u8path(path_))) {
            if (auto json = Json::parse(*text); json && json->isObject()) data_ = *json;
        }
        if (!data_.isObject()) data_ = Json::object();
    }
    std::optional<std::string> string(const std::string& key) const override {
        const Json* v = data_.find(key);
        return v && v->isString() ? std::optional<std::string>(*v->asString()) : std::nullopt;
    }
    std::optional<double> number(const std::string& key) const override {
        const Json* v = data_.find(key);
        if (v && v->isNumber()) return v->asDouble();
        if (v && v->isBool()) return *v->asBool() ? 1.0 : 0.0;
        return std::nullopt;
    }
    std::optional<bool> boolean(const std::string& key) const override {
        const auto v = number(key);
        return v ? std::optional<bool>(*v != 0) : std::nullopt;
    }
    void setString(const std::string& key, const std::string& value) override { set(key, value); }
    void setNumber(const std::string& key, double value) override { set(key, value); }
    void setBool(const std::string& key, bool value) override { set(key, value); }
    void remove(const std::string& key) override {
        if (Json::Object* members = data_.asObject()) {
            for (auto it = members->begin(); it != members->end(); ++it) {
                if (it->first == key) {
                    members->erase(it);
                    break;
                }
            }
        }
        save();
    }

private:
    std::string path_;
    Json data_;
    void set(const std::string& key, Json value) {
        data_.set(key, std::move(value));
        save();
    }
    void save() { writeFile(path_, data_.dump().value_or("{}")); }
};

}  // namespace

int main(int argc, char** argv) {
    const std::vector<std::string> args(argv, argv + argc);
    if (args.size() >= 2 && args[1] == "ctl") {
        if (const char* suite = std::getenv("COOLCAT_DEFAULTS_SUITE"); suite && *suite) {
            const std::string dataDir = std::getenv("COOLCAT_DATA_DIR") ? std::getenv("COOLCAT_DATA_DIR") : ".";
            Defaults::install(std::make_unique<FileDefaults>(dataDir + "/../" + suite + ".defaults.json"));
        }
        PetLibrary::shared().setBuiltInTexts(builtInPetJSON());
        AgentControlCLI::IO io;
        io.out = [](const std::string& text) { std::fwrite(text.data(), 1, text.size(), stdout); };
        io.err = [](const std::string& text) { std::fwrite(text.data(), 1, text.size(), stderr); };
        io.readStandardInput = [] {
            std::ostringstream buffer;
            buffer << std::cin.rdbuf();
            return buffer.str();
        };
        return AgentControlCLI::run(std::vector<std::string>(args.begin() + 2, args.end()), io);
    }
    if (args.size() < 3 || args[1] != "logic") {
        std::fprintf(stderr, "用法: agents-cpp logic <输出目录> | ctl <参数…>\n");
        return 2;
    }
    bootstrapCore();
    const std::string outDir = args[2];
    const std::string filesDir = outDir + "/files";
    fs::create_directories(fs::u8path(filesDir));
    runRelay();
    runTracker();
    runFocus();
    runMeeting();
    runFileKick(outDir);
    runInstaller(outDir, filesDir);
    runSnapshots(filesDir);
    return 0;
}
