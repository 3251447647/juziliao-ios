import SwiftUI

/// 单群聊天记录搜索：可独立推入页面，不依赖聊天页已加载消息。
struct GroupChatSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let groupId: Int
    /// 会话 ID：搜索接口按会话 ID 过滤，群 ID 与会话 ID 是两个独立主键。
    var conversationId: Int = 0
    let title: String
    @State private var results: [MessageSearchHit] = []
    @State private var searched = false
    @State private var errorText: String?

    @State private var keyword = ""
    @State private var loading = false

    private var hits: [MessageSearchHit] {
        results.sorted { $0.message.createdAt > $1.message.createdAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(
                title: title.isEmpty ? "查找聊天记录" : title,
                onBack: { dismiss() }
            )
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(OCFont.regular(18))
                    .foregroundColor(OCTheme.secondaryText)
                TextField("搜索群内聊天记录", text: $keyword)
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.text)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            content
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task(id: keyword) {
            await search()
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            OCLoadingView()
                .frame(maxHeight: .infinity)
        } else if let errorText {
            OCErrorView(message: errorText) {
                Task { await search(force: true) }
            }
            .frame(maxHeight: .infinity)
        } else if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            OCContactsEmpty(
                icon: "magnifyingglass",
                title: "搜索聊天记录",
                hint: "输入关键词只搜索当前群聊"
            )
            .frame(maxHeight: .infinity)
        } else if searched && hits.isEmpty {
            OCContactsEmpty(icon: "magnifyingglass", title: "没有找到相关记录")
                .frame(maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(hits) { hit in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hit.message.content ?? "")
                                .font(OCFont.regular(14))
                                .foregroundColor(OCTheme.text)
                                .lineLimit(2)
                            Text(TimeText.conversation(hit.message.createdAt))
                                .font(OCFont.regular(11))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        OCRowDivider(inset: 16)
                    }
                }
            }
        }
    }

    private func search(force: Bool = false) async {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = []
            searched = false
            errorText = nil
            loading = false
            return
        }
        if !force {
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
            } catch {
                return
            }
        }
        guard !Task.isCancelled else { return }
        loading = true
        do {
            let page: MessageSearchPage = try await APIClient.shared.get(
                Endpoints.Path.messageSearch,
                query: ["q": text, "conversationId": "\(conversationId > 0 ? conversationId : groupId)", "limit": "30"]
            )
            results = page.results
            errorText = nil
            searched = true
        } catch {
            results = []
            errorText = OCPageError.text(of: error)
            searched = true
        }
        loading = false
    }
}

