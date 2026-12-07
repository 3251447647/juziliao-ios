import SwiftUI

/// 通讯录：搜索入口 + 新朋友 / 群通知 / 系统通知 + 分组 / 好友 / 群聊 三个分段。
/// 版式对齐 `ContactsScreen.kt`：搜索行 36、入口行 34 图标块、分段高 42 带橙色下划线。
struct ContactsView: View {
    @EnvironmentObject private var app: AppState

    @State private var tab = 0
    @State private var loading = true
    @State private var contactGroups: [ContactGroup] = []
    @State private var creating = false
    @State private var renaming: ContactGroup?
    @State private var deleting: ContactGroup?
    @State private var showCreateDialog = false
    @State private var showRenameDialog = false
    @State private var showDeleteDialog = false
    @State private var busy = false

    private let tabTitles = ["分组", "好友", "群聊"]

    private var unreadGroupNotices: Int {
        app.notices.filter { $0.type == "group" && !$0.isRead }.count
    }

    private var unreadSystemNotices: Int {
        app.notices.filter { $0.type != "friend" && $0.type != "group" && !$0.isRead }.count
    }

    private var groupChats: [Conversation] {
        app.conversations.filter { $0.isGroup && !$0.isBanned }
    }

    private var sortedFriends: [Friend] {
        app.friends.sorted { lhs, rhs in
            let left = NameInitial.of(lhs.displayName)
            let right = NameInitial.of(rhs.displayName)
            if left == right { return lhs.displayName < rhs.displayName }
            if left == "#" { return false }
            if right == "#" { return true }
            return left < right
        }
    }

