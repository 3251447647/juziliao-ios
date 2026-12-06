import SwiftUI
import Foundation

@MainActor
struct HomeSearchView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var remoteUsers: [User] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var chatConversation: Conversation?
    @State private var showChat = false
    @State private var profileUserId: Int?
    @State private var showProfile = false
    @FocusState private var focused: Bool

    private var keyword: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var friendIds: Set<Int> {
        Set(app.friends.map { $0.user.id })
    }

    private var filteredConversations: [Conversation] {
        guard !keyword.isEmpty else { return [] }
        return app.conversations.filter { conversation in
            if conversation.title.localizedCaseInsensitiveContains(keyword) { return true }
            if let content = conversation.lastMessage?.content,
               content.localizedCaseInsensitiveContains(keyword) {
                return true
            }
            return false
        }
    }

    private var filteredFriends: [Friend] {
        guard !keyword.isEmpty else { return [] }
        return app.friends.filter { friend in
            friend.displayName.localizedCaseInsensitiveContains(keyword)
                || friend.user.displayName.localizedCaseInsensitiveContains(keyword)
                || friend.user.orangeNumber.localizedCaseInsensitiveContains(keyword)
        }
    }

    private var otherUsers: [User] {
        guard !keyword.isEmpty else { return [] }
        return remoteUsers.filter { user in
            user.id != app.me?.id && !friendIds.contains(user.id)
        }
    }

    private var hasResult: Bool {
        !filteredConversations.isEmpty || !filteredFriends.isEmpty || !otherUsers.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

            ScrollView {
                if keyword.isEmpty {
                    hintView
                } else if searching && !hasResult {
                    OCLoadingView(text: "搜索中…")
                        .padding(.top, 80)
                } else if !hasResult && !searching {
                    if let searchError {
                        OCErrorView(message: searchError)
                            .padding(.top, 70)
                    } else {
                        OCEmptyState(
                            icon: "magnifyingglass",
                            title: "没有找到相关内容",
                            subtitle: "试试搜索其他昵称或橘子号"
                        )
                        .padding(.top, 60)
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if !filteredConversations.isEmpty {
                            resultSection(title: "会话") {
                                ForEach(filteredConversations) { conversation in
                                    Button {
                                        chatConversation = conversation
                                        showChat = true
                                    } label: {
                                        conversationRow(conversation)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !filteredFriends.isEmpty {
                            resultSection(title: "好友") {
                                ForEach(filteredFriends) { friend in
                                    Button {
                                        profileUserId = friend.user.id
                                        showProfile = true
                                    } label: {
                                        userRow(
                                            user: friend.user,
                                            title: friend.displayName,
                                            subtitle: friend.user.signature ?? ""
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !otherUsers.isEmpty {
                            resultSection(title: "用户") {
                                ForEach(otherUsers) { user in
                                    Button {
                                        profileUserId = user.id
                                        showProfile = true
                                    } label: {
                                        userRow(
                                            user: user,
                                            title: user.displayName,
                                            subtitle: "橘子号 \(user.orangeNumber)"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if searching {
                            OCLoadingView(text: "搜索中…")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .ocHidesTabBar()
        .navigationDestination(isPresented: $showChat) {
            if let conversation = chatConversation {
                ChatScreen(conversation: conversation)
            }
        }
        .navigationDestination(isPresented: $showProfile) {
            if let userId = profileUserId {
                UserProfileView(userId: userId)
            }
        }
        .task(id: query) {
            await searchUsers()
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                focused = true
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.secondaryText)
                TextField("搜索会话、好友、橘子号", text: $query)
                    .font(.system(size: 15))
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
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
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(OCTheme.card)
            .clipShape(Capsule())

            Button("取消") {
                dismiss()
            }
            .font(.system(size: 15))
            .foregroundColor(OCTheme.primary)
        }
    }

    private var hintView: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundColor(OCTheme.secondaryText.opacity(0.6))
            Text("搜索会话、好友或橘子号")
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 100)
    }

    @ViewBuilder
    private func resultSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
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

    private func conversationRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: conversation.avatar,
                size: 44,
                corner: 12,
                name: conversation.title,
                isGroup: conversation.isGroup
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(Format.groupTitle(conversation))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(
                        conversation.isGroup && conversation.groupIsPretty
                            ? OCTheme.groupPretty
                            : OCTheme.text
                    )
                    .lineLimit(1)
                Text(Format.messageBody(conversation.lastMessage))
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func userRow(user: User, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            OCAvatar(url: user.avatar, size: 44, name: user.displayName)
            VStack(alignment: .leading, spacing: 4) {
                OCUserNameLine(
                    name: title,
                    vipLevel: user.effectiveVipLevel,
                    pretty: user.isPretty,
                    prettyNumber: user.orangeNumber,
                    font: .system(size: 15, weight: .medium),
                    badgeHeight: 12,
                    animatedBadges: false
                )
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func searchUsers() async {
        let text = keyword
        if text.isEmpty {
            remoteUsers = []
            searching = false
            searchError = nil
            return
        }
        searching = true
        searchError = nil
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }
        do {
            let response: UserListResponse = try await APIClient.shared.get(
                "/users/search",
                query: ["q": text]
            )
            guard !Task.isCancelled else { return }
            remoteUsers = response.users
        } catch {
            guard !Task.isCancelled else { return }
            if let apiError = error as? ApiError, apiError.code != "NETWORK" {
                searchError = apiError.message
            } else {
                searchError = "网络异常，请稍后重试"
            }
            remoteUsers = []
        }
        searching = false
    }
}
