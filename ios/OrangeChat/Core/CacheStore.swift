import Foundation

/// 轻量 JSON 缓存：冷启动先展示上次数据，再静默刷新。
/// 按登录用户隔离目录，避免多账号数据串台。
final class CacheStore {
    static let shared = CacheStore()

    private let queue = DispatchQueue(label: "cn.juziliao.chat.cache")
    private let fileManager = FileManager.default
    private let rootURL: URL
    private var userNamespace = "guest"

    private init() {
        let base = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        rootURL = base.appendingPathComponent("OrangeChatCache", isDirectory: true)
        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: directoryURL(), withIntermediateDirectories: true)
    }

    func setNamespace(_ namespace: String) {
        queue.sync {
            userNamespace = namespace
            try? fileManager.createDirectory(at: directoryURL(), withIntermediateDirectories: true)
        }
    }

    private func directoryURL() -> URL {
        rootURL.appendingPathComponent(userNamespace, isDirectory: true)
    }

    private func fileURL(_ key: String) -> URL {
        directoryURL().appendingPathComponent(key).appendingPathExtension("json")
    }

    func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        queue.sync {
            guard let data = try? Data(contentsOf: fileURL(key)) else { return nil }
            return try? JSONDecoder().decode(type, from: data)
        }
    }

    func save<T: Encodable>(_ value: T, key: String) {
        let target = queue.sync { fileURL(key) }
        queue.async {
            do {
                try self.fileManager.createDirectory(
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
        queue.sync {
            try? fileManager.removeItem(at: fileURL(key))
        }
    }

    /// 退出登录时清理当前账号命名空间下的会话与消息缓存；好友/通知等其它快照保留。
    func clearChatCache() {
        queue.sync {
            let directory = directoryURL()
            guard let files = try? fileManager.contentsOfDirectory(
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
    }

    func totalSize() -> Int64 {
        queue.sync {
            guard let enumerator = fileManager.enumerator(
                at: rootURL,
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
    }

    func clearAll() {
        queue.async {
            try? self.fileManager.removeItem(at: self.rootURL)
            try? self.fileManager.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
            try? self.fileManager.createDirectory(at: self.directoryURL(), withIntermediateDirectories: true)
        }
    }
}
