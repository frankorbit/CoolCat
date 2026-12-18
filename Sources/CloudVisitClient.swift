import Foundation
import Combine
import Security

/// 小聚账号与好友串门。所有状态和 VisitLink 回调均在主线程。
final class CloudVisitClient: ObservableObject {
    // The locally signed desktop preview must not request the installed app's Keychain login.
    static let shared = CloudVisitClient(
        persists: (Bundle.main.object(forInfoDictionaryKey: "CoolCatDesktopPreview") as? Bool) != true
    )
    static let website = URL(string: "https://mingbai.ggff.net")!
    struct User: Decodable { let id: Int; let username: String; let nickname: String }
    struct Friend: Decodable, Identifiable, Equatable {
        let id: Int
        let username, nickname, status: String
        let incoming, online: Bool
        let peer_id, name, door: String
        let version: Int
        /// 对方认得八角笼约架（老服务器不回这一项：当不认得）
        let ranked: Bool?
        let arena: Bool?
        /// 对方的战斗力（不认得约架的不报）
        let power: Int?
        let stamina: Int?
        /// 对方认得机械飞爪（老服务器不回这一项：当不认得，飞爪只能抓分身）
        let claw: Bool?
    }
    enum Visibility: String, Decodable, CaseIterable {
        case `private`, `public`
        var title: String { self == .private ? "私密 · 仅好友" : "公开 · 用户广场" }
    }
    struct DirectoryUser: Decodable, Identifiable, Equatable {
        let id: Int
        let username, nickname: String
        let online: Bool
    }
    private struct Login: Decodable { let token: String; let user: User }
    private struct Event: Decodable {
        let id, sender: Int
        let peer_id, name, channel: String
        let message: String?
        let closing: Bool
    }
    private struct Poll: Decodable {
        let user: User
        let friends: [Friend]
        let events: [Event]
        let active_channels: [String]
        let visibility: Visibility?
        let directory: [DirectoryUser]?
        let battle: BattleState?
    }
    private struct Channel {
        let peer: Int
        let link: VisitLink
        let created = Date()
    }
    private struct Outgoing {
        let channel: String
        let body: [String: Any]
    }
    @Published private(set) var user: User?
    @Published private(set) var friends: [Friend] = []
    @Published private(set) var visibility = Visibility.private
    @Published private(set) var directory: [DirectoryUser] = []
    @Published private(set) var supportsVisibility = false
    @Published private(set) var status = "登录后可以添加异地好友"
    @Published private(set) var busy = false
    @Published private(set) var loggedIn = false
    @Published private(set) var connected = false
    var onPeersChanged: (() -> Void)?
    var onIncoming: ((VisitLink) -> Void)?
    private(set) var battle: BattleState?
    private(set) var breaker: [String: Any]? {
        didSet {
            let matches = breaker?["matches"] as? [[String: Any]] ?? []
            breakerAlert = matches.contains { ($0["phase"] as? String) != "carDone" }
            onBreaker?(breaker)
        }
    }
    private(set) var breakerAlert = false
    var onBreaker: (([String: Any]?) -> Void)?
    // 恢复会话时，首次同步成功前还没有用户信息。断线后也可能保留上次战报。
    var rankedUnavailableReason: String? {
        guard loggedIn else { return "请到「设置 → 公网社交」登录小聚账号" }
        guard connected, let id = user?.id, id > 0 else { return "暂未连上小聚，正在自动重试…" }
        guard battle != nil else { return "已连接小聚，服务器暂未返回正式赛数据" }
        return nil
    }

    var battleCard: (() -> (CatProfile, Bool))?
    var onPawLogout: (() -> Void)?
    var onBattle: ((BattleState) -> Void)?

    func battleCommand(_ body: [String: Any], completion: @escaping (Result<Data, Error>) -> Void) {
        guard connected, battle != nil else { completion(.failure(URLError(.notConnectedToInternet))); return }
        let epoch = generation
        request("battle", body: body) { [weak self] result in
            guard let self, self.generation == epoch else { return }
            completion(result)
            self.poll()
        }
    }

    private var token: String?
    private var generation = 0
    private var socialRevision = 0
    private var cursor = 0
    private var timer: Timer?
    private var polling = false
    private var sending = false
    private var queue: [Outgoing] = []
    private var channels: [String: Channel] = [:]
    private var lastSuccess = Date.distantPast
    private var enabled = false
    private var peerID = UUID().uuidString
    private var name = "小猫"
    private var door = VisitDoorMode.closed
    private let baseURL: URL
    private let combat: AccountCombat?
    private let persists: Bool
    private let session: URLSession

