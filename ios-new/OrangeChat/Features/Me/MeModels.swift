import Foundation

// MARK: - 黑名单

/// GET /users/blocked：{ blocked: [publicUser] }。
struct BlockedUsersResponse: Decodable {
    var blocked: [User] = []

    private enum CodingKeys: String, CodingKey { case blocked }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        blocked = ((try? container.decodeIfPresent([User].self, forKey: .blocked)) ?? nil) ?? []
    }
}

// MARK: - 隐私设置

/// GET/PATCH /me/privacy 的响应体。字段全部可缺省，旧服务端也不会解码失败。
struct PrivacySettings: Decodable {
    var blockFriendRequests: Bool?
    var friendAddMode: String?
    var friendQuestion: String?
    var hasFriendAnswer: Bool?
    var friendChannels: FriendChannels?
    var showOnlineStatus: Bool?
    var momentVisibility: String?

    init() {
        friendChannels = FriendChannels()
    }

    private enum CodingKeys: String, CodingKey {
        case blockFriendRequests, friendAddMode, friendQuestion, hasFriendAnswer
        case friendChannels, showOnlineStatus, momentVisibility
    }

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            friendChannels = FriendChannels()
            return
        }
        blockFriendRequests = (try? container.decodeIfPresent(Bool.self, forKey: .blockFriendRequests))
        friendAddMode = (try? container.decodeIfPresent(String.self, forKey: .friendAddMode))
        friendQuestion = (try? container.decodeIfPresent(String.self, forKey: .friendQuestion))
        hasFriendAnswer = (try? container.decodeIfPresent(Bool.self, forKey: .hasFriendAnswer))
        friendChannels = ((try? container.decodeIfPresent(FriendChannels.self, forKey: .friendChannels)) ?? nil)
            ?? FriendChannels()
        showOnlineStatus = (try? container.decodeIfPresent(Bool.self, forKey: .showOnlineStatus))
        momentVisibility = (try? container.decodeIfPresent(String.self, forKey: .momentVisibility))
    }
}

struct FriendChannels: Codable, Hashable {
    var group: Bool?
    var qr: Bool?
    var card: Bool?

    init() {}

    private enum CodingKeys: String, CodingKey { case group, qr, card }

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        group = (try? container.decodeIfPresent(Bool.self, forKey: .group))
        qr = (try? container.decodeIfPresent(Bool.self, forKey: .qr))
        card = (try? container.decodeIfPresent(Bool.self, forKey: .card))
    }

    func value(for key: String, fallback: Bool = true) -> Bool {
        switch key {
        case "group": return group ?? fallback
        case "qr": return qr ?? fallback
        case "card": return card ?? fallback
        default: return fallback
        }
    }
}

// MARK: - 意见反馈

/// GET /feedback 与 POST /feedback 的反馈项。
struct FeedbackItem: Decodable, Identifiable {
    var id: Int = 0
    var content: String = ""
    var images: [String] = []
    var status: String = ""
    var adminReply: String = ""
    var createdAt: Int64 = 0
    var handledAt: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case id, content, images, status, adminReply, createdAt, handledAt
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = ((try? container.decodeIfPresent(Int.self, forKey: .id)) ?? nil) ?? 0
        content = ((try? container.decodeIfPresent(String.self, forKey: .content)) ?? nil) ?? ""
        images = ((try? container.decodeIfPresent([String].self, forKey: .images)) ?? nil) ?? []
        status = ((try? container.decodeIfPresent(String.self, forKey: .status)) ?? nil) ?? ""
        adminReply = ((try? container.decodeIfPresent(String.self, forKey: .adminReply)) ?? nil) ?? ""
        createdAt = ((try? container.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? nil) ?? 0
        handledAt = ((try? container.decodeIfPresent(Int64.self, forKey: .handledAt)) ?? nil) ?? 0
    }

    var statusKey: String {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var statusTitle: String {
        switch statusKey {
        case "pending": return "待处理"
        case "processing": return "处理中"
        case "replied", "handled", "resolved", "answered", "done": return "已回复"
        case "closed", "rejected": return "已关闭"
        default: return statusKey.isEmpty ? "待处理" : status
        }
    }

    var replyText: String {
        adminReply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasReply: Bool { !replyText.isEmpty }
}

struct FeedbackListResponse: Decodable {
    var feedback: [FeedbackItem] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case feedback, hasMore }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        feedback = ((try? container.decodeIfPresent([FeedbackItem].self, forKey: .feedback)) ?? nil) ?? []
        hasMore = ((try? container.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? nil) ?? false
    }
}

struct FeedbackCreateResponse: Decodable {
    var feedback: FeedbackItem?