/// 群管理：入群申请、成员 / 黑名单 / 转让群主、群资料、群设置、聊天设置与退出解散。
/// 版式对齐 `GroupManageScreen.kt`：卡片圆角 16、行高 32 图标块、开关行内边距 16/10。
struct GroupManageView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var joinRequests: [GroupJoinRequest] = []
    @State private var handlingRequest: Int?
    @State private var settingsBusy = false
    @State private var showTransfer = false
    @State private var showLeaveConfirm = false
    @State private var showDisbandConfirm = false
    @State private var showDeleteChatConfirm = false
    @State private var supportConnecting = false

    private var meId: Int { app.me?.id ?? 0 }
    private var group: Group { detail?.group ?? Group() }
    private var members: [GroupMember] { detail?.memberList ?? [] }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var membersHidden: Bool { (detail?.membersHidden ?? false) && !isManager }
    private var banned: Bool { group.isBanned }
    private var memberTotal: Int { max(group.memberCount ?? 0, members.count) }
    private var pendingRequests: [GroupJoinRequest] { joinRequests.filter { $0.isPending } }

    private var conversation: Conversation? {
        app.conversations.first(where: { $0.isGroup && $0.groupId == groupId })
    }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "群管理", onBack: { dismiss() })
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task {
            await load()
            await loadRequests()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
            let changed = GroupEvents.groupId(from: note)
            guard changed == 0 || changed == groupId else { return }
            Task {
                await load(force: true)
                await loadRequests()
            }
        }
        .overlay {
            if showTransfer, let detail {
                OCTransferOwnerOverlay(
                    detail: detail,
                    meId: meId,
                    onDismiss: { showTransfer = false },
                    onConfirm: { member in
                        showTransfer = false
                        transferOwner(member)
                    }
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
            if showDeleteChatConfirm {
                OCConfirmOverlay(
                    title: "删除聊天记录",
                    message: "删除后聊天记录将从本机移除，群聊仍保留。",
                    confirmText: "删除",
                    danger: true,
                    onConfirm: {
                        showDeleteChatConfirm = false
                        deleteChat()
                    },
                    onDismiss: { showDeleteChatConfirm = false }
                )
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let detail {
            if banned {
                bannedContent(detail)
            } else {
                manageScroll(detail)
            }
        } else {
            OCErrorView(message: errorText ?? "群管理加载失败") {
                Task {
                    await load(force: true)
                    await loadRequests()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func manageScroll(_ detail: GroupDetailResponse) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Color.clear.frame(height: 12)

                if !pendingRequests.isEmpty {
                    OCCardBox {
                        HStack(spacing: 0) {
                            Text("入群申请")
                                .font(OCFont.semibold(15))
                                .foregroundColor(OCTheme.text)
                            Spacer(minLength: 0)
                            Text("\(pendingRequests.count) 条待处理")
                                .font(OCFont.regular(12))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)

                        ForEach(Array(pendingRequests.enumerated()), id: \.offset) { index, request in
                            if index > 0 {
                                OCRowDivider(inset: 0)
                            }
                            joinRequestRow(request)
                        }
                    }
                    .padding(.bottom, 12)
                }

                if !membersHidden {
                    OCCardBox {
                        OCManageRow(
                            icon: "person.2.fill",
                            title: "成员管理",
                            subtitle: "共 \(memberTotal) 位成员，可禁言、移出或设管理员"
                        ) {
                            memberRoute = true
                        }
                        .background(
                            NavigationLink(isActive: memberBinding) {
                                MemberManageView(groupId: groupId)
                            } label: { EmptyView() }
                            .hidden()
                        )

                        if isManager {
                            OCRowDivider(inset: 0)
                            OCManageRow(
                                icon: "hand.raised.fill",
                                title: "黑名单管理",
                                subtitle: "查看被拉黑并移出的成员，可移出黑名单"
                            ) {
                                blacklistTarget = true
                            }
                            .background(
                                NavigationLink(isActive: $blacklistTarget) {
                                    GroupBlacklistView(groupId: groupId)
                                } label: { EmptyView() }
                                .hidden()
                            )
                        }
                        if isOwner {
                            OCRowDivider(inset: 0)
                            OCManageRow(
                                icon: "arrow.left.arrow.right",
                                title: "转让群主",
                                subtitle: "选择一位群成员成为新群主"
                            ) {
                                showTransfer = true
                            }
                        }
                    }
                }

                OCSectionLabel(title: "群资料")
                OCCardBox {
                    OCManageRow(
                        icon: "megaphone.fill",
                        title: "群公告",
                        subtitle: GroupText.noticeSummary(
                            group.notice,
                            imageCount: (group.noticeImages ?? []).count
                        ),
                        action: { noticeTarget = true }
                    )
                    .background(
                        NavigationLink(isActive: $noticeTarget) {
                            GroupNoticeView(groupId: groupId)
                        } label: { EmptyView() }
                        .hidden()
                    )

                    OCRowDivider(inset: 0)
                    OCManageRow(
                        icon: "pencil",
                        title: "编辑群资料",
                        subtitle: "群头像、群名称、群简介与可被搜索状态",
                        action: { editTarget = true }
                    )
                    .background(
                        NavigationLink(isActive: $editTarget) {
                            GroupEditView(groupId: groupId)
                        } label: { EmptyView() }
                        .hidden()
                    )

                    if isManager {
                        OCRowDivider(inset: 0)
                        OCManageSwitchRow(
                            title: "全员禁言",
                            subtitle: "开启后仅群主和管理员可发言",
                            isOn: Binding(
                                get: { group.isAllMuted },
                                set: { value in setAllMuted(value) }
                            ),
                            enabled: !settingsBusy
                        )
                        OCRowDivider(inset: 0)
                        OCManageSwitchRow(
                            title: "成员信息可见",
                            subtitle: group.isMembersHidden
                                ? "群成员信息对普通成员隐藏"
                                : "所有成员可查看群成员列表",
                            isOn: Binding(
                                get: { !group.isMembersHidden },
                                set: { value in setMembersVisible(value) }
                            ),
                            enabled: !settingsBusy
                        )
                        if isOwner {
                            OCRowDivider(inset: 0)
                            OCManageSwitchRow(
                                title: "进群验证",
                                subtitle: group.joinApprovalRequired
                                    ? "进群需要群主或管理员审核"
                                    : "任何人都可以直接加入群聊",
                                isOn: Binding(
                                    get: { group.joinApprovalRequired },
                                    set: { value in setJoinApproval(value) }
                                ),
                                enabled: !settingsBusy
                            )
                        }
                    }
                }

                Color.clear.frame(height: 18)
                OCSectionLabel(title: "聊天设置")
                OCCardBox {
                    OCManageSwitchRow(
                        icon: "pin.fill",
                        title: "置顶聊天",
                        subtitle: (conversation?.isPinned ?? false)
                            ? "已置顶在会话列表顶部"
                            : "置顶后会话显示在列表顶部",
                        isOn: Binding(
                            get: { conversation?.isPinned ?? false },
                            set: { value in setPinned(value) }
                        ),
                        enabled: conversation != nil
                    )
                    OCRowDivider(inset: 0)
                    OCManageSwitchRow(
                        icon: "bell.slash.fill",
                        title: "消息免打扰",
                        subtitle: "开启后新消息不再提醒",
                        isOn: Binding(
                            get: { conversation?.isMuted ?? false },
                            set: { value in setMuted(value) }
                        ),
                        enabled: conversation != nil
                    )
                    OCRowDivider(inset: 0)
                    OCManageRow(
                        icon: "magnifyingglass",
                        title: "查找聊天记录",
                        subtitle: "只搜索当前群聊",
                        enabled: conversation != nil,
                        action: { searchTarget = true }
                    )
                    .background(
                        NavigationLink(isActive: $searchTarget) {
                            GroupChatSearchView(
                                groupId: groupId,
                                conversationId: conversation?.id ?? 0,
                                title: group.displayName
                            )
                        } label: { EmptyView() }
                        .hidden()
                    )
                    OCRowDivider(inset: 0)
                    OCManageRow(
                        icon: "trash",
                        title: "删除聊天记录",
                        subtitle: "仅从本机移除，群聊仍保留",
                        danger: true,
                        enabled: conversation != nil,
                        action: { showDeleteChatConfirm = true }
                    )
                }

                Button {
                    if isOwner {
                        showDisbandConfirm = true
                    } else {
                        showLeaveConfirm = true
                    }
                } label: {
                    Text(isOwner ? "解散群聊" : "退出群聊")
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.danger)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 18)

                Color.clear.frame(height: 26)
            }
            .padding(.horizontal, 14)
        }
        .refreshable {
            await load(force: true)
            await loadRequests()
        }
    }

    @State private var memberRoute = false
    @State private var blacklistTarget = false
    @State private var noticeTarget = false
    @State private var editTarget = false
    @State private var searchTarget = false

    private var memberBinding: Binding<Bool> {
        Binding(get: { memberRoute }, set: { memberRoute = $0 })
    }

    private func joinRequestRow(_ request: GroupJoinRequest) -> some View {
        let user = request.user ?? User()
        // Android `JoinRequestManageRow`：Row(16/9) → 36 头像(圆角 11) → 9 → 文本列 → 拒绝 + 同意。
        return HStack(spacing: 9) {
            OCAvatar(url: user.avatar, size: 36, corner: 11, name: user.displayName)
            VStack(alignment: .leading, spacing: 0) {
                Text(user.displayName)
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(request.message.isEmpty ? "申请加入群聊" : request.message)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            // Android `JoinRequestManageRow`：拒绝 + 6 + 同意。
            HStack(spacing: 6) {
                OCSmallActionButton(title: "拒绝", filled: false, enabled: handlingRequest == nil) {
                    handleJoinRequest(request, approve: false)
                }
                OCSmallActionButton(title: "同意", enabled: handlingRequest == nil) {
                    handleJoinRequest(request, approve: true)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    // MARK: 封禁态

    private func bannedContent(_ detail: GroupDetailResponse) -> some View {
        ScrollView {
            VStack(spacing: 0) {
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
                    Text(
                        (group.banReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "违反社区规范"
                            : (group.banReason ?? "")
                    )
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(6)
                    .padding(.top, 14)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.top, 18)

                if isOwner {
                    bannedButton(title: "解散群聊", color: OCTheme.danger) { showDisbandConfirm = true }
                        .padding(.top, 16)
                    bannedButton(
                        title: supportConnecting ? "正在连接…" : "联系在线客服",
                        color: OCTheme.orange,
                        enabled: !supportConnecting,
                        icon: "headphones"
                    ) { contactSupport() }
                    .padding(.top, 10)
                } else {
                    bannedButton(title: "退出群聊", color: OCTheme.danger) { showLeaveConfirm = true }
                        .padding(.top, 16)
                }
                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 14)
        }
    }

    private func bannedButton(
        title: String,
        color: Color,
        enabled: Bool = true,
        icon: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(OCFont.regular(18))
                        .foregroundColor(.white)
                }
                Text(title)
                    .font(OCFont.semibold(15))
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(enabled ? color : color.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: 业务

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            detail = try await GroupService.detail(groupId)
            errorText = nil
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }

    private func loadRequests() async {
        guard isManager, !banned else {
            joinRequests = []
            return
        }
        joinRequests = (try? await GroupService.joinRequests(groupId)) ?? []
    }

    private func updateFlag(_ key: String, value: Bool, onText: String, offText: String) {
        guard !settingsBusy else { return }
        settingsBusy = true
        Task {
            do {
                _ = try await GroupService.update(groupId, body: [key: value])
                await load(force: true)
                await app.refreshConversations()
                app.showToast(value ? onText : offText)
            } catch {
                await load(force: true)
                app.showToast(OCPageError.text(of: error))
            }
            settingsBusy = false
        }
    }

    private func setAllMuted(_ value: Bool) {
        updateFlag("allMuted", value: value, onText: "已开启全员禁言", offText: "已关闭全员禁言")
    }

    private func setMembersVisible(_ visible: Bool) {
        updateFlag(
            "hideMembers",
            value: !visible,
            onText: "群成员信息已对所有人可见",
            offText: "群成员信息已隐藏"
        )
    }

    private func setJoinApproval(_ value: Bool) {
        updateFlag("joinApproval", value: value, onText: "已开启进群验证", offText: "已关闭进群验证")
    }

    private func setPinned(_ value: Bool) {
        guard let conversation else { return }
        Task {
            await HomeConversationActions.setPinned(conversation.id, pinned: value)
            await app.refreshConversations()
            app.showToast(value ? "已置顶" : "已取消置顶")
        }
    }

    private func setMuted(_ value: Bool) {
        guard let conversation else { return }
        Task {
            await HomeConversationActions.setMuted(conversation.id, muted: value)
            await app.refreshConversations()
            app.showToast(value ? "已设为免打扰" : "已取消免打扰")
        }
    }

    private func handleJoinRequest(_ request: GroupJoinRequest, approve: Bool) {
        guard handlingRequest == nil else { return }
        handlingRequest = request.id
        Task {
            do {
                if approve {
                    try await GroupService.approveJoinRequest(groupId, requestId: request.id)
                } else {
                    try await GroupService.rejectJoinRequest(groupId, requestId: request.id)
                }
                joinRequests.removeAll { $0.id == request.id }
                await load(force: true)
                await app.refreshConversations()
                app.showToast(approve ? "已同意入群" : "已拒绝")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            handlingRequest = nil
        }
    }

    private func transferOwner(_ member: GroupMember) {
        Task {
            do {
                _ = try await GroupService.transferOwner(groupId, userId: member.user.id)
                await load(force: true)
                await app.refreshConversations()
                GroupEvents.changed(groupId)
                app.showToast("群主已转让给 \(member.displayName)")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func leaveGroup() {
        Task {
            do {
                try await GroupService.leave(groupId)
                finishExit(message: "已退出群聊")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func disbandGroup() {
        Task {
            do {
                try await GroupService.disband(groupId)
                finishExit(message: "群聊已解散")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func deleteChat() {
        guard let conversation else { return }
        // 必须同时调 DELETE /conversations/:id，否则刷新会话列表时群聊会重新出现。
        let id = conversation.id
        Task {
            await HomeConversationActions.delete(id)
            app.showToast("聊天记录已删除")
            dismiss()
        }
    }

    private func finishExit(message: String) {
        if let conversation {
            app.removeConversation(id: conversation.id)
        }
        GroupEvents.changed(groupId)
        GroupEvents.left(groupId)
        app.showToast(message)
        Task { await app.refreshConversations() }
        dismiss()
    }

    private func contactSupport() {
        guard !supportConnecting else { return }
        supportConnecting = true
        Task {
            supportConnecting = false
            app.showToast("请前往「我的 - 帮助与反馈」联系客服")
        }
    }
}

/// 转让群主弹窗：搜索成员 → 选定后在弹窗内二次确认。
struct OCTransferOwnerOverlay: View {
    let detail: GroupDetailResponse
    let meId: Int
    let onDismiss: () -> Void
    let onConfirm: (GroupMember) -> Void

    @State private var query = ""
    @State private var target: GroupMember?

    private var candidates: [GroupMember] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return detail.memberList.filter { member in
            member.user.id != meId && !member.isOwnerMember
        }
        .filter { member in
            key.isEmpty
                || member.displayName.localizedCaseInsensitiveContains(key)
                || (member.user.orangeNumber.isEmpty == false
                    && member.user.orangeNumber.localizedCaseInsensitiveContains(key))
        }
    }

    var body: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }
            OCDialogCard {
                Text("转让群主")
                    .font(OCFont.semibold(17))
                    .foregroundColor(OCTheme.text)
                TextField("搜索成员（昵称/群昵称/橘子号）", text: $query)
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                    .padding(.horizontal, 12)
                    .frame(height: 48)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(OCTheme.separator, lineWidth: 1)
                    )
                    .padding(.top, 12)

                if candidates.isEmpty {
                    Text("没有找到可转让的成员")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(candidates) { member in
                                Button {
                                    target = member
                                } label: {
                                    HStack(spacing: 9) {
                                        OCAvatar(
                                            url: member.user.avatar,
                                            size: 34,
                                            corner: 10,
                                            name: member.displayName
                                        )
                                        VStack(alignment: .leading, spacing: 0) {
                                            Text(member.displayName)
                                                .font(OCFont.regular(13))
                                                .foregroundColor(OCTheme.text)
                                                .lineLimit(1)
                                            Text(member.isAdminMember ? "管理员" : "成员")
                                                .font(OCFont.regular(10))
                                                .foregroundColor(
                                                    member.isAdminMember ? OCTheme.adminPurple : OCTheme.secondaryText
                                                )
                                        }
                                        Spacer(minLength: 8)
                                        Image(systemName: "chevron.right")
                                            .font(OCFont.regular(16))
                                            .foregroundColor(OCTheme.secondaryText)
                                    }
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 300)
                    .padding(.top, 8)
                }

                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    OCDialogActionButton(title: "取消", action: onDismiss)
                }
                .padding(.top, 16)
            }
            if let target {
                OCConfirmOverlay(
                    title: "转让群主",
                    message: "确定将群主转让给「\(target.displayName)」吗？转让后你将成为普通成员。",
                    confirmText: "确认转让",
                    danger: true,
                    onConfirm: { onConfirm(target) },
                    onDismiss: { self.target = nil }
                )
            }
        }
    }
}