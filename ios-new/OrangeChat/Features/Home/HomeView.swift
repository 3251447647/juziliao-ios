import SwiftUI
import UIKit
import UserNotifications

// MARK: - 行模型

/// 会话列表行：所有文案/配色/徽章在数据变化时算一次，body 只做渲染。
private struct HomeRow: Identifiable {
    let id: Int
    let title: String
    let avatar: String?
    let isGroup: Bool
    let vipLevel: Int
    let pretty: Bool
    let groupPretty: Bool
    let orangeId: String
    let titleColor: Color
    let preview: String
    let draft: String?
    let time: String
    let unread: Int
    let muted: Bool
    let pinned: Bool
}

private enum HomeRowBuilder {
    static func build(
        _ list: [Conversation],
        meId: Int,
        drafts: [Int: String]
    ) -> [HomeRow] {
        list.map { conversation in
            let isGroup = conversation.isGroup
            let vipLevel = isGroup ? 0 : conversation.effectivePeerVipLevel
            let groupPrettyOn = isGroup && hasGroupPretty(conversation)
            let pretty = isGroup ? groupPrettyOn : (conversation.peerPretty ?? false)
            let orangeId = (conversation.peerOrangeId ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let timeSource = conversation.lastMessage?.createdAt ?? conversation.updatedAt
            // Android：群靓号优先 GroupPrettyPurple；单聊走 PremiumName（靓号红 > 会员等级色 > TextMain）。
            let titleColor: Color
            if isGroup {
                titleColor = groupPrettyOn ? OCTheme.groupPrettyPurple : OCTheme.text
            } else {
                titleColor = OCTheme.nicknameColor(
                    vipLevel: vipLevel,
                    pretty: pretty,
                    fallback: OCTheme.text
                )
            }
            let draft = (drafts[conversation.id] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return HomeRow(
                id: conversation.id,
                title: conversation.displayTitle,
                avatar: conversation.avatar,
                isGroup: isGroup,
                vipLevel: vipLevel,
                pretty: pretty,
                groupPretty: groupPrettyOn,
                orangeId: orangeId,
                titleColor: titleColor,
                preview: preview(conversation, meId: meId),
                draft: draft.isEmpty ? nil : draft,
                time: TimeText.list(timeSource),
                unread: conversation.unread,
                muted: conversation.isMuted,
                pinned: conversation.isPinned
            )
        }
    }

    /// Android `Conversation.groupHasPretty` = isGroup && (groupPretty || groupPrettyId 非空)。
    private static func hasGroupPretty(_ conversation: Conversation) -> Bool {
        if conversation.groupPretty == true || conversation.groupHasPretty == true { return true }
        let prettyId = (conversation.groupPrettyId ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !prettyId.isEmpty
    }

    /// 与 Android `Conversation.lastPreview(myId)` 顺序一致：撤回 > 系统 > 我： > 群成员： > 原文。
    private static func preview(_ conversation: Conversation, meId: Int) -> String {
        guard let last = conversation.lastMessage else { return "" }
        let body = last.isRecalled ? "[消息已撤回]" : last.previewText
        if last.isRecalled { return body }
        // Android 只对 SYSTEM 直出正文；群公告是卡片消息（type=text + 前缀），走发送人分支。
        if last.type == "system" { return body }
        let senderId = last.senderId ?? 0
        if senderId != 0 && senderId == meId { return "我：" + body }
        if conversation.isGroup && senderId != 0 {
            let name = (last.senderName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (name.isEmpty ? "群成员" : name) + "：" + body
        }
        return body
    }
}

// MARK: - 首页

/// 消息 Tab：完全对齐 Android `HomeScreen.kt`。
///
/// 结构 = 自定义顶栏（56 高、白底、居中标题、右侧搜索 / ＋）
///      + 列表（顶部 4、底部 10、每行 12 横向 + 3 纵向、16 圆角白卡）。
/// 顶部公告 → 通知未开启横幅 → 骨架 / 错误 / 空态 / 会话行，与 Android 的 LazyColumn 顺序一致。
@MainActor
struct HomeView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var router = ChatRouter.shared
    @State private var swipe: HomeSwipeState = HomeSwipeState()
    @Environment(\.scenePhase) private var scenePhase

    @State private var rows: [HomeRow] = []
    @State private var initialLoading = true
    @State private var loadError: String?
    @State private var draftMap: [Int: String] = [:]

    @State private var plusOpen = false
    @State private var markAllReadDialog = false
    @State private var markingAllRead = false
    @State private var actionTarget: Conversation?
    @State private var deleteTarget: Conversation?

    @State private var route: HomeRoute?
    @State private var routeOpen = false
    @State private var showScanner = false
    @State private var resolvingGroup = false
    @State private var showAnnouncementDetail = false

    @State private var announcementDismissed = false

    @State private var notifyEnabled = false
    @State private var notifyBannerDismissed = false

    private var meId: Int { app.me?.id ?? 0 }

    private var announcementText: String {
        (app.publicConfig?.announcement ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var skeletonVisible: Bool {
        initialLoading && app.conversations.isEmpty && loadError == nil
    }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                topBar
                listArea
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if plusOpen {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { plusOpen = false }
                plusMenu
                    .padding(.top, 46)
                    .transition(.opacity)
            }
        }
        .background(OCTheme.cream)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $routeOpen) {
            if let current = route {
                routeDestination(current)
            }
        }
        .sheet(isPresented: $showScanner) {
            ScannerView(
                onResult: { code in
                    // 识别失败时留在扫码页继续扫，否则扫到普通二维码就只能重开。
                    if handleScan(code) { showScanner = false }
                },
                onCancel: { showScanner = false }
            )
        }
        .alert("全部标记已读", isPresented: $markAllReadDialog) {
            Button("取消", role: .cancel) {}
            Button("全部已读") { performMarkAllRead() }
        } message: {
            Text("将把所有会话的未读消息标记为已读，未读提醒会被清除。")
        }
        .alert(
            "删除会话",
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            presenting: deleteTarget
        ) { conversation in
            Button("取消", role: .cancel) { deleteTarget = nil }
            Button("删除", role: .destructive) { deleteConversation(conversation) }
        } message: { _ in
            Text("删除后会话将从列表移除，聊天记录不再显示。")
        }
        .sheet(item: $actionTarget) { conversation in
            ConversationActionsSheet(
                conversation: conversation,
                onTogglePinned: {
                    togglePinned(conversation.id)
                    actionTarget = nil
                },
                onToggleMuted: {
                    toggleMuted(conversation.id)
                    actionTarget = nil
                },
                onDelete: {
                    actionTarget = nil
                    deleteTarget = conversation
                }
            )
            .presentationDetents([.height(372)])
            .presentationDragIndicator(.visible)
        }
        .overlay {
            if showAnnouncementDetail {
                AnnouncementDetailCard(
                    text: announcementText,
                    onClose: {
                        showAnnouncementDetail = false
                        dismissAnnouncement()
                    },
                    onDismissOverlay: { showAnnouncementDetail = false }
                )
            }
        }
        .onChange(of: app.conversations) { _ in rebuildRows() }
        .onAppear { handleAppear() }
        .onChange(of: meId) { _ in rebuildRows() }
        .onChange(of: announcementText) { _ in refreshAnnouncementState() }
        .onChange(of: app.publicConfig?.version) { _ in refreshAnnouncementState() }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            refreshNoticeAuth()
            reloadDrafts()
            Task { await app.resume() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocOpenConversation)) { note in
            if let id = note.userInfo?["conversationId"] as? Int, id > 0 {
                open(id)
            }
        }
        .onChange(of: routeOpen) { open in
            guard !open else { return }
            // 返回时保留 route 快照（置空会让正在退场的页面变成空视图），只做草稿刷新。
            if route?.isChat == true { reloadDrafts() }
        }
        .onChange(of: router.conversationId) { value in
            guard let id = value, id > 0 else { return }
            plusOpen = false
            openRoute(.chat(id))
            // 取走后清空，保证再次点同一个会话时 ChatRouter 仍能触发导航。
            router.conversationId = nil
        }
    }

    // MARK: 顶栏

    /// Android `PageScaffold` + `AppTopBar`：复用统一顶栏（白底 56 高、标题 17 SemiBold 居中、
    /// 右侧搜索 / ＋、底部 0.5 分割线），背景向上盖住状态栏，与 Android statusBarColor=White 一致。
    private var topBar: some View {
        OCAppTopBar(title: "橘子聊") {
            homeBarButton(
                icon: "magnifyingglass",
                label: "搜索",
                action: { openRoute(.search) }
            )
            homeBarButton(
                icon: "plus",
                label: "更多",
                action: { plusOpen.toggle() }
            )
        }
        .background(OCTheme.card.ignoresSafeArea(edges: .top))
    }

    /// Android IconButton：48 触摸区、24 图标、TextMain 着色。
    private func homeBarButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(OCFont.iconXLarge)
                .foregroundColor(OCTheme.text)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func routeDestination(_ current: HomeRoute) -> some View {
        switch current {
        case .chat(let id):
            ChatView(conversationId: id)
        case .search:
            GlobalSearchView()
        case .createGroup:
            CreateGroupView()
        case .addFriend:
            AddFriendView()
        case .user(let id):
            UserProfileView(userId: id)
        case .group(let target):
            if target.needsApply {
                GroupApplyView(groupId: target.id)
            } else {
                GroupProfileView(groupId: target.id)
            }
        }
    }

    // MARK: 列表

    private var listArea: some View {
        ZStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 4)

                    if !announcementText.isEmpty && !announcementDismissed {
                        announcementCard(announcementText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 3)
                    }

                    if !notifyEnabled && !notifyBannerDismissed {
                        NotificationOffBanner(
                            onOpenSettings: {
                                OCPushAuthorization.openSettings()
                                notifyBannerDismissed = true
                            },
                            onDismiss: { notifyBannerDismissed = true }
                        )
                    }

                    mainContent

                    // Android contentPadding bottom 10 + 末尾 Spacer 14。
                    Color.clear.frame(height: 24)
                }
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await refreshPull() }
            .background(OCTheme.cream)

            if skeletonVisible {
                HomeListSkeleton(rows: 7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(OCTheme.cream)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var mainContent: some View {
        if skeletonVisible {
            Color.clear.frame(height: 4)
        } else if let error = loadError, app.conversations.isEmpty {
            HomeErrorState(message: error) { retryInitial() }
                .frame(maxWidth: .infinity)
                .frame(height: 280)
        } else if app.conversations.isEmpty {
            HomeEmptyState {
                MainTabRouter.shared.select(.contacts)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 300)
        } else {
            ForEach(rows) { row in
                HomeConversationRow(
                    row: row,
                    progress: swipe.progress(for: row.id),
                    onOpen: { open(row.id) },
                    onLongPress: { longPress(row.id) },
                    onStartDrag: {
                        plusOpen = false
                        swipe.beginDrag(row.id)
                    },
                    onTranslate: { translation in
                        swipe.drag(row.id, translation: translation)
                    },
                    onEndDrag: {
                        swipe.endDrag(row.id)
                    },
                    onCollapse: {
                        swipe.collapse(row.id)
                    },
                    onTogglePinned: { togglePinned(row.id) },
                    onToggleMuted: { toggleMuted(row.id) },
                    onDelete: {
                        if let conversation = app.conversation(id: row.id) {
                            deleteTarget = conversation
                        }
                    }
                )
            }
        }
    }

    // MARK: 公告卡

    /// Android `AnnouncementCard`：白卡 + 1 奶油描边，26 圆角图标块（Campaign），
    /// 点正文进详情、右上角 × 单独关闭。
    private func announcementCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Button {
                showAnnouncementDetail = true
            } label: {
                HStack(alignment: .top, spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(OCTheme.orangeSoft)
                        Image(systemName: "megaphone.fill")
                            .font(OCFont.regular(16))
                            .foregroundColor(OCTheme.orange)
                    }
                    .frame(width: 26, height: 26)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("公告")
                            .font(OCFont.bodyCompactSemibold)
                            .foregroundColor(OCTheme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(text)
                            .font(OCFont.bodySmall)
                            .foregroundColor(OCTheme.secondaryText)
                            .lineSpacing(OCLineHeight.bodySmall)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                dismissAnnouncement()
            } label: {
                Image(systemName: "xmark")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭公告")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous)
                .stroke(OCTheme.creamBorder, lineWidth: 1)
        )
    }

    // MARK: ＋ 菜单

    /// Android `HomePlusMenu`：锚在顶栏 ＋ 下方（偏移 -6 / 42），指向右上的小三角，
    /// 170 宽、圆角 16、MenuOverlay 底色，4 项 + 0.5 分割线。
    private var plusMenu: some View {
        VStack(alignment: .trailing, spacing: 0) {
            PlusMenuArrow()
                .fill(OCTheme.menuOverlay)
                .frame(width: 16, height: 8)
                .padding(.trailing, 10)

            VStack(spacing: 0) {
                plusMenuItem(icon: "person.2", label: "发起群聊") {
                    plusOpen = false
                    openRoute(.createGroup)
                }
                plusMenuDivider
                plusMenuItem(icon: "person.badge.plus", label: "添加朋友") {
                    plusOpen = false
                    openRoute(.addFriend)
                }
                plusMenuDivider
                plusMenuItem(icon: "qrcode.viewfinder", label: "扫一扫") {
                    plusOpen = false
                    showScanner = true
                }
                plusMenuDivider
                plusMenuItem(
                    icon: "checkmark.circle",
                    label: "一键已读",
                    loading: markingAllRead,
                    enabled: !markingAllRead
                ) {
                    guard !markingAllRead else { return }
                    plusOpen = false
                    markAllReadDialog = true
                }
            }
            .frame(width: 170)
            .padding(.vertical, 5)
            .background(OCTheme.menuOverlay)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: OCTheme.menuShadow, radius: 16, x: 0, y: 6)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 6)
    }

    private func plusMenuItem(
        icon: String,
        label: String,
        loading: Bool = false,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(OCFont.iconRegular)
                    .foregroundColor(Color.white.opacity(0.92 * (enabled ? 1 : 0.5)))
                    .frame(width: 17)
                Text(label)
                    .font(OCFont.medium(13))
                    .foregroundColor(Color.white.opacity(enabled ? 1 : 0.5))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if loading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.55)
                        .frame(width: 13, height: 13)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || loading)
    }

    private var plusMenuDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(height: 0.5)
            .padding(.horizontal, 12)
    }

    // MARK: 动作

    private func handleAppear() {
        reloadDrafts()
        rebuildRows()
        refreshAnnouncementState()
        refreshNoticeAuth()
        // Android：回首页时检查版本（已检查过则按 10 分钟节流复查）。
        Task { await AppUpdateCenter.shared.refreshIfStale() }
        // Android：首屏刷新最多等 6 秒，超时且无数据时给可重试状态。
        guard initialLoading else { return }
        initialLoading = true
        Task {
            await loadInitial()
            initialLoading = false
        }
    }

    private func retryInitial() {
        loadError = nil
        initialLoading = true
        Task {
            await loadInitial()
            initialLoading = false
        }
    }

    private func loadInitial() async {
        let started = Date()
        await app.refreshConversations()
        guard app.conversations.isEmpty else {
            loadError = nil
            return
        }
        if let error = app.conversationError, !error.isEmpty {
            loadError = error
        } else if Date().timeIntervalSince(started) >= 6 {
            loadError = "网络连接异常，请检查网络后重试"
        }
    }

    private func refreshPull() async {
        await app.refreshConversations()
        if app.conversations.isEmpty {
            loadError = app.conversationError ?? "加载失败，请稍后重试"
        } else if let error = app.conversationError {
            toast(error)
        } else {
            loadError = nil
        }
        // 下拉时顺带取一次最新公告（Android：失败保留上一次）。
        await app.loadPublicConfig(force: true)
        reloadDrafts()
    }

    private func open(_ conversationId: Int) {
        swipe.close()
        plusOpen = false
        app.markConversationRead(conversationId)
        reloadDrafts()
        NavigationRouter.openConversation(conversationId)
    }

    /// 统一入口：先写好目的地快照再打开开关，避免弹回时目的地被置空。
    private func openRoute(_ destination: HomeRoute) {
        // 历史崩溃集中在这一跳之后（点进会话即卡死），留下跳转现场便于下次定位。
        if case .chat(let id) = destination {
            let type = app.conversation(id: id)?.isGroup == true ? "group" : "direct"
            CrashReporter.mark("tapConversation id=\(id) type=\(type)")
        }
        route = destination
        routeOpen = true
    }

    private func longPress(_ conversationId: Int) {
        plusOpen = false
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        guard let conversation = app.conversation(id: conversationId) else { return }
        actionTarget = conversation
    }

    private func togglePinned(_ conversationId: Int) {
        Task {
            guard let current = app.conversation(id: conversationId) else { return }
            await HomeConversationActions.setPinned(conversationId, pinned: !current.isPinned)
        }
    }

    private func toggleMuted(_ conversationId: Int) {
        Task {
            guard let current = app.conversation(id: conversationId) else { return }
            await HomeConversationActions.setMuted(conversationId, muted: !current.isMuted)
        }
    }

    private func deleteConversation(_ conversation: Conversation) {
        deleteTarget = nil
        Task {
            await HomeConversationActions.delete(conversation.id)
        }
    }

    private func performMarkAllRead() {
        guard !markingAllRead else { return }
        markingAllRead = true
        Task {
            let ok = await app.markAllConversationsRead()
            markingAllRead = false
            rebuildRows()
            // Android：成功提示「已全部标记为已读」，失败由 AppState 抛 toast。
            if ok { toast("已全部标记为已读") }
        }
    }

    private func toast(_ text: String) {
        app.showToast(text)
    }

    private func refreshNoticeAuth() {
        Task {
            notifyEnabled = await OCPushAuthorization.isEnabled()
        }
    }

    private func rebuildRows() {
        rows = HomeRowBuilder.build(app.conversations, meId: meId, drafts: draftMap)
    }

    private func reloadDrafts() {
        var loaded: [Int: String] = [:]
        for (conversationId, text) in HomeDraftReader.all() {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { loaded[conversationId] = value }
        }
        draftMap = loaded
        rebuildRows()
    }

    private func refreshAnnouncementState() {
        let text = announcementText
        guard !text.isEmpty else { return }
        let serverVersion = app.publicConfig?.version ?? ""
        let key = HomeAnnouncementStore.key(text: text, serverVersion: serverVersion)
        announcementDismissed = HomeAnnouncementStore.isDismissed(key)
    }

    private func dismissAnnouncement() {
        let text = announcementText
        guard !text.isEmpty else { return }
        let serverVersion = app.publicConfig?.version ?? ""
        let key = HomeAnnouncementStore.key(text: text, serverVersion: serverVersion)
        announcementDismissed = true
        HomeAnnouncementStore.dismiss(key)
    }

    // MARK: 扫码

    /// 返回是否识别成功：失败时调用方不关闭扫码页，用户可继续扫。
    @discardableResult
    private func handleScan(_ code: String) -> Bool {
        let raw = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return false }
        let lowered = raw.lowercased()
        if let id = Self.matchId(lowered, prefix: "juziliao://user/"), id > 0 {
            open(userId: id)
            return true
        }
        if lowered.hasPrefix("juziliao://group/") {
            if let target = Self.matchGroup(lowered) {
                openGroup(target.id, groupNo: target.no)
                return true
            }
        }
        if let number = Self.orangeNumber(in: raw), !number.isEmpty {
            resolveOrangeNumber(number)
            return true
        }
        toast("不是有效的橘子聊二维码")
        return false
    }

    /// 解析 `juziliao://group/<id>[?no=<群号>]`：群号用于私密群扫码放行。
    private static func matchGroup(_ text: String) -> (id: Int, no: String)? {
        let prefix = "juziliao://group/"
        guard text.hasPrefix(prefix) else { return nil }
        var rest = String(text.dropFirst(prefix.count))
        var no = ""
        if let range = rest.range(of: "?no=") {
            no = String(rest[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            rest = String(rest[..<range.lowerBound])
        }
        guard !rest.isEmpty, rest.allSatisfy({ $0.isNumber }), let id = Int(rest), id > 0 else {
            return nil
        }
        return (id, no)
    }

    private static func matchId(_ text: String, prefix: String) -> Int? {
        guard text.hasPrefix(prefix) else { return nil }
        let rest = text.dropFirst(prefix.count)
        guard !rest.isEmpty, rest.allSatisfy({ $0.isNumber }) else { return nil }
        return Int(rest)
    }

    private static func orangeNumber(in raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 5, trimmed.count <= 12, trimmed.allSatisfy({ $0.isNumber }) {
            return trimmed
        }
        let lowered = trimmed.lowercased()
        guard let range = lowered.range(of: "/u/") else { return nil }
        let tail = lowered[range.upperBound...]
        let value = tail.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
        return value.isEmpty ? nil : String(value)
    }

    private func resolveOrangeNumber(_ number: String) {
        Task {
            do {
                let page: UserListResponse = try await APIClient.shared.get(
                    Endpoints.Path.usersSearch,
                    query: ["q": number]
                )
                guard let user = page.users.first(where: { $0.orangeNumber == number }) else {
                    toast("不是有效的橘子聊二维码")
                    return
                }
                open(userId: user.id)
            } catch {
                toast(HomeToastText.message(of: error, fallback: "查询失败，请稍后重试"))
            }
        }
    }

    private func open(userId: Int) {
        guard userId > 0 else { return }
        openRoute(.user(userId))
    }

    /// 群二维码（Android `ScanScreen.resolve`）：已是成员直接进群资料，否则校验后进申请页。
    private func openGroup(_ groupId: Int, groupNo: String = "") {
        guard groupId > 0, !resolvingGroup else { return }
        resolvingGroup = true
        Task {
            defer { resolvingGroup = false }
            do {
                _ = try await GroupService.detail(groupId)
                openRoute(.group(HomeGroupTarget(id: groupId, needsApply: false)))
                return
            } catch {
                if let apiError = error as? APIClientError, apiError.isCancelled || apiError.isUnauthorized {
                    return
                }
            }
            do {
                let preview = try await GroupService.preview(groupId, groupNo: groupNo)
                guard !preview.banned else {
                    toast("群聊不存在或无法加入")
                    return
                }
                openRoute(.group(HomeGroupTarget(id: groupId, needsApply: true)))
            } catch {
                if let apiError = error as? APIClientError, apiError.isCancelled || apiError.isUnauthorized {
                    return
                }
                toast("群聊不存在或无法加入")
            }
        }
    }
}

/// 首页唯一的导航路由：一个 navigationDestination 承载全部跳转，
/// 避免多个 `navigationDestination(isPresented:)` 挂在同一导航栈上互相干扰。
private enum HomeRoute: Identifiable {
    case chat(Int)
    case search
    case createGroup
    case addFriend
    case user(Int)
    case group(HomeGroupTarget)

    var id: String {
        switch self {
        case .chat(let id): return "chat-\(id)"
        case .search: return "search"
        case .createGroup: return "createGroup"
        case .addFriend: return "addFriend"
        case .user(let id): return "user-\(id)"
        case .group(let target): return "group-\(target.id)-\(target.needsApply)"
        }
    }

    var isChat: Bool {
        if case .chat = self { return true }
        return false
    }
}

/// 扫码命中的群：needsApply 为真时进申请页，否则进群资料页。
private struct HomeGroupTarget: Identifiable {
    let id: Int
    let needsApply: Bool
}

// MARK: - 会话行

/// Android `ConversationRow`：48 头像（14 圆角）+ 名称行 + 预览行 + 右侧时间/角标，
/// 整卡横滑露出置顶 / 免打扰 / 删除（各 72 宽），长按进操作面板。
private struct HomeConversationRow: View {
    let row: HomeRow
    let progress: CGFloat
    let onOpen: () -> Void
    let onLongPress: () -> Void
    let onStartDrag: () -> Void
    let onTranslate: (CGFloat) -> Void
    let onEndDrag: () -> Void
    let onCollapse: () -> Void
    let onTogglePinned: () -> Void
    let onToggleMuted: () -> Void
    let onDelete: () -> Void

    private static let actionWidth: CGFloat = 72
    private static let actionTotal: CGFloat = actionWidth * 3

    @GestureState private var dragging = false

    private var translationX: CGFloat {
        -Self.actionTotal * progress
    }

    private var expanded: Bool {
        progress > 0.02
    }

    /// 名称行徽章区：Android 限宽 140，长昵称优先保留宽度、只压缩徽章。
    /// 会员徽章原图 2.91 比例、高 17 → 宽约 50。
    private var badgeContentWidth: CGFloat {
        var width: CGFloat = 0
        if row.groupPretty {
            width += 3 + OCGroupPrettyBadge.contentWidth
        } else {
            if row.vipLevel > 0 { width += 4 + 50 }
            if row.pretty && !row.orangeId.isEmpty { width += 3 + OCCompactPrettyBadge.contentWidth(row.orangeId) }
        }
        if row.muted { width += 4 + 13 }
        return width
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 0) {
                swipeAction(
                    text: row.pinned ? "取消置顶" : "置顶",
                    icon: "pin.fill",
                    background: OCTheme.orangeLight,
                    action: onTogglePinned
                )
                swipeAction(
                    text: row.muted ? "取消免打扰" : "免打扰",
                    icon: "bell.slash.fill",
                    background: OCTheme.swipeMute,
                    action: onToggleMuted
                )
                swipeAction(
                    text: "删除",
                    icon: "trash",
                    background: OCTheme.danger,
                    action: onDelete
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            // Android 底部 Row 的 `.background(CardWhite)`：圆角缺口处露出白底而不是操作色。
            .background(OCTheme.card)

            rowContent
                .background(row.pinned ? OCTheme.pinnedRow : OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                .offset(x: translationX)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .updating($dragging) { _, state, _ in
                            state = true
                        }
                        .onChanged { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            guard abs(dx) > abs(dy) else { return }
                            onStartDrag()
                            onTranslate(dx)
                        }
                        .onEnded { _ in
                            onEndDrag()
                        }
                )
                .onTapGesture {
                    guard !dragging else { return }
                    if expanded {
                        onCollapse()
                    } else {
                        onOpen()
                    }
                }
                .onLongPressGesture(minimumDuration: 0.35) {
                    guard !expanded else { return }
                    onLongPress()
                }
        }
        .frame(maxWidth: .infinity)
        .frame(height: rowHeight)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.vertical, 3)
        .animation(dragging ? nil : .easeOut(duration: 0.16), value: progress)
        .animation(dragging ? nil : .easeOut(duration: 0.16), value: expanded)
    }

    /// 固定行高：48 头像 + 上下 9（Android `padding(vertical = 9.dp)`）。
    private var rowHeight: CGFloat { 66 }


    private var rowContent: some View {
        HStack(spacing: 0) {
            OCAvatar(
                url: row.avatar,
                size: 48,
                corner: OCTheme.avatarRadius,
                name: row.title,
                isGroup: row.isGroup
            )

            VStack(alignment: .leading, spacing: 4) {
                titleLine
                previewLine
            }
            .padding(.leading, 12)
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingInfo
                .padding(.leading, 10)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(minHeight: 66, alignment: .leading)
    }

    private var titleLine: some View {
        HStack(spacing: 0) {
            Text(row.title)
                .font(OCFont.titleMedium)
                .foregroundColor(row.titleColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)

            badgeLine

            Spacer(minLength: 0)
        }
    }

    /// 徽章区限宽 140：长昵称优先保留宽度，只压缩徽章（Android `widthIn(max = 140.dp)`）。
    private var badgeLine: some View {
        HStack(spacing: 0) {
            if row.groupPretty {
                Color.clear.frame(width: 3, height: 1)
                OCGroupPrettyBadge()
                    .fixedSize()
            } else {
                if row.vipLevel > 0 {
                    Color.clear.frame(width: 4, height: 1)
                    OCVipBadge(level: row.vipLevel)
                        .fixedSize()
                }
                if row.pretty && !row.orangeId.isEmpty {
                    Color.clear.frame(width: 3, height: 1)
                    OCCompactPrettyBadge(number: row.orangeId)
                }
            }
            if row.muted {
                Color.clear.frame(width: 4, height: 1)
                Image(systemName: "bell.slash.fill")
                    .font(OCFont.iconSmall)
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: min(140, badgeContentWidth), alignment: .leading)
        .clipped()
    }

    private var previewLine: some View {
        SwiftUI.Group {
            if let draft = row.draft {
                Text("[草稿] " + draft)
                    .font(OCFont.bodyCompact)
                    .foregroundColor(OCTheme.orange)
            } else {
                Text(row.preview.isEmpty ? " " : row.preview)
                    .font(OCFont.bodyCompact)
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var trailingInfo: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(row.time)
                .font(OCFont.captionSmall)
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
            if row.unread > 0 {
                if row.muted {
                    OCBadge(count: 1, muted: true)
                } else {
                    OCBadge(count: row.unread)
                }
            }
        }
        .frame(minWidth: 24, alignment: .trailing)
    }

    private func swipeAction(
        text: String,
        icon: String,
        background: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(OCFont.regular(19))
                    .foregroundColor(.white)
                Text(text)
                    .font(OCFont.labelSmall)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(width: Self.actionWidth)
            .frame(maxHeight: .infinity)
            .background(background)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 横滑协调

/// 会话行横滑状态：全局只允许一行处于展开/拖动，打开另一行时上一行自动收回。
/// 位移换算与 Android `detectHorizontalDragGestures` 一致：
/// 按下时记下起点进度，拖动中按「起点 + 累计位移」算，0.35 阈值决定吸附到展开或收回。
private struct HomeSwipeState {
    /// 每行独立的位移进度（0…1）；0 表示收起，1 表示三个操作全露。
    var progressByRow: [Int: CGFloat] = [:]
    /// 当前手势落在哪一行、起手时的进度。
    var draggingRow: Int?
    var dragBase: CGFloat = 0

    static let actionTotal: CGFloat = 216

    func progress(for id: Int) -> CGFloat {
        min(1, max(0, progressByRow[id] ?? 0))
    }

    mutating func beginDrag(_ id: Int) {
        guard draggingRow != id else { return }
        // 一次只允许一行展开：新行起手时把其它行收回。
        let others = progressByRow.filter { $0.key != id && $0.value > 0 }.map { $0.key }
        if !others.isEmpty {
            withAnimation(.easeOut(duration: 0.16)) {
                for key in others { progressByRow[key] = 0 }
            }
        }
        draggingRow = id
        dragBase = progress(for: id)
    }

    mutating func drag(_ id: Int, translation: CGFloat) {
        guard draggingRow == id else { return }
        let moved = min(Self.actionTotal, max(0, dragBase * Self.actionTotal - translation))
        progressByRow[id] = moved / Self.actionTotal
    }

    /// 松手：超过 35% 吸附到全展开，否则收回（对应 Android onDragEnd）。
    mutating func endDrag(_ id: Int) {
        guard draggingRow == id else { return }
        let expanded = progress(for: id) >= 0.35
        withAnimation(.easeOut(duration: 0.16)) {
            progressByRow[id] = expanded ? 1 : 0
        }
        draggingRow = nil
        dragBase = 0
    }

    /// 点开着的行：直接收回（Android：offsetX < -1 时 closeSwipe）。
    mutating func collapse(_ id: Int) {
        withAnimation(.easeOut(duration: 0.16)) {
            progressByRow[id] = 0
        }
    }

    mutating func close() {
        withAnimation(.easeOut(duration: 0.16)) {
            progressByRow = [:]
        }
        draggingRow = nil
        dragBase = 0
    }
}

// MARK: - 空态 / 错误态 / 骨架屏

/// Android `EmptyState`：96 橙色柔底圆 + 42 图标 + 15 标题 + 12 提示 + 40×? 橙色胶囊按钮。
private struct HomeEmptyState: View {
    let onAction: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(OCTheme.orangeSoft)
                    .frame(width: 96, height: 96)
                Image(systemName: "bubble.left")
                    .font(OCFont.regular(42))
                    .foregroundColor(OCTheme.orange)
            }
            Color.clear.frame(height: 18)
            Text("还没有聊天，去找朋友聊聊吧")
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Color.clear.frame(height: 6)
            Text("新的消息会出现在这里")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
            Color.clear.frame(height: 14)
            Button(action: onAction) {
                Text("去通讯录")
                    .font(OCFont.regular(14))
                    .foregroundColor(.white)
                    .frame(height: 40)
                    .padding(.horizontal, 22)
                    .background(OCTheme.orange)
                    .clipShape(Capsule())
            }
            .buttonStyle(OCPressButtonStyle())
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }
}

/// Android `ErrorState`：42 灰色图标 + 13 文案 + 橙色「重试」文字按钮。
private struct HomeErrorState: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "exclamationmark.circle")
                .font(OCFont.regular(42))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 12)
            Text(message.isEmpty ? "网络异常，请稍后重试" : message)
                .font(OCFont.bodyCompact)
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Color.clear.frame(height: 8)
            Button(action: onRetry) {
                Text("重试")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.orange)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 36)
    }
}

