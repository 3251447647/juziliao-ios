import Foundation

// MARK: - 解码容错

/// 解码任意 keyed container 时用的动态 key。
struct JSONKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(_ string: String) {
        stringValue = string
        intValue = nil
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

/// 与后端约定：顶层一律 {"ok": true, "data": ...} 或 {"ok": false, "error": {code, message}}。
struct APIEnvelope<T: Decodable>: Decodable {
    var ok: Bool
    var data: T?
    var error: APIErrorPayload?
}

struct APIErrorPayload: Decodable, Error, LocalizedError {
    var code: String?
    var message: String?

    var errorDescription: String? { message ?? "请求失败" }

    var displayMessage: String {
        let text = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "请求失败" : text
    }

    var codeKey: String {
        (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 空响应：DELETE/POST 只关心 ok。
struct EmptyResponse: Decodable {
    init() {}

    init(from decoder: Decoder) throws {}
}

// MARK: - 用户

/// 服务端 publicUser：id/orangeId/nickname/avatar/signature/momentCover/gender/region/
/// vipLevel/vipExpireAt/prettyId/isPrettyId/online/createdAt
/// selfUser 额外带 account/coins/email/emailVerified/hasPaymentPassword/status/banReason/bannedAt
/// GET /me 还附带 limits（会员上限）。
struct User: Codable, Hashable, Identifiable {
    var id: Int = 0
    var account: String?
    var orangeId: String?
    var nickname: String = ""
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
    /// 服务端同时下发 prettyId（Bool）与 isPrettyId（Bool）。
    var prettyId: Bool?
    var isPrettyId: Bool?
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
    var limits: MembershipLimit?

    init() {}

    enum CodingKeys: String, CodingKey {
        case id, account, orangeId, nickname, avatar, momentCover, signature, gender, region
        case createdAt, isFriend, requestPending, coins, vipLevel, vipExpireAt, prettyId, isPrettyId
        case email, emailVerified, hasPaymentPassword, online, friendAddMode, friendQuestion
        case friendRequestsBlocked, status, banReason, bannedAt, limits
    }

    init(from decoder: Decoder) throws {
        id = 0
        nickname = ""
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = Self.int(c, .id) ?? 0
        nickname = Self.string(c, .nickname) ?? ""
        account = Self.string(c, .account)
        orangeId = Self.string(c, .orangeId)
        avatar = Self.string(c, .avatar)
        momentCover = Self.string(c, .momentCover)
        signature = Self.string(c, .signature)
        gender = Self.int(c, .gender)
        region = Self.string(c, .region)
        createdAt = Self.int64(c, .createdAt)
        isFriend = Self.bool(c, .isFriend)
        requestPending = Self.bool(c, .requestPending)
        coins = Self.int(c, .coins)
        vipLevel = Self.int(c, .vipLevel)
        vipExpireAt = Self.int64(c, .vipExpireAt)
        prettyId = Self.bool(c, .prettyId)
        isPrettyId = Self.bool(c, .isPrettyId)
        email = Self.string(c, .email)
        emailVerified = Self.bool(c, .emailVerified)
        hasPaymentPassword = Self.bool(c, .hasPaymentPassword)
        online = Self.bool(c, .online)
        friendAddMode = Self.string(c, .friendAddMode)
        friendQuestion = Self.string(c, .friendQuestion)
        friendRequestsBlocked = Self.bool(c, .friendRequestsBlocked)
        status = Self.string(c, .status)
        banReason = Self.string(c, .banReason)
        bannedAt = Self.int64(c, .bannedAt)
        limits = Self.decode(c, MembershipLimit.self, .limits)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(account, forKey: .account)
        try c.encodeIfPresent(orangeId, forKey: .orangeId)
        try c.encode(nickname, forKey: .nickname)
        try c.encodeIfPresent(avatar, forKey: .avatar)
        try c.encodeIfPresent(momentCover, forKey: .momentCover)
        try c.encodeIfPresent(signature, forKey: .signature)
        try c.encodeIfPresent(gender, forKey: .gender)
        try c.encodeIfPresent(region, forKey: .region)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(isFriend, forKey: .isFriend)
        try c.encodeIfPresent(requestPending, forKey: .requestPending)
        try c.encodeIfPresent(coins, forKey: .coins)
        try c.encodeIfPresent(vipLevel, forKey: .vipLevel)
        try c.encodeIfPresent(vipExpireAt, forKey: .vipExpireAt)
        try c.encodeIfPresent(prettyId, forKey: .prettyId)
        try c.encodeIfPresent(isPrettyId, forKey: .isPrettyId)
        try c.encodeIfPresent(email, forKey: .email)
        try c.encodeIfPresent(emailVerified, forKey: .emailVerified)
        try c.encodeIfPresent(hasPaymentPassword, forKey: .hasPaymentPassword)
        try c.encodeIfPresent(online, forKey: .online)
        try c.encodeIfPresent(friendAddMode, forKey: .friendAddMode)
        try c.encodeIfPresent(friendQuestion, forKey: .friendQuestion)
        try c.encodeIfPresent(friendRequestsBlocked, forKey: .friendRequestsBlocked)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encodeIfPresent(banReason, forKey: .banReason)
        try c.encodeIfPresent(bannedAt, forKey: .bannedAt)
        try c.encodeIfPresent(limits, forKey: .limits)
    }

    var displayName: String {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }

    var orangeNumber: String { orangeId ?? "" }

    var isPretty: Bool { (isPrettyId ?? prettyId) ?? false }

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
        if let expire = vipExpireAt, expire > 0,
           expire <= Int64(Date().timeIntervalSince1970 * 1000) {
            return 0
        }
        return min(9, max(0, level))
    }

    var isBanned: Bool {
        (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "banned"
    }

    var hasPaymentPasswordSet: Bool { hasPaymentPassword ?? false }

    var coinBalance: Int { max(0, coins ?? 0) }

    // MARK: 解码辅助

    static func decode<T: Decodable>(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ type: T.Type,
        _ key: CodingKeys
    ) -> T? {
        (try? c.decodeIfPresent(T.self, forKey: key))
    }

    static func string(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        decode(c, String.self, key)
    }

    static func bool(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Bool? {
        if let value: Bool = decode(c, Bool.self, key) { return value }
        if let value: Int = decode(c, Int.self, key) { return value != 0 }
        return nil
    }

    static func int(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        decodeFlexibleInt(c, key)
    }

    static func int64(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int64? {
        if let value: Int64 = decode(c, Int64.self, key) { return value }
        if let value: Int = decode(c, Int.self, key) { return Int64(value) }
        if let value: Double = decode(c, Double.self, key) { return Int64(value) }
        if let value: String = decode(c, String.self, key) { return Int64(value) }
        return nil
    }

    private static func decodeFlexibleInt(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value: Int = decode(c, Int.self, key) { return value }
        if let value: Double = decode(c, Double.self, key) { return Int(value) }
        if let value: String = decode(c, String.self, key) { return Int(value) }
        return nil
    }
}

/// briefUser：id/nickname/avatar/orangeId/vipLevel/prettyId/online。
/// 系统消息里的 sender 只带 id/nickname/avatar/vipLevel/prettyId。
struct UserBrief: Codable, Hashable, Identifiable {
    var id: Int = 0
    var nickname: String = ""
    var avatar: String = ""
    var orangeId: String = ""
    var vipLevel: Int = 0
    var prettyId: Bool = false
    var online: Bool = false

    init() {}

    init(id: Int, nickname: String = "", avatar: String = "", orangeId: String = "",
         vipLevel: Int = 0, prettyId: Bool = false, online: Bool = false) {
        self.id = id
        self.nickname = nickname
        self.avatar = avatar
        self.orangeId = orangeId
        self.vipLevel = vipLevel
        self.prettyId = prettyId
        self.online = online
    }

    private enum CodingKeys: String, CodingKey {
        case id, nickname, avatar, orangeId, vipLevel, prettyId, online
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        nickname = (try? c.decodeIfPresent(String.self, forKey: .nickname)) ?? ""
        avatar = (try? c.decodeIfPresent(String.self, forKey: .avatar)) ?? ""
        orangeId = (try? c.decodeIfPresent(String.self, forKey: .orangeId)) ?? ""
        vipLevel = (try? c.decodeIfPresent(Int.self, forKey: .vipLevel)) ?? 0
        prettyId = (try? c.decodeIfPresent(Bool.self, forKey: .prettyId)) ?? false
        online = (try? c.decodeIfPresent(Bool.self, forKey: .online)) ?? false
    }

    var displayName: String {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }
}

/// GET /me、PATCH /me 既可能直接返回 user，也可能包一层 {"user": ...}，
/// GET /me 还可能是 selfUser 平铺 + limits。
struct UserPayload: Decodable {
    let user: User

    init(user: User) {
        self.user = user
    }

    init(from decoder: Decoder) throws {
        if let direct = try? User(from: decoder), direct.id > 0 {
            user = direct
            return
        }
        if let container = try? decoder.container(keyedBy: JSONKey.self),
           let key = JSONKey(stringValue: "user"),
           let wrapped = (try? container.decodeIfPresent(User.self, forKey: key)) {
            user = wrapped
            return
        }
        throw DecodingError.dataCorrupted(
            DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "缺少 user 字段")
        )
    }
}

struct UserDetail: Decodable {
    var user: User = User()
    var isFriend: Bool?
    var requestPending: Bool?
    var friendAddMode: String?
    var friendQuestion: String?
    var friendRequestsBlocked: Bool?

    private enum CodingKeys: String, CodingKey {
        case user, isFriend, requestPending, friendAddMode, friendQuestion, friendRequestsBlocked
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        user = ((try? c.decodeIfPresent(User.self, forKey: .user))) ?? User()
        isFriend = (try? c.decodeIfPresent(Bool.self, forKey: .isFriend))
        requestPending = (try? c.decodeIfPresent(Bool.self, forKey: .requestPending))
        friendAddMode = (try? c.decodeIfPresent(String.self, forKey: .friendAddMode))
        friendQuestion = (try? c.decodeIfPresent(String.self, forKey: .friendQuestion))
        friendRequestsBlocked = (try? c.decodeIfPresent(Bool.self, forKey: .friendRequestsBlocked))
    }
}

struct UserListResponse: Decodable {
    var users: [User] = []

    private enum CodingKeys: String, CodingKey { case users }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        users = (try? c.decodeIfPresent([User].self, forKey: .users)) ?? []
    }
}

/// POST /auth/login、/auth/register、/auth/refresh：{token, user(selfUser)}。
struct AuthResponse: Decodable {
    var token: String
    var user: User = User()

    private enum CodingKeys: String, CodingKey { case token, user }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        token = try c.decode(String.self, forKey: .token)
        user = (try? c.decodeIfPresent(User.self, forKey: .user)) ?? User()
    }
}

struct EmailCodeResponse: Decodable {
    var sent: Bool = true
    var ttlSeconds: Int?

    private enum CodingKeys: String, CodingKey { case sent, ttlSeconds }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        sent = (try? c.decodeIfPresent(Bool.self, forKey: .sent)) ?? true
        ttlSeconds = (try? c.decodeIfPresent(Int.self, forKey: .ttlSeconds))
    }
}

struct UploadResponse: Decodable {
    var url: String = ""

