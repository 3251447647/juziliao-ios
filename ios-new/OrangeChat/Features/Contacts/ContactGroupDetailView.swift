import SwiftUI

/// 通讯录分组详情：groupId 为 nil 时展示「我的好友」全量列表；自建分组可进入多选管理成员。
/// 版式对齐 `ContactGroupDetailScreen.kt`：好友行 48 头像（圆角 14）、分割线左缩进 76。
struct ContactGroupDetailView: View {
    @EnvironmentObject private var app: AppState

    /// nil 表示「我的好友」虚拟分组，只读。
    let groupId: Int?
    var initialName: String = ""

    @State private var groups: [ContactGroup] = []
    @State private var loading = true
    @State private var loaded = false
    @State private var errorText: String?
    @State private var managing = false
    @State private var selected: Set<Int> = []
    @State private var saving = false
    @State private var keyword = ""
    @State private var addFriendTarget = false

    private var isVirtual: Bool { (groupId ?? 0) <= 0 }
    private var group: ContactGroup? {
        guard let groupId else { return nil }
        return groups.first { $0.id == groupId }
    }
    private var memberIds: Set<Int> { Set(group?.memberIds ?? []) }
    private var title: String {
        if isVirtual { return "我的好友" }
        let value = group?.displayName ?? initialName
        return value.isEmpty ? "分组" : value
    }
    private var missingGroup: Bool { !isVirtual && loaded && group == nil }

    private var friends: [Friend] {
        let all = app.friends.sorted { $0.displayName < $1.displayName }
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return all }
        return all.filter { friend in
            friend.displayName.lowercased().contains(text)
                || friend.user.displayName.lowercased().contains(text)
                || friend.user.orangeNumber.lowercased().contains(text)
        }
    }

    private var visibleFriends: [Friend] {
        isVirtual ? friends : friends.filter { memberIds.contains($0.user.id) }
    }

    var body: some View {
        content
            // Android: Box(fillMaxSize).background(Bg)，好友行自身是 CardWhite
            .background(OCTheme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Android `PageScaffold(subtitle = 全部好友 / 共 N 人)`
                ToolbarItem(placement: .principal) {
                    OCNavTitle(
                        title: title,
                        subtitle: isVirtual ? "全部好友" : "共 \(memberIds.count) 人"
                    )
                }
                if !isVirtual && !missingGroup {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        if managing {
                            Button(saving ? "保存中…" : "保存") {
                                saveMembers()
                            }
                            .font(OCFont.semibold(13))
                            .foregroundColor(OCTheme.orange)
                            .disabled(saving)
                        } else if group != nil {
                            Button("管理成员") {
                                selected = memberIds
                                managing = true
                            }
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.orange)
                        }
                    }
                }
            }
            .navigationDestination(isPresented: $addFriendTarget) {
                AddFriendView()
            }
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if loading && !loaded {
            OCLoadingView()
                .frame(maxHeight: .infinity)
        } else if missingGroup {
            OCErrorView(message: errorText ?? "分组不存在或已被删除") {
                Task { await load(force: true) }
            }
            .frame(maxHeight: .infinity)
        } else if managing {
            memberPicker
        } else if friends.isEmpty {
            // Android: friends.isEmpty() -> EmptyState(96 圆 + 标题 + 提示 + action)
            OCContactsEmpty(
                icon: "person.2",
                title: "还没有好友",
                hint: "添加好友后可以分组管理",
                actionTitle: "添加好友",
                action: { addFriendTarget = true }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if visibleFriends.isEmpty {
            OCContactsEmpty(
                icon: "person.2",
                title: "分组里还没有好友",
                hint: "点右上角「管理成员」把好友加入分组",
                actionTitle: "管理成员",
                action: {
                    selected = memberIds
                    managing = true
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            friendList
        }
    }

    private var friendList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(visibleFriends) { friend in
                    VStack(spacing: 0) {
                        NavigationLink {
                            UserProfileView(userId: friend.user.id)
                        } label: {
                            OCFriendRow(user: friend.user, name: friend.displayName)
                        }
                        .buttonStyle(.plain)
                        OCRowDivider(inset: 76)
                    }
                }
                Color.clear.frame(height: 16)
            }
        }
        .refreshable { await load(force: true) }
    }

    private var memberPicker: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("已选 \(selected.count) 人")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 8)
                Button("全选") {
                    selected = Set(friends.map { $0.user.id })
                }
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.orange)
                .padding(.horizontal, 8)

                Button("清空") {
                    selected = []
                }
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(OCTheme.card)
            OCRowDivider(inset: 0)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(OCFont.regular(18))
                    .foregroundColor(OCTheme.secondaryText)
                ZStack(alignment: .leading) {
                    if keyword.isEmpty {
                        Text("搜索昵称或橘子号")
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    TextField("", text: $keyword)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.text)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            if friends.isEmpty {
                // Android: 可见性判据是 visible（搜索过滤后），空态文案区分「没有好友」与「无匹配」
                Text(visibleFriends.isEmpty ? "还没有好友" : "没有找到匹配的好友")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(friends) { friend in
                            pickerRow(friend)
                            OCRowDivider(inset: 56)
                        }
                        Color.clear.frame(height: 16)
                    }
                }
            }
        }
    }

    private func pickerRow(_ friend: Friend) -> some View {
        let checked = selected.contains(friend.user.id)
        return Button {
            if checked {
                selected.remove(friend.user.id)
            } else {
                selected.insert(friend.user.id)
            }
        } label: {
            // Android `MemberPicker` 行：Row(end 14) → Checkbox → 文本列(weight, 上下 10) → 36 头像(圆角 10)。
            HStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(checked ? OCTheme.orange : Color.clear)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(checked ? OCTheme.orange : OCTheme.secondaryText, lineWidth: 1.5)
                    if checked {
                        Image(systemName: "checkmark")
                            .font(OCFont.bold(12))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 20, height: 20)
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 0) {
                    Text(friend.displayName)
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text("橘子号 \(friend.user.orangeNumber)")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                        .padding(.top, 2)
                }
                .padding(.vertical, 10)
                Spacer(minLength: 8)
                OCAvatar(url: friend.user.avatar, size: 36, corner: 10, name: friend.displayName)
            }
            .padding(.trailing, 14)
            .background(OCTheme.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 业务

    private func saveMembers() {
        guard let group, !saving else { return }
        saving = true
        let ids = selected.sorted()
        Task {
            do {
                let updated = try await GroupService.setContactGroupMembers(id: group.id, userIds: ids)
                if let index = groups.firstIndex(where: { $0.id == updated.id }) {
                    groups[index] = updated
                } else {
                    groups.append(updated)
                }
                managing = false
                app.showToast("已更新分组，共 \(updated.memberIds.count) 人")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            saving = false
        }
    }

    private func load(force: Bool = false) async {
        if !force, loaded, !isVirtual { return }
        if !loaded { loading = true }
        do {
            if let groupId, groupId > 0 {
                groups = try await GroupService.contactGroups()
                errorText = groups.contains(where: { $0.id == groupId })
                    ? nil
                    : "分组不存在或已被删除"
            }
            await app.refreshFriends()
            loaded = true
        } catch {
            errorText = OCPageError.text(of: error)
            loaded = true
        }
        loading = false
    }
}
