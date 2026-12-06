import SwiftUI
import Foundation
import UIKit

/// 群管理（全屏）：成员、群资料、公告、群主转让、聊天设置与退出/解散。
/// 群封禁时只保留封禁原因、联系客服与退出/解散出口。
@MainActor
struct GroupManageView: View {
    let groupId: Int
    var groupName: String = ""

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var acting = false

    @State private var localAllMuted: Bool?
    @State private var localMembersHidden: Bool?
    @State private var localJoinApproval: Bool?

    @State private var showLeaveConfirm = false
    @State private var showDisbandConfirm = false
    @State private var showDeleteChatConfirm = false
    @State private var showTransferPicker = false
    @State private var showUpgradeConfirm = false

    @State private var supportOpening = false
    @State private var supportConversation: Conversation?
    @State private var showSupportChat = false

    private var group: Group? { detail?.group }

    private var current: Conversation? {
        app.conversations.first(where: { $0.isGroup && $0.groupId == groupId })
    }

    private var titleText: String {
        let name = group?.name ?? groupName
        return name.isEmpty ? "群管理" : name
    }

    private var myRole: String? {
        if let role = detail?.myRole, !role.isEmpty { return role }
        return detail?.members.first(where: { $0.user.id == app.me?.id })?.role
    }

    private var isOwner: Bool {
        myRole == "owner" || group?.ownerId == app.me?.id
    }

    private var isManager: Bool {
        if isOwner { return true }
        if myRole == "admin" { return true }
        return detail?.members.first(where: { $0.user.id == app.me?.id })?.isAdminMember == true
    }

    private var allMuted: Bool { localAllMuted ?? group?.allMuted ?? false }

    private var membersHidden: Bool { localMembersHidden ?? detail?.isMembersHidden ?? false }

    /// 进群验证：true=需审核，false=可直接加入；缺字段默认需审核。
    private var joinApprovalRequired: Bool {
        localJoinApproval ?? group?.joinApprovalRequired ?? true
    }

