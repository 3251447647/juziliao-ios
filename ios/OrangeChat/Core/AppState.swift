import Foundation
import SwiftUI
import UIKit

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published private(set) var me: User?
    @Published private(set) var bootstrapping = true
    @Published var conversations: [Conversation] = []
    @Published var friends: [Friend] = []
    @Published var incomingRequests: [FriendRequest] = []
    @Published var outgoingRequests: [FriendRequest] = []
    @Published var notices: [Notice] = []
    @Published var isOffline = false
    @Published var conversationLoading = false
    @Published var conversationError: String?
    @Published var friendsError: String?
    @Published var requestsError: String?
    @Published var noticesError: String?
    @Published var hasNewMoments = false
    @Published var unreadMomentNotifications = 0
    @Published private(set) var accounts: [AccountSession] = []
    @Published var currentChatId: Int?
    @Published var pendingOpenConversationId: Int?
    @Published var peerReads: [Int: Int] = [:]
    @Published var toast: String?
    /// 通话/媒体权限被拒时由 RootView 统一给「去设置」引导。
    @Published var permissionAlertText: String?
    @Published var publicConfig: PublicConfig?
    /// 统一通话状态机：呼出/来电/通话中/结束展示都在这一个会话里，避免多份状态漂移。
    @Published private(set) var callSession: CallSession?
    /// 一对一通话的 LiveKit 媒体层；群通话仍走系统消息，不接这里。
    @Published private(set) var callMedia = CallMediaController()

    private var readSent: [Int: Int] = [:]
    private var toastToken = UUID()
    private var realtimeConfigured = false
    private var healthProbeTask: Task<Void, Never>?
    private var configLoadedAt: Date?
    private var callTimeoutTask: Task<Void, Never>?
    private var pendingCallsFetchedAt: Date?
    /// 会话代号：登录/切号/登出时递增，旧会话的异步回包据此丢弃。
    private var sessionEpoch = 0
    private var foregroundRefreshAt: Date?
    /// 账号列表里缺失的橘子号本地补全：SessionStore 只存 token/昵称/头像，不存 orangeId。
    private var orangeIdMap: [Int: String] = [:]
    private static let orangeIdMapKey = "oc.accounts.orangeIds"

    private init() {
        orangeIdMap = Self.loadOrangeIdMap()
        me = SessionStore.shared.cachedUser
        rememberOrangeId(from: me)
        reloadAccounts()
        if let user = me {
            CacheStore.shared.setNamespace("user-\(user.id)")
            loadCachedData()
        }
        configureRealtime()
        NotificationCenter.default.addObserver(
            forName: .ocOpenConversation,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let id = notification.userInfo?["conversationId"] as? Int, id > 0 else { return }
            Task { @MainActor in
                self?.pendingOpenConversationId = id
            }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshOnForeground()
            }
        }
        callMedia.onConnectionLost = { [weak self] message in
            Task { @MainActor in
                self?.handleMediaConnectionLost(message)
            }
        }
    }

    /// 回前台轻校验一次会话：网络/服务异常只保留本地登录态，不清 token。
    private func refreshOnForeground() async {
        guard !bootstrapping,
              me != nil,
              !isBanned,
              SessionStore.shared.token != nil else { return }
        if let last = foregroundRefreshAt, Date().timeIntervalSince(last) < 20 { return }
        foregroundRefreshAt = Date()
        await refreshMe()
    }

    // MARK: - 派生状态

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

    var unreadSystemNoticeCount: Int {
        notices.filter { $0.type == "system" && !$0.isRead }.count
    }

    var unreadGroupNoticeCount: Int {
        notices.filter { $0.isGroupActionNotice && !$0.isRead }.count
    }

    var groupConversations: [Conversation] {
        conversations.filter { $0.isGroup && $0.groupId != nil }
    }

    var contactsBadge: Int {
        pendingIncomingCount + unreadGroupNoticeCount + unreadSystemNoticeCount
    }

    /// 发现 Tab 角标：朋友圈互动通知未读。
    var discoverBadge: Int {
        unreadMomentNotifications
    }

    /// 来电振铃中的 call（供外部只读使用）。
    var incomingCall: Call? {
        guard let session = callSession, session.phase == .incoming else { return nil }
        return session.call
    }

    /// 当前呼出/通话中/结束展示中的会话。
    var activeCall: CallSession? { callSession }

    var isInCall: Bool { callSession != nil }

    func friendRemark(for userId: Int) -> String? {
        friends.first(where: { $0.user.id == userId })?.remark
    }

    /// 会员等级显示名：以后台 vipLevels 配置为准，取不到时回退「会员」。
    func vipName(for level: Int) -> String {
        publicConfig?.vipName(for: level) ?? "会员"
    }

    // MARK: - 启动与登录

    func bootstrap() async {
        guard SessionStore.shared.token?.isEmpty == false else {
            bootstrapping = false
            return
        }
        if me == nil {
            me = SessionStore.shared.cachedUser
        }
        if let user = me {
            CacheStore.shared.setNamespace("user-\(user.id)")
            loadCachedData()
            // 有本地会话时先进入主界面，再静默刷新，避免离线冷启动卡在启动页
            bootstrapping = false
        }

        // 启动先 refresh：只有 refresh 返回 401 才清登录态，网络错误保留本地会话。
        // 已知封禁账号跳过 refresh（受限接口会 403），直接 /me 拿最新状态。
        if !isBanned {
            var sessionValid = true
            do {
                let refreshed = try await APIClient.shared.refreshTokenOnce()
                if !refreshed {
                    sessionValid = false
                }
            } catch {
                // 网络/解析/服务端异常均保留本地 token，用户可继续使用缓存数据。
                sessionValid = true
            }
            if !sessionValid {
                // refresh 明确返回 401 时已由 APIClient 清会话；
                // 若只是切号导致主动放弃刷新（token 已换），继续校验新会话即可。
                if SessionStore.shared.token == nil || SessionStore.shared.cachedUser == nil {
                    clearSession()
                    bootstrapping = false
                    return
                }
            }
            startRealtime()
        }
        await refreshMe()
        // 冷启动网络抖动时给 /me 一次重试，避免 token 完好却停在登录页。
        if me == nil,
           SessionStore.shared.token != nil,
           !isBanned {
            try? await Task.sleep(nanoseconds: 900_000_000)
            if !Task.isCancelled {
                await refreshMe()
            }
        }
        if !isBanned {
            startRealtime()
        }
        await loadPublicConfig()
        if isBanned {
            RealtimeClient.shared.stop()
            bootstrapping = false
            return
        }
        if me != nil {
            bootstrapping = false
            await refreshAll()
        }
        bootstrapping = false
    }

    func restartRealtime() {
        startRealtime()
    }

    func loadPublicConfig(force: Bool = false) async {
        if !force, publicConfig != nil,
           let loaded = configLoadedAt, Date().timeIntervalSince(loaded) < 300 {
            return
        }
        do {
            let config: PublicConfig = try await APIClient.shared.fetchPublicConfig()
            publicConfig = config
            configLoadedAt = Date()
        } catch {
            // 公共配置失败不阻塞启动/注册，保留已加载配置
        }
    }

    private func refreshMe() async {
        guard SessionStore.shared.token != nil else { return }
        let epoch = sessionEpoch
        let activeUserId = SessionStore.shared.activeUserId
        do {
            let payload: UserPayload = try await APIClient.shared.get("/me")
            guard epoch == sessionEpoch,
                  SessionStore.shared.activeUserId == activeUserId else { return }
            applyUser(payload.user)
            if payload.user.isBanned {
                RealtimeClient.shared.stop()
                bootstrapping = false
            }
        } catch let error as ApiError {
            guard epoch == sessionEpoch else { return }
            if case .unauthorized = error { return }
            if case .server(let code, _) = error, code == "ACCOUNT_BANNED" {
                handleAccountBanned()
                return
            }
            if me == nil { showToast(error.message) }
        } catch {
            guard epoch == sessionEpoch else { return }
            if me == nil { showToast("网络异常，请稍后重试") }
        }
    }

    func login(account: String, password: String) async throws {
        let response: AuthResponse = try await APIClient.shared.post(
            "/auth/login",
            body: ["account": account, "password": password]
        )
        finishLogin(response)
        await refreshMe()
        await refreshAll()
    }

    func register(
        password: String,
        nickname: String,
        email: String? = nil,
        emailCode: String? = nil,
        inviteCode: String? = nil
    ) async throws {
        var body: [String: Any] = ["password": password, "nickname": nickname]
        if let email, !email.isEmpty {
            body["email"] = email
        }
        if let emailCode, !emailCode.isEmpty {
            body["emailCode"] = emailCode
        }
        if let inviteCode {
            let value = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                body["inviteCode"] = value
            }
        }
        let response: AuthResponse = try await APIClient.shared.post("/auth/register", body: body)
        finishLogin(response)
        await refreshMe()
        await refreshAll()
    }

    private func finishLogin(_ response: AuthResponse) {
        RealtimeClient.shared.stop()
        sessionEpoch += 1
        SessionStore.shared.save(token: response.token, user: response.user)
        resetInMemory()
        me = response.user
        rememberOrangeId(from: response.user)
        reloadAccounts()
        CacheStore.shared.setNamespace("user-\(response.user.id)")
        loadCachedData()
        bootstrapping = false
        if response.user.isBanned {
            RealtimeClient.shared.stop()
        } else {
            startRealtime()
        }
    }

    /// 退出当前登录态但保留本机账号列表（添加账号 / 账号切换入口使用）。
    /// clearLocalData 与安卓一致：仅清理当前账号的会话缓存，其他账号与图片缓存保留。
    func logout(clearLocalData: Bool = false) async {
        SessionStore.shared.saveCurrentAccount()
        let token = SessionStore.shared.token
        let userId = me?.id ?? SessionStore.shared.activeUserId
        do {
            let _: EmptyResponse = try await APIClient.shared.post("/auth/logout")
        } catch {
            // 服务端仅作审计，本地登出不受影响
        }
        // 服务端 logout 会递增 token_version，快照里的旧 token 已作废，避免切回时再撞 401。
        if let token {
            SessionStore.shared.invalidateToken(token)
        }
        if clearLocalData, userId > 0 {
            CacheStore.shared.setNamespace("user-\(userId)")
            CacheStore.shared.clearChatCache()
        }
        clearSession()
    }

    /// 注销当前账号：服务端成功后清掉当前 token 与本机账号列表中的当前项，回到登录页。
    func deleteAccount(password: String) async throws {
        let userId = me?.id ?? SessionStore.shared.activeUserId
        let _: EmptyResponse = try await APIClient.shared.deleteAccount(password: password)
        SessionStore.shared.purgeCurrentAccount()
        forgetOrangeId(userId: userId)
        clearSession()
        // 注销属于隐私敏感操作：本地缓存与内存图片全部清空，避免残留可恢复内容。
        CacheStore.shared.clearAll()
        ImageCache.shared.clear()
        showToast("账号已注销")
    }

    /// 切换本机账号：不调用 logout，保留各账号 token 与按 user 隔离的缓存。
    @discardableResult
    func switchAccount(userId: Int) async -> Bool {
        guard userId > 0 else { return false }
        if userId == me?.id, !isBanned { return true }

        // 先把当前账号最新的 token/昵称写回账号列表，再让旧会话失效。
        SessionStore.shared.saveCurrentAccount()
        RealtimeClient.shared.stop()
        sessionEpoch += 1

        guard SessionStore.shared.switchTo(userId: userId) else {
            reloadAccounts()
            me = SessionStore.shared.cachedUser
            if let user = me {
                CacheStore.shared.setNamespace("user-\(user.id)")
            }
            if !isBanned { startRealtime() }
            return false
        }

        resetInMemory()
        reloadAccounts()
        me = SessionStore.shared.cachedUser
        if let user = me {
            CacheStore.shared.setNamespace("user-\(user.id)")
        }
        loadCachedData()

        // 先确认新 token/用户可用（必要时刷新一次），再建立 WS、拉全量数据。
        await refreshMe()
        guard me?.id == userId else {
            reloadAccounts()
            return false
        }
        if isBanned {
            RealtimeClient.shared.stop()
            bootstrapping = false
            return true
        }
        startRealtime()
        await refreshAll()
        guard me?.id == userId else {
            reloadAccounts()
            return false
        }
        // 让可能仍存活的发现页/朋友圈页按新账号重新拉取。
        NotificationCenter.default.post(name: .ocMomentsChanged, object: nil)
        NotificationCenter.default.post(name: .ocFriendsChanged, object: nil)
        return true
    }

    @discardableResult
    func removeAccount(userId: Int) -> Bool {
        let removed = SessionStore.shared.removeAccount(userId: userId)
        reloadAccounts()
        if removed {
            forgetOrangeId(userId: userId)
        }
        return removed
    }

    /// token 已失效：clearSession 会保留账号列表，用户只需重新登录当前账号。
    /// token 参数用于忽略切号前旧请求迟到的 401。
    func handleUnauthorized(token: String? = nil) {
        if let token, !SessionStore.shared.isCurrent(token: token) { return }
        guard SessionStore.shared.token != nil else { return }
        if let token {
            SessionStore.shared.invalidateToken(token)
        }
        clearSession()
        showToast("登录已过期，请重新登录")
    }

    /// 封禁只切换 UI 到申诉页，不清 token/账号列表；其他接口的 403 不再弹错。
    func handleAccountBanned(reason: String? = nil, token: String? = nil) {
        // 旧账号迟到的 403 不能把当前正常账号标记为封禁。
        if let token, !SessionStore.shared.isCurrent(token: token) { return }
        guard var user = me else { return }
        if !user.isBanned {
            user.status = "banned"
            let serverReason = reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !serverReason.isEmpty, (user.banReason ?? "").isEmpty {
                user.banReason = serverReason
            }
            me = user
            SessionStore.shared.update(user: user)
            reloadAccounts()
        }
        RealtimeClient.shared.stop()
        stopHealthProbe()
        isOffline = false
        bootstrapping = false
    }

    // MARK: - 钱包 / 商城

    func purchasePrettyId(
        _ orangeId: String,
        targetType: String = "user",
        groupId: Int? = nil,
        paymentPassword: String
    ) async throws -> PurchaseResponse {
        let response: PurchaseResponse = try await APIClient.shared.buyPrettyId(
            orangeId,
            targetType: targetType,
            groupId: groupId,
            paymentPassword: paymentPassword
        )
        if let user = response.user {
            applyUser(user)
        }
        if let coins = response.coins {
            updateCoins(coins)
        }
        return response
    }

    func purchaseVip(level: Int, paymentPassword: String) async throws -> PurchaseResponse {
        let response: PurchaseResponse = try await APIClient.shared.buyVip(
            level: level,
            paymentPassword: paymentPassword
        )
        if let user = response.user {
            applyUser(user)
        }
        return response
    }

    // MARK: - 账号与安全

    func changeEmail(email: String, code: String?) async throws -> User {
        let payload: AccountUpdateResponse = try await APIClient.shared.updateEmail(email, code: code)
        if let user = payload.user {
            applyUser(user)
            return user
        }
        await refreshMe()
        guard let current = me else { throw ApiError.decoding }
        return current
    }

    func changeLoginPassword(oldPassword: String, newPassword: String) async throws {
        let _: EmptyResponse = try await APIClient.shared.changePassword(
            oldPassword: oldPassword,
            newPassword: newPassword
        )
    }

    func changePaymentPassword(oldPassword: String?, newPassword: String) async throws -> User {
        let payload: AccountUpdateResponse = try await APIClient.shared.updatePaymentPassword(
            oldPassword: oldPassword,
            newPassword: newPassword
        )
        if let user = payload.user {
            applyUser(user)
            return user
        }
        await refreshMe()
        guard let current = me else { throw ApiError.decoding }
        return current
    }

    func updateCoins(_ coins: Int) {
        guard var user = me else { return }
        user.coins = coins
        applyUser(user)
    }

    func refreshMeFromServer() async {
        await refreshMe()
    }

    // MARK: - 消息操作

    func recallMessage(id: Int) async throws -> Message {
        let response: MessageResponse = try await APIClient.shared.recallMessage(id: id)
        return response.message
    }

    func deleteMessage(id: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.deleteMessage(id: id)
    }

    func pinMessage(id: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.pinMessage(id: id)
    }

    func unpinMessage(id: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.unpinMessage(id: id)
    }

    func favoriteMessage(id: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.favoriteMessage(id: id)
    }

    func reportMessage(id: Int, reason: String) async throws {
        let _: EmptyResponse = try await APIClient.shared.reportMessage(id: id, reason: reason)
    }

    private func clearSession() {
        sessionEpoch += 1
        RealtimeClient.shared.stop()
        stopHealthProbe()
        SessionStore.shared.clear()
        resetInMemory()
        reloadAccounts()
        me = nil
        CacheStore.shared.setNamespace("guest")
        isOffline = false
        bootstrapping = false
    }

    private func resetInMemory() {
        conversations = []
        friends = []
        incomingRequests = []
        outgoingRequests = []
        notices = []
        peerReads = [:]
        readSent = [:]
        currentChatId = nil
        hasNewMoments = false
        unreadMomentNotifications = 0
        conversationError = nil
        conversationLoading = false
        friendsError = nil
        requestsError = nil
        noticesError = nil
        callTimeoutTask?.cancel()
        callTimeoutTask = nil
        pendingCallsFetchedAt = nil
        callSession = nil
        if MeetingSession.shared.isActive {
            Task { await MeetingSession.shared.finish(refresh: false) }
        }
        CallTonePlayer.shared.stop()
        Task { await callMedia.disconnect() }
    }

    func applyUser(_ user: User) {
        // 已登出：迟到回包不得把用户快照写回来。
        guard SessionStore.shared.token != nil else { return }
        // 旧账号的 /me、token 刷新、WS user.updated 不能覆盖当前账号。
        if let current = me, current.id != user.id { return }
        let userIdChanged = me?.id != user.id
        me = user
        SessionStore.shared.update(user: user)
        rememberOrangeId(from: user)
        reloadAccounts()
        if userIdChanged {
            sessionEpoch += 1
            CacheStore.shared.setNamespace("user-\(user.id)")
            resetInMemory()
            loadCachedData()
        }
        if user.isBanned {
            RealtimeClient.shared.stop()
            bootstrapping = false
        }
    }

    // MARK: - 缓存

    /// 账号列表以 SessionStore 为准，再把本地补全的橘子号合并进去。
    private func reloadAccounts() {
        accounts = SessionStore.shared.accounts.map { account in
            var value = account
            if let orangeId = orangeIdMap[account.userId], !orangeId.isEmpty {
                value.orangeId = orangeId
            }
            return value
        }
    }

    private func rememberOrangeId(from user: User?) {
        guard let user, user.id > 0 else { return }
        let value = (user.orangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, orangeIdMap[user.id] != value else { return }
        orangeIdMap[user.id] = value
        Self.persistOrangeIdMap(orangeIdMap)
    }

    private func forgetOrangeId(userId: Int) {
        guard userId > 0, orangeIdMap.removeValue(forKey: userId) != nil else { return }
        Self.persistOrangeIdMap(orangeIdMap)
    }

    private static func loadOrangeIdMap() -> [Int: String] {
        guard let raw = UserDefaults.standard.dictionary(forKey: Self.orangeIdMapKey) as? [String: String] else {
            return [:]
        }
        var result: [Int: String] = [:]
        for (key, value) in raw {
            if let userId = Int(key), !value.isEmpty {
                result[userId] = value
            }
        }
        return result
    }

    private static func persistOrangeIdMap(_ map: [Int: String]) {
        var raw: [String: String] = [:]
        for (userId, value) in map where !value.isEmpty {
            raw["\(userId)"] = value
        }
        UserDefaults.standard.set(raw, forKey: Self.orangeIdMapKey)
    }

    private func loadCachedData() {
        conversations = CacheStore.shared.load([Conversation].self, key: "conversations") ?? conversations
        friends = CacheStore.shared.load([Friend].self, key: "friends") ?? friends
        if let cached = CacheStore.shared.load(FriendRequestsResponse.self, key: "requests") {
            incomingRequests = cached.incoming
            outgoingRequests = cached.outgoing
        }
        notices = CacheStore.shared.load([Notice].self, key: "notices") ?? notices
        sortConversations()
    }

    private func saveConversations() {
        CacheStore.shared.save(conversations, key: "conversations")
    }

    private func saveFriends() {
        CacheStore.shared.save(friends, key: "friends")
    }

    private func saveRequests() {
        CacheStore.shared.save(
            FriendRequestsResponse(incoming: incomingRequests, outgoing: outgoingRequests),
            key: "requests"
        )
    }

    private func saveNotices() {
        CacheStore.shared.save(notices, key: "notices")
    }

    private func sortConversations() {
        conversations.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return (lhs.updatedAt ?? 0) > (rhs.updatedAt ?? 0)
        }
    }

    // MARK: - 刷新

    func refreshAll() async {
        guard me != nil, !isBanned else { return }
        let epoch = sessionEpoch
        await refreshConversations()
        guard epoch == sessionEpoch, me != nil, !isBanned else { return }
        await refreshFriends()
        await refreshRequests()
        await refreshNotices()
        await refreshMomentNotifications()
        guard epoch == sessionEpoch, me != nil, !isBanned else { return }
        await refreshWallet()
        await refreshPendingCalls()
    }

    /// 钱包余额随账号切换刷新；失败不影响会话列表等主流程。
    func refreshWallet() async {
        guard me != nil, !isBanned else { return }
        let epoch = sessionEpoch
        let userId = me?.id
        do {
            let wallet = try await APIClient.shared.fetchWallet()
            guard epoch == sessionEpoch, me?.id == userId, !isBanned else { return }
            updateCoins(wallet.coins)
        } catch {
            // 静默失败，进入钱包页会再次拉取
        }
    }

    // MARK: - 朋友圈互动未读

    func refreshMomentNotifications() async {
        guard me != nil, !isBanned else { return }
        let epoch = sessionEpoch
        do {
            let page = try await APIClient.shared.fetchMomentNotifications(limit: 1)
            guard epoch == sessionEpoch else { return }
            unreadMomentNotifications = page.unread
        } catch {
            // 未读数拉取失败不阻塞主流程
        }
    }

    func markMomentNotificationsRead(ids: [Int]? = nil) async {
        let epoch = sessionEpoch
        do {
            let response = try await APIClient.shared.markMomentNotificationsRead(ids: ids)
            guard epoch == sessionEpoch else { return }
            unreadMomentNotifications = response.unread
            NotificationCenter.default.post(name: .ocMomentNotificationsChanged, object: nil)
        } catch {
            // 标记已读失败时保留原未读数，下次进入再试
        }
    }

    func refreshConversations(showLoading: Bool = false) async {
        guard me != nil, !isBanned else { return }
        let epoch = sessionEpoch
        if conversations.isEmpty || showLoading {
            conversationLoading = true
        }
        defer {
            if epoch == sessionEpoch {
                conversationLoading = false
            }
        }
        do {
            let response: ConversationListResponse = try await APIClient.shared.get("/conversations")
            guard epoch == sessionEpoch else { return }
            conversations = response.conversations
            sortConversations()
            conversationError = nil
            saveConversations()
        } catch let error as ApiError {
            guard epoch == sessionEpoch else { return }
            if conversations.isEmpty {
                conversationError = error.message
            }
        } catch {
            guard epoch == sessionEpoch else { return }
            if conversations.isEmpty {
                conversationError = "网络异常，请稍后重试"
            }
        }
    }

    func refreshFriends() async {
        guard me != nil, !isBanned else { return }
        let epoch = sessionEpoch
        do {
            let response: FriendListResponse = try await APIClient.shared.get("/friends")
            guard epoch == sessionEpoch else { return }
            friends = response.friends
            friendsError = nil
            saveFriends()
        } catch let error as ApiError {
            guard epoch == sessionEpoch else { return }
            if friends.isEmpty { friendsError = error.message }
        } catch {
            guard epoch == sessionEpoch else { return }
            if friends.isEmpty { friendsError = "网络异常，请稍后重试" }
        }
    }

    func refreshRequests() async {
        guard me != nil, !isBanned else { return }
        let epoch = sessionEpoch
        do {
            let response: FriendRequestsResponse = try await APIClient.shared.get("/friends/requests")
            guard epoch == sessionEpoch else { return }
            incomingRequests = response.incoming
            outgoingRequests = response.outgoing
            requestsError = nil
            saveRequests()
        } catch let error as ApiError {
            guard epoch == sessionEpoch else { return }
            if incomingRequests.isEmpty && outgoingRequests.isEmpty {
                requestsError = error.message
            }
        } catch {
            guard epoch == sessionEpoch else { return }
            if incomingRequests.isEmpty && outgoingRequests.isEmpty {
                requestsError = "网络异常，请稍后重试"
            }
        }
    }

    func refreshNotices() async {
        guard me != nil, !isBanned else { return }
        let epoch = sessionEpoch
        do {
            let response: NoticeListResponse = try await APIClient.shared.get("/notices", query: ["limit": "50"])
            guard epoch == sessionEpoch else { return }
            notices = response.notices
            noticesError = nil
            saveNotices()
        } catch let error as ApiError {
            guard epoch == sessionEpoch else { return }
            if notices.isEmpty { noticesError = error.message }
        } catch {
            guard epoch == sessionEpoch else { return }
            if notices.isEmpty { noticesError = "网络异常，请稍后重试" }
        }
    }

    // MARK: - 会话操作

    @discardableResult
    func markAllConversationsRead() async -> Bool {
        do {
            let _: EmptyResponse = try await APIClient.shared.markAllConversationsRead()
            for index in conversations.indices {
                conversations[index].unreadCount = 0
            }
            saveConversations()
            await refreshConversations()
            return true
        } catch {
            showToast((error as? ApiError)?.message ?? "一键已读失败，请稍后重试")
            return false
        }
    }

    func markConversationRead(_ conversationId: Int, lastMessageId: Int) {
        if let index = conversations.firstIndex(where: { $0.id == conversationId }),
           conversations[index].unread > 0 {
            conversations[index].unreadCount = 0
            saveConversations()
        }
        guard lastMessageId > 0, (readSent[conversationId] ?? 0) < lastMessageId else { return }
        readSent[conversationId] = lastMessageId
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post(
                    "/conversations/\(conversationId)/read",
                    body: ["lastMessageId": lastMessageId]
                )
            } catch {
                if readSent[conversationId] == lastMessageId {
                    readSent[conversationId] = 0
                }
            }
        }
    }

    @discardableResult
    func disbandGroup(_ groupId: Int, conversationId: Int? = nil) async -> Bool {
        do {
            let _: EmptyResponse = try await APIClient.shared.delete("/groups/\(groupId)")
            if let conversationId {
                removeConversationLocally(conversationId, notify: false)
            }
            await refreshConversations()
            return true
        } catch {
            showToast((error as? ApiError)?.message ?? "解散群聊失败")
            return false
        }
    }

    func togglePinned(_ conversation: Conversation) async {
        guard let index = conversations.firstIndex(where: { $0.id == conversation.id }) else { return }
        let newValue = !conversations[index].isPinned
        conversations[index].pinned = newValue
        sortConversations()
        saveConversations()
        do {
            let _: EmptyResponse = try await APIClient.shared.patch(
                "/conversations/\(conversation.id)",
                body: ["pinned": newValue]
            )
        } catch {
            if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
                conversations[index].pinned = !newValue
                sortConversations()
                saveConversations()
            }
            showToast((error as? ApiError)?.message ?? "操作失败")
        }
    }

    func toggleMuted(_ conversation: Conversation) async {
        guard let index = conversations.firstIndex(where: { $0.id == conversation.id }) else { return }
        let newValue = !conversations[index].isMuted
        conversations[index].muted = newValue
        saveConversations()
        do {
            let _: EmptyResponse = try await APIClient.shared.patch(
                "/conversations/\(conversation.id)",
                body: ["muted": newValue]
            )
        } catch {
            if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
                conversations[index].muted = !newValue
                saveConversations()
            }
            showToast((error as? ApiError)?.message ?? "操作失败")
        }
    }

    @discardableResult
    func deleteConversation(_ conversationId: Int) async -> Bool {
        do {
            let _: EmptyResponse = try await APIClient.shared.delete("/conversations/\(conversationId)")
            conversations.removeAll(where: { $0.id == conversationId })
            saveConversations()
            return true
        } catch {
            showToast((error as? ApiError)?.message ?? "删除失败")
            return false
        }
    }

    func removeConversationLocally(_ conversationId: Int, notify: Bool = true) {
        conversations.removeAll(where: { $0.id == conversationId })
        saveConversations()
        if notify {
            NotificationCenter.default.post(
                name: .ocConversationRemoved,
                object: nil,
                userInfo: ["conversationId": conversationId]
            )
        }
    }

    func upsertConversation(_ conversation: Conversation) {
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[index] = conversation
        } else {
            conversations.append(conversation)
        }
        sortConversations()
        saveConversations()
    }

    // MARK: - 好友操作

    func sendFriendRequest(to userId: Int, message: String, answer: String? = nil) async throws -> FriendRequest {
        var payload: [String: Any] = ["toUserId": userId, "message": message]
        if let answer, !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payload["answer"] = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let response: FriendRequestResponse = try await APIClient.shared.post("/friends/requests", body: payload)
        if !outgoingRequests.contains(where: { $0.id == response.request.id }) {
            outgoingRequests.insert(response.request, at: 0)
        }
        saveRequests()
        return response.request
    }

    func acceptFriendRequest(_ request: FriendRequest) async throws {
        let response: FriendRequestResponse = try await APIClient.shared.post(
            "/friends/requests/\(request.id)/accept"
        )
        replaceRequest(response.request)
        await refreshFriends()
        await refreshConversations()
        NotificationCenter.default.post(name: .ocFriendsChanged, object: nil)
    }

    func rejectFriendRequest(_ request: FriendRequest) async throws {
        let response: FriendRequestResponse = try await APIClient.shared.post(
            "/friends/requests/\(request.id)/reject"
        )
        replaceRequest(response.request)
        NotificationCenter.default.post(name: .ocFriendsChanged, object: nil)
    }

    private func replaceRequest(_ request: FriendRequest) {
        if let index = incomingRequests.firstIndex(where: { $0.id == request.id }) {
            incomingRequests[index] = request
        }
        if let index = outgoingRequests.firstIndex(where: { $0.id == request.id }) {
            outgoingRequests[index] = request
        }
        saveRequests()
    }

    @discardableResult
    func deleteFriend(userId: Int) async throws -> Int? {
        let response: FriendDeleteResponse = try await APIClient.shared.delete("/friends/\(userId)")
        friends.removeAll(where: { $0.user.id == userId })
        saveFriends()
        let conversationId = response.conversationId
            ?? conversations.first(where: { !$0.isGroup && $0.peerId == userId })?.id
        if let conversationId, conversationId > 0 {
            CacheStore.shared.remove(key: "messages-\(conversationId)")
            removeConversationLocally(conversationId, notify: true)
        }
        await refreshConversations()
        NotificationCenter.default.post(name: .ocFriendsChanged, object: nil)
        return conversationId
    }

    /// 联系在线客服：服务端创建/复用客服会话，并立即加入本地会话列表。
    func openSupportConversation() async throws -> Conversation {
        let conversation = try await APIClient.shared.openSupportConversation()
        upsertConversation(conversation)
        return conversation
    }

    func updateRemark(userId: Int, remark: String) async throws {
        let _: EmptyResponse = try await APIClient.shared.patch(
            "/friends/\(userId)",
            body: ["remark": remark]
        )
        if let index = friends.firstIndex(where: { $0.user.id == userId }) {
            friends[index].remark = remark
            saveFriends()
        }
        NotificationCenter.default.post(name: .ocFriendsChanged, object: nil)
    }

    // MARK: - 通知

    func markNoticeRead(_ notice: Notice) {
        guard !notice.isRead else { return }
        if let index = notices.firstIndex(where: { $0.id == notice.id }) {
            notices[index].read = true
            saveNotices()
        }
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post("/notices/\(notice.id)/read")
            } catch {
                // 静默失败，下次进入页面再同步
            }
        }
    }

    func markAllNoticesRead() {
        for index in notices.indices {
            notices[index].read = true
        }
        saveNotices()
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post("/notices/read-all")
            } catch {
                // 静默失败，下次进入页面再同步
            }
        }
    }

    /// 批量把指定通知标为已读：本地先落状态，再逐条同步服务端（接口无批量入参）。
    /// 只处理当前页实际展示的通知，群公告等不入参。
    func markNoticesRead(_ items: [Notice]) {
        let unread = items.filter { !$0.isRead }
        guard !unread.isEmpty else { return }
        let ids = Set(unread.map { $0.id })
        for index in notices.indices where ids.contains(notices[index].id) {
            notices[index].read = true
        }
        saveNotices()
        Task {
            for id in ids {
                do {
                    let _: EmptyResponse = try await APIClient.shared.post("/notices/\(id)/read")
                } catch {
                    // 单条失败不阻塞其余通知，下次刷新重新同步
                }
            }
        }
    }

    func mergeNotices(_ items: [Notice], append: Bool) {
        if append {
            let existing = Set(notices.map { $0.id })
            notices.append(contentsOf: items.filter { !existing.contains($0.id) })
        } else {
            notices = items
        }
        saveNotices()
    }

    // MARK: - 实时

    private func configureRealtime() {
        guard !realtimeConfigured else { return }
        realtimeConfigured = true
        RealtimeClient.shared.onEvent = { [weak self] event in
            Task { @MainActor in
                self?.handle(event)
            }
        }
        RealtimeClient.shared.onConnection = { [weak self] connected in
            Task { @MainActor in
                guard let self else { return }
                guard self.me != nil, !self.isBanned else {
                    self.isOffline = false
                    return
                }
                guard connected else {
                    /*
                     * 实时通道掉线不等于断网：代理/VPN 常只阻断 WebSocket 升级，
                     * HTTP 完全正常。改由健康探测根据真实 HTTP 可达性决定是否显示断网。
                     */
                    self.startHealthProbe()
                    return
                }
                self.stopHealthProbe()
                let wasOffline = self.isOffline
                self.isOffline = false
                if wasOffline {
                    NotificationCenter.default.post(name: .ocReconnected, object: nil)
                    await self.refreshAll()
                    await self.refreshPendingCalls(force: true)
                }
            }
        }
    }

    /// 回前台时拉活实时通道；断线时由健康探测决定是否显示离线。
    func ensureRealtime() {
        guard me != nil, !isBanned else { return }
        if !RealtimeClient.shared.isConnected {
            RealtimeClient.shared.ensureConnected()
            startHealthProbe()
        }
    }

    private func startHealthProbe() {
        guard healthProbeTask == nil else { return }
        healthProbeTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let reachable = await self.probeHealth()
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.me != nil, !self.isBanned else { return }
                    self.isOffline = !reachable
                }
                if reachable {
                    RealtimeClient.shared.ensureConnected()
                }
                if RealtimeClient.shared.isConnected { break }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
            await MainActor.run { self?.healthProbeTask = nil }
        }
    }

    private func stopHealthProbe() {
        healthProbeTask?.cancel()
        healthProbeTask = nil
    }

    /// 轻量健康探测（GET /health，免登录），只关心服务端是否可达。
    private func probeHealth() async -> Bool {
        await APIClient.shared.healthCheck()
    }

    private func startRealtime() {
        guard !isBanned else { return }
        guard let token = SessionStore.shared.token, !token.isEmpty else { return }
        RealtimeClient.shared.start(token: token)
    }

    private func handle(_ event: WSEvent) {
        guard me != nil, !isBanned else { return }
        switch event.type {
        case "message.new":
            guard let object = event.data["message"],
                  let message = decode(Message.self, from: object) else { return }
            handleNewMessage(message)
        case "message.updated":
            guard let object = event.data["message"],
                  let message = decode(Message.self, from: object) else { return }
            NotificationCenter.default.post(
                name: .ocMessageUpdated,
                object: nil,
                userInfo: [
                    "conversationId": message.conversationId,
                    "message": message
                ]
            )
            Task { await refreshConversations() }
        case "message.read":
            let conversationId = intValue(event.data["conversationId"])
            let userId = intValue(event.data["userId"])
            let lastMessageId = intValue(event.data["lastMessageId"])
            if let conversationId, let userId, userId != me?.id, let lastMessageId {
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
            }
        case "message.recalled":
            let conversationId = intValue(event.data["conversationId"])
            let messageId = intValue(event.data["messageId"])
            let senderId = intValue(event.data["senderId"])
            if let conversationId, let messageId {
                NotificationCenter.default.post(
                    name: .ocMessageRecalled,
                    object: nil,
                    userInfo: [
                        "conversationId": conversationId,
                        "messageId": messageId,
                        "senderId": senderId ?? 0
                    ]
                )
                Task { await refreshConversations() }
            }
        case "message.pinned", "message.unpinned":
            let conversationId = intValue(event.data["conversationId"])
            let messageId = intValue(event.data["messageId"])
            if let conversationId, let messageId {
                NotificationCenter.default.post(
                    name: .ocMessagePinned,
                    object: nil,
                    userInfo: [
                        "conversationId": conversationId,
                        "messageId": messageId,
                        "pinned": event.type == "message.pinned"
                    ]
                )
            }
        case "wallet.changed":
            if let coins = intValue(event.data["coins"]) {
                updateCoins(coins)
                NotificationCenter.default.post(name: .ocWalletChanged, object: nil, userInfo: ["coins": coins])
            }
        case "user.updated":
            if let object = event.data["user"],
               let user = decode(User.self, from: object) {
                applyUser(user)
                Task { await refreshConversations() }
            }
        case "friend.request":
            if let object = event.data["request"],
               let request = decode(FriendRequest.self, from: object) {
                if !incomingRequests.contains(where: { $0.id == request.id }) {
                    incomingRequests.insert(request, at: 0)
                }
                saveRequests()
                NotificationCenter.default.post(name: .ocFriendsChanged, object: nil)
            }
        case "friend.accepted":
            Task {
                await refreshFriends()
                await refreshRequests()
                await refreshConversations()
            }
            NotificationCenter.default.post(name: .ocFriendsChanged, object: nil)
        case "group.created":
            if let object = event.data["conversation"],
               let conversation = decode(Conversation.self, from: object) {
                upsertConversation(conversation)
            } else {
                Task { await refreshConversations() }
            }
            if let object = event.data["group"],
               let group = decode(Group.self, from: object) {
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["group": group]
                )
            }
        case "group.updated":
            if let object = event.data["group"],
               let group = decode(Group.self, from: object) {
                updateGroup(group)
            }
        case "group.member.joined":
            if let groupId = intValue(event.data["groupId"]) {
                changeGroupMemberCount(groupId, delta: 1)
            }
        case "group.member.left":
            if let groupId = intValue(event.data["groupId"]) {
                changeGroupMemberCount(groupId, delta: -1)
            }
        case "group.member.muted":
            if let groupId = intValue(event.data["groupId"]),
               let userId = intValue(event.data["userId"]) {
                let mutedUntil = int64Value(event.data["mutedUntil"])
                NotificationCenter.default.post(
                    name: .ocGroupMemberMuted,
                    object: nil,
                    userInfo: [
                        "groupId": groupId,
                        "userId": userId,
                        "mutedUntil": mutedUntil
                    ]
                )
            }
        case "group.member.updated":
            if let groupId = intValue(event.data["groupId"]) {
                if let member = decode(GroupMember.self, from: event.data["member"]) {
                    applyGroupMemberNickname(groupId: groupId, member: member)
                    NotificationCenter.default.post(
                        name: .ocGroupMemberUpdated,
                        object: nil,
                        userInfo: [
                            "groupId": groupId,
                            "member": member
                        ]
                    )
                } else {
                    // 成员结构缺失时退化为重新拉群详情。
                    NotificationCenter.default.post(
                        name: .ocGroupChanged,
                        object: nil,
                        userInfo: ["groupId": groupId]
                    )
                }
            }
        case "notice.new":
            if let object = event.data["notice"],
               let notice = decode(Notice.self, from: object) {
                if !notices.contains(where: { $0.id == notice.id }) {
                    notices.insert(notice, at: 0)
                    saveNotices()
                }
                if notice.type == "friend_request" {
                    Task { await refreshRequests() }
                }
            }
        case "moment.notification":
            if let unread = intValue(event.data["unreadCount"]) {
                unreadMomentNotifications = max(0, unread)
            } else {
                unreadMomentNotifications += 1
            }
            NotificationCenter.default.post(name: .ocMomentNotificationsChanged, object: nil)
        case "moment.new":
            hasNewMoments = true
            NotificationCenter.default.post(name: .ocMomentsChanged, object: nil)
        case "moment.like":
            NotificationCenter.default.post(name: .ocMomentLike, object: nil, userInfo: userInfo(event.data))
        case "moment.comment":
            NotificationCenter.default.post(name: .ocMomentComment, object: nil, userInfo: userInfo(event.data))
        case "call.incoming", "call.accepted", "call.rejected", "call.ended", "call.missed":
            handleCallEvent(event.type, event.data)
        case "group.call.started":
            handleGroupCallStarted(event.data)
        case "group.call.ended", "group.meeting.ended":
            handleGroupSessionEnded(event.type, event.data)
        case "group.meeting.muted":
            handleGroupMeetingMuted(event.data)
        case "group.meeting.kicked":
            handleGroupMeetingKicked(event.data)
        default:
            break
        }
    }

    /// 主持人静音自己：只处理本人，不发通知。
    private func handleGroupMeetingMuted(_ data: [String: Any]) {
        let groupId = intValue(data["groupId"]) ?? 0
        let muted = (data["muted"] as? Bool) ?? (intValue(data["muted"]) == 1)
        guard muted, groupId > 0,
              MeetingSession.shared.isActive,
              MeetingSession.shared.groupId == groupId else { return }
        MeetingSession.shared.controller.setMicrophone(enabled: false)
        showToast("你已被主持人静音")
    }

    /// 被移出会议：结束本地会话并让会议页退回聊天。
    private func handleGroupMeetingKicked(_ data: [String: Any]) {
        let groupId = intValue(data["groupId"]) ?? 0
        guard groupId > 0,
              MeetingSession.shared.isActive,
              MeetingSession.shared.groupId == groupId else { return }
        NotificationCenter.default.post(
            name: .ocGroupSessionEnded,
            object: nil,
            userInfo: ["groupId": groupId, "meetingId": 0, "kind": MeetingSession.shared.kind]
        )
        Task { await MeetingSession.shared.finish(refresh: true) }
        showToast("你已被主持人移出会议")
    }

    private func handleNewMessage(_ message: Message) {
        guard let myId = me?.id else { return }
        let senderId = message.senderId ?? message.sender?.id ?? 0
        let conversationId = message.conversationId ?? 0
        let isCurrent = currentChatId == conversationId
            && UIApplication.shared.applicationState == .active

        if let index = conversations.firstIndex(where: { $0.id == conversationId }) {
            var conversation = conversations[index]
            conversation.lastMessage = LastMessage(
                type: message.type,
                content: message.content ?? "",
                senderId: senderId,
                createdAt: message.createdAt,
                senderName: message.senderGroupNickname ?? message.sender?.nickname ?? (senderId == myId ? me?.nickname : nil),
                senderVipLevel: message.senderVipLevel,
                senderPretty: message.senderPretty,
                recalled: message.recalled ?? false
            )
            conversation.updatedAt = message.createdAt
            if !isCurrent && senderId != myId {
                conversation.unreadCount = conversation.unread + 1
            }
            conversations.remove(at: index)
            let insertIndex = conversations.firstIndex(where: { !$0.isPinned }) ?? conversations.count
            conversations.insert(conversation, at: insertIndex)
            sortConversations()
            saveConversations()
        } else {
            Task { await refreshConversations() }
        }

        NotificationCenter.default.post(
            name: .ocNewMessage,
            object: nil,
            userInfo: ["message": message]
        )

        if !isCurrent && senderId != myId {
            let conversation = conversations.first(where: { $0.id == conversationId })
            notifyLocalMessage(message, conversation: conversation)
        }
    }

    private func notifyLocalMessage(_ message: Message, conversation: Conversation?) {
        guard conversation?.isMuted != true else { return }
        let preview = Format.messagePreview(ChatMessage.from(message))
        let title: String
        let body: String
        if conversation?.isGroup == true {
            title = conversation?.title ?? "群聊消息"
            let sender = message.sender?.nickname ?? "群成员"
            body = "\(sender)：\(preview)"
        } else {
            title = conversation?.title ?? message.sender?.nickname ?? "新消息"
            body = preview
        }
        LocalNotifier.shared.show(
            title: title,
            body: body,
            identifier: "message-\(message.conversationId ?? 0)-\(message.id)",
            conversationId: message.conversationId ?? conversation?.id
        )
    }

    private func updateGroup(_ group: Group) {
        for index in conversations.indices where conversations[index].groupId == group.id {
            conversations[index].title = group.name
            conversations[index].avatar = group.avatar
            conversations[index].memberCount = group.memberCount
            conversations[index].groupVipLevel = group.vipLevel
            conversations[index].groupVipExpireAt = group.vipExpireAt
            conversations[index].groupPretty = group.hasPrettyId
            conversations[index].groupHasPretty = group.hasPrettyId
            conversations[index].groupPrettyId = group.prettyNumber
            conversations[index].allMuted = group.allMuted
            conversations[index].groupNo = group.groupNo
        }
        sortConversations()
        saveConversations()
        NotificationCenter.default.post(
            name: .ocGroupChanged,
            object: nil,
            userInfo: ["group": group]
        )
    }

    /// 群昵称变更：先同步会话列表最后一条消息的发送者展示名，再通知聊天页/群资料页刷新成员。
    private func applyGroupMemberNickname(groupId: Int, member: GroupMember) {
        let displayName = member.displayName
        var changed = false
        for index in conversations.indices where conversations[index].isGroup
            && conversations[index].groupId == groupId
            && conversations[index].lastMessage?.senderId == member.user.id {
            if conversations[index].lastMessage?.senderName != displayName {
                conversations[index].lastMessage?.senderName = displayName
                changed = true
            }
        }
        if changed {
            saveConversations()
        }
    }

    private func changeGroupMemberCount(_ groupId: Int, delta: Int) {
        for index in conversations.indices where conversations[index].groupId == groupId {
            let count = max(0, (conversations[index].memberCount ?? 1) + delta)
            conversations[index].memberCount = count
        }
        saveConversations()
        NotificationCenter.default.post(
            name: .ocGroupChanged,
            object: nil,
            userInfo: ["groupId": groupId]
        )
    }

    private func decode<T: Decodable>(_ type: T.Type, from object: Any?) -> T? {
        guard let object, JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private func int64Value(_ value: Any?) -> Int64 {
        if let int = value as? Int64 { return int }
        if let int = value as? Int { return Int64(int) }
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) ?? 0 }
        return 0
    }

    private func userInfo(_ dictionary: [String: Any]) -> [AnyHashable: Any] {
        var info: [AnyHashable: Any] = [:]
        for (key, value) in dictionary {
            info[key] = value
        }
        return info
    }

    // MARK: - 通话（真实信令 + LiveKit 媒体）

    /// 个人通话：先本地进入呼出态，接口成功后再用服务端 call 覆盖；失败则结束展示。
    @discardableResult
    func startCall(conversation: Conversation, kind: String) -> Bool {
        guard me != nil, !conversation.isGroup else { return false }
        if let session = callSession, session.phase != .ended {
            showToast("当前正在通话中")
            return false
        }
        guard let peerId = conversation.peerId, peerId > 0 else {
            showToast("无法发起通话")
            return false
        }
        let media = CallMediaKind(raw: kind)
        let session = CallSession(
            localId: UUID(),
            call: Call(
                id: 0,
                conversationId: conversation.id,
                callerId: me?.id,
                calleeId: peerId,
                kind: media.rawValue,
                status: CallStatus.ringing.rawValue,
                createdAt: nowMillis()
            ),
            phase: .outgoing,
            isCaller: true,
            peerName: conversation.title,
            peerAvatar: conversation.avatar,
            startedAt: Date()
        )
        callSession = session
        CallTonePlayer.shared.play(.ringback)
        scheduleCallTimeout()
        let localId = session.localId
        Task {
            do {
                let response = try await APIClient.shared.startCall(peerId: peerId, kind: media.rawValue)
                guard var current = callSession, current.localId == localId else {
                    // 会话已被替换/清除：补发挂断，避免对端继续振铃。
                    if response.call.id > 0 {
                        _ = try? await APIClient.shared.endCall(id: response.call.id)
                    }
                    return
                }
                if current.phase == .ended {
                    // 响应前已取消：服务端已建单，需要补发挂断。
                    if response.call.id > 0 {
                        _ = try? await APIClient.shared.endCall(id: response.call.id)
                    }
                    return
                }
                current.call = response.call
                current.sfu = response.sfu ?? current.sfu
                current.busy = false
                callSession = current
                switch response.call.callStatus {
                case .active:
                    applyCallAccepted(response.call, sfu: response.sfu)
                case .rejected:
                    finishCall(.declined)
                case .ended, .canceled:
                    finishCall(.canceled)
                case .missed:
                    finishCall(.missed, text: "无人接听")
                case .ringing:
                    break
                }
                // 极端时序：对端在 /calls 响应回来前就接听，先按仅信令接通。
                // 拿到自己的 sfu 后补建媒体连接，避免整通电话没有声音。
                if callSession?.localId == localId,
                   callSession?.phase == .connected,
                   !callMedia.isConnected,
                   response.sfu?.isEnabled == true {
                    await beginCallMedia(localId: localId)
                }
            } catch {
                guard let current = callSession, current.localId == localId, current.phase == .outgoing else { return }
                finishCall(.failed, text: callErrorMessage(error, fallback: "呼叫失败"))
            }
        }
        return true
    }

    func acceptIncomingCall() {
        guard var session = callSession, session.phase == .incoming, !session.busy else { return }
        let callId = session.call.id
        guard callId > 0 else {
            finishCall(.failed, text: "接听失败")
            return
        }
        session.busy = true
        callSession = session
        let localId = session.localId
        Task {
            do {
                let response = try await APIClient.shared.acceptCall(id: callId)
                guard var current = callSession, current.localId == localId, current.phase == .incoming else { return }
                current.call = response.call
                current.call.status = CallStatus.active.rawValue
                current.sfu = response.sfu ?? current.sfu
                current.busy = false
                callSession = current
                callTimeoutTask?.cancel()
                callTimeoutTask = nil
                CallTonePlayer.shared.stop()
                OCHaptics.impact(.light)
                await beginCallMedia(localId: localId)
            } catch {
                guard var current = callSession, current.localId == localId, current.phase == .incoming else { return }
                current.busy = false
                callSession = current
                showErrorToast(error, fallback: "接听失败")
                if isCallGone(error) {
                    finishCall(.missed, text: "通话已结束")
                }
            }
        }
    }

    func rejectIncomingCall() {
        guard let session = callSession, session.phase == .incoming else { return }
        let callId = session.call.id
        finishCall(.rejected)
        if callId > 0 {
            Task { _ = try? await APIClient.shared.rejectCall(id: callId) }
        }
    }

    /// 挂断 / 呼出中取消：结束后由 WS 或接口通知对端。
    func endCall() {
        guard let session = callSession, session.phase != .ended else { return }
        let callId = session.call.id
        let wasRinging = session.phase == .outgoing || session.phase == .connecting
        finishCall(wasRinging ? .canceled : .completed)
        if callId > 0 {
            Task { _ = try? await APIClient.shared.endCall(id: callId) }
        }
    }

    func toggleCallMute() {
        guard var session = callSession, session.phase == .connected else { return }
        session.muted.toggle()
        callSession = session
        // 仅信令通话没有媒体层，保持原有本地开关行为。
        if callMedia.isConnected {
            callMedia.setMicrophone(enabled: !session.muted)
        }
    }

    func toggleCallSpeaker() {
        guard var session = callSession, session.phase == .connected else { return }
        session.speakerOn.toggle()
        callSession = session
        if callMedia.isConnected {
            callMedia.setSpeaker(on: session.speakerOn)
        }
    }

    /// 视频通话前后摄像头切换。
    func switchCallCamera() {
        guard let session = callSession, session.media == .video, session.phase == .connected else { return }
        callMedia.switchCamera()
    }

    /// 仅允许关闭已结束的通话展示，避免误关进行中的通话。
    func dismissCallUI() {
        guard callSession?.phase == .ended else { return }
        callSession = nil
        Task { await callMedia.disconnect() }
    }

    /// 群通话：服务端创建 kind=call 会话并广播系统消息，返回 SFU 连接信息供发起者直接进房。
    @discardableResult
    func startGroupCall(groupId: Int, kind: String = "voice") async -> GroupMeetingStartResponse? {
        guard me != nil else { return nil }
        guard groupId > 0 else {
            showToast("群信息异常")
            return nil
        }
        do {
            let response = try await APIClient.shared.startGroupCall(groupId: groupId, kind: kind)
            await refreshConversations()
            NotificationCenter.default.post(
                name: .ocGroupCallStarted,
                object: nil,
                userInfo: ["groupId": groupId, "kind": kind]
            )
            return response
        } catch {
            showErrorToast(error, fallback: "发起群通话失败")
            return nil
        }
    }

    /// 启动/重连后补拉未接来电；已有通话时自动拒接新的来电。
    func refreshPendingCalls(force: Bool = false) async {
        guard me != nil, !isBanned else { return }
        if !force, let fetchedAt = pendingCallsFetchedAt,
           Date().timeIntervalSince(fetchedAt) < 5 {
            return
        }
        pendingCallsFetchedAt = Date()
        do {
            let response = try await APIClient.shared.pendingCalls()
            guard me != nil, !isBanned else { return }
            let myId = me?.id ?? 0
            let pending = response.calls
                .filter { $0.isPending && ($0.calleeId ?? 0) == myId && isFreshPendingCall($0) }
                .sorted { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
            guard let call = pending.first else { return }
            presentIncomingCall(call, fromUser: nil, conversationId: call.conversationId, sfu: nil)
        } catch {
            // 补拉失败不打扰用户，下次重连再试。
        }
    }

    private func presentIncomingCall(_ call: Call, fromUser: User?, conversationId: Int?, sfu: SfuInfo?) {
        guard me != nil else { return }
        // 自己其他设备发起的呼叫不回显为来电。
        if let myId = me?.id, (call.callerId ?? 0) == myId { return }
        if let session = callSession, session.phase != .ended {
            if call.id > 0 {
                Task { _ = try? await APIClient.shared.rejectCall(id: call.id) }
            }
            showToast("当前通话中，已自动拒接来电")
            return
        }
        let peerId = call.callerId ?? fromUser?.id ?? 0
        let info = peerInfo(userId: peerId, conversationId: conversationId ?? call.conversationId)
        var session = CallSession(
            localId: UUID(),
            call: call,
            sfu: sfu,
            phase: .incoming,
            isCaller: false,
            peerName: fromUser?.displayName ?? info.name,
            peerAvatar: fromUser?.avatar ?? info.avatar,
            startedAt: Date()
        )
        if let cid = conversationId ?? call.conversationId {
            session.call.conversationId = cid
        }
        callSession = session
        CallTonePlayer.shared.play(.ringtone)
        scheduleCallTimeout()
        OCHaptics.impact(.medium)
    }

    /// 振铃 60 秒无人处理时自动收尾，并同步服务端状态。
    private func scheduleCallTimeout() {
        callTimeoutTask?.cancel()
        let localId = callSession?.localId
        callTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled,
                  let self,
                  let session = self.callSession,
                  session.localId == localId else { return }
            switch session.phase {
            case .outgoing:
                self.finishCall(.missed, text: "无人接听")
                if session.call.id > 0 {
                    Task { _ = try? await APIClient.shared.endCall(id: session.call.id) }
                }
            case .incoming:
                self.finishCall(.missed, text: "未接听")
                if session.call.id > 0 {
                    Task { _ = try? await APIClient.shared.rejectCall(id: session.call.id) }
                }
            default:
                break
            }
        }
    }

    /// 已接通后 SFU 断线：结束会话并按失败写记录。
    private func handleMediaConnectionLost(_ message: String) {
        guard let session = callSession, session.phase == .connected else { return }
        let callId = session.call.id
        finishCall(.failed, text: message)
        if callId > 0 {
            Task { _ = try? await APIClient.shared.endCall(id: callId) }
        }
    }

    /// 结束态短暂展示后自动关闭（失败态停留更久），并刷新会话里的通话系统消息。
    private func finishCall(_ outcome: CallOutcome, text: String? = nil, durationSeconds: Int? = nil) {
        guard var session = callSession, session.phase != .ended else { return }
        callTimeoutTask?.cancel()
        callTimeoutTask = nil
        CallTonePlayer.shared.stop()
        Task { await callMedia.disconnect() }
        let resolvedDuration = durationSeconds ?? (session.connectedAt != nil ? session.elapsedSeconds : nil)
        session.phase = .ended
        session.endText = text ?? outcome.title
        session.endedAt = Date()
        session.durationSeconds = resolvedDuration
        session.busy = false
        callSession = session
        let localId = session.localId
        let conversationId = session.conversationId
        let hold: UInt64 = outcome == .failed ? 2_200_000_000 : 1_100_000_000
        Task {
            try? await Task.sleep(nanoseconds: hold)
            guard let current = callSession, current.localId == localId, current.phase == .ended else { return }
            callSession = nil
            if let conversationId {
                NotificationCenter.default.post(
                    name: .ocCallFinished,
                    object: nil,
                    userInfo: ["conversationId": conversationId]
                )
            }
            await refreshConversations()
        }
    }

    private func handleCallEvent(_ type: String, _ data: [String: Any]) {
        switch type {
        case "call.incoming":
            guard let payload = decode(CallIncomingPayload.self, from: data) else { return }
            presentIncomingCall(
                payload.call,
                fromUser: payload.fromUser,
                conversationId: payload.conversationId,
                sfu: payload.sfu
            )
        case "call.accepted":
            guard let payload = decode(CallUpdatePayload.self, from: data) else { return }
            applyCallAccepted(payload.call, sfu: payload.sfu)
        case "call.rejected":
            guard let payload = decode(CallUpdatePayload.self, from: data),
                  let session = callSession,
                  payload.call.id > 0,
                  session.call.id == payload.call.id else { return }
            finishCall(session.isCaller ? .declined : .rejected)
        case "call.ended":
            guard let payload = decode(CallUpdatePayload.self, from: data),
                  let session = callSession,
                  payload.call.id > 0,
                  session.call.id == payload.call.id else { return }
            let text = session.connectedAt == nil && session.phase != .connecting
                ? "对方已取消"
                : "通话结束"
            finishCall(.completed, text: text, durationSeconds: payload.durationSeconds)
        case "call.missed":
            let incoming = decode(CallUpdatePayload.self, from: data)?.call ?? decode(Call.self, from: data)
            guard let call = incoming,
                  let session = callSession,
                  call.id > 0,
                  session.call.id == call.id else { return }
            finishCall(.missed, text: session.isCaller ? "无人接听" : "未接听")
        default:
            break
        }
    }

    private func applyCallAccepted(_ call: Call, sfu: SfuInfo?) {
        guard var session = callSession,
              call.id > 0,
              session.call.id == call.id,
              session.phase == .outgoing || session.phase == .incoming else { return }
        session.call = call
        session.call.status = CallStatus.active.rawValue
        if let sfu { session.sfu = sfu }
        session.busy = false
        callSession = session
        callTimeoutTask?.cancel()
        callTimeoutTask = nil
        CallTonePlayer.shared.stop()
        OCHaptics.impact(.medium)
        let localId = session.localId
        Task { await beginCallMedia(localId: localId) }
    }

    /// 信令已接通后再连 SFU。媒体连上之前保持 `.connecting`，避免伪接通。
    private func beginCallMedia(localId: UUID) async {
        guard var session = callSession,
              session.localId == localId else { return }
        // 正常从振铃进入；也允许「先按仅信令接通、随后补到 token」时再连一次媒体。
        guard session.phase == .outgoing
            || session.phase == .incoming
            || (session.phase == .connected && !callMedia.isConnected) else { return }

        // 后端未配置媒体服务：保留原有纯信令通话能力，只提示配置缺失。
        guard let sfu = session.sfu, sfu.isEnabled else {
            session.phase = .connected
            session.connectedAt = Date()
            session.busy = false
            callSession = session
            showToast("媒体服务未配置")
            return
        }

        session.phase = .connecting
        session.busy = false
        session.connectedAt = nil
        callSession = session

        let connected = await callMedia.connect(
            sfu: sfu,
            kind: session.media,
            speakerOn: session.speakerOn
        )

        // 连接期间被挂断/替换：媒体层必须收掉，不能留在后台。
        guard var current = callSession,
              current.localId == localId,
              current.phase == .connecting else {
            await callMedia.disconnect()
            return
        }

        guard connected else {
            let text = callMedia.lastError ?? "通话连接失败"
            if text.contains("麦克风权限") {
                permissionAlertText = "语音和视频通话需要使用麦克风，请在系统设置中允许橘子聊访问麦克风。"
            } else if text.contains("相机权限") {
                permissionAlertText = "视频通话需要使用相机，请在系统设置中允许橘子聊访问相机。"
            }
            let callId = current.call.id
            finishCall(.failed, text: text)
            if callId > 0 {
                _ = try? await APIClient.shared.endCall(id: callId)
            }
            return
        }

        current.phase = .connected
        current.connectedAt = Date()
        current.muted = callMedia.microphoneMuted
        current.busy = false
        callSession = current
        OCHaptics.impact(.medium)
    }

    private func handleGroupCallStarted(_ data: [String: Any]) {
        guard let payload = decode(GroupCallStartedPayload.self, from: data) else {
            Task { await refreshConversations() }
            return
        }
        NotificationCenter.default.post(
            name: .ocGroupCallStarted,
            object: nil,
            userInfo: ["groupId": payload.groupId, "kind": payload.kind ?? "voice"]
        )
        Task { await refreshConversations() }
    }

    /// 群会议/群通话结束：服务端已落一条时长系统消息，广播给客户端刷新会话与直播入口。
    private func handleGroupSessionEnded(_ type: String, _ data: [String: Any]) {
        let payload = decode(GroupSessionEndedPayload.self, from: data)
        let kind = payload?.meeting?.kind ?? (type.contains("call") ? "call" : "meeting")
        NotificationCenter.default.post(
            name: .ocGroupSessionEnded,
            object: nil,
            userInfo: [
                "groupId": payload?.groupId ?? intValue(data["groupId"]) ?? 0,
                "meetingId": payload?.meetingId ?? intValue(data["meetingId"]) ?? 0,
                "kind": kind
            ]
        )
        Task { await refreshConversations() }
    }

    private func peerInfo(userId: Int, conversationId: Int?) -> (name: String, avatar: String?) {
        if let conversationId,
           let conversation = conversations.first(where: { $0.id == conversationId }) {
            return (conversation.title, conversation.avatar)
        }
        if userId > 0,
           let friend = friends.first(where: { $0.user.id == userId }) {
            let remark = (friend.remark ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (remark.isEmpty ? friend.user.displayName : remark, friend.user.avatar)
        }
        return ("橘子用户", nil)
    }

    private func isFreshPendingCall(_ call: Call) -> Bool {
        guard let createdAt = call.createdAt, createdAt > 0 else { return true }
        let millis: Int64 = createdAt < 100_000_000_000 ? createdAt * 1000 : createdAt
        return nowMillis() - millis < 120_000
    }

    private func isCallGone(_ error: Error) -> Bool {
        guard let apiError = error as? ApiError, let code = apiError.code else { return false }
        let key = code.uppercased()
        return key.contains("NOT_FOUND")
            || key.contains("ENDED")
            || key.contains("INVALID")
            || key.contains("CONFLICT")
    }

    private func callErrorMessage(_ error: Error, fallback: String) -> String {
        guard let apiError = error as? ApiError else { return fallback }
        switch apiError {
        case .network:
            return "网络异常，呼叫失败"
        case .unauthorized:
            return fallback
        default:
            return apiError.message
        }
    }

    private func nowMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    // MARK: - 轻提示

    func showToast(_ text: String) {
        let token = UUID()
        toastToken = token
        withAnimation(.easeInOut(duration: 0.18)) {
            toast = text
        }
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if toastToken == token {
                withAnimation(.easeInOut(duration: 0.18)) {
                    toast = nil
                }
            }
        }
    }

    /// 接口错误统一提示：优先展示服务端文案（如 403 GROUP_MEMBERS_HIDDEN）。
    func showErrorToast(_ error: Error, fallback: String) {
        if let apiError = error as? ApiError {
            if case .unauthorized = apiError { return }
            showToast(apiError.message)
            return
        }
        showToast(fallback)
    }
}