    private var sections: [(letter: String, friends: [Friend])] {
        var result: [(letter: String, friends: [Friend])] = []
        var current = ""
        for friend in sortedFriends {
            let letter = NameInitial.of(friend.displayName)
            if letter != current || result.isEmpty {
                result.append((letter, []))
                current = letter
            }
            result[result.count - 1].friends.append(friend)
        }
        return result
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        searchRow
                        entries
                        tabs
                        content
                    }
                }
                .background(OCTheme.card)
                .refreshable { await reload() }

                if tab == 1 && !sections.isEmpty {
                    letterIndex(proxy: proxy)
                        .padding(.trailing, 2)
                }
            }
        }
        .background(OCTheme.card)
        .navigationTitle("联系人")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            menuGroup?.displayName ?? "分组操作",
            isPresented: Binding(
                get: { menuGroup != nil },
                set: { if !$0 { menuGroup = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("重命名") {
                renaming = menuGroup
                menuGroup = nil
                showRenameDialog = true
            }
            Button("删除", role: .destructive) {
                deleting = menuGroup
                menuGroup = nil
                showDeleteDialog = true
            }
            Button("取消", role: .cancel) { menuGroup = nil }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    AddFriendView()
                } label: {
                    Image(systemName: "person.badge.plus")
                }
            }
        }
        .task {
            await reload()
            loading = false
        }
        .overlay {
            if showCreateDialog {
                OCInputOverlay(
                    title: "新建分组",
                    placeholder: "分组名称（最多 12 字）",
                    confirmText: creating ? "创建中…" : "创建",
                    maxLength: 12,
                    onConfirm: { name in
                        showCreateDialog = false
                        createGroup(name)
                    },
                    onDismiss: { showCreateDialog = false }
                )
            }
            if showRenameDialog, let group = renaming {
                OCInputOverlay(
                    title: "重命名分组",
                    placeholder: "分组名称（最多 12 字）",
                    initialValue: group.name,
                    maxLength: 12,
                    onConfirm: { name in
                        showRenameDialog = false
                        renameGroup(group, name: name)
                    },
                    onDismiss: { showRenameDialog = false }
                )
            }
            if showDeleteDialog, let group = deleting {
                OCConfirmOverlay(
                    title: "删除分组",
                    message: "删除「\(group.name)」后，好友仍会保留在通讯录中。",
                    confirmText: "删除",
                    danger: true,
                    onConfirm: {
                        showDeleteDialog = false
                        deleteGroup(group)
                    },
                    onDismiss: { showDeleteDialog = false }
                )
            }
        }
    }

    // MARK: 顶部

    private var searchRow: some View {
        NavigationLink {
            GlobalSearchView()
        } label: {
            OCContactsSearchRow()
        }
        .buttonStyle(.plain)
    }

    private var entries: some View {
        VStack(spacing: 0) {
            NavigationLink {
                NewFriendsView()
            } label: {
                OCContactEntryRow(icon: "person.badge.plus", title: "新朋友") {
                    OCContactBadge(count: app.pendingIncomingCount)
                }
            }
            .buttonStyle(.plain)

            OCRowDivider(inset: 60)
            NavigationLink {
                NoticesView(type: "group", title: "群通知")
            } label: {
                OCContactEntryRow(icon: "bell.badge", title: "群通知") {
                    OCContactBadge(count: unreadGroupNotices)
                }
            }
            .buttonStyle(.plain)

            OCRowDivider(inset: 60)
            NavigationLink {
                NoticesView(type: "system", title: "系统通知")
            } label: {
                OCContactEntryRow(icon: "megaphone", title: "系统通知") {
                    OCContactBadge(count: unreadSystemNotices)
                }
            }
            .buttonStyle(.plain)

            OCRowDivider(inset: 0)
        }
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(tabTitles.enumerated()), id: \.offset) { index, title in
                    Button {
                        tab = index
                    } label: {
                        ZStack(alignment: .bottom) {
                            Text(title)
                                .font(tab == index ? OCFont.semibold(14) : OCFont.regular(14))
                                .foregroundColor(tab == index ? OCTheme.orange : OCTheme.secondaryText)
                            if tab == index {
                                Capsule()
                                    .fill(OCTheme.orange)
                                    .frame(width: 18, height: 3)
                                    .padding(.bottom, 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            OCRowDivider(inset: 0)
        }
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        switch tab {
        case 0:
            groupsTab
        case 1:
            friendsTab
        default:
            groupsChatTab
        }
    }

    private var groupsTab: some View {
        VStack(spacing: 0) {
            OCListHeaderRow(
                title: "我的分组（\(contactGroups.count)）",
                actionTitle: "新建分组",
                action: {
                    creating = false
                    showCreateDialog = true
                }
            )

            NavigationLink {
                ContactGroupDetailView(groupId: nil)
            } label: {
                OCContactGroupRow(
                    title: "我的好友",
                    countText: "\(app.friends.count)人",
                    icon: "person.2"
                )
            }
            .buttonStyle(.plain)
            OCRowDivider(inset: 68)

            if contactGroups.isEmpty {
                Text("还没有自定义分组，点上方「新建分组」按关系归类好友")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
            } else {
                ForEach(contactGroups) { group in
                    HStack(spacing: 0) {
                        NavigationLink {
                            ContactGroupDetailView(groupId: group.id, initialName: group.name)
                        } label: {
                            OCContactGroupRow(
                                title: group.displayName,
                                countText: "\(group.memberIds.count)人",
                                icon: "folder.fill",
                                showsChevron: false
                            )
                        }
                        .buttonStyle(.plain)

                        Button {
                            menuGroup = group
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(OCFont.semibold(18))
                                .foregroundColor(OCTheme.secondaryText)
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 8)
                    }
                    OCRowDivider(inset: 68)
                }
            }

            Color.clear.frame(height: 16)
        }
    }

    @State private var menuGroup: ContactGroup?

    private var friendsTab: some View {
        VStack(spacing: 0) {
            if loading && app.friends.isEmpty {
                OCLoadingView()
                    .padding(.vertical, 40)
            } else if app.friends.isEmpty {
                OCEmptyHintLink(icon: "person.2", title: "还没有好友", actionTitle: "添加好友") {
                    AddFriendView()
                }
            } else {
                ForEach(sections, id: \.letter) { section in
                    OCLetterHeader(letter: section.letter)
                        .id("letter-\(section.letter)")
                    ForEach(section.friends) { friend in
                        NavigationLink {
                            UserProfileView(userId: friend.user.id)
                        } label: {
                            OCFriendRow(user: friend.user, name: friend.displayName)
                        }
                        .buttonStyle(.plain)
                        .id("friend-\(friend.user.id)")
                        OCRowDivider(inset: 76)
                    }
                }
                Color.clear.frame(height: 12)
            }
        }
    }

    private var groupsChatTab: some View {
        VStack(spacing: 0) {
            if groupChats.isEmpty {
                OCEmptyHintLink(icon: "person.3", title: "还没有群聊", actionTitle: "创建群聊") {
                    CreateGroupView()
                }
            } else {
                HStack(spacing: 0) {
                    Text("我的群聊（\(groupChats.count)）")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer(minLength: 8)
                    NavigationLink {
                        CreateGroupView()
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "plus")
                                .font(OCFont.regular(14))
                            Text("创建")
                                .font(OCFont.regular(12))
                        }
                        .foregroundColor(OCTheme.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, 16)
                .padding(.trailing, 10)
                .padding(.top, 10)
                .padding(.bottom, 4)

                ForEach(groupChats) { conversation in
                    NavigationLink {
                        ConversationEntryView(conversation: conversation)
                    } label: {
                        OCGroupChatRow(conversation: conversation)
                    }
                    .buttonStyle(.plain)
                    OCRowDivider(inset: 76)
                }
                Color.clear.frame(height: 12)
            }
        }
    }

    private func letterIndex(proxy: ScrollViewProxy) -> some View {
        let letters = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
                       "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z", "#"]
        let available = Set(sections.map { $0.letter })
        return OCLetterIndexBar(letters: letters, enabled: available) { letter in
            withAnimation(.easeOut(duration: 0.18)) {
                proxy.scrollTo("letter-\(letter)", anchor: .top)
            }
        }
    }

    // MARK: 数据

    private func reload() async {
        await app.refreshFriends()
        await app.refreshRequests()
        await app.refreshNotices()
        await app.refreshConversations()
        do {
            contactGroups = try await GroupService.contactGroups()
                .sorted { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
        } catch {
            // 分组加载失败不影响好友与群聊。
        }
    }

    private func createGroup(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !busy else { return }
        busy = true
        creating = true
        Task {
            do {
                let created = try await GroupService.createContactGroup(name: trimmed)
                contactGroups.append(created)
                contactGroups.sort { ($0.sortOrder, $0.id) < ($1.sortOrder, $1.id) }
                app.showToast("已创建分组「\(created.displayName)」")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            creating = false
            busy = false
        }
    }

    private func renameGroup(_ group: ContactGroup, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != group.name, !busy else {
            renaming = nil
            return
        }
        busy = true
        Task {
            do {
                let updated = try await GroupService.renameContactGroup(id: group.id, name: trimmed)
                if let index = contactGroups.firstIndex(where: { $0.id == updated.id }) {
                    contactGroups[index] = updated
                }
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            renaming = nil
            busy = false
        }
    }

    private func deleteGroup(_ group: ContactGroup) {
        guard !busy else { return }
        busy = true
        deleting = nil
        Task {
            do {
                try await GroupService.deleteContactGroup(id: group.id)
                contactGroups.removeAll { $0.id == group.id }
                app.showToast("已删除分组「\(group.displayName)」")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busy = false
        }
    }
}
