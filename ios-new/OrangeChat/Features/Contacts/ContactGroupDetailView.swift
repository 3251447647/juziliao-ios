import SwiftUI

/// 通讯录分组详情：展示分组好友，可进入多选管理成员（整体替换）。
struct ContactGroupDetailView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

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

    private var isVirtual: Bool { (groupId ?? 0) <= 0 }
    private var group: ContactGroup? {
        guard let groupId else { return nil }
        return groups.first { $0.id == groupId }
    }
    private var memberIds: Set<Int> { Set(group?.memberIds ?? []) }
    private var title: String {
        if isVirtual { return "我的好友" }
        let value = group?.displayName ?? initialName
        return value.isEmpty ? "分组详情" : value
    }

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

    private var missingGroup: Bool {
        !isVirtual && loaded && group == nil
    }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isVirtual && !missingGroup {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(managing ? (saving ? "保存中…" : "保存") : "管理") {
                            handleToolbar()
                        }
                        .font(.system(size: 15, weight: .medium))
                        .disabled(saving)
                    }
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .searchable(
                text: $keyword,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索好友"
            )
            .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if loading && !loaded {
            OCLoadingView(text: "正在加载分组…")
        } else if missingGroup {
            OCErrorView(message: errorText ?? "分组不存在或已被删除") {
                Task { await load(force: true) }
            }
        } else {
            friendList
        }
    }

    private var friendList: some View {
        List {
            Section {
                if visibleFriends.isEmpty {
                    OCEmptyState(
                        icon: "person.2",
                        title: isVirtual ? "还没有好友" : "分组内还没有好友",
                        subtitle: isVirtual ? "去通讯录添加好友" : "点击右上角「管理」添加好友"
                    )
                } else {
                    ForEach(visibleFriends) { friend in
                        friendRow(friend)
                            .listRowInsets(EdgeInsets())
                    }
                }
            } header: {
                HStack {
                    Text("\(visibleFriends.count) 位好友")
                    Spacer(minLength: 8)
                    if managing {
                        Text("已选 \(selected.count) 人")
                            .foregroundColor(OCTheme.primary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await load(force: true) }
    }

    @ViewBuilder
    private func friendRow(_ friend: Friend) -> some View {
        if managing {
            Button {
                toggle(friend.user.id)
            } label: {
                rowContent(friend, checked: selected.contains(friend.user.id))
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                UserProfileView(userId: friend.user.id)
            } label: {
                rowContent(friend, checked: nil)
            }
            .listRowInsets(EdgeInsets())
        }
    }

    private func rowContent(_ friend: Friend, checked: Bool?) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: friend.user.avatar,
                size: 44,
                name: friend.user.displayName,
                vipLevel: friend.user.effectiveVipLevel,
                pretty: friend.user.isPretty
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(friend.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .ocNameStyle(
                        vipLevel: friend.user.effectiveVipLevel,
                        pretty: friend.user.isPretty
                    )
                    .lineLimit(1)
                if !friend.user.orangeNumber.isEmpty {
                    Text("橘子号 \(friend.user.orangeNumber)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let checked {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundColor(checked ? OCTheme.primary : OCTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 62)
        .contentShape(Rectangle())
    }

    private func handleToolbar() {
        if managing {
            saveMembers()
        } else {
            selected = memberIds
            managing = true
        }
    }

    private func toggle(_ userId: Int) {
        if selected.contains(userId) {
            selected.remove(userId)
        } else {
            selected.insert(userId)
        }
    }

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
                app.showToast("分组已更新")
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
                if !groups.contains(where: { $0.id == groupId }) {
                    errorText = "分组不存在或已被删除"
                } else {
                    errorText = nil
                }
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