    private enum CodingKeys: String, CodingKey { case feedback }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        feedback = (try? container.decodeIfPresent(FeedbackItem.self, forKey: .feedback))
    }
}

// MARK: - 邀请

struct InviteRewardTier: Decodable, Identifiable {
    var id: Int = 0
    var threshold: Int = 0
    var rewardType: String = ""
    var vipLevel: Int = 0
    var vipDays: Int = 0
    var prettyNumber: String = ""
    var enabled: Bool = false
    var granted: Bool = false
    var progressText: String = ""

    private enum CodingKeys: String, CodingKey {
        case id, threshold, rewardType, vipLevel, vipDays, prettyNumber
        case enabled, granted, progressText
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = ((try? container.decodeIfPresent(Int.self, forKey: .id)) ?? nil) ?? 0
        threshold = ((try? container.decodeIfPresent(Int.self, forKey: .threshold)) ?? nil) ?? 0
        rewardType = ((try? container.decodeIfPresent(String.self, forKey: .rewardType)) ?? nil) ?? ""
        vipLevel = ((try? container.decodeIfPresent(Int.self, forKey: .vipLevel)) ?? nil) ?? 0
        vipDays = ((try? container.decodeIfPresent(Int.self, forKey: .vipDays)) ?? nil) ?? 0
        prettyNumber = ((try? container.decodeIfPresent(String.self, forKey: .prettyNumber)) ?? nil) ?? ""
        enabled = ((try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? false
        granted = ((try? container.decodeIfPresent(Bool.self, forKey: .granted)) ?? nil) ?? false
        progressText = ((try? container.decodeIfPresent(String.self, forKey: .progressText)) ?? nil) ?? ""
    }

    var isVip: Bool {
        rewardType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "vip"
    }

    var rewardText: String {
        if isVip {
            let level = vipLevel > 0 ? "V\(vipLevel) " : ""
            return "\(level)会员 \(vipDays) 天"
        }
        let number = prettyNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        return "靓号 \(number.isEmpty ? "—" : number)"
    }
}

struct InviteSummary: Decodable {
    var code: String = ""
    var link: String = ""
    var verifiedCount: Int = 0
    var pendingCount: Int = 0
    var totalRewardGranted: Int = 0
    var rewards: [InviteRewardTier] = []

    private enum CodingKeys: String, CodingKey {
        case code, link, verifiedCount, pendingCount, totalRewardGranted, rewards
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        code = ((try? container.decodeIfPresent(String.self, forKey: .code)) ?? nil) ?? ""
        link = ((try? container.decodeIfPresent(String.self, forKey: .link)) ?? nil) ?? ""
        verifiedCount = ((try? container.decodeIfPresent(Int.self, forKey: .verifiedCount)) ?? nil) ?? 0
        pendingCount = ((try? container.decodeIfPresent(Int.self, forKey: .pendingCount)) ?? nil) ?? 0
        totalRewardGranted = ((try? container.decodeIfPresent(Int.self, forKey: .totalRewardGranted)) ?? nil) ?? 0
        rewards = ((try? container.decodeIfPresent([InviteRewardTier].self, forKey: .rewards)) ?? nil) ?? []
    }

    var totalCount: Int { verifiedCount + pendingCount }
}

struct InviteUser: Decodable, Identifiable {
    var id: Int = 0
    var nickname: String = ""
    var avatar: String = ""

    private enum CodingKeys: String, CodingKey { case id, nickname, avatar }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = ((try? container.decodeIfPresent(Int.self, forKey: .id)) ?? nil) ?? 0
        nickname = ((try? container.decodeIfPresent(String.self, forKey: .nickname)) ?? nil) ?? ""
        avatar = ((try? container.decodeIfPresent(String.self, forKey: .avatar)) ?? nil) ?? ""
    }

    var displayName: String {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }
}

struct InviteRecord: Decodable, Identifiable {
    var id: Int = 0
    var user: InviteUser = InviteUser()
    var createdAt: Int64 = 0
    var verified: Bool = false

