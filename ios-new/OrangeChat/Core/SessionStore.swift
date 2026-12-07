import Foundation
import Security

/// Keychain 读写：失败（-34018 缺授权、锁屏、数据损坏）一律返回 nil/false，
/// 由调用方当成「没有本地会话」，绝不抛错。
private enum Keychain {
    static let service = "cn.juziliao.chat.ios"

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
        // 先原地更新，再新增：旧值写入失败时不会因「先删后加」丢掉 token。
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess {
            return true
        }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            return SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess
        }
        return status == errSecSuccess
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
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else {
            return nil
        }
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

/// 登录会话：token 存 Keychain，用户快照存 UserDefaults。
///
/// 启动约定：init 只做「一次 Keychain 读取 + 一次快照解码」，
/// 不发起网络请求、不批量访问 Keychain、不抛错；任何一步失败都退化为空会话。
final class SessionStore: @unchecked Sendable {
    static let shared = SessionStore()

    private let defaults: UserDefaults
    private let tokenKey = "session.token"
    private let userKey = "oc.session.user"
    private let lock = NSRecursiveLock()

    private var storedToken: String?
    private var storedUser: User?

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

    var isLoggedIn: Bool {
        lock.lock()
        defer { lock.unlock() }
        return (storedToken?.isEmpty == false) && (storedUser?.id ?? 0) > 0
    }

    var userId: Int {
        cachedUser?.id ?? 0
    }

    private init() {
        defaults = .standard
        // 只读一次：Keychain 读失败即视为未登录；快照解码失败同样回退空会话。
        let token = Keychain.get(tokenKey)
        let user = Self.decodeUser(defaults, key: userKey)
        if let token, !token.isEmpty, let user {
            storedToken = token
            storedUser = user
        } else {
            storedToken = nil
            storedUser = nil
        }
    }

    // MARK: - 写入

    /// 登录 / 刷新成功后写入：token 与用户快照同时落库。
    @discardableResult
    func save(token: String, user: User) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard user.id > 0, !token.isEmpty else { return false }
        let keychainOK = Keychain.set(token, for: tokenKey)
        storedToken = token
        update(user: user)
        return keychainOK
    }

    /// 仅更新用户快照（如刷新 /me、改昵称），不影响 token。
    func update(user: User) {
        lock.lock()
        defer { lock.unlock() }
        guard user.id > 0 else { return }
        storedUser = user
        guard let data = try? JSONEncoder().encode(user) else { return }
        defaults.set(data, forKey: userKey)
    }

    /// 刷新 token（服务端 /auth/refresh 只轮换 token）。
    @discardableResult
    func replaceToken(_ token: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        storedToken = value
        return Keychain.set(value, for: tokenKey)
    }

    /// 清空本地会话：Keychain 与快照都删除。
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        Keychain.delete(tokenKey)
        storedToken = nil
        storedUser = nil
        defaults.removeObject(forKey: userKey)
    }

    // MARK: - 内部

    private static func decodeUser(_ defaults: UserDefaults, key: String) -> User? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            let user = try JSONDecoder().decode(User.self, from: data)
            return user.id > 0 ? user : nil
        } catch {
            // 旧版本字段变化导致解码失败：丢掉坏快照，回到登录流程而不是崩在启动路径。
            defaults.removeObject(forKey: key)
            return nil
        }
    }
}
