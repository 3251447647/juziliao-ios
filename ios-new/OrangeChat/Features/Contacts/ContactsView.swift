import SwiftUI

/// 通讯录：顶部搜索 + 新朋友 / 通知入口 + 分组 / 好友 / 群聊三个分段。
struct ContactsView: View {
    @EnvironmentObject private var app: AppState
    @State private var tab = 0
    @State private var keyword = ""
    @State private var loading = false
    @State private var refreshing = false
    @State private var profileGroupId = 0
    @State private var showGroupProfile = false

    private var unreadGroupNotices: Int {
        app.notices.filter { $0.type == "group" && !$0.isRead }.count
    }

    private var unreadSystemNotices: Int {
        app.notices.filter { $0.type != "friend" && $0.type != "group" && !$0.isRead }.count
    }

    private var groupChats: [Conversation] {
        app.conversations.filter { $0.isGroup && !$0.isBanned }
    }

    private var filteredFriends: [Friend] {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return app.friends }
        return app.friends.filter { friend in
            friend.displayName.lowercased().contains(text)
                || friend.user.orangeNumber.contains(text)
                || friend.user.displayName.lowercased().contains(text)
        }
    }

    private var sections: [(letter: String, friends: [Friend])] {
        let grouped = Dictionary(grouping: filteredFriends) { (friend: Friend) -> String in
            NameInitial.of(friend.displayName)
        }
        return grouped
            .map { (letter: $0.key, friends: $0.value.sorted { $0.displayName < $1.displayName }) }
            .sorted { lhs, rhs in
                if lhs.letter == "#" { return false }
                if rhs.letter == "#" { return true }
                return lhs.letter < rhs.letter
            }
    }

    var body: some View {
        List {
            Section {
                navigationRow(destination: { AddFriendView(initialKeyword: keyword) }, label: { searchBar })
                navigationRow { NewFriendsView() } label: {
                    OCIconRow(icon: "person.crop.circle.badge.plus", title: "新的朋友") {
                        OCBadge(count: app.pendingIncomingCount)
                    }
                }
                navigationRow { NoticesView(type: "group", title: "群通知") } label: {
                    OCIconRow(icon: "megaphone.fill", tint: OCTheme.groupPretty, title: "群通知") {
                        OCBadge(count: unreadGroupNotices)
                    }
                }
                navigationRow { NoticesView(type: "system", title: "系统通知") } label: {
                    OCIconRow(icon: "bell.badge.fill", tint: OCTheme.gold, title: "系统通知") {
                        OCBadge(count: unreadSystemNotices)
                    }
                }
                Picker("", selection: $tab) {
                    Text("好友").tag(0)
                    Text("群聊").tag(1)
                }
                .pickerStyle(.segmented)
            }

            contentSection
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await reload() }
        .navigationTitle("通讯录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    AddFriendView()
                } label: {
                    Image(systemName: "person.badge.plus")
                }
            }
        }
        .navigationDestination(isPresented: $showGroupProfile) {
            if profileGroupId > 0 {
                GroupProfileView(groupId: profileGroupId)
            }
        }
        .task { await loadIfNeeded() }
    }

    private func navigationRow<Destination: View, Label: View>(
        @ViewBuilder destination: () -> Destination,
        @ViewBuilder label: () -> Label
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            label()
        }
    }

    @ViewBuilder
    private var contentSection: some View {
        if tab == 0 {
            friendsSection
        } else {
            groupsSection
        }
    }

    @ViewBuilder
    private var friendsSection: some View {
        if app.friends.isEmpty {
            Section {
                if loading {
                    OCLoadingView()
                } else {
                    emptyRow
                }
            }
        } else if filteredFriends.isEmpty {
            Section {
                OCEmptyState(icon: "magnifyingglass", title: "没有找到「\(keyword)」")
            }
        } else {
            ForEach(sections, id: \.letter) { section in
                Section {
                    ForEach(section.friends) { friend in
                        friendRow(friend)
                    }
                } header: {
                    Text(section.letter)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
        }
    }

    private func friendRow(_ friend: Friend) -> some View {
        NavigationLink {
            UserProfileView(userId: friend.user.id)
        } label: {
            OCContactRow(user: friend.user, name: friend.displayName, showsChevron: false)
        }
        .listRowInsets(EdgeInsets())
    }

    @ViewBuilder
    private var groupsSection: some View {
        Section {
            NavigationLink {
                CreateGroupView()
            } label: {
                OCIconRow(icon: "plus.circle.fill", title: "创建群聊", subtitle: "选择好友，快速建群")
            }
            .listRowInsets(EdgeInsets())
            NavigationLink {
                GroupSearchView()
            } label: {
                OCIconRow(icon: "magnifyingglass", title: "搜索群聊", subtitle: "按群名称或群号查找")
            }
            .listRowInsets(EdgeInsets())
            NavigationLink {
                ContactGroupManageView()
            } label: {
                OCIconRow(icon: "folder.fill", title: "通讯录分组", subtitle: "按关系给好友分组")
            }
            .listRowInsets(EdgeInsets())
        }

        if groupChats.isEmpty {
            Section {
                OCEmptyState(icon: "person.3", title: "还没有群聊", subtitle: "被邀请进群或创建群聊后会显示在这里")
            }
        } else {
            Section {
                ForEach(groupChats) { conversation in
                    groupRow(conversation)
                }
            } header: {
                Text("我加入的群聊")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
    }

    private func groupRow(_ conversation: Conversation) -> some View {
        NavigationLink {
            ConversationEntryView(conversation: conversation)
        } label: {
            HStack(spacing: 12) {
                OCAvatar(
                    url: conversation.avatar,
                    size: 44,
                    corner: 12,
                    name: conversation.displayTitle,
                    isGroup: true
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(conversation.displayTitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text("\(Formatters.count(conversation.memberCount ?? 0)) 人")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Spacer(minLength: 8)
                OCBadge(count: conversation.unread)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .listRowInsets(EdgeInsets())
        .contextMenu {
            if let groupId = conversation.groupId, groupId > 0 {
                Button {
                    profileGroupId = groupId
                    showGroupProfile = true
                } label: {
                    Label("群资料", systemImage: "info.circle")
                }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if let groupId = conversation.groupId, groupId > 0 {
                Button {
                    profileGroupId = groupId
                    showGroupProfile = true
                } label: {
                    Label("群资料", systemImage: "info.circle")
                }
                .tint(OCTheme.primary)
            }
        }
    }

    private var emptyRow: some View {
        OCEmptyState(icon: "person.2", title: "还没有好友", subtitle: "搜索橘子号或昵称，找到好友并打招呼")
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText)
            TextField("搜索好友或橘子号", text: $keyword)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.text)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !keyword.isEmpty {
                Button {
                    keyword = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func loadIfNeeded() async {
        guard !loading else { return }
        loading = true
        await reload()
        loading = false
    }

    private func reload() async {
        refreshing = true
        await app.refreshFriends()
        await app.refreshRequests()
        await app.refreshNotices()
        await app.refreshConversations()
        if let error = app.friendsError, app.friends.isEmpty {
            app.showToast(error)
        }
        refreshing = false
    }
}