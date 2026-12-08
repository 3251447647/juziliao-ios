import SwiftUI
import UIKit

/// 聊天信息：单聊按 `DirectInfoScreen.kt` 的模块顺序（资料头 → 设置卡 → 底部说明），
/// 群聊沿用公告、成员与群管理入口。
@MainActor
struct ChatInfoView: View {
    let conversationId: Int
    /// 删除好友 / 删除聊天记录后回到首页（Android `nav.resetToHome()`）；由 ChatView 注入。
    var onRemoved: (() -> Void)? = nil

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: ChatConversationDetailResponse?
    @State private var groupDetail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var pinned = false
    @State private var muted = false
    @State private var updating = false
    @State private var clearing = false
    @State private var blocked = false
    @State private var remark = ""
    @State private var remarkDraft = ""
    @State private var busy = false
    @State private var showNotice = false
    @State private var showSearch = false
    @State private var showRemark = false
    @State private var showShareCard = false
    @State private var showReport = false
    @State private var showClearConfirm = false
    @State private var showDeleteChatConfirm = false
    @State private var showDeleteFriendConfirm = false
    @State private var showBlockConfirm = false
    @State private var showUnblockConfirm = false

    // 群聊专用：成员搜索、入群申请数、卡片内开关忙碌态、分享群名片、退出/解散确认。
    @State private var memberQuery = ""
    @State private var pendingJoinCount = 0
    @State private var settingsBusy = false
    @State private var showShareGroupCard = false
    @State private var showLeaveConfirm = false
    @State private var showDisbandConfirm = false

    private var meId: Int { app.me?.id ?? 0 }
    private var conversation: Conversation {
        detail?.conversation ?? app.conversation(id: conversationId) ?? Conversation()
    }
    private var isGroup: Bool { conversation.isGroup }

    private var peer: User? {
        guard !isGroup else { return nil }
        if let user = detail?.members.first(where: { $0.id > 0 && $0.id != meId }) {
            return user
        }
        if let peerId = conversation.peerId,
           let friend = app.friends.first(where: { $0.user.id == peerId }) {
            return friend.user
        }
        return nil
    }

    private var groupMembers: [GroupMember] {
        if let list = groupDetail?.memberList, !list.isEmpty {
            return list
        }
        return detail?.memberDetails ?? []
    }

    private var membersHidden: Bool {
        detail?.membersHidden ?? groupDetail?.membersHidden ?? false
    }

    private var groupMemberCount: Int {
        if let count = groupDetail?.group.memberCount, count > 0 { return count }
        if !groupMembers.isEmpty { return groupMembers.count }
        return max(0, conversation.memberCount ?? 0)
    }

    private var noticeText: String {
        let value = groupDetail?.group.notice
            ?? conversation.groupNotice
            ?? conversation.notice
            ?? ""
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var noticeImages: [String] {
        groupDetail?.group.noticeImages ?? conversation.groupNoticeImages ?? conversation.noticeImages ?? []
    }

    private var noticeUpdatedAt: Int64? {
        groupDetail?.group.noticeUpdatedAt ?? conversation.groupNoticeUpdatedAt ?? conversation.noticeUpdatedAt
    }

    @ViewBuilder
    private var contentBody: some View {
        if loading {
            OCLoadingView(text: "加载聊天信息…")
        } else if let errorText, detail == nil {
            OCErrorView(message: errorText) {
                Task { await load() }
            }
        } else if !isGroup && peer == nil {
            OCErrorView(message: errorText ?? "会话不存在") {
                Task { await load() }
            }
        } else if isGroup {
            listContent
        } else {
            directContent
        }
    }

    var body: some View {
        contentBody
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OCTheme.background.ignoresSafeArea())
        .navigationTitle("聊天信息")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if isGroup && groupDetail != nil && !isGroupBanned {
                    Button {
                        showShareGroupCard = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(OCFont.regular(16))
                            .foregroundColor(OCTheme.text)
                    }
                    .accessibilityLabel("分享群名片")
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .alert("清空聊天记录", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                clearChat()
            }
        } message: {
            Text("将删除本机会话与聊天记录，服务端也会隐藏该会话；对方不受影响，操作后无法恢复。")
        }
        .sheet(isPresented: $showNotice) {
            ChatGroupNoticeSheet(
                notice: noticeText,
                images: noticeImages,
                updatedAt: noticeUpdatedAt
            )
        }
        .sheet(isPresented: $showSearch) {
            ChatSearchView(
                conversationId: conversationId,
                title: conversation.displayTitle,
                localMessages: []
            ) { _ in
                showSearch = false
            }
        }
        .sheet(isPresented: $showShareCard) {
            if let peer {
                ShareFriendCardSheet(userId: peer.id, name: peer.displayName)
            }
        }
        .sheet(isPresented: $showShareGroupCard) {
            ShareGroupSheet(groupId: groupIdValue)
        }
        .overlay {
            dialogs
        }
    }

    // MARK: - 单聊

