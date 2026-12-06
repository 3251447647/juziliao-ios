import SwiftUI
import Foundation

private struct FriendSection: Identifiable {
    let letter: String
    let friends: [Friend]

    var id: String { letter }
}

private enum ContactTab: String, CaseIterable, Identifiable {
    case grouped = "分组"
    case friends = "好友"
    case groupChats = "群聊"

    var id: String { rawValue }
}

@MainActor
struct ContactsView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var tab: ContactTab = .grouped
    @State private var loading = true
    @State private var hasLoaded = false
    @State private var showAddFriend = false
    @State private var showCreateGroup = false
    @State private var openedConversation: Conversation?
    @State private var showChat = false
    @State private var cachedSorted: [Friend] = []
    @State private var cachedSections: [FriendSection] = []
    @State private var contactGroups: [ContactGroup] = []
    @State private var groupsLoading = false
    @State private var groupsError: String?
    @State private var groupNameDialog: GroupNameDialog?
    @State private var groupNameInput = ""
    @State private var deleteTarget: ContactGroup?

    private var sortedFriends: [Friend] {
        if cachedSorted.isEmpty && !app.friends.isEmpty {
            return Self.sortFriends(app.friends)
        }
        return cachedSorted
    }

    private var groupedFriends: [FriendSection] {
        if cachedSections.isEmpty && !app.friends.isEmpty {
            return Self.groupFriends(sortedFriends)
        }
        return cachedSections
    }

    /// 排序 + 分组只在好友数据变化时重建一次，避免每次 body 重算。
    private func rebuildFriendIndex() {
        let sorted = Self.sortFriends(app.friends)
        cachedSorted = sorted
        cachedSections = Self.groupFriends(sorted)
    }

    private static func sortFriends(_ friends: [Friend]) -> [Friend] {
        friends.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    private static func groupFriends(_ sorted: [Friend]) -> [FriendSection] {
        var buckets: [String: [Friend]] = [:]
        for friend in sorted {
            buckets[NameInitial.of(friend.displayName), default: []].append(friend)
        }
        return NameInitial.indexLetters.compactMap { letter -> FriendSection? in
            guard let items = buckets[letter], !items.isEmpty else { return nil }
            return FriendSection(letter: letter, friends: items)
        }
    }

    private var groupConversations: [Conversation] {
        app.conversations.filter { $0.isGroup }
    }


    var body: some View {
        VStack(spacing: 0) {
            searchRow
            entries
            tabBar
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("联系人")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddFriend = true
                } label: {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(OCTheme.text)
                }
                .accessibilityLabel("添加朋友")
            }
        }
        .task {
            rebuildFriendIndex()
            if !hasLoaded {
                await load()
            }
        }
        .onChange(of: app.friends) { _ in
            rebuildFriendIndex()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocFriendsChanged)) { _ in
            Task { await load(refresh: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocContactGroupsChanged)) { _ in
            Task { await loadContactGroups() }
        }
        .navigationDestination(isPresented: $showAddFriend) {
            AddFriendView()
        }
        .navigationDestination(isPresented: $showCreateGroup) {
            CreateGroupView()
        }
        .navigationDestination(isPresented: $showChat) {
            if let conversation = openedConversation {
                ChatView(conversation: conversation)
            }
        }
        .sheet(item: $groupNameDialog) { dialog in
            GroupNameEditorSheet(
                title: dialog.title,
                name: $groupNameInput
            ) {
                switch dialog {
                case .create:
                    createGroup()
                case .rename(let group):
                    renameGroup(group)
                }
            }
        }
        .confirmationDialog(
            "删除分组",
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) { deleteGroup() }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("删除后分组内的联系人不会被删除。")
        }
    }

    // MARK: - 搜索与入口

    private var searchRow: some View {
        NavigationLink(destination: HomeSearchView()) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundColor(OCTheme.secondaryText)
                Text("搜索")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .background(OCTheme.dynamic(light: 0xF7F7F8, dark: 0x26262C))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var entries: some View {
        VStack(spacing: 0) {
            NavigationLink(destination: NewFriendsView()) {
                entryRow(
                    icon: "person.crop.circle.badge.plus",
                    title: "新朋友",
                    badge: app.pendingIncomingCount
                )
            }
            .buttonStyle(.plain)

            entryDivider

            NavigationLink(destination: GroupNoticesView()) {
                entryRow(
                    icon: "bell.badge.fill",
                    title: "群通知",
                    badge: app.unreadGroupNoticeCount
                )
            }
            .buttonStyle(.plain)

            entryDivider

            NavigationLink(destination: NoticesView(scope: .system)) {
                entryRow(
                    icon: "megaphone.fill",
                    title: "系统通知",
                    badge: app.unreadSystemNoticeCount
                )
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private var entryDivider: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.leading, 60)
    }

    private func entryRow(icon: String, title: String, badge: Int) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(OCTheme.primary.opacity(0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
            Spacer()
            if badge > 0 {
                OCBadge(count: badge)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    // MARK: - Tabs

    private var tabBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(ContactTab.allCases) { item in
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            tab = item
                        }
                    } label: {
                        ZStack(alignment: .bottom) {
                            Text(item.rawValue)
                                .font(.system(size: 14, weight: tab == item ? .semibold : .regular))
                                .foregroundColor(tab == item ? OCTheme.primary : OCTheme.secondaryText)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            if tab == item {
                                Capsule()
                                    .fill(OCTheme.primary)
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
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
        .background(OCTheme.card)
    }

    // MARK: - 内容

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .grouped:
            groupedContent
        case .friends:
            friendsContent
        case .groupChats:
            groupChatContent
        }
    }

    private var groupedContent: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 4) {
                    Text("分组")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer()
                    Button {
                        groupNameInput = ""
                        groupNameDialog = .create
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .semibold))
                            Text("新建分组")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundColor(OCTheme.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                OCSectionCard {
                    NavigationLink(destination: ContactGroupDetailView(group: nil)) {
                        groupListRow(
                            icon: "person.2.fill",
                            name: "我的好友",
                            count: app.friends.count
                        )
                    }
                    .buttonStyle(.plain)

                    ForEach(contactGroups) { group in
                        OCRowDivider(leading: 52)
                        HStack(spacing: 0) {
                            NavigationLink(destination: ContactGroupDetailView(group: group)) {
                                groupListRow(
                                    icon: "folder.fill",
                                    name: group.displayName,
                                    count: memberCount(of: group)
                                )
                            }
                            .buttonStyle(.plain)

                            Menu {
                                Button {
                                    beginRename(group)
                                } label: {
                                    Label("重命名", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    deleteTarget = group
                                } label: {
                                    Label("删除分组", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .frame(width: 40, height: 44)
                                    .contentShape(Rectangle())
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)

                if groupsLoading && contactGroups.isEmpty {
                    OCSkeletonList(count: 3)
                } else if let error = groupsError, contactGroups.isEmpty {
                    OCErrorView(message: error) {
                        Task { await loadContactGroups() }
                    }
                } else if contactGroups.isEmpty {
                    compactEmptyHint(
                        icon: "folder.badge.plus",
                        title: "还没有自建分组",
                        actionTitle: "新建分组"
                    ) {
                        groupNameInput = ""
                        groupNameDialog = .create
                    }
                }

                Color.clear
                    .frame(height: 12)
            }
        }
        .refreshable {
            await app.refreshFriends()
            await loadContactGroups()
        }
    }

    private func groupListRow(icon: String, name: String, count: Int) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(OCTheme.primary.opacity(0.12))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }
            Text(name)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text("\(count)人")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText.opacity(0.6))
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func memberCount(of group: ContactGroup) -> Int { group.memberCount }

    private var friendsContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if loading && app.friends.isEmpty {
                        OCSkeletonList(count: 7)
                            .padding(.top, 4)
                            .transition(.opacity)
                    } else if let error = app.friendsError, app.friends.isEmpty {
                        OCErrorView(message: error) {
                            Task { await load() }
                        }
                        .padding(.top, 50)
                    } else if app.friends.isEmpty {
                        compactEmptyHint(
                            icon: "person.2",
                            title: "还没有好友",
                            actionTitle: "添加好友"
                        ) {
                            showAddFriend = true
                        }
                    } else {
                        friendRows
                    }

                    Color.clear
                        .frame(height: 12)
                }
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 0.22),
                    value: sortedFriends.map { $0.id }
                )
                .animation(
                    reduceMotion ? nil : .easeOut(duration: 0.25),
                    value: loading
                )
            }
            .refreshable {
                await load(refresh: true)
            }
            .overlay(alignment: .trailing) {
                if !groupedFriends.isEmpty {
                    indexBar(proxy: proxy)
                }
            }
        }
    }

    @ViewBuilder
    private var friendRows: some View {
        ForEach(groupedFriends) { section in
            letterHeader(section.letter)
                .id(section.letter)
            ForEach(section.friends) { friend in
                NavigationLink(destination: UserProfileView(userId: friend.user.id)) {
                    friendRow(friend)
                }
                .buttonStyle(.plain)
                .transition(.opacity.combined(with: .move(edge: .top)))
                if friend.id != section.friends.last?.id {
                    Rectangle()
                        .fill(OCTheme.separator)
                        .frame(height: 0.5)
                        .padding(.leading, 76)
                }
            }
        }
    }

    private func letterHeader(_ letter: String) -> some View {
        HStack {
            Text(letter)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(OCTheme.background)
    }

    private func friendRow(_ friend: Friend) -> some View {
        let vipLevel = friend.user.effectiveVipLevel
        let pretty = friend.user.isPretty
        return HStack(spacing: 12) {
            OCAvatar(
                url: friend.user.avatar,
                size: 48,
                corner: 10,
                name: friend.displayName,
                vipLevel: vipLevel,
                pretty: pretty,
                glow: false
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    OCUserNameLine(
                        name: friend.displayName,
                        vipLevel: vipLevel,
                        pretty: pretty,
                        prettyNumber: friend.user.orangeNumber,
                        font: .system(size: 15, weight: .medium),
                        badgeHeight: 13,
                        animatedBadges: false
                    )
                }
                HStack(spacing: 5) {
                    if friend.user.online == true {
                        Circle()
                            .fill(OCTheme.online)
                            .frame(width: 6, height: 6)
                    }
                    Text(signatureText(friend))
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 16)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .background(OCTheme.card)
        .contentShape(Rectangle())
    }

    private func signatureText(_ friend: Friend) -> String {
        let signature = (friend.user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return signature.isEmpty ? "暂无签名" : signature
    }

    private var groupChatContent: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                groupSearchEntry
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                if app.conversationLoading && groupConversations.isEmpty {
                    OCSkeletonList(count: 6)
                        .padding(.top, 4)
                        .transition(.opacity)
                } else if groupConversations.isEmpty {
                    compactEmptyHint(
                        icon: "person.3",
                        title: "还没有群聊",
                        actionTitle: "创建群聊"
                    ) {
                        showCreateGroup = true
                    }
                } else {
                    groupHeader
                    ForEach(groupConversations) { conversation in
                        Button {
                            openedConversation = conversation
                            showChat = true
                        } label: {
                            groupRow(conversation)
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        if conversation.id != groupConversations.last?.id {
                            Rectangle()
                                .fill(OCTheme.separator)
                                .frame(height: 0.5)
                                .padding(.leading, 76)
                        }
                    }
                }

                Color.clear
                    .frame(height: 12)
            }
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.22),
                value: groupConversations.map { $0.id }
            )
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.25),
                value: app.conversationLoading
            )
        }
        .refreshable {
            await app.refreshConversations()
        }
    }

    /// 群聊 tab 顶部搜索入口：跳「加入群聊」，可按群名/群靓号查找到后申请。
    private var groupSearchEntry: some View {
        NavigationLink(destination: GroupSearchView()) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Text("搜索群聊 / 群号")
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.5))
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var groupHeader: some View {
        HStack(spacing: 4) {
            Text("我的群聊（\(groupConversations.count)）")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Spacer()
            Button {
                showCreateGroup = true
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                    Text("创建")
                        .font(.system(size: 12))
                }
                .foregroundColor(OCTheme.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private func groupRow(_ conversation: Conversation) -> some View {
        let pretty = conversation.groupIsPretty
        let memberCount = conversation.memberCount ?? 0
        let title = conversation.title.isEmpty ? "群聊" : conversation.title
        return HStack(spacing: 12) {
            OCAvatar(
                url: conversation.avatar,
                size: 48,
                corner: 12,
                name: title,
                isGroup: true,
                pretty: pretty,
                glow: false
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .ocGroupNameStyle(pretty: pretty)
                        .lineLimit(1)
                    if pretty {
                        OCGroupPrettyBadge()
                    }
                }
                Text(memberCount > 0 ? "\(memberCount)人" : "群聊")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if conversation.unread > 0 {
                OCBadge(count: conversation.unread)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .background(OCTheme.card)
        .contentShape(Rectangle())
    }

    private func compactEmptyHint(
        icon: String,
        title: String,
        actionTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 4)
            Button(action: action) {
                Text(actionTitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
    }

    private func indexBar(proxy: ScrollViewProxy) -> some View {
        let available = Set(groupedFriends.map { $0.letter })
        return VStack(spacing: 1) {
            ForEach(NameInitial.indexLetters, id: \.self) { letter in
                let enabled = available.contains(letter)
                Button {
                    guard enabled else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(letter, anchor: .top)
                    }
                } label: {
                    Text(letter)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(enabled ? OCTheme.primary : OCTheme.secondaryText.opacity(0.35))
                        .frame(width: 18, height: 13)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
        .background(OCTheme.fieldBackground.opacity(0.92))
        .clipShape(Capsule())
        .padding(.trailing, 2)
    }

    // MARK: - 分组数据

    private func loadContactGroups() async {
        groupsLoading = true
        defer { groupsLoading = false }
        do {
            let groups = try await APIClient.shared.fetchContactGroups()
            contactGroups = sortGroups(groups)
            groupsError = nil
        } catch {
            if contactGroups.isEmpty {
                groupsError = (error as? ApiError)?.message ?? "分组加载失败，请稍后重试"
            }
        }
    }

    private func sortGroups(_ groups: [ContactGroup]) -> [ContactGroup] {
        groups.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id < $1.id
        }
    }

    private func normalizedGroupName(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(12))
    }

    private func createGroup() {
        let name = normalizedGroupName(groupNameInput)
        guard !name.isEmpty else {
            app.showToast("请输入分组名称")
            return
        }
        groupNameInput = ""
        Task {
            do {
                let group = try await APIClient.shared.createContactGroup(name: name)
                contactGroups = sortGroups(contactGroups + [group])
                groupsError = nil
            } catch {
                app.showToast((error as? ApiError)?.message ?? "创建分组失败，请稍后重试")
            }
        }
    }

    private func beginRename(_ group: ContactGroup) {
        groupNameInput = group.name
        groupNameDialog = .rename(group)
    }

    private func renameGroup(_ target: ContactGroup) {
        let name = normalizedGroupName(groupNameInput)
        guard !name.isEmpty else {
            app.showToast("请输入分组名称")
            return
        }
        Task {
            do {
                let updated = try await APIClient.shared.renameContactGroup(id: target.id, name: name)
                if let index = contactGroups.firstIndex(where: { $0.id == updated.id }) {
                    contactGroups[index] = updated
                }
                contactGroups = sortGroups(contactGroups)
            } catch {
                app.showToast((error as? ApiError)?.message ?? "重命名失败，请稍后重试")
            }
        }
    }

    private func deleteGroup() {
        guard let target = deleteTarget else { return }
        deleteTarget = nil
        Task {
            do {
                try await APIClient.shared.deleteContactGroup(id: target.id)
                contactGroups.removeAll { $0.id == target.id }
                app.showToast("分组已删除")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "删除失败，请稍后重试")
            }
        }
    }

    private func load(refresh: Bool = false) async {
        if !refresh {
            loading = true
        }
        await app.refreshFriends()
        await app.refreshRequests()
        await app.refreshNotices()
        await loadContactGroups()
        if refresh || app.conversations.isEmpty {
            await app.refreshConversations()
        }
        loading = false
        hasLoaded = true
    }
}

private enum GroupNameDialog: Identifiable {
    case create
    case rename(ContactGroup)

    var id: String {
        switch self {
        case .create:
            return "create"
        case .rename(let group):
            return "rename-\(group.id)"
        }
    }

    var title: String {
        switch self {
        case .create:
            return "新建分组"
        case .rename:
            return "重命名分组"
        }
    }
}

/// 分组名称编辑弹层：输入即限制 12 字，保存后由调用方发请求。
private struct GroupNameEditorSheet: View {
    let title: String
    @Binding var name: String
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                TextField("请输入分组名称", text: $name)
                    .font(.system(size: 16))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .focused($focused)
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(OCTheme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onChange(of: name) { value in
                        if value.count > 12 {
                            name = String(value.prefix(12))
                        }
                    }

                HStack {
                    Text("最多 12 个字")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer()
                    Text("\(name.count)/12")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }

                Spacer(minLength: 0)
            }
            .padding(20)
            .background(OCTheme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                    .foregroundColor(OCTheme.secondaryText)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(OCTheme.primary)
                    .disabled(trimmed.isEmpty)
                }
            }
        }
        .presentationDetents([.height(220)])
        .onAppear {
            focused = true
        }
    }
}
