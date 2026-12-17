import Foundation

/// One download, with a hard byte cap even for chunked responses. There are no
/// account credentials, cookies, redirects or peer-controlled URLs.
private final class PackRequest: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int
    private var accepted = false
    private var data = Data()
    private let finish: (Data?) -> Void

    init(limit: Int, finish: @escaping (Data?) -> Void) {
        self.limit = limit
        self.finish = finish
    }

    func start(_ url: URL) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        session.dataTask(with: url).resume()
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        accepted = (response as? HTTPURLResponse)?.statusCode == 200 && response.expectedContentLength <= limit
        completionHandler(accepted ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive bytes: Data) {
        guard accepted, bytes.count <= limit - data.count else {
            accepted = false
            dataTask.cancel()
            return
        }
        data.append(bytes)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(accepted && error == nil ? data : nil)
    }
}

/// Serializes disk work and publication. A visitor can start using a cached
/// revision immediately and swap to a newer, fully validated one mid-visit.
final class VisitPackStore {
    typealias Catalog = [String: VisitPack.Entry]
    private let queue = DispatchQueue(label: "ai.today.coolcat.visit-packs", qos: .utility)
    private let kind: VisitPack.Kind
    private let remote: URL?
    private let bundled: URL?
    private let provider: VisitPack.FrameProvider?
    private let directory: URL
    private let memory = NSCache<NSString, VisitPack>()
    private var waiting = [String: [(VisitPack?) -> Void]]()
    private var checking = false
    private var lastCheck = Date.distantPast
    private var lastHint = Date.distantPast
    private var catalog = Catalog()
    private var checkingPacks = Set<String>()
    private var retryAfter = [String: Date]()
    private static let indexLimit = 128 * 1024

    init(remote: URL?, bundled: URL?, directory: URL, kind: VisitPack.Kind = .visitor,
         provider: VisitPack.FrameProvider? = nil) {
        self.provider = provider
        self.kind = kind
        // HTTP is only for the standalone regression server on loopback.
        precondition(remote == nil || remote?.scheme == "https" ||
                     (remote?.scheme == "http" && remote?.host == "127.0.0.1"))
        self.remote = remote
        self.bundled = bundled
        self.directory = directory
        memory.countLimit = 4
    }

    /// Publish on main; a second callback is sent only for a verified upgrade.
    func load(id: String, requestedRevision: Int? = nil, publish: @escaping (VisitPack?) -> Void) {
        queue.async {
            guard VisitPack.validID(id) else {
                DispatchQueue.main.async { publish(nil) }
                return
            }
            if let current = self.local(id) {
                DispatchQueue.main.async { publish(current) }
            }
            guard self.remote != nil else {
                if self.memory.object(forKey: id as NSString) == nil { DispatchQueue.main.async { publish(nil) } }
                return
            }
            self.waiting[id, default: []].append(publish)
            if self.checking { return }
            // A duel may advertise a newer revision during the index TTL.
            // Throttle hints globally; only the trusted index decides what to fetch.
            let newer = (requestedRevision ?? 0) > (self.catalog[id]?.revision ?? 0)
                && (requestedRevision ?? 0) > (self.memory.object(forKey: id as NSString)?.entry.revision ?? 0)
            let refresh = newer && Date().timeIntervalSince(self.lastHint) >= 60
            if refresh { self.lastHint = Date() }
            if !refresh && Date().timeIntervalSince(self.lastCheck) < 900 {
                self.resolve(id)
                return
            }
            self.checking = true
            self.fetch("index.json", limit: Self.indexLimit) { data in
                self.checking = false
                if let data, let index = try? JSONDecoder().decode(Catalog.self, from: data) {
                    self.catalog = index.filter { VisitPack.validID($0.key) && $0.value.valid }
                    self.lastCheck = Date()
                } else {
                    self.lastCheck = Date().addingTimeInterval(-840) // retry after one minute
                }
                for key in Array(self.waiting.keys) { self.resolve(key) }
            }
        }
    }

    private func fetch(_ path: String, limit: Int, completion: @escaping (Data?) -> Void) {
        guard let remote else { completion(nil); return }
        PackRequest(limit: limit) { data in
            self.queue.async { completion(data) }
        }.start(remote.appendingPathComponent(path))
    }

    private func resolve(_ id: String) {
        guard !checkingPacks.contains(id) else { return }
        guard let target = catalog[id], target.valid, target.revision > (local(id)?.entry.revision ?? 0),
              (retryAfter[id] ?? .distantPast) < Date() else {
            complete(id, new: nil)
            return
        }
        checkingPacks.insert(id)
        fetch(target.sha256 + ".ccpack", limit: target.bytes) { data in
            self.checkingPacks.remove(id)
            guard let data, let pack = VisitPack(id: id, entry: target, data: data, kind: self.kind) else {
                self.retryAfter[id] = Date().addingTimeInterval(60)
                self.complete(id, new: nil)
                return
            }
            // The digest-named blob is written before the small atomic pointer.
            // Interrupted writes leave the previous revision usable.
            do {
                let fm = FileManager.default
                try fm.createDirectory(at: self.directory, withIntermediateDirectories: true)
                let pointer = self.directory.appendingPathComponent(id + ".json")
                let previous = self.readEntry(id)
                try data.write(to: self.file(self.directory, target), options: .atomic)
                try JSONEncoder().encode(target).write(to: pointer, options: .atomic)
                if let previous, previous.sha256 != target.sha256 {
                    try? fm.removeItem(at: self.file(self.directory, previous))
                }
            } catch {
                NSLog("CoolCat: visit pack available in memory only (%@)", id)
            }
            self.memory.setObject(pack, forKey: id as NSString)
            self.complete(id, new: pack)
        }
    }

    private func complete(_ id: String, new: VisitPack?) {
        let callbacks = waiting.removeValue(forKey: id) ?? []
        if new == nil && memory.object(forKey: id as NSString) != nil { return }
        DispatchQueue.main.async { for callback in callbacks { callback(new) } }
    }

    private func file(_ root: URL, _ entry: VisitPack.Entry) -> URL {
        root.appendingPathComponent(entry.sha256 + ".ccpack")
    }

    private func readEntry(_ id: String) -> VisitPack.Entry? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(id + ".json")),
              data.count <= 512, let entry = try? JSONDecoder().decode(VisitPack.Entry.self, from: data),
              entry.valid else { return nil }
        return entry
    }

    private func local(_ id: String) -> VisitPack? {
        if let hit = memory.object(forKey: id as NSString) { return hit }
        var candidates = [(URL, VisitPack.Entry)]()
        if let entry = readEntry(id) { candidates.append((directory, entry)) }
        if let bundled, let data = try? Data(contentsOf: bundled.appendingPathComponent("index.json")),
           data.count <= Self.indexLimit, let entry = try? JSONDecoder().decode(Catalog.self, from: data)[id],
           entry.valid { candidates.append((bundled, entry)) }
        for (root, entry) in candidates.sorted(by: { $0.1.revision > $1.1.revision }) {
            if root == bundled, let provider {
                guard let pack = VisitPack.bundled(in: root, id: id, entry: entry, kind: kind, provider: provider) else { continue }
                memory.setObject(pack, forKey: id as NSString)
                return pack
            }
            let url = file(root, entry)
            guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == entry.bytes,
                  let data = try? Data(contentsOf: url),
                  let pack = VisitPack(id: id, entry: entry, data: data, kind: kind) else { continue }
            memory.setObject(pack, forKey: id as NSString)
            return pack
        }
        return nil
    }
}
