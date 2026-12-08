import SwiftUI

/// 群成员设置：群昵称、禁言、管理员、拉黑与移出。
/// 版式对齐 `GroupMemberSettingsScreen.kt`：头部卡圆角 18、64 圆形头像、其余卡圆角 16。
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
    @State private var showBlacklistDialog = false

    private var meId: Int { app.me?.id ?? 0 }
    private var member: GroupMember? {
        detail?.memberList.first { $0.user.id == userId }
    }
    private var memberHidden: Bool { member == nil && (detail?.membersHidden ?? false) }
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
    private var canToggleAdmin: Bool { member != nil && !isSelf && !targetIsOwner && isOwner }
    private var canRemove: Bool {
        member != nil && !isSelf && !targetIsOwner && isManager && (isOwner || !targetIsAdmin)
    }
    private var nicknameChanged: Bool {
        nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            != savedNickname.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "群成员设置", onBack: { dismiss() })
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
            .overlay {
                if showBlacklistDialog {
                    OCInputOverlay(
                        title: "拉黑并移出群聊",
                        placeholder: "填写拉黑原因",
                        initialValue: "违反群规",
                        confirmText: "确认拉黑",
                        maxLength: 50,
                        onConfirm: { reason in
                            showBlacklistDialog = false
                            blacklist(reason)
                        },
                        onDismiss: { showBlacklistDialog = false }
                    )
                }
                if showRemoveConfirm, let member {
                    OCConfirmOverlay(
                        title: "移出本群",
                        message: "确定将「\(member.displayName)」移出本群吗？移出后对方将无法继续在该群发言。",
                        confirmText: "移出",
                        danger: true,
                        onConfirm: {
                            showRemoveConfirm = false
                            removeMember()
                        },
                        onDismiss: { showRemoveConfirm = false }
                    )
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if memberHidden {
            // Android: EmptyState(fillMaxSize, Center)
            OCContactsEmpty(
                icon: "person.crop.circle.badge.questionmark",
                title: "该成员信息已隐藏",
                hint: "该群开启了成员信息隐藏，无法查看该成员的群资料"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else if let member {
            memberScroll(member)
        } else {
            OCErrorView(message: errorText ?? "该成员已不在群内") {
                Task { await load(force: true) }
            }
        }
    }

    private func memberScroll(_ member: GroupMember) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 12)
                headerCard(member)
                nicknameCard(member)
                    .padding(.top, 12)
                if !isSelf {
                    if canMute {
                        muteCard(member)
                            .padding(.top, 12)
                    }
                    if canToggleAdmin {
                        adminCard(member)
                            .padding(.top, 12)
                    }
                    if canRemove {
                        dangerCard
                            .padding(.top, 12)
                    }
                }
                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 14)
        }
    }

    private func headerCard(_ member: GroupMember) -> some View {
        HStack(spacing: 14) {
            OCAvatar(
                url: member.user.avatar,
                size: 64,
                corner: 32,
                name: member.displayName,
                vipLevel: member.user.effectiveVipLevel,
                pretty: member.user.isPretty
            )
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text(member.displayName)
                        .font(OCFont.semibold(18))
                        .ocNameStyle(vipLevel: member.user.effectiveVipLevel, pretty: member.user.isPretty)
                        .lineLimit(1)
                    if member.user.isPretty {
                        OCPrettyTag()
                    } else if member.user.effectiveVipLevel > 0 {
                        OCTag(text: "VIP\(member.user.effectiveVipLevel)")
                    }
                }
                HStack(spacing: 6) {
                    if member.isOwnerMember {
                        roleBadge("群主", color: OCTheme.orange, background: OCTheme.orangeSoft)
                    } else if member.isAdminMember {
                        roleBadge(
                            "管理员",
                            color: OCTheme.adminPurple,
                            background: OCTheme.adminPurple.opacity(0.12)
                        )
                    } else {
                        Text("群成员")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    if isSelf {
                        Text("我")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                .padding(.top, 6)

                let nick = (member.groupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !nick.isEmpty {
                    Text("群昵称：\(nick)")
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                        .padding(.top, 5)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func roleBadge(_ title: String, color: Color, background: Color) -> some View {
        Text(title)
            .font(OCFont.bold(9))
            .foregroundColor(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func nicknameCard(_ member: GroupMember) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("群昵称")
                .font(OCFont.semibold(15))
                .foregroundColor(OCTheme.text)
            Text("留空则使用个人昵称，最多 20 个字")
                .font(OCFont.regular(11.5))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 3)
            HStack(spacing: 8) {
                TextField("输入群昵称", text: $nickname)
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                    .disabled(!canEditNickname || savingNickname)
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(OCTheme.separator, lineWidth: 1)
                    )
                    .onChange(of: nickname) { value in
                        nicknameDirty = true
                        if value.count > 20 { nickname = String(value.prefix(20)) }
                    }

                Button {
                    saveNickname()
                } label: {
                    Text(savingNickname ? "保存中" : "保存")
                        .font(OCFont.medium(14))
                        .foregroundColor(canSave ? OCTheme.card : OCTheme.secondaryText)
                        .padding(.horizontal, 16)
                        .frame(height: 50)
                        .background(canSave ? OCTheme.orange : OCTheme.separator)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var canSave: Bool {
        canEditNickname && nicknameChanged && !savingNickname
    }

    private func muteCard(_ member: GroupMember) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("禁言")
                    .font(OCFont.semibold(15))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                Text(
                    member.isMuted
                        ? "禁言至 \(TimeText.full(member.mutedUntil ?? 0))"
                        : "当前未禁言"
                )
                .font(OCFont.regular(11))
                .foregroundColor(member.isMuted ? OCTheme.danger : OCTheme.secondaryText)
            }
            HStack(spacing: 8) {
                muteChip("10分钟", minutes: 10, danger: false)
                muteChip("1小时", minutes: 60, danger: false)
                muteChip("1天", minutes: 1440, danger: false)
                muteChip("解除", minutes: 0, danger: true)
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func muteChip(_ title: String, minutes: Int, danger: Bool) -> some View {
        Button {
            mute(minutes)
        } label: {
            Text(title)
                .font(OCFont.regular(12))
                .foregroundColor(danger ? OCTheme.danger : OCTheme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(danger ? OCTheme.danger.opacity(0.1) : OCTheme.chipBg)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(muting)
    }

    private func adminCard(_ member: GroupMember) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("管理员身份")
                .font(OCFont.semibold(15))
                .foregroundColor(OCTheme.text)
            Text(
                member.isAdminMember
                    ? "取消后该成员将恢复为普通成员"
                    : "管理员可禁言、移出成员并处理入群申请"
            )
            .font(OCFont.regular(11.5))
            .foregroundColor(OCTheme.secondaryText)
            .padding(.top, 3)
            OCPrimaryButton(
                title: member.isAdminMember ? "取消管理员" : "设为管理员",
                loading: adminBusy,
                enabled: !adminBusy
            ) {
                setAdmin(!member.isAdminMember)
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var dangerCard: some View {
        OCCardBox {
            dangerRow(
                icon: "person.crop.circle.badge.xmark",
                title: "拉黑并移出群聊",
                subtitle: blacklisting ? "正在处理…" : "拉黑后该成员无法重新申请入群",
                enabled: !blacklisting && !removing
            ) {
                showBlacklistDialog = true
            }
            OCRowDivider(inset: 16, trailing: 16)
            dangerRow(
                icon: "person.badge.minus",
                title: "移出本群",
                subtitle: removing ? "正在处理…" : "仅移出当前群聊，不影响拉黑状态",
                enabled: !blacklisting && !removing
            ) {
                showRemoveConfirm = true
            }
        }
    }

    private func dangerRow(
        icon: String,
        title: String,
        subtitle: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(enabled ? OCTheme.danger.opacity(0.1) : OCTheme.chipBg)
                    Image(systemName: icon)
                        .font(OCFont.regular(18))
                        .foregroundColor(enabled ? OCTheme.danger : OCTheme.secondaryText.opacity(0.5))
                }
                .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(OCFont.regular(15))
                        .foregroundColor(enabled ? OCTheme.danger : OCTheme.secondaryText)
                    Text(subtitle)
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(17))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: 业务

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            let value = try await GroupService.detail(groupId)
            detail = value
            if let current = value.memberList.first(where: { $0.user.id == userId }) {
                let nick = current.groupNickname ?? ""
                if !nicknameDirty {
                    nickname = nick
                    savedNickname = nick
                }
            }
            errorText = nil
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }

    private func replace(_ updated: GroupMember) {
        guard var value = detail else { return }
        if let index = value.members.firstIndex(where: { $0.user.id == updated.user.id }) {
            value.members[index] = updated
        }
        if let index = value.memberDetails.firstIndex(where: { $0.user.id == updated.user.id }) {
            value.memberDetails[index] = updated
        }
        detail = value
    }

    private func saveNickname() {
        guard canEditNickname, nicknameChanged, !savingNickname else { return }
        savingNickname = true
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let updated = try await GroupService.setNickname(groupId, userId: userId, nickname: value)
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
                let updated = try await GroupService.muteMember(groupId, userId: userId, minutes: minutes)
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
                let updated = try await GroupService.setAdmin(groupId, userId: userId, isAdmin: isAdmin)
                replace(updated)
                GroupEvents.changed(groupId)
                app.showToast(isAdmin ? "已设为管理员" : "已取消管理员")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            adminBusy = false
        }
    }

    private func blacklist(_ reason: String) {
        guard canRemove, !blacklisting else { return }
        blacklisting = true
        let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                try await GroupService.addToBlacklist(
                    groupId,
                    userId: userId,
                    reason: text.isEmpty ? "违反群规" : text
                )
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
