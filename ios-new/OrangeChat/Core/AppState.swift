import Foundation
import SwiftUI

/// 全局状态：登录会话、会话列表、好友、通知、公共配置、toast。
///
/// 线程约定：类型整体 `@MainActor`，所有网络调用的结果都在主 actor 上落库；
/// 网络层本身是 `async`，不会阻塞主线程。
@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    // MARK: 账号

    @Published private(set) var me: User? = nil
    @Published private(set) var bootstrapping = true
    @Published var publicConfig: PublicConfig? = nil

    // MARK: 数据

    @Published var conversations: [Conversation] = []
    /// 当前停留的会话：用于抑制该会话的本地通知（人就在这一页不需要提醒）。
    @Published var activeConversationId: Int = 0
    @Published var friends: [Friend] = []
    @Published var incomingRequests: [FriendRequest] = []
    @Published var outgoingRequests: [FriendRequest] = []
    @Published var notices: [Notice] = []
    /// 通讯录三个入口的未读角标：新朋友 / 群通知 / 系统通知，由 /notices/categories 提供。
    @Published private(set) var noticeBadges = NoticeBadges()

    // MARK: 状态

    @Published var toast: String? = nil
    @Published var isOffline = false
    @Published var conversationLoading = false
    @Published var conversationError: String? = nil
    @Published var friendsError: String? = nil
    @Published var noticesError: String? = nil
    /// 「对方已读」游标：会话 id -> 最后一条已读消息 id。
    @Published var peerReads: [Int: Int64] = [:]
    /// 实时推送到达时更新，聊天页据此插入消息。
    @Published private(set) var latestMessage: Message? = nil
    @Published private(set) var realtimeConnected = false
    /// 会话被删除 / 解散时递增，供列表与详情页刷新。
    @Published private(set) var conversationRevision = 0
    /// 朋友圈互动未读数（对齐 Android `momentNotificationUnread`）。
    @Published private(set) var momentNotificationUnread = 0
    /// 朋友圈新动态红点（对齐 Android `momentDot`）。
    @Published private(set) var momentNewCount = 0

    private let api: APIClient
    private let realtime: RealtimeClient
    private var toastToken = UUID()
    private var sessionEpoch = 0
    private var configLoadedAt: Date?

    convenience init() {
        self.init(api: APIClient.shared, realtime: RealtimeClient.shared)
    }

    private init(api: APIClient, realtime: RealtimeClient) {
        self.api = api
        self.realtime = realtime
        realtime.onEvent = { [weak self] event in
            self?.handle(event)
        }
        realtime.onConnection = { [weak self] connected in
            guard let self else { return }
            self.realtimeConnected = connected
            self.isOffline = !connected && self.isLoggedIn
            if connected {
                NotificationCenter.default.post(name: .ocReconnected, object: nil)
            }
        }
        api.onUnauthorized = { [weak self] in
            self?.handleSessionExpired()
        }
    }

    // MARK: 派生状态

    var isLoggedIn: Bool { me != nil && SessionStore.shared.token != nil }

    var isBanned: Bool { me?.isBanned ?? false }

    var unreadTotal: Int {
        conversations.reduce(0) { $0 + $1.unread }
    }

    var pendingIncomingCount: Int {
        incomingRequests.filter { $0.isPending }.count
    }

    var unreadNoticeCount: Int {
        notices.filter { !$0.isRead }.count
    }

    var unreadGroupNotices: Int {
        noticeBadges.group
    }

    var unreadSystemNotices: Int {
        noticeBadges.system
    }

    var groupConversations: [Conversation] {
        conversations.filter { $0.isGroup }
    }

    /// 通讯录 Tab 角标 = 新朋友 + 群通知 + 系统通知（与 Android `contactsBadge` 一致）。
    var contactsBadge: Int { pendingIncomingCount + unreadGroupNotices + unreadSystemNotices }

    // MARK: 朋友圈角标

    /// 拉取互动消息未读数；失败保留旧值。
    func refreshMomentNotifications() async {
        guard isLoggedIn else { return }
        do {
            let page: MomentNotificationPage = try await api.get(
                Endpoints.Path.momentNotifications,
                query: ["limit": "1"]
            )
            momentNotificationUnread = max(0, page.unreadCount)
            if let first = page.notifications.first,
               !first.read,
               first.type == "like" || first.type == "comment" {
                momentNewCount = max(momentNewCount, 1)
            }
        } catch {
            return
        }
    }

    /// 进入朋友圈后清红点，并同步把互动消息标记已读。
    /// 只清本地「有新动态」小点；互动消息未读必须进互动消息页才标已读。
    /// 之前这里同时把服务端全部通知标已读，用户还没看就把红点清了。
    func clearMomentDot() {
        momentNewCount = 0
    }

    func vipName(for level: Int) -> String {
        publicConfig?.vipName(for: level) ?? "会员"
    }

    func friendRemark(for userId: Int) -> String? {
        friends.first(where: { $0.user.id == userId })?.remark
    }

    func conversation(id: Int) -> Conversation? {
        conversations.first(where: { $0.id == id })
    }

    // MARK: - 启动

    func bootstrap() async {
        // 启动路径只读本地：token + 快照，失败即回到登录页。
        guard SessionStore.shared.token != nil else {
            bootstrapping = false
            await loadPublicConfig()
            return
        }
        if me == nil {
            me = SessionStore.shared.cachedUser
        }
        if let user = me {
            CacheStore.shared.setNamespace("user-\(user.id)")
            loadCachedData()
            // 有本地会话时先进入主界面，再静默刷新，避免离线冷启动卡在启动页。
            bootstrapping = false
        }

        // 只有 refresh 明确 401 才清登录态；网络错误保留本地会话。
        await refreshSession()

        if SessionStore.shared.token != nil && !isBanned {
            await refreshMe()
            startRealtime()
            await refreshAll()
        }
        if SessionStore.shared.token == nil {
            clearSession()
        }
        await loadPublicConfig()
        bootstrapping = false
    }

    /// 用 /auth/refresh 校验 token；网络错误不登出。
    private func refreshSession() async {
        guard SessionStore.shared.token != nil, !isBanned else { return }
        let epoch = sessionEpoch
        do {
            let valid = try await api.refreshTokenOnce()
            guard epoch == sessionEpoch else { return }
            // 刷新失败不代表 token 一定无效（网络波动），只有本地已无 token 时才登出。
            if !valid && SessionStore.shared.token == nil {
                clearSession()
            }
        } catch {
            // 网络/服务端异常：保留本地 token，继续用缓存数据。
            return
        }
    }

    func loadPublicConfig(force: Bool = false) async {
        if !force, publicConfig != nil,
           let loaded = configLoadedAt, Date().timeIntervalSince(loaded) < 300 {
            return
        }
        do {
            let config: PublicConfig = try await api.fetchPublicConfig()
            publicConfig = config
            configLoadedAt = Date()
        } catch {
            // 公共配置失败不阻塞启动/注册，保留已加载配置。
        }
    }

    func refreshAll() async {
        await refreshConversations()
        await refreshFriends()
        await refreshRequests()
        await refreshNotices()
        await refreshNoticeBadges()
    }

    // MARK: - 账号操作

    func login(account: String, password: String) async throws {
        // 登录标识支持账号 / 邮箱 / 橘子号：只校验非空与长度，形态交给服务端判断。
        let identifier = account.trimmingCharacters(in: .whitespacesAndNewlines)
        if identifier.isEmpty {
            throw APIClientError.server(code: "INVALID_ACCOUNT", message: "请输入账号", status: 400)
        }
        if identifier.count > 254 {
            throw APIClientError.server(code: "INVALID_ACCOUNT", message: "账号过长", status: 400)
        }
        if password.isEmpty {
            throw APIClientError.server(code: "INVALID_PASSWORD", message: "请输入密码", status: 400)
        }
        let response: AuthResponse = try await api.login(account: identifier, password: password)
        apply(response: response)
        await refreshMe()
        if !isBanned {
            await refreshAll()
        }
    }

    func register(
        password: String,
        nickname: String,
        email: String? = nil,
        emailCode: String? = nil,
        inviteCode: String? = nil
    ) async throws {
        if let error = Validators.nickname(nickname) {
            throw APIClientError.server(code: "INVALID_NICKNAME", message: error, status: 400)
        }
        if let error = Validators.password(password) {
            throw APIClientError.server(code: "INVALID_PASSWORD", message: error, status: 400)
        }
        // 账号由服务端根据橘子号自动生成（与 Android 一致），注册时不传 account。
        var body: APIClient.JSONBody = [
            "password": password,
            "nickname": nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if let email, !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["email"] = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        if let emailCode, !emailCode.isEmpty {
            body["emailCode"] = emailCode
        }
        if let inviteCode {
            let value = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { body["inviteCode"] = value }
        }
        let response: AuthResponse = try await api.register(body)
        apply(response: response)
        await refreshMe()
        await refreshAll()
    }

    func logout(clearCache: Bool = true) async {
        let userId = me?.id ?? 0
        do {
            let _: EmptyResponse = try await api.send("POST", Endpoints.Path.logout)
        } catch {
            // 服务端 logout 只作审计；本地登出不受影响。
        }
        if clearCache, userId > 0 {
            CacheStore.shared.setNamespace("user-\(userId)")
            CacheStore.shared.clearNamespace()
        }
        clearSession()
    }

    func refreshMe() async {
        guard SessionStore.shared.token != nil else { return }
        let epoch = sessionEpoch
        do {
            let user = try await api.fetchMe()
            guard epoch == sessionEpoch else { return }
            applyUser(user)
        } catch let error as APIClientError {
            guard epoch == sessionEpoch else { return }
            if error.isUnauthorized { return }
            if error.code == "ACCOUNT_BANNED" {
                markBanned(reason: error.message)
                return
            }
            if me == nil { showToast(error.message) }
        } catch {
            guard epoch == sessionEpoch else { return }
            if me == nil { showToast("网络异常，请稍后重试") }
        }
    }

    private func apply(response: AuthResponse) {
        realtime.stop()
        sessionEpoch += 1
        SessionStore.shared.save(token: response.token, user: response.user)
        resetInMemory()
        me = response.user
        CacheStore.shared.setNamespace("user-\(response.user.id)")
        loadCachedData()
        bootstrapping = false
        if response.user.isBanned {
            realtime.stop()
        } else {
            startRealtime()
        }
    }

    func applyUser(_ user: User) {
        var merged = user
        // /me 之外的部分接口只回 publicUser：保留本地已有的自用字段，避免界面闪成 0。
        if merged.coins == nil { merged.coins = me?.coins }
        if merged.account == nil { merged.account = me?.account }
        if merged.hasPaymentPassword == nil { merged.hasPaymentPassword = me?.hasPaymentPassword }
        if merged.email == nil { merged.email = me?.email }
        me = merged
        SessionStore.shared.update(user: merged)
    }

    private func markBanned(reason: String) {
        guard var user = me else { return }
        user.status = "banned"
        if !reason.isEmpty { user.banReason = reason }
        me = user
        SessionStore.shared.update(user: user)
        realtime.stop()
        bootstrapping = false
    }

    private func handleSessionExpired() {
        guard SessionStore.shared.token != nil || me != nil else { return }
        clearSession()
        NotificationCenter.default.post(name: .ocSessionExpired, object: nil)
    }

    /// 切换账号前的内存清理：把上一个账号的用户与列表清空。
    /// 必须在 applyUser 之前调用，否则 applyUser 会用旧 me 补缺失字段（钱包/支付密码串号）。
    func prepareAccountSwitch() {
        sessionEpoch += 1
        me = nil
        conversations = []
        friends = []
        incomingRequests = []
        outgoingRequests = []
        notices = []
        peerReads = [:]
        latestMessage = nil
        activeConversationId = 0
    }

    private func clearSession() {
        realtime.stop()
        sessionEpoch += 1
        SessionStore.shared.clear()
        resetInMemory()
        bootstrapping = false
    }

    private func resetInMemory() {
        me = nil
        conversations = []
        friends = []
        incomingRequests = []
        outgoingRequests = []
        notices = []
        noticeBadges = NoticeBadges()
        peerReads = [:]
        latestMessage = nil
        conversationError = nil
        friendsError = nil
        noticesError = nil
        isOffline = false
        realtimeConnected = false
        // 通话属于上一个账号的一次性状态：不清会把来电/通话页带到下一个账号。
        Task { await CallCenter.shared.reset() }
        CacheStore.shared.setNamespace("guest")
    }

    func updateCoins(_ coins: Int) {
        guard var user = me else { return }
        user.coins = max(0, coins)
        me = user
        SessionStore.shared.update(user: user)
    }

    // MARK: - 会话

    func refreshConversations(showLoading: Bool = false) async {
        guard SessionStore.shared.token != nil else { return }
        if showLoading { conversationLoading = true }
        defer { conversationLoading = false }
        do {
            let page: ConversationListResponse = try await api.get(Endpoints.Path.conversations)
            conversationError = nil
            applyConversations(page.conversations)
            saveConversations()
        } catch let error as APIClientError {
            if error.isUnauthorized { return }
            conversationError = error.message
        } catch {
            conversationError = "网络异常，请稍后重试"
        }
    }

    /// 本地已读：不请求网络，界面立即清角标。
    func markConversationRead(_ conversationId: Int) {
        guard let index = conversations.firstIndex(where: { $0.id == conversationId }) else { return }
        conversations[index].unreadCount = 0
        conversations[index].mentionedCount = 0
        conversations[index].atMe = false
    }

    /// 通知服务端已读（进入会话 / 收到消息时调用）。失败静默：下次打开会再同步。
    func markConversationReadRemote(_ conversationId: Int, lastMessageId: Int64) async {
        guard lastMessageId > 0 else { return }
        markConversationRead(conversationId)
        do {
            let body: APIClient.JSONBody = ["lastMessageId": Int(lastMessageId)]
            let _: EmptyResponse = try await api.post(Endpoints.Path.read(conversationId), body: body)
        } catch {
            // 静默：未读数下次拉取会话列表时会校正。
        }
    }

    /// 全部已读；返回是否成功（调用方据此决定提示，与 Android 的成功/失败 snackbar 一致）。
    @discardableResult
    func markAllConversationsRead() async -> Bool {
        do {
            let _: EmptyResponse = try await api.post(Endpoints.Path.readAll)
            for index in conversations.indices {
                conversations[index].unreadCount = 0
                conversations[index].mentionedCount = 0
                conversations[index].atMe = false
            }
            saveConversations()
            return true
        } catch let error as APIClientError {
            showToast(error.message)
        } catch {
            showToast("网络异常，请稍后重试")
        }
        return false
    }

    func upsertConversation(_ conversation: Conversation) {
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[index] = conversation
        } else {
            conversations.insert(conversation, at: 0)
        }
        sortConversations()
    }

    func removeConversation(id: Int) {
        conversations.removeAll { $0.id == id }
        conversationRevision += 1
        NotificationCenter.default.post(name: .ocConversationRemoved, object: nil, userInfo: ["conversationId": id])
    }

    /// 打开或创建单聊；返回会话。
    func openDirectConversation(userId: Int) async throws -> Conversation {
        let body: APIClient.JSONBody = ["userId": userId]
        let response: ConversationResponse = try await api.post(Endpoints.Path.directConversation, body: body)
        upsertConversation(response.conversation)
        return response.conversation
    }

    func loadMessages(
        conversationId: Int,
        before: Int64? = nil,
        limit: Int = 30
    ) async throws -> MessagePage {
        var query: [String: String] = ["limit": "\(limit)"]
        if let before, before > 0 { query["before"] = "\(before)" }
        let page: MessagePage = try await api.get(Endpoints.Path.messages(conversationId), query: query)
        // 服务端按 id 倒序返回；界面统一用时间正序。
        var result = page
        result.messages = page.messages.sorted { $0.id < $1.id }
        return result
    }

    // MARK: - 发送

    /// 发送消息：服务端返回消息后写入列表；失败抛错由调用方提示。
    /// - clientId 用于幂等重放：重试同一条消息不会重复落库。
    @discardableResult
    func sendMessage(
        conversationId: Int,
        type: String,
        content: String,
        mediaUrl: String = "",
        duration: Int = 0,
        replyToMessageId: Int? = nil,
        clientId: String = UUID().uuidString
    ) async throws -> Message {
        let body = SendMessageBody(
            type: type,
            content: content,
            mediaUrl: mediaUrl,
            duration: duration,
            clientId: clientId,
            replyToMessageId: replyToMessageId
        )
        let response: MessageResponse = try await api.post(
            Endpoints.Path.messages(conversationId),
            body: AnyEncodable(body)
        )
        applySentMessage(response.message, conversationId: conversationId)
        return response.message
    }

    /// 文本消息的便捷入口。
    @discardableResult
    func sendMessage(conversationId: Int, text: String, replyToMessageId: Int? = nil) async throws -> Message {
        try await sendMessage(
            conversationId: conversationId,
            type: "text",
            content: text,
            replyToMessageId: replyToMessageId
        )
    }

    private func applySentMessage(_ message: Message, conversationId: Int) {
        if let index = conversations.firstIndex(where: { $0.id == conversationId }) {
            var conversation = conversations[index]
            var last = conversation.lastMessage ?? LastMessage()
            last.type = message.type
            last.content = message.content
            last.senderId = message.senderId
            last.senderName = "我"
            last.recalled = message.recalled
            last.createdAt = message.createdAt
            conversation.lastMessage = last
            conversation.updatedAt = max(conversation.updatedAt ?? 0, message.createdAt)
            conversations[index] = conversation
            sortConversations()
            saveConversations()
        }
        NotificationCenter.default.post(
            name: .ocNewMessage,
            object: nil,
            userInfo: ["conversationId": conversationId, "message": message]
        )
    }

    // MARK: - 好友 / 通知

    func refreshFriends() async {
        guard SessionStore.shared.token != nil else { return }
        do {
            let response: FriendListResponse = try await api.get(Endpoints.Path.friends)
            friends = response.friends
            friendsError = nil
            saveFriends()
        } catch let error as APIClientError {
            if error.isUnauthorized { return }
            friendsError = error.message
        } catch {
            friendsError = "网络异常，请稍后重试"
        }
    }

    func refreshRequests() async {
        guard SessionStore.shared.token != nil else { return }
        do {
            let response: FriendRequestsResponse = try await api.get(Endpoints.Path.friendRequests)
            incomingRequests = response.incoming
            outgoingRequests = response.outgoing
        } catch {
            // 申请列表失败不阻塞其它数据。
        }
    }

    func sendFriendRequest(to userId: Int, message: String, answer: String? = nil) async throws -> FriendRequest {
        var body: APIClient.JSONBody = ["toUserId": userId]
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { body["message"] = text }
        if let answer, !answer.isEmpty { body["answer"] = answer }
        let response: FriendRequestResponse = try await api.post(Endpoints.Path.friendRequests, body: body)
        outgoingRequests.insert(response.request, at: 0)
        return response.request
    }

    func acceptFriendRequest(_ request: FriendRequest) async throws {
        let response: FriendRequestResponse = try await api.post(Endpoints.Path.friendRequestAccept(request.id))
        replaceRequest(response.request)
        await refreshFriends()
        await refreshConversations()
        await refreshNoticeBadges()
    }

    func rejectFriendRequest(_ request: FriendRequest) async throws {
        let response: FriendRequestResponse = try await api.post(Endpoints.Path.friendRequestReject(request.id))
        replaceRequest(response.request)
        await refreshNoticeBadges()
    }

    private func replaceRequest(_ request: FriendRequest) {
        if let index = incomingRequests.firstIndex(where: { $0.id == request.id }) {
            incomingRequests[index] = request
        }
        if let index = outgoingRequests.firstIndex(where: { $0.id == request.id }) {
            outgoingRequests[index] = request
        }
    }

    func refreshNotices(scope: NoticeCategory? = nil) async {
        guard SessionStore.shared.token != nil else { return }
        do {
            var query: [String: String] = [:]
            if let scope {
                query["scope"] = scope.rawValue
                query["limit"] = "100"
            }
            let response: NoticeListResponse = try await api.get(
                Endpoints.Path.notices,
                query: query
            )
            if scope == nil {
                notices = response.notices
                saveNotices()
            } else {
                // 分类刷新只补齐该分类（老服务端不支持 scope 时返回全量，再本地过滤）。
                mergeNotices(response.notices)
            }
            noticesError = nil
            await refreshNoticeBadges()
        } catch let error as APIClientError {
            if error.isUnauthorized { return }
            noticesError = error.message
        } catch {
            noticesError = "网络异常，请稍后重试"
        }
    }

    /// 拉取三个入口的未读角标。失败时用本地通知兜底，不阻塞页面。
    func refreshNoticeBadges() async {
        guard SessionStore.shared.token != nil else { return }
        do {
            let response: NoticeCategoriesResponse = try await api.get(Endpoints.Path.noticeCategories)
            noticeBadges = NoticeBadges(
                friend: response.badges.friend,
                group: response.badges.group,
                system: response.badges.system,
                total: response.badges.total
            )
        } catch {
            // 老服务端没有 /notices/categories：按本地缓存的通知做同口径兜底。
            var badges = NoticeRouting.unreadBadges(notices)
            badges.friend = pendingIncomingCount
            noticeBadges = badges
        }
    }

    /// 把一批通知并入本地缓存（按 id 去重，新数据覆盖旧数据）。
    private func mergeNotices(_ items: [Notice]) {
        guard !items.isEmpty else { return }
        var indexById: [Int: Int] = [:]
        for (index, notice) in notices.enumerated() {
            indexById[notice.id] = index
        }
        for item in items {
            if let index = indexById[item.id] {
                notices[index] = item
            } else {
                notices.append(item)
                indexById[item.id] = notices.count - 1
            }
        }
        notices.sort { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
        saveNotices()
    }

    func markNoticeRead(_ notice: Notice) {
        guard let index = notices.firstIndex(where: { $0.id == notice.id }), !notices[index].isRead else { return }
        notices[index].read = true
        saveNotices()
        Task { [weak self] in
            guard let self else { return }
            defer { Task { await self.refreshNoticeBadges() } }
            do {
                let _: EmptyResponse = try await self.api.send("POST", Endpoints.Path.noticeRead(notice.id))
            } catch {
                // 静默：下次拉取通知时会校正已读状态。
            }
        }
    }

    /// 按分类批量已读：群通知页 / 系统通知页进入时用，不影响其他分类。
    func markNoticesRead(_ items: [Notice], category: NoticeCategory) {
        let unread = items.filter { !$0.isRead }
        guard !unread.isEmpty else { return }
        for notice in unread {
            if let index = notices.firstIndex(where: { $0.id == notice.id }) {
                notices[index].read = true
            }
        }
        saveNotices()
        Task { [weak self] in
            guard let self else { return }
            defer { Task { await self.refreshNoticeBadges() } }
            do {
                let _: EmptyResponse = try await self.api.post(
                    Endpoints.Path.noticesReadAll,
                    query: ["scope": category.rawValue]
                )
            } catch {
                // 静默：下次刷新会校正。
            }
        }
    }

    func markAllNoticesRead(scope: NoticeCategory? = nil) async {
        do {
            let path = Endpoints.Path.noticesReadAll
            let query: [String: String] = scope == nil ? [:] : ["scope": scope?.rawValue ?? "all"]
            let _: EmptyResponse = try await api.post(path, query: query)
            if let scope {
                for index in notices.indices where NoticeRouting.category(of: notices[index]) == scope {
                    notices[index].read = true
                }
            } else {
                for index in notices.indices { notices[index].read = true }
            }
            saveNotices()
            await refreshNoticeBadges()
        } catch let error as APIClientError {
            showToast(error.message)
        } catch {
            showToast("网络异常，请稍后重试")
        }
    }

    // MARK: - 提示

    func showToast(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        toast = value
        let token = UUID()
        toastToken = token
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard let self, self.toastToken == token else { return }
            self.toast = nil
        }
    }

    // MARK: - 实时

    private func startRealtime() {
        guard let token = SessionStore.shared.token, !token.isEmpty, !isBanned else {
            realtime.stop()
            return
        }
        realtime.start(token: token)
    }

    /// 回前台 / 切网后调用：重新拉起实时连接并补拉一次数据。
    func resume() async {
        guard SessionStore.shared.token != nil, !isBanned else { return }
        if !realtime.isConnected {
            restartRealtime()
        }
        await refreshConversations()
        // 回前台补齐通话状态：挂起期间可能来了新来电，也可能对方已挂断。
        await CallCenter.shared.refreshActive()
        await CallCenter.shared.refreshPending()
    }

    func restartRealtime() {
        realtime.stop()
        startRealtime()
    }

    private func handle(_ event: WSEvent) {
        guard me != nil, !isBanned else { return }
        switch event.type {
        case RealtimeEvent.messageNew:
            guard let message = event.decode(Message.self, key: "message") else { return }
            handleNewMessage(message)
        case RealtimeEvent.messageUpdated:
            guard let message = event.decode(Message.self, key: "message") else { return }
            latestMessage = message
            NotificationCenter.default.post(
                name: .ocMessageUpdated,
                object: nil,
                userInfo: ["conversationId": message.conversationId ?? 0, "message": message]
            )
            Task { await refreshConversations() }
        case RealtimeEvent.messageRead:
            guard let conversationId = event.int("conversationId"),
                  let userId = event.int("userId"),
                  userId != me?.id,
                  let lastMessageId = event.int64("lastMessageId") else { return }
            peerReads[conversationId] = max(peerReads[conversationId] ?? 0, lastMessageId)
            NotificationCenter.default.post(
                name: .ocMessageRead,
                object: nil,
                userInfo: [
                    "conversationId": conversationId,
                    "userId": userId,
                    "lastMessageId": lastMessageId
                ]
            )
        case RealtimeEvent.messageRecalled:
            guard let conversationId = event.int("conversationId"),
                  let messageId = event.int("messageId") else { return }
            NotificationCenter.default.post(
                name: .ocMessageRecalled,
                object: nil,
                userInfo: [
                    "conversationId": conversationId,
                    "messageId": messageId,
                    "senderId": event.int("senderId") ?? 0
                ]
            )
            Task { await refreshConversations() }
        case RealtimeEvent.noticeNew:
            Task {
                await refreshNotices()
                await refreshNoticeBadges()
                NotificationCenter.default.post(name: .ocNoticesChanged, object: nil)
            }
        case RealtimeEvent.friendRequest, RealtimeEvent.friendAccepted:
            Task {
                await refreshRequests()
                await refreshFriends()
                await refreshConversations()
                await refreshNoticeBadges()
            }
        case RealtimeEvent.userUpdated:
            if let user = event.decode(User.self, key: "user"), user.id == me?.id {
                applyUser(user)
            } else if let user = event.decode(User.self, key: "user") {
                updateFriendProfile(user)
            }
        case RealtimeEvent.walletChanged:
            NotificationCenter.default.post(name: .ocWalletChanged, object: nil)
            Task { await refreshMe() }
        case "conversation.updated", "group.created":
            Task { await refreshConversations() }
        case "call.incoming":
            handleCallIncoming(event)
        case "call.accepted":
            // 主叫方得知对方接听：若当前有对应通话则同步状态。
            if let call = event.decode(CallInfo.self, key: "call") {
                NotificationCenter.default.post(
                    name: .ocCallStateChanged,
                    object: nil,
                    userInfo: ["callId": call.id, "status": call.status ?? ""]
                )
            }
        case "call.rejected", "call.missed", "call.ended":
            let callId = event.decode(CallInfo.self, key: "call")?.id ?? 0
            if callId > 0 {
                CallCenter.shared.onEnded(callId: callId)
                NotificationCenter.default.post(
                    name: .ocCallStateChanged,
                    object: nil,
                    userInfo: ["callId": callId, "status": event.type]
                )
            }
        case "group.call.started", "group.meeting.started", "group.call.ended",
             "group.meeting.ended", "group.member.joined", "group.member.left",
             "group.member.removed", "group.member.muted", "group.member.updated",
             "group.updated", "group.ban", "group.unban":
            // 群成员/群通话变化：刷新会话（群通话横幅与成员数依赖会话数据）。
            Task { await refreshConversations() }
            if event.type == "group.call.ended" || event.type == "group.meeting.ended" {
                // 会话被结束时，已加入成员的网页不会自己关闭（服务端不断房间），
                // 必须由客户端主动收起，否则会停在「已结束但仍在媒体」的页面。
                NotificationCenter.default.post(
                    name: .ocGroupSessionEnded,
                    object: nil,
                    userInfo: [
                        "groupId": event.int("groupId") ?? 0,
                        "conversationId": event.int("conversationId") ?? 0
                    ]
                )
            }
        case "message.pinned", "message.unpinned":
            if let conversationId = event.int("conversationId") {
                NotificationCenter.default.post(
                    name: .ocMessagePinned,
                    object: nil,
                    userInfo: ["conversationId": conversationId]
                )
            }
        case "message.mention":
            Task { await refreshConversations() }
        case "moment.new":
            // 好友发新动态：直接亮红点（新动态不产生 notification 记录）。
            momentNewCount = max(momentNewCount, 1)
            Task { await refreshMomentNotifications() }
            NotificationCenter.default.post(name: .ocMomentsChanged, object: nil)
        case "moment.like", "moment.comment", "moment.notification":
            // 点赞/评论也要算未读，否则别人互动后红点要等进「发现」页才更新。
            Task { await refreshMomentNotifications() }
            NotificationCenter.default.post(name: .ocMomentsChanged, object: nil)
        case "user.ban", "group.ban":
            Task { await refreshMe() }
        default:
            break
        }
    }

    /// 来电：由 App 级 CallCenter 驱动全屏来电页，不依赖当前停留在哪一页。
    private func handleCallIncoming(_ event: WSEvent) {
        guard let call = event.decode(CallInfo.self, key: "call"), call.id > 0 else { return }
        let caller = event.decode(User.self, key: "fromUser")
        CallCenter.shared.onIncoming(IncomingCall(
            id: call.id,
            conversationId: call.conversationId ?? event.int("conversationId") ?? 0,
            peerName: caller?.displayName ?? "来电",
            peerAvatar: caller?.avatar ?? "",
            isVideo: call.isVideo,
            sfu: event.decode(SfuJoin.self, key: "sfu")
        ))
    }

    private func handleNewMessage(_ message: Message) {
        latestMessage = message
        guard let conversationId = message.conversationId else { return }
        let isMine = (message.senderId ?? 0) == me?.id
        if !isMine, conversationId != activeConversationId {
            notifyIfNeeded(message, conversationId: conversationId)
        }
        if let index = conversations.firstIndex(where: { $0.id == conversationId }) {
            var conversation = conversations[index]
            var last = conversation.lastMessage ?? LastMessage()
            last.type = message.type
            last.content = message.content
            last.senderId = message.senderId
            last.senderName = isMine ? "我" : message.senderName
            last.recalled = message.recalled
            last.createdAt = message.createdAt
            conversation.lastMessage = last
            conversation.updatedAt = max(conversation.updatedAt ?? 0, message.createdAt)
            if !isMine {
                conversation.unreadCount = conversation.unread + 1
            }
            conversations[index] = conversation
            sortConversations()
            saveConversations()
        } else {
            Task { await refreshConversations() }
        }
        NotificationCenter.default.post(
            name: .ocNewMessage,
            object: nil,
            userInfo: ["conversationId": conversationId, "message": message]
        )
    }

    /// 新消息本地通知：免打扰会话不发；文本直出，其它类型给占位文案。
    private func notifyIfNeeded(_ message: Message, conversationId: Int) {
        guard let conversation = conversations.first(where: { $0.id == conversationId }),
              !conversation.isMuted else { return }
        let last = conversation.lastMessage
        let summary = (last?.previewText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let body = summary.isEmpty ? "收到一条新消息" : summary
        let title = conversation.isGroup
            ? conversation.displayTitle
            : (last?.senderName ?? message.senderName)
        LocalNotifier.shared.showMessage(
            conversationId: conversationId,
            title: title,
            body: body
        )
    }

    private func updateFriendProfile(_ user: User) {
        guard let index = friends.firstIndex(where: { $0.user.id == user.id }) else { return }
        var friend = friends[index]
        friend.user = user
        friends[index] = friend
        saveFriends()
    }

    // MARK: - 缓存

    private func loadCachedData() {
        if let cached = CacheStore.shared.load([Conversation].self, key: CacheKey.conversations(userId: SessionStore.shared.userId)) {
            conversations = cached
        }
        if let cached = CacheStore.shared.load([Friend].self, key: CacheKey.friends(userId: SessionStore.shared.userId)) {
            friends = cached
        }
        if let cached = CacheStore.shared.load([Notice].self, key: CacheKey.notices(userId: SessionStore.shared.userId)) {
            notices = cached
        }
        sortConversations()
    }

    private func saveConversations() {
        let items = conversations
        let userId = SessionStore.shared.userId
        guard userId > 0 else { return }
        CacheStore.shared.save(items, key: CacheKey.conversations(userId: userId))
    }

    private func saveFriends() {
        let items = friends
        let userId = SessionStore.shared.userId
        guard userId > 0 else { return }
        CacheStore.shared.save(items, key: CacheKey.friends(userId: userId))
    }

    private func saveNotices() {
        let items = notices
        let userId = SessionStore.shared.userId
        guard userId > 0 else { return }
        CacheStore.shared.save(items, key: CacheKey.notices(userId: userId))
    }

    private func applyConversations(_ items: [Conversation]) {
        conversations = items
        sortConversations()
    }

    /// 置顶优先，其次按最后活跃时间倒序。
    private func sortConversations() {
        conversations.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            if lhs.sortKey != rhs.sortKey { return lhs.sortKey > rhs.sortKey }
            return lhs.id > rhs.id
        }
    }
}