/// Android `ListSkeleton`：7 行「48 圆角块 + 两行灰条」占位，覆盖在列表上。
private struct HomeListSkeleton: View {
    let rows: Int
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: OCTheme.avatarRadius, style: .continuous)
                        .fill(OCTheme.skeletonStrong)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(OCTheme.skeletonStrong)
                            .frame(width: 118, height: 13)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(OCTheme.skeletonWeak)
                            .frame(maxWidth: .infinity)
                            .frame(height: 11)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(minHeight: 66)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.vertical, 3)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
        .opacity(pulse ? 0.55 : 1)
        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
        .onAppear { pulse = true }
        .allowsHitTesting(false)
    }
}

// MARK: - 长按操作面板

/// Android `ConversationActionsDialog`（JuziActionSheet）：标题 + 上一条消息 + 3 个操作。
private struct ConversationActionsSheet: View {
    let conversation: Conversation
    let onTogglePinned: () -> Void
    let onToggleMuted: () -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss

    /// Android `ConversationActionsDialog` 传的是 `lastPreview(0)`，与自己发的「我：」前缀无关。
    private var subtitle: String {
        let row = HomeRowBuilder.build([conversation], meId: 0, drafts: [:])
        return row.first?.preview ?? ""
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(conversation.displayTitle)
                    .font(OCFont.semibold(16))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.creamMuted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .padding(.bottom, 12)

            // Android JuziActionSheet：白卡分组 + 34 圆底图标 + 60 起点分割线。
            VStack(spacing: 0) {
                actionRow(
                    icon: conversation.isPinned ? "pin.slash" : "pin",
                    title: conversation.isPinned ? "取消置顶" : "置顶会话",
                    danger: false,
                    showsDivider: true,
                    action: onTogglePinned
                )
                actionRow(
                    icon: conversation.isMuted ? "bell" : "bell.slash",
                    title: conversation.isMuted ? "取消免打扰" : "消息免打扰",
                    danger: false,
                    showsDivider: true,
                    action: onToggleMuted
                )
                actionRow(
                    icon: "trash",
                    title: "删除会话",
                    danger: true,
                    showsDivider: false,
                    action: onDelete
                )
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Button {
                dismiss()
            } label: {
                Text("取消")
                    .font(OCFont.medium(15))
                    .foregroundColor(OCTheme.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.top, 10)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.creamSurface)
    }

    private func actionRow(
        icon: String,
        title: String,
        danger: Bool,
        showsDivider: Bool,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            Button {
                action()
                dismiss()
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(danger ? OCTheme.danger.opacity(0.10) : OCTheme.orangeSoft)
                        Image(systemName: icon)
                            .font(OCFont.regular(18))
                            .foregroundColor(danger ? OCTheme.danger : OCTheme.orange)
                    }
                    .frame(width: 34, height: 34)

                    Text(title)
                        .font(OCFont.regular(15))
                        .foregroundColor(danger ? OCTheme.danger : OCTheme.text)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showsDivider {
                Rectangle()
                    .fill(OCTheme.separator.opacity(0.55))
                    .frame(height: 0.5)
                    .padding(.leading, 60)
            }
        }
    }
}

