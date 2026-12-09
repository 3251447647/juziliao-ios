import SwiftUI

/// 邀请好友入群：过滤已在群内的好友，多选后一次提交。
/// 版式对齐 `InviteMembersScreen.kt`：复选框 + 42 头像（圆角 12）+ 15 昵称 + 11 橘子号，底栏白底。
struct InviteMembersView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var selected: Set<Int> = []
    @State private var inviting = false

    private var existingIds: Set<Int> {
        Set((detail?.memberList ?? []).map { $0.user.id })
    }

    private var membersHidden: Bool {
        detail?.membersHidden ?? false
    }

    private var candidates: [Friend] {
        let all = app.friends.sorted { $0.displayName < $1.displayName }
        if membersHidden { return all }
        return all.filter { !existingIds.contains($0.user.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "邀请成员", onBack: { dismiss() })
            header
            content
            bottomBar
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(selected.isEmpty ? "选择要邀请的好友" : "已选择 \(selected.count) 人")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
            if membersHidden && !loading {
                Text("该群成员信息已隐藏，已入群的好友可能仍显示在列表中，邀请时会自动跳过。")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 20)
        .padding(.trailing, 20)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if detail == nil {
            OCErrorView(message: errorText ?? "好友加载失败") {
                Task { await load(force: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if candidates.isEmpty {
            OCContactsEmpty(
                icon: "person.badge.plus",
                title: "没有可邀请的好友",
                hint: membersHidden
                    ? "该群成员信息已隐藏，可邀请的好友会显示在这里"
                    : "好友都已在群里，或先去添加好友"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(candidates) { friend in
                        friendRow(friend)
                        OCRowDivider(inset: 74)
                    }
                    Color.clear.frame(height: 12)
                }
            }
        }
    }

    private func friendRow(_ friend: Friend) -> some View {
        let checked = selected.contains(friend.user.id)
        return Button {
            toggle(friend.user.id)
        } label: {
            HStack(spacing: 11) {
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
                .padding(.leading, 2)

                OCAvatar(
                    url: friend.user.avatar,
                    size: 42,
                    corner: 12,
                    name: friend.displayName,
                    vipLevel: friend.user.effectiveVipLevel,
                    pretty: friend.user.isPretty
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(friend.displayName)
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text("橘子号 \(friend.user.orangeNumber)")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(OCTheme.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bottomBar: some View {
        OCPrimaryButton(
            title: selected.isEmpty ? "邀请" : "邀请 \(selected.count) 人",
            loading: inviting,
            enabled: !selected.isEmpty && !inviting,
            action: invite
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(OCTheme.card)
    }

    private func toggle(_ userId: Int) {
        if selected.contains(userId) {
            selected.remove(userId)
        } else {
            selected.insert(userId)
        }
    }

    private func invite() {
        guard !selected.isEmpty, !inviting else { return }
        inviting = true
        let ids = selected.sorted()
        Task {
            do {
                let result = try await GroupService.addMembers(groupId, userIds: ids)
                GroupEvents.changed(groupId)
                await app.refreshConversations()
                // 服务端改为「发出邀请」，被邀请人同意后才入群。
                let sent = result.invited.count
                let alreadyMember = result.skipped.filter { $0.reason == "already_member" }.count
                let pending = result.skipped.filter { $0.reason == "pending_invitation" }.count
                if sent > 0 && alreadyMember > 0 {
                    app.showToast("已向 \(sent) 人发送入群邀请，\(alreadyMember) 人已在群内")
                } else if sent > 0 {
                    app.showToast("已向 \(sent) 人发送入群邀请")
                } else if pending > 0 && alreadyMember == 0 {
                    // 全部都是之前已经邀过、还在等对方同意的，不能报「已发送」。
                    app.showToast("\(pending) 人已有待处理的邀请，等待对方同意")
                } else if alreadyMember >= ids.count {
                    app.showToast("所选好友都已在群内，无需重复邀请")
                } else {
                    app.showToast("邀请已发送，等待对方同意")
                }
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
