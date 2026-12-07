import Foundation

enum ApiError: LocalizedError {
    case unauthorized
    case server(code: String, message: String)
    case network
    case decoding

    var errorDescription: String? { message }

    var message: String {
        switch self {
        case .unauthorized:
            return "登录已过期，请重新登录"
        case .server(_, let message):
            return message
        case .network:
            return "网络异常，请稍后重试"
        case .decoding:
            return "数据解析失败"
        }
    }

    var code: String? {
        switch self {
        case .unauthorized: return "UNAUTHORIZED"
        case .server(let code, _): return code
        case .network: return "NETWORK"
        case .decoding: return "DECODING"
        }
    }
}

private struct ApiErrorBody: Decodable {
    var code: String
    var message: String
}

private struct ErrorEnvelope: Decodable {
    var ok: Bool?
    var error: ApiErrorBody?
}

private struct Envelope<T: Decodable>: Decodable {
    var ok: Bool
    var data: T?
    var error: ApiErrorBody?
}

/// 客服会话接口既可能返回 {conversation}，也可能直接返回会话对象。
private struct SupportConversationResponse: Decodable {
    var conversation: Conversation

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let direct = try? container.decode(Conversation.self) {
            conversation = direct
            return
        }
        conversation = try container.decode(ConversationWrapper.self).conversation
    }
}

private struct ConversationWrapper: Decodable {
    var conversation: Conversation
}

private struct RechargeOrdersResponse: Decodable {
    var orders: [RechargeOrder]?
    var items: [RechargeOrder]?

    var all: [RechargeOrder] { orders ?? items ?? [] }
}

private struct RechargeOrderResponse: Decodable {
    var order: RechargeOrder?
}

/// 群资料预览（GET /groups/:id/preview）：非成员可访问，用于扫码/申请页展示封禁与人数上限状态。
struct GroupPreviewResponse: Decodable {
    struct GroupInfo: Decodable {
        var id: Int
        var name: String
        var avatar: String?
        var prettyId: String?
        var groupNo: String?
        var groupType: String?
        var memberLimit: Int?
        var memberCount: Int?
        var description: String? = nil
        var joinApproval: Bool? = nil

        var descriptionText: String {
            (description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var joinApprovalRequired: Bool { joinApproval ?? true }
    }

    var group: GroupInfo
    var banned: Bool?
    var banReason: String?
    var ownerVipExpired: Bool?
    var memberLimitExceeded: Bool?
    var effectiveMemberLimit: Int?
    var memberCount: Int?

    var isBanned: Bool { banned ?? false }
    var isMemberLimitExceeded: Bool { memberLimitExceeded ?? false }
    var isOwnerVipExpired: Bool { ownerVipExpired ?? false }

    var banReasonText: String {
        let value = (banReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "违反平台规范" : value
    }

    var resolvedMemberCount: Int { memberCount ?? group.memberCount ?? 0 }

    var resolvedMemberLimit: Int {
        if let effectiveMemberLimit, effectiveMemberLimit > 0 { return effectiveMemberLimit }
        return group.memberLimit ?? 0
    }

    var memberLimitText: String {
        let count = resolvedMemberCount
        let limit = resolvedMemberLimit
        return limit > 0 ? "群成员 \(count)/\(limit) 人" : "群成员 \(count) 人"
    }

    /// 转成群资料页使用的摘要，复用现有 GroupPreviewView。
    func asGroupSummary(isMember: Bool) -> GroupSummary {
        GroupSummary(
            id: group.id,
            name: group.name,
            prettyId: group.prettyId,
            memberCount: resolvedMemberCount,
            isMember: isMember,
            requestPending: nil,
            avatar: group.avatar,
            groupType: group.groupType,
            memberLimit: resolvedMemberLimit > 0 ? resolvedMemberLimit : nil,
            groupNo: group.groupNo,
            description: group.description,
            joinApproval: group.joinApproval
        )
    }
}

final class APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let uploadSession: URLSession
    private let uploadBoundaryPrefix = "OrangeChatBoundary"

    /// JSONDecoder 非线程安全：每个并发请求各自建一个（成本远低于一次 JSON 解析）。
    private func makeDecoder() -> JSONDecoder { JSONDecoder() }

    private let refreshLock = NSLock()
    private var refreshFlight: (id: UUID, token: String, task: Task<Bool, Error>)?

    private init() {
        // 启动路径只构造 URLSession，不发起任何请求。
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 90
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)

        let uploadConfiguration = URLSessionConfiguration.default
        uploadConfiguration.timeoutIntervalForRequest = 120
        uploadConfiguration.timeoutIntervalForResource = 300
        uploadConfiguration.requestCachePolicy = .reloadIgnoringLocalCacheData
        uploadConfiguration.waitsForConnectivity = false
        uploadSession = URLSession(configuration: uploadConfiguration)
    }

    // MARK: - 基础请求

    func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        try await request(path, method: "GET", query: query, body: nil)
    }

    func post<T: Decodable>(_ path: String, body: [String: Any]? = nil) async throws -> T {
        try await request(path, method: "POST", query: [:], body: body)
    }

    func patch<T: Decodable>(_ path: String, body: [String: Any]? = nil) async throws -> T {
        try await request(path, method: "PATCH", query: [:], body: body)
    }

    func put<T: Decodable>(_ path: String, body: [String: Any]? = nil) async throws -> T {
        try await request(path, method: "PUT", query: [:], body: body)
    }

    func delete<T: Decodable>(
        _ path: String,
        query: [String: String] = [:],
        body: [String: Any]? = nil
    ) async throws -> T {
        try await request(path, method: "DELETE", query: query, body: body)
    }

