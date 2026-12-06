import SwiftUI
import Foundation
import UIKit

private struct MemberRoleSection: Identifiable {
    let id: String
    let title: String
    let members: [GroupMember]
}

private struct MemberLetterGroup: Identifiable {
    let letter: String
    var members: [GroupMember]
    var id: String { letter }
}

/// 成员管理（全屏）：搜索、按角色分组、右侧字母索引、进入成员管理页。
@MainActor
struct MemberManageView: View {
    let groupId: Int
    var groupName: String = ""
    var canManage: Bool = false

    @EnvironmentObject private var app: AppState

    @State private var detail: GroupDetailResponse?
    @State private var members: [GroupMember] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var query = ""
    @State private var membersRestricted = false

    private var membersHidden: Bool {
        if membersRestricted { return true }
        if let hidden = detail?.isMembersHidden { return hidden }
        return app.conversations.first(where: { $0.isGroup && $0.groupId == groupId })?.isMembersHidden ?? false
    }

    private var membersHiddenForMe: Bool { membersHidden && !isManager }
    private var isManager: Bool { canManage || isOwner }
    private var isOwner: Bool {
        if detail?.myRole == "owner" { return true }
        guard let myId = app.me?.id else { return false }
        return detail?.group.ownerId == myId
    }

    private var filtered: [GroupMember] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return members }
        return members.filter { member in
            member.displayName.localizedCaseInsensitiveContains(keyword)
                || member.user.displayName.localizedCaseInsensitiveContains(keyword)
                || (member.groupNickname ?? "").localizedCaseInsensitiveContains(keyword)
                || member.user.orangeNumber.localizedCaseInsensitiveContains(keyword)
        }
    }

    private var ownerMembers: [GroupMember] {
        filtered.filter { $0.isOwnerMember }
    }

    private var adminMembers: [GroupMember] {
        filtered.filter { !$0.isOwnerMember && $0.isAdminMember }
    }

    private var normalMembers: [GroupMember] {
        filtered.filter { !$0.isOwnerMember && !$0.isAdminMember }
    }

    private var roleSections: [MemberRoleSection] {
        [
            MemberRoleSection(id: "owner", title: "群主", members: sortedMembers(ownerMembers)),
            MemberRoleSection(id: "admin", title: "管理员", members: sortedMembers(adminMembers)),
            MemberRoleSection(id: "member", title: "群成员", members: sortedMembers(normalMembers))
        ].filter { !$0.members.isEmpty }
    }

    private var availableLetters: [String] {
        let present = Set(roleSections.flatMap { section in
            section.members.map { NameInitial.of($0.displayName) }
        })
        return NameInitial.indexLetters.filter { present.contains($0) }
    }

    private var showsIndexBar: Bool {
        !membersHiddenForMe && availableLetters.count > 1
    }

    private func sortedMembers(_ list: [GroupMember]) -> [GroupMember] {
        list.sorted { lhs, rhs in
            let leftLetter = NameInitial.of(lhs.displayName)
            let rightLetter = NameInitial.of(rhs.displayName)
            if leftLetter != rightLetter {
                return letterRank(leftLetter) < letterRank(rightLetter)
            }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    private func letterRank(_ letter: String) -> Int {
        NameInitial.indexLetters.firstIndex(of: letter) ?? NameInitial.indexLetters.count
    }

    private func letterGroups(_ list: [GroupMember]) -> [MemberLetterGroup] {
        var groups: [MemberLetterGroup] = []
        for member in list {
            let letter = NameInitial.of(member.displayName)
            if let last = groups.last, last.letter == letter {
                groups[groups.count - 1].members.append(member)
            } else {
                groups.append(MemberLetterGroup(letter: letter, members: [member]))
            }
        }
        return groups
    }

    private func letterAnchorId(_ letter: String, section: MemberRoleSection) -> String {
        "\(section.id)-letter-\(letter)"
    }

    private func scrollTarget(for letter: String) -> String? {
        for section in roleSections {
            if section.members.contains(where: { NameInitial.of($0.displayName) == letter }) {
                return letterAnchorId(letter, section: section)
            }
        }
        return nil
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    if loading && members.isEmpty {
                        OCLoadingView()
                            .padding(.top, 80)
                    } else if let errorText, members.isEmpty {
                        OCErrorView(message: errorText) {
                            Task { await load() }
                        }
                        .padding(.top, 60)
                    } else {
                        if !membersHiddenForMe {
                            searchField
                        }
                        if membersHiddenForMe {
                            hintCard(icon: "eye.slash", text: "群成员信息已隐藏")
                        } else if filtered.isEmpty {
                            hintCard(icon: "person.2", text: query.isEmpty ? "暂无成员" : "没有匹配的成员")
                        } else {
                            ForEach(roleSections) { section in
                                memberSection(section)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.trailing, showsIndexBar ? 14 : 0)
                .padding(.top, 10)
                .padding(.bottom, 30)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .refreshable { await load() }
            .overlay(alignment: .trailing) {
                if showsIndexBar {
                    indexBar(proxy: proxy)
                }
            }
        }
        .ocNavigationTitle("成员管理", subtitle: groupName.isEmpty ? nil : groupName)
        .ocHidesTabBar()
        .task { await load() }
        .onAppear {
            guard detail != nil else { return }
            Task { await load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupChanged)) { notification in
            if let gid = notification.userInfo?["groupId"] as? Int, gid == groupId {
                Task { await load() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupMemberUpdated)) { notification in
            guard let gid = notification.userInfo?["groupId"] as? Int,
                  gid == groupId,
                  let member = notification.userInfo?["member"] as? GroupMember,
                  let index = members.firstIndex(where: { $0.user.id == member.user.id }) else { return }
            members[index] = member
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            TextField("搜索昵称 / 群昵称 / 橘子号", text: $query)
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func memberSection(_ section: MemberRoleSection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(section.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Text("\(section.members.count)")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                Spacer(minLength: 0)
            }
            .padding(.leading, 4)

            VStack(spacing: 0) {
                ForEach(letterGroups(section.members), id: \.letter) { group in
                    letterHeader(group.letter)
                        .id(letterAnchorId(group.letter, section: section))

                    ForEach(group.members) { member in
                        NavigationLink {
                            UserProfileView(userId: member.user.id, groupId: groupId)
                        } label: {
                            memberRow(member)
                        }
                        .buttonStyle(.plain)
                        if member.id != group.members.last?.id {
                            OCRowDivider(leading: 68)
                        }
                    }
                }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        }
    }

    private func letterHeader(_ letter: String) -> some View {
        HStack(spacing: 0) {
            Text(letter)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 22)
        .background(OCTheme.fieldBackground.opacity(0.6))
        .contentShape(Rectangle())
    }

    private func indexBar(proxy: ScrollViewProxy) -> some View {
        let available = Set(availableLetters)
        return VStack(spacing: 1) {
            ForEach(NameInitial.indexLetters, id: \.self) { letter in
                let enabled = available.contains(letter)
                Button {
                    guard enabled, let target = scrollTarget(for: letter) else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(target, anchor: .top)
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

    private func memberRow(_ member: GroupMember) -> some View {
        let vipLevel = member.user.effectiveVipLevel
        let pretty = member.user.isPretty
        return HStack(spacing: 12) {
            OCAvatar(
                url: member.user.avatar,
                size: 42,
                corner: 11,
                name: member.displayName,
                vipLevel: vipLevel,
                pretty: pretty
            )
            VStack(alignment: .leading, spacing: 4) {
                OCUserNameLine(
                    name: member.displayName,
                    vipLevel: vipLevel,
                    pretty: pretty,
                    prettyNumber: "",
                    badgeHeight: 12
                )
                HStack(spacing: 6) {
                    if member.isOwnerMember {
                        roleTag("群主", color: OCTheme.primary)
                    } else if member.isAdminMember {
                        roleTag("管理员", color: Color(hex: 0x4C9AFF))
                    }
                    if member.isMuted {
                        HStack(spacing: 3) {
                            Image(systemName: "mic.slash.fill")
                                .font(.system(size: 9))
                            Text(member.muteRemainingText ?? "禁言中")
                                .font(.system(size: 10))
                        }
                        .foregroundColor(OCTheme.danger)
                    }
                    if member.hasGroupNickname {
                        Text("昵称：\(member.user.displayName)")
                            .font(.system(size: 10.5))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 12)
        .frame(height: 68)
        .contentShape(Rectangle())
    }

    private func roleTag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .medium))
            .foregroundColor(color)
            .padding(.horizontal, 5)
            .frame(height: 15)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }

    private func hintCard(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func load() async {
        if members.isEmpty { loading = true }
        errorText = nil
        do {
            let response = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
            detail = response
            members = response.members
            membersRestricted = false
        } catch let error as ApiError {
            if error.code == "GROUP_MEMBERS_HIDDEN" {
                membersRestricted = true
                members = []
                errorText = nil
            } else if members.isEmpty {
                errorText = error.message
            }
        } catch {
            if members.isEmpty { errorText = "网络异常，请稍后重试" }
        }
        loading = false
    }
}
