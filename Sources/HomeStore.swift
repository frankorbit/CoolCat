import Foundation

/// One writer on the main thread. Every local command replaces the complete bounded ledger
/// and inventory together. Reject stale revisions instead of replaying input after a restart.
final class HomeStore {
    let url: URL
    private(set) var profile: HomeProfile
    var didChange: (() -> Void)?
    var showShop: ((Int) -> Void)?
    var buyWindow: ((String) -> Void)?
    func interaction(_ action: HomeProfile.Action) {
        do { try apply(action, revision:profile.revision) }
        catch { NSLog("CoolCat: home interaction failed: %@",error.localizedDescription) }
    }
    private static let desktopFiles = ["layout-v1.json", "garden-v1.json", "litter-v1.json", "fountain-v1.json",
        "bed-position.json", "dish-position.json", "tree-position.json", "scratch-position.json", "tunnel-position.json"]
    init(directory: URL, account: Int? = nil) throws {
        url = directory.appendingPathComponent("home-v1.json")
        if FileManager.default.fileExists(atPath: url.path) {
            let saved = try JSONDecoder().decode(HomeProfile.self, from: Data(contentsOf: url))
            guard saved.schema == 1, saved.balance >= 0, saved.revision >= 0,
                (0...4).contains(saved.rewarded), saved.repeats.count == 3,
                saved.repeats.allSatisfy({ (0...3).contains($0) }),
                (0...9).contains(saved.ordinary), saved.tank.count <= saved.tankCapacity,
                Set(saved.tank).count == saved.tank.count,
                Set(saved.fish.map(\.id)).count == saved.fish.count,
                saved.validMeals, saved.residents.count == saved.tank.count, saved.placed.isSubset(of: saved.owned),
                saved.inventory.values.allSatisfy({ (0...6).contains($0) }),
                (saved.fish + [saved.pending].compactMap { $0 }).allSatisfy({
                    HomeProfile.Fish.names.indices.contains($0.species)
                })
            else { throw HomeProfile.Failure.corrupt }
            guard saved.wallet.account == account else { throw HomeProfile.Failure.corrupt }
            profile = saved
        } else {
            profile = HomeProfile()
        }
        let fm = FileManager.default
        let old = account == nil && Self.desktopFiles.contains { fm.fileExists(atPath:directory.appendingPathComponent($0).path) }
        if profile.economy == nil && fm.fileExists(atPath:url.path) {
            let backup = directory.appendingPathComponent("home-before-wallet.json")
            if !fm.fileExists(atPath:backup.path) { try fm.copyItem(at:url,to:backup) }
        }
        profile.migrate(desktop:old,account:account)
    }

    static func accountHome(directory: URL, uid: Int, trial: URL?) throws -> HomeStore {
        let folder = directory.appendingPathComponent("accounts/\(uid)")
        let account = try HomeStore(directory:folder,account:uid)
        let fm = FileManager.default
        guard !fm.fileExists(atPath:account.url.path) else { return account }
        if let guest = try? sharedHome(directory:directory,trial:trial) {
            account.profile.inheritFurniture(from:guest.profile)
            if guest.profile.wallet.legacyDesktop == true {
                try fm.createDirectory(at:folder,withIntermediateDirectories:true)
                for name in desktopFiles {
                    let source = directory.appendingPathComponent(name), dest = folder.appendingPathComponent(name)
                    if fm.fileExists(atPath:source.path), !fm.fileExists(atPath:dest.path) {
                        try fm.copyItem(at:source,to:dest)
                    }
                }
            }
        }
        try account.save(account.profile)
        return account
    }

    func photoURL(_ key: String) -> URL? {
        guard key.count == 32, key.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        return url.deletingLastPathComponent().appendingPathComponent("Photos").appendingPathComponent(key+".png")
    }
    func capture(_ name: String, png: Data) throws {
        let next = try profile.applying(.capture(name),now:Date())
        guard !png.isEmpty, let id = next.photos.first?.id, let file = photoURL(id) else { throw HomeProfile.Failure.invalid }
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try png.write(to:file,options:.atomic)
        do { try save(next) }
        catch { try? FileManager.default.removeItem(at:file); throw error }
    }
    func finishOrder(_ id: String, wallet: (balance:Int,earned:Int,stamps:Int,items:[String])?, now: Date = Date()) throws {
        guard profile.wallet.order?.id == id else { return }
        var next = try profile.applying(.finishOrder(id,wallet != nil),now:now)
        if let wallet {
            next.reconcile(balance:wallet.balance,earned:wallet.earned,stamps:wallet.stamps,items:wallet.items,ack:nil)
        }
        try save(next)
    }

    func sync(balance: Int, earned: Int, stamps: Int, items: [String], ack: String? = nil) throws {
        var next = profile
        next.reconcile(balance: balance, earned: earned, stamps: stamps, items: items, ack: ack)
        if next != profile { try save(next) }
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
        for name in desktopFiles {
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
        try save(next)
    }

    private func save(_ next: HomeProfile) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: url, options: .atomic)
        profile = next
        didChange?()
    }
}
