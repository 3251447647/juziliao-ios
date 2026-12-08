import Foundation

/// 聊天草稿：按会话保存未发送文本，供首页会话行显示「[草稿] …」。
/// 对齐 Android `ui/screens/chat/DraftStore.kt`：键为 `draft.<conversationId>`，空文本即删除。
enum ChatDraftStore {
    private static let prefsKey = "oc_chat_draft"
    private static let keyPrefix = "draft."

    /// 全量草稿：conversationId -> 文本。首页进入/回到前台时读取一次。
    static func loadAll() -> [Int: String] {
        let raw = UserDefaults.standard.dictionary(forKey: prefsKey) ?? [:]
        var result: [Int: String] = [:]
        for (key, value) in raw {
            guard key.hasPrefix(keyPrefix),
                  let conversationId = Int(key.dropFirst(keyPrefix.count)),
                  let text = value as? String else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { result[conversationId] = trimmed }
        }
        return result
    }

    static func load(conversationId: Int) -> String {
        let raw = UserDefaults.standard.dictionary(forKey: prefsKey) ?? [:]
        return ((raw[keyPrefix + "\(conversationId)"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func save(_ text: String, conversationId: Int) {
        var raw = UserDefaults.standard.dictionary(forKey: prefsKey) ?? [:]
        let key = keyPrefix + "\(conversationId)"
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            raw.removeValue(forKey: key)
        } else {
            raw[key] = text
        }
        UserDefaults.standard.set(raw, forKey: prefsKey)
    }

    static func remove(conversationId: Int) {
        save("", conversationId: conversationId)
    }
}
