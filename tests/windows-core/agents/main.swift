import AppKit

// tests/windows-core/agents 的 Swift 那一半：第四期「陪你干活」的纯逻辑跑一组固定的调用，逐行打印结果；
// C++ 那一半（main.cpp）跑一模一样的调用，run.sh 逐行比（数字差 0.05 以内）。要求逐字节一样的 JSON
// （hook 配置文件、状态文件、ctl 的输出）写进文件，run.sh 直接 diff。
// 和全部 Sources 一起编（除了 app 入口 main.swift）；ClaudeBridge / MeetingMonitor / FileKick 用 run.sh 里 sed 过的副本
// （放开 private init、把 stdin / 通知 / 设备探针 / 随机数换成这里的桩）。
//
// 用法：agents-swift logic <输出目录>      纯逻辑（stdout）+ JSON 文件（输出目录）
//       agents-swift ctl <参数…>           AgentControlCLI.run

enum AgentsTestHook {
    static var input = Data()
    static var posted: [String: String]?
    static var output = ""
}

enum MeetingTestProbe {
    static var ids: [String] = []
    static var mic: (active: Bool, app: String?) = (false, nil)
    static var camera = false
    static var now: CFTimeInterval = 0
}

func f(_ value: CGFloat) -> String { String(format: "%.4f", Double(value)) }
func d(_ value: Double) -> String { String(format: "%.4f", value) }
func opt(_ value: String?) -> String { value ?? "nil" }
func flag(_ value: Bool) -> String { value ? "1" : "0" }
func escaped(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: "\\n") }

// MARK: - ClaudeHookRelay

