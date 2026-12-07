import Foundation

/// 轻量 JSON 缓存：冷启动先展示上次数据，再静默刷新。
/// 按登录用户隔离目录，避免多账号数据串台。
///
/// 启动安全约定：init 只赋值、不碰文件系统；目录在首次使用时才解析创建，
/// caches 目录不可写时自动降级到临时目录，最终降级为「不落盘」，任何失败都不抛出。
final class CacheStore {
    static let shared = CacheStore()

    private let fileManager = FileManager.default
    private var rootURL: URL?
    private var userNamespace = "guest"

    /// 根目录解析只发生一次，锁内完成即可；读写本身不加锁免阻塞主线程。
    private let lock = NSLock()

    private init() {}

    func setNamespace(_ namespace: String) {
        let value = namespace.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        userNamespace = value.isEmpty ? "guest" : value
        lock.unlock()
        ensureDirectories()
    }

    // MARK: - 路径

    /// 根目录解析：优先 caches，失败降级临时目录；都失败返回 nil（调用方直接跳过读写）。
    private func storageRoot() -> URL? {
        if let root = rootURL {
            return root
        }
        let bases = [
            fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first,
            fileManager.temporaryDirectory
        ]
        .compactMap { $0 }
        for base in bases {
            let candidate = base.appendingPathComponent("OrangeChatCache", isDirectory: true)
            if createDirectoryIfNeeded(candidate) {
                rootURL = candidate
                return candidate
            }
        }
        return nil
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
            return false
        }
    }

    private func ensureDirectories() {
        lock.lock()
        defer { lock.unlock() }
        _ = directoryURL()
    }

    /// 必须在 lock 内调用：rootURL / userNamespace 只在这里读取组合。
    private func directoryURL() -> URL? {
        guard let root = storageRoot() else { return nil }
        let target = root.appendingPathComponent(safeName(userNamespace), isDirectory: true)
        return createDirectoryIfNeeded(target) ? target : nil
    }

    private func fileURL(_ key: String) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        guard let directory = directoryURL() else { return nil }
        return directory.appendingPathComponent(safeName(key)).appendingPathExtension("json")
    }

    /// 命名空间/缓存键都是代码常量与 id 拼接，这里再做一次白名单收敛，防止 `../` 逃出目录。
    private func safeName(_ raw: String) -> String {
        let cleaned = raw.replacingOccurrences(
            of: "[^A-Za-z0-9._-]",
            with: "_",
            options: .regularExpression
        )
        if cleaned == "." || cleaned == ".." || cleaned.isEmpty {
            return "cache"
        }
        return String(cleaned.prefix(120))
    }

    // MARK: - 读写

    func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let target = fileURL(key),
              let data = try? Data(contentsOf: target) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func save<T: Encodable>(_ value: T, key: String) {
        // 先同步取路径，后台线程只负责编码与落盘；缓存不可用时直接丢弃这次写入。
        guard let target = fileURL(key) else { return }
        let fm = FileManager.default
        DispatchQueue.global(qos: .utility).async {
            do {
                try fm.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let data = try JSONEncoder().encode(value)
                try data.write(to: target, options: .atomic)
            } catch {
                // 缓存失败不影响主流程
            }
        }
    }

    func remove(key: String) {
        guard let target = fileURL(key) else { return }
        try? fileManager.removeItem(at: target)
    }

    /// 退出登录时清理当前账号命名空间下的会话与消息缓存；好友/通知等其它快照保留。
    func clearChatCache() {
        let directory: URL?
        lock.lock()
        directory = directoryURL()
        lock.unlock()
        guard let directory,
              let files = try? fileManager.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: nil
              ) else { return }
        for file in files {
            let name = file.deletingPathExtension().lastPathComponent
            if name == "conversations" || name.hasPrefix("messages-") {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    func totalSize() -> Int64 {
        lock.lock()
        let root = directoryURL()
        lock.unlock()
        guard let root,
              let enumerator = fileManager.enumerator(
                  at: root,
                  includingPropertiesForKeys: [.fileSizeKey],
                  options: [.skipsHiddenFiles]
              ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    func clearAll() {
        lock.lock()
        let previous = rootURL
        rootURL = nil
        userNamespace = "guest"
        lock.unlock()
        if let previous {
            try? fileManager.removeItem(at: previous)
        }
        ensureDirectories()
    }
}