    private enum CodingKeys: String, CodingKey { case url }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        url = ((try? c.decodeIfPresent(String.self, forKey: .url))) ?? ""
    }
}

// MARK: - 消息

/// 引用回复预览：{messageId, senderId, senderName, type, preview}。
struct ReplyTo: Codable, Hashable {
    var messageId: Int?
    var senderId: Int?
    var senderName: String?
    var type: String?
    var preview: String?

    var displaySenderName: String {
        let name = (senderName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "对方" : name
    }

    var displayPreview: String {
        let text = (preview ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            if MediaContent.isSticker(from: text) { return "[表情]" }
            return text
        }
        switch type ?? "" {
        case "image": return "[图片]"
        case "video": return "[视频]"
        case "voice": return "[语音]"
        default: return "消息"
        }
    }
}

/// 图片/视频尺寸。服务端不在顶层下发 mediaWidth/mediaHeight，
/// 尺寸存放在图片消息 content JSON 的 width/height 中（上传时由客户端写入）。
struct MediaSize: Codable, Hashable {
    var width: Int = 0
    var height: Int = 0

    init(width: Int = 0, height: Int = 0) {
        self.width = width
        self.height = height
    }

    private enum CodingKeys: String, CodingKey { case width, height }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        width = (try? c.decodeIfPresent(Int.self, forKey: .width)) ?? 0
        height = (try? c.decodeIfPresent(Int.self, forKey: .height)) ?? 0
    }

    var aspectRatio: Double {
        guard width > 0, height > 0 else { return 4.0 / 3.0 }
        return Double(width) / Double(height)
    }
}

enum MediaContent {
    private static func object(from content: String?) -> [String: Any]? {
        guard let content,
              let data = content.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return json
    }

    static func size(from content: String?) -> MediaSize? {
        guard let object = object(from: content) else { return nil }
        guard let width = intValue(object["width"]),
              let height = intValue(object["height"]),
              width > 0, height > 0 else { return nil }
        return MediaSize(width: width, height: height)
    }

    static func isSticker(from content: String?) -> Bool {
        guard let object = object(from: content) else { return false }
        if let flag = object["sticker"] as? Bool { return flag }
        if let flag = object["sticker"] as? NSNumber { return flag.boolValue }
        return false
    }

    static func mediaURL(from content: String?) -> String? {
        guard let object = object(from: content) else { return nil }
        let value = ((object["url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func text(from content: String?) -> String? {
        guard let object = object(from: content) else { return nil }
        let raw = (object["text"] as? String) ?? (object["caption"] as? String) ?? ""
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    static func jsonString(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: []),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }
}

/// serializeMessage：
/// id/conversationId/senderId/sender/type/content/mediaUrl/duration/recalled/recalledBy/
/// canRecall/senderVipLevel/senderPretty/senderOrangeId/senderOnline/senderGroupNickname/
/// senderGroupRole/clientId/replyTo/createdAt。
struct Message: Codable, Hashable, Identifiable {
    var id: Int = 0
    var conversationId: Int?
    var senderId: Int?
    var sender: UserBrief?
    var type: String = "text"
    var content: String?
    var mediaUrl: String?
    var duration: Int?
    var recalled: Bool?
    var recalledBy: Int?
    var canRecall: Bool?
    var senderVipLevel: Int?
    var senderPretty: Bool?
    var senderOrangeId: String?
    var senderOnline: Bool?
    var senderGroupNickname: String?
    var senderGroupRole: String?
    var clientId: String?
    var replyTo: ReplyTo?
    /// 服务端当前版本不下发这两个字段；保留以便新服务端直接透传。
    var mediaWidth: Int?
    var mediaHeight: Int?
    var createdAt: Int64 = 0

    init() {}

    enum CodingKeys: String, CodingKey {
        case id, conversationId, senderId, sender, type, content, mediaUrl, duration
        case recalled, recalledBy, canRecall, senderVipLevel, senderPretty, senderOrangeId
        case senderOnline, senderGroupNickname, senderGroupRole, clientId, replyTo
        case mediaWidth, mediaHeight, createdAt
    }

    init(from decoder: Decoder) throws {
        id = 0
        type = "text"
        createdAt = 0
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = Self.int(c, .id) ?? 0
        conversationId = Self.int(c, .conversationId)
        senderId = Self.int(c, .senderId)
        sender = Self.decode(c, UserBrief.self, .sender)
        type = Self.string(c, .type) ?? "text"
        content = Self.string(c, .content)
        mediaUrl = Self.string(c, .mediaUrl)
        duration = Self.int(c, .duration)
        recalled = Self.bool(c, .recalled)
        recalledBy = Self.int(c, .recalledBy)
        canRecall = Self.bool(c, .canRecall)
        senderVipLevel = Self.int(c, .senderVipLevel)
        senderPretty = Self.bool(c, .senderPretty)
        senderOrangeId = Self.string(c, .senderOrangeId)
        senderOnline = Self.bool(c, .senderOnline)
        senderGroupNickname = Self.string(c, .senderGroupNickname)
        senderGroupRole = Self.string(c, .senderGroupRole)
        clientId = Self.string(c, .clientId)
        replyTo = Self.decode(c, ReplyTo.self, .replyTo)
        mediaWidth = Self.int(c, .mediaWidth)
        mediaHeight = Self.int(c, .mediaHeight)
        createdAt = Self.int64(c, .createdAt) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(conversationId, forKey: .conversationId)
        try c.encodeIfPresent(senderId, forKey: .senderId)
        try c.encodeIfPresent(sender, forKey: .sender)
        try c.encode(type, forKey: .type)
        try c.encodeIfPresent(content, forKey: .content)
        try c.encodeIfPresent(mediaUrl, forKey: .mediaUrl)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(recalled, forKey: .recalled)
        try c.encodeIfPresent(recalledBy, forKey: .recalledBy)
        try c.encodeIfPresent(canRecall, forKey: .canRecall)
        try c.encodeIfPresent(senderVipLevel, forKey: .senderVipLevel)
        try c.encodeIfPresent(senderPretty, forKey: .senderPretty)
        try c.encodeIfPresent(senderOrangeId, forKey: .senderOrangeId)
        try c.encodeIfPresent(senderOnline, forKey: .senderOnline)
        try c.encodeIfPresent(senderGroupNickname, forKey: .senderGroupNickname)
        try c.encodeIfPresent(senderGroupRole, forKey: .senderGroupRole)
        try c.encodeIfPresent(clientId, forKey: .clientId)
        try c.encodeIfPresent(replyTo, forKey: .replyTo)
        try c.encodeIfPresent(mediaWidth, forKey: .mediaWidth)
        try c.encodeIfPresent(mediaHeight, forKey: .mediaHeight)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var isSystem: Bool { type == "system" }
    var isRecalled: Bool { recalled ?? false }
    var isMineSender: Bool { (senderId ?? 0) == 0 }

    var senderName: String {
        let nickname = (senderGroupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !nickname.isEmpty { return nickname }
        return sender?.displayName ?? "橘子用户"
    }

    var mediaSize: MediaSize? {
        if let mediaWidth, let mediaHeight, mediaWidth > 0, mediaHeight > 0 {
            return MediaSize(width: mediaWidth, height: mediaHeight)
        }
        return MediaContent.size(from: content)
    }

    var isVideo: Bool {
        if type == "video" { return true }
        guard type == "image" else { return false }
        let path = (mediaUrl ?? "").lowercased().split(separator: "?").first.map(String.init) ?? ""
        return path.hasSuffix(".mp4") || path.hasSuffix(".mov")
    }

    var isSticker: Bool {
        type == "image" && !isVideo && MediaContent.isSticker(from: content)
    }

    var imageCaption: String? {
        guard type == "image" || type == "video" else { return nil }
        return MediaContent.text(from: content)
    }

    /// 群内发送者职务：owner / admin / member / 空。
    var senderGroupRoleKey: String {
        (senderGroupRole ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var senderGroupRoleTitle: String? {
        switch senderGroupRoleKey {
        case "owner": return "群主"
        case "admin": return "管理员"
        default: return nil
        }
    }

    /// 撤回提示。
    func recallText(isMine: Bool) -> String {
        if isMine { return "你撤回了一条消息" }
        let role = senderGroupRoleKey
        if role == "owner" || role == "admin" { return "管理员撤回了一条消息" }
        return "对方撤回了一条消息"
    }

    // MARK: 解码辅助

    static func decode<T: Decodable>(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ type: T.Type,
        _ key: CodingKeys
    ) -> T? {
        (try? c.decodeIfPresent(T.self, forKey: key))
    }

    static func string(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        decode(c, String.self, key)
    }

    static func bool(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Bool? {
        if let value: Bool = decode(c, Bool.self, key) { return value }
        if let value: Int = decode(c, Int.self, key) { return value != 0 }
        return nil
    }

    static func int(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value: Int = decode(c, Int.self, key) { return value }
        if let value: Double = decode(c, Double.self, key) { return Int(value) }
        if let value: String = decode(c, String.self, key) { return Int(value) }
        return nil
    }

    static func int64(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int64? {
        if let value: Int64 = decode(c, Int64.self, key) { return value }
        if let value: Int = decode(c, Int.self, key) { return Int64(value) }
        if let value: Double = decode(c, Double.self, key) { return Int64(value) }
        return nil
    }
}

struct MessagePage: Decodable {
    var messages: [Message] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case messages, hasMore }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        messages = (try? c.decodeIfPresent([Message].self, forKey: .messages)) ?? []
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
    }
}

struct MessageResponse: Decodable {
    var message: Message = Message()

    private enum CodingKeys: String, CodingKey { case message }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        message = ((try? c.decodeIfPresent(Message.self, forKey: .message))) ?? Message()
    }
}

/// 置顶消息列表：GET /conversations/:id/pins。
struct PinListResponse: Decodable {
    var messages: [Message] = []

    private enum CodingKeys: String, CodingKey { case messages }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        messages = (try? c.decodeIfPresent([Message].self, forKey: .messages)) ?? []
    }
}

/// 收藏：{id, message, conversationTitle, conversationType, createdAt}。
struct FavoriteItem: Codable, Hashable, Identifiable {
    var favoriteId: Int?
    var message: Message = Message()
    var conversationTitle: String?
    var conversationType: String?
    var createdAt: Int64?

    var id: Int { favoriteId ?? message.id }

    private enum CodingKeys: String, CodingKey {
        case favoriteId = "id"
        case message, conversationTitle, conversationType, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favoriteId = (try? c.decodeIfPresent(Int.self, forKey: .favoriteId))
        message = ((try? c.decodeIfPresent(Message.self, forKey: .message))) ?? Message()
        conversationTitle = (try? c.decodeIfPresent(String.self, forKey: .conversationTitle))
        conversationType = (try? c.decodeIfPresent(String.self, forKey: .conversationType))
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt))
    }
}

struct FavoritesResponse: Decodable {
    var favorites: [FavoriteItem] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case favorites, hasMore }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favorites = (try? c.decodeIfPresent([FavoriteItem].self, forKey: .favorites)) ?? []
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
    }
}

/// 全局消息搜索：{message, conversation:{id,type,title,avatar}}。
struct MessageSearchHit: Decodable, Hashable, Identifiable {
    var message: Message
    var conversationId: Int
    var conversationTitle: String
    var conversationType: String
    var conversationAvatar: String?

