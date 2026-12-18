import SwiftUI
import AppKit

/// 独立的公网社交设置页；账号可见性与串门开关分别管理。
struct CloudVisitSection: View {
    @ObservedObject var cloud: CloudVisitClient = .shared
    @State private var registering = false
    @State private var nickname = ""
    @State private var invitation = ""
    @State private var username = ""
    @State private var password = ""
    @State private var friendUsername = ""
    @State private var search = ""
    @State private var removing: CloudVisitClient.Friend?
    @State private var confirmRemoval = false

    private var accepted: [CloudVisitClient.Friend] { cloud.friends.filter { $0.status == "accepted" } }
    private var pending: [CloudVisitClient.Friend] { cloud.friends.filter { $0.status == "pending" } }
    private var directory: [CloudVisitClient.DirectoryUser] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return cloud.directory.filter { query.isEmpty || $0.username.localizedCaseInsensitiveContains(query) || $0.nickname.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            accountCard
            if cloud.loggedIn {
                visibilityCard
                friendsCard
                if !pending.isEmpty { requestsCard }
                directoryCard
            }
            Text("小聚 · \(CloudVisitClient.website.host!)\n同一账号同时支持一台 CoolCat。串门和带话在「互动」页操作，始终需要双方同意好友申请。连接使用 HTTPS，转发内容可由服务器访问，并非端到端加密。")
                .font(.system(size: 11)).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { cloud.refreshSocial() }
        .alert(isPresented: $confirmRemoval) {
            Alert(title: Text("解除好友关系？"),
                  message: Text("将与「\(removing?.nickname ?? "这位好友")」解除好友关系，并立即结束双方的公网串门。重新成为好友需要再次申请并同意。"),
                  primaryButton: .destructive(Text("解除关系")) {
                    if let friend = removing { cloud.updateFriend(friend, action: "remove") }
                    removing = nil
                  }, secondaryButton: .cancel(Text("取消")))
        }
    }

    private var accountCard: some View {
        SettingsCard(title: "小聚账号") {
            if cloud.loggedIn {
                SettingsRow(title: cloud.user.map { "\($0.nickname) · @\($0.username)" } ?? "正在恢复登录…",
                            subtitle: cloud.connected ? "已连接小聚" : "正在连接，暂时无法公网串门") {
                    Button("退出登录") { cloud.logout(); password = ""; search = "" }
                }
            } else {
                accountForm.disabled(cloud.busy)
            }
            RowDivider()
            InfoRow(title: "状态", value: cloud.status, valueColor: cloud.connected ? .secondary : .orange)
        }
    }

    private var accountForm: some View {
        VStack(spacing: 0) {
            SettingsRow(title: "账号操作", subtitle: registering ? "使用朋友提供的邀请码加入" : "已有小聚账号可直接登录") {
                Picker("账号操作", selection: $registering) {
                    Text("登录").tag(false)
                    Text("注册").tag(true)
                }
                .labelsHidden().pickerStyle(SegmentedPickerStyle()).frame(width: 210)
                .onChange(of: registering) { _ in
                    password = ""
                    invitation = ""
                }
            }
            RowDivider()
            SettingsRow(title: "账号", subtitle: registering ? "3–24 位英文字母、数字或下划线" : nil) {
                TextField("小聚账号", text: $username).frame(width: 210)
            }
            if registering {
                RowDivider()
                SettingsRow(title: "昵称", subtitle: "朋友看到的名字，最多 20 个字符") {
                    TextField("朋友怎么称呼你", text: $nickname).frame(width: 210)
                }
            }
            RowDivider()
            SettingsRow(title: "密码", subtitle: registering ? "10–128 个字符，请妥善保管" : "仅登录凭证存入系统钥匙串") {
                SecureField(registering ? "设置密码" : "密码", text: $password, onCommit: {
                    if !registering { submitAccount() }
                }).frame(width: 210)
            }
            if registering {
                RowDivider()
                SettingsRow(title: "邀请码") {
                    SecureField("输入邀请码", text: $invitation, onCommit: submitAccount).frame(width: 210)
                }
            }
            RowDivider()
            SettingsRow(title: registering ? "创建小聚账号" : "登录小聚",
                        subtitle: registering ? "注册成功后自动登录，默认仅好友可见" : nil) {
                Button(cloud.busy ? "处理中…" : (registering ? "注册并登录" : "登录"), action: submitAccount)
                    .disabled(!canSubmit)
            }
        }
    }

    private var canSubmit: Bool {
        !cloud.busy && !cloud.loggedIn && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty && (!registering || (!nickname.isEmpty && !invitation.isEmpty))
    }

    private func submitAccount() {
        guard canSubmit else { return }
        username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if registering {
            cloud.register(username: username, nickname: nickname, password: password, invitation: invitation) { result in
                guard result != .rejected else { return }
                password = ""; invitation = ""; nickname = ""; registering = false
            }
        } else {
            cloud.login(username: username, password: password) { if $0 { password = "" } }
        }
    }