    private enum CodingKeys: String, CodingKey { case id, user, createdAt, verified }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = ((try? container.decodeIfPresent(Int.self, forKey: .id)) ?? nil) ?? 0
        user = ((try? container.decodeIfPresent(InviteUser.self, forKey: .user)) ?? nil) ?? InviteUser()
        createdAt = ((try? container.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? nil) ?? 0
        verified = ((try? container.decodeIfPresent(Bool.self, forKey: .verified)) ?? nil) ?? false
    }
}

struct InviteRecordsResponse: Decodable {
    var records: [InviteRecord] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case records, hasMore }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        records = ((try? container.decodeIfPresent([InviteRecord].self, forKey: .records)) ?? nil) ?? []
        hasMore = ((try? container.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? nil) ?? false
    }
}

// MARK: - 靓号商城

struct ShopResponse: Decodable {
    var coins: Int = 0
    var prettyCategories: [PrettyCategory] = []
    var prettyIds: [PrettyIdOffer] = []
    var targetType: String = "user"

    private enum CodingKeys: String, CodingKey {
        case coins, prettyCategories, prettyIds, targetType
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        coins = ((try? container.decodeIfPresent(Int.self, forKey: .coins)) ?? nil) ?? 0
        prettyCategories =
            ((try? container.decodeIfPresent([PrettyCategory].self, forKey: .prettyCategories)) ?? nil) ?? []
        prettyIds = ((try? container.decodeIfPresent([PrettyIdOffer].self, forKey: .prettyIds)) ?? nil) ?? []
        targetType = ((try? container.decodeIfPresent(String.self, forKey: .targetType)) ?? nil) ?? "user"
    }
}

struct PrettyPurchaseResponse: Decodable {
    var user: User?
    var group: Group?
    var coins: Int = 0

    private enum CodingKeys: String, CodingKey { case user, group, coins }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        user = (try? container.decodeIfPresent(User.self, forKey: .user))
        group = (try? container.decodeIfPresent(Group.self, forKey: .group))
        coins = ((try? container.decodeIfPresent(Int.self, forKey: .coins)) ?? nil) ?? 0
    }
}

// MARK: - 充值

/// GET /wallet/recharge/orders 与 GET /wallet/recharge/:id。
struct RechargeOrder: Decodable, Identifiable {
    var id: Int = 0
    var channel: String = ""
    var coins: Int = 0
    var amountFen: Int = 0
    var usdtAmount: String = ""
    var status: String = ""
    var outTradeNo: String = ""
    var tradeNo: String = ""
    var payUrl: String = ""
    var qrCode: String = ""
    var txid: String = ""
    var createdAt: Int64 = 0
    var paidAt: Int64 = 0
    var expiresAt: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case id, channel, coins, amountFen, usdtAmount, status, outTradeNo
        case tradeNo, payUrl, qrCode, txid, createdAt, paidAt, expiresAt
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = ((try? container.decodeIfPresent(Int.self, forKey: .id)) ?? nil) ?? 0
        channel = ((try? container.decodeIfPresent(String.self, forKey: .channel)) ?? nil) ?? ""
        coins = ((try? container.decodeIfPresent(Int.self, forKey: .coins)) ?? nil) ?? 0
        amountFen = ((try? container.decodeIfPresent(Int.self, forKey: .amountFen)) ?? nil) ?? 0
        usdtAmount = ((try? container.decodeIfPresent(String.self, forKey: .usdtAmount)) ?? nil) ?? ""
        status = ((try? container.decodeIfPresent(String.self, forKey: .status)) ?? nil) ?? ""
        outTradeNo = ((try? container.decodeIfPresent(String.self, forKey: .outTradeNo)) ?? nil) ?? ""
        tradeNo = ((try? container.decodeIfPresent(String.self, forKey: .tradeNo)) ?? nil) ?? ""
        payUrl = ((try? container.decodeIfPresent(String.self, forKey: .payUrl)) ?? nil) ?? ""
        qrCode = ((try? container.decodeIfPresent(String.self, forKey: .qrCode)) ?? nil) ?? ""
        txid = ((try? container.decodeIfPresent(String.self, forKey: .txid)) ?? nil) ?? ""
        createdAt = ((try? container.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? nil) ?? 0
        paidAt = ((try? container.decodeIfPresent(Int64.self, forKey: .paidAt)) ?? nil) ?? 0
        expiresAt = ((try? container.decodeIfPresent(Int64.self, forKey: .expiresAt)) ?? nil) ?? 0
    }