    private var isBanned: Bool { group?.isBanned ?? false }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, detail == nil {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else if let detail {
                    if detail.group.isBanned {
                        bannedContent(detail.group)
                    } else {
                        membersSection(detail)
                        groupSettingsSection(detail)
                        chatSettingsSection
                        groupProfileSection(detail)
                        if isOwner {
                            ownerSection(detail)
                        }
                        dangerSection
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("群管理", subtitle: titleText)
        .ocHidesTabBar()
        .task {
            await load()
        }
        .onAppear {
            guard detail != nil else { return }
            Task { await load() }
        }
        .refreshable {
            await load()
        }
        .navigationDestination(isPresented: $showSupportChat) {
            if let supportConversation {
                ChatScreen(conversation: supportConversation)
            }
        }
        .fullScreenCover(isPresented: $showTransferPicker) {
            TransferOwnerPickView(
                groupName: titleText,
                members: (detail?.members ?? []).filter {
                    $0.user.id != app.me?.id && !$0.isOwnerMember
                }
            ) { member in
                showTransferPicker = false
                transferOwner(member)
            }
        }
        .alert("退出群聊", isPresented: $showLeaveConfirm) {
            Button("退出", role: .destructive) { leaveGroup() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后将不再接收该群聊的消息。")
        }
        .alert("解散群聊", isPresented: $showDisbandConfirm) {
            Button("解散", role: .destructive) { disbandGroup() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("解散后群聊与聊天记录将被删除，所有成员都无法继续聊天。")
        }
        .alert("删除聊天记录", isPresented: $showDeleteChatConfirm) {
            Button("删除", role: .destructive) { deleteChat() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后本机与云端的聊天记录都会被清空，且无法恢复。")
        }
        .alert("升级群聊", isPresented: $showUpgradeConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认升级") { upgradeGroup() }
        } message: {
            Text("升级后不可降级，确认提升群人数上限？")
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocJumpToChatMessage)) { notification in
            guard let id = notification.userInfo?["conversationId"] as? Int,
                  current?.id == id else { return }
            // 搜索页先自行退场，这里再退回聊天页定位消息。
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                dismiss()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupChanged)) { notification in
            if let group = notification.userInfo?["group"] as? Group, group.id == groupId {
                if var current = detail {
                    current.group = group
                    detail = current
                }
                localAllMuted = group.allMuted
                if let hidden = group.membersHidden {
                    localMembersHidden = hidden
                }
                if let joinApproval = group.joinApproval {
                    localJoinApproval = joinApproval
                }
            } else if let gid = notification.userInfo?["groupId"] as? Int, gid == groupId {
                Task { await load() }
            }
        }
    }

    // MARK: - 成员

    private func membersSection(_ detail: GroupDetailResponse) -> some View {
        OCSectionCard {
            NavigationLink {
                MemberManageView(groupId: groupId, groupName: detail.group.name, canManage: isManager)
            } label: {
                OCMenuRow(
                    icon: "person.3.fill",
                    title: "成员管理",
                    subtitle: membersHidden && !isManager ? "成员信息已隐藏" : "共 \(max(0, detail.group.memberCount ?? detail.members.count)) 人"
                )
            }
            .buttonStyle(.plain)

            if isManager {
                OCRowDivider(leading: 14)
                NavigationLink {
                    GroupJoinRequestsView(groupId: groupId, groupName: detail.group.name)
                } label: {
                    OCMenuRow(
                        icon: "person.badge.plus",
                        title: "入群申请",
                        subtitle: "查看并处理进群申请"
                    )
                }
                .buttonStyle(.plain)

                OCRowDivider(leading: 14)
                NavigationLink {
                    GroupBlacklistView(groupId: groupId)
                } label: {
                    OCMenuRow(
                        icon: "hand.raised.fill",
                        title: "黑名单管理",
                        subtitle: "查看被拉黑并移出群聊的成员"
                    )
                }
                .buttonStyle(.plain)

                OCRowDivider(leading: 14)
                toggleRow(
                    icon: "eye.fill",
                    title: "成员信息可见",
                    subtitle: membersHidden ? "已隐藏，普通成员无法查看成员列表" : "普通成员可查看群成员",
                    isOn: !membersHidden,
                    disabled: acting
                ) { value in
                    setHideMembers(!value)
                }

                OCRowDivider(leading: 14)
                toggleRow(
                    icon: "mic.slash.fill",
                    title: "全员禁言",
                    subtitle: allMuted ? "仅群主和管理员可发言" : "关闭后所有成员可发言",
                    isOn: allMuted,
                    disabled: acting,
                    tint: OCTheme.danger
                ) { value in
                    setAllMuted(value)
                }

                if isOwner {
                    OCRowDivider(leading: 14)
                    toggleRow(
                        icon: "checkmark.shield.fill",
                        title: "进群验证",
                        subtitle: joinApprovalRequired
                            ? "进群需要群主或管理员审核"
                            : "任何人都可以直接加入群聊",
                        isOn: joinApprovalRequired,
                        disabled: acting
                    ) { value in
                        setJoinApproval(value)
                    }
                }
            }
        }
    }

    // MARK: - 群设置 / 资料

    private func groupSettingsSection(_ detail: GroupDetailResponse) -> some View {
        OCSectionCard {
            NavigationLink {
                GroupNoticeView(groupId: groupId, groupName: detail.group.name, canManage: isManager)
            } label: {
                OCMenuRow(
                    icon: "megaphone.fill",
                    title: "群公告",
                    subtitle: detail.group.hasNoticeContent ? "查看或编辑群公告与图片" : "暂无群公告"
                )
            }
            .buttonStyle(.plain)

            if isManager {
                OCRowDivider(leading: 14)
                NavigationLink {
                    GroupProfileEditView(groupId: groupId)
                } label: {
                    OCMenuRow(
                        icon: "pencil",
                        title: "群名称 / 头像 / 简介",
                        subtitle: isOwner ? "编辑群资料与搜索设置" : "仅群主可编辑群资料"
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func groupProfileSection(_ detail: GroupDetailResponse) -> some View {
        SwiftUI.Group {
            if isOwner {
                GroupUpgradeCard(
                    group: detail.group,
                    upgradeInfo: detail.resolvedUpgradeInfo,
                    busy: acting,
                    onUpgrade: { showUpgradeConfirm = true }
                )
            }
        }
    }

    private func ownerSection(_ detail: GroupDetailResponse) -> some View {
        OCSectionCard {
            Button {
                showTransferPicker = true
            } label: {
                OCMenuRow(
                    icon: "crown.fill",
                    title: "转让群主",
                    subtitle: "选择成员接任群主，转让后你将成为普通成员"
                )
            }
            .buttonStyle(.plain)
            .disabled(acting || detail.members.count <= 1)
        }
    }

    // MARK: - 聊天设置

    private var chatSettingsSection: some View {
        OCSectionCard {
            NavigationLink {
                ChatSearchView(
                    conversationId: current?.id ?? 0,
                    groupId: groupId,
                    title: current?.title ?? titleText
                )
            } label: {
                OCMenuRow(icon: "magnifyingglass", title: "查找聊天记录", subtitle: "搜索本群聊天内容")
            }
            .buttonStyle(.plain)
            .disabled(current == nil)

            OCRowDivider(leading: 14)
            toggleRow(
                icon: "pin.fill",
                title: "置顶聊天",
                subtitle: nil,
                isOn: current?.isPinned ?? false,
                disabled: current == nil
            ) { _ in
                if let current {
                    Task { await app.togglePinned(current) }
                }
            }

            OCRowDivider(leading: 14)
            toggleRow(
                icon: "bell.slash.fill",
                title: "消息免打扰",
                subtitle: nil,
                isOn: current?.isMuted ?? false,
                disabled: current == nil
            ) { _ in
                if let current {
                    Task { await app.toggleMuted(current) }
                }
            }

            OCRowDivider(leading: 14)
            Button {
                showDeleteChatConfirm = true
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(OCTheme.danger.opacity(0.12))
                            .frame(width: 28, height: 28)
                        Image(systemName: "trash")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.danger)
                    }
                    Text("删除聊天记录")
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.danger)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(current == nil)
        }
    }

    private var dangerSection: some View {
        OCSectionCard {
            if isOwner {
                Button {
                    showDisbandConfirm = true
                } label: {
                    dangerRow(title: "解散群聊", icon: "xmark.circle.fill", color: OCTheme.danger)
                }
                .buttonStyle(.plain)
                .disabled(acting)
            } else {
                Button {
                    showLeaveConfirm = true
                } label: {
                    dangerRow(title: "退出群聊", icon: "rectangle.portrait.and.arrow.right", color: OCTheme.danger)
                }
                .buttonStyle(.plain)
                .disabled(acting)
            }
        }
    }

    private func dangerRow(title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(color)
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(color)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .contentShape(Rectangle())
    }

    private func toggleRow(
        icon: String,
        title: String,
        subtitle: String?,
        isOn: Bool,
        disabled: Bool,
        tint: Color = OCTheme.primary,
        onChange: @escaping (Bool) -> Void
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tint.opacity(0.12))
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            Toggle("", isOn: Binding(get: { isOn }, set: onChange))
                .labelsHidden()
                .tint(tint)
                .disabled(disabled)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: subtitle == nil ? 52 : 62)
    }

    // MARK: - 封禁

    private func bannedContent(_ group: Group) -> some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(OCTheme.danger)
                    Text("群聊已被封禁")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(OCTheme.danger)
                    Spacer(minLength: 0)
                }
                Text(group.banReasonText.isEmpty ? "违反平台规范" : group.banReasonText)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.dangerSoftFill)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            if isOwner {
                Button {
                    openSupport()
                } label: {
                    bannedButtonLabel(title: supportOpening ? "连接客服中…" : "联系在线客服", color: OCTheme.primary)
                }
                .buttonStyle(.plain)
                .disabled(supportOpening)

                Button {
                    showDisbandConfirm = true
                } label: {
                    bannedButtonLabel(title: "解散群聊", color: OCTheme.danger)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    showLeaveConfirm = true
                } label: {
                    bannedButtonLabel(title: "退出群聊", color: OCTheme.danger)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func bannedButtonLabel(title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(color)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func openSupport() {
        guard !supportOpening else { return }
        supportOpening = true
        Task {
            defer { supportOpening = false }
            do {
                supportConversation = try await app.openSupportConversation()
                showSupportChat = true
            } catch {
                app.showToast((error as? ApiError)?.message ?? "客服会话创建失败，请稍后重试")
            }
        }
    }

    // MARK: - 操作

    private func setAllMuted(_ value: Bool) {
        guard !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let response = try await APIClient.shared.updateGroup(groupId: groupId, allMuted: value)
                localAllMuted = response.group.allMuted ?? value
                if var current = detail {
                    current.group = response.group
                    detail = current
                }
                if var conversation = app.conversations.first(where: { $0.isGroup && $0.groupId == groupId }) {
                    conversation.allMuted = response.group.allMuted
                    app.upsertConversation(conversation)
                }
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["group": response.group]
                )
                app.showToast(value ? "已开启全员禁言" : "已关闭全员禁言")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "设置失败")
            }
        }
    }

    /// 进群验证开关：乐观更新，失败时回滚到切换前的值。
    private func setJoinApproval(_ required: Bool) {
        guard isOwner, !acting else { return }
        let previous = joinApprovalRequired
        guard previous != required else { return }
        localJoinApproval = required
        acting = true
        Task {
            defer { acting = false }
            do {
                let response = try await APIClient.shared.updateGroup(
                    groupId: groupId,
                    joinApproval: required
                )
                localJoinApproval = response.group.joinApproval ?? required
                if var current = detail {
                    current.group = response.group
                    detail = current
                }
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["group": response.group]
                )
                app.showToast(required ? "已开启进群验证" : "已关闭进群验证，可直接加入")
            } catch {
                localJoinApproval = previous
                app.showToast((error as? ApiError)?.message ?? "设置失败")
            }
        }
    }

