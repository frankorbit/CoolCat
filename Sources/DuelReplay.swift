import AppKit

/// Local, read-only replay through the same resolver and panel as a cloud ticket.
/// No VisitService, cloud session, awards, wallet or challenge requests.
enum DuelReplay {
    static func play(_ file: String, me: Int) -> Int32 {
        _ = NSApplication.shared
        guard let screen = NSScreen.main,
            let bytes = try? Data(contentsOf: URL(fileURLWithPath: file), options: .mappedIfSafe),
            bytes.count < 512 * 1024,
            let ticket = try? JSONDecoder().decode(BattleTicket.self, from: bytes),
            let match = RankedArena.resolve(ticket, me: me),
            DuelTimeline(match) != nil
        else { return 2 }
        let panel = ArenaWindow()
        let unit = min(1.6, screen.visibleFrame.width / 640, screen.visibleFrame.height / 450)
        panel.show(match, time: 0, on: screen, unit: unit)
        defer { panel.orderOut(nil) }
        let clock = CACurrentMediaTime()
        var frames = 0
        var maxGap = 0.0
        var previous = 0.0
        var hits = Set<Int>()
        while true {
            let t = CACurrentMediaTime() - clock
            if t >= match.script.playbackDuration { break }
            autoreleasepool {
                panel.show(match, time: t, on: screen, unit: unit)
                panel.displayIfNeeded()
            }
            if t >= ArenaScript.openingEnd {
                guard panel.arenaView.duel?.picture != nil, panel.isVisible else { return 3 }
                if previous > 0 { maxGap = max(maxGap, t - previous) }
                previous = t
                frames += 1
                let at = match.script.playbackTime(t)
                for (i, hit) in match.script.strikes.enumerated() where at >= hit.time && at < hit.time + 0.09 {
                    hits.insert(i)
                }
            }
            let deadline = clock + (floor((CACurrentMediaTime() - clock) * 60) + 1) / 60
            RunLoop.main.run(until: Date(timeIntervalSinceNow: max(0.0001, deadline - CACurrentMediaTime())))
        }
        print(
            "ArenaWindow viewer=\(me) hits=\(hits.count)/\(match.script.strikes.count) frames=\(frames) maxGap=\(maxGap) result=\(match.resultLines)"
        )
        return hits.count == match.script.strikes.count ? 0 : 4
    }
}