// MARK: - 公告详情

/// Android `AnnouncementDetailDialog`：白底圆角、标题 17 Bold、正文 14 / 行高 22 最多 420 可滚动，
/// 「知道了」= 关闭 + 记录「本版公告已读」（与卡片右上角 × 同效果，运营改公告后会重新出现）。
private struct AnnouncementDetailCard: View {
    let text: String
    let onClose: () -> Void
    let onDismissOverlay: () -> Void

    var body: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onDismissOverlay() }

            VStack(alignment: .leading, spacing: 0) {
                Text("公告")
                    .font(OCFont.bold(17))
                    .foregroundColor(OCTheme.text)
                    .padding(.bottom, 10)

                ScrollView {
                    Text(text)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.text)
                        .lineSpacing(22 - 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 420)

                HStack {
                    Spacer()
                    Button(action: onClose) {
                        Text("知道了")
                            .font(OCFont.medium(15))
                            .foregroundColor(OCTheme.orange)
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 6)
            }
            .padding(20)
            .frame(maxWidth: 440)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 32)
        }
    }
}

// MARK: - 辅助

private enum HomeToastText {
    static func message(of error: Error, fallback: String) -> String {
        if let apiError = error as? APIClientError { return apiError.message }
        return fallback
    }
}

/// 公告关闭记录：正文 hash + 服务端版本 + 客户端版本 + 日期，任一项变化都重新提醒。
private enum HomeAnnouncementStore {
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-M-d"
        return formatter
    }()

    static func key(text: String, serverVersion: String) -> String {
        let day = dayFormatter.string(from: Date())
        return "oc.home.announcement.\(AppInfo.shortVersion).\(serverVersion).\(day).\(stableHash(text))"
    }

    static func isDismissed(_ key: String) -> Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static func dismiss(_ key: String) {
        guard !key.isEmpty else { return }
        UserDefaults.standard.set(true, forKey: key)
    }

    /// Swift 的 hashValue 每次启动随机化，跨启动记忆必须用稳定哈希。
    private static func stableHash(_ value: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

/// 聊天页草稿（Android `loadDrafts` 对应实现：按会话 id 取本地未发送文本）。
private enum HomeDraftReader {
    static func all() -> [Int: String] {
        ChatDraftStore.loadAll()
    }
}

private struct PlusMenuArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - 会话操作（置顶 / 免打扰 / 删除）

enum HomeConversationActions {
    @MainActor
    static func setPinned(_ conversationId: Int, pinned: Bool) async {
        await update(conversationId) { body in
            body["pinned"] = pinned
        }
    }

    @MainActor
    static func setMuted(_ conversationId: Int, muted: Bool) async {
        await update(conversationId) { body in
            body["muted"] = muted
        }
    }

    @MainActor
    static func delete(_ conversationId: Int) async {
        do {
            let _: EmptyResponse = try await APIClient.shared.delete(
                Endpoints.Path.conversation(conversationId)
            )
            ChatDraftStore.remove(conversationId: conversationId)
            AppState.shared.removeConversation(id: conversationId)
        } catch let error as APIClientError {
            AppState.shared.showToast(error.message)
        } catch {
            AppState.shared.showToast("删除失败，请稍后重试")
        }
    }

    @MainActor
    private static func update(_ conversationId: Int, apply: (inout [String: Bool]) -> Void) async {
        var body: [String: Bool] = [:]
        apply(&body)
        do {
            let response: ConversationResponse = try await APIClient.shared.patch(
                Endpoints.Path.conversation(conversationId),
                body: body
            )
            AppState.shared.upsertConversation(response.conversation)
        } catch let error as APIClientError {
            AppState.shared.showToast(error.message)
        } catch {
            AppState.shared.showToast("操作失败，请稍后重试")
        }
    }
}
