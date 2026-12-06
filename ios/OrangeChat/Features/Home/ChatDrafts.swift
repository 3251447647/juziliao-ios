import Foundation

/// 会话输入框草稿：只跟 conversationId 绑定，与账号数据/同步无关，所以用 UserDefaults（对齐 Android SharedPreferences）。
/// ChatView 负责在输入变化时 set、进入会话时 get、发送或清空时 clear；会话列表用 all() 展示「[草稿] 前缀」。
enum ChatDrafts {
    private static let keyPrefix = "oc.chat.draft."

    private static func key(_ conversationId: Int) -> String {
        "\(keyPrefix)\(conversationId)"
    }

    /// 保存草稿；内容为空白时等同于清除，避免列表展示空草稿。
    static func set(_ text: String, conversationId: Int) {
        guard conversationId > 0 else { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            clear(conversationId: conversationId)
        } else {
            UserDefaults.standard.set(text, forKey: key(conversationId))
        }
    }

    static func get(conversationId: Int) -> String? {
        guard conversationId > 0,
              let text = UserDefaults.standard.string(forKey: key(conversationId)),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    static func clear(conversationId: Int) {
        guard conversationId > 0 else { return }
        UserDefaults.standard.removeObject(forKey: key(conversationId))
    }

    /// 全部非空草稿，供会话列表一次性读取，避免逐行访问 UserDefaults。
    static func all() -> [Int: String] {
        var result: [Int: String] = [:]
        for (fullKey, value) in UserDefaults.standard.dictionaryRepresentation() where fullKey.hasPrefix(keyPrefix) {
            guard let conversationId = Int(fullKey.dropFirst(keyPrefix.count)),
                  let text = value as? String,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            result[conversationId] = text
        }
        return result
    }
}