    private func setHideMembers(_ hide: Bool) {
        guard isManager, !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let response = try await APIClient.shared.updateGroup(groupId: groupId, hideMembers: hide)
                localMembersHidden = hide
                if var current = detail {
                    current.group = response.group
                    current.membersHidden = hide
                    detail = current
                }
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["group": response.group]
                )
                app.showToast(hide ? "已隐藏群成员信息" : "群成员信息已可见")
                if !hide {
                    await load()
                }
            } catch {
                app.showToast((error as? ApiError)?.message ?? "设置失败")
            }
        }
    }

    private func upgradeGroup() {
        guard isOwner, !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let response = try await APIClient.shared.upgradeGroup(groupId: groupId)
                if var current = detail {
                    current.group = response.group
                    detail = current
                }
                await app.refreshConversations()
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["group": response.group]
                )
                app.showToast("群聊已升级为\(response.group.groupTypeName)")
                await load()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "升级失败")
            }
        }
    }

    private func transferOwner(_ member: GroupMember) {
        guard isOwner, !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let _: EmptyResponse = try await APIClient.shared.transferGroupOwner(
                    groupId: groupId,
                    userId: member.user.id
                )
                app.showToast("已转让群主给\(member.displayName)")
                await load()
                await app.refreshConversations()
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["groupId": groupId]
                )
            } catch {
                app.showToast((error as? ApiError)?.message ?? "转让失败")
            }
        }
    }

    private func deleteChat() {
        guard let current else { return }
        Task {
            if await app.deleteConversation(current.id) {
                NotificationCenter.default.post(
                    name: .ocConversationRemoved,
                    object: nil,
                    userInfo: ["conversationId": current.id]
                )
                dismiss()
            }
        }
    }

    private func leaveGroup() {
        guard !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            do {
                let _: EmptyResponse = try await APIClient.shared.post("/groups/\(groupId)/leave")
                if let current {
                    app.removeConversationLocally(current.id, notify: true)
                }
                app.showToast("已退出群聊")
                dismiss()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "退出失败")
            }
        }
    }

    private func disbandGroup() {
        guard !acting else { return }
        acting = true
        Task {
            defer { acting = false }
            if await app.disbandGroup(groupId, conversationId: current?.id) {
                dismiss()
            }
        }
    }

    private func load() async {
        if detail == nil { loading = true }
        errorText = nil
        do {
            let response = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
            detail = response
            localAllMuted = response.group.allMuted
            localMembersHidden = response.isMembersHidden
            localJoinApproval = response.group.joinApproval
        } catch let error as ApiError {
            if detail == nil { errorText = error.message }
        } catch {
            if detail == nil { errorText = "网络异常，请稍后重试" }
        }
        loading = false
    }
}

