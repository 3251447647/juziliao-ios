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
    let titleColor: Color
    let preview: String
    let time: String
    let unread: Int
    let muted: Bool
    let hasMention: Bool
    let isPinned: Bool
}

private enum ConversationRowBuilder {
    static func build(_ list: [Conversation], meId: Int) -> [ConversationRowModel] {
        list.map { conversation in
            let isGroup = conversation.isGroup
            let vipLevel = isGroup ? 0 : conversation.effectivePeerVipLevel
            let pretty = isGroup ? (conversation.groupPretty ?? false) : (conversation.peerPretty ?? false)
            let timeSource = conversation.lastMessage?.createdAt ?? conversation.updatedAt
            let titleColor: Color
            if isGroup && (conversation.groupHasPretty ?? false) {
                titleColor = OCTheme.groupPretty
            } else if pretty && !isGroup {
                titleColor = OCTheme.pretty
            } else {
                titleColor = OCTheme.text
            }
            return ConversationRowModel(
                id: conversation.id,
                title: conversation.displayTitle,
                avatar: conversation.avatar,
                isGroup: isGroup,
                vipLevel: vipLevel,
                pretty: pretty,
                titleColor: titleColor,
                preview: preview(conversation, meId: meId),
                time: TimeText.conversation(timeSource),
                unread: conversation.unread,
                muted: conversation.isMuted,
                hasMention: conversation.hasMention,
                isPinned: conversation.isPinned
            )
        }
    }

    /// 与 Android `Conversation.lastPreview` 一致：撤回 > 系统 > 我： > 群成员： > 原文。
    private static func preview(_ conversation: Conversation, meId: Int) -> String {
        guard let last = conversation.lastMessage else { return "" }
        let body = last.previewText
        if last.isRecalled { return "消息已撤回" }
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

/// 消息 Tab：会话列表。置顶在前、下拉刷新、点击进入聊天、长按出操作面板。
struct HomeView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var router = ChatRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var rows: [ConversationRowModel] = []
    @State private var actionTarget: Conversation?
    @State private var showMarkAllRead = false
    @State private var loading = false

    private var meId: Int { app.me?.id ?? 0 }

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
            .background(OCTheme.background.ignoresSafeArea())
            .navigationTitle("橘子聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showMarkAllRead = true
                        } label: {
                            Label("全部已读", systemImage: "checkmark.circle")
                        }
                        .disabled(app.unreadTotal == 0)
                        Button {
                            Task { await app.refreshConversations(showLoading: true) }
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(OCTheme.text)
                    }
                    .accessibilityLabel("更多")
                }
            }
            .onAppear { handleAppear() }
            .onChange(of: app.conversations) { _ in rebuildRows() }
            .onChange(of: meId) { _ in rebuildRows() }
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
        } else if rows.isEmpty, let error = app.conversationError {
            ScrollView {
                OCErrorView(message: error) {
                    Task { await app.refreshConversations(showLoading: true) }
                }
                .padding(.top, 80)
            }
            .refreshable { await app.refreshConversations() }
        } else if rows.isEmpty {
            ScrollView {
                OCEmptyState(
                    icon: "bubble.left.and.bubble.right",
                    title: "还没有聊天",
                    subtitle: "去通讯录找朋友聊聊吧，新消息会出现在这里"
                )
                .padding(.top, 80)
            }
            .refreshable { await app.refreshConversations() }
        } else {
            conversationList
        }
    }

    private var conversationList: some View {
        List {
            if let conversationError = app.conversationError, !conversationError.isEmpty {
                Text(conversationError)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .listRowSeparator(.hidden)
            }
            if app.isOffline {
                Text("网络已断开，正在重连…")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .listRowSeparator(.hidden)
            }
            ForEach(rows) { row in
                rowView(row)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await app.refreshConversations() }
    }

    // MARK: 单行

    private func rowView(_ row: ConversationRowModel) -> some View {
        Button {
            open(row.id)
        } label: {
            ConversationRowView(row: row)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
        .listRowBackground(
            row.isPinned ? OCTheme.pinnedBarFill : OCTheme.card
        )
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

    private func handleAppear() {
        rebuildRows()
        guard !loading else { return }
        loading = true
        Task {
            await app.refreshConversations(showLoading: app.conversations.isEmpty)
            loading = false
        }
    }

    private func rebuildRows() {
        rows = ConversationRowBuilder.build(app.conversations, meId: meId)
    }
}

// MARK: - 行视图

private struct ConversationRowView: View {
    let row: ConversationRowModel

    var body: some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: row.avatar,
                size: 48,
                corner: 12,
                name: row.title,
                isGroup: row.isGroup,
                vipLevel: row.vipLevel,
                pretty: row.pretty
            )
            VStack(alignment: .leading, spacing: 4) {
                titleLine
                previewLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailingInfo
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var titleLine: some View {
        HStack(spacing: 5) {
            Text(row.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(row.titleColor)
                .lineLimit(1)
            if row.muted {
                Image(systemName: "bell.slash.fill")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            if row.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.primary)
            }
            Spacer(minLength: 0)
        }
    }

    private var previewLine: some View {
        Text(row.preview.isEmpty ? "暂无消息" : row.preview)
            .font(.system(size: 13))
            .foregroundColor(OCTheme.secondaryText)
            .lineLimit(1)
    }

    private var trailingInfo: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(row.time)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.tertiaryText)
                .lineLimit(1)
            if row.hasMention {
                Text("有人@我")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(OCTheme.danger)
            } else if row.muted && row.unread > 0 {
                OCDot(size: 8)
            } else {
                OCBadge(count: row.unread)
            }
        }
        .frame(minWidth: 34, alignment: .trailing)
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
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(conversation.isGroup ? "群聊会话" : "单聊会话")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.vertical, 16)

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
                    .font(.system(size: 15, weight: .medium))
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
                    .font(.system(size: 16))
                    .foregroundColor(OCTheme.primary)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 15))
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
