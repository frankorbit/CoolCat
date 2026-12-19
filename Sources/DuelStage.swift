import AppKit
import ArcadeArt

/// Scoped to one bout. No timers or independent media clocks, so a spectator
/// entering mid-round sees the same pose and never hears old contacts.
final class DuelStage {
    let timeline: DuelTimeline
    private let renderer: DuelRenderer
    private var sounds = [NSSound]()
    private(set) var picture: CGImage?
    private var lastTime: Double?

    init?(_ match: ArenaMatch) {
        guard let timeline = DuelTimeline(match), let renderer = DuelRenderer.acquire() else { return nil }
        self.timeline = timeline
        self.renderer = renderer
    }
    deinit { stop() }

    func stop() {
        for sound in sounds { sound.stop() }
        sounds.removeAll()
        lastTime = nil
    }

    func update(_ time: Double, audible: Bool) -> Bool {
        if time == lastTime { return picture != nil }
        guard let image = renderer.image(timeline.pose(at: time), mirrored: timeline.mirrored) else { return false }
        picture = image
        defer { lastTime = time }
        guard let previous = lastTime, audible, time > previous, time - previous < 0.16 else {
            stop()
            return true
        }
        sounds.removeAll { !$0.isPlaying }
        for sound in timeline.sounds where previous < sound.at && sound.at <= time {
            guard
                let url = Bundle.main.url(forResource: String(sound.file), withExtension: "wav", subdirectory: "Duel"),
                let fx = NSSound(contentsOf: url, byReference: false)
            else { continue }
            fx.volume = sound.volume
            sounds.append(fx)
            fx.play()
        }
        return true
    }

    func draw(_ time: Double, unit: CGFloat, width: CGFloat, in g: CGContext) {
        guard let picture else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.clip(to: CGRect(x: 0, y: 82.5 * unit, width: width, height: 337.5 * unit))
        let offset = riseExitY(time - timeline.script.awardEnd)
        g.translateBy(x: timeline.mirrored ? width : 0, y: (420 + offset) * unit)
        g.scaleBy(x: timeline.mirrored ? -1 : 1, y: -1)
        g.interpolationQuality = .high
        g.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: 337.5 * unit))
    }

    func title(_ time: Double, unit: CGFloat, in g: CGContext) {
        guard let cue = timeline.cue(at: time), let title = cue.title else { return }
        DuelLettering.draw(cue, name: title, time: time, end: min(cue.end, timeline.script.fightEnd),
                           unit: unit, in: g)
    }

    func impacts(_ time: Double, mine: ArenaScript.Side, unit: CGFloat, in g: CGContext) {
        let script = timeline.script
        for (i, strike) in script.strikes.enumerated() where time >= strike.time - 0.19 && time < strike.time + 0.39 {
            let event = script.report?.events[i]
            let parts = event?.parts ?? [.init(ms: Int((strike.time * 1000).rounded()), damage: strike.damage)]
            for (j, part) in parts.enumerated() {
                let age = time - Double(part.ms) / 1000
                if age < 0 || age >= 0.38 { continue }
                let miss = event?.miss == true
                let guardHit = event?.parry == true && j == parts.count - 1
                let strong = event?.crit == true
                let prefix = guardHit ? "格挡 " : strong && j == parts.count - 1 ? "暴击 " : ""
                let label = miss ? "闪避" : prefix + "−\(part.damage)"
                let right = strike.attacker == mine
                let x = 300 + (right ? 1 : -1) * (158 + Double(j) * 23 + age * 38)
                let y = 236 - Double(j) * 24 - 39 * age
                let color = miss || guardHit ? 0x8fffff : strong ? 0xffb147 : 0xffefcd
                let size = (strike.heavy ? 20.0 : 16.0) + 4 * exp(-age * 22)
                g.saveGState()
                g.setAlpha(min(1, (0.38 - age) / 0.13))
                FightFlourish.drawOutlined(
                    label, at: CGPoint(x: x * unit, y: y * unit), size: size * unit,
                    fill: CatRenderer.rgb(color), stroke: CatRenderer.rgb(0x251126),
                    angle: right ? -0.09 : 0.09, in: g)
                g.restoreGState()
            }
        }
    }
}
