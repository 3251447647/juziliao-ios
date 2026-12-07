import Foundation

/// 消息操作判定：菜单可用性、复制/引用/转发的文案口径集中在这里，
/// 与 Android `ChatScreen.kt` 的 buildActions 保持一致。
enum ChatMessageKit {
    static let recallWindowMS: Int64 = 2 * 60 * 1000

    static func isCard(_ message: Message) -> Bool {
        ChatCardPayload.parse(message.content) != nil
    }

    static func copyText(_ message: Message) -> String? {
        guard !message.isRecalled, message.type == "text", !isCard(message) else { return nil }
        let text = (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    static func canForward(_ message: Message) -> Bool {
        guard message.id > 0, !message.isRecalled else { return false }
        if isCard(message) { return true }
        switch message.type {
        case "text":
            return !(message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case "image", "voice", "video":
            return true
        case "system", "group_notice":
            return false
        default:
            return !(message.content ?? "").isEmpty || !(message.mediaUrl ?? "").isEmpty
        }
    }

    /// 气泡引用 / 搜索结果里的单行摘要。
    static func plainText(_ message: Message) -> String {
        if message.isRecalled { return "[消息已撤回]" }
        if let card = ChatCardPayload.parse(message.content) { return card.previewText }
        let content = (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch message.type {
        case "image":
            if MediaContent.isSticker(from: message.content) { return "[表情]" }
            return MediaContent.text(from: message.content) ?? "[图片]"
        case "voice":
            return "[语音] \(max(1, message.duration ?? 0))\""
        case "video":
            return "[视频]"
        case "system", "group_notice":
            return content.isEmpty ? "[系统消息]" : content
        default:
            return content.isEmpty ? "[消息]" : content
        }
    }

    static func searchText(_ message: Message) -> String {
        if ChatCardPayload.isCardContent(message.content) {
            return ChatCardPayload.parse(message.content)?.previewText ?? "[卡片消息]"
        }
        return plainText(message)
    }

    static func canRecall(_ message: Message, meId: Int) -> Bool {
        guard message.id > 0, !message.isRecalled, message.type != "system" else { return false }
        if message.canRecall == true { return true }
        guard (message.senderId ?? 0) == meId else { return false }
        let elapsed = TimeText.nowMillis().subtractingReportingOverflow(message.createdAt)
        guard !elapsed.overflow else { return false }
        return elapsed.partialValue >= 0 && elapsed.partialValue <= recallWindowMS
    }
}
