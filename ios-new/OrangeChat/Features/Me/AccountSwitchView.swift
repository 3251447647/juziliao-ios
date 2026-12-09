import SwiftUI
import Foundation
import Security

// MARK: - 本地账号

/// 多账号列表的本地快照。token 单独放 Keychain，不写进 UserDefaults。
struct LocalAccount: Codable, Identifiable, Hashable {
    var userId: Int
    var nickname: String
    var avatar: String?
    var orangeId: String?
    var account: String?
    var coins: Int?
    var vipLevel: Int?
    var isPretty: Bool?
    var updatedAt: Int64

    var id: Int { userId }

    var displayName: String {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }

    var orangeNumber: String {
        (orangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var userSnapshot: User {
        var user = User()
        user.id = userId
        user.nickname = nickname
        user.avatar = avatar
        user.orangeId = orangeId
        user.account = account
        user.coins = coins
        user.vipLevel = vipLevel
        user.isPrettyId = isPretty
        return user
    }
}

/// 账号快照与 token 的本地仓库。
/// token 使用独立 Keychain service，避免和当前会话 token 互相覆盖。
enum MeAccountVault {
    private static let defaultsKey = "oc.me.accounts.v1"
    private static let service = "cn.juziliao.chat.ios.accounts"

    static func accounts() -> [LocalAccount] {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let list = try? JSONDecoder().decode([LocalAccount].self, from: data) else {
            return []
        }
        return list.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func save(_ accounts: [LocalAccount]) {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }

    @discardableResult
    static func record(user: User, token: String) -> [LocalAccount] {
        guard user.id > 0, !token.isEmpty else { return accounts() }
        var list = accounts().filter { $0.userId != user.id }
        let item = LocalAccount(
            userId: user.id,
            nickname: user.nickname,
            avatar: user.avatar,
            orangeId: user.orangeId,
            account: user.account,
            coins: user.coins,
            vipLevel: user.effectiveVipLevel,
            isPretty: user.isPretty,
            updatedAt: TimeText.nowMillis()
        )
        list.insert(item, at: 0)
        save(list)
        setToken(token, for: user.id)
        return list
    }

    static func remove(userId: Int) {
        let list = accounts().filter { $0.userId != userId }
        save(list)
        removeToken(for: userId)
    }

    static func token(for userId: Int) -> String? {
        keychainGet("token.\(userId)")
    }

    static func hasToken(for userId: Int) -> Bool {
        guard let value = token(for: userId) else { return false }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func setToken(_ token: String, for userId: Int) {
        keychainSet(token, key: "token.\(userId)")
    }

    static func removeToken(for userId: Int) {
        keychainDelete("token.\(userId)")
    }

    // MARK: - Keychain

    private static func keychainSet(_ value: String, key: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess {
            return
        }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(add as CFDictionary, nil) == errSecDuplicateItem {
            SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        }
    }

    private static func keychainGet(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    private static func keychainDelete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 切换账号

/// 与 Android `AccountSwitchScreen` 对齐：
/// 内容区 16 内边距 / 10 间距，提示行 → 账号卡列表（52 圆头像 / 15.5 SemiBold / 当前胶囊 /
/// 橘子号 12 / 右侧删除 32）；底部固定「添加账号」+ 说明。
/// 添加账号时的全屏遮罩与居中卡片（进度 24 + 12 文字）也按 Android 实现。
struct AccountSwitchView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var accounts: [LocalAccount] = []
    @State private var switchingId: Int?
    @State private var adding = false
    @State private var removeTarget: LocalAccount?
    @State private var showRemoveConfirm = false

    private var currentUserId: Int { app.me?.id ?? 0 }
    private var busy: Bool { switchingId != nil || adding }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if accounts.isEmpty {
                        OCEmptyState(
                            icon: "person.fill",
                            title: "还没有可切换的账号",
                            subtitle: "登录其他账号后会自动出现在这里"
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    } else {
                        Text("点击账号即可切换，本地聊天记录会按会话保留")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                            .padding(.leading, 2)
                            .padding(.bottom, 2)

                        ForEach(accounts) { account in
                            accountCard(account)
                        }
                    }
                }
                .padding(16)
            }

            // bottomBar：白底 + 16/12 内边距的「添加账号」与说明。
            VStack(spacing: 6) {
                OCPrimaryButton(
                    title: adding ? "正在退出…" : "添加账号",
                    loading: adding,
                    enabled: !busy,
                    action: addAccount
                )
                Text("添加账号会返回登录页，登录成功后自动加入此列表")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(OCTheme.card)
        }
        .background(OCTheme.background)
        .navigationTitle("切换账号")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { reload() }
        .overlay {
            if adding {
                ZStack {
                    Color.black.opacity(0.2)
                    VStack(spacing: 10) {
                        ProgressView()
                            .scaleEffect(1.1)
                            .tint(OCTheme.orange)
                        Text("正在退出当前账号…")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
        .confirmationDialog(
            "移除账号",
            isPresented: $showRemoveConfirm,
            titleVisibility: .visible
        ) {
            Button("移除", role: .destructive) {
                if let target = removeTarget { remove(target) }
            }
            Button("取消", role: .cancel) { removeTarget = nil }
        } message: {
            Text("将从本机列表移除「\(removeTarget?.displayName ?? "")」，之后需要重新登录该账号才能切换。")
        }
    }

    /// AccountCard：52 圆头像 + 12 → 昵称 15.5 SemiBold（当前胶囊）→ 3 → 橘子号 12 → 8 → 右侧动作。
    /// 整卡可点切换；右侧移除按钮独立，因此不用 Button 包裹整行，避免按钮嵌套。
    private func accountCard(_ account: LocalAccount) -> some View {
        let isCurrent = account.userId == currentUserId
        return HStack(spacing: 0) {
            HStack(spacing: 0) {
                OCAvatar(
                    url: account.avatar,
                    size: 52,
                    corner: 26,
                    name: account.displayName
                )

                Color.clear.frame(width: 12, height: 1)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 7) {
                        Text(account.displayName)
                            .font(OCFont.semibold(15.5))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                        if isCurrent {
                            Text("当前")
                                .font(OCFont.regular(11))
                                .foregroundColor(OCTheme.orangeDeep)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(OCTheme.orangeSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        Spacer(minLength: 0)
                    }
                    if !account.orangeNumber.isEmpty {
                        Color.clear.frame(height: 3)
                        Text("橘子号 \(account.orangeNumber)")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !busy && !isCurrent { switchTo(account) }
            }

            Color.clear.frame(width: 8, height: 1)

            if switchingId == account.userId {
                ProgressView()
                    .scaleEffect(0.75)
                    .frame(width: 32, height: 32)
            } else if !isCurrent {
                Button {
                    removeTarget = account
                    showRemoveConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 19))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityLabel("移除账号")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isCurrent ? OCTheme.orangeSoft.opacity(0.35) : OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(isCurrent ? OCTheme.orange.opacity(0.55) : Color.clear, lineWidth: 1)
        )
        .opacity(busy && switchingId != account.userId ? 0.6 : 1)
    }

    private func reload() {
        if let me = app.me, let token = SessionStore.shared.token, !token.isEmpty {
            accounts = MeAccountVault.record(user: me, token: token)
        } else {
            accounts = MeAccountVault.accounts()
        }
    }

    private func switchTo(_ account: LocalAccount) {
        guard !busy, account.userId != currentUserId else { return }
        guard let token = MeAccountVault.token(for: account.userId),
              !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            app.showToast("该账号登录已过期，请重新登录")
            return
        }
        switchingId = account.userId
        Task {
            // 先收掉上一个账号的来电/通话页：CallCenter 与 me.id 无关，
            // 不重置会把 A 账号的来电弹到 B 账号上。
            await CallCenter.shared.reset()
            app.activeConversationId = 0
            let snapshot = account.userSnapshot
            _ = SessionStore.shared.save(token: token, user: snapshot)
            CacheStore.shared.setNamespace("user-\(account.userId)")
            app.conversations = []
            app.friends = []
            app.incomingRequests = []
            app.outgoingRequests = []
            app.notices = []
            app.applyUser(snapshot)
            await app.refreshMe()
            app.restartRealtime()
            await app.refreshAll()
            reload()
            switchingId = nil
            app.showToast("已切换账号")
            dismiss()
        }
    }

    private func addAccount() {
        guard !busy else { return }
        reload()
        let currentId = currentUserId
        adding = true
        Task {
            await app.logout(clearCache: false)
            if currentId > 0 { MeAccountVault.removeToken(for: currentId) }
            adding = false
        }
    }

    private func remove(_ account: LocalAccount) {
        guard account.userId != currentUserId else {
            removeTarget = nil
            app.showToast("不能移除当前账号")
            return
        }
        MeAccountVault.remove(userId: account.userId)
        accounts = MeAccountVault.accounts()
        removeTarget = nil
        app.showToast("已移除账号")
    }
}