    var id: Int { message.id }

    private enum CodingKeys: String, CodingKey { case message, conversation }
    private enum ConversationKeys: String, CodingKey { case id, type, title, avatar }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        message = try c.decode(Message.self, forKey: .message)
        if let nested = try? c.nestedContainer(keyedBy: ConversationKeys.self, forKey: .conversation) {
            conversationId = ((try? nested.decodeIfPresent(Int.self, forKey: .id)))
                ?? message.conversationId ?? 0
            conversationType = ((try? nested.decodeIfPresent(String.self, forKey: .type))) ?? ""
            conversationTitle = ((try? nested.decodeIfPresent(String.self, forKey: .title))) ?? ""
            conversationAvatar = (try? nested.decodeIfPresent(String.self, forKey: .avatar))
        } else {
            conversationId = message.conversationId ?? 0
            conversationType = ""
            conversationTitle = ""
            conversationAvatar = nil
        }
    }
}

struct MessageSearchPage: Decodable {
    var results: [MessageSearchHit] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case results, hasMore }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        results = (try? c.decodeIfPresent([MessageSearchHit].self, forKey: .results)) ?? []
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
    }
}

/// 发送消息的请求体。clientId 用于幂等重放（服务端按 clientId 去重）。
struct SendMessageBody: Encodable {
    var type: String
    var content: String
    var mediaUrl: String
    var duration: Int
    var clientId: String
    var replyToMessageId: Int?

    enum CodingKeys: String, CodingKey {
        case type, content, mediaUrl, duration, clientId, replyToMessageId
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(content, forKey: .content)
        try c.encode(mediaUrl, forKey: .mediaUrl)
        try c.encode(duration, forKey: .duration)
        try c.encode(clientId, forKey: .clientId)
        if let replyToMessageId, replyToMessageId > 0 {
            try c.encode(replyToMessageId, forKey: .replyToMessageId)
        }
    }
}

// MARK: - 会话

/// 会话列表最后一条消息摘要（非完整 Message）。
struct LastMessage: Codable, Hashable {
    init() {}

    var type: String = ""
    var content: String?
    var senderId: Int?
    var senderName: String?
    var senderVipLevel: Int?
    var senderPretty: Bool?
    var recalled: Bool?
    var recalledBy: Int?
    var createdAt: Int64?

    var isRecalled: Bool { recalled ?? false }

    var isSticker: Bool {
        type == "image" && MediaContent.isSticker(from: content)
    }

    /// 会话列表预览文案（图片/语音/撤回等由服务端已做摘要，这里只做兜底）。
    var previewText: String {
        if isRecalled { return "[消息已撤回]" }
        let text = (content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch type {
        case "image":
            if isSticker { return "[表情]" }
            return "[图片]"
        case "video":
            return "[视频]"
        case "voice":
            return "[语音]"
        default:
            // 业务卡片（红包/转账/礼物/名片等）一律映射成中文摘要，不回显 `__juzi_card__:{...}`。
            if text.hasPrefix(Self.cardPrefix) {
                return Self.cardPreview(text)
            }
            if type == "system" || type == "group_notice" {
                return text.isEmpty ? "[系统消息]" : text
            }
            // 其它 JSON 原文不回显，避免首页出现裸 JSON。
            if text.hasPrefix("{") { return "[消息]" }
            return text
        }
    }

    /// 业务卡片消息前缀：卡片沿用 text 类型，用前缀区分（与 Android `CardMessage.PREFIX` 一致）。
    static let cardPrefix = "__juzi_card__:"

    /// 卡片摘要：与 Android `CardPreview.of(content)` 逐条对齐，默认不暴露金额/礼物名。
    static func cardPreview(_ content: String) -> String {
        let body = content.hasPrefix(cardPrefix) ? String(content.dropFirst(cardPrefix.count)) : content
        if body.contains("\"red_packet\"") {
            if body.contains("\"scope\":\"direct\"") { return "[红包]" }
            if body.contains("\"exclusive\"") { return "专属红包" }
            if body.contains("\"average\"") { return "平均红包" }
            return "拼手气红包"
        }
        if body.contains("\"transfer\"") { return "[转账]" }
        if body.contains("\"gift\"") { return "送你一份小小的礼物" }
        if body.contains("\"call\"") { return "[通话]" }
        if body.contains("\"meeting\"") { return "[群会议]" }
        if body.contains("\"group_notice\"") { return "[群公告]" }
        if body.contains("\"group_card\"") { return "[群名片]" }
        if body.contains("\"user_card\"") { return "[个人名片]" }
        return "[卡片消息]"
    }

    private enum CodingKeys: String, CodingKey {
        case type, content, senderId, senderName, senderVipLevel, senderPretty
        case recalled, recalledBy, createdAt
    }

    init(from decoder: Decoder) throws {
        type = ""
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        content = (try? c.decodeIfPresent(String.self, forKey: .content))
        senderId = (try? c.decodeIfPresent(Int.self, forKey: .senderId))
        senderName = (try? c.decodeIfPresent(String.self, forKey: .senderName))
        senderVipLevel = (try? c.decodeIfPresent(Int.self, forKey: .senderVipLevel))
        senderPretty = (try? c.decodeIfPresent(Bool.self, forKey: .senderPretty))
        recalled = (try? c.decodeIfPresent(Bool.self, forKey: .recalled))
        recalledBy = (try? c.decodeIfPresent(Int.self, forKey: .recalledBy))
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt))
    }
}

/// 群会议 / 群通话的进行中会话摘要：{id, kind, conversationId, title, starterId, starterName, startedAt, room}。
struct ActiveMeeting: Codable, Hashable, Identifiable {
    var id: Int = 0
    var kind: String?
    var conversationId: Int?
    var title: String?
    var starterId: Int?
    var starterName: String?
    var startedAt: Int64?
    var room: String?

    var isCall: Bool {
        (kind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "call"
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case id, kind, conversationId, title, starterId, starterName, startedAt, room
    }

    init(from decoder: Decoder) throws {
        id = 0
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind))
        conversationId = (try? c.decodeIfPresent(Int.self, forKey: .conversationId))
        title = (try? c.decodeIfPresent(String.self, forKey: .title))
        starterId = (try? c.decodeIfPresent(Int.self, forKey: .starterId))
        starterName = (try? c.decodeIfPresent(String.self, forKey: .starterName))
        startedAt = (try? c.decodeIfPresent(Int64.self, forKey: .startedAt))
        room = (try? c.decodeIfPresent(String.self, forKey: .room))
    }
}

/// serializeConversation 的完整字段。单聊与群聊共用，群字段在单聊里为默认值。
struct Conversation: Codable, Hashable, Identifiable {
    var id: Int = 0
    var type: String = "direct"
    var title: String = ""
    var avatar: String?
    var peerId: Int?
    var groupId: Int?
    var memberCount: Int?
    var peerVipLevel: Int?
    var peerVipExpireAt: Int64?
    var peerPretty: Bool?
    var peerOrangeId: String?
    var peerOnline: Bool?
    var groupVipLevel: Int?
    var groupVipExpireAt: Int64?
    var groupPretty: Bool?
    var groupPrettyId: String?
    var groupNo: String?
    var groupHasPretty: Bool?
    var groupBanned: Bool?
    var groupBanReason: String?
    var groupNotice: String?
    var groupNoticeImages: [String]?
    var groupNoticeUpdatedAt: Int64?
    /// 群公告字段的别名（与 groupNotice 同值）。
    var notice: String?
    var noticeImages: [String]?
    var noticeUpdatedAt: Int64?
    var activeMeeting: ActiveMeeting?
    var activeCall: ActiveMeeting?
    var isService: Bool?
    var myRole: String?
    var groupOwnerId: Int?
    var mentionedCount: Int?
    var atMe: Bool?
    /// 成员已读游标：userId -> lastReadMessageId（群聊仅群主/管理员可见）。
    var memberReadCursors: [String: Int64]?
    var lastMessage: LastMessage?
    var unreadCount: Int?
    var pinned: Bool?
    var muted: Bool?
    var updatedAt: Int64?

    init() {}

    var isGroup: Bool { type == "group" }
    var isPinned: Bool { pinned ?? false }
    var isMuted: Bool { muted ?? false }
    var unread: Int { max(0, unreadCount ?? 0) }
    var mentions: Int { max(0, mentionedCount ?? 0) }
    var hasMention: Bool { (atMe ?? false) || mentions > 0 }
    var isBanned: Bool { isGroup && (groupBanned ?? false) }

