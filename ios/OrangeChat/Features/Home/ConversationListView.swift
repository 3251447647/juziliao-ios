import SwiftUI
import Foundation
import UIKit
import UserNotifications

@MainActor
struct ConversationListView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var onGoContacts: () -> Void

    @State private var openedConversation: Conversation?
    @State private var showChat = false
    @State private var showCreateGroup = false
    @State private var showAddFriend = false
    @State private var showScanner = false
    @State private var markingAllRead = false
    @State private var pendingDelete: Conversation?
    @State private var longPressedConversation: Conversation?
    @State private var queuedDelete: Conversation?
    @State private var drafts: [Int: String] = [:]
    @State private var lastLongPressAt = Date.distantPast
    @State private var initialLoadFinished = false
    @State private var notificationDenied = false
    @State private var notificationBannerDismissed = false
    @State private var announcementDismissed = false
    @State private var showAnnouncementDetail = false

    private var announcementText: String {
        (app.publicConfig?.announcement ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var announcementDayKey: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    private var announcementDismissKey: String {
        let serverVersion = app.publicConfig?.version ?? "0"
        return "oc.announcement.dismissed.\(AppInfo.shortVersion).\(serverVersion).\(announcementDayKey)"
    }

    private var orderedConversations: [Conversation] {
        let pinned = app.conversations.filter { $0.isPinned }
        guard !pinned.isEmpty else { return app.conversations }
        return pinned + app.conversations.filter { !$0.isPinned }
    }

    private var showsSkeleton: Bool {
        app.conversations.isEmpty && (app.conversationLoading || !initialLoadFinished)
    }

    var body: some View {
        List {
            if !announcementText.isEmpty && !announcementDismissed {
                announcementRow
            }

            if notificationDenied && !notificationBannerDismissed {
                notificationBannerRow
            }

            if app.conversations.isEmpty {
                if showsSkeleton {
                    skeletonRow
                } else {
                    stateRow
                }
            } else {
                ForEach(orderedConversations) { conversation in
                    conversationRow(conversation)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }

            Color.clear
                .frame(height: 14)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.22),
            value: orderedConversations.map { $0.id }
        )
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.28),
            value: showsSkeleton
        )
        .background(OCTheme.homeFill.ignoresSafeArea())
        .ocNavigationTitle("橘子聊", size: 22, weight: .bold)
        .toolbarBackground(OCTheme.card, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                NavigationLink(destination: GlobalSearchView()) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(OCTheme.text)
                }
                Menu {
                    Button {
                        showCreateGroup = true
                    } label: {
                        Label("发起群聊", systemImage: "person.3")
                    }
                    Button {
                        showAddFriend = true
                    } label: {
                        Label("添加朋友", systemImage: "person.badge.plus")
                    }
                    Button {
                        showScanner = true
                    } label: {
                        Label("扫一扫", systemImage: "qrcode.viewfinder")
                    }
                    Button {
                        markAllRead()
                    } label: {
                        Label("一键已读", systemImage: "checkmark.circle")
                    }
                    .disabled(markingAllRead)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(OCTheme.text)
                }
                .menuOrder(.fixed)
            }
        }
        .refreshable {
            await app.refreshConversations()
            await app.refreshRequests()
        }
        .navigationDestination(isPresented: $showChat) {
            if let conversation = openedConversation {
                ChatScreen(conversation: conversation)
                    .onAppear { CrashReporter.mark("navDest.appear id=\(conversation.id)") }
            } else {
                Color.clear
            }
        }
        .navigationDestination(isPresented: $showCreateGroup) {
            CreateGroupView()
        }
        .navigationDestination(isPresented: $showAddFriend) {
            AddFriendView()
        }
        .fullScreenCover(isPresented: $showScanner) {
            ScannerView()
                .environmentObject(app)
        }
        .confirmationDialog(
            "确定删除该会话吗？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let conversation = pendingDelete {
                    Task {
                        _ = await app.deleteConversation(conversation.id)
                    }
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) {
                pendingDelete = nil
            }
        }
        .sheet(item: $longPressedConversation, onDismiss: {
            // 删除会话：等弹层完全收起后再弹确认框，避免同屏两个模态冲突。
            if let queued = queuedDelete {
                queuedDelete = nil
                pendingDelete = queued
            }
        }) { conversation in
            ConversationActionSheet(
                conversation: conversation,
                currentUserId: app.me?.id ?? 0,
                onTogglePinned: {
                    longPressedConversation = nil
                    Task { await app.togglePinned(conversation) }
                },
                onToggleMuted: {
                    longPressedConversation = nil
                    Task { await app.toggleMuted(conversation) }
                },
                onDelete: {
                    queuedDelete = conversation
                    longPressedConversation = nil
                }
            )
        }
        .task {
            @MainActor in
            await refreshNotificationPermission()
            refreshAnnouncementDismissState()
            await app.refreshRequests()
            if app.friends.isEmpty {
                await app.refreshFriends()
            }
            if app.conversations.isEmpty {
                await app.refreshConversations(showLoading: true)
            }
            initialLoadFinished = true
            openPendingNotificationConversation()
            await app.loadPublicConfig()
            refreshAnnouncementDismissState()
        }
        .onChange(of: app.pendingOpenConversationId) { value in
            guard value != nil else { return }
            openPendingNotificationConversation()
        }
        .onChange(of: app.publicConfig?.announcement) { _ in
            refreshAnnouncementDismissState()
        }
        .onChange(of: app.publicConfig?.version) { _ in
            refreshAnnouncementDismissState()
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            Task { await refreshNotificationPermission() }
            app.ensureRealtime()
            drafts = ChatDrafts.all()
        }
        .onAppear {
            drafts = ChatDrafts.all()
        }
        .sheet(isPresented: $showAnnouncementDetail) {
            AnnouncementDetailSheet(text: announcementText)
        }
    }

    private var announcementRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "megaphone.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.primary)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text("公告")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text(announcementText)
                    .font(.system(size: 12.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                showAnnouncementDetail = true
            }

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    announcementDismissed = true
                }
                UserDefaults.standard.set(true, forKey: announcementDismissKey)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭公告")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var notificationBannerRow: some View {
        HStack(spacing: 9) {
            Image(systemName: "bell.slash.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(OCTheme.danger)

            Text("通知已关闭，收不到新消息提醒")
                .font(.system(size: 12.5))
                .foregroundColor(OCTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("去开启") {
                LocalNotifier.shared.openSystemSettings()
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(OCTheme.primary)
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    notificationBannerDismissed = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭通知提醒")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(OCTheme.dynamic(light: 0xFFF1F0, dark: 0x2E1C1C))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func refreshAnnouncementDismissState() {
        announcementDismissed = UserDefaults.standard.bool(forKey: announcementDismissKey)
    }

    private func refreshNotificationPermission() async {
        notificationDenied = await LocalNotifier.shared.authorizationStatus() == .denied
    }

    private func openPendingNotificationConversation() {
        guard let id = app.pendingOpenConversationId else { return }
        app.pendingOpenConversationId = nil
        // 已停留在该聊天页（例如通话页覆盖在聊天页之上）时不重复入栈。
        if showChat, openedConversation?.id == id { return }
        Task {
            if !app.conversations.contains(where: { $0.id == id }) {
                await app.refreshConversations()
            }
            guard let conversation = app.conversations.first(where: { $0.id == id }) else {
                app.showToast("会话不存在或已删除")
                return
            }
            openedConversation = conversation
            showChat = true
        }
    }

    private func markAllRead() {
        guard !markingAllRead else { return }
        markingAllRead = true
        Task {
            let success = await app.markAllConversationsRead()
            markingAllRead = false
            if success {
                app.showToast("已全部标记为已读")
            }
        }
    }

    private var skeletonRow: some View {
        OCSkeletonList(count: 7)
            .padding(.top, 4)
            .transition(.opacity)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private var stateRow: some View {
        SwiftUI.Group {
            if app.conversationLoading {
                OCLoadingView()
                    .padding(.top, 70)
            } else if let error = app.conversationError {
                OCErrorView(message: error) {
                    Task { await app.refreshConversations(showLoading: true) }
                }
                .padding(.top, 50)
            } else {
                OCEmptyState(
                    icon: "bubble.left.and.bubble.right",
                    title: "还没有聊天，去找朋友聊聊吧",
                    actionTitle: "去通讯录",
                    action: onGoContacts
                )
                .padding(.top, 40)
            }
        }
        .frame(maxWidth: .infinity)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func conversationRow(_ conversation: Conversation) -> some View {
        Button {
            // 长按弹菜单后，可能仍会有一次点击回调；用菜单状态与时间窗双重拦住，避免误进聊天。
            guard longPressedConversation == nil,
                  Date().timeIntervalSince(lastLongPressAt) > 0.6 else { return }
            CrashReporter.mark("tapConversation id=\(conversation.id) type=\(conversation.type)")
            openedConversation = conversation
            showChat = true
        } label: {
            ConversationRow(
                conversation: conversation,
                currentUserId: app.me?.id ?? 0,
                draft: drafts[conversation.id]
            )
            .background(conversation.isPinned ? OCTheme.pinnedBackground : OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        // 高优先级长按先识别并取消按钮点击手势，保证长按只弹菜单。
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                OCHaptics.impact(.medium)
                lastLongPressAt = Date()
                longPressedConversation = conversation
            }
        )
        .listRowInsets(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 12))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                pendingDelete = conversation
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                Task { await app.toggleMuted(conversation) }
            } label: {
                Label(conversation.isMuted ? "取消免打扰" : "免打扰", systemImage: "bell.slash")
            }
            .tint(OCTheme.secondaryText)

            Button {
                Task { await app.togglePinned(conversation) }
            } label: {
                Label(conversation.isPinned ? "取消置顶" : "置顶", systemImage: "pin")
            }
            .tint(OCTheme.primary)
        }
    }
}

/// 首页会话长按底部弹层：对齐 Android 的 JuziActionSheet（圆角卡片 + 图标行 + 底部取消）。
private struct ConversationActionSheet: View {
    let conversation: Conversation
    let currentUserId: Int
    let onTogglePinned: () -> Void
    let onToggleMuted: () -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var subtitle: String {
        let parts = Format.conversationPreviewParts(conversation, currentUserId: currentUserId)
        let text = (parts.prefix + parts.body).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "暂无消息" : text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(conversation.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 22)

            VStack(spacing: 0) {
                actionRow(
                    icon: "pin.fill",
                    title: conversation.isPinned ? "取消置顶" : "置顶会话",
                    danger: false,
                    action: onTogglePinned
                )
                rowDivider
                actionRow(
                    icon: "bell.slash.fill",
                    title: conversation.isMuted ? "取消免打扰" : "消息免打扰",
                    danger: false,
                    action: onToggleMuted
                )
                rowDivider
                actionRow(
                    icon: "trash.fill",
                    title: "删除会话",
                    danger: true,
                    action: onDelete
                )
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 18)

            Button {
                dismiss()
            } label: {
                Text("取消")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
        }
        .padding(.top, 10)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(OCTheme.background)
        .presentationDetents([.height(360)])
        .presentationDragIndicator(.visible)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(OCTheme.separator.opacity(0.55))
            .frame(height: 0.5)
            .padding(.leading, 60)
    }

    private func actionRow(
        icon: String,
        title: String,
        danger: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(danger ? OCTheme.danger.opacity(0.10) : OCTheme.primary.opacity(0.12))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(danger ? OCTheme.danger : OCTheme.primary)
                }
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(danger ? OCTheme.danger : OCTheme.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AnnouncementDetailSheet: View {
    let text: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .navigationTitle("公告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                    .foregroundColor(OCTheme.primary)
                }
            }
        }
    }
}

