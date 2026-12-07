import SwiftUI

// MARK: - 行模型

/// 会话列表行：所有文案/配色在数据变化时算一次，body 只做渲染。
struct ConversationRowModel: Identifiable {
    let id: Int
    let title: String
    let avatar: String?
    let isGroup: Bool
    let vipLevel: Int
    let pretty: Bool
    let orangeId: String
    let groupPretty: Bool
    let titleColor: Color
    let preview: String
    let time: String
    let unread: Int
    let muted: Bool
    let isPinned: Bool
}

private enum ConversationRowBuilder {
    static func build(_ list: [Conversation], meId: Int) -> [ConversationRowModel] {
        list.map { conversation in
            let isGroup = conversation.isGroup
            let vipLevel = isGroup ? 0 : conversation.effectivePeerVipLevel
            let pretty = isGroup
                ? groupPretty(conversation)
                : (conversation.peerPretty ?? false)
            let orangeId = (conversation.peerOrangeId ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let timeSource = conversation.lastMessage?.createdAt ?? conversation.updatedAt
            // Android：群靓号优先 GroupPrettyPurple；单聊走 PremiumName（靓号红 > 会员等级色 > TextMain）。
            let titleColor: Color
            if isGroup {
                titleColor = pretty ? OCTheme.groupPretty : OCTheme.text
            } else {
                titleColor = OCTheme.nicknameColor(
                    vipLevel: vipLevel,
                    pretty: pretty,
                    fallback: OCTheme.text
                )
            }
            return ConversationRowModel(
                id: conversation.id,
                title: conversation.displayTitle,
                avatar: conversation.avatar,
                isGroup: isGroup,
                vipLevel: vipLevel,
                pretty: pretty,
                orangeId: orangeId,
                groupPretty: isGroup && pretty,
                titleColor: titleColor,
                preview: preview(conversation, meId: meId),
                time: TimeText.conversation(timeSource),
                unread: conversation.unread,
                muted: conversation.isMuted,
                isPinned: conversation.isPinned
            )
        }
    }

    /// Android `Conversation.groupHasPretty` = groupPretty || groupPrettyId 非空。
    private static func groupPretty(_ conversation: Conversation) -> Bool {
        if conversation.groupHasPretty == true || conversation.groupPretty == true { return true }
        let prettyId = (conversation.groupPrettyId ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !prettyId.isEmpty
    }

    /// 与 Android `Conversation.lastPreview` 一致：撤回 > 系统 > 我： > 群成员： > 原文。
    private static func preview(_ conversation: Conversation, meId: Int) -> String {
        guard let last = conversation.lastMessage else { return "" }
        let body = last.previewText
        if last.isRecalled { return "[消息已撤回]" }
        if last.type == "system" || last.type == "group_notice" { return body }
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

/// 消息 Tab：会话列表。每行是 12dp 外边距 + 16 圆角白卡，置顶行用 pinnedRow 底色。
struct HomeView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var router = ChatRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var rows: [ConversationRowModel] = []
    @State private var actionTarget: Conversation?
    @State private var showMarkAllRead = false
    @State private var loading = false
    @State private var plusOpen = false
    @State private var showScanner = false
    @State private var userRouteId: Int?
    @State private var showAnnouncementDetail = false
    @State private var announcementDismissed = false
    @State private var announcementKey = ""

    private var meId: Int { app.me?.id ?? 0 }

    private var announcementText: String {
        (app.publicConfig?.announcement ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        content
            .navigationDestination(
                isPresented: Binding(
                    get: { router.conversationId != nil },
                    set: { if !$0 { router.conversationId = nil } }
                )
            ) {
                if let id = router.conversationId {
                    ChatView(conversationId: id)
                }
            }
            .background(OCTheme.cream.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(OCTheme.card, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("橘子聊")
                        .font(OCFont.navTitle)
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    NavigationLink {
                        GlobalSearchView()
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(OCFont.iconBar)
                            .foregroundColor(OCTheme.text)
                    }
                    .accessibilityLabel("搜索")

                    Button {
                        plusOpen.toggle()
                    } label: {
                        Image(systemName: "plus")
                            .font(OCFont.iconBar)
                            .foregroundColor(OCTheme.text)
                    }
                    .accessibilityLabel("更多")
                }
            }
            .overlay(alignment: .topTrailing) {
                if plusOpen {
                    plusMenu
                }
            }
            .onAppear { handleAppear() }
            .onChange(of: app.conversations) { _ in rebuildRows() }
            .onChange(of: meId) { _ in rebuildRows() }
            .onChange(of: router.conversationId) { value in
                if value != nil { plusOpen = false }
            }
            .onChange(of: announcementText) { _ in refreshAnnouncementState() }
            .onChange(of: app.publicConfig?.version) { _ in refreshAnnouncementState() }
            .onChange(of: scenePhase) { phase in
                guard phase == .active else { return }
                Task { await app.resume() }
            }
            .sheet(item: $actionTarget) { conversation in
                ConversationActionSheet(conversation: conversation) {
                    Task {
                        await app.refreshConversations()
                    }
                }
                .presentationDetents([.height(360)])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showScanner) {
                ScannerView(
                    onResult: { code in
                        showScanner = false
                        handleScan(code)
                    },
                    onCancel: {
                        showScanner = false
                    }
                )
            }
            .sheet(isPresented: $showAnnouncementDetail) {
                AnnouncementDetailSheet(text: announcementText)
            }
            .navigationDestination(isPresented: Binding(
                get: { userRouteId != nil },
                set: { if !$0 { userRouteId = nil } }
            )) {
                if let userId = userRouteId {
                    UserProfileView(userId: userId)
                }
            }
            .alert("全部标记已读", isPresented: $showMarkAllRead) {
                Button("取消", role: .cancel) {}
                Button("全部已读") {
                    Task { await app.markAllConversationsRead() }
                }
            } message: {
                Text("将把所有会话的未读消息标记为已读，未读提醒会被清除。")
            }
    }

    // MARK: 主体

    @ViewBuilder
    private var content: some View {
        if rows.isEmpty && (app.conversationLoading || loading) {
            OCLoadingView(text: "加载会话…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(OCTheme.cream)
        } else if rows.isEmpty, let error = app.conversationError {
            ScrollView {
                OCErrorView(message: error) {
                    Task { await app.refreshConversations(showLoading: true) }
                }
                .padding(.top, 80)
            }
            .background(OCTheme.cream)
            .refreshable { await app.refreshConversations() }
        } else if rows.isEmpty {
            ScrollView {
                OCEmptyState(
                    icon: "bubble.left.and.bubble.right",
                    title: "还没有聊天，去找朋友聊聊吧",
                    subtitle: "新的消息会出现在这里"
                )
                .padding(.top, 80)
            }
            .background(OCTheme.cream)
            .refreshable { await app.refreshConversations() }
        } else {
            conversationList
        }
    }

    private var conversationList: some View {
        List {
            Color.clear
                .frame(height: 4)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            if !announcementText.isEmpty && !announcementDismissed {
                announcementRow(announcementText)
            }

            if let conversationError = app.conversationError, !conversationError.isEmpty {
                inlineRow(conversationError, color: OCTheme.danger)
            }
            if app.isOffline {
                inlineRow("网络已断开，正在重连…", color: OCTheme.danger)
            }

            ForEach(rows) { row in
                rowView(row)
            }

            Color.clear
                .frame(height: 14)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.cream)
        .refreshable { await app.refreshConversations() }
    }

    private func inlineRow(_ text: String, color: Color) -> some View {
        Text(text)
            .font(OCFont.captionSmall)
            .foregroundColor(color)
            .listRowInsets(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 12))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    // MARK: 单行

    private func rowView(_ row: ConversationRowModel) -> some View {
        Button {
            open(row.id)
        } label: {
            ConversationRowView(row: row)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(minHeight: 66, alignment: .leading)
                .background(row.isPinned ? OCTheme.pinnedRow : OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 12))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .contextMenu {
            Button {
                togglePinned(row.id)
            } label: {
                Label(row.isPinned ? "取消置顶" : "置顶会话", systemImage: "pin")
            }
            Button {
                toggleMuted(row.id)
            } label: {
                Label(row.muted ? "取消免打扰" : "消息免打扰", systemImage: "bell.slash")
            }
            Button {
                if let conversation = app.conversation(id: row.id) {
                    actionTarget = conversation
                }
            } label: {
                Label("更多操作", systemImage: "ellipsis.circle")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                toggleMuted(row.id)
            } label: {
                Label(row.muted ? "取消免打扰" : "免打扰", systemImage: "bell.slash.fill")
            }
            .tint(OCTheme.swipeMute)

            Button {
                togglePinned(row.id)
            } label: {
                Label(row.isPinned ? "取消置顶" : "置顶", systemImage: "pin.fill")
            }
            .tint(OCTheme.orangeLight)
        }
    }

    // MARK: 公告

    private func announcementRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(OCTheme.orangeSoft)
                Image(systemName: "megaphone.fill")
                    .font(OCFont.iconMedium)
                    .foregroundColor(OCTheme.orange)
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 3) {
                Text("公告")
                    .font(OCFont.bodyCompactSemibold)
                    .foregroundColor(OCTheme.text)
                Text(text)
                    .font(OCFont.bodySmall)
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(OCLineHeight.bodySmall)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear
                .frame(width: 28, height: 28)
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
        .overlay(alignment: .topTrailing) {
            Button {
                announcementDismissed = true
                UserDefaults.standard.set(true, forKey: announcementKey)
            } label: {
                Image(systemName: "xmark")
                    .font(OCFont.iconSmall)
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 6)
            .padding(.top, 10)
            .accessibilityLabel("关闭公告")
        }
        .contentShape(Rectangle())
        .onTapGesture { showAnnouncementDetail = true }
        .listRowInsets(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 12))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    // MARK: 顶部 + 菜单

    @ViewBuilder
    private var plusMenu: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { plusOpen = false }

            VStack(alignment: .trailing, spacing: 0) {
                HomeMenuArrow()
                    .fill(OCTheme.menuOverlay)
                    .frame(width: 16, height: 8)
                    .padding(.trailing, 10)

                VStack(spacing: 0) {
                    menuNavigationItem(icon: "person.2.badge.plus", label: "发起群聊") {
                        CreateGroupView()
                    }
                    menuDivider
                    menuNavigationItem(icon: "person.badge.plus", label: "添加朋友") {
                        AddFriendView()
                    }
                    menuDivider
                    menuItem(icon: "qrcode.viewfinder", label: "扫一扫") {
                        plusOpen = false
                        showScanner = true
                    }
                    menuDivider
                    menuItem(icon: "checkmark.circle", label: "一键已读") {
                        plusOpen = false
                        showMarkAllRead = true
                    }
                }
                .frame(width: 170)
                .padding(.vertical, 5)
                .background(OCTheme.menuOverlay)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                .shadow(color: OCTheme.menuShadow, radius: 16, x: 0, y: 6)
            }
            .padding(.trailing, 6)
            .padding(.top, 2)
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func menuNavigationItem<Destination: View>(
        icon: String,
        label: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            menuLabel(icon: icon, label: label)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded { plusOpen = false })
    }

    private func menuItem(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            menuLabel(icon: icon, label: label)
        }
        .buttonStyle(.plain)
    }

    private func menuLabel(icon: String, label: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(OCFont.iconRegular)
                .foregroundColor(.white.opacity(0.92))
                .frame(width: 17)
            Text(label)
                .font(OCFont.bodyCompact)
                .fontWeight(.medium)
                .foregroundColor(.white)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(height: 0.5)
            .padding(.horizontal, 12)
    }

    // MARK: 动作

    private func open(_ conversationId: Int) {
        app.markConversationRead(conversationId)
        rebuildRows()
        NavigationRouter.openConversation(conversationId)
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

    private func handleScan(_ code: String) {
        let raw = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        // 对齐 Android QrUtil.parse：juziliao://user/{id} > juziliao://group/{id} > 网页 /u/{号} > 纯橘子号。
        let lowered = raw.lowercased()
        if let id = Self.matchId(lowered, prefix: "juziliao://user/"), id > 0 {
            openUser(id)
            return
        }
        if let id = Self.matchId(lowered, prefix: "juziliao://group/"), id > 0 {
            app.showToast("已识别群二维码，请在群资料页加入")
            return
        }
        if let number = Self.orangeNumber(in: raw), !number.isEmpty {
            resolveOrangeNumber(number)
            return
        }
        app.showToast("不是有效的橘子聊二维码")
    }

    private static func matchId(_ text: String, prefix: String) -> Int? {
        guard text.hasPrefix(prefix) else { return nil }
        let rest = text.dropFirst(prefix.count)
        guard !rest.isEmpty, rest.allSatisfy({ $0.isNumber }) else { return nil }
        return Int(rest)
    }

    /// `https://juziliao.cn/u/{号}` 或纯橘子号（5–12 位）。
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
                    app.showToast("不是有效的橘子聊二维码")
                    return
                }
                openUser(user.id)
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func openUser(_ userId: Int) {
        guard userId > 0 else { return }
        userRouteId = userId
    }

    private func handleAppear() {
        rebuildRows()
        refreshAnnouncementState()
        guard !loading else { return }
        loading = true
        Task {
            await app.refreshConversations(showLoading: app.conversations.isEmpty)
            loading = false
        }
    }

    private func refreshAnnouncementState() {
        let text = announcementText
        guard !text.isEmpty else {
            announcementDismissed = true
            return
        }
        let key = HomeAnnouncement.key(text: text, serverVersion: app.publicConfig?.version ?? "")
        announcementKey = key
        announcementDismissed = UserDefaults.standard.bool(forKey: key)
    }

    private func rebuildRows() {
        rows = ConversationRowBuilder.build(app.conversations, meId: meId)
    }
}

// MARK: - 行视图

private struct ConversationRowView: View {
    let row: ConversationRowModel

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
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
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var titleLine: some View {
        HStack(spacing: 0) {
            Text(row.title)
                .font(OCFont.titleMedium)
                .foregroundColor(row.titleColor)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)

            SwiftUI.Group {
                if row.groupPretty {
                    OCGroupPrettyBadge()
                        .padding(.leading, 3)
                } else {
                    if row.vipLevel > 0 {
                        OCVipBadge(level: row.vipLevel)
                            .padding(.leading, 4)
                    }
                    if row.pretty && !row.orangeId.isEmpty {
                        OCCompactPrettyBadge(number: row.orangeId)
                            .padding(.leading, 3)
                    }
                }
                if row.muted {
                    Image(systemName: "bell.slash.fill")
                        .font(OCFont.iconSmall)
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.leading, 4)
                }
            }
            .fixedSize()
            Spacer(minLength: 0)
        }
    }