    /// Android `DirectInfoScreen`：左右 14，资料头 → 12 → 设置卡 → 14 → 说明 → 24。
    private var directContent: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 14)
                if let peer {
                    directHeader(peer)
                }
                Color.clear.frame(height: 12)
                directSettingsCard
                Text("删除后将解除好友关系并清空本机聊天记录。")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(16 - 11 - 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .padding(.top, 14)
                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 14)
        }
    }

    /// Android `DirectProfileHeader`：渐变卡（22 圆角 + 0.8 描边），头像 74 圆角 20，昵称 18 粗体。
    private func directHeader(_ peer: User) -> some View {
        NavigationLink {
            UserProfileView(userId: peer.id)
        } label: {
            HStack(spacing: 13) {
                OCAvatar(
                    url: peer.avatar,
                    size: 74,
                    corner: 20,
                    name: peer.displayName,
                    vipLevel: peer.effectiveVipLevel,
                    pretty: peer.isPretty
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(OCTheme.card, lineWidth: 2.5)
                )
                directHeaderInfo(peer)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.directHeaderGradient)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(OCTheme.directHeaderBorder, lineWidth: 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// 昵称 / 勋章 / 在线 + 橘子号 / 个性签名（Android 18 Bold、10.5 在线、11.5 橘子号、11 签名）。
    private func directHeaderInfo(_ peer: User) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(peer.displayName)
                .font(OCFont.bold(18))
                .ocNameStyle(vipLevel: peer.effectiveVipLevel, pretty: peer.isPretty)
                .lineLimit(1)
            if peer.effectiveVipLevel > 0 || peer.isPretty {
                HStack(spacing: 5) {
                    if peer.effectiveVipLevel > 0 {
                        OCVipBadge(level: peer.effectiveVipLevel)
                    }
                    if peer.isPretty && !peer.orangeNumber.isEmpty {
                        OCCompactPrettyBadge(number: peer.orangeNumber)
                    }
                }
                .padding(.top, 4)
            }
            HStack(spacing: 4) {
                if peer.online == true {
                    Circle()
                        .fill(OCTheme.online)
                        .frame(width: 6, height: 6)
                    Text("在线")
                        .font(OCFont.regular(10.5))
                        .foregroundColor(OCTheme.onlineText)
                        .padding(.trailing, 3)
                }
                Text(peer.orangeNumber.isEmpty ? "橘子聊用户" : "橘子号 \(peer.orangeNumber)")
                    .font(OCFont.regular(11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            .padding(.top, 5)
            directHeaderSignature(peer)
        }
    }

    @ViewBuilder
    private func directHeaderSignature(_ peer: User) -> some View {
        let signature = (peer.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !signature.isEmpty {
            Text(signature)
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .padding(.top, 3)
        }
    }

    /// Android `DirectSettingsCard`：18 圆角白卡，行间 0.5 分割线，顺序与 `DirectInfoScreen` 完全一致。
    /// 拆成四段，避开 ViewBuilder 单块 10 个视图的上限。
    private var directSettingsCard: some View {
        VStack(spacing: 0) {
            directPrettyRow
            directActionRowsTop
            directActionRowsBottom
            directSwitchRows
            directDangerRows
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private var directPrettyRow: some View {
        if let peer, peer.isPretty {
            HStack(spacing: 7) {
                Text(peer.orangeNumber.isEmpty ? "靓号" : "靓号 \(peer.orangeNumber)")
                    .font(OCFont.medium(10.5))
                    .foregroundColor(OCTheme.pretty)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(OCTheme.prettySoft)
                    .clipShape(Capsule())
                Text("专属红色号码与昵称")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            OCRowDivider(inset: 16)
        }
    }

    /// ViewBuilder 单块最多 10 个视图，行与分割线合计超出时拆段。
    private var directActionRowsTop: some View {
        VStack(spacing: 0) {
            directRow(title: "发消息", subtitle: "返回当前聊天", icon: "bubble.left", tint: OCTheme.orange) {
                dismiss()
            }
            OCRowDivider(inset: 16)
            // Android `DirectSettingsCard.onOpenProfile` → push UserProfile(user.id)，用 NavigationLink 而非再注册 destination。
            NavigationLink {
                if let peer {
                    UserProfileView(userId: peer.id)
                }
            } label: {
                directRowLabel(
                    title: "查看资料",
                    subtitle: "查看号码、标签与个性签名",
                    icon: "person"
                )
            }
            .buttonStyle(.plain)
            OCRowDivider(inset: 16)
            directRow(title: "添加备注", subtitle: "设置后仅自己可见", icon: "pencil") {
                remarkDraft = remark
                showRemark = true
            }
            OCRowDivider(inset: 16)
        }
    }

    private var directActionRowsBottom: some View {
        VStack(spacing: 0) {
            directRow(title: "分享好友名片", subtitle: "选择好友，把他的名片发送给对方", icon: "square.and.arrow.up") {
                showShareCard = true
            }
            OCRowDivider(inset: 16)
            directRow(title: "搜索聊天记录", subtitle: "按关键词搜索本会话全部聊天记录", icon: "magnifyingglass") {
                showSearch = true
            }
            OCRowDivider(inset: 16)
        }
    }

    private var directSwitchRows: some View {
        VStack(spacing: 0) {
            directSwitchRow(title: "置顶聊天", isOn: pinnedBinding)
            OCRowDivider(inset: 16)
            directSwitchRow(title: "消息免打扰", isOn: mutedBinding)
            OCRowDivider(inset: 16)
        }
    }

    private var directDangerRows: some View {
        VStack(spacing: 0) {
            if let peer, peer.id != meId {
                directRow(title: "举报用户", subtitle: "如存在违规行为，提交后由平台审核", icon: "exclamationmark.triangle", tint: OCTheme.danger) {
                    showReport = true
                }
                OCRowDivider(inset: 16)
            }
            directRow(title: "删除聊天记录", subtitle: "清空本机会话与聊天记录", icon: "trash") {
                showDeleteChatConfirm = true
            }
            OCRowDivider(inset: 16)
            directRow(
                title: blocked ? "解除黑名单" : "加入黑名单",
                subtitle: blocked ? "解除后仍需重新添加好友" : "拉黑后解除好友关系",
                icon: "hand.raised",
                tint: blocked ? OCTheme.secondaryText : OCTheme.danger,
                danger: !blocked
            ) {
                if blocked {
                    showUnblockConfirm = true
                } else {
                    showBlockConfirm = true
                }
            }
            OCRowDivider(inset: 16)
            directRow(title: "删除好友", icon: "person.badge.minus", tint: OCTheme.danger, danger: true) {
                showDeleteFriendConfirm = true
            }
        }
    }

    /// Android `MenuRow`：标题 15、副标题 12，左右 16 / 上下 15，尾部图标 18。
    private func directRow(
        title: String,
        subtitle: String? = nil,
        icon: String,
        tint: Color = OCTheme.secondaryText,
        danger: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            directRowLabel(title: title, subtitle: subtitle, icon: icon, tint: tint, danger: danger)
        }
        .buttonStyle(.plain)
    }

    private func directRowLabel(
        title: String,
        subtitle: String? = nil,
        icon: String,
        tint: Color = OCTheme.secondaryText,
        danger: Bool = false
    ) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(OCFont.regular(15))
                    .foregroundColor(danger ? OCTheme.danger : OCTheme.text)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: icon)
                .font(OCFont.regular(18))
                .foregroundColor(tint)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .contentShape(Rectangle())
    }

    /// Android `SettingSwitchRow`：标题 15，左右 16 / 上下 10，橙色轨道。
    private func directSwitchRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(OCTheme.orange)
                .accessibilityLabel(title)
                .disabled(updating)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var pinnedBinding: Binding<Bool> {
        Binding(
            get: { pinned },
            set: { value in setPinned(value) }
        )
    }

    private var mutedBinding: Binding<Bool> {
        Binding(
            get: { muted },
            set: { value in setMuted(value) }
        )
    }

    @ViewBuilder
    private var dialogs: some View {
        ZStack {
            if showRemark {
                OCInputOverlay(
                    title: "设置备注",
                    placeholder: "输入备注名",
                    initialValue: remarkDraft,
                    confirmText: "保存",
                    maxLength: 20,
                    onConfirm: { value in
                        showRemark = false
                        remarkDraft = value
                        saveRemark()
                    },
                    onDismiss: { showRemark = false }
                )
            }
            if showReport, let peer {
                ReportUserDialog(
                    userId: peer.id,
                    onDismiss: { showReport = false }
                )
            }
            if showDeleteChatConfirm {
                OCConfirmOverlay(
                    title: "删除聊天记录",
                    message: "删除后将清空本机聊天记录，服务端会话也会一并删除，无法恢复。",
                    confirmText: "删除",
                    danger: true,
                    onConfirm: {
                        showDeleteChatConfirm = false
                        deleteChat()
                    },
                    onDismiss: { showDeleteChatConfirm = false }
                )
            }
            if showDeleteFriendConfirm {
                OCConfirmOverlay(
                    title: "删除好友",
                    message: "删除后将解除好友关系并清空本机聊天记录。",
                    confirmText: "删除",
                    danger: true,
                    onConfirm: {
                        showDeleteFriendConfirm = false
                        deleteFriend()
                    },
                    onDismiss: { showDeleteFriendConfirm = false }
                )
            }
            if showBlockConfirm {
                OCConfirmOverlay(
                    title: "加入黑名单",
                    message: "拉黑后将解除好友关系，对方无法再给你发消息。",
                    confirmText: "拉黑",
                    danger: true,
                    onConfirm: {
                        showBlockConfirm = false
                        setBlocked(true)
                    },
                    onDismiss: { showBlockConfirm = false }
                )
            }
            if showUnblockConfirm {
                OCConfirmOverlay(
                    title: "解除黑名单",
                    message: "解除后你们仍不是好友，需要重新添加好友才能聊天。",
                    confirmText: "解除",
                    onConfirm: {
                        showUnblockConfirm = false
                        setBlocked(false)
                    },
                    onDismiss: { showUnblockConfirm = false }
                )
            }
            if showLeaveConfirm {
                OCConfirmOverlay(
                    title: "退出群聊",
                    message: "退出后将不再接收该群消息，聊天记录仍保留在本机。",
                    confirmText: "退出",
                    danger: true,
                    onConfirm: {
                        showLeaveConfirm = false
                        leaveGroup()
                    },
                    onDismiss: { showLeaveConfirm = false }
                )
            }
            if showDisbandConfirm {
                OCConfirmOverlay(
                    title: "解散群聊",
                    message: "解散后群聊将被删除，所有成员将被移出，且无法恢复。",
                    confirmText: "解散",
                    danger: true,
                    onConfirm: {
                        showDisbandConfirm = false
                        disbandGroup()
                    },
                    onDismiss: { showDisbandConfirm = false }
                )
            }
        }
    }

    // MARK: - 群聊

    /// 当前用户是否为群主。
    private var isGroupOwner: Bool {
        GroupAccess.isOwner(groupDetail, meId: meId)
    }

    /// 当前用户是否为群主 / 管理员（仅此二者可见「群管理」入口）。
    private var isGroupManager: Bool {
        GroupAccess.isManager(groupDetail, meId: meId)
    }

    private var isGroupBanned: Bool {
        (groupDetail?.group.isBanned ?? false) || conversation.isBanned
    }

    private var groupIdValue: Int { groupId ?? 0 }

    /// 群号：优先群号，旧数据回退群 ID（对齐 Android displayGroupNo）。
    private var displayGroupNo: String {
        let no = (groupDetail?.group.groupNo ?? conversation.groupNo ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !no.isEmpty { return no }
        return groupIdValue > 0 ? "\(groupIdValue)" : ""
    }

    private var groupSearchable: Bool { groupDetail?.group.isSearchable ?? true }

    private var groupHeaderName: String {
        let name = (groupDetail?.group.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? conversation.displayTitle : name
    }

    /// 成员信息对当前用户是否锁定（非管理员且群隐藏了成员）。
    private var membersLocked: Bool { membersHidden && !isGroupManager }

    private var noticeSummaryText: String {
        noticeText.isEmpty ? "未设置" : noticeText
    }

    private var sortedGroupMembers: [GroupMember] {
        groupMembers.sorted { lhs, rhs in
            if lhs.isOwnerMember != rhs.isOwnerMember { return lhs.isOwnerMember }
            if lhs.isAdminMember != rhs.isAdminMember { return lhs.isAdminMember }
            return false
        }
    }

    private var filteredGroupMembers: [GroupMember] {
        let key = memberQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return sortedGroupMembers }
        return sortedGroupMembers.filter { member in
            member.displayName.localizedCaseInsensitiveContains(key)
                || member.user.nickname.localizedCaseInsensitiveContains(key)
                || member.user.orangeNumber.localizedCaseInsensitiveContains(key)
        }
    }

    private var groupId: Int? {
        if let id = groupDetail?.group.id, id > 0 { return id }
        if let id = conversation.groupId, id > 0 { return id }
        return nil
    }

    /// 群聊主体：Android `GroupInfoScreen` 同款卡片滚动布局；封禁态只显示封禁提示。
    @ViewBuilder
    private var listContent: some View {
        if isGroupBanned {
            bannedContent
        } else {
            groupScroll
        }
    }

    private var groupScroll: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 14)
                groupHeaderCard
                Color.clear.frame(height: 5)
                groupMembersCard
                Color.clear.frame(height: 5)
                groupSettingsCard
                groupBottomButton
                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 14)
        }
    }

    // MARK: 群资料头卡片

    /// Android `GroupHeader`：整行点击进群资料，64 圆形头像，群名 19 粗体 + 角色徽章，群号可复制 + 群二维码。
    private var groupHeaderCard: some View {
        HStack(spacing: 12) {
            NavigationLink {
                GroupProfileView(groupId: groupIdValue)
            } label: {
                HStack(spacing: 14) {
                    OCAvatar(
                        url: groupDetail?.group.avatar ?? conversation.avatar,
                        size: 64,
                        name: groupHeaderName,
                        isGroup: true,
                        pretty: groupDetail?.group.hasPretty ?? false
                    )
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(groupHeaderName)
                                .font(OCFont.bold(19))
                                .foregroundColor(
                                    (groupDetail?.group.hasPretty ?? false)
                                        ? OCTheme.groupPretty : OCTheme.text
                                )
                                .lineLimit(1)
                            if groupDetail?.group.hasPretty ?? false {
                                OCGroupPrettyBadge()
                            }
                            if isGroupOwner {
                                OCGroupRoleBadge(label: "群主")
                            } else if isGroupManager {
                                OCGroupRoleBadge(label: "管理员")
                            }
                        }
                        HStack(spacing: 8) {
                            Text("群号 \(displayGroupNo)")
                                .font(OCFont.regular(12))
                                .foregroundColor(OCTheme.secondaryText)
                                .lineLimit(1)
                            Button {
                                copyGroupNo()
                            } label: {
                                Text("复制")
                                    .font(OCFont.medium(10))
                                    .foregroundColor(OCTheme.orangeDeep)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(OCTheme.orangeSoft)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            Text(groupSearchable ? "可被搜索" : "不可被搜索")
                                .font(OCFont.regular(9.5))
                                .foregroundColor(OCTheme.secondaryText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(OCTheme.fieldBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            NavigationLink {
                GroupQrView(groupId: groupIdValue)
            } label: {
                Image(systemName: "qrcode")
                    .font(OCFont.regular(19))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)

            NavigationLink {
                GroupProfileView(groupId: groupIdValue)
            } label: {
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(16))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.7))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: 成员卡片

    private enum GroupGridItem: Identifiable {
        case member(GroupMember)
        case invite
        case remove

        var id: String {
            switch self {
            case .member(let member): return "m-\(member.user.id)"
            case .invite: return "invite"
            case .remove: return "remove"
            }
        }
    }

    private var groupGridItems: [GroupGridItem] {
        var items: [GroupGridItem] = filteredGroupMembers.prefix(13).map { .member($0) }
        items.append(.invite)
        items.append(.remove)
        return items
    }

    /// Android `MembersCard`：标题「群成员 N 人」+ 箭头，内嵌搜索框，5 列网格，末尾固定「邀请」「移除」。
    private var groupMembersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink {
                MemberManageView(groupId: groupIdValue)
            } label: {
                HStack(spacing: 0) {
                    Text("群成员")
                        .font(OCFont.semibold(15))
                        .foregroundColor(OCTheme.text)
                    if !membersLocked {
                        Spacer(minLength: 0)
                        Text("\(max(groupMemberCount, groupMembers.count)) 人")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                        Image(systemName: "chevron.right")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                            .padding(.leading, 2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(membersLocked)

            if membersLocked {
                Text("群成员信息已隐藏")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.vertical, 10)
            } else {
                groupMemberSearchField
                if filteredGroupMembers.isEmpty {
                    Text("没有找到匹配的成员")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.vertical, 8)
                }
                groupMemberGrid
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var groupMemberSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.secondaryText)
            ZStack(alignment: .leading) {
                if memberQuery.isEmpty {
                    Text("搜索成员（昵称/群昵称/橘子号）")
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                TextField("", text: $memberQuery)
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.text)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
            }
            if !memberQuery.isEmpty {
                Button {
                    memberQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(OCTheme.fieldBackground)
        .clipShape(Capsule())
    }

    private var groupMemberGrid: some View {
        let items = groupGridItems
        let rowCount = (items.count + 4) / 5
        return VStack(spacing: 12) {
            ForEach(0..<rowCount, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<5, id: \.self) { col in
                        let index = row * 5 + col
                        if index < items.count {
                            groupGridCell(items[index])
                                .frame(maxWidth: .infinity)
                        } else {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func groupGridCell(_ item: GroupGridItem) -> some View {
        switch item {
        case .member(let member):
            NavigationLink {
                UserProfileView(userId: member.user.id, groupId: groupId)
            } label: {
                memberCell(member)
            }
            .buttonStyle(.plain)
        case .invite:
            NavigationLink {
                InviteMembersView(groupId: groupIdValue)
            } label: {
                memberActionCell(
                    icon: "plus",
                    label: "邀请",
                    tint: OCTheme.orange,
                    background: OCTheme.orangeSoft,
                    enabled: true
                )
            }
            .buttonStyle(.plain)
        case .remove:
            NavigationLink {
                MemberManageView(groupId: groupIdValue)
            } label: {
                memberActionCell(
                    icon: "minus",
                    label: "移除",
                    tint: isGroupManager ? OCTheme.danger : OCTheme.secondaryText.opacity(0.6),
                    background: isGroupManager ? OCTheme.dangerSoftFill : OCTheme.separator.opacity(0.5),
                    enabled: isGroupManager
                )
            }
            .buttonStyle(.plain)
            .disabled(!isGroupManager)
        }
    }

    private func memberCell(_ member: GroupMember) -> some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                OCAvatar(
                    url: member.user.avatar,
                    size: 44,
                    name: member.displayName,
                    vipLevel: member.user.effectiveVipLevel,
                    pretty: member.user.isPretty
                )
                if member.isOwnerMember || member.isAdminMember {
                    Circle()
                        .fill(member.isOwnerMember ? OCTheme.orange : OCTheme.adminPurple)
                        .frame(width: 12, height: 12)
                        .overlay(
                            Image(systemName: member.isOwnerMember ? "crown.fill" : "checkmark.shield.fill")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundColor(.white)
                        )
                        .overlay(Circle().stroke(OCTheme.card, lineWidth: 1))
                        .offset(x: 3, y: -3)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if member.isMuted {
                    Circle()
                        .fill(OCTheme.danger)
                        .frame(width: 14, height: 14)
                        .overlay(
                            Image(systemName: "mic.slash.fill")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundColor(.white)
                        )
                        .overlay(Circle().stroke(OCTheme.card, lineWidth: 1))
                        .offset(x: -3, y: 3)
                }
            }
            Text(member.displayName)
                .font(OCFont.regular(10.5))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func memberActionCell(
        icon: String,
        label: String,
        tint: Color,
        background: Color,
        enabled: Bool
    ) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(background)
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundColor(tint)
            }
            Text(label)
                .font(OCFont.regular(10.5))
                .foregroundColor(tint)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 4)
        .opacity(enabled ? 1 : 0.6)
        .contentShape(Rectangle())
    }

    // MARK: 设置卡片

    /// Android `GroupSettingsCard`：群名称 / 公告 / 全员禁言 / 群管理(isManager) / 成员信息可见 / 查找记录 / 置顶 / 免打扰 / 删除记录。
    private var groupSettingsCard: some View {
        VStack(spacing: 0) {
            groupSettingsTop
            groupSettingsBottom
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var groupSettingsTop: some View {
        VStack(spacing: 0) {
            groupNameRow
            OCRowDivider(inset: 16)
            groupNoticeRow
            if isGroupManager {
                OCRowDivider(inset: 16)
                groupAllMutedRow
                OCRowDivider(inset: 16)
                groupManageRow
            }
            OCRowDivider(inset: 16)
            groupMembersVisibleRow
        }
    }

    private var groupSettingsBottom: some View {
        VStack(spacing: 0) {
            OCRowDivider(inset: 16)
            groupSearchRow
            OCRowDivider(inset: 16)
            groupSwitchRow(title: "置顶聊天", isOn: pinnedBinding)
            OCRowDivider(inset: 16)
            groupSwitchRow(title: "消息免打扰", isOn: mutedBinding)
            OCRowDivider(inset: 16)
            groupDeleteChatRow
        }
    }

    @ViewBuilder
    private var groupNameRow: some View {
        if isGroupOwner {
            NavigationLink {
                GroupEditView(groupId: groupIdValue)
            } label: {
                settingValueRow(title: "群名称", value: groupHeaderName, chevron: true)
            }
            .buttonStyle(.plain)
        } else {
            settingValueRow(title: "群名称", value: groupHeaderName, chevron: false)
        }
    }

    private var groupNoticeRow: some View {
        NavigationLink {
            GroupNoticeView(groupId: groupIdValue)
        } label: {
            settingValueRow(title: "群公告", value: noticeSummaryText, chevron: true)
        }
        .buttonStyle(.plain)
    }

    private var groupAllMutedRow: some View {
        HStack(spacing: 8) {
            Text("全员禁言")
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
            Toggle("", isOn: Binding(
                get: { groupDetail?.group.isAllMuted ?? false },
                set: { setAllMuted($0) }
            ))
            .labelsHidden()
            .tint(OCTheme.orange)
            .disabled(settingsBusy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// 「群管理」行：仅 isManager 可见（满足诉求 6），value 显示待处理入群申请数。
    private var groupManageRow: some View {
        NavigationLink {
            GroupManageView(groupId: groupIdValue)
        } label: {
            HStack(spacing: 0) {
                Text("群管理")
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                Text(pendingJoinCount > 0 ? "入群申请 \(pendingJoinCount) 条待处理" : "入群申请、成员管理")
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var groupMembersVisibleRow: some View {
        if isGroupManager {
            HStack(spacing: 8) {
                Text("成员信息可见")
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                Toggle("", isOn: Binding(
                    get: { !(groupDetail?.group.isMembersHidden ?? false) },
                    set: { setMembersVisible($0) }
                ))
                .labelsHidden()
                .tint(OCTheme.orange)
                .disabled(settingsBusy)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        } else {
            HStack(spacing: 0) {
                Text("成员信息可见")
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
                Text((groupDetail?.group.isMembersHidden ?? false) ? "已隐藏" : "可见")
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
        }
    }

    private var groupSearchRow: some View {
        Button {
            showSearch = true
        } label: {
            HStack(spacing: 0) {
                Text("查找聊天记录")
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func groupSwitchRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(OCTheme.orange)
                .disabled(updating || settingsBusy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var groupDeleteChatRow: some View {
        Button {
            showClearConfirm = true
        } label: {
            HStack(spacing: 0) {
                Text("删除聊天记录")
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(clearing)
    }

    private func settingValueRow(title: String, value: String?, chevron: Bool) -> some View {
        HStack(spacing: 0) {
            Text(title)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 8)
            if let value, !value.isEmpty {
                Text(value)
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .contentShape(Rectangle())
    }

    // MARK: 底部退出 / 解散

    private var groupBottomButton: some View {
        Button {
            if isGroupOwner {
                showDisbandConfirm = true
            } else {
                showLeaveConfirm = true
            }
        } label: {
            Text(isGroupOwner ? "解散群聊" : "退出群聊")
                .font(OCFont.semibold(15))
                .foregroundColor(OCTheme.danger)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    // MARK: 封禁态

    private var bannedContent: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 14)
                VStack(spacing: 0) {
                    ZStack {
                        Circle()
                            .fill(OCTheme.danger.opacity(0.1))
                            .frame(width: 52, height: 52)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(OCFont.regular(28))
                            .foregroundColor(OCTheme.danger)
                    }
                    Text("群聊已被封禁")
                        .font(OCFont.bold(17))
                        .foregroundColor(OCTheme.text)
                        .padding(.top, 12)
                    Text(bannedReasonText)
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 14)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if isGroupOwner {
                    bannedActionButton(title: "解散群聊", color: OCTheme.danger) {
                        showDisbandConfirm = true
                    }
                    .padding(.top, 18)
                } else {
                    bannedActionButton(title: "退出群聊", color: OCTheme.danger) {
                        showLeaveConfirm = true
                    }
                    .padding(.top, 18)
                }
                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 14)
        }
    }

    private var bannedReasonText: String {
        let reason = (groupDetail?.group.banReasonText ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return reason.isEmpty ? "违反社区规范" : reason
    }

    private func bannedActionButton(
        title: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(OCFont.semibold(15))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(color)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 群聊业务

    /// 群号复制（对齐 Android copyGroupNo）。
    private func copyGroupNo() {
        let number = displayGroupNo
        guard !number.isEmpty else { return }
        UIPasteboard.general.string = number
        app.showToast("群号 \(number) 已复制")
    }

    /// 待处理入群申请数（仅管理员拉取，对齐 Android joinRequests.size）。
    private func loadJoinRequestCount() async {
        guard isGroupManager, let gid = groupId, gid > 0 else {
            pendingJoinCount = 0
            return
        }
        let requests = (try? await GroupService.joinRequests(gid)) ?? []
        pendingJoinCount = requests.filter { $0.isPending }.count
    }

    private func setAllMuted(_ value: Bool) {
        guard let gid = groupId, !settingsBusy else { return }
        settingsBusy = true
        Task {
            do {
                _ = try await GroupService.update(gid, body: ["allMuted": value])
                await reloadGroupDetail()
                app.showToast(value ? "已开启全员禁言" : "已关闭全员禁言")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            settingsBusy = false
        }
    }

    private func setMembersVisible(_ visible: Bool) {
        guard let gid = groupId, !settingsBusy else { return }
        settingsBusy = true
        Task {
            do {
                _ = try await GroupService.update(gid, body: ["hideMembers": !visible])
                await reloadGroupDetail()
                app.showToast(visible ? "群成员信息已对所有人可见" : "群成员信息已隐藏")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            settingsBusy = false
        }
    }

    private func reloadGroupDetail() async {
        guard let gid = groupId, gid > 0 else { return }
        let loaded: GroupDetailResponse? = try? await APIClient.shared.get(
            Endpoints.Path.group(gid)
        )
        if let loaded { groupDetail = loaded }
        await app.refreshConversations()
    }

    private func leaveGroup() {
        guard let gid = groupId, gid > 0 else { return }
        Task {
            do {
                try await GroupService.leave(gid)
                GroupEvents.changed(gid)
                GroupEvents.left(gid)
                app.showToast("已退出群聊")
                await app.refreshConversations()
                leaveAfterRemoval()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func disbandGroup() {
        guard let gid = groupId, gid > 0 else { return }
        Task {
            do {
                try await GroupService.disband(gid)
                GroupEvents.changed(gid)
                GroupEvents.left(gid)
                app.showToast("群聊已解散")
                await app.refreshConversations()
                leaveAfterRemoval()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    // MARK: - 数据

    private func load() async {
        loading = true
        errorText = nil
        do {
            let response: ChatConversationDetailResponse = try await APIClient.shared.get(
                Endpoints.Path.conversation(conversationId)
            )
            detail = response
            pinned = response.conversation.isPinned
            muted = response.conversation.isMuted
            pendingJoinCount = 0
            if response.conversation.isGroup,
               let groupId = response.conversation.groupId,
               groupId > 0 {
                let loaded: GroupDetailResponse? = try? await APIClient.shared.get(
                    Endpoints.Path.group(groupId)
                )
                groupDetail = loaded
                await loadJoinRequestCount()
            } else {
                await loadPeerState()
            }
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }

    /// Android `DirectInfoScreen.load()`：备注优先取好友列表，失败回退会话标题；黑名单查 /users/blocked。
    private func loadPeerState() async {
        guard let peerId = peer?.id, peerId > 0 else { return }
        let friendRemark = (app.friends.first(where: { $0.user.id == peerId })?.remark ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !friendRemark.isEmpty {
            remark = friendRemark
        } else {
            let title = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
            remark = title == (peer?.displayName ?? "") ? "" : title
        }
        do {
            let response: BlockedUsersResponse = try await APIClient.shared.get("/users/blocked")
            blocked = response.blocked.contains { $0.id == peerId }
        } catch {
            blocked = false
        }
    }

    private func setPinned(_ value: Bool) {
        guard !updating else { return }
        let previous = pinned
        pinned = value
        updating = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.patch(
                    Endpoints.Path.conversation(conversationId),
                    body: ["pinned": value]
                )
                applyLocalConversation()
            } catch {
                pinned = previous
                app.showToast(OCPageError.text(of: error))
            }
            updating = false
        }
    }

    private func setMuted(_ value: Bool) {
        guard !updating else { return }
        let previous = muted
        muted = value
        updating = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.patch(
                    Endpoints.Path.conversation(conversationId),
                    body: ["muted": value]
                )
                applyLocalConversation()
            } catch {
                muted = previous
                app.showToast(OCPageError.text(of: error))
            }
            updating = false
        }
    }

    private func applyLocalConversation() {
        guard var item = app.conversation(id: conversationId) else { return }
        item.pinned = pinned
        item.muted = muted
        app.upsertConversation(item)
    }

    /// 删除聊天记录：DELETE /conversations/:id，随后回首页（Android `nav.resetToHome()`）。
    private func deleteChat() {
        guard !clearing else { return }
        clearing = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.conversation(conversationId)
                )
                app.removeConversation(id: conversationId)
                app.showToast("聊天记录已删除")
                leaveAfterRemoval()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            clearing = false
        }
    }

    /// 群聊清空：沿用原行为，只退当前页。
    private func clearChat() {
        guard !clearing else { return }
        clearing = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.conversation(conversationId)
                )
                app.removeConversation(id: conversationId)
                app.showToast("聊天记录已清空")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            clearing = false
        }
    }

    /// 删除好友：DELETE /friends/:id（服务端返回被软删的单聊会话 ID）。
    private func deleteFriend() {
        guard let peer, !busy else { return }
        busy = true
        Task {
            do {
                let response: FriendDeleteResponse = try await APIClient.shared.delete(
                    Endpoints.Path.friend(peer.id)
                )
                var ids: Set<Int> = [conversationId]
                if let id = response.conversationId, id > 0 { ids.insert(id) }
                if let local = app.conversations
                    .first(where: { !$0.isGroup && $0.peerId == peer.id })?.id, local > 0 {
                    ids.insert(local)
                }
                for id in ids {
                    app.removeConversation(id: id)
                }
                await app.refreshFriends()
                await app.refreshConversations()
                // Android `DirectInfoScreen` 删除好友后不再弹提示，直接 resetToHome。
                leaveAfterRemoval()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busy = false
        }
    }

    /// 备注：PATCH /friends/:id。
    private func saveRemark() {
        guard let peer, !busy else { return }
        let value = remarkDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        busy = true
        Task {
            do {
                var body: APIClient.JSONBody = [:]
                body["remark"] = value
                let _: EmptyResponse = try await APIClient.shared.patch(
                    Endpoints.Path.friend(peer.id),
                    body: body
                )
                remark = value
                await app.refreshFriends()
                app.showToast("备注已保存")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busy = false
        }
    }

    /// 黑名单：POST / DELETE /users/:id/block，完成后回上一页（Android `nav.pop()`）。
    private func setBlocked(_ value: Bool) {
        guard let peer, !busy else { return }
        busy = true
        Task {
            do {
                if value {
                    let _: EmptyResponse = try await APIClient.shared.post("/users/\(peer.id)/block")
                } else {
                    let _: EmptyResponse = try await APIClient.shared.delete("/users/\(peer.id)/block")
                }
                blocked = value
                await app.refreshConversations()
                app.showToast(value ? "已加入黑名单" : "已解除黑名单")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busy = false
        }
    }

    /// Android：删除好友 / 删除记录后 `resetToHome()`；未注入时至少退回聊天页。
    private func leaveAfterRemoval() {
        if let onRemoved {
            onRemoved()
        } else {
            dismiss()
        }
    }
}

private struct ChatGroupNoticeSheet: View {
    let notice: String
    let images: [String]
    let updatedAt: Int64?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("群公告")
                        .font(OCFont.semibold(18))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(OCFont.bold(13))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(width: 30, height: 30)
                            .background(OCTheme.fieldBackground)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                Text(notice.isEmpty ? "暂无群公告" : notice)
                    .font(OCFont.regular(15))
                    .foregroundColor(notice.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let updatedAt, updatedAt > 0 {
                    Text("更新于 \(TimeText.messageSeparator(updatedAt))")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.tertiaryText)
                }
                ForEach(images, id: \.self) { raw in
                    if let url = Endpoints.mediaURL(raw) {
                        AsyncImage(url: url) { phase in
                            if case .success(let image) = phase {
                                image
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                OCTheme.fieldBackground
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.medium, .large])
    }
}

/// 举报用户弹窗：对齐 Android `ReportDialog`（单选理由 + 选填说明，POST /users/:id/report）。
/// 资料页的 `ReportUserSheet` 是整页版，这里用弹窗版以匹配 Android 的聊天信息页。
private struct ReportUserDialog: View {
    let userId: Int
    let onDismiss: () -> Void

    @EnvironmentObject private var app: AppState
    @State private var reason = ""
    @State private var note = ""
    @State private var submitting = false
    @State private var errorText: String?

    private let reasons = ["色情低俗", "诈骗欺诈", "骚扰辱骂", "违法违规", "其他"]

    var body: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .onTapGesture { if !submitting { onDismiss() } }
            OCDialogCard {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("举报用户")
                            .font(OCFont.bold(18))
                            .foregroundColor(OCTheme.text)
                        Text("请选择举报原因，可补充说明")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.creamMuted)
                            .padding(.top, 6)

                        ForEach(reasons, id: \.self) { item in
                            Button {
                                reason = item
                            } label: {
                                HStack(spacing: 10) {
                                    ZStack {
                                        Circle()
                                            .fill(reason == item ? OCTheme.orange : Color.clear)
                                            .frame(width: 18, height: 18)
                                            .overlay(
                                                Circle().stroke(
                                                    reason == item ? Color.clear : OCTheme.separator,
                                                    lineWidth: 1.5
                                                )
                                            )
                                        if reason == item {
                                            Image(systemName: "checkmark")
                                                .font(OCFont.bold(11))
                                                .foregroundColor(.white)
                                        }
                                    }
                                    Text(item)
                                        .font(reason == item ? OCFont.semibold(15) : OCFont.regular(15))
                                        .foregroundColor(OCTheme.text)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 4)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(submitting)
                        }

                        TextField("补充说明（选填）", text: $note, axis: .vertical)
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(3...4)
                            .padding(10)
                            .background(OCTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(OCTheme.separator, lineWidth: 1)
                            )
                            .onChange(of: note) { value in
                                if value.count > 200 { note = String(value.prefix(200)) }
                            }
                            .padding(.top, 8)

                        Text("\(note.count)/200")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.top, 4)

                        if let errorText {
                            Text(errorText)
                                .font(OCFont.regular(12))
                                .foregroundColor(OCTheme.danger)
                                .padding(.top, 6)
                        }

                        HStack(spacing: 10) {
                            Spacer(minLength: 0)
                            OCDialogActionButton(title: "取消", action: { if !submitting { onDismiss() } })
                            OCDialogActionButton(
                                title: "提交举报",
                                primary: true,
                                enabled: !reason.isEmpty && !submitting,
                                action: submit
                            )
                        }
                        .padding(.top, 18)
                    }
                }
                .frame(maxHeight: 520)
            }
        }
    }

    private func submit() {
        guard !reason.isEmpty, !submitting else { return }
        submitting = true
        errorText = nil
        Task {
            do {
                var body: APIClient.JSONBody = [:]
                body["reason"] = reason
                body["detail"] = note.trimmingCharacters(in: .whitespacesAndNewlines)
                let _: EmptyResponse = try await APIClient.shared.post(
                    Endpoints.Path.userReport(userId),
                    body: body
                )
                app.showToast("已提交，我们会尽快处理")
                onDismiss()
            } catch {
                let apiError = error as? APIClientError
                if apiError?.code == "ALREADY_REPORTED" {
                    app.showToast("你已经举报过了")
                    onDismiss()
                } else {
                    errorText = OCPageError.text(of: error)
                }
            }
            submitting = false
        }
    }
}

private struct ChatConversationDetailResponse: Decodable {
    var conversation: Conversation = Conversation()
    var members: [User] = []
    var memberDetails: [GroupMember] = []
    var membersHidden: Bool = false

    private enum CodingKeys: String, CodingKey {
        case conversation, members, memberDetails, membersHidden
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        conversation = ((try? container.decodeIfPresent(Conversation.self, forKey: .conversation)))
            ?? Conversation()
        members = ((try? container.decodeIfPresent([User].self, forKey: .members))) ?? []
        memberDetails = ((try? container.decodeIfPresent([GroupMember].self, forKey: .memberDetails))) ?? []
        membersHidden = ((try? container.decodeIfPresent(Bool.self, forKey: .membersHidden))) ?? false
    }
}
