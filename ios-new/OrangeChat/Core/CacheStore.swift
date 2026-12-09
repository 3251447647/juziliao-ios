import Foundation

/// 轻量 JSON 缓存：冷启动先展示上次数据，再静默刷新。
/// 按登录用户隔离目录（`user-<id>`），避免多账号数据串台。
///
/// 启动约定：init 只赋值、不碰文件系统；目录在首次使用时解析创建，
/// Caches 不可写时降级到临时目录，最终降级为「不落盘」，任何失败都不抛出。
final class CacheStore: @unchecked Sendable {
    static let shared = CacheStore()

    private let fileManager = FileManager.default
    private var allowedRoot: URL?
    private var namespace = "guest"
    private let lock = NSLock()

    private init() {}

    /// 切换命名空间（登录/切号时调用）。空值回退 guest。
    func setNamespace(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        namespace = trimmed.isEmpty ? "guest" : trimmed
        lock.unlock()
    }

    var currentNamespace: String {
        lock.lock()
        defer { lock.unlock() }
        return namespace
    }

    // MARK: - 读写

    func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let url = fileURL(key),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// 异步落盘：会话列表随每条消息到达都会变，同步写盘与编码会拖慢主线程。
    func save<T: Encodable>(_ value: T, key: String) {
        guard let url = fileURL(key) else { return }
        Self.ioQueue.async {
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    private static let ioQueue = DispatchQueue(label: "cn.juziliao.chat.cache.io", qos: .utility)

    func remove(key: String) {
        guard let url = fileURL(key) else { return }
        try? fileManager.removeItem(at: url)
    }

    func clearNamespace() {
        guard let directory = currentDirectory() else { return }
        let contents = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for item in contents {
            try? fileManager.removeItem(at: item)
        }
    }

    func clearAll() {
        guard let root = allowedRoot else { return }
        try? fileManager.removeItem(at: root)
        lock.lock()
        allowedRoot = nil
        lock.unlock()
    }

    // MARK: - 路径

    /// 根目录：优先 Caches，失败降级临时目录；都不可用返回 nil（调用方跳过读写）。
    private func storageRoot() -> URL? {
        if let existing = allowedRoot { return existing }

        let candidates: [URL] = [
            fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first,
            fileManager.temporaryDirectory
        ].compactMap { $0 }
        for base in candidates {
            let root = base.appendingPathComponent("OrangeChatCache", isDirectory: true)
            if createDirectoryIfNeeded(root) {
                allowedRoot = root
                return root
            }
        }
        return nil
    }

    /// 当前命名空间目录：不建目录时返回 nil，读写直接跳过。
    private func currentDirectory() -> URL? {
        guard let root = storageRoot() else { return nil }
        lock.lock()
        let name = safeName(namespace)
        lock.unlock()
        let directory = root.appendingPathComponent(name, isDirectory: true)
        if createDirectoryIfNeeded(directory) { return directory }
        // 命名空间子目录建不了时退到临时目录，仍失败则不落盘。
        let fallbackRoot = fileManager.temporaryDirectory.appendingPathComponent("OrangeChatCache", isDirectory: true)
        guard createDirectoryIfNeeded(fallbackRoot) else { return nil }
        let fallback = fallbackRoot.appendingPathComponent(name, isDirectory: true)
        return createDirectoryIfNeeded(fallback) ? fallback : nil
    }

    private func fileURL(_ key: String) -> URL? {
        guard let directory = currentDirectory() else { return nil }
        let name = safeName(key)
        guard !name.isEmpty else { return nil }
        return directory.appendingPathComponent(name).appendingPathExtension("json")
    }

    @discardableResult
    private func createDirectoryIfNeeded(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) {
            return isDirectory.boolValue
        }
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            return true
        } catch {
            // 目录不可写：降级到临时目录由上层处理，这里只报告失败。
            return false
        }
    }

    /// 命名空间 / 键都是代码常量与 id 拼接，这里再做白名单收敛防 `../` 逃逸。
    private func safeName(_ raw: String) -> String {
        let allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-"
        let cleaned = String(raw.map { allowed.contains($0) ? $0 : "_" })
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." {
            return "cache"
        }
        return String(cleaned.prefix(120))
    }
}

/// 缓存键：按用户隔离，避免切号后读到上一个账号的数据。
enum CacheKey {
    static func conversations(userId: Int) -> String { "user-\(userId)-conversations" }
    static func friends(userId: Int) -> String { "user-\(userId)-friends" }
    static func notices(userId: Int) -> String { "user-\(userId)-notices" }
    static func requests(userId: Int) -> String { "user-\(userId)-requests" }
    static func messages(conversationId: Int) -> String { "conversation-\(conversationId)-messages" }
}