/// 转让群主（全屏）：搜索并选择接任成员。
@MainActor
private struct TransferOwnerPickView: View {
    let groupName: String
    let members: [GroupMember]
    let onPick: (GroupMember) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var pending: GroupMember?
    @State private var showConfirm = false

    private var filtered: [GroupMember] {
        let ordered = members.sorted { lhs, rhs in
            if lhs.isAdminMember != rhs.isAdminMember { return lhs.isAdminMember }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return ordered }
        return ordered.filter {
            $0.displayName.localizedCaseInsensitiveContains(keyword)
                || $0.user.displayName.localizedCaseInsensitiveContains(keyword)
                || $0.user.orangeNumber.localizedCaseInsensitiveContains(keyword)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                    TextField("搜索成员昵称 / 群昵称 / 橘子号", text: $query)
                        .font(.system(size: 13))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        if filtered.isEmpty {
                            Text("没有匹配的成员")
                                .font(.system(size: 13))
                                .foregroundColor(OCTheme.secondaryText)
                                .padding(.top, 40)
                        }
                        ForEach(filtered) { member in
                            Button {
                                pending = member
                                showConfirm = true
                            } label: {
                                HStack(spacing: 12) {
                                    OCAvatar(
                                        url: member.user.avatar,
                                        size: 42,
                                        corner: 11,
                                        name: member.displayName,
                                        vipLevel: member.user.effectiveVipLevel,
                                        pretty: member.user.isPretty
                                    )
                                    OCUserNameLine(
                                        name: member.displayName,
                                        vipLevel: member.user.effectiveVipLevel,
                                        pretty: member.user.isPretty,
                                        prettyNumber: "",
                                        badgeHeight: 13
                                    )
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(OCTheme.secondaryText.opacity(0.55))
                                }
                                .padding(.horizontal, 16)
                                .frame(height: 62)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            OCRowDivider(leading: 70)
                        }
                    }
                }
            }
            .background(OCTheme.background.ignoresSafeArea())
            .navigationTitle("转让群主")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .alert("转让群主", isPresented: $showConfirm, presenting: pending) { member in
                Button("确认转让", role: .destructive) {
                    dismiss()
                    onPick(member)
                }
                Button("取消", role: .cancel) {}
            } message: { member in
                Text("确定将「\(groupName)」的群主转让给「\(member.displayName)」吗？转让后你将成为普通成员。")
            }
        }
    }
}
