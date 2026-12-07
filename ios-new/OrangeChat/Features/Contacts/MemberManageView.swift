import SwiftUI

/// 成员管理：搜索 + 按群主 / 管理员 / 群成员分组。
struct MemberManageView: View {
    @EnvironmentObject private var app: AppState

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var keyword = ""

    private var meId: Int { app.me?.id ?? 0 }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var locked: Bool {
        (detail?.membersHidden ?? false) && !isManager
    }

    private var allMembers: [GroupMember] {
        (detail?.memberList ?? []).sorted { lhs, rhs in
            let left = rank(lhs)
            let right = rank(rhs)
            if left != right { return left < right }
            return lhs.displayName < rhs.displayName
        }
    }

    private var filteredMembers: [GroupMember] {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return allMembers }
        return allMembers.filter { member in
            member.displayName.lowercased().contains(text)
                || member.user.displayName.lowercased().contains(text)
                || member.user.orangeNumber.lowercased().contains(text)
        }
    }

    private var sections: [MemberSection] {
        var result: [MemberSection] = []
        let owners = filteredMembers.filter { $0.isOwnerMember }
        let admins = filteredMembers.filter { !$0.isOwnerMember && $0.isAdminMember }
        let normal = filteredMembers.filter { !$0.isOwnerMember && !$0.isAdminMember }
        if !owners.isEmpty {
            result.append(MemberSection(id: "owner", title: "群主", members: owners))
        }
        if !admins.isEmpty {
            result.append(MemberSection(id: "admin", title: "管理员", members: admins))
        }
        if !normal.isEmpty {
            result.append(MemberSection(id: "member", title: "群成员", members: normal))
        }
        return result
    }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("群成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        InviteMembersView(groupId: groupId)
                    } label: {
                        Image(systemName: "person.badge.plus")
                    }
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .searchable(
                text: $keyword,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索群昵称、昵称或橘子号"
            )
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView(text: "正在加载群成员…")
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群成员加载失败") {
                Task { await load(force: true) }
            }
        } else if locked {
            OCEmptyState(
                icon: "person.crop.circle.badge.questionmark",
                title: "成员信息已隐藏",
                subtitle: "该群开启了成员信息隐藏，仅群主和管理员可查看"
            )
        } else if allMembers.isEmpty {
            OCEmptyState(icon: "person.3", title: "暂无成员")
        } else if filteredMembers.isEmpty {
            OCEmptyState(icon: "magnifyingglass", title: "没有找到「\(keyword)」")
        } else {
            memberList
        }
    }

    private var memberList: some View {
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.members) { member in
                        NavigationLink {
                            GroupMemberSettingsView(groupId: groupId, userId: member.user.id)
                        } label: {
                            memberRow(member)
                        }
                        .listRowInsets(EdgeInsets())
                    }
                } header: {
                    HStack {
                        Text(section.title)
                        Spacer(minLength: 8)
                        Text("\(section.members.count)")
                            .foregroundColor(OCTheme.tertiaryText)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await load(force: true) }
    }

    private func memberRow(_ member: GroupMember) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: member.user.avatar,
                size: 44,
                name: member.displayName,
                vipLevel: member.user.effectiveVipLevel,
                pretty: member.user.isPretty
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(member.displayName)
                        .font(.system(size: 15, weight: .medium))
                        .ocNameStyle(
                            vipLevel: member.user.effectiveVipLevel,
                            pretty: member.user.isPretty
                        )
                        .lineLimit(1)
                    if member.isOwnerMember {
                        GroupRoleTag(title: "群主", color: OCTheme.gold)
                    } else if member.isAdminMember {
                        GroupRoleTag(title: "管理员", color: OCTheme.groupPretty)
                    }
                    if member.user.id == meId {
                        GroupRoleTag(title: "我", color: OCTheme.primary)
                    }
                }
                HStack(spacing: 6) {
                    if !member.user.orangeNumber.isEmpty {
                        Text("橘子号 \(member.user.orangeNumber)")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                    if member.isMuted {
                        Image(systemName: "speaker.slash.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(OCTheme.danger)
                    }
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }

    private func rank(_ member: GroupMember) -> Int {
        if member.isOwnerMember { return 0 }
        if member.isAdminMember { return 1 }
        return 2
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            let value = try await GroupService.detail(groupId)
            detail = value
            errorText = nil
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }
}

private struct MemberSection: Identifiable {
    let id: String
    let title: String
    let members: [GroupMember]
}