    var myRoleKey: String {
        (myRole ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var isManager: Bool { isGroup && (myRoleKey == "owner" || myRoleKey == "admin") }
    var isOwner: Bool { isGroup && myRoleKey == "owner" }

    var displayTitle: String {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return isGroup ? "群聊" : "聊天"
    }

    var effectivePeerVipLevel: Int {
        guard !isGroup, let level = peerVipLevel, level > 0 else { return 0 }
        if let expire = peerVipExpireAt, expire > 0,
           expire <= Int64(Date().timeIntervalSince1970 * 1000) {
            return 0
        }
        return min(9, max(0, level))
    }

    var effectiveGroupVipLevel: Int {
        guard isGroup, let level = groupVipLevel, level > 0 else { return 0 }
        if let expire = groupVipExpireAt, expire > 0,
           expire <= Int64(Date().timeIntervalSince1970 * 1000) {
            return 0
        }
        return min(9, max(0, level))
    }

    var peerReadCursor: [Int: Int64] {
        guard let raw = memberReadCursors else { return [:] }
        var result: [Int: Int64] = [:]
        for (key, value) in raw {
            if let userId = Int(key) { result[userId] = value }
        }
        return result
    }

    /// 列表排序：置顶优先，其次按 updatedAt/最后消息时间倒序。
    var sortKey: Int64 {
        updatedAt ?? lastMessage?.createdAt ?? 0
    }

    enum CodingKeys: String, CodingKey {
        case id, type, title, avatar, peerId, groupId, memberCount
        case peerVipLevel, peerVipExpireAt, peerPretty, peerOrangeId, peerOnline
        case groupVipLevel, groupVipExpireAt, groupPretty, groupPrettyId, groupNo, groupHasPretty
        case groupBanned, groupBanReason, groupNotice, groupNoticeImages, groupNoticeUpdatedAt
        case notice, noticeImages, noticeUpdatedAt, activeMeeting, activeCall, isService, myRole
        case groupOwnerId, mentionedCount, atMe, memberReadCursors, lastMessage, unreadCount
        case pinned, muted, updatedAt
    }

    init(from decoder: Decoder) throws {
        id = 0
        type = "direct"
        title = ""
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = Self.int(c, .id) ?? 0
        type = Self.string(c, .type) ?? "direct"
        title = Self.string(c, .title) ?? ""
        avatar = Self.string(c, .avatar)
        peerId = Self.int(c, .peerId)
        groupId = Self.int(c, .groupId)
        memberCount = Self.int(c, .memberCount)
        peerVipLevel = Self.int(c, .peerVipLevel)
        peerVipExpireAt = Self.int64(c, .peerVipExpireAt)
        peerPretty = Self.bool(c, .peerPretty)
        peerOrangeId = Self.string(c, .peerOrangeId)
        peerOnline = Self.bool(c, .peerOnline)
        groupVipLevel = Self.int(c, .groupVipLevel)
        groupVipExpireAt = Self.int64(c, .groupVipExpireAt)
        groupPretty = Self.bool(c, .groupPretty)
        groupPrettyId = Self.string(c, .groupPrettyId)
        groupNo = Self.string(c, .groupNo)
        groupHasPretty = Self.bool(c, .groupHasPretty)
        groupBanned = Self.bool(c, .groupBanned)
        groupBanReason = Self.string(c, .groupBanReason)
        groupNotice = Self.string(c, .groupNotice)
        groupNoticeImages = Self.decode(c, [String].self, .groupNoticeImages)
        groupNoticeUpdatedAt = Self.int64(c, .groupNoticeUpdatedAt)
        notice = Self.string(c, .notice)
        noticeImages = Self.decode(c, [String].self, .noticeImages)
        noticeUpdatedAt = Self.int64(c, .noticeUpdatedAt)
        activeMeeting = Self.decode(c, ActiveMeeting.self, .activeMeeting)
        activeCall = Self.decode(c, ActiveMeeting.self, .activeCall)
        isService = Self.bool(c, .isService)
        myRole = Self.string(c, .myRole)
        groupOwnerId = Self.int(c, .groupOwnerId)
        mentionedCount = Self.int(c, .mentionedCount)
        atMe = Self.bool(c, .atMe)
        memberReadCursors = Self.decode(c, [String: Int64].self, .memberReadCursors)
        lastMessage = Self.decode(c, LastMessage.self, .lastMessage)
        unreadCount = Self.int(c, .unreadCount)
        pinned = Self.bool(c, .pinned)
        muted = Self.bool(c, .muted)
        updatedAt = Self.int64(c, .updatedAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(avatar, forKey: .avatar)
        try c.encodeIfPresent(peerId, forKey: .peerId)
        try c.encodeIfPresent(groupId, forKey: .groupId)
        try c.encodeIfPresent(memberCount, forKey: .memberCount)
        try c.encodeIfPresent(peerVipLevel, forKey: .peerVipLevel)
        try c.encodeIfPresent(peerVipExpireAt, forKey: .peerVipExpireAt)
        try c.encodeIfPresent(peerPretty, forKey: .peerPretty)
        try c.encodeIfPresent(peerOrangeId, forKey: .peerOrangeId)
        try c.encodeIfPresent(peerOnline, forKey: .peerOnline)
        try c.encodeIfPresent(groupVipLevel, forKey: .groupVipLevel)
        try c.encodeIfPresent(groupVipExpireAt, forKey: .groupVipExpireAt)
        try c.encodeIfPresent(groupPretty, forKey: .groupPretty)
        try c.encodeIfPresent(groupPrettyId, forKey: .groupPrettyId)
        try c.encodeIfPresent(groupNo, forKey: .groupNo)
        try c.encodeIfPresent(groupHasPretty, forKey: .groupHasPretty)
        try c.encodeIfPresent(groupBanned, forKey: .groupBanned)
        try c.encodeIfPresent(groupBanReason, forKey: .groupBanReason)
        try c.encodeIfPresent(groupNotice, forKey: .groupNotice)
        try c.encodeIfPresent(groupNoticeImages, forKey: .groupNoticeImages)
        try c.encodeIfPresent(groupNoticeUpdatedAt, forKey: .groupNoticeUpdatedAt)
        try c.encodeIfPresent(notice, forKey: .notice)
        try c.encodeIfPresent(noticeImages, forKey: .noticeImages)
        try c.encodeIfPresent(noticeUpdatedAt, forKey: .noticeUpdatedAt)
        try c.encodeIfPresent(activeMeeting, forKey: .activeMeeting)
        try c.encodeIfPresent(activeCall, forKey: .activeCall)
        try c.encodeIfPresent(isService, forKey: .isService)
        try c.encodeIfPresent(myRole, forKey: .myRole)
        try c.encodeIfPresent(groupOwnerId, forKey: .groupOwnerId)
        try c.encodeIfPresent(mentionedCount, forKey: .mentionedCount)
        try c.encodeIfPresent(atMe, forKey: .atMe)
        try c.encodeIfPresent(memberReadCursors, forKey: .memberReadCursors)
        try c.encodeIfPresent(lastMessage, forKey: .lastMessage)
        try c.encodeIfPresent(unreadCount, forKey: .unreadCount)
        try c.encodeIfPresent(pinned, forKey: .pinned)
        try c.encodeIfPresent(muted, forKey: .muted)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    // MARK: 解码辅助

    static func decode<T: Decodable>(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ type: T.Type,
        _ key: CodingKeys
    ) -> T? {
        (try? c.decodeIfPresent(T.self, forKey: key))
    }

    static func string(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        decode(c, String.self, key)
    }

    static func bool(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Bool? {
        if let value: Bool = decode(c, Bool.self, key) { return value }
        if let value: Int = decode(c, Int.self, key) { return value != 0 }
        return nil
    }

    static func int(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value: Int = decode(c, Int.self, key) { return value }
        if let value: Double = decode(c, Double.self, key) { return Int(value) }
        return nil
    }

    static func int64(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int64? {
        if let value: Int64 = decode(c, Int64.self, key) { return value }
        if let value: Int = decode(c, Int.self, key) { return Int64(value) }
        if let value: Double = decode(c, Double.self, key) { return Int64(value) }
        return nil
    }
}

struct ConversationListResponse: Decodable {
    var conversations: [Conversation] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case conversations, hasMore }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        conversations = (try? c.decodeIfPresent([Conversation].self, forKey: .conversations)) ?? []
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
    }
}

struct ConversationResponse: Decodable {
    var conversation: Conversation = Conversation()

    private enum CodingKeys: String, CodingKey { case conversation }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        conversation = ((try? c.decodeIfPresent(Conversation.self, forKey: .conversation))) ?? Conversation()
    }
}

// MARK: - 好友

/// GET /friends：{user: publicUser, remark, createdAt}。
struct Friend: Codable, Hashable, Identifiable {
    var user: User = User()
    var remark: String?
    var createdAt: Int64?

    private enum CodingKeys: String, CodingKey { case user, remark, createdAt }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        user = (try? c.decodeIfPresent(User.self, forKey: .user)) ?? User()
        remark = (try? c.decodeIfPresent(String.self, forKey: .remark))
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(user, forKey: .user)
        try c.encodeIfPresent(remark, forKey: .remark)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
    }

    var id: Int { user.id }

    var displayName: String {
        let value = (remark ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? user.displayName : value
    }
}

struct FriendListResponse: Decodable {
    var friends: [Friend] = []

    private enum CodingKeys: String, CodingKey { case friends }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        friends = (try? c.decodeIfPresent([Friend].self, forKey: .friends)) ?? []
    }
}

/// 好友申请：{id, fromUser, toUser, message, status, createdAt, handledAt}。
struct FriendRequest: Codable, Hashable, Identifiable {
    var id: Int = 0
    var fromUser: User?
    var toUser: User?
    var message: String?
    var status: String = ""
    var createdAt: Int64?
    var handledAt: Int64?

    init() {}

    var isPending: Bool { status == "pending" }

    private enum CodingKeys: String, CodingKey {
        case id, fromUser, toUser, message, status, createdAt, handledAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        fromUser = (try? c.decodeIfPresent(User.self, forKey: .fromUser))
        toUser = (try? c.decodeIfPresent(User.self, forKey: .toUser))
        message = (try? c.decodeIfPresent(String.self, forKey: .message))
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt))
        handledAt = (try? c.decodeIfPresent(Int64.self, forKey: .handledAt))
    }
}

struct FriendRequestsResponse: Decodable {
    var incoming: [FriendRequest] = []
    var outgoing: [FriendRequest] = []

