import Foundation
import Security

private enum Keychain {
    private static let service = "cn.juziliao.chat.ios"

    @discardableResult
    static func set(_ value: String, for key: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        // 优先原地更新：旧实现先删后加，写入失败（锁屏/并发）会直接丢失 token。
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return true }

        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            return SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess
        }
        return addStatus == errSecSuccess
    }

    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// 本机多账号会话：账号列表常驻，token 按 userId 存在 Keychain；
/// 当前 token / 用户快照保持原有接口，兼容既有调用点。
final class SessionStore {
    static let shared = SessionStore()

    private let defaults = UserDefaults.standard
    private let tokenKey = "token"
    private let userKey = "oc.session.user"
    private let accountsKey = "oc.session.accounts"
    private let activeUserIdKey = "oc.session.activeUserId"
    private let accountTokenPrefix = "token-"
    private let userCachePrefix = "oc.session.user-"
    /// 并发刷新与切号会同时读写会话状态，所有变异操作串行化。
    private let lock = NSRecursiveLock()

    private(set) var token: String?
    private(set) var cachedUser: User?
    private(set) var accounts: [AccountSession]
    private(set) var activeUserId: Int

    private init() {
        accounts = []
        activeUserId = defaults.integer(forKey: activeUserIdKey)
        if let data = defaults.data(forKey: accountsKey),
           let stored = try? JSONDecoder().decode([AccountSession].self, from: data) {
            accounts = stored.compactMap { account in
                guard account.userId > 0 else { return nil }
                var hydrated = account
                let storedToken = account.token.isEmpty
                    ? Keychain.get(accountTokenPrefix + "\(account.userId)")
                    : account.token
                hydrated.token = storedToken ?? ""
                return hydrated
            }
            accounts.sort { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }
        }

        token = Keychain.get(tokenKey)
        if let data = defaults.data(forKey: userKey) {
            cachedUser = try? JSONDecoder().decode(User.self, from: data)
        }
        if activeUserId == 0, let user = cachedUser {
            activeUserId = user.id
            defaults.set(user.id, forKey: activeUserIdKey)
        }
        // 冷启动时全局 token 可能因 Keychain 写入失败/系统锁屏而缺失：
        // 用当前账号自己的 token 兜底恢复，避免无端回到登录页。
        if token?.isEmpty != false,
           activeUserId > 0,
           let restored = Keychain.get(accountTokenPrefix + "\(activeUserId)"),
           !restored.isEmpty {
            token = restored
            Keychain.set(restored, forKey: tokenKey)
        }
        if cachedUser == nil, activeUserId > 0 {
            cachedUser = loadCachedUser(userId: activeUserId)
        }
        if cachedUser == nil,
           activeUserId > 0,
           let account = accounts.first(where: { $0.userId == activeUserId }) {
            cachedUser = User(
                id: account.userId,
                account: account.account,
                nickname: account.nickname ?? "",
                avatar: account.avatar
            )
        }
        // 上次切号若在写入中途退出，优先用当前账号在 Keychain 的 token 修正全局 token。
        if activeUserId > 0,
           let currentToken = token,
           let account = accounts.first(where: { $0.userId == activeUserId }),
           !account.token.isEmpty,
           currentToken != account.token {
            token = account.token
            Keychain.set(account.token, forKey: tokenKey)
        }
        // 老版本只有单账号 token/用户快照：升级后自动补进账号列表。
        if let user = cachedUser,
           let activeToken = token,
           !activeToken.isEmpty {
            if !accounts.contains(where: { $0.userId == user.id }) {
                upsertAccount(user: user, token: activeToken)
            } else if let index = accounts.firstIndex(where: { $0.userId == user.id }),
                      accounts[index].token.isEmpty {
                accounts[index].token = activeToken
                Keychain.set(activeToken, for: accountTokenPrefix + "\(user.id)")
                persistAccounts()
            }
        }
    }

    // MARK: - 当前会话

    func save(token: String, user: User) {
        lock.lock()
        defer { lock.unlock() }
        guard user.id > 0, !token.isEmpty else { return }
        Keychain.set(token, for: accountTokenPrefix + "\(user.id)")
        upsertAccount(user: user, token: token)

        // 旧会话的刷新/事件迟到了：只更新该账号自己的快照，不接管当前登录态。
        let canActivate = activeUserId == 0 || activeUserId == user.id || self.token == nil
        guard canActivate else {
            update(user: user)
            return
        }
        self.token = token
        activeUserId = user.id
        Keychain.set(token, for: tokenKey)
        defaults.set(user.id, forKey: activeUserIdKey)
        update(user: user)
    }

    /// 刷新 token 时同步当前账号快照，不影响账号列表顺序以外的状态。
    /// 非当前账号只写按 userId 隔离的缓存，避免切号后被旧账号快照覆盖。
    func update(user: User) {
        lock.lock()
        defer { lock.unlock() }
        if let data = try? JSONEncoder().encode(user) {
            defaults.set(data, forKey: userCachePrefix + "\(user.id)")
        }
        if user.id == activeUserId {
            cachedUser = user
            if let data = try? JSONEncoder().encode(user) {
                defaults.set(data, forKey: userKey)
            }
        }
        refreshAccountProfile(user)
    }

