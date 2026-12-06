import SwiftUI
import Foundation

/// 群成员设置（全屏）：成员信息、群昵称、禁言、管理员与移出/拉黑。
/// 自己进入时只保留群昵称编辑。
@MainActor
struct GroupMemberSettingsView: View {
    let groupId: Int
    let userId: Int

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: GroupDetailResponse?
    @State private var fallbackUser: User?
    @State private var updatedMember: GroupMember?
    @State private var loading = true
    @State private var errorText: String?
    @State private var acting = false

    @State private var showNicknameEditor = false
    @State private var editNickname = ""
    @State private var showRemoveConfirm = false
    @State private var showBlacklistConfirm = false
    @State private var blacklistReason = "违反群规"

    init(groupId: Int, userId: Int) {
        self.groupId = groupId
        self.userId = userId
    }

    private var isSelf: Bool { userId == app.me?.id }

    private var member: GroupMember? {
        if let updatedMember { return updatedMember }
        return detail?.members.first(where: { $0.user.id == userId })
    }

    private var myMember: GroupMember? {
        detail?.members.first(where: { $0.user.id == app.me?.id })
    }

    private var isOwner: Bool {
        if detail?.myRole == "owner" { return true }
        if myMember?.isOwnerMember == true { return true }
        guard let myId = app.me?.id else { return false }
        return detail?.group.ownerId == myId
    }

    private var isAdmin: Bool {
        isOwner
            || detail?.myRole == "admin"
            || myMember?.isAdminMember == true
    }

    private var targetIsOwner: Bool {
        member?.isOwnerMember == true || detail?.group.ownerId == userId
    }

    /// 管理员平级：管理员不能禁言/踢另一个管理员，只有群主能跨级。
    /// 后端已按这个规则拦 403，前端不同步收窄的话按钮点下去才报错，用户会当成 bug。
    private var targetIsAdmin: Bool {
        member?.isAdminMember == true
    }

    private var targetUser: User? { member?.user ?? fallbackUser }

    private var canEditNickname: Bool {
        isSelf || isAdmin
    }

    private var canMute: Bool {
        member != nil && isAdmin && !isSelf && !targetIsOwner && (isOwner || !targetIsAdmin)
    }

    private var canToggleAdmin: Bool {
        isOwner && !isSelf && !targetIsOwner
    }

    private var canRemove: Bool {
        member != nil && isAdmin && !isSelf && !targetIsOwner && (isOwner || !targetIsAdmin)
    }

    private var groupName: String { detail?.group.name ?? "" }