    private enum CodingKeys: String, CodingKey { case incoming, outgoing }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        incoming = (try? c.decodeIfPresent([FriendRequest].self, forKey: .incoming)) ?? []
        outgoing = (try? c.decodeIfPresent([FriendRequest].self, forKey: .outgoing)) ?? []
    }
}

struct FriendRequestResponse: Decodable {
    var request: FriendRequest = FriendRequest()

    private enum CodingKeys: String, CodingKey { case request }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        request = ((try? c.decodeIfPresent(FriendRequest.self, forKey: .request))) ?? FriendRequest()
    }
}

struct FriendDeleteResponse: Decodable {
    var conversationId: Int?
}

// MARK: - 群聊

/// serializeGroup：
/// id/name/avatar/ownerId/notice/noticeImages/noticeUpdatedAt/description/groupNo/groupType/
/// memberLimit/prettyId/isPretty/vipLevel/vipExpireAt/memberCount/searchable/joinApproval/
/// allMuted/hideMembers/banned/banReason/activeMeeting/activeCall/ownerVipExpired/ownerVipLevel/
/// effectiveMemberLimit/memberLimitExceeded/ownerRenewRequired/createdAt。
struct Group: Codable, Hashable, Identifiable {
    var id: Int = 0
    var name: String = ""
    var avatar: String?
    var ownerId: Int?
    var notice: String?
    var noticeImages: [String]?
    var noticeUpdatedAt: Int64?
    var description: String?
    var groupNo: String?
    var groupType: String?
    var memberLimit: Int?
    var prettyId: String?
    var isPretty: Bool?
    var vipLevel: Int?
    var vipExpireAt: Int64?
    var memberCount: Int?
    var searchable: Bool?
    var joinApproval: Bool?
    var allMuted: Bool?
    var hideMembers: Bool?
    var banned: Bool?
    var banReason: String?
    var activeMeeting: ActiveMeeting?
    var activeCall: ActiveMeeting?
    var ownerVipExpired: Bool?
    var ownerVipLevel: Int?
    var effectiveMemberLimit: Int?
    var memberLimitExceeded: Bool?
    var ownerRenewRequired: Bool?
    var createdAt: Int64?

    init() {}