    var isPaid: Bool {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "paid" || paidAt > 0
    }

    var isClosed: Bool {
        let key = status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["failed", "expired", "cancelled", "canceled", "closed"].contains(key)
    }

    var isPending: Bool { !isPaid && !isClosed }

    var statusTitle: String {
        if isPaid { return "已到账" }
        switch status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "expired": return "已过期"
        case "failed": return "支付失败"
        case "cancelled", "canceled": return "已取消"
        case "closed": return "已关闭"
        case "pending", "": return "待支付"
        default: return status
        }
    }
}

struct RechargeOrdersResponse: Decodable {
    var orders: [RechargeOrder] = []

    private enum CodingKeys: String, CodingKey { case orders }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        orders = ((try? container.decodeIfPresent([RechargeOrder].self, forKey: .orders)) ?? nil) ?? []
    }
}

struct RechargeOrderResponse: Decodable {
    var order: RechargeOrder = RechargeOrder()

    private enum CodingKeys: String, CodingKey { case order }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        order = ((try? container.decodeIfPresent(RechargeOrder.self, forKey: .order)) ?? nil) ?? RechargeOrder()
    }
}

struct RechargeCreateResult: Decodable {
    var order: RechargeOrder = RechargeOrder()
    var payUrl: String = ""
    var qrCode: String = ""
    var usdtAddress: String = ""
    var usdtAmount: String = ""

    private enum CodingKeys: String, CodingKey {
        case order, payUrl, qrCode, usdtAddress, usdtAmount
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        order = ((try? container.decodeIfPresent(RechargeOrder.self, forKey: .order)) ?? nil) ?? RechargeOrder()
        payUrl = ((try? container.decodeIfPresent(String.self, forKey: .payUrl)) ?? nil) ?? ""
        qrCode = ((try? container.decodeIfPresent(String.self, forKey: .qrCode)) ?? nil) ?? ""
        usdtAddress = ((try? container.decodeIfPresent(String.self, forKey: .usdtAddress)) ?? nil) ?? ""
        usdtAmount = ((try? container.decodeIfPresent(String.self, forKey: .usdtAmount)) ?? nil) ?? ""
    }

    var effectiveUSDTAmount: String {
        let value = usdtAmount.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return order.usdtAmount
    }
}

struct PaymentPasswordResponse: Decodable {
    var hasPaymentPassword: Bool?

    private enum CodingKeys: String, CodingKey { case hasPaymentPassword }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        hasPaymentPassword = (try? container.decodeIfPresent(Bool.self, forKey: .hasPaymentPassword))
    }
}

// MARK: - 钱包提现记录

/// GET /wallet/withdrawals 的单条记录（字段对齐 Android `WithdrawRecord`）。
struct WithdrawRecord: Decodable, Identifiable {
    var id: Int = 0
    var amount: Int = 0
    var method: String = ""
    var status: String = ""
    var remark: String = ""
    var accountName: String = ""
    var accountNo: String = ""
    var createdAt: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case id, amount, method, status, remark, accountName, accountNo, createdAt
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        amount = (try? c.decodeIfPresent(Int.self, forKey: .amount)) ?? 0
        method = (try? c.decodeIfPresent(String.self, forKey: .method)) ?? ""
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        remark = (try? c.decodeIfPresent(String.self, forKey: .remark)) ?? ""
        accountName = (try? c.decodeIfPresent(String.self, forKey: .accountName)) ?? ""
        accountNo = (try? c.decodeIfPresent(String.self, forKey: .accountNo)) ?? ""
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? 0
    }
}

/// 提现列表：服务端可能用 withdrawals / records / items / list 任一字段。
struct WithdrawListResponse: Decodable {
    var withdrawals: [WithdrawRecord] = []

    private enum CodingKeys: String, CodingKey {
        case withdrawals, records, items, list
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        let primary = (try? c.decodeIfPresent([WithdrawRecord].self, forKey: .withdrawals)) ?? []
        if !primary.isEmpty {
            withdrawals = primary
            return
        }
        let records = (try? c.decodeIfPresent([WithdrawRecord].self, forKey: .records)) ?? []
        let items = (try? c.decodeIfPresent([WithdrawRecord].self, forKey: .items)) ?? []
        let list = (try? c.decodeIfPresent([WithdrawRecord].self, forKey: .list)) ?? []
        withdrawals = !records.isEmpty ? records : (!items.isEmpty ? items : list)
    }
}
