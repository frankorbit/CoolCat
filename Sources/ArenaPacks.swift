import AppKit

/// Main-thread catalogue of validated packs. The visitor downloader performs
/// network, hashing, decoding and atomic cache updates on its utility queue.
final class ArenaLibrary {
    static let shared = ArenaLibrary(store: VisitPackStore(
        remote: CloudVisitClient.website.appendingPathComponent("static/arena-packs/v1"),
        bundled: Bundle.main.resourceURL?.appendingPathComponent("ArenaPacks"),
        directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ai.today.coolcat/arena-packs/v1"), kind: .arena, provider: NativePackArt.frame))
    let store: VisitPackStore
    private let available = NSCache<NSString, VisitPack>()

    init(store: VisitPackStore) {
        self.store = store
        available.countLimit = 4
    }

    static func pet(_ card: CatProfile?) -> String? { card?.petSpec?.id ?? card?.petID }

    func prepare(_ cards: CatProfile..., resources: [ArenaSkillPlan.Resource]? = nil) {
        for id in Set(cards.compactMap(Self.pet)) {
            let revision = resources?.prefix(2).first { $0.pet == id }?.revision
            load(id, revision: revision)
        }
    }

    func load(_ id: String, revision: Int? = nil, publish: ((VisitPack?) -> Void)? = nil) {
        store.load(id: id, requestedRevision: revision) { [weak self] pack in
            if let pack { self?.available.setObject(pack, forKey: id as NSString) }
            publish?(pack)
        }
    }

    // Offline match previews must use the same packaged art as a fresh install.
    func preloadBundled(_ id: String) {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("ArenaPacks"),
              let data = try? Data(contentsOf: dir.appendingPathComponent("index.json")),
              let entries = try? JSONDecoder().decode([String: VisitPack.Entry].self, from: data),
              let entry = entries[id], entry.valid,
              let pack = VisitPack.bundled(in: dir, id: id, entry: entry, kind: .arena, provider: NativePackArt.frame) else { return }
        available.setObject(pack, forKey: id as NSString)
    }

    func snapshot(_ match: ArenaMatch) -> [String: VisitPack] {
        var result = [String: VisitPack]()
        for id in [Self.pet(match.leftCat ?? match.localCard), Self.pet(match.opponent)].compactMap({ $0 }) {
            result[id] = available.object(forKey: id as NSString)
        }
        return result
    }
}

/// A bout holds strong references to its immutable revision, even across a cache upgrade.
/// A remote player may finish preloading during the introduction, never mid-combo.
final class ArenaPlayback {
    let plan: ArenaSkillPlan
    private(set) var packs: [String: VisitPack]
    private let library: ArenaLibrary
    private var pending: Bool
    private let prelude: Bool
    private var pinned = [String: VisitPack]()

    init(host match: ArenaMatch, library: ArenaLibrary = .shared) {
        self.library = library
        prelude = false
        packs = library.snapshot(match)
        plan = Self.makePlan(match, packs: packs)
        pending = false
    }

    init(receiving plan: ArenaSkillPlan, library: ArenaLibrary = .shared, prelude: Bool = false,
         previous: ArenaPlayback? = nil) {
        self.prelude = prelude
        self.library = library
        self.plan = plan
        packs = [:]
        if let previous, previous.plan.resources == plan.resources { pinned = previous.packs }
        pending = plan.resources.count <= 2 && plan.casts.count <= 7
    }

    private static func makePlan(_ match: ArenaMatch, packs: [String: VisitPack]) -> ArenaSkillPlan {
        let resources = packs.values.sorted { $0.id < $1.id }.map {
            ArenaSkillPlan.Resource(pet: $0.id, revision: $0.entry.revision, sha256: $0.entry.sha256)
        }
        // Native choreography needs no asset reference. Keep legacy peers' pack plans identical.
        let casts = SiameseArena(match, packs: packs, nativeEffects: false).cues.compactMap { cue -> ArenaSkillPlan.Cast? in
            guard let clip = cue.clip else { return nil }
            return .init(challenger: cue.side == .challenger, id: clip.id,
                         hitMS: Int((cue.hit * 1000).rounded()), damageWeight: clip.damageWeight)
        }
        return ArenaSkillPlan(resources: resources, casts: casts)
    }

    @discardableResult
    func resolve(_ match: ArenaMatch, time: Double) -> Bool {
        guard pending else { return false }
        let local = library.snapshot(match)
        var selected = [String: VisitPack]()
        for ref in plan.resources {
            guard let pack = pinned[ref.pet] ?? local[ref.pet], pack.entry.revision == ref.revision,
                  pack.entry.sha256 == ref.sha256 else {
                if time >= ArenaScript.introEnd { pending = false }
                return false
            }
            selected[ref.pet] = pack
        }
        pending = false
        // A peer cannot move hits, inject text/coordinates, or reference another pet.
        let expected = Self.makePlan(match, packs: selected)
        guard expected.resources == plan.resources,
              prelude ? plan.casts.isEmpty : expected.casts == plan.casts else { return false }
        packs = selected
        return true
    }

    func pack(for side: ArenaScript.Side, match: ArenaMatch) -> VisitPack? {
        let card = side == match.mySide ? match.leftCat ?? match.localCard : match.opponent
        return ArenaLibrary.pet(card).flatMap { packs[$0] }
    }
}

extension SiameseArena.Moment {
    /// Contact is an explicit frame, so variable-length windups cannot move a hit.
    func drawLayer(_ pack: VisitPack, back: Bool, art: SiameseArenaArt) {
        guard let clip = cue.clip, let name = back ? clip.back : clip.front else { return }
        let contact = CGFloat(clip.contact) / CGFloat(pack.count(name) - 1)
        let progress = contact + u * (u < 0 ? contact : 1 - contact)
        pack.drawArena(name, progress: progress, layout: art.layout, facing: art.facing, in: art.g)
        if !back, let dress = art.dress, let rows = clip.anchors, !rows.isEmpty {
            let index = Int((min(1, max(0, progress)) * CGFloat(rows.count - 1)).rounded())
            dress.drawPack(rows[index], in: art)
        }
    }
}

extension VisitPack {
    func drawArena(_ name: String, progress: CGFloat, layout: ArenaArt.Layout, facing: CGFloat, in g: CGContext) {
        guard let frame = frame(name, progress: progress, loop: false) else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: layout.center.x, y: layout.center.y)
        g.scaleBy(x: facing * layout.unit, y: -layout.unit)
        g.interpolationQuality = .high
        g.draw(frame, in: CGRect(x: -300, y: -72, width: 600, height: 420))
    }
}

extension ArenaSkillPlan {
    /// Rebalance HP animation within each fighter's existing damage budget.
    /// The original strike clock, final HP, winner, odds and payouts are immutable.
    /// Even a receiver without artwork can display the same health bar.
    func healthScript(_ script: ArenaScript) -> ArenaScript {
        guard resources.count <= 2, casts.count <= 7,
              casts.contains(where: { $0.damageWeight != 100 }) else { return script }
        var factors = Array(repeating: 100, count: script.strikes.count)
        var seen = Set<Int>()
        for cast in casts {
            guard (25...400).contains(cast.damageWeight), seen.insert(cast.hitMS).inserted else { return script }
            if cast.hitMS == Int(((ArenaScript.introEnd + 0.5) * 1000).rounded()) { continue }
            guard let i = script.strikes.firstIndex(where: {
                !$0.inCloud && ($0.attacker == .challenger) == cast.challenger &&
                    Int(($0.time * 1000).rounded()) == cast.hitMS
            }) else { return script }
            factors[i] = cast.damageWeight
        }
        return script.redistributingDamage(factors)
    }
}

extension ArenaPlayback {
    /// Reserved transparent scene layers use the same mat coordinates as an attack.
    func scene(_ side: ArenaScript.Side, match: ArenaMatch, time: Double) -> (VisitPack, String, CGFloat)? {
        guard let pack = pack(for: side, match: match) else { return nil }
        let name: String, t: Double
        switch match.script.phase(at: time) {
        case .entrance:
            name = "entrance"
            t = (time - ArenaScript.descendEnd) / (ArenaScript.entranceEnd - ArenaScript.descendEnd)
        case .result:
            name = side == match.script.winner ? "victory" : "defeat"
            t = (time - match.script.verdictEnd) / (ArenaScript.resultEnd - ArenaScript.knockoutEnd)
        default:
            return nil
        }
        guard pack.count(name) > 0 else { return nil }
        return (pack, name, CGFloat(t))
    }

    func background(_ match: ArenaMatch) -> VisitPack? {
        for side: ArenaScript.Side in [.challenger, .challenged] {
            if let pack = pack(for: side, match: match), pack.count("stage") > 0 { return pack }
        }
        return nil
    }
}

extension VisitPack.Skill {
    /// Only short, validated raw samples are accepted. Build a fixed PCM WAV header locally.
    func sound() -> NSSound? {
        guard let pcm else { return nil }
        func le(_ n: Int) -> [UInt8] {
            withUnsafeBytes(of: UInt32(n).littleEndian) { Array($0) }
        }
        var data = Data("RIFF".utf8)
        data.append(contentsOf: le(36 + pcm.count))
        data.append(Data("WAVEfmt ".utf8))
        data.append(contentsOf: le(16) + [1, 0, 1, 0])
        data.append(contentsOf: le(16000) + le(32000) + [2, 0, 16, 0])
        data.append(Data("data".utf8))
        data.append(contentsOf: le(pcm.count))
        data.append(pcm)
        let sound = NSSound(data: data)
        sound?.volume = 0.25
        return sound
    }
}