struct ConversationRow: View {
    let conversation: Conversation
    let currentUserId: Int
    var draft: String? = nil

    @EnvironmentObject private var app: AppState

    /// 会话头像：优先用服务端下发的 avatar，缺失时按 peerId 从好友资料兜底。
    private var avatarURL: String? {
        let direct = (conversation.avatar ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !direct.isEmpty { return direct }
        guard !conversation.isGroup, let peerId = conversation.peerId else { return nil }
        let fallback = app.friends.first(where: { $0.user.id == peerId })?.user.avatar ?? ""
        return fallback.isEmpty ? nil : fallback
    }

    private var nameVipLevel: Int {
        conversation.isGroup ? 0 : conversation.effectivePeerVipLevel
    }

    private var namePretty: Bool {
        conversation.isGroup ? conversation.groupIsPretty : conversation.peerIsPretty
    }

    private var peerNumber: String {
        guard !conversation.isGroup else { return "" }
        return (conversation.peerOrangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: avatarURL,
                size: 50,
                corner: 15,
                name: conversation.title,
                isGroup: conversation.isGroup,
                vipLevel: nameVipLevel,
                pretty: namePretty
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(Format.groupTitle(conversation))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(
                            conversation.isGroup
                                ? (namePretty ? OCTheme.groupPretty : OCTheme.text)
                                : OCTheme.nicknameColor(
                                    vipLevel: nameVipLevel,
                                    pretty: namePretty,
                                    fallback: OCTheme.text
                                )
                        )
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !conversation.isGroup && nameVipLevel > 0 {
                        OCVipBadge(level: nameVipLevel, height: 13, animated: false, shimmer: false)
                            .fixedSize()
                    }
                    if conversation.isGroup {
                        // 首页群聊行不显示群号，有群靓号时只用「群靓」胶囊。
                        if conversation.groupIsPretty {
                            OCGroupPrettyBadge(animated: false)
                                .fixedSize()
                        }
                    } else if conversation.peerIsPretty && !peerNumber.isEmpty {
                        OCPersonalPrettyBadge(number: peerNumber, animated: false)
                            .fixedSize()
                    }
                    if conversation.isMuted {
                        Image(systemName: "bell.slash.fill")
                            .font(.system(size: 10))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                Text(previewText)
                    .font(.system(size: 13))
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 5) {
                Text(TimeText.conversation(conversation.updatedAt ?? conversation.lastMessage?.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                if conversation.isMuted {
                    if conversation.unread > 0 {
                        OCBadge(count: 0, muted: true)
                    } else {
                        Color.clear.frame(width: 8, height: 8)
                    }
                } else if conversation.unread > 0 {
                    OCBadge(count: conversation.unread)
                } else {
                    Color.clear.frame(width: 18, height: 18)
                }
            }
            .frame(minWidth: 46, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var previewText: AttributedString {
        let draftText = (draft ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !draftText.isEmpty {
            // 草稿优先于最后一条消息，配色对齐 Android 的橙色草稿行。
            var result = AttributedString("[草稿] ")
            result.foregroundColor = OCTheme.primary
            var body = AttributedString(draftText.replacingOccurrences(of: "\n", with: " "))
            body.foregroundColor = OCTheme.primary
            result.append(body)
            return result
        }
        let parts = Format.conversationPreviewParts(conversation, currentUserId: currentUserId)
        var result = AttributedString()
        if !parts.prefix.isEmpty {
            var prefix = AttributedString(parts.prefix)
            prefix.foregroundColor = parts.prefixVip ? OCTheme.goldDeep : OCTheme.secondaryText
            result.append(prefix)
        }
        var body = AttributedString(parts.body.isEmpty ? "暂无消息" : parts.body)
        body.foregroundColor = OCTheme.secondaryText
        result.append(body)
        return result
    }
}
