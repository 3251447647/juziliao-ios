import SwiftUI

/// 全局搜索：用户、群聊、本地会话、聊天记录四段，请求失败互不影响。
struct GlobalSearchView: View {
    @EnvironmentObject private var app: AppState

    @State private var keyword = ""
    @State private var users: [User] = []
    @State private var groups: [GroupSearchItem] = []
    @State private var messageHits: [MessageSearchHit] = []
    @State private var loading = false
    @State private var searched = false
    @State private var errorText: String?
    @State private var retryTick = 0

    private let maxKeywordLength = 50

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                searchField
                content
            }
        }
        .background(OCTheme.background)
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: "\(keyword)#\(retryTick)") {
            await runSearch()
        }
    }

    private var searchField: some View {
        OCInputField(
            placeholder: "搜索好友、群号或聊天记录",
            text: $keyword,
            submitLabel: .search
        )
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .onChange(of: keyword) { value in
            if value.count > maxKeywordLength {
                keyword = String(value.prefix(maxKeywordLength))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if trimmedKeyword.isEmpty {
            OCEmptyState(
                icon: "magnifyingglass",
                title: "搜索好友、群聊或聊天记录",
                subtitle: "输入橘子号、昵称、群名或聊天内容"
            )
            .padding(.top, 30)
        } else if loading && users.isEmpty && groups.isEmpty && messageHits.isEmpty && chatMatches.isEmpty {
            OCLoadingView(text: "搜索中…")
                .padding(.top, 40)
        } else if let errorText, users.isEmpty, groups.isEmpty, messageHits.isEmpty, chatMatches.isEmpty {
            OCErrorView(message: errorText, retry: { retryTick += 1 })
                .padding(.top, 30)
        } else if searched && users.isEmpty && groups.isEmpty && messageHits.isEmpty && chatMatches.isEmpty {
            OCEmptyState(
                icon: "magnifyingglass",
                title: "没有找到相关内容",
                subtitle: "换个关键词试试"
            )
            .padding(.top, 30)
        } else {
            sections
        }
    }

    @ViewBuilder
    private var sections: some View {
        userSection
        groupSection
        chatSection
        messageSection
        if loading {
            OCLoadingView()
        }
    }

    @ViewBuilder
    private var userSection: some View {
        if !users.isEmpty {
            sectionTitle("用户")
            ForEach(users) { user in
                NavigationLink {
                    UserProfileView(userId: user.id)
                } label: {
                    userRow(user)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var groupSection: some View {
        if !groups.isEmpty {
            sectionTitle("群聊")
            ForEach(groups) { group in
                groupLink(group)
            }
        }
    }

    @ViewBuilder
    private var chatSection: some View {
        if !chatMatches.isEmpty {
            sectionTitle("聊天")
            ForEach(chatMatches) { conversation in
                NavigationLink {
                    ConversationEntryView(conversation: conversation)
                } label: {
                    chatRow(conversation)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var messageSection: some View {
        if !messageHits.isEmpty {
            sectionTitle("聊天记录")
            ForEach(messageHits) { hit in
                NavigationLink {
                    ConversationEntryView(conversation: conversation(for: hit), highlightMessageId: hit.message.id)
                } label: {
                    messageRow(hit)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 7)
            .background(OCTheme.background)
    }

    private func userRow(_ user: User) -> some View {
        HStack(spacing: 10) {
            OCAvatar(
                url: user.avatar,
                size: 42,
                corner: 12,
                name: user.displayName,
                vipLevel: user.effectiveVipLevel,
                pretty: user.isPretty
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(user.displayName)
                        .font(.system(size: 15))
                        .ocNameStyle(vipLevel: user.effectiveVipLevel, pretty: user.isPretty)
                        .lineLimit(1)
                    if user.effectiveVipLevel > 0 || user.isPretty {
                        OCTag(text: "VIP\(user.effectiveVipLevel)")
                    }
                }
                Text("橘子号 \(user.orangeNumber)")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 8)
            Text(relationText(user))
                .font(.system(size: 11))
                .foregroundColor(OCTheme.orange)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(OCTheme.card)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
                .padding(.leading, 68)
        }
        .contentShape(Rectangle())
    }

    private func relationText(_ user: User) -> String {
        if user.isFriend == true { return "好友" }
        if user.requestPending == true { return "等待验证" }
        return ""
    }

    @ViewBuilder
    private func groupLink(_ group: GroupSearchItem) -> some View {
        if let conversation = app.conversations.first(where: { $0.isGroup && !$0.isBanned && $0.groupId == group.id }) {
            NavigationLink {
                ConversationEntryView(conversation: conversation)
            } label: {
                groupRow(group)
            }
            .buttonStyle(.plain)
        } else if group.isMember {
            // 已加入但本地会话尚未加载：进群资料页，不能误进「申请加入」页。
            NavigationLink {
                GroupProfileView(groupId: group.id)
            } label: {
                groupRow(group)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                SearchGroupDetailView(group: group)
            } label: {
                groupRow(group)
            }
            .buttonStyle(.plain)
        }
    }

    private func groupRow(_ group: GroupSearchItem) -> some View {
        HStack(spacing: 10) {
            OCAvatar(url: group.avatar, size: 42, corner: 12, name: group.name, isGroup: true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(group.displayName)
                        .font(.system(size: 15))
                        .foregroundColor(group.searchHasPretty ? OCTheme.groupPretty : OCTheme.text)
                        .lineLimit(1)
                    if group.searchHasPretty {
                        OCTag(text: "靓号", colors: [OCTheme.groupPretty, OCTheme.groupPretty])
                    }
                }
                Text(group.searchSubtitle)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(group.searchStatusText)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.orange)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(OCTheme.card)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
                .padding(.leading, 68)
        }
        .contentShape(Rectangle())
    }

    private func chatRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 10) {
            OCAvatar(
                url: conversation.avatar,
                size: 42,
                corner: 12,
                name: conversation.displayTitle,
                vipLevel: conversation.effectivePeerVipLevel,
                pretty: conversation.peerPretty ?? false
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(conversation.displayTitle)
                    .font(.system(size: 15))
                    .ocNameStyle(
                        vipLevel: conversation.effectivePeerVipLevel,
                        pretty: conversation.peerPretty ?? false
                    )
                    .lineLimit(1)
                Text(conversation.lastMessage?.previewText ?? "")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(OCTheme.card)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
                .padding(.leading, 68)
        }
        .contentShape(Rectangle())
    }

    private func messageRow(_ hit: MessageSearchHit) -> some View {
        HStack(spacing: 10) {
            OCAvatar(
                url: hit.conversationAvatar,
                size: 42,
                corner: 12,
                name: hit.conversationTitle,
                isGroup: hit.conversationType == "group"
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(hit.conversationTitle.isEmpty
                         ? (hit.conversationType == "group" ? "群聊" : "聊天")
                         : hit.conversationTitle)
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(TimeText.list(hit.message.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Text(messagePreview(hit))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(OCTheme.card)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
                .padding(.leading, 68)
        }
        .contentShape(Rectangle())
    }

    private func messagePreview(_ hit: MessageSearchHit) -> String {
        let preview = Formatters.preview(hit.message)
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if hit.conversationType == "group" {
            let sender = hit.message.senderName
            return sender.isEmpty ? preview : "\(sender)：\(preview)"
        }
        return preview
    }

    private var trimmedKeyword: String {
        keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var chatMatches: [Conversation] {
        let query = trimmedKeyword
        guard !query.isEmpty else { return [] }
        return Array(
            app.conversations
                .filter { !$0.isGroup && !$0.isBanned && $0.displayTitle.localizedCaseInsensitiveContains(query) }
                .prefix(20)
        )
    }

    private func conversation(for hit: MessageSearchHit) -> Conversation {
        var item = Conversation()
        item.id = hit.conversationId
        item.type = hit.conversationType.isEmpty ? "direct" : hit.conversationType
        item.title = hit.conversationTitle
        item.avatar = hit.conversationAvatar
        return item
    }

    private func runSearch() async {
        let query = trimmedKeyword
        guard !query.isEmpty else {
            users = []
            groups = []
            messageHits = []
            searched = false
            loading = false
            errorText = nil
            return
        }

        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }

        loading = true
        errorText = nil

        async let userResult = fetchUsers(query)
        async let groupResult = fetchGroups(query)
        async let messageResult = fetchMessages(query)
        let (userOutcome, groupOutcome, messageOutcome) = await (userResult, groupResult, messageResult)

        guard !Task.isCancelled else { return }

        users = (try? userOutcome.get()) ?? []
        groups = (try? groupOutcome.get()) ?? []
        messageHits = Array(((try? messageOutcome.get()) ?? []).prefix(20))

        if users.isEmpty, groups.isEmpty, messageHits.isEmpty {
            let failure: Error?
            switch userOutcome {
            case .failure(let error): failure = error
            case .success:
                switch groupOutcome {
                case .failure(let error): failure = error
                case .success:
                    switch messageOutcome {
                    case .failure(let error): failure = error
                    case .success: failure = nil
                    }
                }
            }
            if let failure {
                errorText = OCPageError.text(of: failure)
            }
        }
        searched = true
        loading = false
    }

    private func fetchUsers(_ query: String) async -> Result<[User], Error> {
        do {
            let page: UserListResponse = try await APIClient.shared.get(
                Endpoints.Path.usersSearch,
                query: ["q": query]
            )
            return .success(page.users.filter { $0.id != app.me?.id })
        } catch {
            return .failure(error)
        }
    }

    private func fetchGroups(_ query: String) async -> Result<[GroupSearchItem], Error> {
        do {
            let page: GroupSearchResponse = try await APIClient.shared.get(
                Endpoints.Path.groupsSearch,
                query: ["q": query]
            )
            return .success(page.groups)
        } catch {
            return .failure(error)
        }
    }

    private func fetchMessages(_ query: String) async -> Result<[MessageSearchHit], Error> {
        do {
            let page: MessageSearchPage = try await APIClient.shared.get(
                Endpoints.Path.messageSearch,
                query: ["q": query, "limit": "20"]
            )
            return .success(page.results)
        } catch {
            return .failure(error)
        }
    }
}
