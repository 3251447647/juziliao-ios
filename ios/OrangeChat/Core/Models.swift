import Foundation

// MARK: - 通用

struct EmptyResponse: Codable {
    init() {}

    init(from decoder: Decoder) throws {}

    func encode(to encoder: Encoder) throws {}
}

struct UserBrief: Codable, Hashable {
    var id: Int
    var nickname: String?
    var avatar: String?
}

struct User: Codable, Hashable, Identifiable {
    var id: Int
    var account: String?
    var orangeId: String?
    var nickname: String
    var avatar: String?
    var momentCover: String?
    var signature: String?
    var gender: Int?
    var region: String?
    var createdAt: Int64?
    var isFriend: Bool?
    var requestPending: Bool?
    var coins: Int?
    var vipLevel: Int?
    var vipExpireAt: Int64?
    var prettyId: Bool?
    var email: String?
    var emailVerified: Bool?
    var hasPaymentPassword: Bool?
    var online: Bool?
    var friendAddMode: String?
    var friendQuestion: String?
    var friendRequestsBlocked: Bool?
    var status: String?
    var banReason: String?
    var bannedAt: Int64?

    var displayName: String {
        nickname.isEmpty ? "橘子用户" : nickname
    }

    var orangeNumber: String {
        orangeId ?? ""
    }

    var genderText: String {
        switch gender ?? 0 {
        case 1: return "男"
        case 2: return "女"
        default: return "保密"
        }
    }

    /// VIP 过期后按 0 处理。
    var effectiveVipLevel: Int {
        guard let level = vipLevel, level > 0 else { return 0 }
        if let expire = vipExpireAt, expire > 0, expire <= Int64(Date().timeIntervalSince1970 * 1000) {
            return 0
        }
        return min(9, max(0, level))
    }

    var isPretty: Bool { prettyId ?? false }

    var isBanned: Bool {
        (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "banned"
    }

    var hasPaymentPasswordSet: Bool { hasPaymentPassword ?? false }

    var coinBalance: Int { max(0, coins ?? 0) }
}

private struct UserWrapper: Decodable {
    let user: User
}

/// GET /me、PATCH /me 可能直接返回 user，也可能包一层 {"user": ...}
struct UserPayload: Decodable {
    let user: User

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let direct = try? container.decode(User.self) {
            user = direct
            return
        }
        user = try container.decode(UserWrapper.self).user
    }
}

/// 账号安全接口可能返回 user / {user} / 空对象；没有 user 时由调用方刷新 /me。
struct AccountUpdateResponse: Decodable {
    let user: User?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let direct = try? container.decode(User.self) {
            user = direct
            return
        }
        user = (try? container.decode(UserWrapper.self))?.user
    }
}

struct UserDetail: Decodable {
    var user: User
    var isFriend: Bool?
    var requestPending: Bool?
    var friendAddMode: String?
    var friendQuestion: String?
    var friendRequestsBlocked: Bool?
}

struct FriendChannels: Codable, Hashable {
    var group: Bool?
    var qr: Bool?
    var card: Bool?
}

struct PrivacySettings: Codable, Hashable {
    var blockFriendRequests: Bool?
    var friendAddMode: String?
    var friendQuestion: String?
    var hasFriendAnswer: Bool?
    var friendChannels: FriendChannels?
    var showOnlineStatus: Bool?
    var momentVisibility: String?
}

struct UserListResponse: Decodable {
    var users: [User]
}

struct AuthResponse: Decodable {
    var token: String
    var user: User
}

// MARK: - 消息

/// 服务端消息的引用回复信息；旧消息或未回复的消息没有该字段。
struct ReplyTo: Codable, Hashable {
    var messageId: Int?
    var senderId: Int?
    var senderName: String?
    var type: String?
    var preview: String?

    var displaySenderName: String {
        let name = senderName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "对方" : name
    }

    var displayPreview: String {
        let text = preview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty {
            // 服务端可能把引用预览写成 sticker:true 的 JSON 正文。
            if MediaContent.isSticker(from: text) { return "[表情]" }
            return text
        }
        switch type ?? "" {
        case "image": return "[图片]"
        case "voice": return "[语音]"
        default: return "消息"
        }
    }
}

/// 图片/视频尺寸：服务端可能直接下发 mediaWidth/mediaHeight，也可能只在 content JSON 里带 width/height。
struct MediaSize: Codable, Hashable {
    var width: Int
    var height: Int

    var aspectRatio: Double {
        guard width > 0, height > 0 else { return 4.0 / 3.0 }
        return Double(width) / Double(height)
    }
}

