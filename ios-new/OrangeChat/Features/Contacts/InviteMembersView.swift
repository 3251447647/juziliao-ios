import SwiftUI

/// 邀请好友入群：过滤已在群内的好友，多选后一次提交。
struct InviteMembersView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var selected: Set<Int> = []
    @State private var keyword = ""
    @State private var inviting = false

    private var existingIds: Set<Int> {
        Set((detail?.memberList ?? []).map { $0.user.id })
    }

    private var membersHidden: Bool {
        detail?.membersHidden ?? false
    }

    private var candidates: [Friend] {
        let all = app.friends.sorted { $0.displayName < $1.displayName }
        let filtered = membersHidden ? all : all.filter { !existingIds.contains($0.user.id) }
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return filtered }
        return filtered.filter { friend in
            friend.displayName.lowercased().contains(text)
                || friend.user.displayName.lowercased().contains(text)
                || friend.user.orangeNumber.lowercased().contains(text)
        }
    }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("邀请成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView(text: "正在加载好友…")
        } else if detail == nil {
            OCErrorView(message: errorText ?? "好友加载失败") {
                Task { await load(force: true) }
            }
        } else {
            inviteBody
        }
    }

    private var inviteBody: some View {
        VStack(spacing: 0) {
            if membersHidden {
                Text("该群成员信息已隐藏，已入群的好友可能仍显示在列表中，邀请时会自动跳过。")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
            }
            if candidates.isEmpty {
                OCEmptyState(
                    icon: "person.badge.plus",
                    title: "没有可邀请的好友",
                    subtitle: app.friends.isEmpty
                        ? "先去添加好友，再邀请他们入群"
                        : "好友都已在群里了"
                )
                Spacer(minLength: 0)
            } else {
                searchBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                candidateList
            }
            bottomBar
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText)
            TextField("搜索好友", text: $keyword)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.text)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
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

    private var candidateList: some View {
        List {
            ForEach(candidates) { friend in
                friendRow(friend)
                    .listRowInsets(EdgeInsets())
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
    }

    private func friendRow(_ friend: Friend) -> some View {
        Button {
            toggle(friend.user.id)
        } label: {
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
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if !friend.user.orangeNumber.isEmpty {
                        Text("橘子号 \(friend.user.orangeNumber)")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: selected.contains(friend.user.id)
                      ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundColor(selected.contains(friend.user.id)
                                     ? OCTheme.primary : OCTheme.tertiaryText)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            OCPrimaryButton(
                title: selected.isEmpty ? "请选择要邀请的好友" : "邀请 \(selected.count) 人入群",
                loading: inviting,
                enabled: !selected.isEmpty && !inviting,
                action: invite
            )
            if membersHidden {
                Text("成员列表已隐藏，邀请时会自动跳过已在群内或已被拉黑的好友")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.tertiaryText)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(16)
        .background(OCTheme.background)
    }

    private func toggle(_ userId: Int) {
        if selected.contains(userId) {
            selected.remove(userId)
        } else if selected.count < 100 {
            selected.insert(userId)
        } else {
            app.showToast("一次最多邀请 100 位好友")
        }
    }

    private func invite() {
        guard !selected.isEmpty, !inviting else { return }
        inviting = true
        let ids = selected.sorted()
        Task {
            do {
                let updated = try await GroupService.addMembers(groupId, userIds: ids)
                detail = updated
                GroupEvents.changed(groupId)
                await app.refreshConversations()
                app.showToast("已邀请 \(ids.count) 位好友")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            inviting = false
        }
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            detail = try await GroupService.detail(groupId)
            errorText = nil
            await app.refreshFriends()
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }
}