    var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "群聊" : value
    }

    var isBanned: Bool { banned ?? false }
    var isAllMuted: Bool { allMuted ?? false }
    var isMembersHidden: Bool { hideMembers ?? false }
    var joinApprovalRequired: Bool { joinApproval ?? true }
    var isSearchable: Bool { searchable ?? true }
    var groupTypeKey: String {
        let key = (groupType ?? "normal").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return key.isEmpty ? "normal" : key
    }

    var prettyNumber: String {
        (prettyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasPretty: Bool { (isPretty ?? false) && !prettyNumber.isEmpty }

    var effectiveMemberLimitValue: Int {
        if let value = effectiveMemberLimit, value > 0 { return value }
        if let value = memberLimit, value > 0 { return value }
        return 0
    }

    var memberLimitText: String {
        let limit = effectiveMemberLimitValue
        return limit > 0 ? "\(limit) 人上限" : "人数不限"
    }

    var banReasonText: String {
        let value = (banReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value
    }

    var effectiveVipLevel: Int {
        guard let level = vipLevel, level > 0 else { return 0 }
        if let expire = vipExpireAt, expire > 0,
           expire <= Int64(Date().timeIntervalSince1970 * 1000) {
            return 0
        }
        return min(9, max(0, level))
    }

    enum CodingKeys: String, CodingKey {
        case id, name, avatar, ownerId, notice, noticeImages, noticeUpdatedAt, description
        case groupNo, groupType, memberLimit, prettyId, isPretty, vipLevel, vipExpireAt
        case memberCount, searchable, joinApproval, allMuted, hideMembers, banned, banReason
        case activeMeeting, activeCall, ownerVipExpired, ownerVipLevel, effectiveMemberLimit
        case memberLimitExceeded, ownerRenewRequired, createdAt
    }

    init(from decoder: Decoder) throws {
        id = 0
        name = ""
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        avatar = Self.string(c, .avatar)
        ownerId = Self.int(c, .ownerId)
        notice = Self.string(c, .notice)
        noticeImages = Self.decode(c, [String].self, .noticeImages)
        noticeUpdatedAt = Self.int64(c, .noticeUpdatedAt)
        description = Self.string(c, .description)
        groupNo = Self.string(c, .groupNo)
        groupType = Self.string(c, .groupType)
        memberLimit = Self.int(c, .memberLimit)
        prettyId = Self.string(c, .prettyId)
        isPretty = Self.bool(c, .isPretty)
        vipLevel = Self.int(c, .vipLevel)
        vipExpireAt = Self.int64(c, .vipExpireAt)
        memberCount = Self.int(c, .memberCount)
        searchable = Self.bool(c, .searchable)
        joinApproval = Self.bool(c, .joinApproval)
        allMuted = Self.bool(c, .allMuted)
        hideMembers = Self.bool(c, .hideMembers)
        banned = Self.bool(c, .banned)
        banReason = Self.string(c, .banReason)
        activeMeeting = Self.decode(c, ActiveMeeting.self, .activeMeeting)
        activeCall = Self.decode(c, ActiveMeeting.self, .activeCall)
        ownerVipExpired = Self.bool(c, .ownerVipExpired)
        ownerVipLevel = Self.int(c, .ownerVipLevel)
        effectiveMemberLimit = Self.int(c, .effectiveMemberLimit)
        memberLimitExceeded = Self.bool(c, .memberLimitExceeded)
        ownerRenewRequired = Self.bool(c, .ownerRenewRequired)
        createdAt = Self.int64(c, .createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(avatar, forKey: .avatar)
        try c.encodeIfPresent(ownerId, forKey: .ownerId)
        try c.encodeIfPresent(notice, forKey: .notice)
        try c.encodeIfPresent(noticeImages, forKey: .noticeImages)
        try c.encodeIfPresent(noticeUpdatedAt, forKey: .noticeUpdatedAt)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(groupNo, forKey: .groupNo)
        try c.encodeIfPresent(groupType, forKey: .groupType)
        try c.encodeIfPresent(memberLimit, forKey: .memberLimit)
        try c.encodeIfPresent(prettyId, forKey: .prettyId)
        try c.encodeIfPresent(isPretty, forKey: .isPretty)
        try c.encodeIfPresent(vipLevel, forKey: .vipLevel)
        try c.encodeIfPresent(vipExpireAt, forKey: .vipExpireAt)
        try c.encodeIfPresent(memberCount, forKey: .memberCount)
        try c.encodeIfPresent(searchable, forKey: .searchable)
        try c.encodeIfPresent(joinApproval, forKey: .joinApproval)
        try c.encodeIfPresent(allMuted, forKey: .allMuted)
        try c.encodeIfPresent(hideMembers, forKey: .hideMembers)
        try c.encodeIfPresent(banned, forKey: .banned)
        try c.encodeIfPresent(banReason, forKey: .banReason)
        try c.encodeIfPresent(activeMeeting, forKey: .activeMeeting)
        try c.encodeIfPresent(activeCall, forKey: .activeCall)
        try c.encodeIfPresent(ownerVipExpired, forKey: .ownerVipExpired)
        try c.encodeIfPresent(ownerVipLevel, forKey: .ownerVipLevel)
        try c.encodeIfPresent(effectiveMemberLimit, forKey: .effectiveMemberLimit)
        try c.encodeIfPresent(memberLimitExceeded, forKey: .memberLimitExceeded)
        try c.encodeIfPresent(ownerRenewRequired, forKey: .ownerRenewRequired)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
    }

    static func decode<T: Decodable>(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ type: T.Type,
        _ key: CodingKeys
    ) -> T? {
        (try? c.decodeIfPresent(T.self, forKey: key))
    }

    static func string(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        decode(c, String.self, key)
    }

    static func bool(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Bool? {
        if let value: Bool = decode(c, Bool.self, key) { return value }
        if let value: Int = decode(c, Int.self, key) { return value != 0 }
        return nil
    }

    static func int(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value: Int = decode(c, Int.self, key) { return value }
        if let value: Double = decode(c, Double.self, key) { return Int(value) }
        return nil
    }

    static func int64(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int64? {
        if let value: Int64 = decode(c, Int64.self, key) { return value }
        if let value: Int = decode(c, Int.self, key) { return Int64(value) }
        if let value: Double = decode(c, Double.self, key) { return Int64(value) }
        return nil
    }
}

/// groupMemberObject：{user, role, isAdmin, joinedAt, mutedUntil, groupNickname}。
struct GroupMember: Codable, Hashable, Identifiable {
    var user: User = User()
    var role: String?
    var isAdmin: Bool?
    var joinedAt: Int64?
    var mutedUntil: Int64?
    var groupNickname: String?

    var id: Int { user.id }

    private enum CodingKeys: String, CodingKey {
        case user, role, isAdmin, joinedAt, mutedUntil, groupNickname
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        user = (try? c.decodeIfPresent(User.self, forKey: .user)) ?? User()
        role = (try? c.decodeIfPresent(String.self, forKey: .role))
        isAdmin = (try? c.decodeIfPresent(Bool.self, forKey: .isAdmin))
        joinedAt = (try? c.decodeIfPresent(Int64.self, forKey: .joinedAt))
        mutedUntil = (try? c.decodeIfPresent(Int64.self, forKey: .mutedUntil))
        groupNickname = (try? c.decodeIfPresent(String.self, forKey: .groupNickname))
    }

    var displayName: String {
        let value = (groupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? user.displayName : value
    }

    var roleKey: String {
        (role ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var isOwnerMember: Bool { roleKey == "owner" }
    var isAdminMember: Bool { roleKey == "admin" || isAdmin == true }

    var isMuted: Bool {
        guard let mutedUntil, mutedUntil > 0 else { return false }
        return mutedUntil > Int64(Date().timeIntervalSince1970 * 1000)
    }
}

/// GET /groups/:id：{group, members, memberDetails, membersHidden, memberStats, myRole, upgradeInfo}。
struct GroupDetailResponse: Decodable {
    var group: Group = Group()
    var members: [GroupMember] = []
    var memberDetails: [GroupMember] = []
    var membersHidden: Bool = false
    var memberStats: GroupMemberStats?
    var myRole: String?
    var upgradeInfo: GroupUpgradeInfo?

    private enum CodingKeys: String, CodingKey {
        case group, members, memberDetails, membersHidden, memberStats, myRole, upgradeInfo
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        group = (try? c.decodeIfPresent(Group.self, forKey: .group)) ?? Group()
        members = (try? c.decodeIfPresent([GroupMember].self, forKey: .members)) ?? []
        memberDetails = (try? c.decodeIfPresent([GroupMember].self, forKey: .memberDetails)) ?? []
        membersHidden = (try? c.decodeIfPresent(Bool.self, forKey: .membersHidden)) ?? false
        memberStats = (try? c.decodeIfPresent(GroupMemberStats.self, forKey: .memberStats))
        myRole = (try? c.decodeIfPresent(String.self, forKey: .myRole))
        upgradeInfo = (try? c.decodeIfPresent(GroupUpgradeInfo.self, forKey: .upgradeInfo))
    }

    var memberList: [GroupMember] { members.isEmpty ? memberDetails : members }

    var roleKey: String {
        (myRole ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var isManager: Bool { roleKey == "owner" || roleKey == "admin" }
}

/// groupMemberStats：{activeCount, female, male, unknown, regions:[{name,count}]}。
struct GroupMemberStats: Codable, Hashable {
    var activeCount: Int = 0
    var female: Int = 0
    var male: Int = 0
    var unknown: Int = 0
    var regions: [GroupRegionCount] = []

    private enum CodingKeys: String, CodingKey {
        case activeCount, female, male, unknown, regions
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        activeCount = (try? c.decodeIfPresent(Int.self, forKey: .activeCount)) ?? 0
        female = (try? c.decodeIfPresent(Int.self, forKey: .female)) ?? 0
        male = (try? c.decodeIfPresent(Int.self, forKey: .male)) ?? 0
        unknown = (try? c.decodeIfPresent(Int.self, forKey: .unknown)) ?? 0
        regions = (try? c.decodeIfPresent([GroupRegionCount].self, forKey: .regions)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(activeCount, forKey: .activeCount)
        try c.encode(female, forKey: .female)
        try c.encode(male, forKey: .male)
        try c.encode(unknown, forKey: .unknown)
        try c.encode(regions, forKey: .regions)
    }
}

struct GroupRegionCount: Codable, Hashable, Identifiable {
    var name: String = ""
    var count: Int = 0

    var id: String { name }

    private enum CodingKeys: String, CodingKey { case name, count }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(count, forKey: .count)
    }
}

struct GroupMembersResponse: Decodable {
    var group: Group = Group()
    var members: [GroupMember] = []

    private enum CodingKeys: String, CodingKey { case group, members }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        group = (try? c.decodeIfPresent(Group.self, forKey: .group)) ?? Group()
        members = (try? c.decodeIfPresent([GroupMember].self, forKey: .members)) ?? []
    }
}

/// 群升级信息：{canUpgrade, targetType, targetMemberLimit, reason}。
struct GroupUpgradeInfo: Codable, Hashable {
    var canUpgrade: Bool?
    var targetType: String?
    var targetMemberLimit: Int?
    var reason: String?

    var canUpgradeNow: Bool { canUpgrade ?? false }
}

/// GET /groups/mine 与 /groups/search 的群摘要。
struct GroupSummary: Codable, Hashable, Identifiable {
    var id: Int = 0
    var name: String = ""
    var avatar: String?
    var groupNo: String?
    var groupType: String?
    var memberLimit: Int?
    var prettyId: String?
    var isPretty: Bool?
    var memberCount: Int?
    var vipLevel: Int?
    var isMember: Bool?
    var requestPending: Bool?

    var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "群聊" : value
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, avatar, groupNo, groupType, memberLimit, prettyId, isPretty
        case memberCount, vipLevel, isMember, requestPending
    }

    init(from decoder: Decoder) throws {
        id = 0
        name = ""
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        avatar = (try? c.decodeIfPresent(String.self, forKey: .avatar))
        groupNo = (try? c.decodeIfPresent(String.self, forKey: .groupNo))
        groupType = (try? c.decodeIfPresent(String.self, forKey: .groupType))
        memberLimit = (try? c.decodeIfPresent(Int.self, forKey: .memberLimit))
        prettyId = (try? c.decodeIfPresent(String.self, forKey: .prettyId))
        isPretty = (try? c.decodeIfPresent(Bool.self, forKey: .isPretty))
        memberCount = (try? c.decodeIfPresent(Int.self, forKey: .memberCount))
        vipLevel = (try? c.decodeIfPresent(Int.self, forKey: .vipLevel))
        isMember = (try? c.decodeIfPresent(Bool.self, forKey: .isMember))
        requestPending = (try? c.decodeIfPresent(Bool.self, forKey: .requestPending))
    }
}

struct GroupListResponse: Decodable {
    var groups: [GroupSummary] = []

    private enum CodingKeys: String, CodingKey { case groups }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        groups = (try? c.decodeIfPresent([GroupSummary].self, forKey: .groups)) ?? []
    }
}

struct GroupCreateResponse: Decodable {
    var group: Group = Group()
    var conversation: Conversation?

    private enum CodingKeys: String, CodingKey { case group, conversation }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        group = ((try? c.decodeIfPresent(Group.self, forKey: .group))) ?? Group()
        conversation = (try? c.decodeIfPresent(Conversation.self, forKey: .conversation))
    }
}

// MARK: - 通知

/// serializeNotice：{id, type, title, body, refId, actorId, action, actor, read, createdAt}。
/// 新版服务端额外下发 category / managerOnly / requiresAction / groupManaged，
/// 老服务端缺字段时用本地语义分类兜底（见 NoticeRouting）。
struct Notice: Codable, Hashable, Identifiable {
    var id: Int = 0
    var type: String = ""
    var title: String = ""
    var body: String = ""
    var refId: Int?
    var actorId: Int?
    var action: String?
    var actor: User?
    var read: Bool?
    var createdAt: Int64?
    var category: String?
    var managerOnly: Bool?
    var requiresAction: Bool?
    var groupManaged: Bool?

    var isRead: Bool { read ?? false }

    var actionKey: String {
        (action ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, title, body, refId, actorId, action, actor, read, createdAt
        case category, managerOnly, requiresAction, groupManaged
    }

    init(from decoder: Decoder) throws {
        id = 0
        type = ""
        title = ""
        body = ""
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
        refId = (try? c.decodeIfPresent(Int.self, forKey: .refId))
        actorId = (try? c.decodeIfPresent(Int.self, forKey: .actorId))
        action = (try? c.decodeIfPresent(String.self, forKey: .action))
        actor = (try? c.decodeIfPresent(User.self, forKey: .actor))
        read = (try? c.decodeIfPresent(Bool.self, forKey: .read))
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt))
        category = (try? c.decodeIfPresent(String.self, forKey: .category))
        managerOnly = (try? c.decodeIfPresent(Bool.self, forKey: .managerOnly))
        requiresAction = (try? c.decodeIfPresent(Bool.self, forKey: .requiresAction))
        groupManaged = (try? c.decodeIfPresent(Bool.self, forKey: .groupManaged))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encode(body, forKey: .body)
        try c.encodeIfPresent(refId, forKey: .refId)
        try c.encodeIfPresent(actorId, forKey: .actorId)
        try c.encodeIfPresent(action, forKey: .action)
        try c.encodeIfPresent(actor, forKey: .actor)
        try c.encodeIfPresent(read, forKey: .read)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encodeIfPresent(managerOnly, forKey: .managerOnly)
        try c.encodeIfPresent(requiresAction, forKey: .requiresAction)
        try c.encodeIfPresent(groupManaged, forKey: .groupManaged)
    }
}

struct NoticeListResponse: Decodable {
    var notices: [Notice] = []
    var hasMore: Bool = false
    var scope: String = "all"

    private enum CodingKeys: String, CodingKey { case notices, hasMore, scope }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notices = (try? c.decodeIfPresent([Notice].self, forKey: .notices)) ?? []
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
        scope = (try? c.decodeIfPresent(String.self, forKey: .scope)) ?? "all"
    }
}

/// GET /notices/categories：通讯录三个入口的未读角标数据源。
struct NoticeCategoryBadges: Decodable {
    var friend: Int = 0
    var group: Int = 0
    var system: Int = 0
    var total: Int = 0

    private enum CodingKeys: String, CodingKey { case friend, group, system, total }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        friend = (try? c.decodeIfPresent(Int.self, forKey: .friend)) ?? 0
        group = (try? c.decodeIfPresent(Int.self, forKey: .group)) ?? 0
        system = (try? c.decodeIfPresent(Int.self, forKey: .system)) ?? 0
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
    }
}

struct NoticeCategoriesResponse: Decodable {
    var badges = NoticeCategoryBadges()
    var pendingJoinRequests: Int = 0
    var pendingJoinRequestsManaged: Int = 0

    private enum CodingKeys: String, CodingKey {
        case badges, pendingJoinRequests, pendingJoinRequestsManaged
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        badges = (try? c.decodeIfPresent(NoticeCategoryBadges.self, forKey: .badges)) ?? NoticeCategoryBadges()
        pendingJoinRequests = (try? c.decodeIfPresent(Int.self, forKey: .pendingJoinRequests)) ?? 0
        pendingJoinRequestsManaged = (try? c.decodeIfPresent(Int.self, forKey: .pendingJoinRequestsManaged)) ?? 0
    }
}

// MARK: - 朋友圈

struct MomentComment: Codable, Hashable, Identifiable {
    init() {}

    var id: Int = 0
    var user: User?
    var text: String = ""
    var replyToUser: User?
    var createdAt: Int64?

    private enum CodingKeys: String, CodingKey {
        case id, user, text, replyToUser, createdAt
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        user = (try? c.decodeIfPresent(User.self, forKey: .user))
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        replyToUser = (try? c.decodeIfPresent(User.self, forKey: .replyToUser))
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(user, forKey: .user)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(replyToUser, forKey: .replyToUser)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
    }
}

/// serializeMoment：{id, user, text, images, likeCount, liked, comments, createdAt}。
struct Moment: Codable, Hashable, Identifiable {
    init() {}

    var id: Int = 0
    var user: User?
    var text: String?
    var images: [String] = []
    var likeCount: Int = 0
    var liked: Bool = false
    var comments: [MomentComment] = []
    var createdAt: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case id, user, text, images, likeCount, liked, comments, createdAt
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        user = (try? c.decodeIfPresent(User.self, forKey: .user))
        text = (try? c.decodeIfPresent(String.self, forKey: .text))
        images = (try? c.decodeIfPresent([String].self, forKey: .images)) ?? []
        likeCount = (try? c.decodeIfPresent(Int.self, forKey: .likeCount)) ?? 0
        liked = (try? c.decodeIfPresent(Bool.self, forKey: .liked)) ?? false
        comments = (try? c.decodeIfPresent([MomentComment].self, forKey: .comments)) ?? []
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(user, forKey: .user)
        try c.encodeIfPresent(text, forKey: .text)
        try c.encode(images, forKey: .images)
        try c.encode(likeCount, forKey: .likeCount)
        try c.encode(liked, forKey: .liked)
        try c.encode(comments, forKey: .comments)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var displayText: String {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct MomentsPage: Decodable {
    var moments: [Moment] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case moments, hasMore }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        moments = (try? c.decodeIfPresent([Moment].self, forKey: .moments)) ?? []
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
    }
}

struct MomentResponse: Decodable {
    var moment: Moment = Moment()

    private enum CodingKeys: String, CodingKey { case moment }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        moment = ((try? c.decodeIfPresent(Moment.self, forKey: .moment))) ?? Moment()
    }
}

struct MomentLikeResponse: Decodable {
    var liked: Bool = false
    var likeCount: Int = 0

    private enum CodingKeys: String, CodingKey { case liked, likeCount }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        liked = ((try? c.decodeIfPresent(Bool.self, forKey: .liked))) ?? false
        likeCount = ((try? c.decodeIfPresent(Int.self, forKey: .likeCount))) ?? 0
    }
}

struct MomentCommentResponse: Decodable {
    var comment: MomentComment = MomentComment()

    private enum CodingKeys: String, CodingKey { case comment }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        comment = ((try? c.decodeIfPresent(MomentComment.self, forKey: .comment))) ?? MomentComment()
    }
}

