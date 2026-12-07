import SwiftUI

/// 单个群成员：群昵称、禁言、设/撤管理员、移出与拉黑。
struct GroupMemberSettingsView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int
    let userId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?

    @State private var nickname = ""
    @State private var savedNickname = ""
    @State private var nicknameDirty = false
    @State private var savingNickname = false
    @State private var muting = false
    @State private var adminBusy = false
    @State private var removing = false
    @State private var blacklisting = false
    @State private var showRemoveConfirm = false
    @State private var showBlacklistAlert = false
    @State private var blacklistReason = ""

    private var meId: Int { app.me?.id ?? 0 }
    private var member: GroupMember? {
        detail?.memberList.first { $0.user.id == userId }
    }
    private var memberHidden: Bool {
        member == nil && (detail?.membersHidden ?? false)
    }
    private var isSelf: Bool { userId == meId }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var targetIsOwner: Bool {
        member?.isOwnerMember == true || (detail?.group.ownerId ?? 0) == userId
    }
    private var targetIsAdmin: Bool { member?.isAdminMember == true }
    private var canEditNickname: Bool { member != nil && (isSelf || isManager) }
    private var canMute: Bool {
        member != nil && !isSelf && !targetIsOwner && isManager && (isOwner || !targetIsAdmin)
    }
    private var canToggleAdmin: Bool {
        member != nil && !isSelf && !targetIsOwner && isOwner
    }
    private var canRemove: Bool { canMute }
    private var nicknameChanged: Bool {
        nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            != savedNickname.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("群成员设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
            .confirmationDialog(
                "移出本群",
                isPresented: $showRemoveConfirm,
                titleVisibility: .visible
            ) {
                Button("移出", role: .destructive) { removeMember() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("仅移出当前群聊，不影响拉黑状态。")
            }
            .alert("拉黑并移出群聊", isPresented: $showBlacklistAlert) {
                TextField("拉黑原因（选填）", text: $blacklistReason)
                Button("取消", role: .cancel) { blacklistReason = "" }
                Button("拉黑", role: .destructive) { blacklist() }
            } message: {
                Text("该成员会被移出群聊并加入黑名单，无法重新申请入群。")
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView(text: "正在加载成员资料…")
        } else if memberHidden {
            OCEmptyState(
                icon: "person.crop.circle.badge.questionmark",
                title: "该成员信息已隐藏",
                subtitle: "该群开启了成员信息隐藏，无法查看该成员的群资料"
            )
        } else if let member {
            memberScroll(member)
        } else {
            OCEmptyState(
                icon: "person.crop.circle.badge.xmark",
                title: "该成员已不在群内",
                subtitle: errorText
            )
        }
    }

    private func memberScroll(_ member: GroupMember) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard(member)
                nicknameCard(member)
                if canMute {
                    muteCard(member)
                }
                if canToggleAdmin {
                    adminCard(member)
                }
                if canRemove {
                    dangerCard
                }
            }
            .padding(16)
        }
    }

    private func headerCard(_ member: GroupMember) -> some View {
        VStack(spacing: 10) {
            OCAvatar(
                url: member.user.avatar,
                size: 84,
                corner: 25,
                name: member.displayName,
                vipLevel: member.user.effectiveVipLevel,
                pretty: member.user.isPretty
            )
            HStack(spacing: 6) {
                Text(member.displayName)
                    .font(.system(size: 18, weight: .semibold))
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
                if isSelf {
                    GroupRoleTag(title: "我", color: OCTheme.primary)
                }
            }
            if member.user.displayName != member.displayName {
                Text("昵称：\(member.user.displayName)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if !member.user.orangeNumber.isEmpty {
                Text("橘子号 \(member.user.orangeNumber)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if let joinedAt = member.joinedAt, joinedAt > 0 {
                Text("加入于 \(GroupDateText.day(joinedAt))")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .ocCardStyle()
    }

    private func nicknameCard(_ member: GroupMember) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("群昵称")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 8)
                if canEditNickname && nicknameChanged {
                    Button("保存") { saveNickname() }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                        .disabled(savingNickname)
                }
            }
            OCInputField(placeholder: "在群内显示的昵称（最多 20 字）", text: $nickname, submitLabel: .done)
                .disabled(!canEditNickname || savingNickname)
                .onChange(of: nickname) { value in
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    nicknameDirty = trimmed != savedNickname.trimmingCharacters(in: .whitespacesAndNewlines)
                    if value.count > 20 { nickname = String(value.prefix(20)) }
                }
            if !canEditNickname {
                Text("仅群主或管理员可修改其他成员的群昵称")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            } else if savingNickname {
                Text("保存中…")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .padding(16)
        .ocCardStyle()
    }

    private func muteCard(_ member: GroupMember) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("禁言")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                Text(member.isMuted
                     ? "禁言至 \(GroupDateText.full(member.mutedUntil))"
                     : "当前未禁言")
                    .font(.system(size: 11))
                    .foregroundColor(member.isMuted ? OCTheme.danger : OCTheme.secondaryText)
            }
            HStack(spacing: 8) {
                muteChip("10分钟", minutes: 10, danger: false)
                muteChip("1小时", minutes: 60, danger: false)
                muteChip("1天", minutes: 1440, danger: false)
                muteChip("解除", minutes: 0, danger: true)
            }
        }
        .padding(16)
        .ocCardStyle()
    }

    private func muteChip(_ title: String, minutes: Int, danger: Bool) -> some View {
        Button {
            mute(minutes)
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(danger ? OCTheme.danger : OCTheme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(danger ? OCTheme.danger.opacity(0.1) : OCTheme.fieldBackground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(muting)
    }

    private func adminCard(_ member: GroupMember) -> some View {
        OCSectionCard {
            OCSettingRow(
                icon: "person.badge.shield.checkmark.fill",
                iconColor: OCTheme.groupPretty,
                title: "群管理员",
                subtitle: member.isAdminMember ? "已设为管理员" : "设为管理员后可协助管理群聊",
                showsChevron: false
            ) {
                Toggle("", isOn: Binding(
                    get: { member.isAdminMember },
                    set: { setAdmin($0) }
                ))
                .labelsHidden()
                .tint(OCTheme.primary)
                .disabled(adminBusy)
            }
            .padding(.vertical, 4)
        }
    }

    private var dangerCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                Button {
                    blacklistReason = ""
                    showBlacklistAlert = true
                } label: {
                    OCSettingRow(
                        icon: "hand.raised.fill",
                        iconColor: OCTheme.danger,
                        title: "拉黑并移出群聊",
                        subtitle: blacklisting ? "正在处理…" : "拉黑后该成员无法重新申请入群",
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                .disabled(blacklisting || removing)

                OCDivider()
                Button {
                    showRemoveConfirm = true
                } label: {
                    OCSettingRow(
                        icon: "person.badge.minus",
                        iconColor: OCTheme.danger,
                        title: "移出本群",
                        subtitle: removing ? "正在处理…" : "仅移出当前群聊，不影响拉黑状态",
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                .disabled(blacklisting || removing)
            }
            .padding(.vertical, 4)
        }
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            let value = try await GroupService.detail(groupId)
            detail = value
            errorText = nil
            if let current = value.memberList.first(where: { $0.user.id == userId }) {
                if !nicknameDirty {
                    nickname = current.groupNickname ?? ""
                    savedNickname = current.groupNickname ?? ""
                }
            }
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }

    private func replace(_ member: GroupMember) {
        guard var value = detail else { return }
        if let index = value.members.firstIndex(where: { $0.user.id == member.user.id }) {
            value.members[index] = member
        }
        if let index = value.memberDetails.firstIndex(where: { $0.user.id == member.user.id }) {
            value.memberDetails[index] = member
        }
        detail = value
    }

    private func saveNickname() {
        guard canEditNickname, nicknameChanged, !savingNickname else { return }
        savingNickname = true
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let updated = try await GroupService.setNickname(
                    groupId,
                    userId: userId,
                    nickname: value
                )
                replace(updated)
                nickname = value
                savedNickname = value
                nicknameDirty = false
                GroupEvents.changed(groupId)
                app.showToast("群昵称已更新")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            savingNickname = false
        }
    }

    private func mute(_ minutes: Int) {
        guard canMute, !muting else { return }
        muting = true
        Task {
            do {
                let updated = try await GroupService.muteMember(
                    groupId,
                    userId: userId,
                    minutes: minutes
                )
                replace(updated)
                GroupEvents.changed(groupId)
                app.showToast(minutes == 0 ? "已解除禁言" : "已禁言")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            muting = false
        }
    }

    private func setAdmin(_ isAdmin: Bool) {
        guard canToggleAdmin, !adminBusy else { return }
        guard isAdmin != (member?.isAdminMember ?? false) else { return }
        adminBusy = true
        Task {
            do {
                let updated = try await GroupService.setAdmin(
                    groupId,
                    userId: userId,
                    isAdmin: isAdmin
                )
                replace(updated)
                GroupEvents.changed(groupId)
                app.showToast(isAdmin ? "已设为管理员" : "已取消管理员")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            adminBusy = false
        }
    }

    private func blacklist() {
        guard canRemove, !blacklisting else { return }
        blacklisting = true
        let reason = blacklistReason
        Task {
            do {
                try await GroupService.addToBlacklist(groupId, userId: userId, reason: reason)
                GroupEvents.changed(groupId)
                app.showToast("已拉黑并移出群聊")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            blacklisting = false
        }
    }

    private func removeMember() {
        guard canRemove, !removing else { return }
        removing = true
        Task {
            do {
                try await GroupService.removeMember(groupId, userId: userId)
                GroupEvents.changed(groupId)
                app.showToast("已移出群聊")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            removing = false
        }
    }
}
