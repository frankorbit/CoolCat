import Foundation

/// One writer on the main thread. Every local command replaces the complete bounded ledger
/// and inventory together. Reject stale revisions instead of replaying input after a restart.
final class HomeStore {
    let url: URL
    private(set) var profile: HomeProfile
    init(directory: URL) throws {
        url = directory.appendingPathComponent("home-v1.json")
        if FileManager.default.fileExists(atPath: url.path) {
            let saved = try JSONDecoder().decode(HomeProfile.self, from: Data(contentsOf: url))
            guard saved.schema == 1, saved.balance >= 0, saved.revision >= 0,
                (0...4).contains(saved.rewarded), saved.repeats.count == 3,
                saved.repeats.allSatisfy({ (0...3).contains($0) }),
                (0...9).contains(saved.ordinary), saved.tank.count <= 3,
                Set(saved.tank).count == saved.tank.count,
                Set(saved.fish.map(\.id)).count == saved.fish.count,
                saved.validMeals, saved.residents.count == saved.tank.count, saved.placed.isSubset(of: saved.owned),
                saved.inventory.values.allSatisfy({ (0...6).contains($0) }),
                (saved.fish + [saved.pending].compactMap { $0 }).allSatisfy({
                    HomeProfile.Fish.names.indices.contains($0.species)
                })
            else { throw HomeProfile.Failure.corrupt }
            profile = saved
        } else {
            profile = HomeProfile()
        }
    }

    /// Seed a previously unopened home once. Both old windows and desktop furniture then
    /// use this same ledger. A damaged trial must never prevent opening the main app.
    static func sharedHome(directory: URL, trial: URL?) throws -> HomeStore {
        let local = try HomeStore(directory: directory)
        guard !local.profile.opened, let trial,
              let source = try? HomeStore(directory: trial), source.profile.opened else { return local }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let backup = directory.appendingPathComponent("home-before-desktop.json")
        if fm.fileExists(atPath: local.url.path), !fm.fileExists(atPath: backup.path) {
            try fm.copyItem(at: local.url, to: backup)
        }
        for name in ["layout-v1.json", "garden-v1.json", "litter-v1.json", "fountain-v1.json",
                     "bed-position.json", "dish-position.json", "tree-position.json",
                     "scratch-position.json", "tunnel-position.json"] {
            let src = trial.appendingPathComponent(name), dst = directory.appendingPathComponent(name)
            if fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) {
                try fm.copyItem(at: src, to: dst)
            }
        }
        let imported = local.profile.cared ? try source.profile.applying(.care, now: Date()) : source.profile
        try JSONEncoder().encode(imported).write(to: local.url, options: .atomic)
        local.profile = imported
        return local
    }

    func apply(_ action: HomeProfile.Action, revision: Int, now: Date = Date()) throws {
        guard profile.revision == revision else { throw HomeProfile.Failure.invalid }
        let next = try profile.applying(action, now: now)
        guard next.revision != revision else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: url, options: .atomic)
        profile = next
    }
}