func runRelay() {
    print("# ClaudeHookRelay")
    let cases: [(CodingAgent, String?, String)] = [
        (.claude, nil, #"{"hook_event_name":"PreToolUse","session_id":"s1","tool_name":"Bash","cwd":"/Users/me/proj/"}"#),
        (.claude, nil, #"{"hook_event_name":"Notification","session_id":"s1","message":"Claude needs your PERMISSION to use Bash"}"#),
        (.claude, nil, #"{"hook_event_name":"Notification","session_id":"s1","message":"Claude is Waiting For Your Input"}"#),
        (.claude, nil, #"{"hook_event_name":"Notification","message":"Auth ok"}"#),
        (.claude, nil, #"{"hook_event_name":"Notification","notification_type":"idle_prompt","message":"permission"}"#),
        (.claude, nil, #"{"hook_event_name":"UserPromptSubmit","session_id":"s2","cwd":"/Users/me/项目","prompt":"secret"}"#),
        (.claude, nil, #"{"hook_event_name":"Stop","terminationReason":"USER_CANCELED","session_id":5,"cwd":"/"}"#),
        (.claude, nil, #"{"hook_event_name":"PostToolUse","toolCall":"x","tool_name":"Edit","cwd":"relative/dir"}"#),
        (.claude, nil, #"[1,2,3]"#),
        (.claude, nil, #"{"session_id":"s1"}"#),
        (.codex, nil, #"{"hook_event_name":"PermissionRequest","session_id":"x","tool_name":"shell","cwd":""}"#),
        (.codex, nil, #"{"hook_event_name":"Interrupt","session_id":"x","terminationReason":""}"#),
        (.agy, "PreToolUse", #"{"hookEventName":"PreToolUse","conversationId":"c1","toolCall":{"name":"run_command"},"workspacePaths":["","/w/a"]}"#),
        (.agy, "Stop", "not json"),
        (.agy, nil, ""),
        (.agy, "SessionStart", #"{"workspacePaths":[1,"/x"],"cwd":""}"#),
        (.agy, "PostToolUse", #"{"hookEventName":"PostToolUse","toolCall":{"name":7},"tool_name":"view_file"}"#),
        (.agy, "PreInvocation", #"{"conversationId":"c2","workspacePaths":["/w/b/"]}"#),
    ]
    for (agent, explicit, stdin) in cases {
        AgentsTestHook.input = Data(stdin.utf8)
        AgentsTestHook.posted = nil
        AgentsTestHook.output = ""
        ClaudeHookRelay.run(agent: agent, explicitEvent: explicit)
        let posted = AgentsTestHook.posted.map { info in
            info.keys.sorted().map { "\($0)=\(info[$0]!)" }.joined(separator: ",")
        } ?? "nil"
        print("relay", agent.rawValue, opt(explicit), "|", posted, "|", escaped(AgentsTestHook.output))
    }
}

// MARK: - ClaudeActivityTracker

func describe(_ status: ClaudeStatus) -> String {
    switch status {
    case .idle: return "idle"
    case .working(let tool, let sessions): return "working(\(tool ?? "nil"),\(sessions))"
    case .waiting(let kind): return "waiting(\(kind == .permission ? "permission" : "input"))"
    case .done: return "done"
    }
}

func describe(_ lines: [ClaudeSessionLine]) -> String {
    lines.map { line in
        let kind: String
        switch line.kind {
        case .working: kind = "working"
        case .waiting: kind = "waiting"
        case .done: kind = "done"
        }
        return "\(line.project)|\(line.detail)|\(kind)|\(line.elapsed.map(d) ?? "nil")|\(line.agent.rawValue)"
    }.joined(separator: " ; ")
}

func show(_ tracker: ClaudeActivityTracker, _ label: String, at now: Double,
          agents: Set<CodingAgent> = Set(CodingAgent.allCases)) {
    let status = tracker.status(now: now, agents: agents)
    let lines = tracker.lines(now: now, agents: agents)
    print(label, d(now), describe(status), "[", describe(lines), "]", flag(tracker.hasUnacknowledgedWaiting),
          d(tracker.lastEventTime))
}

func runTracker() {
    print("# ClaudeActivityTracker")
    // A：一个会话的工具、并行工具、权限等待、子代理不冲掉等待、搞定后收起
    var t = ClaudeActivityTracker()
    t.apply(event: "SessionStart", session: "s1", tool: nil, notificationType: nil, project: "app", now: 0)
    show(t, "A0", at: 0.5)
    t.apply(event: "UserPromptSubmit", session: "s1", tool: nil, notificationType: nil, now: 1)
    t.apply(event: "PreToolUse", session: "s1", tool: "Read", notificationType: nil, now: 2)
    show(t, "A1", at: 2.05)
    t.apply(event: "PostToolUse", session: "s1", tool: "Read", notificationType: nil, now: 2.1)
    show(t, "A2", at: 3)
    show(t, "A3", at: 5)
    t.apply(event: "PreToolUse", session: "s1", tool: "Bash", notificationType: nil, now: 6)
    t.apply(event: "PreToolUse", session: "s1", tool: "Edit", notificationType: nil, now: 6.5)
    t.apply(event: "PreToolUse", session: "s1", tool: "Bash", notificationType: nil, now: 6.7)
    show(t, "A4", at: 6.8)
    t.apply(event: "PostToolUse", session: "s1", tool: "Bash", notificationType: nil, now: 7)
    show(t, "A5", at: 7.1)
    t.apply(event: "PostToolUse", session: "s1", tool: "Bash", notificationType: nil, now: 7.2)
    t.apply(event: "PostToolUseFailure", session: "s1", tool: "Bash", notificationType: nil, now: 7.3)
    show(t, "A6", at: 7.4)
    t.apply(event: "Notification", session: "s1", tool: nil, notificationType: "permission_prompt", now: 9)
    show(t, "A7", at: 9.5)
    t.apply(event: "PreToolUse", session: "s1", tool: "Grep", notificationType: nil, now: 10)
    t.apply(event: "PostToolUse", session: "s1", tool: "Grep", notificationType: nil, now: 10.5)
    show(t, "A8", at: 10.6)
    t.apply(event: "PostToolUse", session: "s1", tool: "Edit", notificationType: nil, now: 11)
    show(t, "A9", at: 11.2)
    t.apply(event: "Notification", session: "s1", tool: nil, notificationType: "auth_success", now: 11.5)
    t.apply(event: "Whatever", session: "s1", tool: nil, notificationType: nil, now: 11.6)
    t.apply(event: "Stop", session: "s1", tool: nil, notificationType: nil, now: 12)
    show(t, "A10", at: 13)
    show(t, "A11", at: 15.3)
    t.apply(event: "SessionEnd", session: "s1", tool: nil, notificationType: nil, now: 16)
    show(t, "A12", at: 16)

    // B：几个助手、几个会话，排序和按助手过滤
    t = ClaudeActivityTracker()
    t.apply(event: "UserPromptSubmit", session: "s1", tool: nil, notificationType: nil, project: "web", now: 100)
    t.apply(event: "UserPromptSubmit", session: "s1", tool: nil, notificationType: nil, project: "srv", agent: .codex, now: 101)
    t.apply(event: "PreToolUse", session: "s1", tool: "shell", notificationType: nil, agent: .codex, now: 102)
    t.apply(event: "PreInvocation", session: "c9", tool: nil, notificationType: nil, project: "", agent: .agy, now: 103)
    t.apply(event: "PreToolUse", session: "c9", tool: "ask_question", notificationType: nil, agent: .agy, now: 104)
    t.apply(event: "PermissionRequest", session: "s2", tool: "apply_patch", notificationType: nil, project: "ops", agent: .codex, now: 105)
    t.apply(event: "UserPromptSubmit", session: "s3", tool: nil, notificationType: nil, project: "docs", now: 99)
    t.apply(event: "PreToolUse", session: "s3", tool: "mcp__github__create_pr", notificationType: nil, now: 106)
    show(t, "B0", at: 107)
    show(t, "B1", at: 107, agents: [.claude])
    show(t, "B2", at: 107, agents: [.codex])
    show(t, "B3", at: 107, agents: [.agy, .claude])
    show(t, "B4", at: 107, agents: [])
    t.apply(event: "PostToolUse", session: "s2", tool: "apply_patch", notificationType: nil, agent: .codex, now: 108)
    t.apply(event: "PostToolUse", session: "c9", tool: "ask_question", notificationType: nil, agent: .agy, now: 109)
    show(t, "B5", at: 110)
    t.apply(event: "Interrupt", session: "s1", tool: nil, notificationType: nil, agent: .codex, now: 111)
    t.apply(event: "Stop", session: "c9", tool: nil, notificationType: nil, terminationReason: "USER_CANCELED", agent: .agy, now: 112)
    t.apply(event: "SessionStart", session: "s3", tool: nil, notificationType: nil, now: 113)
    show(t, "B6", at: 113)

    // C：回应弹窗（太早不算、挑过选项再回车算不确定、拒绝、等回复被回应、等回复 5 分钟收起）
    t = ClaudeActivityTracker()
    t.apply(event: "UserPromptSubmit", session: "p", tool: nil, notificationType: nil, project: "p", now: 0)
    t.apply(event: "PreToolUse", session: "p", tool: "Bash", notificationType: nil, now: 1)
    t.apply(event: "Notification", session: "p", tool: nil, notificationType: "permission_prompt", now: 2)
    t.acknowledgeWaiting(userActionAt: 2.5, response: .approve)
    show(t, "C0", at: 2.5)
    t.noteSelectionNavigation(at: 3)
    t.acknowledgeWaiting(userActionAt: 4, response: .approve)
    show(t, "C1", at: 4)
    show(t, "C2", at: 4 + 599)
    show(t, "C3", at: 4 + 600)
    t.apply(event: "UserPromptSubmit", session: "q", tool: nil, notificationType: nil, project: "q", now: 700)
    t.apply(event: "Notification", session: "q", tool: nil, notificationType: "permission_prompt", now: 701)
    t.apply(event: "Notification", session: "p", tool: nil, notificationType: "elicitation_dialog", now: 702)
    t.acknowledgeWaiting(userActionAt: 703, response: .reject)
    show(t, "C4", at: 703)
    t.acknowledgeWaiting(userActionAt: 704, response: .approve)
    show(t, "C5", at: 704)
    t.apply(event: "Notification", session: "q", tool: nil, notificationType: "idle_prompt", now: 800)
    show(t, "C6", at: 1100)
    show(t, "C7", at: 1100.5)
    t.apply(event: "Notification", session: "q", tool: nil, notificationType: "permission_prompt", now: 1200)
    show(t, "C8", at: 5000)
    t.acknowledgeWaiting(userActionAt: 5001, response: .uncertain)
    show(t, "C9", at: 5001)

    // D：按 Esc 打断（3 秒内没新事件才算）、过期兜底
    t = ClaudeActivityTracker()
    t.apply(event: "UserPromptSubmit", session: "e1", tool: nil, notificationType: nil, project: "e1", now: 10)
    t.apply(event: "UserPromptSubmit", session: "e2", tool: nil, notificationType: nil, project: "e2", now: 9)
    t.userPressedEscape(at: 11)
    show(t, "D0", at: 13)
    show(t, "D1", at: 14.5)
    t.apply(event: "UserPromptSubmit", session: "e1", tool: nil, notificationType: nil, now: 20)
    t.userPressedEscape(at: 21)
    t.apply(event: "PreToolUse", session: "e1", tool: "Glob", notificationType: nil, now: 22)
    show(t, "D2", at: 25)
    show(t, "D3", at: 22 + 3599)
    show(t, "D4", at: 22 + 3600)
    show(t, "D5", at: 9 + 600)

    // E：工具名 → 中文动作，耗时格式
    print("# labels")
    for tool in [nil, "Bash", "KillShell", "exec_command", "Edit", "write_to_file", "Read", "view_file", "Grep",
                 "find_by_name", "WebSearch", "browser_subagent", "Task", "swarm", "TodoWrite", "exit_plan_mode",
                 "AskUserQuestion", "call_mcp_tool", "browser_click", "mcp__github__create_pr", "mcp__solo",
                 "mcp_jira_search", "mcp__", "mcp_", "mcp__x__", "CustomThing", "工具"] as [String?] {
        print("label", opt(tool), ClaudeActivityTracker.label(forTool: tool))
    }
    for seconds in [-5.0, 0, 0.9, 59.9, 60, 61, 3599, 3600, 3661, 7325.7, 360_000] {
        print("elapsed", d(seconds), ClaudeActivityTracker.formatElapsed(seconds))
    }
}

// MARK: - FocusTimer

func describe(_ events: [FocusTimer.Event]) -> String {
    events.map { event -> String in
        switch event {
        case .focusDone(let count, let rest): return "focusDone(\(count),\(rest))"
        case .restDone: return "restDone"
        }
    }.joined(separator: ",")
}

func show(_ timer: FocusTimer, _ label: String, at now: Double) {
    print(label, timer.phase.apiName, d(timer.startedAt), d(timer.endsAt), d(timer.focusDuration), timer.completedToday,
          timer.day, flag(timer.isRunning), d(timer.remaining(now: now)), d(timer.fractionLeft(now: now)))
}

func runFocus() {
    print("# FocusTimer")
    print("choices", FocusTimer.choices.map(String.init).joined(separator: ","), FocusTimer.longRestEvery)
    var timer = FocusTimer(day: "2026-01-01", completedToday: 3)
    show(timer, "F0", at: 0)
    timer.startFocus(duration: 1500, now: 0)
    show(timer, "F1", at: 100)
    print("F2", describe(timer.update(now: 1499, today: "2026-01-01")))
    print("F3", describe(timer.update(now: 1500, today: "2026-01-01")))
    show(timer, "F4", at: 1600)
    print("F5", describe(timer.update(now: 2399, today: "2026-01-01")))
    print("F6", describe(timer.update(now: 2400, today: "2026-01-01")))
    show(timer, "F7", at: 2400)
    timer.startFocus(duration: 60, now: 5000)
    print("F8", describe(timer.update(now: 10000, today: "2026-01-01")))
    show(timer, "F9", at: 10000)
    timer.restDuration = 90
    timer.startFocus(duration: 0, now: 20000)
    show(timer, "F10", at: 20000.5)
    print("F11", describe(timer.update(now: 20001, today: "2026-01-02")))
    timer.skipRest(now: 20010)
    show(timer, "F12", at: 20010)
    timer.restDuration = 29
    print("F13", describe(timer.update(now: 20011, today: "2026-01-02")))
    timer.skipRest(now: 20020)
    show(timer, "F14", at: 20020)
    timer.skipRest(now: 20030)
    show(timer, "F15", at: 20030)
    timer.stop()
    show(timer, "F16", at: 20031)
    timer.skipRest(now: 20032)
    show(timer, "F17", at: 20032)
    print("F18", describe(timer.update(now: 99999, today: "2026-01-03")))
    show(timer, "F19", at: 99999)
    for seconds in [0, 0.2, 59.01, 60, 1499.5, 1500, 3599.2, 3600, 3725.3, 86399] as [Double] {
        print("clock", d(seconds), FocusTimer.clock(seconds))
    }
}

// MARK: - MeetingMonitor

func runMeeting() {
    print("# MeetingMonitor")
    let lists: [[String]] = [
        [], ["com.apple.Siri.agent"], ["us.zoom.xos"], ["com.google.Chrome.helper"], ["com.foo.bar"],
        ["com.apple.corespeech", "com.tencent.meeting"], ["com.microsoft.teams2", "us.zoom.xos"],
        ["com.brave.Browser"], ["com.apple.controlcenter", "com.apple.dictation"], ["COM.TENCENT.XINWECHAT"],
        ["company.thebrowser.Browser"], ["com.electron.lark", "ru.keepcoder.Telegram"],
    ]
    for ids in lists {
        MeetingTestProbe.ids = ids
        let reading = MeetingMonitor.detectMic()
        print("mic", ids.joined(separator: ","), flag(reading.active), opt(reading.app))
    }
    let monitor = MeetingMonitor()
    var changes = 0
    monitor.onChange = { _ in changes += 1 }
    let script: [(Bool, String?, Bool)] = [
        (false, nil, false), (true, "Zoom", false), (true, "Zoom", false), (true, nil, true), (true, nil, true),
        (false, nil, true), (true, nil, false), (false, nil, false), (false, nil, false), (false, nil, false),
        (false, nil, false), (true, nil, true), (true, "Teams", true), (true, "Teams", true), (true, nil, false),
        (true, nil, false), (true, nil, false), (false, nil, false), (false, nil, false), (false, nil, false),
        (false, nil, false),
    ]
    for (index, step) in script.enumerated() {
        MeetingTestProbe.now = 1.5 * Double(index)
        MeetingTestProbe.mic = (step.0, step.1)
        MeetingTestProbe.camera = step.2
        monitor.poll()
        let s = monitor.state
        print("poll", d(MeetingTestProbe.now), flag(s.micActive), opt(s.micApp), flag(s.cameraActive), changes)
    }
}

// MARK: - FileKick

func describe(_ phase: KickedFile.Phase) -> String {
    switch phase {
    case .popping: return "popping"
    case .falling: return "falling"
    case .resting(let id): return "resting(\(id))"
    case .flying: return "flying"
    case .gone: return "gone"
    }
}

func show(_ file: KickedFile, _ label: String, surfaces: [RoamSurface], floor: RoamSurface, time: CGFloat) {
    let target = file.kickTarget(surfaces: surfaces, floor: floor, minWidth: 200)
    let targetText = target.map { "\($0.surfaceID),\(f($0.x)),\(f($0.halfWidth)),\(flag($0.ready))" } ?? "nil"
    print(label, describe(file.phase), f(file.pos.x), f(file.pos.y), f(file.angle), f(file.phaseTime), f(file.scale),
          f(file.opacity), f(file.center.x), f(file.center.y), f(file.displayAngle(nervous: true, time: time)),
          flag(file.canCancel), flag(file.onlyFloor), targetText, file.trail.count,
          file.impact.map { "\(f($0.x)),\(f($0.y))" } ?? "nil")
}

func runFileKick(_ dir: String) {
    print("# KickedFile")
    let floor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 0)
    var surfaces = [RoamSurface(id: 9, minX: 300, maxX: 700, y: 400), RoamSurface(id: 17, minX: 380, maxX: 460, y: 600),
                    RoamSurface(id: 25, minX: 900, maxX: 1300, y: 300)]
    let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
    var file = KickedFile(center: CGPoint(x: 420, y: 760), size: 58)
    var time: CGFloat = 0
    let dt: CGFloat = 1.0 / 60
    for frame in 0..<150 {
        file.update(dt: dt, surfaces: surfaces, floor: floor, minWidth: 200, bounds: bounds)
        time += dt
        if frame % 5 == 0 { show(file, "k\(frame)", surfaces: surfaces, floor: floor, time: time) }
    }
    // 窗口挪了：跟着走；窗口没了：接着往下掉
    surfaces[0] = RoamSurface(id: 9, minX: 340, maxX: 740, y: 420)
    for frame in 0..<10 {
        file.update(dt: dt, surfaces: surfaces, floor: floor, minWidth: 200, bounds: bounds)
        if frame % 3 == 0 { show(file, "m\(frame)", surfaces: surfaces, floor: floor, time: time) }
    }
    file.dropToFloor()
    for frame in 0..<80 {
        file.update(dt: dt, surfaces: surfaces, floor: floor, minWidth: 200, bounds: bounds)
        if frame % 8 == 0 { show(file, "d\(frame)", surfaces: surfaces, floor: floor, time: time) }
    }
    file.kick(angle: 0.9, dir: 1, speed: 1700, spin: 11)
    for frame in 0..<260 {
        file.update(dt: dt, surfaces: surfaces, floor: floor, minWidth: 200, bounds: bounds)
        if frame % 10 == 0 || file.isGone { show(file, "f\(frame)", surfaces: surfaces, floor: floor, time: time) }
        if file.isGone { break }
    }
    print("ghosts", file.trail.map { "\(f($0.center.x)),\(f($0.center.y)),\(f($0.angle)),\(f($0.scale))" }.joined(separator: ";"))
    var cancelled = KickedFile(center: CGPoint(x: 1000, y: 500), size: 40)
    for _ in 0..<40 { cancelled.update(dt: dt, surfaces: surfaces, floor: floor, minWidth: 200, bounds: bounds) }
    show(cancelled, "c0", surfaces: surfaces, floor: floor, time: 0)
    cancelled.cancel()
    cancelled.kick(angle: 1, dir: -1, speed: 100, spin: 1)
    for frame in 0..<25 {
        cancelled.update(dt: dt, surfaces: surfaces, floor: floor, minWidth: 200, bounds: bounds)
        if frame % 6 == 0 { show(cancelled, "c\(frame + 1)", surfaces: surfaces, floor: floor, time: 0) }
    }
    // 掉在很窄的窗口上（clampX 取中间）、宽窗口两端夹住
    var narrow = KickedFile(center: CGPoint(x: 395, y: 800), size: 100)
    for _ in 0..<120 { narrow.update(dt: dt, surfaces: surfaces, floor: floor, minWidth: 60, bounds: bounds) }
    print("narrow", describe(narrow.phase), f(narrow.pos.x), f(narrow.pos.y))
    var edge = KickedFile(center: CGPoint(x: 1299, y: 800), size: 50)
    for _ in 0..<120 { edge.update(dt: dt, surfaces: surfaces, floor: floor, minWidth: 60, bounds: bounds) }
    print("edge", describe(edge.phase), f(edge.pos.x), f(edge.pos.y))

    print("# FileKickOrder")
    let candidates: [(id: Int, spot: CGPoint)] = [(3, CGPoint(x: 100, y: 0)), (5, CGPoint(x: 400, y: 300)),
                                                    (7, CGPoint(x: -100, y: 0)), (9, CGPoint(x: 100, y: 0))]
    for cat in [CGPoint(x: 0, y: 0), CGPoint(x: 390, y: 200), CGPoint(x: 100, y: 0), CGPoint(x: -1000, y: 50)] {
        print("nearest", f(cat.x), f(cat.y), FileKickOrder.nearest(candidates, to: cat).map(String.init) ?? "nil")
    }
    print("nearest-empty", FileKickOrder.nearest([], to: .zero).map(String.init) ?? "nil")
    for count in [0, 1, 2, 5] {
        let spots = FileKickOrder.clusterSpots(count: count, around: CGPoint(x: 500, y: 320), size: 46)
        print("cluster", count, spots.map { "\(f($0.x)),\(f($0.y))" }.joined(separator: ";"))
    }

    print("# FileKickRules")
    let home = URL(fileURLWithPath: dir + "/home")
    let app = URL(fileURLWithPath: dir + "/home/Apps/CoolCat.app")
    func path(_ p: String) -> URL { URL(fileURLWithPath: p.hasPrefix("/") ? p : dir + "/" + p) }
    let cases: [[URL]] = [
        [],
        [path("home/a.txt")],
        [path("home/a.txt"), path("home/sub/b.txt")],
        [path("home/./sub/../a.txt")],
        [path("home/missing.txt")],
        [path("home/a.txt"), path("home/missing2.txt")],
        [URL(string: "https://example.com/a.txt")!],
        [path("home")],
        [path("home/Desktop")],
        [path("home/Downloads/")],
        [path("home/Library")],
        [path("home/.Trash")],
        [path("home/.Trash/old.txt")],
        [path("home/vol/.Trashes/501/x.txt")],
        [path("home/Apps/CoolCat.app")],
        [path("home/Apps/CoolCat.app/Contents")],
        [path("/System")],
        [path("/private")],
        [path("/usr")],
        [path("home/Desktop/note.txt")],
    ]
    // 临时目录在 /private/var 下：standardizedFileURL 会去掉 /private，两种写法都换成 $DIR
    func shown(_ p: String) -> String {
        var text = p.replacingOccurrences(of: dir, with: "$DIR")
        if dir.hasPrefix("/private/") { text = text.replacingOccurrences(of: String(dir.dropFirst(8)), with: "$DIR") }
        return text
    }
    for urls in cases {
        let names = urls.map { $0.isFileURL ? shown($0.path) : $0.absoluteString }
        switch FileKickRules.validate(urls, home: home, app: app) {
        case .success(let valid):
            print("rules", names.joined(separator: ","), "ok", valid.map { shown($0.path) }.joined(separator: ","))
        case .failure(let reason):
            print("rules", names.joined(separator: ","), "fail", reason.message)
        }
    }
}

// MARK: - AgentHookInstaller

func installerFor(_ agent: CodingAgent, _ url: URL) -> AgentHookInstaller {
    let base = AgentHookInstaller.installer(for: agent)
    return AgentHookInstaller(agent: agent, settingsURL: url, displayPath: base.displayPath, events: base.events,
                              toolEvents: base.toolEvents, timeouts: base.timeouts, statusMessage: base.statusMessage,
                              format: base.format, presenceURLs: [])
}

func stateName(_ state: HookInstallState) -> String {
    switch state {
    case .notInstalled: return "notInstalled"
    case .installed: return "installed"
    case .outdated: return "outdated"
    }
}

func errorName(_ error: Error) -> String {
    guard let error = error as? AgentHookInstaller.InstallError else { return "other" }
    switch error {
    case .unreadableSettings: return "unreadableSettings"
    case .writeFailed: return "writeFailed"
    case .translocated: return "translocated"
    case .unexpectedShape: return "unexpectedShape: " + (error.errorDescription ?? "")
    }
}

func snapshotFile(_ url: URL, to out: String) {
    let fm = FileManager.default
    if let data = fm.contents(atPath: url.path) {
        fm.createFile(atPath: out, contents: data)
    } else {
        fm.createFile(atPath: out, contents: Data("<missing>".utf8))
    }
}

func runInstaller(_ dir: String, files: String) {
    print("# AgentHookInstaller")
    let inputs: [(String, String?)] = [
        ("missing", nil),
        ("empty", ""),
        ("blank", " \n\t\r\n"),
        ("user", """
        {"model":"opus","env":{"PATH":"/usr/bin:/bin","中文键":"值\\t带制表符"},"numbers":[0.1,1.5,3.0,100,-7,1e3,2.5e-3],
         "hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"/usr/local/bin/guard.sh","timeout":30}]}],
                  "Stop":[],"Custom":"keep me","Notification":[{"hooks":"not-an-array"}],
                  "SessionEnd":[{"hooks":[{"type":"command","command":"'/Applications/KuroCat.app/Contents/MacOS/KuroCat' --claude-hook; exit 0"}]}]},
         "permissions":{"allow":["Bash(ls:*)"],"deny":[]},"nested":{"empty":{},"flag":true,"nothing":null}}
        """),
        ("agyUser", """
        {"other":{"enabled":true,"Stop":[{"type":"command","command":"x"}]},"coolcat":{"enabled":false}}
        """),
        ("invalid", "{\"hooks\": {,}"),
        ("array", "[1,2]"),
        ("hooksNotObject", "{\"hooks\":[1]}"),
        ("eventNotArray", "{\"hooks\":{\"Stop\":{\"a\":1}}}"),
    ]
    let exeA = "/Applications/Cool Cat's/CoolCat.app/Contents/MacOS/CoolCat"
    let exeB = "/Applications/CoolCat.app/Contents/MacOS/CoolCat"
    for agent in CodingAgent.allCases {
        for (name, text) in inputs {
            let caseDir = "\(dir)/hooks/\(agent.rawValue)-\(name)"
            try? FileManager.default.createDirectory(atPath: caseDir, withIntermediateDirectories: true)
            let url = URL(fileURLWithPath: caseDir + "/settings.json")
            if let text { FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8)) }
            let installer = installerFor(agent, url)
            let tag = "\(agent.rawValue)-\(name)"
            setenv("COOLCAT_TEST_EXE", exeA, 1)
            print("hook", tag, "present", flag(installer.isAgentPresent), "command", installer.hookCommand)
            print("hook", tag, "state0", stateName(installer.state()))
            do {
                try installer.install()
                print("hook", tag, "install ok", stateName(installer.state()))
            } catch {
                print("hook", tag, "install", errorName(error))
            }
            snapshotFile(url, to: "\(files)/\(tag)-1-install.json")
            snapshotFile(url.appendingPathExtension("coolcat-backup"), to: "\(files)/\(tag)-1-backup.json")
            try? installer.install()
            snapshotFile(url, to: "\(files)/\(tag)-2-reinstall.json")
            setenv("COOLCAT_TEST_EXE", exeB, 1)
            print("hook", tag, "moved", stateName(installer.state()))
            installer.repairIfOutdated()
            print("hook", tag, "repaired", stateName(installer.state()))
            snapshotFile(url, to: "\(files)/\(tag)-3-repaired.json")
            do {
                try installer.uninstall()
                print("hook", tag, "uninstall ok", stateName(installer.state()))
            } catch {
                print("hook", tag, "uninstall", errorName(error))
            }
            snapshotFile(url, to: "\(files)/\(tag)-4-uninstalled.json")
            try? installer.uninstall()
            snapshotFile(url, to: "\(files)/\(tag)-5-uninstalled-again.json")
        }
        for event in installerFor(agent, URL(fileURLWithPath: "/x")).events {
            print("hook", agent.rawValue, "event", event, installerFor(agent, URL(fileURLWithPath: "/x")).hookCommand(for: event))
        }
    }
}

// MARK: - State snapshot, control message, schema

func writeJSON<T: Encodable>(_ value: T, to path: String, newline: Bool = true) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard var data = try? encoder.encode(value) else {
        FileManager.default.createFile(atPath: path, contents: Data("<encode failed>".utf8))
        return
    }
    if newline { data.append(0x0A) }
    FileManager.default.createFile(atPath: path, contents: data)
}

func runSnapshots(_ files: String) {
    print("# CatStateSnapshot")
    let classic = CatStateSnapshot.buildAppearance(catName: "  小黑\n", coat: .siamese, eye: .iceCyan,
                                                   keyboard: .midnightHacker, accessory: .bell, scale: 1.2345,
                                                   pet: nil, isBuiltInPet: false)
    let pet = PetLibrary.shared.pet(id: "orange-tabby")!
    let petLook = CatStateSnapshot.buildAppearance(catName: "", coat: pet.style.baseCoat, eye: .softAmber,
                                                   keyboard: .retroCream, accessory: .none, scale: 0.85, pet: pet,
                                                   isBuiltInPet: true)
    let custom = CatStateSnapshot.buildAppearance(catName: "这是一个非常非常长的猫咪名字超过十二个字", coat: .orangeWhite,
                                                  eye: .warmAmber, keyboard: .classicMilk, accessory: .shades, scale: 2,
                                                  pet: pet, isBuiltInPet: false)
    for (index, look) in [classic, petLook, custom].enumerated() {
        print("appearance", index, look.displayName, look.mode, look.eyeThemeTitle, d(look.scale))
    }
    let activity = CatStateSnapshot.Activity(
        visible: true, mode: "roaming", roamPose: RoamPose.knockTap.apiName, holdingSign: false, dancing: true,
        danceMove: DanceMove.raiseTheRoof.apiName, idleAction: IdleAction.slowBlink.apiName, listening: true,
        inMeeting: false, micActive: false, cameraActive: true, sleepy: false,
        focus: .init(phase: FocusTimer.Phase.focusing.apiName, remainingSeconds: 1234, completedToday: 2),
        codingAgents: [
            .init(agent: "claude", project: "web/app", status: "working", detail: "跑命令", elapsedSeconds: 75),
            .init(agent: "codex", project: "srv", status: "waiting", detail: "等你批准", elapsedSeconds: nil),
        ],
        visitorsCount: 1)
    let bond = CatStateSnapshot.BondState(level: 3, title: "好朋友", points: 420, nextLevelPoints: 600, petsTotal: 77,
                                          fedToday: 2, feedDailyLimit: 6)
    let running = CatStateSnapshot(running: true, pid: 4242, updatedAt: "2026-12-02T08:30:00Z", appearance: classic,
                                   activity: activity, bond: bond)
    let stopped = CatStateSnapshot(running: false, pid: nil, updatedAt: "2026-12-02T08:31:05Z", appearance: petLook,
                                   activity: nil, bond: nil)
    var maxed = bond
    maxed.nextLevelPoints = nil
    let custom2 = CatStateSnapshot(running: true, pid: -1, updatedAt: "x", appearance: custom, activity: nil, bond: maxed)
    writeJSON(running, to: files + "/state-running.json")
    writeJSON(stopped, to: files + "/state-stopped.json")
    writeJSON(custom2, to: files + "/state-custom.json")

    var message = AgentControlMessage()
    writeJSON(message, to: files + "/message-empty.json")
    message = AgentControlMessage(reloadPets: true, invalidatedPetID: "mint", selectClassicCoat: "siamese",
                                  selectPetID: nil, catName: "a/b", accessory: "bell", eyeTheme: "iceCyan",
                                  keyboardTheme: "retroCream", scale: 1.25)
    writeJSON(message, to: files + "/message-full.json")
    writeJSON(PetSpecSchema.build(), to: files + "/schema.json")

    print("# parsers")
    for raw in ["classicBlack", " SIAMESE \n", "美短（银虎斑加白）", "橘白", "orangewhite", "暹罗", "nope", ""] {
        print("coat", "[\(raw)]", CatCoatTheme.parse(raw)?.apiName ?? "nil")
    }
    for raw in ["iceCyan", "ICECYAN", "冰晶浅蓝", "referencehazel", "nope"] {
        print("eye", "[\(raw)]", EyeColorTheme.parse(raw)?.apiName ?? "nil")
    }
    for raw in ["retroCream", "MIDNIGHTHACKER", "经典奶白暖黄 (原版)", "nope"] {
        print("keyboard", "[\(raw)]", KeyboardTheme.parse(raw)?.apiName ?? "nil")
    }
    for raw in ["bell", " Shades ", "NONE", "hat"] {
        print("accessory", "[\(raw)]", CatAccessory.parse(raw)?.rawValue ?? "nil")
    }
    for coat in CatCoatTheme.allCases { print("signature", coat.apiName, coat.signatureEye.apiName) }
    let poses: [RoamPose] = [.stand, .walk, .run, .crouch, .air, .land, .sit, .peek, .stalk, .wiggle, .climb, .sign, .curl,
                             .pawShake, .bodyShake, .knockTap, .kick]
    for pose in poses { print("pose", pose.apiName) }
    for move in DanceMove.allCases { print("dance", move.apiName) }
    for action in IdleAction.allCases { print("idle", action.apiName) }
}

// MARK: - Entry

let arguments = CommandLine.arguments
if arguments.count >= 2 && arguments[1] == "ctl" {
    AgentControlCLI.run(arguments: Array(arguments.dropFirst(2)))
}
guard arguments.count >= 3, arguments[1] == "logic" else {
    FileHandle.standardError.write(Data("用法: agents-swift logic <输出目录> | ctl <参数…>\n".utf8))
    exit(2)
}
let outDir = arguments[2]
let filesDir = outDir + "/files"
try? FileManager.default.createDirectory(atPath: filesDir, withIntermediateDirectories: true)
runRelay()
runTracker()
runFocus()
runMeeting()
runFileKick(outDir)
runInstaller(outDir, files: filesDir)
runSnapshots(filesDir)
