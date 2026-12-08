import SwiftUI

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
                    message: "删除后将清空本机与该好友的聊天记录，服务端会话也会一并删除，无法恢复。",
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
        }
    }

    // MARK: - 群聊

    private var listContent: some View {
        List {
            headerSection
            noticeSection
            searchSection
            settingsSection
            membersSection
            manageSection
            clearSection
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private var searchSection: some View {
        Section {
            Button {
                showSearch = true
            } label: {
                settingLabel(icon: "magnifyingglass", title: "查找聊天记录")
            }
            .buttonStyle(.plain)
        }
        .listRowBackground(OCTheme.card)
    }

    private var headerSection: some View {
        Section {
            headerRow(peer: nil)
        }
        .listRowBackground(OCTheme.card)
    }

    private func headerRow(peer: User?) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: isGroup ? conversation.avatar : peer?.avatar,
                size: 58,
                corner: 16,
                name: headerTitle,
                isGroup: isGroup
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(headerTitle)
                    .font(OCFont.semibold(17))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(headerSubtitle)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                if !signatureText.isEmpty {
                    Text(signatureText)
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.tertiaryText)
                        .lineLimit(1)
                }
                if isGroup && conversation.isBanned {
                    Text("该群已被封禁")
                        .font(OCFont.medium(11))
                        .foregroundColor(OCTheme.danger)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var headerTitle: String {
        if isGroup {
            let name = groupDetail?.group.displayName ?? ""
            return name.isEmpty ? conversation.displayTitle : name
        }
        return peer?.displayName ?? conversation.displayTitle
    }

    private var headerSubtitle: String {
        if isGroup {
            let base = "\(groupMemberCount) 位成员"
            let no = groupDetail?.group.groupNo ?? conversation.groupNo ?? ""
            return no.isEmpty ? base : "\(base) · 群号 \(no)"
        }
        if let peer {
            let orange = peer.orangeNumber
            return orange.isEmpty ? "橘子聊用户" : "橘子号 \(orange)"
        }
        return "橘子聊用户"
    }

    private var signatureText: String {
        if isGroup {
            let description = groupDetail?.group.description ?? ""
            return description.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (peer?.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var noticeSection: some View {
        Section {
            Button {
                if noticeText.isEmpty && noticeImages.isEmpty { return }
                showNotice = true
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(noticeText.isEmpty ? "暂无群公告" : noticeText)
                        .font(OCFont.regular(14))
                        .foregroundColor(noticeText.isEmpty ? OCTheme.tertiaryText : OCTheme.text)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    if let updated = noticeUpdatedAt, updated > 0 {
                        Text("更新于 \(TimeText.messageSeparator(updated))")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.tertiaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(noticeText.isEmpty && noticeImages.isEmpty)
        } header: {
            Text("群公告")
        }
        .listRowBackground(OCTheme.card)
    }

    private var settingsSection: some View {
        Section("会话设置") {
            Toggle(isOn: pinnedBinding) {
                settingLabel(icon: "pin.fill", title: "置顶聊天")
            }
            .tint(OCTheme.primary)
            .disabled(updating)

            Toggle(isOn: mutedBinding) {
                settingLabel(icon: "bell.slash.fill", title: "消息免打扰")
            }
            .tint(OCTheme.primary)
            .disabled(updating)
        }
        .listRowBackground(OCTheme.card)
    }

    private func settingLabel(icon: String, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(OCFont.semibold(14))
                .foregroundColor(OCTheme.primary)
                .frame(width: 24)
            Text(title)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
        }
    }

    private var membersSection: some View {
        Section {
            if membersHidden {
                Text("群成员已隐藏")
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
            } else if groupMembers.isEmpty {
                Text("暂无成员信息")
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                ForEach(Array(groupMembers.prefix(50))) { member in
                    memberRow(member)
                }
                if groupMembers.count > 50 {
                    Text("仅展示前 50 位成员")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
        } header: {
            HStack {
                Text("群成员")
                Spacer(minLength: 0)
                Text("\(groupMemberCount) 人")
            }
        }
        .listRowBackground(OCTheme.card)
    }

    private func memberRow(_ member: GroupMember) -> some View {
        // Android `GroupInfoScreen.MembersCard.onMemberClick`：push UserProfile(userId, groupId)。
        NavigationLink {
            UserProfileView(userId: member.user.id, groupId: groupId)
        } label: {
            HStack(spacing: 10) {
                OCAvatar(
                    url: member.user.avatar,
                    size: 36,
                    corner: 10,
                    name: member.displayName
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(member.displayName)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if !memberRole(member).isEmpty {
                        Text(memberRole(member))
                            .font(OCFont.medium(10))
                            .foregroundColor(memberRole(member) == "群主" ? OCTheme.goldText : OCTheme.primary)
                    }
                }
                Spacer(minLength: 0)
                if member.isMuted {
                    Image(systemName: "bell.slash.fill")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func memberRole(_ member: GroupMember) -> String {
        if member.isOwnerMember { return "群主" }
        if member.isAdminMember { return "管理员" }
        return ""
    }

    private var groupId: Int? {
        if let id = groupDetail?.group.id, id > 0 { return id }
        if let id = conversation.groupId, id > 0 { return id }
        return nil
    }

    private var manageSection: some View {
        Section("群设置") {
            if let groupId {
                NavigationLink {
                    GroupManageView(groupId: groupId)
                } label: {
                    OCSettingRow(
                        icon: "gearshape.fill",
                        title: "群管理",
                        subtitle: "成员、公告与权限设置"
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("群信息加载中…")
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .listRowBackground(OCTheme.card)
    }

    private var clearSection: some View {
        Section {
            Button(role: .destructive) {
                showClearConfirm = true
            } label: {
                HStack {
                    Spacer(minLength: 0)
                    Text(clearing ? "清空中…" : "清空聊天记录")
                        .font(OCFont.semibold(15))
                        .foregroundColor(OCTheme.danger)
                    Spacer(minLength: 0)
                }
                .frame(height: 44)
            }
            .buttonStyle(.plain)
            .disabled(clearing)
        } footer: {
            Text("删除后本机不再显示该会话；服务端会隐藏你的会话记录，不影响对方。")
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
            if response.conversation.isGroup,
               let groupId = response.conversation.groupId,
               groupId > 0 {
                let loaded: GroupDetailResponse? = try? await APIClient.shared.get(
                    Endpoints.Path.group(groupId)
                )
                groupDetail = loaded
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