    private var visibilityCard: some View {
        SettingsCard(title: "账号可见性", footer: "可见性随小聚账号保存，退出后保持。公开只用于发现；私密用户不会出现在非好友的用户广场。此设置只影响 CoolCat 公网社交，局域网串门与小聚网页聊天独立管理。") {
            SettingsRow(title: "谁可以发现我", subtitle: cloud.visibility == .private ? "私密：仅好友可见，不加入用户广场" : "公开：与其他公开用户互相发现，离线时仍可被找到") {
                Picker("账号可见性", selection: Binding(get: { cloud.visibility }, set: { cloud.setVisibility($0) })) {
                    ForEach(CloudVisitClient.Visibility.allCases, id: \.self) { mode in
                        Text(mode == .private ? "私密" : "公开").tag(mode)
                    }
                }.labelsHidden().pickerStyle(SegmentedPickerStyle()).frame(width: 156)
                    .disabled(cloud.busy || !cloud.connected || !cloud.supportsVisibility)
            }
            if cloud.connected && !cloud.supportsVisibility {
                RowDivider()
                InfoRow(title: "服务版本", value: "服务端尚未支持可见性设置，请先更新服务端", valueColor: .orange)
            }
        }
    }

    private var friendsCard: some View {
        SettingsCard(title: "好友 · \(accepted.count)", footer: "私密模式也可以通过准确账号发送好友申请。双方在线并开启串门后，可在「互动」页拜访或带话。") {
            SettingsRow(title: "添加好友", subtitle: "输入对方的小聚账号，不是昵称") {
                HStack(spacing: 6) {
                    TextField("好友账号", text: $friendUsername).frame(width: 145)
                    Button("申请") {
                        cloud.requestFriend(friendUsername) { if $0 { friendUsername = "" } }
                    }.disabled(cloud.busy || !cloud.connected || friendUsername.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if accepted.isEmpty {
                RowDivider()
                InfoRow(title: "还没有好友", value: "发送好友申请，或在公开模式下发现新朋友")
            }
            ForEach(accepted) { friend in
                RowDivider()
                SettingsRow(title: "\(friend.nickname) · @\(friend.username)", subtitle: friendDetail(friend)) {
                    Button("解除好友关系…") { removing = friend; confirmRemoval = true }
                        .disabled(cloud.busy || !cloud.connected)
                }
            }
        }
    }

    private var requestsCard: some View {
        SettingsCard(title: "好友申请 · \(pending.count)") {
            ForEach(Array(pending.enumerated()), id: \.element.id) { index, friend in
                if index > 0 { RowDivider() }
                SettingsRow(title: "\(friend.nickname) · @\(friend.username)", subtitle: friend.incoming ? "希望与你成为好友" : "已发送申请，等待对方同意") {
                    HStack(spacing: 6) {
                        if friend.incoming { Button("同意") { cloud.updateFriend(friend, action: "accept") } }
                        Button(friend.incoming ? "拒绝" : "取消申请") { cloud.updateFriend(friend, action: "remove") }
                    }.disabled(cloud.busy || !cloud.connected)
                }
            }
        }
    }

    private var directoryCard: some View {
        SettingsCard(title: "用户广场", footer: cloud.visibility == .public ? "显示已选择公开的注册用户，包含离线用户。添加好友并获得对方同意后才能串门。" : nil) {
            if cloud.visibility == .private {
                InfoRow(title: "当前为私密模式", value: "切换为公开后，可以发现其他公开用户，也会被他们发现")
            } else {
                SettingsRow(title: "发现朋友", subtitle: "共 \(cloud.directory.count) 位公开用户") {
                    TextField("搜索账号或昵称", text: $search).frame(width: 210)
                }
                if directory.isEmpty {
                    RowDivider()
                    InfoRow(title: search.isEmpty ? "广场暂时没人" : "没有匹配用户",
                            value: search.isEmpty ? "其他用户选择公开后会出现在这里" : "试试其他账号或昵称")
                }
                ForEach(directory) { person in
                    RowDivider()
                    SettingsRow(title: "\(person.nickname) · @\(person.username)", subtitle: person.online ? "在线" : "离线") {
                        if let relation = cloud.friends.first(where: { $0.id == person.id }) {
                            Text(relation.status == "accepted" ? "已是好友" : relation.incoming ? "收到申请" : "已申请")
                                .font(.system(size: 12)).foregroundColor(.secondary)
                        } else {
                            Button("添加好友") { cloud.requestFriend(person.username) { _ in } }
                                .disabled(cloud.busy || !cloud.connected)
                        }
                    }
                }
            }
        }
    }

    private func friendDetail(_ friend: CloudVisitClient.Friend) -> String {
        if !friend.online { return "离线或未开启串门" }
        return "在线 · \((VisitDoorMode(rawValue: friend.door) ?? .closed).peerStatus)"
    }
}
