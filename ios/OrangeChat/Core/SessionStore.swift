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

    /// 读取失败（-34018 缺授权、锁屏、数据损坏）一律返回 nil，由调用方当成「无本地会话」。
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
        guard let value = String(data: data, encoding: .utf8), !value.isEmpty else { return nil }
        return value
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
///
/// 启动安全约定：init 只做「读本地快照 + 一次 Keychain 读取」，
/// 任何一步失败都退化成空会话，不发起网络请求、不批量扫 Keychain、不抛错。
final class SessionStore {
    static let shared = SessionStore()

    private let defaults = UserDefaults.standard
    private let tokenKey = "token"
    private let userKey = "oc.session.user"
    private let accountsKey = "oc.session.accounts"
    private let activeUserIdKey = "oc.session.activeUserId"
    private let accountTokenPrefix = "token-"
    private let userCachePrefix = "oc.session.user-"
    /// token 读取来自其它线程，写入由会话操作驱动；统一读写加锁，避免读到半更新的值。
    private let lock = NSRecursiveLock()

    private var storedToken: String?
    private var storedUser: User?
    private var storedAccounts: [AccountSession]
    private var storedActiveUserId: Int

    var token: String? {
        lock.lock()
        defer { lock.unlock() }
        return storedToken
    }

    var cachedUser: User? {
        lock.lock()
        defer { lock.unlock() }
        return storedUser
    }

    var accounts: [AccountSession] {
        lock.lock()
        defer { lock.unlock() }
        return storedAccounts
    }