    // 可注入仅用于本地协议测试；正式界面固定使用 HTTPS 小聚站点。
    init(baseURL: URL = CloudVisitClient.website, persists: Bool = true, combat: AccountCombat? = nil) {
        self.combat = combat ?? (persists ? .shared : nil)
        self.baseURL = baseURL
        self.persists = persists
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 15
        config.httpCookieStorage = nil
        session = URLSession(configuration: config)
        if persists, let saved = Self.readToken() {
            token = saved
            self.combat?.restore()
            loggedIn = true
            status = "正在连接小聚…"
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }
    deinit { timer?.invalidate(); session.invalidateAndCancel() }

    func configure(enabled: Bool, peerID: String, name: String, door: VisitDoorMode) {
        self.enabled = enabled; self.peerID = peerID; self.name = String(name.prefix(40)); self.door = door
        if !enabled { closeAll() }
        poll()
    }

    enum RegistrationResult { case rejected, loginRequired, signedIn }

    /// 注册沿用小聚的邀请规则。网页会话不进入钥匙串，随后单独获取设备凭证。
    func register(username: String, nickname: String, password: String, invitation: String,
                  completion: @escaping (RegistrationResult) -> Void) {
        guard !busy, !loggedIn else { completion(.rejected); return }
        let account = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = invitation.trimmingCharacters(in: .whitespacesAndNewlines)
        // PHP 的 mb_strlen 和 Python 的 len 均按 Unicode 码点计数。
        guard account.range(of: "^[A-Za-z0-9_]{3,24}$", options: .regularExpression) != nil else {
            status = "账号请使用 3–24 位英文字母、数字或下划线"
            completion(.rejected); return
        }
        guard (1...20).contains(displayName.unicodeScalars.count) else {
            status = "昵称需为 1–20 个字符"
            completion(.rejected); return
        }
        guard (10...128).contains(password.unicodeScalars.count) else {
            status = "密码需为 10–128 个字符"
            completion(.rejected); return
        }
        guard !code.isEmpty else {
            status = "请输入邀请码"
            completion(.rejected); return
        }
        let epoch = generation
        busy = true; status = "正在注册小聚账号…"
        let body = ["username": account, "nickname": displayName, "password": password, "invitation": code]
        post("api/register", body: body, authenticated: false) { [weak self] result in
            guard let self, self.generation == epoch else { return }
            self.busy = false
            switch result {
            case .failure(let error):
                self.status = error.localizedDescription
                completion(.rejected)
            case .success(let data):
                struct Registration: Decodable { let user: User }
                guard let registration = try? JSONDecoder().decode(Registration.self, from: data),
                      registration.user.username == account.lowercased() else {
                    self.status = "未能确认注册结果，请先尝试登录"
                    completion(.loginRequired); return
                }
                self.login(username: registration.user.username, password: password) { [weak self] ok in
                    if !ok, let self { self.status = "注册成功，请直接登录。" + self.status }
                    completion(ok ? .signedIn : .loginRequired)
                }
            }
        }
    }

    func login(username: String, password: String, completion: @escaping (Bool) -> Void) {
        guard !busy else { return }
        busy = true; status = "正在登录…"
        let epoch = generation
        request("login", body: ["username": username, "password": password], authenticated: false) { [weak self] result in
            guard let self, self.generation == epoch else { return }
            self.busy = false
            switch result {
            case .success(let data):
                guard let login = try? JSONDecoder().decode(Login.self, from: data) else {
                    self.status = "登录响应不正确，请稍后重试"; completion(false); return
                }
                self.reset()
                self.token = login.token; self.user = login.user; self.loggedIn = true
                self.combat?.signIn(login.user.id)
                self.status = "正在同步好友…"
                if self.persists && !Self.saveToken(login.token) {
                    self.status = "已登录，但钥匙串保存失败；退出应用后需重新登录"
                }
                completion(true)
                self.poll()
            case .failure(let error): self.status = error.localizedDescription; completion(false)
            }
        }
    }

    func logout() {
        // 请求保留本次的 Authorization；立即清除本地状态，迟到响应不再影响新登录。
        request("logout", body: [:]) { _ in }
        reset()
        status = "已退出小聚账号"
    }
    func setVisibility(_ visibility: Visibility) {
        guard connected, supportsVisibility, self.visibility != visibility else { return }
        action("visibility", body: ["visibility": visibility.rawValue], success: visibility == .private ? "已切换为私密，仅好友可见" : "已公开，可以在用户广场互相发现") { [weak self] ok in
            guard let self, ok else { return }
            self.visibility = visibility
            if visibility == .private { self.directory = [] }
        }
    }
    func requestFriend(_ username: String, completion: @escaping (Bool) -> Void) {
        action("friends/request", body: ["username": username], success: "已发送好友申请", completion: completion)
    }
    func updateFriend(_ friend: Friend, action: String) {
        self.action("friends/\(friend.id)", body: ["action": action], success: action == "accept" ? "已同意，可以互相串门了" : "已解除好友关系或取消申请") { [weak self] ok in
            guard let self, ok, action == "remove" else { return }
            self.closeChannels(except: Set(self.friends.filter { $0.id != friend.id && $0.online }.map(\.id)))
            self.friends.removeAll { $0.id == friend.id }
            self.onPeersChanged?()
        }
    }
    private func action(_ path: String, body: [String: Any], success: String, completion: @escaping (Bool) -> Void) {
        guard !busy, token != nil else { return }
        busy = true
        socialRevision += 1
        let epoch = generation
        request(path, body: body) { [weak self] result in
            guard let self, self.generation == epoch else { return }
            self.busy = false
            self.socialRevision += 1
            switch result {
            case .success: self.status = success; completion(true); self.poll()
            case .failure(let error): self.status = error.localizedDescription; completion(false)
            }
        }
    }

    func connect(to peer: Int) -> VisitLink {
        let id = UUID().uuidString
        let link = makeLink(id: id, peer: peer)
        link.start()
        return link
    }
    private func makeLink(id: String, peer: Int) -> VisitLink {
        let link = VisitLink(relay: { [weak self] data, closing in
            guard let self, self.token != nil else { return }
            var body: [String: Any] = ["peer": peer, "channel": id, "closing": closing]
            if let data, let message = String(data: data, encoding: .utf8) { body["message"] = message }
            self.queue.append(Outgoing(channel: id, body: body))
            if closing { self.channels[id] = nil }
            self.flush()
        })
        channels[id] = Channel(peer: peer, link: link)
        return link
    }
    private func flush() {
        guard !sending, !queue.isEmpty, token != nil else { return }
        sending = true
        let job = queue.removeFirst(), epoch = generation
        request("send", body: job.body) { [weak self] result in
            guard let self, self.generation == epoch else { return }
            self.sending = false
            if case .failure(let error) = result {
                self.status = error.localizedDescription
                self.channels.removeValue(forKey: job.channel)?.link.endRelay()
                self.queue.removeAll { $0.channel == job.channel }
            }
            self.flush()
        }
    }
    private func poll() {
        guard token != nil, !polling else { return }
        polling = true
        let revision = socialRevision
        let epoch = generation
        var body: [String: Any] = ["peer_id": peerID, "name": name, "door": door.rawValue,
                               "version": VisitService.protocolVersion, "enabled": enabled, "after": cursor,
                               "arena": true, "claw": true]
        if let (card, roaming) = battleCard?() {
            // 恢复凭据后的首轮先核对身份，避免把旧账号的记录发给新账号。
            if let combat, let user, combat.uid == user.id, !combat.pending.isEmpty {
                body["efforts"] = combat.pending.prefix(8).map {
                    var item: [String: Any] = ["event": $0.event, "kind": $0.kind]
                    item["won"] = $0.won
                    return item
                }
            }
            body["battleVersion"] = 2
            body["pawVersion"] = 1
            body["breakerVersion"] = 1
            body["roaming"] = roaming
            var appearance: [String: Any] = ["breed": card.breed, "coat": card.coat, "eye": card.eye,
                "petID": card.petID ?? "", "accessory": card.accessory,
                "siameseSanta": card.siameseSanta == true, "injuries": Array((card.injuries ?? []).prefix(8))]
            if let spec = card.petSpec, let data = try? JSONEncoder().encode(spec), data.count <= 4096 {
                appearance["petSpec"] = try? JSONSerialization.jsonObject(with: data)
            }
            body["card"] = appearance
        } else {
            body["power"] = MyCombatPower.shared.value
        }
        request("poll", body: body) { [weak self] result in
            guard let self, self.generation == epoch else { return }
            self.polling = false
            // A pre-mutation snapshot must not restore removed friends or the old visibility.
            guard self.socialRevision == revision else { self.poll(); return }
            switch result {
            case .success(let data):
                guard let poll = try? JSONDecoder().decode(Poll.self, from: data) else {
                    self.connectionFailed("同步响应不正确，请稍后重试"); return
                }
                self.lastSuccess = Date()
                let wasConnected = self.connected
                self.connected = true; self.user = poll.user; self.friends = poll.friends
                self.battle = poll.battle
                let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                self.breaker = (reply?["battle"] as? [String: Any])?["breaker"] as? [String: Any]
                self.combat?.signIn(poll.user.id)
                if let state = poll.battle {
                    self.combat?.receive(uid: poll.user.id, power: state.power, stamina: state.stamina,
                                         ack: state.effortAck ?? [], fedToday: state.fedToday)
                    self.onBattle?(state)
                }
                self.supportsVisibility = poll.visibility != nil
                self.visibility = poll.visibility ?? .private
                self.directory = self.visibility == .public ? (poll.directory ?? []) : []
                if !wasConnected { self.status = "已连接小聚" }
                let allowed = Set(poll.friends.filter { $0.online && $0.status == "accepted" }.map(\.id))
                self.closeChannels(except: allowed)
                if self.enabled {
                    for event in poll.events {
                        guard event.id > self.cursor else { continue }
                        self.cursor = event.id
                        guard allowed.contains(event.sender) else { continue }
                        var channel = self.channels[event.channel]
                        if channel == nil, let text = event.message,
                           let data = text.data(using: .utf8),
                           let message = try? JSONDecoder().decode(VisitMessage.self, from: data),
                           message.opensLink {
                            let link = self.makeLink(id: event.channel, peer: event.sender)
                            self.onIncoming?(link)
                            channel = self.channels[event.channel]
                        }
                        guard let channel, channel.peer == event.sender else { continue }
                        if let text = event.message, let data = text.data(using: .utf8) {
                            channel.link.receiveRelay(data, closing: event.closing)
                        }
                        if event.closing {
                            self.channels.removeValue(forKey: event.channel)?.link.endRelay()
                        }
                    }
                }
                let active = Set(poll.active_channels)
                for (id, channel) in Array(self.channels) where !active.contains(id) && Date().timeIntervalSince(channel.created) > 5 {
                    if !self.sending && !self.queue.contains(where: { $0.channel == id }) {
                        self.channels.removeValue(forKey: id)?.link.endRelay()
                    }
                }
                self.onPeersChanged?()
            case .failure(let error): self.connectionFailed(error.localizedDescription)
            }
        }
    }
    private func connectionFailed(_ message: String) {
        status = message
        if Date().timeIntervalSince(lastSuccess) > 30 {
            breaker = nil
            connected = false; closeAll(); friends = []; directory = []; onPeersChanged?()
        }
    }
    private func closeChannels(except allowed: Set<Int>) {
        for (id, channel) in Array(channels) where !allowed.contains(channel.peer) {
            channels[id] = nil; channel.link.endRelay()
            queue.removeAll { $0.channel == id }
        }
    }
    private func closeAll() {
        let old = Array(channels.values)
        channels.removeAll(); queue.removeAll()
        old.forEach { $0.link.endRelay() }
    }
    private func reset() {
        combat?.signOut()
        generation += 1; token = nil; loggedIn = false; connected = false
        polling = false; sending = false; busy = false; cursor = 0
        battle = nil
        breaker = nil
        onPawLogout?()
        user = nil; friends = []; directory = []; visibility = .private; supportsVisibility = false
        socialRevision += 1
        closeAll(); onPeersChanged?()
        if persists { Self.deleteToken() }
    }
    private func request(_ path: String, body: [String: Any], authenticated: Bool = true,
                         completion: @escaping (Result<Data, Error>) -> Void) {
        post("api/cat/" + path, body: body, authenticated: authenticated, completion: completion)
    }
    private func post(_ path: String, body: [String: Any], authenticated: Bool,
                      completion: @escaping (Result<Data, Error>) -> Void) {
        var req = URLRequest(url: baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-Chat-Request")
        if authenticated, let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let epoch = generation
        session.dataTask(with: req) { [weak self] data, response, error in
            DispatchQueue.main.async {
                if let error { completion(.failure(error)); return }
                guard let response = response as? HTTPURLResponse, let data else {
                    completion(.failure(Self.error("连接失败，请检查网络"))); return
                }
                if (200..<300).contains(response.statusCode) { completion(.success(data)); return }
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                let message = json?["error"] as? String ?? "服务暂时不可用（\(response.statusCode)）"
                if response.statusCode == 401 && authenticated, let self, self.generation == epoch {
                    self.reset(); self.status = message
                }
                completion(.failure(NSError(domain:"CoolCat.Cloud",code:response.statusCode,userInfo:[NSLocalizedDescriptionKey:message])))
            }
        }.resume()
    }
    private static func error(_ text: String) -> NSError {
        NSError(domain: "CoolCat.Cloud", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }
    private static var keyQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "ai.today.coolcat.xiaoju",
         kSecAttrAccount as String: website.host!]
    }
    private static func readToken() -> String? {
        var query = keyQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    private static func saveToken(_ token: String) -> Bool {
        deleteToken()
        var query = keyQuery
        query[kSecValueData as String] = Data(token.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }
    private static func deleteToken() { SecItemDelete(keyQuery as CFDictionary) }
}