// MARK: - 表情

/// serializeSticker：{id, url, width, height, sizeBytes, createdAt}。
struct Sticker: Codable, Hashable, Identifiable {
    var id: Int = 0
    var url: String = ""
    var width: Int = 0
    var height: Int = 0
    var sizeBytes: Int64 = 0
    var createdAt: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case id, url, width, height, sizeBytes, createdAt
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? ""
        width = (try? c.decodeIfPresent(Int.self, forKey: .width)) ?? 0
        height = (try? c.decodeIfPresent(Int.self, forKey: .height)) ?? 0
        sizeBytes = (try? c.decodeIfPresent(Int64.self, forKey: .sizeBytes)) ?? 0
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(url, forKey: .url)
        try c.encode(width, forKey: .width)
        try c.encode(height, forKey: .height)
        try c.encode(sizeBytes, forKey: .sizeBytes)
        try c.encode(createdAt, forKey: .createdAt)
    }
}

struct StickerListResponse: Decodable {
    var stickers: [Sticker] = []

    private enum CodingKeys: String, CodingKey { case stickers }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stickers = (try? c.decodeIfPresent([Sticker].self, forKey: .stickers)) ?? []
    }
}

struct StickerResponse: Decodable {
    var sticker: Sticker?
}

// MARK: - App 版本

/// GET /app/version（免登录）：{versionName, versionCode, notes, downloadUrl, force, publishedAt}。
/// versionCode 用于与本机 CFBundleVersion 比较，versionName / notes 仅作文案展示。
struct AppVersionInfo: Decodable {
    var versionName: String = ""
    var versionCode: Int = 0
    var notes: String = ""
    var downloadUrl: String = ""
    var force: Bool = false
    var publishedAt: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case versionName, versionCode, notes, downloadUrl, force, publishedAt
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        versionName = (try? c.decodeIfPresent(String.self, forKey: .versionName)) ?? ""
        versionCode = (try? c.decodeIfPresent(Int.self, forKey: .versionCode)) ?? 0
        notes = (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? ""
        downloadUrl = (try? c.decodeIfPresent(String.self, forKey: .downloadUrl)) ?? ""
        force = (try? c.decodeIfPresent(Bool.self, forKey: .force)) ?? false
        publishedAt = (try? c.decodeIfPresent(Int64.self, forKey: .publishedAt)) ?? 0
    }
}

// MARK: - 钱包 / 会员 / 公共配置

/// GET /wallet：{coins, transactions}。
struct Wallet: Decodable {
    var coins: Int = 0
    var transactions: [WalletTransaction] = []

    private enum CodingKeys: String, CodingKey { case coins, transactions }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        coins = (try? c.decodeIfPresent(Int.self, forKey: .coins)) ?? 0
        transactions = (try? c.decodeIfPresent([WalletTransaction].self, forKey: .transactions)) ?? []
    }
}

/// serializeTransaction：{id, amount, type, title, createdAt}。
struct WalletTransaction: Codable, Hashable, Identifiable {
    var id: Int = 0
    var amount: Int = 0
    var type: String = ""
    var title: String = ""
    var createdAt: Int64 = 0

    var isIncome: Bool { amount >= 0 }

    private enum CodingKeys: String, CodingKey { case id, amount, type, title, createdAt }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        amount = (try? c.decodeIfPresent(Int.self, forKey: .amount)) ?? 0
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(amount, forKey: .amount)
        try c.encode(type, forKey: .type)
        try c.encode(title, forKey: .title)
        try c.encode(createdAt, forKey: .createdAt)
    }
}

/// serializeVipLevel：{level, name, priceCoins, durationDays, benefits, description, enabled, sortOrder}。
struct VipLevel: Codable, Hashable, Identifiable {
    var level: Int = 0
    var name: String = ""
    var priceCoins: Int = 0
    var durationDays: Int = 0
    var benefits: [String] = []
    var description: String?
    var enabled: Bool = true
    var sortOrder: Int = 0

    var id: Int { level }

    var isEnabled: Bool { enabled }