    var activeUserId: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedActiveUserId
    }

    private init() {
        storedToken = nil
        storedUser = nil
        storedAccounts = []
        storedActiveUserId = defaults.integer(forKey: activeUserIdKey)
        if storedActiveUserId < 0 {
            storedActiveUserId = 0
        }
        // Keychain 只在 init 里读一次当前 token；账号列表隐私只用 UserDefaults 快照，
        // 各账号 token 由 switchTo 按需读取，避免冷启动批量访问 Keychain。
        storedToken = Keychain.get(tokenKey)
        storedUser = Self.decodeUser(UserDefaults.standard, key: userKey)
        storedAccounts = Self.decodeAccounts(UserDefaults.standard, key: accountsKey)
    }

    // MARK: - 本地快照解析（任何失败都回退空值）

    private static func decodeUser(_ defaults: UserDefaults, key: String) -> User? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            let user = try JSONDecoder().decode(User.self, from: data)
            return user.id > 0 ? user : nil
        } catch {
            // 旧版本字段变更后解码失败：丢掉坏快照，回到登录流程而不是崩在启动路径。
            defaults.removeObject(forKey: key)
            return nil
        }
    }

    private static func decodeAccounts(_ defaults: UserDefaults, key: String) -> [AccountSession] {
        guard let data = defaults.data(forKey: key) else { return [] }
        do {
            let stored = try JSONDecoder().decode([AccountSession].self, from: data)
            // UserDefaults 里 token 永远是空串占位，这里不做 Keychain 补全。
            return stored
                .filter { $0.userId > 0 }
                .sorted { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }
        } catch {
            defaults.removeObject(forKey: key)
            return []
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
        let canActivate = storedActiveUserId == 0 || storedActiveUserId == user.id || storedToken == nil
        guard canActivate else {
            update(user: user)
            return
        }
        storedToken = token
        storedActiveUserId = user.id
        Keychain.set(token, for: tokenKey)
        defaults.set(user.id, forKey: activeUserIdKey)
        update(user: user)
    }

    /// 刷新 token 时同步当前账号快照，不影响账号列表顺序以外的状态。
    /// 非当前账号只写按 userId 隔离的缓存，避免切号后被旧账号快照覆盖。
    func update(user: User) {
        lock.lock()
        defer { lock.unlock() }
        guard user.id > 0 else { return }
        if let data = try? JSONEncoder().encode(user) {
            defaults.set(data, forKey: userCachePrefix + "\(user.id)")
        }
        if user.id == storedActiveUserId {
            storedUser = user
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
        return storedToken == token
    }

    /// 账号切换/退出前保存当前账号快照，避免丢失最新昵称与 token。
    func saveCurrentAccount() {
        lock.lock()
        defer { lock.unlock() }
        guard let user = storedUser, user.id > 0,
              let activeToken = storedToken, !activeToken.isEmpty else { return }
        upsertAccount(user: user, token: activeToken)
    }

    /// 退出当前登录态但保留账号列表，供「切换账号 / 添加账号」使用。
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        storedToken = nil
        storedUser = nil
        storedActiveUserId = 0
        Keychain.delete(tokenKey)
        defaults.removeObject(forKey: userKey)
        defaults.removeObject(forKey: activeUserIdKey)
    }

    // MARK: - 多账号

    func switchTo(userId: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard userId > 0, let account = storedAccounts.first(where: { $0.userId == userId }) else {
            return false
        }
        // Keychain 是 token 的唯一事实来源；账号列表里的 token 只作内存镜像。
        let keychainToken = Keychain.get(accountTokenPrefix + "\(userId)") ?? ""
        let storedTokenForAccount = !keychainToken.isEmpty ? keychainToken : account.token
        guard !storedTokenForAccount.isEmpty else { return false }
        syncAccountToken(userId: userId, token: storedTokenForAccount)
        if storedUser?.id == userId, storedToken == storedTokenForAccount { return true }

        saveCurrentAccount()
        storedToken = storedTokenForAccount
        storedActiveUserId = userId
        Keychain.set(storedTokenForAccount, for: tokenKey)
        defaults.set(userId, forKey: activeUserIdKey)

        let restored = loadCachedUser(userId: userId) ?? User(
            id: account.userId,
            account: account.account,
            nickname: account.nickname ?? "",
            avatar: account.avatar
        )
        storedUser = restored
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
        for index in storedAccounts.indices {
            let key = accountTokenPrefix + "\(storedAccounts[index].userId)"
            guard Keychain.get(key) == token else { continue }
            Keychain.delete(key)
            storedAccounts[index].token = ""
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
        guard userId > 0, userId != storedActiveUserId else { return false }
        guard storedAccounts.contains(where: { $0.userId == userId }) else { return false }
        storedAccounts.removeAll(where: { $0.userId == userId })
        Keychain.delete(accountTokenPrefix + "\(userId)")
        defaults.removeObject(forKey: userCachePrefix + "\(userId)")
        persistAccounts()
        return true
    }

    /// 账号注销成功后彻底移除当前账号；其他账号的会话与缓存保持不变。
    func purgeCurrentAccount() {
        lock.lock()
        defer { lock.unlock() }
        let userId = storedActiveUserId
        if userId > 0 {
            Keychain.delete(accountTokenPrefix + "\(userId)")
            defaults.removeObject(forKey: userCachePrefix + "\(userId)")
            storedAccounts.removeAll(where: { $0.userId == userId })
            persistAccounts()
        }
        storedToken = nil
        storedUser = nil
        storedActiveUserId = 0
        Keychain.delete(tokenKey)
        defaults.removeObject(forKey: userKey)
        defaults.removeObject(forKey: activeUserIdKey)
    }

    // MARK: - 账号列表维护（调用方需已持有 lock）

    /// 当前 token 写回账号列表镜像，保证列表与登录态一致。
    private func syncAccountToken(userId: Int, token: String) {
        guard let index = storedAccounts.firstIndex(where: { $0.userId == userId }) else { return }
        guard storedAccounts[index].token != token else { return }
        storedAccounts[index].token = token
        persistAccounts()
    }

    private func upsertAccount(user: User, token: String) {
        guard user.id > 0, !token.isEmpty else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let existing = storedAccounts.first(where: { $0.userId == user.id })
        let account = AccountSession(
            userId: user.id,
            account: user.account ?? existing?.account,
            nickname: user.nickname,
            avatar: user.avatar,
            token: token,
            updatedAt: now
        )
        storedAccounts.removeAll(where: { $0.userId == user.id })
        storedAccounts.insert(account, at: 0)
        storedAccounts.sort { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }
        persistAccounts()
    }

    private func refreshAccountProfile(_ user: User) {
        guard user.id > 0 else { return }
        guard let index = storedAccounts.firstIndex(where: { $0.userId == user.id }) else {
            if let activeToken = storedToken, !activeToken.isEmpty, storedActiveUserId == user.id {
                upsertAccount(user: user, token: activeToken)
            }
            return
        }
        var account = storedAccounts[index]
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
        storedAccounts[index] = account
        storedAccounts.sort { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }
        persistAccounts()
    }

    private func persistAccounts() {
        // token 只落 Keychain；UserDefaults 里保留空串作为占位，避免明文存 token。
        let sanitized = storedAccounts.map { account -> AccountSession in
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
        return Self.decodeUser(defaults, key: userCachePrefix + "\(userId)")
    }
}
