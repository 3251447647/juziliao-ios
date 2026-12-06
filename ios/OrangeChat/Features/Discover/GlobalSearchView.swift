import SwiftUI
import Foundation

@MainActor
struct GlobalSearchView: View {
    @EnvironmentObject private var app: AppState

    @State private var query = ""
    @State private var users: [User] = []
    @State private var remoteGroups: [GroupSummary] = []
    @State private var messageHits: [MessageSearchHit] = []
    @State private var searching = false
    @State private var errorText: String?
    @State private var groupError: String?
    @State private var messageError: String?
    @State private var openingHitId: Int?
    @State private var chatConversation: Conversation?
    @State private var showChat = false
    @State private var profileUserId: Int?
    @State private var showProfile = false
    @FocusState private var focused: Bool

    private var keyword: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchedGroups: [Conversation] {
        guard !keyword.isEmpty else { return [] }
        return app.conversations.filter {
            $0.isGroup && $0.title.localizedCaseInsensitiveContains(keyword)
        }
    }

    /// 单聊会话：只按会话标题匹配（与 Android 搜索页「聊天」分组一致）。
    private var matchedChats: [Conversation] {
        guard !keyword.isEmpty else { return [] }
        return app.conversations.filter {
            !$0.isGroup && $0.title.localizedCaseInsensitiveContains(keyword)
        }
    }

    private var matchedUsers: [User] {
        guard !keyword.isEmpty else { return [] }
        return users.filter { $0.id != app.me?.id }
    }