    private var previewLine: some View {
        Text(row.preview.isEmpty ? " " : row.preview)
            .font(OCFont.bodyCompact)
            .foregroundColor(OCTheme.secondaryText)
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
    }
}

// MARK: - 长按操作面板

private struct ConversationActionSheet: View {
    let conversation: Conversation
    let onChange: () -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(conversation.displayTitle)
                    .font(OCFont.titleMedium)
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(conversation.isGroup ? "群聊会话" : "单聊会话")
                    .font(OCFont.bodySmall)
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)

            OCDivider()
            actionButton(
                title: conversation.isPinned ? "取消置顶" : "置顶会话",
                icon: "pin",
                color: OCTheme.text
            ) {
                let target = !conversation.isPinned
                dismiss()
                Task {
                    await HomeConversationActions.setPinned(conversation.id, pinned: target)
                    onChange()
                }
            }
            OCDivider()
            actionButton(
                title: conversation.isMuted ? "取消免打扰" : "消息免打扰",
                icon: "bell.slash",
                color: OCTheme.text
            ) {
                let target = !conversation.isMuted
                dismiss()
                Task {
                    await HomeConversationActions.setMuted(conversation.id, muted: target)
                    onChange()
                }
            }
            OCDivider()
            actionButton(
                title: "标记已读",
                icon: "checkmark.circle",
                color: OCTheme.text
            ) {
                dismiss()
                app.markConversationRead(conversation.id)
                onChange()
            }
            Spacer(minLength: 0)
            Button {
                dismiss()
            } label: {
                Text("取消")
                    .font(OCFont.bodyLarge)
                    .fontWeight(.medium)
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
            .buttonStyle(.plain)
        }
        .background(OCTheme.card.ignoresSafeArea())
    }

    private func actionButton(
        title: String,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(OCFont.iconRegular)
                    .foregroundColor(OCTheme.orange)
                    .frame(width: 24)
                Text(title)
                    .font(OCFont.bodyLarge)
                    .foregroundColor(color)
                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 公告详情

private struct AnnouncementDetailSheet: View {
    let text: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Text("公告")
                .font(OCFont.navTitle)
                .foregroundColor(OCTheme.text)
                .padding(.top, 20)
            ScrollView {
                Text(text)
                    .font(OCFont.bodyMedium)
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(OCLineHeight.bodyMedium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
            }
            .frame(maxHeight: 420)

            Button {
                dismiss()
            } label: {
                Text("知道了")
                    .font(OCFont.bodyLarge)
                    .foregroundColor(OCTheme.orange)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, 8)
        .background(OCTheme.card.ignoresSafeArea())
    }
}

// MARK: - 公告关闭记录

private enum HomeAnnouncement {
    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-M-d"
        return formatter
    }()

    /// 正文 hash + 服务端版本 + 客户端版本 + 日期：任一项变化都重新提醒。
    static func key(text: String, serverVersion: String) -> String {
        let day = dayFormatter.string(from: Date())
        return "oc.home.announcement.\(AppInfo.shortVersion).\(serverVersion).\(day).\(stableHash(text))"
    }

    /// Swift 的 hashValue 每次启动随机化，不能跨启动记忆；这里用 FNV-1a 稳定哈希。
    private static func stableHash(_ value: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

private struct HomeMenuArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - 会话操作（置顶 / 免打扰）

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
