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

/// 多账号切换：点击账号替换 SessionStore 的 token 与用户快照。
/// 服务端 logout 会作废当前账号全部 token，因此「添加账号」后当前账号需要重新登录。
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
        ScrollView {
            VStack(spacing: 10) {
                Text("点击账号即可切换，本地聊天记录按账号隔离。")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)

                if accounts.isEmpty {
                    OCEmptyState(
                        icon: "person.crop.circle.badge.questionmark",
                        title: "还没有可切换的账号",
                        subtitle: "登录其他账号后会自动出现在这里"
                    )
                    .padding(.top, 40)
                } else {
                    ForEach(accounts) { account in
                        accountRow(account)
                    }
                }

                VStack(spacing: 6) {
                    OCPrimaryButton(
                        title: adding ? "正在退出…" : "添加账号",
                        loading: adding,
                        enabled: !busy,
                        action: addAccount
                    )
                    Text("添加账号会退出当前登录并回到登录页，账号列表不会清空。")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 14)
            }
            .padding(16)
            .padding(.bottom, 26)
        }
        .background(OCTheme.background)
        .navigationTitle("切换账号")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { reload() }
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

    private func accountRow(_ account: LocalAccount) -> some View {
        let isCurrent = account.userId == currentUserId
        let hasToken = isCurrent || MeAccountVault.hasToken(for: account.userId)
        return HStack(spacing: 8) {
            Button {
                switchTo(account)
            } label: {
                HStack(spacing: 12) {
                    OCAvatar(
                        url: account.avatar,
                        size: 48,
                        corner: 14,
                        name: account.displayName
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(account.displayName)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(OCTheme.text)
                                .lineLimit(1)
                            if isCurrent {
                                Text("当前")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(OCTheme.primaryDark)
                                    .padding(.horizontal, 7)
                                    .frame(height: 18)
                                    .background(OCTheme.primary.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                        }
                        Text(accountLine(account, hasToken: hasToken))
                            .font(.system(size: 11))
                            .foregroundColor(hasToken ? OCTheme.secondaryText : OCTheme.danger)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if switchingId == account.userId {
                        ProgressView().scaleEffect(0.75)
                    }
                    if !isCurrent {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OCTheme.tertiaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy || isCurrent || !hasToken)

            if !isCurrent {
                Button {
                    removeTarget = account
                    showRemoveConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityLabel("移除账号")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 72)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(busy && switchingId != account.userId ? 0.6 : 1)
    }

    private func accountLine(_ account: LocalAccount, hasToken: Bool) -> String {
        if !hasToken { return "登录已过期，请重新登录" }
        if !account.orangeNumber.isEmpty { return "橘子号 \(account.orangeNumber)" }
        let value = (account.account ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子号未同步" : "账号 \(value)"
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