    private var memberName: String {
        member?.displayName ?? targetUser?.displayName ?? "该成员"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading && targetUser == nil {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, targetUser == nil {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else if let user = targetUser {
                    profileCard(user)
                    nicknameCard

                    if !isSelf {
                        if canMute { muteCard }
                        if canToggleAdmin { adminCard }
                        if canRemove { dangerCard }
                    }
                } else {
                    OCErrorView(message: "成员信息不可见") {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("群成员设置", subtitle: groupName.isEmpty ? nil : groupName)
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .task { await load() }
        .onChange(of: editNickname) { value in
            if value.count > 20 {
                editNickname = String(value.prefix(20))
            }
        }
        .onChange(of: blacklistReason) { value in
            if value.count > 50 {
                blacklistReason = String(value.prefix(50))
            }
        }
        .alert("修改群昵称", isPresented: $showNicknameEditor) {
            TextField("群昵称（可清空）", text: $editNickname)
            Button("取消", role: .cancel) {}
            Button("保存") { saveGroupNickname() }
        } message: {
            Text("最多 20 个字，留空则恢复显示用户昵称。")
        }
        .alert("拉黑并移出群聊", isPresented: $showBlacklistConfirm) {
            TextField("拉黑原因", text: $blacklistReason)
            Button("取消", role: .cancel) {}
            Button("拉黑并移出", role: .destructive) { blacklistAndRemove() }
        } message: {
            Text("确定将「\(memberName)」加入群黑名单并移出群聊吗？对方将无法再申请加入。")
        }
        .alert("移出本群", isPresented: $showRemoveConfirm) {
            Button("移出", role: .destructive) { removeMember() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定将「\(memberName)」移出本群吗？移出后对方将不再接收群消息。")
        }
    }

    // MARK: - 成员信息

    private func profileCard(_ user: User) -> some View {
        let vipLevel = user.effectiveVipLevel
        let pretty = user.isPretty
        return VStack(spacing: 10) {
            OCAvatar(
                url: user.avatar,
                size: 78,
                corner: 20,
                name: member?.displayName ?? user.displayName,
                vipLevel: vipLevel,
                pretty: pretty
            )
            OCUserNameLine(
                name: member?.displayName ?? user.displayName,
                vipLevel: vipLevel,
                pretty: pretty,
                prettyNumber: user.orangeNumber,
                font: .system(size: 19, weight: .semibold),
                badgeHeight: 15,
                animatedBadges: false
            )
            .frame(maxWidth: 240)

            HStack(spacing: 6) {
                if isSelf {
                    tag("我", color: OCTheme.primary)
                }
                if member?.isOwnerMember == true || detail?.group.ownerId == userId {
                    tag("群主", color: OCTheme.primary)
                } else if member?.isAdminMember == true {
                    tag("管理员", color: Color(hex: 0x4C9AFF))
                } else if member != nil {
                    tag("群成员", color: OCTheme.secondaryText)
                }
                if member?.isMuted == true {
                    tag(member?.muteRemainingText ?? "禁言中", color: OCTheme.danger)
                }
            }

            if let member, member.hasGroupNickname, !isSelf {
                Text("用户昵称：\(member.user.displayName)")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if let joined = member?.joinedAt, joined > 0 {
                Text("加入时间：\(TimeText.feed(joined))")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var nicknameCard: some View {
        OCSectionCard {
            Button {
                guard canEditNickname else { return }
                editNickname = member?.groupNickname ?? ""
                showNicknameEditor = true
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(OCTheme.primary.opacity(0.14))
                            .frame(width: 28, height: 28)
                        Image(systemName: "textformat")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.primary)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("群昵称")
                            .font(.system(size: 15))
                            .foregroundColor(OCTheme.text)
                        Text(canEditNickname ? "最多 20 个字，留空恢复用户昵称" : "仅本人或群主、管理员可修改")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    Spacer(minLength: 8)
                    Text(nicknameValue)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                    if canEditNickname {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.55))
                    }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canEditNickname || acting)
        }
    }

    private var nicknameValue: String {
        let value = (member?.groupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未设置" : value
    }

    // MARK: - 管理操作

    private var muteCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                sectionHeader(icon: "mic.slash.fill", title: "禁言")
                actionRow(title: "解除禁言", color: OCTheme.primary) { setMute(0) }
                OCRowDivider(leading: 16)
                actionRow(title: "禁言 10 分钟", color: OCTheme.text) { setMute(10) }
                OCRowDivider(leading: 16)
                actionRow(title: "禁言 1 小时", color: OCTheme.text) { setMute(60) }
                OCRowDivider(leading: 16)
                actionRow(title: "禁言 1 天", color: OCTheme.text) { setMute(1440) }
            }
            .disabled(acting)
        }
    }

    private var adminCard: some View {
        OCSectionCard {
            Button {
                setAdmin(!(member?.isAdminMember == true))
            } label: {
                OCMenuRow(
                    icon: member?.isAdminMember == true ? "person.badge.minus" : "person.badge.plus",
                    title: member?.isAdminMember == true ? "取消管理员" : "设为管理员",
                    subtitle: member?.isAdminMember == true
                        ? "取消后将失去群成员管理权限"
                        : "管理员可撤回普通成员消息、管理成员"
                )
            }
            .buttonStyle(.plain)
            .disabled(acting)
        }
    }

    private var dangerCard: some View {
        OCSectionCard {
            Button {
                blacklistReason = "违反群规"
                showBlacklistConfirm = true
            } label: {
                dangerRow(
                    icon: "hand.raised.fill",
                    title: "拉黑并移出群聊",
                    subtitle: "加入群黑名单，对方无法再申请加入"
                )
            }
            .buttonStyle(.plain)
            .disabled(acting)

            OCRowDivider(leading: 16)

            Button {
                showRemoveConfirm = true
            } label: {
                dangerRow(
                    icon: "person.badge.minus",
                    title: "移出本群",
                    subtitle: "仅移出群聊，不加入黑名单"
                )
            }
            .buttonStyle(.plain)
            .disabled(acting)
        }
    }

    private func sectionHeader(icon: String, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(OCTheme.primary)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    private func actionRow(title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(color)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func dangerRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(OCTheme.danger)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.danger)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: 62)
        .contentShape(Rectangle())
    }

    private func tag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(color)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }

    // MARK: - 数据

    private func load() async {
        if detail == nil && fallbackUser == nil { loading = true }
        errorText = nil
        do {
            let response = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
            detail = response
            updatedMember = nil
        } catch let error as ApiError {
            if detail == nil && error.code != "GROUP_MEMBERS_HIDDEN" {
                errorText = error.message
            }
        } catch {
            if detail == nil { errorText = "网络异常，请稍后重试" }
        }
        if targetUser == nil {
            await loadFallbackUser()
        }
        loading = false
    }

    private func loadFallbackUser() async {
        if let detail: UserDetail = try? await APIClient.shared.get(
            "/users/\(userId)",
            query: ["groupId": "\(groupId)"]
        ) {
            fallbackUser = detail.user
            return
        }
        if let detail: UserDetail = try? await APIClient.shared.get("/users/\(userId)") {
            fallbackUser = detail.user
        }
    }

    // MARK: - 操作

    private func setMute(_ minutes: Int) {
        guard !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let response: GroupMemberResponse = try await APIClient.shared.muteGroupMember(
                    groupId: groupId,
                    userId: userId,
                    durationMinutes: minutes
                )
                updatedMember = response.member
                postUpdated(response.member)
                NotificationCenter.default.post(
                    name: .ocGroupMemberMuted,
                    object: nil,
                    userInfo: [
                        "groupId": groupId,
                        "userId": userId,
                        "mutedUntil": response.member.mutedUntil ?? 0
                    ]
                )
                app.showToast(minutes == 0 ? "已解除禁言" : "已禁言 \(muteLabel(minutes))")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "禁言操作失败")
            }
        }
    }

    private func setAdmin(_ value: Bool) {
        guard !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let response: GroupMemberResponse = try await APIClient.shared.setGroupAdmin(
                    groupId: groupId,
                    userId: userId,
                    isAdmin: value
                )
                updatedMember = response.member
                postUpdated(response.member)
                app.showToast(value ? "已设为管理员" : "已取消管理员")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "操作失败")
            }
        }
    }

    private func saveGroupNickname() {
        guard !acting else { return }
        let value = String(editNickname.prefix(20))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        acting = true
        Task {
            defer { acting = false }
            do {
                let response: GroupMemberResponse = try await APIClient.shared.updateGroupNickname(
                    groupId: groupId,
                    userId: userId,
                    groupNickname: value
                )
                updatedMember = response.member
                postUpdated(response.member)
                showNicknameEditor = false
                app.showToast(value.isEmpty ? "已清除群昵称" : "群昵称已更新")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "修改群昵称失败")
            }
        }
    }

    private func blacklistAndRemove() {
        guard canRemove, !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let reason = blacklistReason.trimmingCharacters(in: .whitespacesAndNewlines)
                let _: EmptyResponse = try await APIClient.shared.blacklistGroupMember(
                    groupId: groupId,
                    userId: userId,
                    reason: reason.isEmpty ? "违反群规" : reason
                )
                app.showToast("已加入黑名单并移出群聊")
                await app.refreshConversations()
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["groupId": groupId]
                )
                dismiss()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "拉黑失败")
            }
        }
    }

    private func removeMember() {
        guard canRemove, !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let _: EmptyResponse = try await APIClient.shared.removeGroupMember(
                    groupId: groupId,
                    userId: userId
                )
                app.showToast("已移出本群")
                await app.refreshConversations()
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["groupId": groupId]
                )
                dismiss()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "移出失败")
            }
        }
    }

    private func postUpdated(_ member: GroupMember) {
        NotificationCenter.default.post(
            name: .ocGroupMemberUpdated,
            object: nil,
            userInfo: ["groupId": groupId, "member": member]
        )
    }

    private func muteLabel(_ minutes: Int) -> String {
        switch minutes {
        case 10: return "10 分钟"
        case 60: return "1 小时"
        case 1440: return "1 天"
        default: return "\(minutes) 分钟"
        }
    }
}