    private func request<T: Decodable>(
        _ path: String,
        method: String,
        query: [String: String],
        body: [String: Any]?,
        allowRefresh: Bool = true
    ) async throws -> T {
        let decoder = makeDecoder()
        // 记录请求发出时的会话身份：回包时用于识别切号前发出的旧请求。
        let requestToken = SessionStore.shared.token
        let requestUserId = SessionStore.shared.activeUserId
        var urlRequest = URLRequest(url: Endpoints.apiURL(path, query: query))
        urlRequest.httpMethod = method
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = requestToken, !token.isEmpty {
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            do {
                urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
            } catch {
                throw ApiError.network
            }
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch {
            throw ApiError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw ApiError.network
        }

        if http.statusCode == 401 {
            let serverError = (try? decoder.decode(ErrorEnvelope.self, from: data))?.error
            if path.hasPrefix("/auth/login") || path.hasPrefix("/auth/register") {
                if let serverError {
                    throw ApiError.server(code: serverError.code, message: serverError.message)
                }
                throw ApiError.server(code: "INVALID_CREDENTIALS", message: "账号或密码错误")
            }
            if path.hasPrefix("/auth/refresh") {
                throw ApiError.unauthorized            }
            // 切号后旧请求的 401 不能刷新/登出新账号。
            guard SessionStore.shared.activeUserId == requestUserId,
                  SessionStore.shared.token == requestToken else {
                throw ApiError.unauthorized
            }
            if let serverError, serverError.code == "ACCOUNT_BANNED" {
                await MainActor.run {
                    AppState.shared.handleAccountBanned(reason: serverError.message, token: requestToken)
                }
                throw ApiError.server(code: serverError.code, message: serverError.message)
            }
            if allowRefresh, let requestToken, !requestToken.isEmpty {
                do {
                    if try await refreshTokenOnce(token: requestToken) {
                        guard SessionStore.shared.activeUserId == requestUserId,
                              SessionStore.shared.token != nil else {
                            throw ApiError.unauthorized
                        }
                        return try await request(
                            path,
                            method: method,
                            query: query,
                            body: body,
                            allowRefresh: false
                        )
                    }
                } catch let error as ApiError {
                    // 刷新时网络/服务异常不得清 token，仅真正 401 才退出登录。
                    if case .network = error { throw error }
                    if case .server = error { throw error }
                    throw error
                } catch {
                    throw ApiError.network
                }
            }
            // 只有服务端明确判定会话无效才清登录态；网关/代理返回的裸 401 不清 token。
            guard isSessionLoss(code: serverError?.code) else {
                throw ApiError.server(
                    code: serverError?.code ?? "HTTP_401",
                    message: serverError?.message ?? "登录状态校验失败，请稍后重试"
                )
            }
            await MainActor.run {
                AppState.shared.handleUnauthorized(token: requestToken)
            }
            if let serverError {
                throw ApiError.server(code: serverError.code, message: serverError.message)
            }
            throw ApiError.unauthorized
        }

        if !(200...299).contains(http.statusCode) {
            if let envelope = try? decoder.decode(ErrorEnvelope.self, from: data),
               let serverError = envelope.error {
                if serverError.code == "ACCOUNT_BANNED" {
                    await MainActor.run {
                        AppState.shared.handleAccountBanned(reason: serverError.message, token: requestToken)
                    }
                }
                throw ApiError.server(code: serverError.code, message: serverError.message)
            }
            throw ApiError.server(code: "HTTP_\(http.statusCode)", message: "请求失败（\(http.statusCode)）")
        }

        if let envelope = try? decoder.decode(Envelope<T>.self, from: data) {
            if envelope.ok, let value = envelope.data {
                return value
            }
            if !envelope.ok {
                if let serverError = envelope.error {
                    if serverError.code == "UNAUTHORIZED" {
                        await MainActor.run {
                            AppState.shared.handleUnauthorized(token: requestToken)
                        }
                        throw ApiError.unauthorized
                    }
                    if serverError.code == "ACCOUNT_BANNED" {
                        await MainActor.run {
                            AppState.shared.handleAccountBanned(reason: serverError.message, token: requestToken)
                        }
                    }
                    throw ApiError.server(code: serverError.code, message: serverError.message)
                }
                throw ApiError.server(code: "UNKNOWN", message: "请求失败")
            }
        }

        if let direct = try? decoder.decode(T.self, from: data) {
            return direct
        }
        throw ApiError.decoding
    }

    private func isSessionLoss(code: String?) -> Bool {
        guard let code else { return false }
        return ["UNAUTHORIZED", "ACCOUNT_DELETED", "INVALID_TOKEN", "TOKEN_EXPIRED"].contains(code)
    }

    // MARK: - 登录态刷新

    /// 401 时先调用一次 /auth/refresh；同一 token 的并发请求共享同一个刷新任务。
    func refreshTokenOnce() async throws -> Bool {
        guard let token = SessionStore.shared.token, !token.isEmpty else { return false }
        return try await refreshTokenOnce(token: token)
    }

    /// 只允许用请求发出时的 token 刷新，避免旧账号请求借新账号 token 复活。
    func refreshTokenOnce(token: String) async throws -> Bool {
        // 单飞：飞行中的 Task 自己持有 self，外层 await 不会造成循环引用。
        let (id, task) = refreshFlightIfNeeded(token: token)
        defer { clearRefreshFlight(id: id) }
        return try await task.value
    }

    /// 单飞：同一 token 的并发 401 只发一次 /auth/refresh；换 token 后另开一个飞行任务。
    /// 加锁区内只创建 Task、不 await，不会阻塞调用线程。
    private func refreshFlightIfNeeded(token: String) -> (id: UUID, task: Task<Bool, Error>) {
        refreshLock.lock()
        defer { refreshLock.unlock() }
        if let existing = refreshFlight, existing.token == token {
            return (existing.id, existing.task)
        }
        let id = UUID()
        let task = Task<Bool, Error> { [weak self] in
            guard let self else { return false }
            return try await self.performRefresh(token: token)
        }
        refreshFlight = (id: id, token: token, task: task)
        return (id, task)
    }

    private func clearRefreshFlight(id: UUID) {
        refreshLock.lock()
        if refreshFlight?.id == id {
            refreshFlight = nil
        }
        refreshLock.unlock()
    }

    private func performRefresh(token: String) async throws -> Bool {
        guard !token.isEmpty else { return false }
        let decoder = makeDecoder()
        var urlRequest = URLRequest(url: Endpoints.apiURL("/auth/refresh"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch {
            throw ApiError.network
        }
        guard let http = response as? HTTPURLResponse else {
            throw ApiError.network
        }
        if http.statusCode == 401 {
            let serverError = (try? decoder.decode(ErrorEnvelope.self, from: data))?.error
            if let serverError,
               serverError.code == "ACCOUNT_BANNED" {
                await MainActor.run {
                    AppState.shared.handleAccountBanned(reason: serverError.message, token: token)
                }
                throw ApiError.server(code: serverError.code, message: serverError.message)
            }
            guard isSessionLoss(code: serverError?.code) else {
                throw ApiError.server(
                    code: serverError?.code ?? "HTTP_401",
                    message: serverError?.message ?? "登录状态校验失败，请稍后重试"
                )
            }
            await MainActor.run {
                AppState.shared.handleUnauthorized(token: token)
            }
            return false
        }
        if !(200...299).contains(http.statusCode) {
            if let serverError = (try? decoder.decode(ErrorEnvelope.self, from: data))?.error {
                if serverError.code == "ACCOUNT_BANNED" {
                    await MainActor.run {
                        AppState.shared.handleAccountBanned(reason: serverError.message, token: token)
                    }
                }
                throw ApiError.server(code: serverError.code, message: serverError.message)
            }
            throw ApiError.server(code: "HTTP_\(http.statusCode)", message: "请求失败（\(http.statusCode)）")
        }

        let auth: AuthResponse?
        if let envelope = try? decoder.decode(Envelope<AuthResponse>.self, from: data),
           let value = envelope.data {
            auth = value
        } else {
            auth = try? decoder.decode(AuthResponse.self, from: data)
        }
        guard let auth else { throw ApiError.decoding }

        // 刷新期间已切号：丢弃旧账号的刷新结果，不覆盖当前 token/用户。
        guard SessionStore.shared.isCurrent(token: token) else { return false }
        SessionStore.shared.save(token: auth.token, user: auth.user)
        await MainActor.run {
            guard AppState.shared.me?.id == nil || AppState.shared.me?.id == auth.user.id else { return }
            AppState.shared.applyUser(auth.user)
            AppState.shared.restartRealtime()
            NotificationCenter.default.post(name: .ocTokenRefreshed, object: nil)
        }
        return true
    }

    // MARK: - 1.1 接口

    func fetchPublicConfig() async throws -> PublicConfig {
        try await get("/config/public")
    }

    // MARK: - 联系人分组

    func fetchContactGroups() async throws -> [ContactGroup] {
        let response: ContactGroupListResponse = try await get("/contact-groups")
        return response.groups
    }

    func createContactGroup(name: String) async throws -> ContactGroup {
        let response: ContactGroupResponse = try await post(
            "/contact-groups",
            body: ["name": name]
        )
        return response.group
    }

    func renameContactGroup(id: Int, name: String) async throws -> ContactGroup {
        let response: ContactGroupResponse = try await patch(
            "/contact-groups/\(id)",
            body: ["name": name]
        )
        return response.group
    }

    func deleteContactGroup(id: Int) async throws {
        let _: EmptyResponse = try await delete("/contact-groups/\(id)")
    }

    func setContactGroupMembers(id: Int, userIds: [Int]) async throws -> ContactGroup {
        let response: ContactGroupResponse = try await put(
            "/contact-groups/\(id)/members",
            body: ["userIds": userIds]
        )
        return response.group
    }

    /// 封禁申诉：无记录时服务端可能返回 404 / 空 data，统一按 nil 处理。
    func fetchBanAppeal() async throws -> BanAppeal? {
        do {
            let response: BanAppealResponse = try await get("/me/appeal")
            return response.appeal
        } catch let error as ApiError {
            if case .server(let code, _) = error, code == "NOT_FOUND" {
                return nil
            }
            if case .decoding = error {
                return nil
            }
            throw error
        }
    }

    @discardableResult
    func submitBanAppeal(reason: String) async throws -> BanAppeal? {
        let response: BanAppealResponse = try await post("/me/appeal", body: ["reason": reason])
        return response.appeal
    }

    /// 联系在线客服：服务端创建/复用客服会话，非好友由后端放行。
    func openSupportConversation() async throws -> Conversation {
        let response: SupportConversationResponse = try await post("/support/conversation")
        return response.conversation
    }

    func requestEmailCode(email: String) async throws -> EmailCodeResponse {
        try await post("/auth/email-code", body: ["email": email])
    }

    /// 邮箱验证码重置密码：成功后服务端递增 token_version，旧登录态全部失效。
    func resetPassword(
        email: String,
        emailCode: String,
        newPassword: String
    ) async throws -> EmptyResponse {
        try await post(
            "/auth/reset-password",
            body: [
                "email": email,
                "emailCode": emailCode,
                "newPassword": newPassword
            ]
        )
    }

    func fetchWallet() async throws -> WalletResponse {
        try await get("/wallet")
    }

    /// GET /wallet/transactions：账单服务端分页；limit 上限 50，offset 从 0 起。
    func fetchWalletTransactions(offset: Int = 0, limit: Int = 10) async throws -> WalletTransactionsPage {
        try await get(
            "/wallet/transactions",
            query: [
                "offset": "\(max(0, offset))",
                "limit": "\(min(50, max(1, limit)))"
            ]
        )
    }

    func fetchRechargeOptions() async throws -> RechargeOptions {
        try await get(Endpoints.rechargeOptions)
    }

    func createRecharge(channel: String, amountFen: Int) async throws -> RechargeCreateResult {
        try await post(
            Endpoints.recharge,
            body: ["channel": channel, "amountFen": amountFen]
        )
    }

    func fetchRechargeOrders(limit: Int = 20) async throws -> [RechargeOrder] {
        let response: RechargeOrdersResponse = try await get(
            Endpoints.rechargeOrders,
            query: ["limit": "\(max(1, min(100, limit)))"]
        )
        return response.all
    }

    func fetchRechargeOrder(id: Int) async throws -> RechargeOrder {
        let response: RechargeOrderResponse = try await get(Endpoints.rechargeOrder(id))
        guard let order = response.order else { throw ApiError.decoding }
        return order
    }

    /// 提现入口按 publicConfig.walletWithdrawEnabled 开关；提交后服务端审核打款。
    /// 服务端强制校验支付密码（与红包/转账同一标准），不传必被拒；
    /// 同时必填收款人真实姓名与收款账号，服务端会按规则校验。
    func submitWithdrawal(
        amount: Int,
        method: String,
        qrUrl: String,
        accountName: String,
        accountNo: String,
        paymentPassword: String
    ) async throws -> WithdrawalResult {
        try await post(
            "/wallet/withdraw",
            body: [
                "amount": amount,
                "method": method,
                "qrUrl": qrUrl,
                "accountName": accountName,
                "accountNo": accountNo,
                "paymentPassword": paymentPassword
            ]
        )
    }

    // MARK: - 版本更新

    /// 免登录版本接口：仅用于首页提示，失败由调用方静默处理。
    func fetchAppVersion() async throws -> AppVersion {
        try await get("/app/version")
    }

    /// 免登录健康检查（GET /health）：只关心服务端是否可达，不走登录态与错误弹窗逻辑。
    func healthCheck() async -> Bool {
        var request = URLRequest(url: Endpoints.apiURL("health"))
        request.httpMethod = "GET"
        request.timeoutInterval = 6
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return (200..<400).contains(http.statusCode)
        } catch {
            return false
        }
    }

    // MARK: - 自定义表情包

    func fetchStickers() async throws -> [Sticker] {
        let response: StickerListResponse = try await get("/stickers")
        return response.stickers
    }

    @discardableResult
    func addSticker(url: String, width: Int? = nil, height: Int? = nil) async throws -> Sticker? {
        var body: [String: Any] = ["url": url]
        if let width, width > 0 { body["width"] = width }
        if let height, height > 0 { body["height"] = height }
        let response: StickerWrapper = try await post("/stickers", body: body)
        return response.sticker
    }

    func deleteSticker(id: Int) async throws -> EmptyResponse {
        try await delete("/stickers/\(id)")
    }

    func fetchWithdrawals() async throws -> [WithdrawalRecord] {
        let response: WithdrawalListResponse = try await get("/wallet/withdrawals")
        return response.all
    }

    func submitFeedback(content: String, images: [String]) async throws -> FeedbackItem? {
        let response: FeedbackSubmitResponse = try await post(
            "/feedback",
            body: ["content": content, "images": images]
        )
        return response.feedback
    }

    /// 我的反馈列表：优先 /feedback，旧服务端未实现时回退 /feedback/mine。
    func fetchMyFeedback() async throws -> [FeedbackItem] {
        do {
            let response: FeedbackListResponse = try await get("/feedback")
            return response.all
        } catch let error as ApiError {
            guard isMissingRoute(error) else { throw error }
            let response: FeedbackListResponse = try await get("/feedback/mine")
            return response.all
        }
    }

    private func isMissingRoute(_ error: ApiError) -> Bool {
        if case .server(let code, _) = error {
            return code == "NOT_FOUND" || code.hasPrefix("HTTP_404") || code.hasPrefix("HTTP_405")
        }
        return false
    }

    func fetchPrivacy() async throws -> PrivacySettings {
        try await get("/me/privacy")
    }

    func updatePrivacy(_ body: [String: Any]) async throws -> PrivacySettings {
        try await patch("/me/privacy", body: body)
    }

    func fetchShop(targetType: String = "user") async throws -> ShopResponse {
        try await get("/shop", query: ["targetType": targetType])
    }

    func buyPrettyId(
        _ orangeId: String,
        targetType: String = "user",
        groupId: Int? = nil,
        paymentPassword: String
    ) async throws -> PurchaseResponse {
        var body: [String: Any] = [
            "orangeId": orangeId,
            "targetType": targetType,
            "paymentPassword": paymentPassword
        ]
        if targetType == "group", let groupId {
            body["groupId"] = groupId
        }
        return try await post("/shop/pretty-id", body: body)
    }

    func fetchMyGroups() async throws -> MyGroupsResponse {
        try await get("/groups/mine")
    }

    func buyVip(level: Int, paymentPassword: String) async throws -> PurchaseResponse {
        try await post("/shop/vip", body: ["level": level, "paymentPassword": paymentPassword])
    }

    func fetchPins(conversationId: Int) async throws -> PinListResponse {
        try await get("/conversations/\(conversationId)/pins")
    }

    /// 搜索结果点进聊天时，会话可能尚未在本地列表中（如刚被邀请进群）。
    func fetchConversation(id: Int) async throws -> ConversationDetailResponse {
        try await get("/conversations/\(id)")
    }

    func markAllConversationsRead() async throws -> EmptyResponse {
        try await post("/conversations/read-all")
    }

    func muteGroupMember(groupId: Int, userId: Int, durationMinutes: Int) async throws -> GroupMemberResponse {
        try await post(
            "/groups/\(groupId)/members/\(userId)/mute",
            body: ["durationMinutes": durationMinutes]
        )
    }

    /// 修改群昵称：传空字符串表示清空，恢复显示用户昵称。
    func updateGroupNickname(
        groupId: Int,
        userId: Int,
        groupNickname: String
    ) async throws -> GroupMemberResponse {
        do {
            return try await patch(
                "/groups/\(groupId)/members/\(userId)/nickname",
                body: ["groupNickname": groupNickname]
            )
        } catch let error as ApiError {
            // 老服务端可能只返回操作结果：回退到群详情拿最新成员。
            guard case .decoding = error else { throw error }
            let detail: GroupDetailResponse = try await get("/groups/\(groupId)")
            guard let member = detail.members.first(where: { $0.user.id == userId }) else {
                throw ApiError.decoding
            }
            return GroupMemberResponse(member: member)
        }
    }

    func setGroupAdmin(groupId: Int, userId: Int, isAdmin: Bool) async throws -> GroupMemberResponse {
        try await post(
            "/groups/\(groupId)/members/\(userId)/admin",
            body: ["isAdmin": isAdmin]
        )
    }

    func removeGroupMember(groupId: Int, userId: Int) async throws -> EmptyResponse {
        try await delete("/groups/\(groupId)/members/\(userId)")
    }

    func fetchGroupBlacklist(groupId: Int) async throws -> GroupBlacklistResponse {
        try await get(Endpoints.groupBlacklist(groupId: groupId))
    }

    /// 拉黑并移出群聊：服务端按群主/管理员权限校验，reason 用于黑名单列表展示。
    func blacklistGroupMember(
        groupId: Int,
        userId: Int,
        reason: String? = nil
    ) async throws -> EmptyResponse {
        var body: [String: Any] = ["userId": userId]
        if let reason, !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["reason"] = reason
        }
        return try await post(Endpoints.groupBlacklist(groupId: groupId), body: body)
    }

    /// 移出群黑名单：不恢复成员身份，对方可重新申请加入。
    /// 服务端标准路由为 /blacklist/:userId，同时兼容以 query 传 userId 的实现。
    func unblacklistGroupMember(groupId: Int, userId: Int) async throws -> EmptyResponse {
        let path = Endpoints.groupBlacklist(groupId: groupId)
        do {
            return try await delete("\(path)/\(userId)")
        } catch let error as ApiError {
            guard error.code == "NOT_FOUND" || error.code == "ROUTE_NOT_FOUND" else { throw error }
            return try await delete(path, query: ["userId": "\(userId)"])
        }
    }

    func lookup(_ q: String) async throws -> LookupResponse {
        try await get("/lookup", query: ["q": q])
    }

    func searchGroups(_ q: String) async throws -> GroupSearchResponse {
        try await get("/groups/search", query: ["q": q])
    }

    func createGroup(_ body: [String: Any]) async throws -> GroupCreateResponse {
        try await post("/groups", body: body)
    }

    func applyGroupJoin(groupId: Int, message: String?) async throws -> EmptyResponse {
        try await post(
            "/groups/\(groupId)/join-requests",
            body: ["message": message ?? ""]
        )
    }

    /// 直接加入群聊：仅当群关闭「进群验证」时服务端才会成功；
    /// 需要审核时返回 403 GROUP_APPROVAL_REQUIRED，由调用方回退到申请流程。
    func joinGroup(groupId: Int) async throws -> JoinGroupResponse {
        try await post("/groups/\(groupId)/join")
    }

    func fetchGroupJoinRequests(groupId: Int) async throws -> GroupJoinRequestsResponse {
        try await get("/groups/\(groupId)/join-requests")
    }

    func handleGroupJoinRequest(groupId: Int, requestId: Int, approve: Bool) async throws -> EmptyResponse {
        try await post(
            "/groups/\(groupId)/join-requests/\(requestId)/\(approve ? "approve" : "reject")"
        )
    }

    func sendMessage(
        conversationId: Int,
        type: String,
        content: String = "",
        mediaUrl: String = "",
        duration: Int = 0,
        clientId: String,
        replyToMessageId: Int? = nil
    ) async throws -> MessageResponse {
        var body: [String: Any] = [
            "type": type,
            "clientId": clientId
        ]
        if !content.isEmpty {
            body["content"] = content
        }
        if !mediaUrl.isEmpty {
            body["mediaUrl"] = mediaUrl
        }
        if duration > 0 {
            body["duration"] = duration
        }
        if let replyToMessageId, replyToMessageId > 0 {
            body["replyToMessageId"] = replyToMessageId
        }
        return try await post("/conversations/\(conversationId)/messages", body: body)
    }

    func recallMessage(id: Int) async throws -> MessageResponse {
        try await post("/messages/\(id)/recall")
    }

    func deleteMessage(id: Int) async throws -> EmptyResponse {
        try await delete("/messages/\(id)")
    }

    func pinMessage(id: Int) async throws -> EmptyResponse {
        try await post("/messages/\(id)/pin")
    }

    func unpinMessage(id: Int) async throws -> EmptyResponse {
        try await delete("/messages/\(id)/pin")
    }

    func favoriteMessage(id: Int) async throws -> EmptyResponse {
        try await post("/messages/\(id)/favorite")
    }

    func fetchFavorites(before: Int? = nil, limit: Int = 30) async throws -> FavoritesResponse {
        var query = ["limit": "\(limit)"]
        if let before {
            query["before"] = "\(before)"
        }
        return try await get("/favorites", query: query)
    }

    func unfavorite(messageId: Int) async throws -> EmptyResponse {
        try await delete("/favorites/\(messageId)")
    }

    func reportMessage(id: Int, reason: String) async throws -> EmptyResponse {
        try await post("/messages/\(id)/report", body: ["reason": reason])
    }

    // MARK: - 全局聊天记录搜索（1.8）

    /// 全局聊天记录搜索：q 必填，limit 1..50，before 传上一页最后一条 message.id。
    /// 传 conversationId 时仅搜索该会话。
    func searchMessages(
        q: String,
        limit: Int = 30,
        before: Int? = nil,
        conversationId: Int? = nil
    ) async throws -> MessageSearchPage {
        var query = ["q": q, "limit": "\(limit)"]
        if let before {
            query["before"] = "\(before)"
        }
        if let conversationId, conversationId > 0 {
            query["conversationId"] = "\(conversationId)"
        }
        return try await get("/messages/search", query: query)
    }

    // MARK: - 1.6 红包 / 转账 / 礼物

    func sendRedPacket(
        conversationId: Int,
        kind: String,
        amount: Int,
        count: Int,
        targetUserId: Int? = nil,
        greeting: String? = nil,
        scope: String? = nil,
        paymentPassword: String,
        clientId: String? = nil
    ) async throws -> RedPacketSendResponse {
        var body: [String: Any] = [
            "kind": kind,
            "amount": amount,
            "count": count,
            "paymentPassword": paymentPassword
        ]
        if let targetUserId, targetUserId > 0 {
            body["targetUserId"] = targetUserId
        }
        let scopeText = scope?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !scopeText.isEmpty {
            body["scope"] = scopeText
        }
        let greetingText = greeting?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !greetingText.isEmpty {
            body["greeting"] = greetingText
        }
        addClientId(clientId, to: &body)
        return try await post("/conversations/\(conversationId)/red-packets", body: body)
    }

    func fetchRedPacket(id: Int) async throws -> RedPacketDetailResponse {
        try await get("/red-packets/\(id)")
    }

    func claimRedPacket(id: Int) async throws -> RedPacketClaimResponse {
        try await post("/red-packets/\(id)/claim")
    }

    func sendTransfer(
        conversationId: Int,
        amount: Int,
        note: String? = nil,
        paymentPassword: String,
        clientId: String? = nil
    ) async throws -> TransferSendResponse {
        var body: [String: Any] = [
            "amount": amount,
            "paymentPassword": paymentPassword
        ]
        let noteText = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !noteText.isEmpty {
            body["note"] = noteText
        }
        addClientId(clientId, to: &body)
        return try await post("/conversations/\(conversationId)/transfers", body: body)
    }

    func fetchTransfer(id: Int) async throws -> TransferDetailResponse {
        try await get(Endpoints.transfer(id))
    }

    func acceptTransfer(id: Int) async throws -> TransferAcceptResponse {
        try await post(Endpoints.transferAccept(id))
    }

    /// 发送人或收款人均可在 pending 状态退回转账。
    func refundTransfer(id: Int) async throws -> TransferAcceptResponse {
        try await post(Endpoints.transferRefund(id))
    }

    func fetchGiftCatalog() async throws -> GiftCatalogResponse {
        try await get("/gifts/catalog")
    }

    func sendGift(
        conversationId: Int,
        receiverId: Int,
        giftType: String,
        prettyId: Int? = nil,
        vipLevel: Int? = nil,
        paymentPassword: String,
        clientId: String? = nil
    ) async throws -> GiftSendResponse {
        var body: [String: Any] = [
            "receiverId": receiverId,
            "giftType": giftType,
            "paymentPassword": paymentPassword
        ]
        if let prettyId, prettyId > 0 {
            body["prettyId"] = prettyId
        }
        if let vipLevel, vipLevel > 0 {
            body["vipLevel"] = vipLevel
        }
        addClientId(clientId, to: &body)
        return try await post("/conversations/\(conversationId)/gifts", body: body)
    }

    // MARK: - 1.6 群资料 / 群名片 / 拉黑 / 朋友圈通知

    func fetchGroupDetail(groupId: Int) async throws -> GroupDetailResponse {
        try await get("/groups/\(groupId)")
    }

    /// 群资料预览：服务端不要求成员身份，供扫码/申请页展示封禁与人数上限状态。
    func fetchGroupPreview(groupId: Int) async throws -> GroupPreviewResponse {
        try await get("/groups/\(groupId)/preview")
    }

    func fetchGroupMentionCandidates(groupId: Int) async throws -> GroupMentionCandidatesResponse {
        try await get(Endpoints.groupMentionCandidates(groupId: groupId))
    }

    /// 仅传需要修改的字段；服务端根据需要修改的字段校验群主/管理员权限。
    func updateGroup(
        groupId: Int,
        name: String? = nil,
        avatar: String? = nil,
        description: String? = nil,
        notice: String? = nil,
        noticeImages: [String]? = nil,
        searchable: Bool? = nil,
        allMuted: Bool? = nil,
        hideMembers: Bool? = nil,
        joinApproval: Bool? = nil
    ) async throws -> GroupResponse {
        var body: [String: Any] = [:]
        if let name { body["name"] = name }
        if let avatar { body["avatar"] = avatar }
        if let description { body["description"] = description }
        if let notice { body["notice"] = notice }
        if let noticeImages { body["noticeImages"] = noticeImages }
        if let searchable { body["searchable"] = searchable }
        if let allMuted { body["allMuted"] = allMuted }
        if let hideMembers { body["hideMembers"] = hideMembers }
        if let joinApproval { body["joinApproval"] = joinApproval }
        return try await patch("/groups/\(groupId)", body: body)
    }

    /// 群主转让：仅现任群主可调用，成功后原群主变为普通成员。
    func transferGroupOwner(groupId: Int, userId: Int) async throws -> EmptyResponse {
        try await post("/groups/\(groupId)/transfer", body: ["userId": userId])
    }

    /// 群主升级群聊：成功后返回更新后的群对象，升级信息需重新拉取群详情。
    func upgradeGroup(groupId: Int) async throws -> GroupResponse {
        try await post("/groups/\(groupId)/upgrade")
    }

    func shareGroup(
        groupId: Int,
        userIds: [Int],
        clientId: String? = nil
    ) async throws -> GroupShareResponse {
        var body: [String: Any] = ["userIds": userIds]
        addClientId(clientId, to: &body)
        return try await post("/groups/\(groupId)/share", body: body)
    }

    /// 举报群聊 / 用户：菜单入口使用，服务端接单后按平台流程处理。
    func reportGroup(groupId: Int, reason: String) async throws -> EmptyResponse {
        try await post("/groups/\(groupId)/report", body: ["reason": reason])
    }

    func reportUser(userId: Int, reason: String) async throws -> EmptyResponse {
        try await post("/users/\(userId)/report", body: ["reason": reason])
    }

    /// 1.9 好友名片分享：把 peerId 的名片以 user_card 卡片发到与 userIds 的单聊。
    func shareUser(
        userId: Int,
        userIds: [Int],
        clientId: String? = nil
    ) async throws -> GroupShareResponse {
        var body: [String: Any] = ["userIds": userIds]
        addClientId(clientId, to: &body)
        return try await post("/users/\(userId)/share", body: body)
    }

    func fetchBlockedUsers() async throws -> BlockedUsersResponse {
        try await get("/users/blocked")
    }

    func blockUser(userId: Int) async throws -> EmptyResponse {
        try await post("/users/\(userId)/block")
    }

    func unblockUser(userId: Int) async throws -> EmptyResponse {
        try await delete("/users/\(userId)/block")
    }

    func fetchUserMoments(userId: Int, limit: Int = 6, before: Int? = nil) async throws -> MomentsPage {
        var query = ["limit": "\(min(50, max(1, limit)))"]
        if let before, before > 0 {
            query["before"] = "\(before)"
        }
        return try await get("/users/\(userId)/moments", query: query)
    }

    func fetchMomentNotifications(before: Int? = nil, limit: Int = 20) async throws -> MomentNotificationsPage {
        var query = ["limit": "\(min(50, max(1, limit)))"]
        if let before, before > 0 {
            query["before"] = "\(before)"
        }
        return try await get("/moments/notifications", query: query)
    }

    func markMomentNotificationsRead(ids: [Int]? = nil) async throws -> MomentNotificationsReadResponse {
        if let ids, !ids.isEmpty {
            return try await post("/moments/notifications/read", body: ["ids": ids])
        }
        return try await post("/moments/notifications/read")
    }

    func updateConversationSettings(
        id: Int,
        pinned: Bool? = nil,
        muted: Bool? = nil
    ) async throws -> EmptyResponse {
        var body: [String: Any] = [:]
        if let pinned { body["pinned"] = pinned }
        if let muted { body["muted"] = muted }
        return try await patch("/conversations/\(id)", body: body)
    }

    private func addClientId(_ clientId: String?, to body: inout [String: Any]) {
        guard let clientId else { return }
        let value = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        body["clientId"] = value
    }

    // MARK: - 账号与安全

    func updateEmail(_ email: String, code: String?) async throws -> AccountUpdateResponse {
        var body: [String: Any] = ["email": email]
        if let code, !code.isEmpty {
            body["code"] = code
        }
        return try await post("/me/email", body: body)
    }

    func changePassword(oldPassword: String, newPassword: String) async throws -> EmptyResponse {
        try await post(
            "/me/password",
            body: ["oldPassword": oldPassword, "newPassword": newPassword]
        )
    }

    /// 账号注销：服务端校验登录密码后软删账号并失效所有 token。
    func deleteAccount(password: String) async throws -> EmptyResponse {
        try await delete("/me", body: ["password": password])
    }

    func updatePaymentPassword(
        oldPassword: String?,
        newPassword: String
    ) async throws -> AccountUpdateResponse {
        var body: [String: Any] = ["newPassword": newPassword]
        if let oldPassword, !oldPassword.isEmpty {
            body["oldPassword"] = oldPassword
        }
        return try await post("/me/payment-password", body: body)
    }

    // MARK: - 邀请好友

    /// GET /invite/summary：邀请码、邀请链接、邀请统计与阶梯奖励。
    func fetchInviteSummary() async throws -> InviteSummary {
        try await get("/invite/summary")
    }

    /// GET /invite/records：被邀请人列表，按邀请 id 倒序，用 id 作 before 游标。
    func fetchInviteRecords(before: Int? = nil, limit: Int = 30) async throws -> InviteRecordPage {
        var query = ["limit": "\(min(100, max(1, limit)))"]
        if let before, before > 0 {
            query["before"] = "\(before)"
        }
        return try await get("/invite/records", query: query)
    }

    // MARK: - 通话信令

    func startCall(peerId: Int, kind: String) async throws -> CallResponse {
        try await post("/calls", body: ["peerId": peerId, "kind": kind])
    }

    func acceptCall(id: Int) async throws -> CallResponse {
        try await post("/calls/\(id)/accept")
    }

    func rejectCall(id: Int) async throws -> CallResponse {
        try await post("/calls/\(id)/reject")
    }

    func endCall(id: Int) async throws -> CallResponse {
        try await post("/calls/\(id)/end")
    }

    func pendingCalls() async throws -> PendingCallsResponse {
        try await get("/calls/pending")
    }

    /// 发起群通话：服务端返回 meeting（kind=call）/ message / sfu，结构同群会议。
    func startGroupCall(groupId: Int, kind: String) async throws -> GroupMeetingStartResponse {
        try await post(Endpoints.groupCall(groupId: groupId), body: ["kind": kind])
    }

    func joinGroupCall(groupId: Int) async throws -> GroupMeetingJoinResponse {
        // 服务端 GET /groups/:id/meeting 返回群内当前 live 会话（会议或通话）。
        try await joinGroupMeeting(groupId: groupId)
    }

    func endGroupCall(groupId: Int) async throws -> EmptyResponse {
        try await post(Endpoints.groupCallEnd(groupId: groupId))
    }

    // MARK: - 群会议

    func startGroupMeeting(groupId: Int, title: String) async throws -> GroupMeetingStartResponse {
        try await post(
            Endpoints.groupMeeting(groupId: groupId),
            body: ["title": title]
        )
    }

    func joinGroupMeeting(groupId: Int) async throws -> GroupMeetingJoinResponse {
        try await get(Endpoints.groupMeeting(groupId: groupId))
    }

    func endGroupMeeting(groupId: Int) async throws -> EmptyResponse {
        try await post(Endpoints.groupMeetingEnd(groupId: groupId))
    }

    func groupMeetingComments(groupId: Int) async throws -> GroupMeetingCommentsResponse {
        try await get(Endpoints.groupMeetingComments(groupId: groupId))
    }

    func sendGroupMeetingComment(groupId: Int, text: String) async throws -> EmptyResponse {
        try await post(
            Endpoints.groupMeetingComments(groupId: groupId),
            body: ["text": text]
        )
    }

    /// 主持人或群主/管理员禁言 / 解除禁言会议成员。
    func muteMeetingMember(groupId: Int, userId: Int, muted: Bool) async throws -> EmptyResponse {
        try await post(
            Endpoints.groupMeetingMute(groupId: groupId),
            body: ["userId": userId, "muted": muted]
        )
    }

    /// 主持人或群主/管理员把成员移出会议。
    func kickMeetingMember(groupId: Int, userId: Int) async throws -> EmptyResponse {
        try await post(
            Endpoints.groupMeetingKick(groupId: groupId),
            body: ["userId": userId]
        )
    }

    // MARK: - 上传

    /// 视频统一按 video/mp4 上传，服务端会按文件头纠正实际容器格式。
    func uploadVideo(data: Data, clientId: String) async throws -> String {
        try await upload(
            data: data,
            filename: "video-\(clientId).mp4",
            mimeType: "video/mp4"
        )
    }

    func upload(
        data: Data,
        filename: String,
        mimeType: String,
        allowRefresh: Bool = true
    ) async throws -> String {
        let fileData = data
        let decoder = makeDecoder()
        let requestToken = SessionStore.shared.token
        let requestUserId = SessionStore.shared.activeUserId
        let boundary = "\(uploadBoundaryPrefix)-\(UUID().uuidString)"
        var body = Data()
        func append(_ text: String) {
            body.append(Data(text.utf8))
        }

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(fileData)
        append("\r\n--\(boundary)--\r\n")

        var urlRequest = URLRequest(url: Endpoints.apiURL("/upload"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = requestToken, !token.isEmpty {
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        urlRequest.httpBody = body
        urlRequest.timeoutInterval = 120

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await uploadSession.data(for: urlRequest)
        } catch {
            throw ApiError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw ApiError.network
        }

        if http.statusCode == 401 {
            guard SessionStore.shared.activeUserId == requestUserId,
                  SessionStore.shared.token == requestToken else {
                throw ApiError.unauthorized
            }
            let uploadAuthError = (try? decoder.decode(ErrorEnvelope.self, from: data))?.error
            if let uploadAuthError,
               uploadAuthError.code == "ACCOUNT_BANNED" {
                await MainActor.run {
                    AppState.shared.handleAccountBanned(reason: uploadAuthError.message, token: requestToken)
                }
                throw ApiError.server(code: uploadAuthError.code, message: uploadAuthError.message)
            }
            if allowRefresh, let requestToken, !requestToken.isEmpty {
                do {
                    if try await refreshTokenOnce(token: requestToken) {
                        guard SessionStore.shared.activeUserId == requestUserId else {
                            throw ApiError.unauthorized
                        }
                        return try await upload(
                            data: fileData,
                            filename: filename,
                            mimeType: mimeType,
                            allowRefresh: false
                        )
                    }
                } catch let error as ApiError {
                    if case .network = error { throw error }
                    if case .server = error { throw error }
                    throw error
                } catch {
                    throw ApiError.network
                }
            }
            guard isSessionLoss(code: uploadAuthError?.code) else {
                throw ApiError.server(
                    code: uploadAuthError?.code ?? "HTTP_401",
                    message: uploadAuthError?.message ?? "登录状态校验失败，请稍后重试"
                )
            }
            await MainActor.run {
                AppState.shared.handleUnauthorized(token: requestToken)
            }
            throw ApiError.unauthorized
        }

        if !(200...299).contains(http.statusCode) {
            if let envelope = try? decoder.decode(ErrorEnvelope.self, from: data),
               let serverError = envelope.error {
                if serverError.code == "ACCOUNT_BANNED" {
                    await MainActor.run {
                        AppState.shared.handleAccountBanned(reason: serverError.message, token: requestToken)
                    }
                }
                throw ApiError.server(code: serverError.code, message: serverError.message)
            }
            throw ApiError.server(code: "HTTP_\(http.statusCode)", message: "上传失败（\(http.statusCode)）")
        }

        if let envelope = try? decoder.decode(Envelope<UploadResponse>.self, from: data),
           let upload = envelope.data {
            return upload.url
        }
        if let upload = try? decoder.decode(UploadResponse.self, from: data) {
            return upload.url
        }
        throw ApiError.decoding
    }

    /// 上传图片并返回服务端 URL；带尺寸的图片消息由调用方写入 content JSON 的 width/height。
    func uploadImage(data: Data, clientId: String) async throws -> String {
        try await upload(
            data: data,
            filename: "image-\(clientId).jpg",
            mimeType: "image/jpeg"
        )
    }

    /// 表情上传：原样上传原始字节，GIF 保留动画；服务端按文件头纠正 mime。
    func uploadSticker(data: Data, fileExtension: String) async throws -> String {
        let ext = fileExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mime: String
        switch ext {
        case "gif": mime = "image/gif"
        case "png": mime = "image/png"
        case "webp": mime = "image/webp"
        default: mime = "image/jpeg"
        }
        return try await upload(
            data: data,
            filename: "sticker-\(UUID().uuidString).\(ext.isEmpty ? "jpg" : ext)",
            mimeType: mime
        )
    }
}