    var descriptionText: String {
        (description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum CodingKeys: String, CodingKey {
        case level, name, priceCoins, durationDays, benefits, description, enabled, sortOrder
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        level = (try? c.decodeIfPresent(Int.self, forKey: .level)) ?? 0
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        priceCoins = (try? c.decodeIfPresent(Int.self, forKey: .priceCoins)) ?? 0
        durationDays = (try? c.decodeIfPresent(Int.self, forKey: .durationDays)) ?? 0
        benefits = (try? c.decodeIfPresent([String].self, forKey: .benefits)) ?? []
        description = (try? c.decodeIfPresent(String.self, forKey: .description))
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        sortOrder = (try? c.decodeIfPresent(Int.self, forKey: .sortOrder)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(level, forKey: .level)
        try c.encode(name, forKey: .name)
        try c.encode(priceCoins, forKey: .priceCoins)
        try c.encode(durationDays, forKey: .durationDays)
        try c.encode(benefits, forKey: .benefits)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(sortOrder, forKey: .sortOrder)
    }
}

/// serializeMembershipLimit：level/name/friendLimit/normalGroupCount/.../updatedAt。
struct MembershipLimit: Codable, Hashable, Identifiable {
    var level: Int = 0
    var name: String = ""
    var friendLimit: Int = 0
    var normalGroupCount: Int = 0
    var normalGroupMemberLimit: Int = 0
    var superGroupCount: Int = 0
    var superGroupMemberLimit: Int = 0
    var supremeGroupCount: Int = 0
    var supremeGroupMemberLimit: Int = 0
    var updatedAt: Int64 = 0

    var id: Int { level }

    private enum CodingKeys: String, CodingKey {
        case level, name, friendLimit, normalGroupCount, normalGroupMemberLimit
        case superGroupCount, superGroupMemberLimit, supremeGroupCount, supremeGroupMemberLimit
        case updatedAt
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        level = (try? c.decodeIfPresent(Int.self, forKey: .level)) ?? 0
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        friendLimit = (try? c.decodeIfPresent(Int.self, forKey: .friendLimit)) ?? 0
        normalGroupCount = (try? c.decodeIfPresent(Int.self, forKey: .normalGroupCount)) ?? 0
        normalGroupMemberLimit = (try? c.decodeIfPresent(Int.self, forKey: .normalGroupMemberLimit)) ?? 0
        superGroupCount = (try? c.decodeIfPresent(Int.self, forKey: .superGroupCount)) ?? 0
        superGroupMemberLimit = (try? c.decodeIfPresent(Int.self, forKey: .superGroupMemberLimit)) ?? 0
        supremeGroupCount = (try? c.decodeIfPresent(Int.self, forKey: .supremeGroupCount)) ?? 0
        supremeGroupMemberLimit = (try? c.decodeIfPresent(Int.self, forKey: .supremeGroupMemberLimit)) ?? 0
        updatedAt = (try? c.decodeIfPresent(Int64.self, forKey: .updatedAt)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(level, forKey: .level)
        try c.encode(name, forKey: .name)
        try c.encode(friendLimit, forKey: .friendLimit)
        try c.encode(normalGroupCount, forKey: .normalGroupCount)
        try c.encode(normalGroupMemberLimit, forKey: .normalGroupMemberLimit)
        try c.encode(superGroupCount, forKey: .superGroupCount)
        try c.encode(superGroupMemberLimit, forKey: .superGroupMemberLimit)
        try c.encode(supremeGroupCount, forKey: .supremeGroupCount)
        try c.encode(supremeGroupMemberLimit, forKey: .supremeGroupMemberLimit)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

/// 靓号档位：{number/orangeId, priceCoins, title/label, categoryId, categoryName, targetType, status}。
struct PrettyIdOffer: Codable, Hashable, Identifiable {
    var number: String?
    var orangeId: String?
    var priceCoins: Int = 0
    var label: String?
    var title: String?
    var categoryId: Int?
    var categoryName: String?
    var targetType: String?
    var status: String?

    var id: String { displayNumber }

    var displayNumber: String {
        let value = ((number ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        if !value.isEmpty { return value }
        return (orangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var displayTitle: String {
        let value = (title ?? label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "靓号" : value
    }

    var isAvailable: Bool {
        let value = (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value.isEmpty || value == "available"
    }

    private enum CodingKeys: String, CodingKey {
        case number, orangeId, priceCoins, label, title, categoryId, categoryName, targetType, status
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        number = (try? c.decodeIfPresent(String.self, forKey: .number))
        orangeId = (try? c.decodeIfPresent(String.self, forKey: .orangeId))
        priceCoins = (try? c.decodeIfPresent(Int.self, forKey: .priceCoins)) ?? 0
        label = (try? c.decodeIfPresent(String.self, forKey: .label))
        title = (try? c.decodeIfPresent(String.self, forKey: .title))
        categoryId = (try? c.decodeIfPresent(Int.self, forKey: .categoryId))
        categoryName = (try? c.decodeIfPresent(String.self, forKey: .categoryName))
        targetType = (try? c.decodeIfPresent(String.self, forKey: .targetType))
        status = (try? c.decodeIfPresent(String.self, forKey: .status))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(number, forKey: .number)
        try c.encodeIfPresent(orangeId, forKey: .orangeId)
        try c.encode(priceCoins, forKey: .priceCoins)
        try c.encodeIfPresent(label, forKey: .label)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(categoryId, forKey: .categoryId)
        try c.encodeIfPresent(categoryName, forKey: .categoryName)
        try c.encodeIfPresent(targetType, forKey: .targetType)
        try c.encodeIfPresent(status, forKey: .status)
    }
}

struct PrettyCategory: Codable, Hashable, Identifiable {
    var id: Int = 0
    var name: String = ""
    var sortOrder: Int = 0
    var count: Int = 0

    private enum CodingKeys: String, CodingKey { case id, name, sortOrder, count }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        sortOrder = (try? c.decodeIfPresent(Int.self, forKey: .sortOrder)) ?? 0
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(sortOrder, forKey: .sortOrder)
        try c.encode(count, forKey: .count)
    }

    var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "其他靓号" : value
    }
}

/// GET /config/public 的完整公开配置（未登录也下发）。
struct PublicConfig: Decodable {
    var appName: String = ""
    var version: String = ""
    var announcement: String = ""
    var downloadUrl: String = ""
    var emailVerificationEnabled: Bool = false
    var emailVerificationAvailable: Bool = false
    var signupBonusCoins: Int = 0
    var checkinRewardCoins: Int = 0
    var vipLevels: [VipLevel] = []
    var prettyIds: [PrettyIdOffer] = []
    var prettyCategories: [PrettyCategory] = []
    var membershipLimits: [MembershipLimit] = []
    var groupShareMaxCount: Int = 0
    var customerServiceEnabled: Bool = false
    var walletRechargeEnabled: Bool = false
    var walletWithdrawEnabled: Bool = false
    var minWithdrawAmount: Int = 0
    var recharge: RechargeOptions?
    var sfu: SFUConfig?

    init() {}

    var emailEnabled: Bool { emailVerificationEnabled }
    var emailAvailable: Bool { emailVerificationAvailable }
    var customerServiceAvailable: Bool { customerServiceEnabled }

    func vipName(for level: Int) -> String {
        if let row = vipLevels.first(where: { $0.level == level }) {
            let value = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        return "会员"
    }

    func membershipLimit(for level: Int) -> MembershipLimit? {
        if let exact = membershipLimits.first(where: { $0.level == level }) { return exact }
        return membershipLimits.filter { $0.level <= level }.max { $0.level < $1.level }
    }

    private enum CodingKeys: String, CodingKey {
        case appName, version, announcement, downloadUrl, emailVerificationEnabled
        case emailVerificationAvailable
        case signupBonusCoins, checkinRewardCoins, vipLevels, prettyIds, prettyCategories
        case membershipLimits
        case groupShareMaxCount, customerServiceEnabled, walletRechargeEnabled, walletWithdrawEnabled
        case minWithdrawAmount, recharge, sfu
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        appName = (try? c.decodeIfPresent(String.self, forKey: .appName)) ?? ""
        version = (try? c.decodeIfPresent(String.self, forKey: .version)) ?? ""
        announcement = (try? c.decodeIfPresent(String.self, forKey: .announcement)) ?? ""
        downloadUrl = (try? c.decodeIfPresent(String.self, forKey: .downloadUrl)) ?? ""
        emailVerificationEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .emailVerificationEnabled)) ?? false
        emailVerificationAvailable = (try? c.decodeIfPresent(Bool.self, forKey: .emailVerificationAvailable)) ?? false
        signupBonusCoins = (try? c.decodeIfPresent(Int.self, forKey: .signupBonusCoins)) ?? 0
        checkinRewardCoins = (try? c.decodeIfPresent(Int.self, forKey: .checkinRewardCoins)) ?? 0
        vipLevels = (try? c.decodeIfPresent([VipLevel].self, forKey: .vipLevels)) ?? []
        prettyIds = (try? c.decodeIfPresent([PrettyIdOffer].self, forKey: .prettyIds)) ?? []
        prettyCategories = (try? c.decodeIfPresent([PrettyCategory].self, forKey: .prettyCategories)) ?? []
        membershipLimits = (try? c.decodeIfPresent([MembershipLimit].self, forKey: .membershipLimits)) ?? []
        groupShareMaxCount = (try? c.decodeIfPresent(Int.self, forKey: .groupShareMaxCount)) ?? 0
        customerServiceEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .customerServiceEnabled)) ?? false
        walletRechargeEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .walletRechargeEnabled)) ?? false
        walletWithdrawEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .walletWithdrawEnabled)) ?? false
        minWithdrawAmount = (try? c.decodeIfPresent(Int.self, forKey: .minWithdrawAmount)) ?? 0
        recharge = (try? c.decodeIfPresent(RechargeOptions.self, forKey: .recharge))
        sfu = (try? c.decodeIfPresent(SFUConfig.self, forKey: .sfu))
    }
}

/// rechargeOptions：{enabled, coinRate, minFen, maxFen, channels:{alipay,wechat,usdt}, usdtAddress, usdtRate}。
struct RechargeOptions: Codable, Hashable {
    var enabled: Bool = false
    var coinRate: Double = 0
    var minFen: Int = 0
    var maxFen: Int = 0
    var channels: RechargeChannels = RechargeChannels()
    var usdtAddress: String = ""
    var usdtRate: Double = 0

    private enum CodingKeys: String, CodingKey {
        case enabled, coinRate, minFen, maxFen, channels, usdtAddress, usdtRate
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        coinRate = (try? c.decodeIfPresent(Double.self, forKey: .coinRate)) ?? 0
        minFen = (try? c.decodeIfPresent(Int.self, forKey: .minFen)) ?? 0
        maxFen = (try? c.decodeIfPresent(Int.self, forKey: .maxFen)) ?? 0
        channels = (try? c.decodeIfPresent(RechargeChannels.self, forKey: .channels)) ?? RechargeChannels()
        usdtAddress = (try? c.decodeIfPresent(String.self, forKey: .usdtAddress)) ?? ""
        usdtRate = (try? c.decodeIfPresent(Double.self, forKey: .usdtRate)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(coinRate, forKey: .coinRate)
        try c.encode(minFen, forKey: .minFen)
        try c.encode(maxFen, forKey: .maxFen)
        try c.encode(channels, forKey: .channels)
        try c.encode(usdtAddress, forKey: .usdtAddress)
        try c.encode(usdtRate, forKey: .usdtRate)
    }
}

struct RechargeChannels: Codable, Hashable {
    var alipay: Bool = false
    var wechat: Bool = false
    var usdt: Bool = false

    private enum CodingKeys: String, CodingKey { case alipay, wechat, usdt }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        alipay = (try? c.decodeIfPresent(Bool.self, forKey: .alipay)) ?? false
        wechat = (try? c.decodeIfPresent(Bool.self, forKey: .wechat)) ?? false
        usdt = (try? c.decodeIfPresent(Bool.self, forKey: .usdt)) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(alipay, forKey: .alipay)
        try c.encode(wechat, forKey: .wechat)
        try c.encode(usdt, forKey: .usdt)
    }
}

/// 通话接入信息：服务端 sfuForUser 返回的 `{enabled, url, token, room}`。
struct SfuJoin: Codable, Hashable {
    var enabled: Bool = false
    var url: String = ""
    var token: String = ""
    var room: String = ""

    private enum CodingKeys: String, CodingKey { case enabled, url, token, room }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? ""
        token = (try? c.decodeIfPresent(String.self, forKey: .token)) ?? ""
        room = (try? c.decodeIfPresent(String.self, forKey: .room)) ?? ""
    }
}

/// publicSfuConfig：{enabled, url}。
struct SFUConfig: Codable, Hashable {
    var enabled: Bool = false
    var url: String = ""

    private enum CodingKeys: String, CodingKey { case enabled, url }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(url, forKey: .url)
    }
}

// MARK: - 实时事件

/// WebSocket 帧：{type, data}。data 保持原始 JSON 便于按事件类型各自解码。
struct WSEvent {
    let type: String
    let data: [String: Any]

    /// 从 data 中按 key 解码出模型；字段不符时返回 nil 而不是抛错。
    func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard JSONSerialization.isValidJSONObject(data),
              let payload = data[key],
              JSONSerialization.isValidJSONObject(payload),
              let bytes = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
        }
        return try? JSONDecoder().decode(T.self, from: bytes)
    }

    func int(_ key: String) -> Int? {
        if let value = data[key] as? Int { return value }
        if let value = data[key] as? Double { return Int(value) }
        if let value = data[key] as? NSNumber { return value.intValue }
        if let value = data[key] as? String { return Int(value) }
        return nil
    }

    func int64(_ key: String) -> Int64? {
        if let value = data[key] as? Int64 { return value }
        if let value = data[key] as? Int { return Int64(value) }
        if let value = data[key] as? Double { return Int64(value) }
        if let value = data[key] as? String { return Int64(value) }
        return nil
    }

    func string(_ key: String) -> String? {
        data[key] as? String
    }

    func bool(_ key: String) -> Bool? {
        if let value = data[key] as? Bool { return value }
        if let value = data[key] as? Int { return value != 0 }
        return nil
    }
}

/// 服务端实时事件名（实机确认来自 server/src 各路由的 realtime.sendToUser[s] 调用）。
enum RealtimeEvent {
    static let ready = "ready"
    static let messageNew = "message.new"
    static let messageUpdated = "message.updated"
    static let messageRecalled = "message.recalled"
    static let messageRead = "message.read"
    static let messagePinned = "message.pinned"
    static let messageUnpinned = "message.unpinned"
    static let messageMention = "message.mention"
    static let noticeNew = "notice.new"
    static let friendRequest = "friend.request"
    static let friendAccepted = "friend.accepted"
    static let userUpdated = "user.updated"
    static let walletChanged = "wallet.changed"
    static let momentLike = "moment.like"
    static let momentComment = "moment.comment"
    static let momentNotification = "moment.notification"
}