enum MediaContent {
    static func size(from content: String?) -> MediaSize? {
        guard let content,
              let data = content.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any] else {
            return nil
        }
        guard let width = intValue(object["width"]),
              let height = intValue(object["height"]),
              width > 0,
              height > 0 else { return nil }
        return MediaSize(width: width, height: height)
    }

    /// 自定义表情：图片消息 content JSON 里的 sticker:true。
    static func isSticker(from content: String?) -> Bool {
        guard let content,
              let data = content.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any] else {
            return false
        }
        if let flag = object["sticker"] as? Bool { return flag }
        if let flag = object["sticker"] as? NSNumber { return flag.boolValue }
        return false
    }

    /// content JSON 里的媒体地址（自定义表情的 url）。
    static func mediaURL(from content: String?) -> String? {
        guard let content,
              let data = content.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any] else {
            return nil
        }
        guard let value = (object["url"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty else { return nil }
        return value
    }

    /// 图片/视频附带文字说明，统一存在 content JSON 的 text 字段。
    static func text(from content: String?) -> String? {
        guard let content,
              let data = content.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any] else {
            return nil
        }
        let value = (object["text"] as? String ?? object["caption"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }
}

struct Message: Codable, Hashable, Identifiable {
    var id: Int
    var conversationId: Int?
    var senderId: Int?
    var sender: UserBrief?
    var type: String
    var content: String?
    var mediaUrl: String?
    var duration: Int?
    var clientId: String?
    var createdAt: Int64
    var recalled: Bool?
    var senderVipLevel: Int?
    var senderPretty: Bool?
    var senderOrangeId: String?
    var senderOnline: Bool?
    var senderGroupNickname: String? = nil
    var replyTo: ReplyTo?
    var mediaWidth: Int? = nil
    var mediaHeight: Int? = nil
    /// 服务端撤回权限：群主可撤回管理员、管理员可撤回普通成员；旧服务端不下发时由本地规则兜底。
    var canRecall: Bool? = nil
    var recalledBy: Int? = nil
    var recalledByRole: String? = nil
    var recalledByName: String? = nil
    /// 发送者在该群的职务：owner / admin / member / 空；旧服务端不下发时为 nil。
    var senderGroupRole: String? = nil

    var mediaSize: MediaSize? {
        if let mediaWidth, let mediaHeight, mediaWidth > 0, mediaHeight > 0 {
            return MediaSize(width: mediaWidth, height: mediaHeight)
        }
        return MediaContent.size(from: content)
    }
}

struct PinListResponse: Decodable {
    var messages: [Message]
}

struct MessagePage: Decodable {
    var messages: [Message]
    var hasMore: Bool?
}

struct MessageResponse: Decodable {
    var message: Message
}

// MARK: - 全局聊天记录搜索（1.8）

/// 一条全局聊天记录搜索结果。
/// 后端把消息与所属会话摘要放在同一层，这里拍平成展示字段，视图层无需再拆包。
struct MessageSearchHit: Decodable, Hashable, Identifiable {
    var message: Message
    var conversationId: Int
    var conversationTitle: String
    var conversationType: String
    var conversationAvatar: String?

    var id: Int { message.id }

    var isGroupConversation: Bool { conversationType == "group" }

    /// 会话标题兜底：空标题按会话类型显示。
    var displayTitle: String {
        let title = conversationTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        return isGroupConversation ? "群聊" : "聊天"
    }

    private enum CodingKeys: String, CodingKey {
        case message
        case conversation
    }

    private enum ConversationKeys: String, CodingKey {
        case id
        case type
        case title
        case avatar
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try container.decode(Message.self, forKey: .message)
        if let conversation = try? container.nestedContainer(
            keyedBy: ConversationKeys.self,
            forKey: .conversation
        ) {
            conversationId = (try? conversation.decode(Int.self, forKey: .id))
                ?? message.conversationId
                ?? 0
            conversationType = (try? conversation.decode(String.self, forKey: .type)) ?? ""
            conversationTitle = (try? conversation.decode(String.self, forKey: .title)) ?? ""
            conversationAvatar = try? conversation.decode(String.self, forKey: .avatar)
        } else {
            conversationId = message.conversationId ?? 0
            conversationType = ""
            conversationTitle = ""
            conversationAvatar = nil
        }
    }
}

/// 全局聊天记录搜索分页；缺失的 results / hasMore 按空结果处理。
struct MessageSearchPage: Decodable {
    var results: [MessageSearchHit]
    var hasMore: Bool

    private enum CodingKeys: String, CodingKey {
        case results
        case hasMore
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        results = (try? container.decode([MessageSearchHit].self, forKey: .results)) ?? []
        hasMore = (try? container.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
    }
}

enum MessageStatus: String, Codable {
    case sending
    case sent
    case failed
}

struct ChatMessage: Codable, Hashable, Identifiable {
    var localId: String
    var serverId: Int?
    var conversationId: Int
    var senderId: Int
    var senderName: String
    var senderAvatar: String
    var type: String
    var content: String
    var mediaUrl: String
    var duration: Int
    var createdAt: Int64
    var status: MessageStatus
    var localMediaPath: String?
    var recalled: Bool? = nil
    var senderVipLevel: Int? = nil
    var senderPretty: Bool? = nil
    var senderOrangeId: String? = nil
    var senderOnline: Bool? = nil
    var replyTo: ReplyTo? = nil
    var mediaWidth: Int? = nil
    var mediaHeight: Int? = nil
    var senderGroupNickname: String? = nil
    var canRecall: Bool? = nil
    var recalledBy: Int? = nil
    var recalledByRole: String? = nil
    var recalledByName: String? = nil
    /// 发送者在该群的职务：owner / admin / member / 空；旧服务端不下发时为 nil。
    var senderGroupRole: String? = nil

    var id: String { localId }

    /// 群职务标识（小写、去空白）。
    var senderGroupRoleKey: String {
        (senderGroupRole ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    /// 昵称旁的小角标文案：群主 / 管理员；普通成员或单聊为 nil。
    var senderGroupRoleTitle: String? {
        switch senderGroupRoleKey {
        case "owner": return "群主"
        case "admin": return "管理员"
        default: return nil
        }
    }

    var mediaSize: MediaSize? {
        if let mediaWidth, let mediaHeight, mediaWidth > 0, mediaHeight > 0 {
            return MediaSize(width: mediaWidth, height: mediaHeight)
        }
        return MediaContent.size(from: content)
    }

    var isSystem: Bool { type == "system" }
    var isRecalled: Bool { recalled ?? false }
    /// 自定义表情包消息：沿用 image 类型，content 里带 sticker:true。
    var isSticker: Bool {
        type == "image" && !isVideo && MediaContent.isSticker(from: content)
    }
    var isVideo: Bool {
        if type == "video" { return true }
        guard type == "image" else { return false }
        return mediaUrl.lowercased().split(separator: "?").first.map { $0.hasSuffix(".mp4") } == true
    }
    var isCard: Bool { type == "text" && ChatCard.parse(content) != nil }
    var card: ChatCard? { ChatCard.parse(content) }
    var vipLevel: Int { max(0, min(9, senderVipLevel ?? 0)) }
    var isPretty: Bool { senderPretty ?? false }

    /// 群公告卡片：服务端消息类型 group_notice，兼容正文里的 group_notice 卡片。
    var isGroupNotice: Bool { type == "group_notice" || card?.isGroupNotice == true }
    var groupNotice: GroupNoticePayload? {
        if type == "group_notice" { return GroupNoticePayload.parse(content) }
        guard let card, card.isGroupNotice else { return nil }
        return GroupNoticePayload(
            notice: card.notice ?? card.note ?? card.title,
            title: card.title,
            updatedAt: card.updatedAt,
            images: card.noticeImages,
            summary: card.notice ?? card.note ?? card.title
        )
    }

    /// 通话记录卡片：服务端 type=call 的 JSON 正文，兼容旧 text 卡片。
    var callCard: ChatCard? {
        if let card, card.isCall { return card }
        if type == "call" { return ChatCard.parseCall(content) }
        // 兼容旧服务端把通话记录写成 text + JSON 的实现。
        if type == "text", content.hasPrefix("{") { return ChatCard.parseCall(content) }
        return nil
    }

    /// 图片消息附带的文字说明，旧消息无 text 字段时为 nil。
    var imageCaption: String? {
        guard type == "image" || type == "video" else { return nil }
        return MediaContent.text(from: content)
    }

    /// 撤回提示：自己 / 管理员 / 对方。
    func recallText(isMine: Bool) -> String {
        if isMine { return "你撤回了一条消息" }
        let role = (recalledByRole ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if role == "owner" || role == "admin" { return "管理员撤回了一条消息" }
        return "对方撤回了一条消息"
    }

    static func from(_ message: Message) -> ChatMessage {
        let client = message.clientId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let key = client.isEmpty ? "s-\(message.id)" : client
        let groupNickname = (message.senderGroupNickname ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatMessage(
            localId: key,
            serverId: message.id,
            conversationId: message.conversationId ?? 0,
            senderId: message.senderId ?? message.sender?.id ?? 0,
            senderName: groupNickname.isEmpty ? (message.sender?.nickname ?? "") : groupNickname,
            senderAvatar: message.sender?.avatar ?? "",
            type: message.type,
            content: message.content ?? "",
            mediaUrl: message.mediaUrl ?? "",
            duration: message.duration ?? 0,
            createdAt: message.createdAt,
            status: .sent,
            localMediaPath: nil,
            recalled: message.recalled ?? false,
            senderVipLevel: message.senderVipLevel,
            senderPretty: message.senderPretty,
            senderOrangeId: message.senderOrangeId,
            senderOnline: message.senderOnline,
            replyTo: message.replyTo,
            mediaWidth: message.mediaWidth,
            mediaHeight: message.mediaHeight,
            senderGroupNickname: groupNickname.isEmpty ? nil : groupNickname,
            canRecall: message.canRecall,
            recalledBy: message.recalledBy,
            recalledByRole: message.recalledByRole,
            recalledByName: message.recalledByName,
            senderGroupRole: message.senderGroupRole
        )
    }
}

struct MessagesCache: Codable {
    var messages: [ChatMessage]
    var hasMore: Bool
}

// MARK: - 聊天卡片

struct ChatCard: Codable, Hashable {
    var kind: String
    var title: String?
    var amount: String?
    var nickname: String? = nil
    var orangeId: String? = nil
    var isPretty: Bool? = nil
    var vipLevel: Int? = nil
    var userId: Int? = nil
    var note: String?
    var giftName: String?
    var name: String?
    var callType: String?
    var topic: String?
    var status: String?
    var redPacketId: Int? = nil
    var packetKind: String? = nil
    var count: Int? = nil
    var greeting: String? = nil
    var transferId: Int? = nil
    var toUserId: Int? = nil
    var toName: String? = nil
    var giftOrderId: Int? = nil
    var giftType: String? = nil
    var giftValue: String? = nil
    var receiverId: Int? = nil
    var receiverName: String? = nil
    var groupId: Int? = nil
    var groupName: String? = nil
    var groupAvatar: String? = nil
    var avatar: String? = nil
    var memberCount: Int? = nil
    var groupNo: String? = nil
    /// 群靓号：服务端下发时优先于 groupNo 展示，旧卡片为空。
    var prettyId: String? = nil
    /// 红包作用域：单聊为 direct，群聊为 group；旧卡片为空。
    var scope: String? = nil
    var duration: Int? = nil
    var callerName: String? = nil
    var calleeName: String? = nil
    var updatedAt: Int64? = nil
    var notice: String? = nil
    var noticeImages: [String]? = nil

    static let prefix = "__juzi_card__:"

    var isRedPacket: Bool { kind == "red_packet" }
    var isDirectRedPacket: Bool {
        isRedPacket && (scope ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "direct"
    }
    var isTransfer: Bool { kind == "transfer" }
    var isGift: Bool { kind == "gift" }
    var isGroupCard: Bool { kind == "group_card" }
    var isUserCard: Bool { kind == "user_card" }
    var isGroupNotice: Bool { kind == "group_notice" }
    var isCall: Bool { kind == "call" || kind == "meeting" }

    /// 好友名片：昵称、头像、橘子号、靓号、VIP 等级。
    var userCardNickname: String {
        let value = (nickname ?? name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }

    var userCardOrangeId: String {
        (orangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var userCardIsPretty: Bool { isPretty ?? false }

    var userCardVipLevel: Int { max(0, min(9, vipLevel ?? 0)) }

    /// 红包类型：专属 / 平均 / 拼手气。
    var redPacketKindName: String {
        switch (packetKind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "exclusive": return "专属红包"
        case "average": return "平均红包"
        default: return "拼手气红包"
        }
    }

    var groupAvatarURL: String? {
        let value = (groupAvatar ?? avatar ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var previewText: String {
        switch kind {
        case "red_packet":
            return isDirectRedPacket ? "[红包]" : "[红包] \(redPacketKindName)"
        case "transfer":
            let amount = (amount ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !amount.isEmpty { return "[转账] \(amount) 橘子币" }
            let text = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "[转账]" : "[转账] \(text)"
        case "gift":
            return "[礼物] 送你一份小小的礼物"
        case "user_card":
            return "[个人名片] \(userCardNickname)"
        case "group_card":
            let text = (name ?? groupName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "[群名片]" : "[群名片] \(text)"
        case "group_notice":
            let text = (notice ?? note ?? title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "[群公告]" : "[群公告] \(text)"
        case "call":
            return callType == "video" ? "[通话] 视频通话" : "[通话] 语音通话"
        default:
            return (title ?? note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// 解析 type=call 的通话记录卡片：{callType,status,duration,callerName,calleeName}。
    static func parseCall(_ content: String) -> ChatCard? {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var payload = trimmed
        if payload.hasPrefix(prefix) {
            payload = String(payload.dropFirst(prefix.count))
        }
        guard let data = payload.data(using: .utf8),
              var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        if let nested = object["call"] as? [String: Any] {
            object = nested
        }
        func text(_ keys: [String]) -> String? {
            for key in keys {
                if let value = object[key] as? String {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
                if let value = object[key] as? [String: Any] {
                    let raw = (value["nickname"] as? String) ?? (value["name"] as? String)
                    if let name = raw {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { return trimmed }
                    }
                }
            }
            return nil
        }
        func intValue(_ keys: [String]) -> Int? {
            for key in keys {
                if let value = object[key] as? NSNumber { return value.intValue }
                if let value = object[key] as? Int { return value }
                if let value = object[key] as? Double { return Int(value) }
                if let value = object[key] as? String, let parsed = Int(value) { return parsed }
            }
            return nil
        }
        let callType = text(["callType", "mediaType", "media", "kind"])
        let status = text(["status"])
        let callerName = text(["callerName", "caller"])
        let calleeName = text(["calleeName", "callee"])
        let duration = intValue(["duration", "durationSeconds", "seconds"])
        guard callType != nil || status != nil || callerName != nil || calleeName != nil else { return nil }
        return ChatCard(
            kind: "call",
            title: text(["title"]),
            note: text(["note"]),
            callType: callType,
            status: status,
            duration: duration,
            callerName: callerName,
            calleeName: calleeName
        )
    }

    static func parse(_ content: String) -> ChatCard? {
        guard content.hasPrefix(prefix),
              let data = String(content.dropFirst(prefix.count)).data(using: .utf8) else { return nil }
        // 1.6 红包/转账卡片的 amount 是数字，旧卡片是字符串：统一转成字符串后再解码。
        guard let json = try? JSONSerialization.jsonObject(with: data),
              var object = json as? [String: Any] else {
            return nil
        }
        if let amount = object["amount"], !(amount is String), !(amount is NSNull) {
            object["amount"] = String(describing: amount)
        }
        guard let normalized = try? JSONSerialization.data(withJSONObject: object) else {
            return nil
        }
        return try? JSONDecoder().decode(ChatCard.self, from: normalized)
    }

    static func encode(_ card: ChatCard) -> String {
        guard let data = try? JSONEncoder().encode(card),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return prefix + text
    }
}

// MARK: - 会话

struct LastMessage: Codable, Hashable {
    var type: String
    var content: String?
    var senderId: Int?
    var createdAt: Int64?
    var senderName: String?
    var senderVipLevel: Int?
    var senderPretty: Bool?
    var recalled: Bool?

    var isRecalled: Bool { recalled ?? false }

    /// 自定义表情：图片消息 content JSON 里 sticker:true。
    var isSticker: Bool {
        type == "image" && MediaContent.isSticker(from: content)
    }
}

struct Conversation: Codable, Hashable, Identifiable {
    var id: Int
    var type: String
    var title: String
    var avatar: String?
    var peerId: Int?
    var groupId: Int?
    var memberCount: Int?
    var lastMessage: LastMessage?
    var unreadCount: Int?
    /// 群里有人 @ 我且我还没看；服务端在会话列表里算，用于显示「[有人@我]」。
    var mentionedCount: Int? = nil
    var atMe: Bool? = nil
    /// 成员已读游标：userId(字符串) -> 最后一条已读消息 ID。
    /// 实时推送只在 App 运行时有效，冷启动靠它回填「对方已读」。
    /// 群聊里只对群主/管理员下发（服务端已做这个取舍）。
    var memberReadCursors: [String: Int64]? = nil
    var pinned: Bool?
    var muted: Bool?
    var updatedAt: Int64?
    var peerVipLevel: Int?
    var peerVipExpireAt: Int64?
    var peerPretty: Bool?
    var groupVipLevel: Int?
    var groupVipExpireAt: Int64?
    var groupPretty: Bool?
    var groupPrettyId: String?
    var groupHasPretty: Bool? = nil
    var allMuted: Bool? = nil
    var groupNo: String? = nil
    var myRole: String? = nil
    var groupOwnerId: Int? = nil
    var peerOrangeId: String?
    var peerOnline: Bool?
    // 1.9 群成员隐藏 / 群主会员到期 / 群封禁（旧服务端不下发时保持默认值）。
    var membersHidden: Bool? = nil
    var ownerVipExpired: Bool? = nil
    var ownerVipLevel: Int? = nil
    var effectiveMemberLimit: Int? = nil
    var memberLimitExceeded: Bool? = nil
    var ownerRenewRequired: Bool? = nil
    var banned: Bool? = nil
    var banReason: String? = nil
    var activeMeeting: ActiveMeeting? = nil
    var activeCall: ActiveMeeting? = nil

    var isGroup: Bool { type == "group" }
    var isPinned: Bool { pinned ?? false }
    var isMuted: Bool { muted ?? false }
    var isAllMuted: Bool { isGroup && (allMuted ?? false) }
    var unread: Int { max(0, unreadCount ?? 0) }
    var isMembersHidden: Bool { isGroup && (membersHidden ?? false) }
    var isBanned: Bool { isGroup && (banned ?? false) }
    var banReasonText: String {
        (banReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// 群主会员过期后的人数上限提示。
    var effectiveMemberLimitText: String {
        guard let limit = effectiveMemberLimit, limit > 0 else { return "人数不限" }
        return "\(limit) 人上限"
    }
    var isMemberLimitExceeded: Bool { isGroup && (memberLimitExceeded ?? false) }
    var isOwnerVipExpired: Bool { isGroup && (ownerVipExpired ?? false) }
    var needsOwnerRenew: Bool {
        isGroup && (ownerRenewRequired ?? false || ownerVipExpired ?? false)
    }

    var effectivePeerVipLevel: Int {
        guard !isGroup, let level = peerVipLevel, level > 0 else { return 0 }
        if let expire = peerVipExpireAt, expire > 0, expire <= Int64(Date().timeIntervalSince1970 * 1000) {
            return 0
        }
        return min(9, max(0, level))
    }

    var peerIsPretty: Bool { !isGroup && (peerPretty ?? false) }

    /// 群会员过期后按 0 处理。
    var effectiveGroupVipLevel: Int {
        guard isGroup, let level = groupVipLevel, level > 0 else { return 0 }
        if let expire = groupVipExpireAt, expire > 0, expire <= Int64(Date().timeIntervalSince1970 * 1000) {
            return 0
        }
        return min(9, max(0, level))
    }

    var groupPrettyNumber: String {
        (groupPrettyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var groupIsPretty: Bool {
        guard isGroup else { return false }
        return (groupPretty ?? false) || (groupHasPretty ?? false) || !groupPrettyNumber.isEmpty
    }

    private var groupRoleKey: String {
        (myRole ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var groupIsOwner: Bool { isGroup && groupRoleKey == "owner" }

    var groupIsAdmin: Bool { isGroup && groupRoleKey == "admin" }

    /// 群主或管理员可管理群成员；老服务端没有 myRole 时用 groupOwnerId 兜底。
    func groupCanManage(myId: Int) -> Bool {
        guard isGroup else { return false }
        if groupIsOwner || groupIsAdmin { return true }
        if let groupOwnerId, myId > 0, groupOwnerId == myId { return true }
        return false
    }

    /// 群号：有群靓号时显示靓号号码，其次后端下发的 8 位 groupNo，旧数据回退到群 ID。
    var groupNumber: String {
        let pretty = groupPrettyNumber
        if !pretty.isEmpty { return pretty }
        let value = (groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return groupId.map { String($0) } ?? ""
    }
}

struct ConversationListResponse: Decodable {
    var conversations: [Conversation]
}

struct ConversationResponse: Decodable {
    var conversation: Conversation
}

struct ConversationDetailResponse: Decodable {
    var conversation: Conversation
    var members: [User]?
    var memberDetails: [GroupMember]?
    var membersHidden: Bool? = nil
}

// MARK: - 群会议

struct ActiveMeeting: Codable, Hashable, Identifiable {
    var id: Int
    var title: String?
    var starterId: Int?
    var starterName: String?
    var startedAt: Int64?
    var room: String?
    /// 服务端会话类型：meeting=群会议，call=群通话。旧服务端不下发时按会议处理。
    var kind: String? = nil

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case starterId
        case starterName
        case startedAt
        case room
        case kind
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(Int.self, forKey: .id)) ?? 0
        title = try? container.decode(String.self, forKey: .title)
        starterName = try? container.decode(String.self, forKey: .starterName)
        room = try? container.decode(String.self, forKey: .room)
        let rawKind = try? container.decode(String.self, forKey: .kind)
        kind = rawKind?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let value = try? container.decode(Int.self, forKey: .starterId) {
            starterId = value
        } else if let value = try? container.decode(String.self, forKey: .starterId) {
            starterId = Int(value)
        } else {
            starterId = nil
        }
        if let value = try? container.decode(Int64.self, forKey: .startedAt) {
            startedAt = value
        } else if let value = try? container.decode(String.self, forKey: .startedAt) {
            startedAt = Int64(value)
        } else {
            startedAt = nil
        }
    }

    var isCall: Bool { (kind ?? "").lowercased() == "call" }

    var kindName: String { isCall ? "群通话" : "群会议" }

    var displayTitle: String {
        let value = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? kindName : value
    }

    func isHost(userId: Int) -> Bool {
        guard userId > 0, let starterId else { return false }
        return starterId == userId
    }
}

struct GroupMeetingStartResponse: Decodable {
    var meeting: ActiveMeeting?
    var sfu: SfuInfo?
    var message: Message?
}

struct GroupMeetingJoinResponse: Decodable {
    var meeting: ActiveMeeting?
    var sfu: SfuInfo?
}

struct GroupMeetingComment: Decodable, Hashable, Identifiable {
    var id: Int
    var userId: Int
    var nickname: String
    var avatar: String
    var text: String
    var createdAt: Int64
    var vipLevel: Int
    var pretty: Bool
    var prettyId: String

    var displayName: String {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }

    var isPretty: Bool { pretty || !prettyId.isEmpty }

    var vip: Int { max(0, vipLevel) }

    var prettyNumber: String {
        prettyId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case userId
        case nickname
        case name
        case groupNickname
        case avatar
        case avatarUrl
        case text
        case content
        case createdAt
        case vipLevel
        case pretty
        case prettyId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(Int.self, forKey: .id)) ?? 0
        userId = (try? container.decode(Int.self, forKey: .userId)) ?? 0
        nickname = Self.string(container, .nickname)
            ?? Self.string(container, .name)
            ?? Self.string(container, .groupNickname)
            ?? ""
        avatar = Self.string(container, .avatar)
            ?? Self.string(container, .avatarUrl)
            ?? ""
        text = Self.string(container, .text)
            ?? Self.string(container, .content)
            ?? ""
        createdAt = (try? container.decode(Int64.self, forKey: .createdAt)) ?? 0
        vipLevel = Self.intValue(container, .vipLevel) ?? 0
        let prettyFlag = Self.boolValue(container, .pretty) ?? false
        prettyId = Self.string(container, .prettyId) ?? ""
        pretty = prettyFlag || !prettyId.isEmpty
    }

    private static func string(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> String? {
        guard let value = try? container.decode(String.self, forKey: key) else { return nil }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func intValue(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Int? {
        if let value = try? container.decode(Int.self, forKey: key) { return value }
        if let value = try? container.decode(Bool.self, forKey: key) { return value ? 1 : 0 }
        if let value = try? container.decode(String.self, forKey: key) {
            let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return Int(text) ?? (text.lowercased() == "true" ? 1 : 0)
        }
        return nil
    }

    private static func boolValue(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Bool? {
        if let value = try? container.decode(Bool.self, forKey: key) { return value }
        if let value = try? container.decode(Int.self, forKey: key) { return value != 0 }
        if let value = try? container.decode(String.self, forKey: key) {
            let text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return text == "1" || text == "true"
        }
        return nil
    }
}

struct GroupMeetingCommentsResponse: Decodable {
    var comments: [GroupMeetingComment]

    private enum CodingKeys: String, CodingKey {
        case comments
        case items
        case list
    }

    init(from decoder: Decoder) throws {
        if let array = try? decoder.singleValueContainer()
            .decode([GroupMeetingComment].self) {
            comments = array
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        comments = (try? container.decode([GroupMeetingComment].self, forKey: .comments))
            ?? (try? container.decode([GroupMeetingComment].self, forKey: .items))
            ?? (try? container.decode([GroupMeetingComment].self, forKey: .list))
            ?? []
    }
}

// MARK: - 好友

struct Friend: Codable, Hashable, Identifiable {
    var user: User
    var remark: String?
    var createdAt: Int64?

    var id: Int { user.id }
    var displayName: String {
        let remark = (self.remark ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return remark.isEmpty ? user.displayName : remark
    }
}

struct FriendListResponse: Decodable {
    var friends: [Friend]
}

/// 联系人自建分组：服务端只允许把好友放入分组，memberIds 统一为好友用户 id。
/// 所有字段给默认值并在解码时逐项兜底，旧服务端缺字段时不至于整页分组解码失败。
struct ContactGroup: Codable, Hashable, Identifiable {
    var id: Int = 0
    var name: String = ""
    var sortOrder: Int = 0
    var createdAt: Int64 = 0
    var memberIds: [Int] = []

    var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未命名分组" : value
    }

    var memberCount: Int { memberIds.count }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case sortOrder
        case createdAt
        case memberIds
    }

    init(id: Int = 0, name: String = "", sortOrder: Int = 0, createdAt: Int64 = 0, memberIds: [Int] = []) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.memberIds = memberIds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(Int.self, forKey: .id)) ?? 0
        name = (try? container.decode(String.self, forKey: .name)) ?? ""
        sortOrder = (try? container.decode(Int.self, forKey: .sortOrder)) ?? 0
        createdAt = (try? container.decode(Int64.self, forKey: .createdAt)) ?? 0
        memberIds = (try? container.decode([Int].self, forKey: .memberIds)) ?? []
    }
}

struct ContactGroupListResponse: Decodable {
    var groups: [ContactGroup] = []

    private enum CodingKeys: String, CodingKey {
        case groups
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        groups = (try? container.decode([ContactGroup].self, forKey: .groups)) ?? []
    }
}

struct ContactGroupResponse: Decodable {
    var group: ContactGroup = ContactGroup()

    private enum CodingKeys: String, CodingKey {
        case group
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        group = (try? container.decode(ContactGroup.self, forKey: .group)) ?? ContactGroup()
    }
}

/// 删除好友：服务端返回被软删的会话 id，客户端据此清本地消息缓存。
struct FriendDeleteResponse: Decodable {
    var conversationId: Int?
}

struct FriendRequest: Codable, Hashable, Identifiable {
    var id: Int
    var fromUser: User?
    var toUser: User?
    var message: String?
    var status: String
    var createdAt: Int64?
    var handledAt: Int64?

    var isPending: Bool { status == "pending" }
}

struct FriendRequestsResponse: Codable {
    var incoming: [FriendRequest]
    var outgoing: [FriendRequest]
}

struct FriendRequestResponse: Decodable {
    var request: FriendRequest
}

// MARK: - 群聊

/// GET /groups/:id 下发的升级信息：仅群主可升级，targetType 为空表示无可升级目标。
struct GroupUpgradeInfo: Codable, Hashable {
    var canUpgrade: Bool?
    var targetType: String?
    var targetMemberLimit: Int?
    var reason: String?

    var canUpgradeNow: Bool { canUpgrade == true }

    var targetTypeKey: String? {
        let key = Group.typeKey(for: targetType)
        return key == "normal" ? nil : key
    }

    var targetTypeName: String {
        targetTypeKey == nil ? "—" : Group.typeName(for: targetType)
    }

    var targetLimitText: String {
        guard let limit = targetMemberLimit, limit > 0 else { return "人数上限未定" }
        return "\(limit) 人上限"
    }

    var reasonText: String {
        (reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isUpgradable: Bool {
        canUpgradeNow && targetTypeKey != nil
    }
}

struct Group: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var avatar: String?
    var ownerId: Int?
    var notice: String?
    var noticeImages: [String]? = nil
    var noticeUpdatedAt: Int64? = nil
    var memberStats: GroupMemberStats? = nil
    var description: String?
    var groupType: String?
    var memberLimit: Int?
    var memberCount: Int?
    var createdAt: Int64?
    var prettyId: String?
    var isPretty: Bool?
    var groupNo: String? = nil
    var searchable: Bool? = nil
    var allMuted: Bool? = nil
    var vipLevel: Int?
    var vipExpireAt: Int64?
    var upgradeInfo: GroupUpgradeInfo? = nil
    // 1.9 群成员隐藏 / 群主会员到期 / 群封禁（旧服务端不下发时保持默认值）。
    var membersHidden: Bool? = nil
    var ownerVipExpired: Bool? = nil
    var ownerVipLevel: Int? = nil
    var effectiveMemberLimit: Int? = nil
    var memberLimitExceeded: Bool? = nil
    var ownerRenewRequired: Bool? = nil
    var banned: Bool? = nil
    var banReason: String? = nil
    var activeMeeting: ActiveMeeting? = nil
    var activeCall: ActiveMeeting? = nil
    /// 进群验证：true=需申请审核，false=可直接加入；旧服务端不下发时按需验证处理。
    var joinApproval: Bool? = nil

    var isMembersHidden: Bool { membersHidden ?? false }
    var isBanned: Bool { banned ?? false }

    var joinApprovalRequired: Bool { joinApproval ?? true }

    var banReasonText: String {
        (banReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var effectiveMemberLimitText: String {
        guard let limit = effectiveMemberLimit, limit > 0 else { return "人数不限" }
        return "\(limit) 人上限"
    }

    var isOwnerVipExpired: Bool { ownerVipExpired ?? false }

    var needsOwnerRenew: Bool { (ownerRenewRequired ?? false) || isOwnerVipExpired }

    var isMemberLimitExceeded: Bool { memberLimitExceeded ?? false }

    /// 当前人数 / 生效上限，用于「X/Y 超限」提示。
    var memberLimitProgressText: String {
        let current = max(0, memberCount ?? 0)
        guard let limit = effectiveMemberLimit, limit > 0 else { return "\(current) 人" }
        return "\(current)/\(limit)"
    }

    var isSearchable: Bool { searchable ?? true }

    var isAllMuted: Bool { allMuted ?? false }

    /// 群会员过期后按 0 处理。
    var effectiveVipLevel: Int {
        guard let level = vipLevel, level > 0 else { return 0 }
        if let expire = vipExpireAt, expire > 0, expire <= Int64(Date().timeIntervalSince1970 * 1000) {
            return 0
        }
        return min(9, max(0, level))
    }

    var prettyNumber: String? {
        let value = (prettyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var hasPrettyId: Bool {
        if isPretty == true { return true }
        return prettyNumber != nil
    }

    /// 群号：有群靓号时显示靓号号码，其次后端下发的 8 位 groupNo，旧数据回退到群 ID。
    var groupNumber: String {
        if let pretty = prettyNumber { return pretty }
        let value = (groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return String(id)
    }

    /// 群类型：normal / super / supreme；旧数据缺省按普通群展示。
    static func typeKey(for raw: String?) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "super", "supergroup", "super_group": return "super"
        case "supreme", "supremegroup", "supreme_group": return "supreme"
        default: return "normal"
        }
    }

    static func typeName(for raw: String?) -> String {
        switch typeKey(for: raw) {
        case "super": return "超级群"
        case "supreme": return "至尊群"
        default: return "普通群"
        }
    }

    var groupTypeKey: String { Self.typeKey(for: groupType) }

    var groupTypeName: String { Self.typeName(for: groupType) }

    var descriptionText: String {
        (description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var memberLimitText: String {
        guard let memberLimit, memberLimit > 0 else { return "人数不限" }
        return "\(memberLimit) 人上限"
    }

    /// 公告图片列表（过滤空字符串，最多 9 张）。
    var noticeImageList: [String] {
        (noticeImages ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var noticeText: String {
        (notice ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasNoticeContent: Bool {
        !noticeText.isEmpty || !noticeImageList.isEmpty
    }
}

/// 群成员统计：activeCount / 性别 / 地区；服务端未下发的字段一律不展示，不用 0 伪造。
struct GroupMemberStats: Codable, Hashable {
    var activeCount: Int? = nil
    var totalCount: Int? = nil
    var maleCount: Int? = nil
    var femaleCount: Int? = nil
    var unknownCount: Int? = nil
    var regions: [GroupRegionCount]? = nil

    var hasAnyValue: Bool {
        activeCount != nil || maleCount != nil || femaleCount != nil
            || unknownCount != nil || !(regions ?? []).isEmpty
    }

    var genderText: String? {
        var parts: [String] = []
        if let maleCount, maleCount >= 0 { parts.append("男 \(maleCount)") }
        if let femaleCount, femaleCount >= 0 { parts.append("女 \(femaleCount)") }
        if let unknownCount, unknownCount > 0 { parts.append("保密 \(unknownCount)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var regionText: String? {
        let list = (regions ?? []).filter { !$0.name.isEmpty && $0.count > 0 }
        guard !list.isEmpty else { return nil }
        return list
            .prefix(3)
            .map { "\($0.name) \($0.count)" }
            .joined(separator: " · ")
    }

    private enum CodingKeys: String, CodingKey {
        case activeCount
        case active
        case totalCount
        case total
        case maleCount
        case male
        case femaleCount
        case female
        case unknownCount
        case unknown
        case gender
        case regions
        case region
    }

    init(
        activeCount: Int? = nil,
        totalCount: Int? = nil,
        maleCount: Int? = nil,
        femaleCount: Int? = nil,
        unknownCount: Int? = nil,
        regions: [GroupRegionCount]? = nil
    ) {
        self.activeCount = activeCount
        self.totalCount = totalCount
        self.maleCount = maleCount
        self.femaleCount = femaleCount
        self.unknownCount = unknownCount
        self.regions = regions
    }

    /// 兼容 activeCount/active、maleCount/male 等写法；地区支持对象数组、字符串数组与字典三种形态。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activeCount = container.flexInt(.activeCount) ?? container.flexInt(.active)
        totalCount = container.flexInt(.totalCount) ?? container.flexInt(.total)
        maleCount = container.flexInt(.maleCount) ?? container.flexInt(.male)
        femaleCount = container.flexInt(.femaleCount) ?? container.flexInt(.female)
        unknownCount = container.flexInt(.unknownCount) ?? container.flexInt(.unknown)
        if maleCount == nil || femaleCount == nil {
            if let gender = try? container.decodeIfPresent([String: Int].self, forKey: .gender) {
                maleCount = maleCount ?? gender["male"] ?? gender["1"]
                femaleCount = femaleCount ?? gender["female"] ?? gender["2"]
                unknownCount = unknownCount ?? gender["unknown"] ?? gender["0"]
            }
        }
        if let list = try? container.decodeIfPresent([GroupRegionCount].self, forKey: .regions) {
            regions = list
        } else if let names = try? container.decodeIfPresent([String].self, forKey: .regions) {
            regions = names.map { GroupRegionCount(name: $0, count: 1) }
        } else if let map = try? container.decodeIfPresent([String: Int].self, forKey: .regions) {
            regions = map.map { GroupRegionCount(name: $0.key, count: $0.value) }
                .sorted { $0.count > $1.count }
        } else if let text = try? container.decodeIfPresent(String.self, forKey: .region) {
            regions = text.isEmpty ? nil : [GroupRegionCount(name: text, count: 1)]
        } else {
            regions = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(activeCount, forKey: .activeCount)
        try container.encodeIfPresent(totalCount, forKey: .totalCount)
        try container.encodeIfPresent(maleCount, forKey: .maleCount)
        try container.encodeIfPresent(femaleCount, forKey: .femaleCount)
        try container.encodeIfPresent(unknownCount, forKey: .unknownCount)
        try container.encodeIfPresent(regions, forKey: .regions)
    }
}

struct GroupRegionCount: Codable, Hashable {
    var name: String
    var count: Int

    private enum CodingKeys: String, CodingKey {
        case name
        case count
        case region
    }

    init(name: String, count: Int) {
        self.name = name
        self.count = count
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? container.decodeIfPresent(String.self, forKey: .name))
            ?? (try? container.decodeIfPresent(String.self, forKey: .region))
            ?? ""
        count = (try? container.decodeIfPresent(Int.self, forKey: .count)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(count, forKey: .count)
    }
}

private extension KeyedDecodingContainer {
    func flexInt(_ key: Key) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return Int(value) }
        if let value = try? decodeIfPresent(String.self, forKey: key) { return Int(value) }
        return nil
    }
}

/// 群公告卡片正文：type=group_notice 的消息 content 为 JSON，也兼容纯文本。
struct GroupNoticePayload: Hashable {
    var notice: String?
    var title: String?
    var updatedAt: Int64?
    var images: [String]?
    var summary: String?

    init(
        notice: String? = nil,
        title: String? = nil,
        updatedAt: Int64? = nil,
        images: [String]? = nil,
        summary: String? = nil
    ) {
        self.notice = notice
        self.title = title
        self.updatedAt = updatedAt
        self.images = images
        self.summary = summary
    }

    var displayTitle: String {
        let value = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "群公告" : value
    }

    var displaySummary: String {
        let candidates = [summary, notice]
        for candidate in candidates {
            let value = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                return value
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
            }
        }
        if !(images ?? []).isEmpty { return "[图片]" }
        return "群公告已更新"
    }

    static func parse(_ content: String) -> GroupNoticePayload {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(ChatCard.prefix), let card = ChatCard.parse(trimmed) {
            return GroupNoticePayload(
                notice: card.notice ?? card.note ?? card.title,
                title: card.title,
                updatedAt: card.updatedAt,
                images: card.noticeImages,
                summary: card.notice ?? card.note ?? card.title
            )
        }
        guard let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any] else {
            return GroupNoticePayload(notice: trimmed, summary: trimmed)
        }
        let notice = (object["notice"] as? String)
            ?? (object["content"] as? String)
            ?? (object["text"] as? String)
        let title = object["title"] as? String
        let summary = object["summary"] as? String
        var images: [String] = []
        if let list = object["images"] as? [String] {
            images = list
        } else if let list = object["noticeImages"] as? [String] {
            images = list
        }
        let updatedAt = (object["updatedAt"] as? NSNumber)?.int64Value
            ?? (object["updatedAt"] as? Int).map { Int64($0) }
        return GroupNoticePayload(
            notice: notice,
            title: title,
            updatedAt: updatedAt,
            images: images.isEmpty ? nil : images,
            summary: summary
        )
    }
}

struct GroupMember: Codable, Hashable, Identifiable {
    var user: User
    var role: String?
    var groupNickname: String? = nil
    var joinedAt: Int64?
    var mutedUntil: Int64?
    var isAdmin: Bool?

    var id: Int { user.id }

    /// 群成员展示名：优先群昵称，未设置时回退用户昵称。
    var displayName: String {
        let value = (groupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return user.displayName
    }

    var hasGroupNickname: Bool {
        !(groupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isOwnerMember: Bool { role == "owner" }

    var isAdminMember: Bool { role == "admin" || isAdmin == true }

    var isMuted: Bool {
        guard let mutedUntil, mutedUntil > 0 else { return false }
        return mutedUntil > Int64(Date().timeIntervalSince1970 * 1000)
    }

    var muteRemainingText: String? {
        guard let mutedUntil, mutedUntil > 0 else { return nil }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        guard mutedUntil > now else { return nil }
        let minutes = max(1, (mutedUntil - now) / 60000)
        if minutes >= 1440 {
            return "剩余 \(minutes / 1440) 天"
        }
        if minutes >= 60 {
            return "剩余 \(minutes / 60) 小时"
        }
        return "剩余 \(minutes) 分钟"
    }
}

struct GroupMemberResponse: Decodable {
    var member: GroupMember
}

/// 群黑名单条目：服务端可能内嵌 user，也可能平铺昵称/头像，统一在此兼容。
struct GroupBlacklistEntry: Decodable, Hashable, Identifiable {
    var id: Int
    var userId: Int
    var user: User?
    var nickname: String?
    var avatar: String?
    var reason: String?
    var createdAt: Int64?
    var operatorId: Int?
    var vipLevel: Int?
    var pretty: Bool?
    var orangeId: String?

    var displayName: String {
        if let user { return user.displayName }
        let value = (nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "群成员" : value
    }

    var avatarURL: String? { user?.avatar ?? avatar }

    var resolvedVipLevel: Int {
        if let user { return user.effectiveVipLevel }
        return min(9, max(0, vipLevel ?? 0))
    }

    var isPretty: Bool { user?.isPretty ?? pretty ?? false }

    var orangeNumber: String { user?.orangeNumber ?? orangeId ?? "" }

    var reasonText: String {
        let value = (reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未填写原因" : value
    }

    var timeText: String { TimeText.feed(createdAt) }

    private enum CodingKeys: String, CodingKey {
        case id
        case userId
        case blockedUserId
        case user
        case nickname
        case avatar
        case reason
        case createdAt
        case blacklistedAt
        case removedAt
        case time
        case timestamp
        case operatorId
        case vipLevel
        case prettyId
        case orangeId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let nestedUser = try? container.decode(User.self, forKey: .user)
        user = nestedUser

        var resolvedUserId = (try? container.decode(Int.self, forKey: .userId)) ?? 0
        if resolvedUserId <= 0 {
            resolvedUserId = (try? container.decode(Int.self, forKey: .blockedUserId)) ?? 0
        }
        if resolvedUserId <= 0 {
            resolvedUserId = nestedUser?.id ?? 0
        }
        userId = resolvedUserId

        let recordId = (try? container.decode(Int.self, forKey: .id)) ?? 0
        id = recordId > 0 ? recordId : resolvedUserId

        nickname = try? container.decode(String.self, forKey: .nickname)
        avatar = try? container.decode(String.self, forKey: .avatar)
        reason = try? container.decode(String.self, forKey: .reason)
        operatorId = try? container.decode(Int.self, forKey: .operatorId)
        vipLevel = try? container.decode(Int.self, forKey: .vipLevel)
        pretty = try? container.decode(Bool.self, forKey: .prettyId)
        orangeId = try? container.decode(String.self, forKey: .orangeId)

        var created = try? container.decode(Int64.self, forKey: .createdAt)
        if created == nil { created = try? container.decode(Int64.self, forKey: .blacklistedAt) }
        if created == nil { created = try? container.decode(Int64.self, forKey: .removedAt) }
        if created == nil { created = try? container.decode(Int64.self, forKey: .time) }
        if created == nil { created = try? container.decode(Int64.self, forKey: .timestamp) }
        createdAt = created
    }
}

struct GroupBlacklistResponse: Decodable {
    var entries: [GroupBlacklistEntry]

    init(entries: [GroupBlacklistEntry] = []) {
        self.entries = entries
    }

    private enum CodingKeys: String, CodingKey {
        case blacklist
        case blocked
        case blockedUsers
        case entries
        case items
        case list
        case records
        case users
    }

    init(from decoder: Decoder) throws {
        if let direct = try? decoder.singleValueContainer().decode([GroupBlacklistEntry].self) {
            entries = direct
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = (try? container.decode([GroupBlacklistEntry].self, forKey: .blacklist))
            ?? (try? container.decode([GroupBlacklistEntry].self, forKey: .blocked))
            ?? (try? container.decode([GroupBlacklistEntry].self, forKey: .blockedUsers))
            ?? (try? container.decode([GroupBlacklistEntry].self, forKey: .entries))
            ?? (try? container.decode([GroupBlacklistEntry].self, forKey: .items))
            ?? (try? container.decode([GroupBlacklistEntry].self, forKey: .list))
            ?? (try? container.decode([GroupBlacklistEntry].self, forKey: .records))
            ?? (try? container.decode([GroupBlacklistEntry].self, forKey: .users))
            ?? []
    }
}

struct GroupMentionCandidate: Codable, Hashable, Identifiable {
    var id: Int
    var nickname: String? = nil
    var avatar: String? = nil
    var orangeId: String? = nil
    var prettyId: Bool? = nil
    var vipLevel: Int? = nil
    var role: String? = nil
    var groupNickname: String? = nil

    var displayName: String {
        let groupName = (groupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !groupName.isEmpty { return groupName }
        let name = (nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "群成员" : name
    }

    var roleKey: String {
        (role ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var isOwnerCandidate: Bool { roleKey == "owner" }

    var isAdminCandidate: Bool { roleKey == "admin" }

    var roleLabel: String {
        if isOwnerCandidate { return "群主" }
        if isAdminCandidate { return "管理员" }
        return "成员"
    }

    var effectiveVipLevel: Int { max(0, min(9, vipLevel ?? 0)) }

    var isPrettyCandidate: Bool { prettyId ?? false }
}

struct GroupMentionCandidatesResponse: Decodable {
    var restricted: Bool
    var members: [GroupMentionCandidate]

    init(restricted: Bool = false, members: [GroupMentionCandidate] = []) {
        self.restricted = restricted
        self.members = members
    }

    private enum CodingKeys: String, CodingKey {
        case restricted
        case members
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        restricted = (try? container.decodeIfPresent(Bool.self, forKey: .restricted)) ?? false
        members = (try? container.decodeIfPresent([GroupMentionCandidate].self, forKey: .members)) ?? []
    }
}

struct GroupDetailResponse: Decodable {
    var group: Group
    var members: [GroupMember]
    var myRole: String?
    var upgradeInfo: GroupUpgradeInfo? = nil
    var membersHidden: Bool? = nil
    var activeMeeting: ActiveMeeting? = nil
    var activeCall: ActiveMeeting? = nil

    var resolvedUpgradeInfo: GroupUpgradeInfo? {
        upgradeInfo ?? group.upgradeInfo
    }

    /// 隐藏成员时后端不再下发 members，统一用 membersHidden 判定。
    var isMembersHidden: Bool {
        (membersHidden ?? group.membersHidden) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case group
        case members
        case myRole
        case upgradeInfo
        case membersHidden
        case noticeImages
        case noticeUpdatedAt
        case memberStats
        case activeMeeting
        case activeCall
    }

    /// 成员隐藏时后端可能省略 members，按空数组处理保证兼容。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        group = try container.decode(Group.self, forKey: .group)
        members = try container.decodeIfPresent([GroupMember].self, forKey: .members) ?? []
        myRole = try container.decodeIfPresent(String.self, forKey: .myRole)
        upgradeInfo = try container.decodeIfPresent(GroupUpgradeInfo.self, forKey: .upgradeInfo)
        membersHidden = try container.decodeIfPresent(Bool.self, forKey: .membersHidden)
        activeMeeting = (try? container.decodeIfPresent(ActiveMeeting.self, forKey: .activeMeeting))
            ?? group.activeMeeting
        activeCall = (try? container.decodeIfPresent(ActiveMeeting.self, forKey: .activeCall))
            ?? group.activeCall
        // 兼容群详情把公告图片 / 统计放在根层而非 group 内的服务端实现。
        if group.noticeImages == nil,
           let images = try? container.decodeIfPresent([String].self, forKey: .noticeImages) {
            group.noticeImages = images
        }
        if group.noticeUpdatedAt == nil,
           let updated = try? container.decodeIfPresent(Int64.self, forKey: .noticeUpdatedAt) {
            group.noticeUpdatedAt = updated
        }
        if group.memberStats == nil,
           let stats = try? container.decodeIfPresent(GroupMemberStats.self, forKey: .memberStats) {
            group.memberStats = stats
        }
    }

    init(
        group: Group,
        members: [GroupMember],
        myRole: String? = nil,
        upgradeInfo: GroupUpgradeInfo? = nil,
        membersHidden: Bool? = nil
    ) {
        self.group = group
        self.members = members
        self.myRole = myRole
        self.upgradeInfo = upgradeInfo
        self.membersHidden = membersHidden
    }
}

struct GroupResponse: Decodable {
    var group: Group
}

struct GroupMembersResponse: Decodable {
    var group: Group
    var members: [GroupMember]
}

struct GroupCreateResponse: Decodable {
    var group: Group
    var conversation: Conversation
}

struct GroupSummary: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var prettyId: String?
    var memberCount: Int?
    var isMember: Bool?
    var requestPending: Bool?
    var avatar: String?
    var groupType: String?
    var memberLimit: Int?
    var groupNo: String? = nil
    var description: String? = nil
    /// 进群验证：true=需申请审核，false=可直接加入；缺字段时按需验证展示。
    var joinApproval: Bool? = nil

    var prettyNumber: String? {
        let value = (prettyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var hasPretty: Bool { prettyNumber != nil }

    var joinApprovalRequired: Bool { joinApproval ?? true }

    var descriptionText: String {
        (description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var groupNumber: String {
        if let pretty = prettyNumber { return pretty }
        let value = (groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? String(id) : value
    }
}

struct GroupSearchResponse: Decodable {
    var groups: [GroupSummary]
}

/// POST /groups/:id/join 的返回：加入成功后直接拿到群资料与对应会话。
struct JoinGroupResponse: Decodable {
    var group: Group
    var conversation: Conversation?

    private enum CodingKeys: String, CodingKey {
        case group
        case conversation
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        group = try container.decode(Group.self, forKey: .group)
        conversation = try container.decodeIfPresent(Conversation.self, forKey: .conversation)
    }
}


struct GroupJoinRequest: Codable, Hashable, Identifiable {
    var id: Int
    var groupId: Int?
    var groupName: String?
    var user: User?
    var applicant: User?
    var userId: Int?
    var message: String?
    var status: String?
    var createdAt: Int64?
    var handledAt: Int64?

    var applicantUser: User? { user ?? applicant }

    var isPending: Bool { (status ?? "pending") == "pending" }
}

struct GroupJoinRequestsResponse: Decodable {
    var requests: [GroupJoinRequest]

    private enum CodingKeys: String, CodingKey {
        case requests
        case joinRequests
        case pending
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(),
           let array = try? container.decode([GroupJoinRequest].self) {
            requests = array
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let items = try container.decodeIfPresent([GroupJoinRequest].self, forKey: .requests) {
            requests = items
            return
        }
        if let items = try container.decodeIfPresent([GroupJoinRequest].self, forKey: .joinRequests) {
            requests = items
            return
        }
        if let items = try container.decodeIfPresent([GroupJoinRequest].self, forKey: .pending) {
            requests = items
            return
        }
        requests = []
    }
}

struct LookupResponse: Decodable {
    var user: User?
    var group: GroupSummary?
}

// MARK: - 通知

struct Notice: Codable, Hashable, Identifiable {
    var id: Int
    var type: String
    var title: String
    var body: String
    var refId: Int?
    var read: Bool?
    var createdAt: Int64?
    /// 群成员变动动作：join_request / join_approved / ...；旧数据为 nil。
    var action: String? = nil
    /// 处理人（群成员变动通知）；旧数据为 nil。
    var actor: User? = nil

    var isRead: Bool { read ?? false }

    var actionKey: String {
        (action ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    /// 群成员变动通知白名单：group_disbanded 含解散等关键事件。
    static let groupActionKeys: Set<String> = [
        "join_request",
        "join_approved",
        "join_rejected",
        "member_joined",
        "member_removed",
        "member_left",
        "admin_granted",
        "admin_revoked",
        "owner_transferred",
        "group_disbanded"
    ]

    /// 是否属于群成员变动通知：群公告等其它群通知不展示也不计数。
    /// 旧数据无 action 时按 type 前缀 group 且标题不是「群公告」兜底。
    var isGroupActionNotice: Bool {
        if !actionKey.isEmpty {
            return Self.groupActionKeys.contains(actionKey)
        }
        guard type.hasPrefix("group"), type != "group_notice" else { return false }
        return title.trimmingCharacters(in: .whitespacesAndNewlines) != "群公告"
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case title
        case body
        case refId
        case read
        case createdAt
        case action
        case actor
    }

    /// 旧服务端缺 action / actor，或 actor 只下发部分字段时不影响整页通知解码。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        type = (try? container.decode(String.self, forKey: .type)) ?? ""
        title = (try? container.decode(String.self, forKey: .title)) ?? ""
        body = (try? container.decode(String.self, forKey: .body)) ?? ""
        refId = try? container.decodeIfPresent(Int.self, forKey: .refId)
        read = try? container.decodeIfPresent(Bool.self, forKey: .read)
        createdAt = try? container.decodeIfPresent(Int64.self, forKey: .createdAt)
        action = try? container.decodeIfPresent(String.self, forKey: .action)
        actor = try? container.decodeIfPresent(User.self, forKey: .actor)
    }
}

struct NoticeListResponse: Decodable {
    var notices: [Notice]
    var hasMore: Bool?
}

// MARK: - 朋友圈

struct MomentComment: Codable, Hashable, Identifiable {
    var id: Int
    var user: User
    var text: String
    var replyToUser: User?
    var createdAt: Int64?
}

struct Moment: Codable, Hashable, Identifiable {
    var id: Int
    var user: User
    var text: String?
    var images: [String]?
    var likeCount: Int?
    var liked: Bool?
    var comments: [MomentComment]?
    var createdAt: Int64
}

struct MomentsPage: Decodable {
    var moments: [Moment]
    var hasMore: Bool?
}

struct MomentResponse: Decodable {
    var moment: Moment
}

struct MomentLikeResponse: Decodable {
    var liked: Bool
    var likeCount: Int
}

struct MomentCommentResponse: Decodable {
    var comment: MomentComment
}

// MARK: - 上传

struct UploadResponse: Decodable {
    var url: String
}

// MARK: - 公共配置 / 钱包 / 商城

struct VipLevel: Codable, Hashable, Identifiable {
    var level: Int
    var name: String
    var priceCoins: Int
    var durationDays: Int
    var benefits: [String]?
    var description: String?
    var enabled: Bool?
    var sortOrder: Int?

    var id: Int { level }

    var benefitList: [String] { benefits ?? [] }

    var isEnabled: Bool { enabled ?? true }

    var descriptionText: String {
        (description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var sortKey: Int { sortOrder ?? level }
}

struct PrettyIdOffer: Codable, Hashable, Identifiable {
    var orangeId: String?
    var number: String?
    var priceCoins: Int
    var label: String?
    var categoryId: Int?
    var categoryName: String?
    var targetType: String?
    var title: String?
    var status: String?

    var id: String { displayNumber }

    /// 1.2 服务端返回 number，兼容 1.1 的 orangeId。
    var displayNumber: String {
        let value = (number ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return (orangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var displayTitle: String {
        let value = (title ?? label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "靓号" : value
    }

    var categoryDisplayName: String {
        let value = (categoryName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "其他靓号" : value
    }

    var categoryKey: String { "category-\(categoryId ?? 0)" }

    var isUserOffer: Bool {
        let value = (targetType ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value == "user"
    }

    var isAvailable: Bool {
        let value = (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value == "available"
    }
}

struct PublicConfig: Decodable {
    var appName: String?
    var version: String?
    var emailVerificationEnabled: Bool?
    var emailVerificationAvailable: Bool?
    var signupBonusCoins: Int?
    var checkinRewardCoins: Int?
    var vipLevels: [VipLevel]?
    var prettyIds: [PrettyIdOffer]?
    var membershipLimits: [MembershipLimit]?
    var groupShareMaxCount: Int?
    var customerServiceEnabled: Bool?
    var announcement: String?
    var downloadUrl: String?
    var walletRechargeEnabled: Bool?
    var walletWithdrawEnabled: Bool?
    /// 公共媒体服务状态：只含 url，token 仍按通话单独下发。
    var sfu: SfuInfo?

    var emailEnabled: Bool { emailVerificationEnabled ?? false }
    var emailAvailable: Bool { emailVerificationAvailable ?? false }
    var customerServiceAvailable: Bool { customerServiceEnabled ?? false }
    var rechargeEnabled: Bool { walletRechargeEnabled ?? false }
    var withdrawEnabled: Bool { walletWithdrawEnabled ?? false }

    func membershipLimit(for level: Int) -> MembershipLimit? {
        guard let rows = membershipLimits, !rows.isEmpty else { return nil }
        if let exact = rows.first(where: { $0.level == level }) { return exact }
        return rows.filter { $0.level <= level }.max { $0.level < $1.level }
    }

    /// 会员等级只展示后台配置名称；等级缺失或名称为空时统一回退「会员」。
    func vipName(for level: Int) -> String {
        if let row = vipLevels?.first(where: { $0.level == level }) {
            let value = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return "会员"
    }
}

struct EmailCodeResponse: Decodable {
    var sent: Bool
    var ttlSeconds: Int?
}

struct WalletTransaction: Codable, Hashable, Identifiable {
    var id: Int
    var amount: Int
    var type: String
    var title: String
    var createdAt: Int64

    var isIncome: Bool { amount >= 0 }
}

struct WalletResponse: Decodable {
    var coins: Int
    var transactions: [WalletTransaction]?

    var items: [WalletTransaction] { transactions ?? [] }
}

/// GET /wallet/transactions：服务端分页账单，offset 从 0 起，limit 上限 50。
struct WalletTransactionsPage: Decodable {
    var transactions: [WalletTransaction]
    var total: Int
    var offset: Int
    var limit: Int
    var hasMore: Bool
}

// MARK: - 邀请好友

/// 阶梯奖励：rewardType 为 vip（会员档）或 pretty（靓号档）。
struct InviteRewardTier: Decodable, Identifiable, Hashable {
    var id: Int
    var threshold: Int
    var rewardType: String?
    var vipLevel: Int?
    var vipDays: Int?
    var prettyNumber: String?
    var enabled: Bool?
    var granted: Bool?
    var progressText: String?

    var isVip: Bool { (rewardType ?? "").lowercased() == "vip" }
    var isGranted: Bool { granted ?? false }
    var thresholdValue: Int { max(0, threshold) }

    /// 「邀请满 X 人」；未配置门槛时退回「邀请好友」。
    var thresholdText: String {
        thresholdValue > 0 ? "邀请满 \(thresholdValue) 人" : "邀请好友"
    }

    /// 会员档「后台名称 30 天」，靓号档「靓号 123456」。
    var rewardText: String { rewardText(vipName: nil) }

    func rewardText(vipName: String?) -> String {
        if isVip {
            let value = (vipName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = value.isEmpty ? "会员" : value
            return "\(displayName) \(max(0, vipDays ?? 0)) 天"
        }
        let number = (prettyNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "靓号 \(number.isEmpty ? "—" : number)"
    }

    /// 已发放 / 服务端进度文案 / 待达成。
    var progressLabel: String {
        if isGranted { return "已发放" }
        let value = (progressText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "待达成" : value
    }
}

struct InviteSummary: Decodable {
    var code: String?
    var link: String?
    var verifiedCount: Int?
    var pendingCount: Int?
    var totalRewardGranted: Int?
    var rewards: [InviteRewardTier]?

    var inviteCode: String {
        (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var inviteLink: String {
        (link ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var verified: Int { max(0, verifiedCount ?? 0) }
    var pending: Int { max(0, pendingCount ?? 0) }
    var rewardGranted: Int { max(0, totalRewardGranted ?? 0) }
    var tiers: [InviteRewardTier] { rewards ?? [] }
}

/// 被邀请人：服务端只返回 id / nickname / avatar / orangeId。
struct InviteRecord: Decodable, Identifiable, Hashable {
    struct Invitee: Decodable, Hashable, Identifiable {
        var id: Int
        var nickname: String?
        var avatar: String?
        var orangeId: String?

        var displayName: String {
            let name = (nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? "橘子用户" : name
        }

        var orangeNumber: String {
            (orangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var id: Int
    var user: Invitee?
    var createdAt: Int64?
    var verified: Bool?

    var isVerified: Bool { verified ?? false }
    var createdAtMillis: Int64 { max(0, createdAt ?? 0) }

    /// 列表时间：今天 HH:mm / 昨天 / MM-dd，与通知列表一致。
    var timeText: String { TimeText.feed(createdAtMillis) }

    /// 「橘子号 123456 · 今天 10:24」；未设置橘子号时只显示时间。
    var subtitleText: String {
        let number = user?.orangeNumber ?? ""
        return number.isEmpty ? timeText : "橘子号 \(number) · \(timeText)"
    }
}

struct InviteRecordPage: Decodable {
    var records: [InviteRecord]?
    var hasMore: Bool?

    var items: [InviteRecord] { records ?? [] }
    var hasMorePages: Bool { hasMore ?? false }
}

// MARK: - 提现

struct WithdrawalRecord: Decodable, Identifiable, Hashable {
    var id: Int
    var amount: Int
    var method: String
    var qrUrl: String?
    var accountName: String
    var accountNo: String
    var status: String
    var remark: String?
    var createdAt: Int64

    private enum CodingKeys: String, CodingKey {
        case id
        case amount
        case method
        case qrUrl
        case qrURL
        case accountName
        case accountNo
        case status
        case state
        case remark
        case note
        case createdAt
        case createdAtMs
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(Int.self, forKey: .id)) ?? 0
        if let value = try? container.decode(Int.self, forKey: .amount) {
            amount = value
        } else if let value = try? container.decode(Double.self, forKey: .amount) {
            amount = Int(value)
        } else {
            amount = 0
        }
        method = (try? container.decode(String.self, forKey: .method)) ?? ""
        qrUrl = (try? container.decode(String.self, forKey: .qrUrl))
            ?? (try? container.decode(String.self, forKey: .qrURL))
        accountName = ((try? container.decode(String.self, forKey: .accountName)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        accountNo = ((try? container.decode(String.self, forKey: .accountNo)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        status = (try? container.decode(String.self, forKey: .status))
            ?? (try? container.decode(String.self, forKey: .state))
            ?? ""
        remark = (try? container.decode(String.self, forKey: .remark))
            ?? (try? container.decode(String.self, forKey: .note))
        createdAt = (try? container.decode(Int64.self, forKey: .createdAt))
            ?? (try? container.decode(Int64.self, forKey: .createdAtMs))
            ?? 0
    }

    /// 收款账号脱敏：只保留前 2 后 2 位，如 wx***89；过短时全掩码。
    var maskedAccountNo: String {
        guard accountNo.count > 4 else { return accountNo.isEmpty ? "" : "****" }
        return "\(accountNo.prefix(2))***\(accountNo.suffix(2))"
    }

    var receiverText: String {
        if accountName.isEmpty { return maskedAccountNo }
        if accountNo.isEmpty { return accountName }
        return "\(accountName) · \(maskedAccountNo)"
    }

    var methodTitle: String {
        let value = method.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "wechat", "wx", "weixin": return "微信"
        case "alipay", "ali": return "支付宝"
        default: return method.isEmpty ? "收款方式" : method
        }
    }

    var statusKey: String {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var statusTitle: String {
        switch statusKey {
        case "pending", "reviewing", "submitted": return "审核中"
        case "approved", "processing", "paying": return "打款中"
        case "paid", "done", "completed", "success": return "已打款"
        case "rejected", "failed", "cancelled", "canceled": return "已驳回"
        default: return status.isEmpty ? "审核中" : status
        }
    }

    var isRejected: Bool {
        ["rejected", "failed", "cancelled", "canceled"].contains(statusKey)
    }

    var isSettled: Bool {
        ["paid", "done", "completed", "success"].contains(statusKey)
    }
}

/// 提现列表兼容 withdrawals / items / records / list 等字段，也兼容直接返回数组。
struct WithdrawalListResponse: Decodable {
    var withdrawals: [WithdrawalRecord]?
    var items: [WithdrawalRecord]?
    var records: [WithdrawalRecord]?
    var list: [WithdrawalRecord]?

    private enum CodingKeys: String, CodingKey {
        case withdrawals
        case items
        case records
        case list
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let array = try? single.decode([WithdrawalRecord].self) {
            withdrawals = array
            items = nil
            records = nil
            list = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        withdrawals = try? container.decode([WithdrawalRecord].self, forKey: .withdrawals)
        items = try? container.decode([WithdrawalRecord].self, forKey: .items)
        records = try? container.decode([WithdrawalRecord].self, forKey: .records)
        list = try? container.decode([WithdrawalRecord].self, forKey: .list)
    }

    var all: [WithdrawalRecord] {
        withdrawals ?? items ?? records ?? list ?? []
    }
}

/// 提现结果兼容 {coins, withdrawal}、{coins, id, status} 与空对象。
struct WithdrawalResult: Decodable {
    var coins: Int?
    var withdrawal: WithdrawalRecord?
    var id: Int?
    var status: String?
    var createdAt: Int64?
}

// MARK: - 版本更新

/// GET /app/version（免登录）返回的版本信息。
struct AppVersion: Decodable, Hashable {
    var versionName: String
    var versionCode: Int
    var notes: String
    var downloadUrl: String
    var force: Bool
    var publishedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case versionName
        case versionCode
        case notes
        case downloadUrl
        case force
        case publishedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        versionName = ((try? container.decode(String.self, forKey: .versionName)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = try? container.decode(Int.self, forKey: .versionCode) {
            versionCode = value
        } else if let value = try? container.decode(Double.self, forKey: .versionCode) {
            versionCode = Int(value)
        } else {
            versionCode = 0
        }
        notes = ((try? container.decode(String.self, forKey: .notes)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        downloadUrl = ((try? container.decode(String.self, forKey: .downloadUrl)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        force = (try? container.decode(Bool.self, forKey: .force)) ?? false
        publishedAt = (try? container.decode(Int64.self, forKey: .publishedAt)) ?? 0
    }

    /// 版本说明摘要：最多 60 字，换行压成空格。
    var notesSummary: String {
        let singleLine = notes.replacingOccurrences(of: "\n", with: " ")
        return singleLine.count > 60 ? String(singleLine.prefix(60)) + "…" : singleLine
    }

    var resolvedDownloadUrl: URL? {
        let raw = downloadUrl.isEmpty
            ? "https://juziliao.cn/download/juziliao-latest.apk"
            : downloadUrl
        return URL(string: raw)
    }
}

// MARK: - 自定义表情包

struct Sticker: Decodable, Identifiable, Hashable {
    var id: Int
    var url: String
    var width: Int
    var height: Int
    var sizeBytes: Int64
    var createdAt: Int64

    private enum CodingKeys: String, CodingKey {
        case id
        case url
        case width
        case height
        case sizeBytes
        case createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? container.decode(Int.self, forKey: .id) {
            id = value
        } else if let value = try? container.decode(Double.self, forKey: .id) {
            id = Int(value)
        } else {
            id = 0
        }
        url = ((try? container.decode(String.self, forKey: .url)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        width = (try? container.decode(Int.self, forKey: .width)) ?? 0
        height = (try? container.decode(Int.self, forKey: .height)) ?? 0
        sizeBytes = (try? container.decode(Int64.self, forKey: .sizeBytes)) ?? 0
        createdAt = (try? container.decode(Int64.self, forKey: .createdAt)) ?? 0
    }
}

struct StickerListResponse: Decodable {
    var stickers: [Sticker]

    private enum CodingKeys: String, CodingKey {
        case stickers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stickers = (try? container.decode([Sticker].self, forKey: .stickers)) ?? []
    }
}

struct StickerWrapper: Decodable {
    var sticker: Sticker?
}

// MARK: - 充值

struct RechargeChannels: Decodable, Hashable {
    var alipay: Bool?
    var wechat: Bool?
    var usdt: Bool?
}

struct RechargeOptions: Decodable, Hashable {
    var enabled: Bool?
    var coinRate: Double?
    var minFen: Int?
    var maxFen: Int?
    var channels: RechargeChannels?
    var usdtAddress: String?
    var usdtRate: Double?

    var isEnabled: Bool { enabled ?? false }
    var alipayEnabled: Bool { channels?.alipay ?? false }
    var wechatEnabled: Bool { channels?.wechat ?? false }
    var usdtEnabled: Bool { channels?.usdt ?? false }
    var coinRateValue: Double { positive(coinRate, fallback: 100) }
    var minFenValue: Int { max(1, minFen ?? 100) }
    var maxFenValue: Int { max(minFenValue, maxFen ?? 1_000_000) }
    var usdtRateValue: Double { positive(usdtRate, fallback: 1) }
    var usdtAddressValue: String {
        (usdtAddress ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func positive(_ raw: Double?, fallback: Double) -> Double {
        guard let raw, raw.isFinite, raw > 0 else { return fallback }
        return raw
    }
}

struct RechargeOrder: Decodable, Identifiable, Hashable {
    var id: Int
    var channel: String
    var coins: Int
    var amountFen: Int
    var usdtAmount: String
    var status: String
    var outTradeNo: String
    var tradeNo: String
    var payUrl: String
    var qrCode: String
    var txid: String
    var createdAt: Int64
    var paidAt: Int64
    var expiresAt: Int64

    private enum CodingKeys: String, CodingKey {
        case id
        case channel
        case coins
        case amountFen
        case usdtAmount
        case status
        case outTradeNo
        case tradeNo
        case payUrl
        case qrCode
        case txid
        case createdAt
        case paidAt
        case expiresAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = Self.int(container, .id) ?? 0
        channel = Self.string(container, .channel)
        coins = Self.int(container, .coins) ?? 0
        amountFen = Self.int(container, .amountFen) ?? 0
        usdtAmount = Self.string(container, .usdtAmount)
        status = Self.string(container, .status)
        outTradeNo = Self.string(container, .outTradeNo)
        tradeNo = Self.string(container, .tradeNo)
        payUrl = Self.string(container, .payUrl)
        qrCode = Self.string(container, .qrCode)
        txid = Self.string(container, .txid)
        createdAt = Self.int64(container, .createdAt)
        paidAt = Self.int64(container, .paidAt)
        expiresAt = Self.int64(container, .expiresAt)
    }

    var channelKey: String {
        channel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var channelTitle: String {
        switch channelKey {
        case "alipay": return "支付宝"
        case "wechat", "wx", "weixin": return "微信支付"
        case "usdt": return "USDT"
        default: return channel.isEmpty ? "充值" : channel
        }
    }

    var statusKey: String {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var statusTitle: String {
        switch statusKey {
        case "paid", "done", "completed", "success": return "已到账"
        case "expired": return "已过期"
        case "failed", "cancelled", "canceled": return "已失败"
        case "pending": return channelKey == "usdt" ? "待确认" : "待支付"
        default: return status.isEmpty ? "待支付" : status
        }
    }

    var isPaid: Bool {
        ["paid", "done", "completed", "success"].contains(statusKey)
    }

    var isExpired: Bool { statusKey == "expired" }

    var isFailed: Bool {
        ["failed", "cancelled", "canceled"].contains(statusKey)
    }

    var isPending: Bool { statusKey == "pending" }

    var amountYuanText: String {
        String(format: "%.2f", Double(amountFen) / 100)
    }

    var amountLabel: String {
        let value = usdtAmount.trimmingCharacters(in: .whitespacesAndNewlines)
        if channelKey == "usdt", !value.isEmpty {
            return "\(value) USDT"
        }
        return "¥\(amountYuanText)"
    }

    private static func string(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> String {
        (try? container.decode(String.self, forKey: key)) ?? ""
    }

    private static func int(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Int? {
        if let value = try? container.decode(Int.self, forKey: key) { return value }
        if let value = try? container.decode(Double.self, forKey: key) { return Int(value) }
        if let value = try? container.decode(String.self, forKey: key) { return Int(value) }
        return nil
    }

    private static func int64(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Int64 {
        if let value = try? container.decode(Int64.self, forKey: key) { return value }
        if let value = try? container.decode(Double.self, forKey: key) { return Int64(value) }
        if let value = try? container.decode(String.self, forKey: key) { return Int64(value) ?? 0 }
        return 0
    }
}

struct RechargeCreateResult: Decodable {
    var order: RechargeOrder?
    var payUrl: String?
    var qrCode: String?
    var usdtAddress: String?
    var usdtAmount: String?
}

// MARK: - 反馈

struct FeedbackItem: Decodable, Identifiable, Hashable {
    var id: Int
    var content: String
    var images: [String]
    var status: String
    var reply: String?
    var createdAt: Int64

    private enum CodingKeys: String, CodingKey {
        case id
        case content
        case text
        case description
        case images
        case status
        case state
        case reply
        case adminReply
        case replyContent
        case createdAt
        case createdAtMs
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(Int.self, forKey: .id)) ?? 0
        content = (try? container.decode(String.self, forKey: .content))
            ?? (try? container.decode(String.self, forKey: .text))
            ?? (try? container.decode(String.self, forKey: .description))
            ?? ""
        images = (try? container.decode([String].self, forKey: .images)) ?? []
        status = (try? container.decode(String.self, forKey: .status))
            ?? (try? container.decode(String.self, forKey: .state))
            ?? ""
        reply = (try? container.decode(String.self, forKey: .reply))
            ?? (try? container.decode(String.self, forKey: .adminReply))
            ?? (try? container.decode(String.self, forKey: .replyContent))
        createdAt = (try? container.decode(Int64.self, forKey: .createdAt))
            ?? (try? container.decode(Int64.self, forKey: .createdAtMs))
            ?? 0
    }

    var statusKey: String {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var statusTitle: String {
        switch statusKey {
        case "pending", "open", "new", "submitted": return "待处理"
        case "processing", "reviewing", "in_progress": return "处理中"
        case "replied", "resolved", "answered", "done", "closed": return "已回复"
        case "rejected": return "已关闭"
        default: return status.isEmpty ? "待处理" : status
        }
    }

    var hasReply: Bool {
        !(reply ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var replyText: String {
        (reply ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct FeedbackListResponse: Decodable {
    var feedbacks: [FeedbackItem]?
    var feedback: [FeedbackItem]?
    var items: [FeedbackItem]?
    var records: [FeedbackItem]?
    var list: [FeedbackItem]?

    private enum CodingKeys: String, CodingKey {
        case feedbacks
        case feedback
        case items
        case records
        case list
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let array = try? single.decode([FeedbackItem].self) {
            feedbacks = array
            feedback = nil
            items = nil
            records = nil
            list = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        feedbacks = try? container.decode([FeedbackItem].self, forKey: .feedbacks)
        feedback = try? container.decode([FeedbackItem].self, forKey: .feedback)
        items = try? container.decode([FeedbackItem].self, forKey: .items)
        records = try? container.decode([FeedbackItem].self, forKey: .records)
        list = try? container.decode([FeedbackItem].self, forKey: .list)
    }

    var all: [FeedbackItem] {
        feedbacks ?? feedback ?? items ?? records ?? list ?? []
    }
}

struct FeedbackSubmitResponse: Decodable {
    var feedback: FeedbackItem?
    var id: Int?
    var status: String?
    var createdAt: Int64?
}

struct CheckinResponse: Decodable {
    var coins: Int
    var reward: Int
    var streak: Int?
}

struct PrettyCategory: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var count: Int?
    var sortOrder: Int?

    var sortKey: Int { sortOrder ?? id }
}

struct ShopResponse: Decodable {
    var coins: Int
    var targetType: String?
    var prettyCategories: [PrettyCategory]?
    var prettyIds: [PrettyIdOffer]?
    var vipLevels: [VipLevel]?

    var resolvedTargetType: String {
        let value = (targetType ?? "user").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value == "group" ? "group" : "user"
    }

    var prettyOffers: [PrettyIdOffer] {
        let wanted = resolvedTargetType
        return (prettyIds ?? []).filter { offer in
            let value = (offer.targetType ?? "user").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return value == wanted
        }
    }

    var categories: [PrettyCategory] {
        (prettyCategories ?? []).sorted { lhs, rhs in
            if lhs.sortKey != rhs.sortKey { return lhs.sortKey < rhs.sortKey }
            return lhs.id < rhs.id
        }
    }

    var vipOptions: [VipLevel] { vipLevels ?? [] }
}

struct PurchaseResponse: Decodable {
    var user: User?
    var group: Group?
    var coins: Int?
}

struct MyGroupsResponse: Decodable {
    var groups: [Group]
}

struct MembershipLimit: Codable, Hashable, Identifiable {
    var level: Int
    var friendLimit: Int?
    var normalGroupCount: Int?
    var normalGroupMemberLimit: Int?
    var superGroupCount: Int?
    var superGroupMemberLimit: Int?
    var supremeGroupCount: Int?
    var supremeGroupMemberLimit: Int?

    var id: Int { level }
}

struct FavoriteItem: Codable, Hashable, Identifiable {
    /// 服务端收藏记录 id：分页游标与列表标识都用它，不能用 message.id。
    var favoriteId: Int?
    var message: Message
    var conversationTitle: String?
    var conversationType: String?
    var createdAt: Int64?

    var id: Int { favoriteId ?? message.id }

    enum CodingKeys: String, CodingKey {
        case favoriteId = "id"
        case message
        case conversationTitle
        case conversationType
        case createdAt
    }
}

struct FavoritesResponse: Decodable {
    var favorites: [FavoriteItem]
    var hasMore: Bool?
}

struct RecallResponse: Decodable {
    var message: Message
}

// MARK: - 1.6 红包 / 转账 / 礼物

struct RedPacketClaim: Codable, Hashable, Identifiable {
    var userId: Int?
    var nickname: String?
    var avatar: String?
    var amount: Int?
    var vipLevel: Int?
    var prettyId: Bool?
    var orangeId: String?
    var createdAt: Int64?

    var id: String { "\(userId ?? 0)-\(createdAt ?? 0)-\(amount ?? 0)" }

    var displayName: String {
        let value = (nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }

    var effectiveVipLevel: Int { max(0, min(9, vipLevel ?? 0)) }

    var isPretty: Bool { prettyId ?? false }

    var orangeNumber: String {
        (orangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct RedPacket: Codable, Hashable, Identifiable {
    var id: Int
    var kind: String?
    var amount: Int?
    var count: Int?
    var remainingCoins: Int?
    var remainingCount: Int?
    var greeting: String?
    var status: String?
    var amountHidden: Bool?
    var senderId: Int?
    var senderName: String?
    var senderAvatar: String?
    var senderVipLevel: Int?
    var senderPretty: Bool?
    var senderOrangeId: String?
    var targetUserId: Int?
    var conversationId: Int?
    var expiresAt: Int64?
    var createdAt: Int64?
    var claims: [RedPacketClaim]?

    var statusKey: String { (status ?? "active").lowercased() }
    var isActive: Bool { statusKey == "active" }
    var isFinished: Bool { statusKey == "finished" }
    var isExpired: Bool { statusKey == "expired" }
    var claimList: [RedPacketClaim] { claims ?? [] }
    var isAmountHidden: Bool { amountHidden ?? false }
    var greetingText: String {
        let value = (greeting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "恭喜发财" : value
    }

    var senderDisplayName: String {
        let value = (senderName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }

    var effectiveSenderVipLevel: Int { max(0, min(9, senderVipLevel ?? 0)) }

    var senderIsPretty: Bool { senderPretty ?? false }

    var senderOrangeNumber: String {
        (senderOrangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct RedPacketDetailResponse: Decodable {
    var redPacket: RedPacket?
    var claimed: Bool?
    var claimAmount: Int?

    var isClaimed: Bool { claimed ?? false }
}

struct RedPacketSendResponse: Decodable {
    var message: Message?
    var redPacketId: Int?
    var coins: Int?
}

struct RedPacketClaimResponse: Decodable {
    var amount: Int?
    var redPacket: RedPacket?
    var coins: Int?
}

struct Transfer: Codable, Hashable, Identifiable {
    var id: Int
    var amount: Int?
    var note: String?
    var status: String?
    var senderId: Int?
    var senderName: String?
    var senderAvatar: String?
    var receiverId: Int?
    var receiverName: String?
    var receiverAvatar: String?
    var conversationId: Int?
    var expiresAt: Int64?
    var acceptedAt: Int64?
    var refundedAt: Int64?
    var createdAt: Int64?

    var statusKey: String { (status ?? "pending").lowercased() }
    var isPending: Bool { statusKey == "pending" }
    var isAccepted: Bool { statusKey == "accepted" }
    var isRefunded: Bool { statusKey == "refunded" }
    var noteText: String { (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct TransferDetailResponse: Decodable {
    var transfer: Transfer?
}

struct TransferSendResponse: Decodable {
    var message: Message?
    var transferId: Int?
    var coins: Int?
}

struct TransferAcceptResponse: Decodable {
    var transfer: Transfer?
    var coins: Int?
}

struct GiftPrettyID: Codable, Hashable, Identifiable {
    var id: Int
    var number: String?
    var title: String?
    var priceCoins: Int?
    var categoryName: String?

    var displayNumber: String {
        let value = (number ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "靓号" : value
    }

    var displayTitle: String {
        let value = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "靓号" : value
    }

    var price: Int { max(0, priceCoins ?? 0) }
}

struct GiftCatalogResponse: Decodable {
    var prettyIds: [GiftPrettyID]?
    var vipLevels: [VipLevel]?

    var prettyList: [GiftPrettyID] { prettyIds ?? [] }
    var vipList: [VipLevel] { vipLevels ?? [] }
}

struct GiftSendResponse: Decodable {
    var message: Message?
    var giftOrderId: Int?
    var coins: Int?
    var receiver: User?
}

// MARK: - 1.6 群名片 / 拉黑 / 朋友圈通知 / 多账号

struct GroupShareResponse: Decodable {
    var sent: Int?
    var failed: [Int]?

    var sentCount: Int { max(0, sent ?? 0) }
    var failedIds: [Int] { failed ?? [] }
}

struct BlockedUsersResponse: Decodable {
    var blocked: [User]?

    var users: [User] { blocked ?? [] }
}

struct MomentNotification: Codable, Hashable, Identifiable {
    var id: Int
    var type: String?
    var momentId: Int?
    var commentId: Int?
    var read: Bool?
    var createdAt: Int64?
    var actor: UserBrief?
    var momentText: String?
    var momentImage: String?
    var commentText: String?

    var isRead: Bool { read ?? false }
    var isLike: Bool { type == "like" }
    var isComment: Bool { type == "comment" }
    var text: String { (momentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    var comment: String { (commentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    var imageURL: String {
        (momentImage ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct MomentNotificationsPage: Decodable {
    var notifications: [MomentNotification]?
    var hasMore: Bool?
    var unreadCount: Int?

    var items: [MomentNotification] { notifications ?? [] }
    var hasMorePages: Bool { hasMore ?? false }
    var unread: Int { max(0, unreadCount ?? 0) }
}

struct MomentNotificationsReadResponse: Decodable {
    var unreadCount: Int?

    var unread: Int { max(0, unreadCount ?? 0) }
}

// MARK: - 封禁申诉 / 在线客服

/// 封禁申诉记录：兼容服务端只返回部分字段、以及 GET 无申诉时返回空对象/空值。
struct BanAppeal: Codable, Hashable, Identifiable {
    var id: Int?
    var userId: Int?
    var reason: String?
    var status: String?
    var reply: String?
    var adminReply: String?
    var result: String?
    var bannedReason: String?
    var createdAt: Int64?
    var updatedAt: Int64?
    var handledAt: Int64?

    var identifier: String {
        if let id { return "id-\(id)" }
        return "ts-\(createdAt ?? updatedAt ?? 0)"
    }

    /// 全字段可选：避免把 {"ok":true,"data":null} 误解析成一条空申诉。
    var isMeaningful: Bool {
        id != nil || createdAt != nil || updatedAt != nil || handledAt != nil
            || reason?.isEmpty == false || status?.isEmpty == false
            || reply?.isEmpty == false || adminReply?.isEmpty == false
    }

    var statusText: String {
        let value = (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "pending", "reviewing", "processing", "submitted", "wait", "waiting":
            return "审核中"
        case "approved", "passed", "accepted", "resolved", "success":
            return "已通过"
        case "rejected", "denied", "refused", "failed":
            return "未通过"
        case "":
            return "已提交"
        default:
            return status ?? "已提交"
        }
    }

    var replyText: String {
        for value in [adminReply, reply, result] {
            let text = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return ""
    }

    var submittedAt: Int64? {
        let value = createdAt ?? updatedAt
        guard let value, value > 0 else { return nil }
        return value
    }
}

struct BanAppealResponse: Decodable {
    var appeal: BanAppeal?

    init(appeal: BanAppeal?) {
        self.appeal = appeal
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(), container.decodeNil() {
            appeal = nil
            return
        }
        let container = try decoder.singleValueContainer()
        if let direct = try? container.decode(BanAppeal.self), direct.isMeaningful {
            appeal = direct
            return
        }
        if let wrapper = try? container.decode(BanAppealWrapper.self) {
            appeal = wrapper.appeal
            return
        }
        appeal = nil
    }
}

private struct BanAppealWrapper: Decodable {
    var appeal: BanAppeal?
}

/// 多账号本地会话：与安卓 LocalAccount 字段保持一致。
struct AccountSession: Codable, Hashable, Identifiable {
    var userId: Int
    var account: String? = nil
    var orangeId: String? = nil
    var nickname: String? = nil
    var avatar: String? = nil
    var token: String = ""
    var updatedAt: Int64? = nil

    var id: Int { userId }

    var displayName: String {
        let name = (nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        let value = (account ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }
}

// MARK: - 实时事件

struct WSEvent {
    let type: String
    let data: [String: Any]
}