    /// 原子判断某个 token 是否仍是当前登录 token（用于丢弃旧请求回包）。
    func isCurrent(token: String?) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return self.token == token
    }

    /// 账号切换/退出前保存当前账号快照，避免丢失最新昵称与 token。
    func saveCurrentAccount() {
        lock.lock()
        defer { lock.unlock() }
        guard let user = cachedUser, user.id > 0, let activeToken = token, !activeToken.isEmpty else { return }
        upsertAccount(user: user, token: activeToken)
    }

    /// 退出当前登录态但保留账号列表，供「切换账号 / 添加账号」使用。
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        token = nil
        cachedUser = nil
        activeUserId = 0
        Keychain.delete(tokenKey)
        defaults.removeObject(forKey: userKey)
        defaults.removeObject(forKey: activeUserIdKey)
    }

    // MARK: - 多账号

    func switchTo(userId: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard userId > 0, let account = accounts.first(where: { $0.userId == userId }) else {
            return false
        }
        // Keychain 是 token 的唯一事实来源；账号列表里的 token 只作内存镜像。
        let keychainToken = Keychain.get(accountTokenPrefix + "\(userId)") ?? ""
        let storedToken = !keychainToken.isEmpty ? keychainToken : account.token
        guard !storedToken.isEmpty else { return false }
        syncAccountToken(userId: userId, token: storedToken)
        if cachedUser?.id == userId, token == storedToken { return true }

        saveCurrentAccount()
        token = storedToken
        activeUserId = userId
        Keychain.set(storedToken, for: tokenKey)
        defaults.set(userId, forKey: activeUserIdKey)

        let restored = loadCachedUser(userId: userId) ?? User(
            id: account.userId,
            account: account.account,
            nickname: account.nickname ?? "",
            avatar: account.avatar
        )
        cachedUser = restored
        if let data = try? JSONEncoder().encode(restored) {
            defaults.set(data, forKey: userKey)
            defaults.set(data, forKey: userCachePrefix + "\(userId)")
        }
        return true
    }

    /// 服务端确认 token 失效：清掉该账号的凭据但保留账号列表，等待重新登录。
    func invalidateToken(_ token: String) {
        lock.lock()
        defer { lock.unlock() }
        guard !token.isEmpty else { return }
        var changed = false
        for index in accounts.indices {
            let key = accountTokenPrefix + "\(accounts[index].userId)"
            guard Keychain.get(key) == token else { continue }
            Keychain.delete(key)
            accounts[index].token = ""
            changed = true
        }
        if changed {
            persistAccounts()
        }
    }

    @discardableResult
    func removeAccount(userId: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard userId > 0, userId != activeUserId else { return false }
        guard accounts.contains(where: { $0.userId == userId }) else { return false }
        accounts.removeAll(where: { $0.userId == userId })
        Keychain.delete(accountTokenPrefix + "\(userId)")
        defaults.removeObject(forKey: userCachePrefix + "\(userId)")
        persistAccounts()
        return true
    }

    /// 账号注销成功后彻底移除当前账号；其他账号的会话与缓存保持不变。
    func purgeCurrentAccount() {
        lock.lock()
        defer { lock.unlock() }
        let userId = activeUserId
        if userId > 0 {
            Keychain.delete(accountTokenPrefix + "\(userId)")
            defaults.removeObject(forKey: userCachePrefix + "\(userId)")
            accounts.removeAll(where: { $0.userId == userId })
            persistAccounts()
        }
        token = nil
        cachedUser = nil
        activeUserId = 0
        Keychain.delete(tokenKey)
        defaults.removeObject(forKey: userKey)
        defaults.removeObject(forKey: activeUserIdKey)
    }

    /// 当前 token 写回账号列表镜像，保证列表与登录态一致。
    private func syncAccountToken(userId: Int, token: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let index = accounts.firstIndex(where: { $0.userId == userId }) else { return }
        guard accounts[index].token != token else { return }
        accounts[index].token = token
        persistAccounts()
    }

    private func upsertAccount(user: User, token: String) {
        lock.lock()
        defer { lock.unlock() }
        guard user.id > 0, !token.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let existing = accounts.first(where: { $0.userId == user.id })
        let account = AccountSession(
            userId: user.id,
            account: user.account ?? existing?.account,
            nickname: user.nickname,
            avatar: user.avatar,
            token: token,
            updatedAt: now
        )
        accounts.removeAll(where: { $0.userId == user.id })
        accounts.insert(account, at: 0)
        accounts.sort { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }
        persistAccounts()
    }

    private func refreshAccountProfile(_ user: User) {
        guard user.id > 0 else { return }
        guard let index = accounts.firstIndex(where: { $0.userId == user.id }) else {
            if let activeToken = token, !activeToken.isEmpty, activeUserId == user.id {
                upsertAccount(user: user, token: activeToken)
            }
            return
        }
        var account = accounts[index]
        var changed = false
        if let value = user.account, account.account != value {
            account.account = value
            changed = true
        }
        if account.nickname != user.nickname {
            account.nickname = user.nickname
            changed = true
        }
        if account.avatar != user.avatar {
            account.avatar = user.avatar
            changed = true
        }
        guard changed else { return }
        account.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        accounts[index] = account
        accounts.sort { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }
        persistAccounts()
    }

    private func persistAccounts() {
        lock.lock()
        defer { lock.unlock() }
        // token 只落 Keychain；UserDefaults 里保留空串作为占位，避免明文存 token。
        let sanitized = accounts.map { account -> AccountSession in
            var value = account
            value.token = ""
            return value
        }
        if let data = try? JSONEncoder().encode(sanitized) {
            defaults.set(data, forKey: accountsKey)
        }
    }

    private func loadCachedUser(userId: Int) -> User? {
        guard userId > 0 else { return nil }
        if let data = defaults.data(forKey: userCachePrefix + "\(userId)") {
            return try? JSONDecoder().decode(User.self, from: data)
        }
        return nil
    }
}