    private var hasResult: Bool {
        !matchedUsers.isEmpty || !matchedGroups.isEmpty || !matchedChats.isEmpty
            || !remoteGroups.isEmpty || !messageHits.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.secondaryText)
                TextField("搜索用户、群聊、聊天记录", text: $query)
                    .font(.system(size: 15))
                    .focused($focused)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView {
                if keyword.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 30, weight: .light))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.6))
                        Text("搜索用户、群聊或聊天记录")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(.top, 100)
                } else if searching && !hasResult {
                    OCLoadingView(text: "搜索中…")
                        .padding(.top, 80)
                } else if !hasResult && !searching {
                    if let failure = errorText ?? groupError ?? messageError {
                        OCErrorView(message: failure)
                            .padding(.top, 60)
                    } else {
                        OCEmptyState(
                            icon: "magnifyingglass",
                            title: "没有找到相关内容",
                            subtitle: "换个关键词试试"
                        )
                        .padding(.top, 50)
                    }
                } else {
                    LazyVStack(spacing: 14) {
                        if !matchedUsers.isEmpty {
                            section(title: "用户") {
                                ForEach(matchedUsers) { user in
                                    Button {
                                        profileUserId = user.id
                                        showProfile = true
                                    } label: {
                                        userRow(user)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !remoteGroups.isEmpty {
                            section(title: "群聊") {
                                ForEach(remoteGroups) { group in
                                    NavigationLink(destination: GroupPreviewView(group: group)) {
                                        remoteGroupRow(group)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !matchedGroups.isEmpty {
                            section(title: "我的群聊") {
                                ForEach(matchedGroups) { conversation in
                                    Button {
                                        openChat(conversation)
                                    } label: {
                                        groupRow(conversation)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !matchedChats.isEmpty {
                            section(title: "聊天") {
                                ForEach(matchedChats) { conversation in
                                    Button {
                                        openChat(conversation)
                                    } label: {
                                        chatRow(conversation)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !messageHits.isEmpty {
                            section(title: "聊天记录") {
                                ForEach(messageHits) { hit in
                                    Button {
                                        openMessage(hit)
                                    } label: {
                                        messageRow(hit)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 30)
                }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("搜一搜")
        .ocHidesTabBar()
        .navigationDestination(isPresented: $showChat) {
            if let chatConversation {
                ChatScreen(conversation: chatConversation)
            }
        }
        .navigationDestination(isPresented: $showProfile) {
            if let profileUserId {
                UserProfileView(userId: profileUserId)
            }
        }
        .task(id: query) {
            await search()
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                focused = true
            }
        }
    }

    @ViewBuilder
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
            VStack(spacing: 0) {
                content()
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        }
    }

    private func userRow(_ user: User) -> some View {
        HStack(spacing: 12) {
            OCAvatar(url: user.avatar, size: 44, name: user.displayName)
            VStack(alignment: .leading, spacing: 4) {
                OCUserNameLine(
                    name: user.displayName,
                    vipLevel: user.effectiveVipLevel,
                    pretty: user.isPretty,
                    prettyNumber: user.orangeNumber,
                    font: .system(size: 15, weight: .medium),
                    badgeHeight: 12,
                    animatedBadges: false
                )
                Text("橘子号 \(user.orangeNumber)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func groupRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: conversation.avatar,
                size: 44,
                corner: 12,
                name: conversation.title,
                isGroup: true
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(conversation.title)
                        .font(.system(size: 15, weight: .medium))
                        .ocGroupNameStyle(pretty: conversation.groupIsPretty)
                        .lineLimit(1)
                    if conversation.groupIsPretty {
                        OCGroupPrettyBadge(height: 13)
                    }
                }
                Text("\(conversation.memberCount ?? 0) 人 · 群号 \(conversation.groupNumber)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// 远程群搜索结果行：显示成员数 / 群号与加入状态，点击进群资料页申请或进入群聊。
    private func remoteGroupRow(_ group: GroupSummary) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: group.avatar,
                size: 44,
                corner: 12,
                name: group.name,
                isGroup: true,
                pretty: group.hasPretty
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(group.name.isEmpty ? "群聊" : group.name)
                        .font(.system(size: 15, weight: .medium))
                        .ocGroupNameStyle(pretty: group.hasPretty)
                        .lineLimit(1)
                    if group.hasPretty {
                        OCGroupPrettyBadge(height: 13)
                    }
                }
                Text("\(group.memberCount ?? 0) 位成员 · 群号 \(group.groupNumber)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(groupJoinStatus(group))
                .font(.system(size: 12))
                .foregroundColor(group.isMember == true ? OCTheme.secondaryText : OCTheme.primary)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func groupJoinStatus(_ group: GroupSummary) -> String {
        if group.isMember == true { return "已加入" }
        if group.requestPending == true { return "等待验证" }
        return group.joinApproval == false ? "可直接加入" : "申请"
    }

    /// 单聊会话结果行：点击直接进入聊天。
    private func chatRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: conversation.avatar,
                size: 44,
                name: conversation.title,
                vipLevel: conversation.effectivePeerVipLevel,
                pretty: conversation.peerIsPretty
            )
            VStack(alignment: .leading, spacing: 4) {
                OCUserNameLine(
                    name: conversation.title,
                    vipLevel: conversation.effectivePeerVipLevel,
                    pretty: conversation.peerIsPretty,
                    prettyNumber: conversation.peerOrangeId,
                    font: .system(size: 15, weight: .medium),
                    badgeHeight: 12,
                    animatedBadges: false
                )
                Text(lastMessagePreview(conversation))
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func lastMessagePreview(_ conversation: Conversation) -> String {
        let text = Format.conversationPreviewParts(conversation, currentUserId: app.me?.id ?? 0)
            .body
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "暂无消息" : text
    }

    private func messageRow(_ hit: MessageSearchHit) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: hit.conversationAvatar,
                size: 44,
                corner: hit.isGroupConversation ? 12 : nil,
                name: hit.displayTitle,
                isGroup: hit.isGroupConversation
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(hit.displayTitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(TimeText.conversation(hit.message.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Text("\(senderName(hit.message))：\(previewText(hit.message))")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if openingHitId == hit.id {
                ProgressView()
                    .scaleEffect(0.7)
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.55))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// 群聊优先展示群昵称，其次用户昵称。
    private func senderName(_ message: Message) -> String {
        let groupNickname = (message.senderGroupNickname ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !groupNickname.isEmpty { return groupNickname }
        let nickname = (message.sender?.nickname ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return nickname.isEmpty ? "未知用户" : nickname
    }

    private func previewText(_ message: Message) -> String {
        let text = Format.messagePreview(ChatMessage.from(message))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "暂无内容" : text
    }

    private func openChat(_ conversation: Conversation) {
        chatConversation = conversation
        showChat = true
    }

    private func openMessage(_ hit: MessageSearchHit) {
        guard openingHitId == nil else { return }
        Task { await openConversation(for: hit) }
    }

    /// 优先用本地会话；不在列表时先刷新，再拉会话详情兜底；进会话后通知 ChatView 定位到具体消息。
    private func openConversation(for hit: MessageSearchHit) async {
        let conversationId = hit.conversationId
        guard conversationId > 0 else {
            app.showToast("会话不存在或已删除")
            return
        }
        if let conversation = app.conversations.first(where: { $0.id == conversationId }) {
            openChat(conversation)
            postJumpToMessage(hit)
            return
        }
        openingHitId = hit.id
        await app.refreshConversations()
        if let conversation = app.conversations.first(where: { $0.id == conversationId }) {
            openingHitId = nil
            openChat(conversation)
            postJumpToMessage(hit)
            return
        }
        do {
            let detail = try await APIClient.shared.fetchConversation(id: conversationId)
            app.upsertConversation(detail.conversation)
            openingHitId = nil
            openChat(detail.conversation)
            postJumpToMessage(hit)
        } catch {
            openingHitId = nil
            app.showToast((error as? ApiError)?.message ?? "会话不存在或已删除")
        }
    }

    /// 等 ChatView 入栈并完成首次加载后再发定位通知，避免通知早于监听注册被丢弃。
    private func postJumpToMessage(_ hit: MessageSearchHit) {
        var info: [String: Any] = [
            "conversationId": hit.conversationId,
            "messageId": hit.message.id
        ]
        if let localId = hit.message.clientId, !localId.isEmpty {
            info["localId"] = localId
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            NotificationCenter.default.post(
                name: .ocJumpToChatMessage,
                object: nil,
                userInfo: info
            )
        }
    }

    private func search() async {
        let text = String(keyword.prefix(50))
        errorText = nil
        groupError = nil
        messageError = nil
        if text.isEmpty {
            users = []
            remoteGroups = []
            messageHits = []
            searching = false
            return
        }
        searching = true
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }

        async let userOutcome = GlobalSearchLoader.users(keyword: text)
        async let groupOutcome = GlobalSearchLoader.groups(keyword: text)
        async let messageOutcome = GlobalSearchLoader.messages(keyword: text)
        let (userResult, groupResult, messageResult) = await (userOutcome, groupOutcome, messageOutcome)
        guard !Task.isCancelled else { return }

        users = userResult.users
        errorText = userResult.error
        remoteGroups = Array(groupResult.groups.prefix(10))
        groupError = groupResult.error
        messageHits = Array(messageResult.hits.prefix(20))
        messageError = messageResult.error
        searching = false
    }
}

/// 搜索结果加载：只依赖 APIClient 与值类型，供 async let 在非隔离上下文调用。
private enum GlobalSearchLoader {
    static func users(keyword: String) async -> (users: [User], error: String?) {
        do {
            let response: UserListResponse = try await APIClient.shared.get(
                "/users/search",
                query: ["q": keyword]
            )
            return (response.users, nil)
        } catch {
            return ([], message(for: error))
        }
    }

    /// 远程群搜索：与 Android 搜索页一致，直接用 /groups/search。
    static func groups(keyword: String) async -> (groups: [GroupSummary], error: String?) {
        do {
            let response = try await APIClient.shared.searchGroups(keyword)
            return (response.groups, nil)
        } catch {
            return ([], message(for: error))
        }
    }

    /// 全局聊天记录：接口默认返回 30 条，页面只展示最近 20 条。
    static func messages(keyword: String) async -> (hits: [MessageSearchHit], error: String?) {
        do {
            let page = try await APIClient.shared.searchMessages(q: keyword, limit: 30)
            return (page.results, nil)
        } catch {
            return ([], message(for: error))
        }
    }

    private static func message(for error: Error) -> String {
        (error as? ApiError)?.message ?? "网络异常，请稍后重试"
    }
}
