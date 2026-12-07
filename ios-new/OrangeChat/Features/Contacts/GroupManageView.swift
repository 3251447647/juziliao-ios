import SwiftUI

/// 群管理：入群申请、成员管理、黑名单、转让群主、全员禁言、进群验证、群公告与退出/解散。
struct GroupManageView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var joinRequests: [GroupJoinRequest] = []
    @State private var settingsBusy = false
    @State private var showTransfer = false
    @State private var showLeaveConfirm = false
    @State private var showDisbandConfirm = false

    private var meId: Int { app.me?.id ?? 0 }
    private var group: Group { detail?.group ?? Group() }
    private var members: [GroupMember] { detail?.memberList ?? [] }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var pendingRequests: Int { joinRequests.filter { $0.isPending }.count }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle(isManager ? "群管理" : "群设置")
            .navigationBarTitleDisplayMode(.inline)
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
            .sheet(isPresented: $showTransfer) {
                TransferOwnerSheet(
                    groupId: groupId,
                    members: members,
                    meId: meId,
                    currentOwnerId: group.ownerId ?? 0
                ) {
                    Task {
                        await load(force: true)
                        GroupEvents.changed(groupId)
                    }
                }
            }
            .confirmationDialog(
                "退出群聊",
                isPresented: $showLeaveConfirm,
                titleVisibility: .visible
            ) {
                Button("退出群聊", role: .destructive) { leaveGroup() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("退出后将不再接收该群消息，聊天记录仍保留在本机。")
            }
            .confirmationDialog(
                "解散群聊",
                isPresented: $showDisbandConfirm,
                titleVisibility: .visible
            ) {
                Button("解散群聊", role: .destructive) { disbandGroup() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("解散后群聊将被删除，所有成员将被移出，且无法恢复。")
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView(text: "正在加载群管理…")
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群管理加载失败") {
                Task {
                    await load(force: true)
                    await loadRequests()
                }
            }
        } else {
            manageList
        }
    }

    private var manageList: some View {
        List {
            if isManager {
                Section {
                    NavigationLink {
                        GroupJoinRequestsView(groupId: groupId)
                    } label: {
                        OCIconRow(
                            icon: "person.crop.circle.badge.checkmark",
                            title: "入群申请",
                            subtitle: pendingRequests > 0
                                ? "\(pendingRequests) 条待处理"
                                : "暂无待处理申请"
                        ) {
                            OCBadge(count: pendingRequests)
                        }
                    }
                    .listRowInsets(EdgeInsets())

                    NavigationLink {
                        MemberManageView(groupId: groupId)
                    } label: {
                        OCIconRow(
                            icon: "person.3.fill",
                            title: "成员管理",
                            subtitle: "共 \(group.memberCount ?? members.count) 位成员"
                        )
                    }
                    .listRowInsets(EdgeInsets())

                    NavigationLink {
                        GroupBlacklistView(groupId: groupId)
                    } label: {
                        OCIconRow(
                            icon: "hand.raised.fill",
                            title: "黑名单管理",
                            subtitle: "查看被拉黑并移出的成员"
                        )
                    }
                    .listRowInsets(EdgeInsets())

                    if isOwner {
                        Button {
                            showTransfer = true
                        } label: {
                            OCIconRow(
                                icon: "arrow.left.arrow.right",
                                title: "转让群主",
                                subtitle: "选择一位群成员成为新群主"
                            )
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                    }
                } header: {
                    Text("管理")
                }
            } else if !membersHidden {
                Section {
                    NavigationLink {
                        MemberManageView(groupId: groupId)
                    } label: {
                        OCIconRow(
                            icon: "person.3.fill",
                            title: "群成员",
                            subtitle: "共 \(group.memberCount ?? members.count) 位成员"
                        )
                    }
                    .listRowInsets(EdgeInsets())
                }
            }

            Section {
                NavigationLink {
                    GroupNoticeView(groupId: groupId)
                } label: {
                    OCIconRow(
                        icon: "megaphone.fill",
                        tint: OCTheme.groupPretty,
                        title: "群公告",
                        subtitle: GroupText.noticeSummary(
                            group.notice,
                            imageCount: group.noticeImages?.count ?? 0
                        )
                    )
                }
                .listRowInsets(EdgeInsets())

                if isOwner {
                    NavigationLink {
                        GroupEditView(groupId: groupId)
                    } label: {
                        OCIconRow(
                            icon: "pencil",
                            title: "编辑群资料",
                            subtitle: "群头像、名称、简介与搜索开关"
                        )
                    }
                    .listRowInsets(EdgeInsets())
                }

                NavigationLink {
                    InviteMembersView(groupId: groupId)
                } label: {
                    OCIconRow(
                        icon: "person.badge.plus",
                        title: "邀请好友入群",
                        subtitle: "只能邀请自己的好友"
                    )
                }
                .listRowInsets(EdgeInsets())

                NavigationLink {
                    GroupQrView(groupId: groupId)
                } label: {
                    OCIconRow(
                        icon: "qrcode",
                        title: "群二维码",
                        subtitle: "扫码申请加入群聊"
                    )
                }
                .listRowInsets(EdgeInsets())
            } header: {
                Text("群资料")
            }

            if isManager {
                Section {
                    settingToggle(
                        icon: "speaker.slash.fill",
                        title: "全员禁言",
                        subtitle: "开启后仅群主和管理员可发言",
                        isOn: Binding(
                            get: { group.isAllMuted },
                            set: { setFlag("allMuted", value: $0, onText: "已开启全员禁言", offText: "已关闭全员禁言") }
                        )
                    )
                    settingToggle(
                        icon: "eye.fill",
                        title: "成员信息可见",
                        subtitle: group.isMembersHidden
                            ? "群成员信息对普通成员隐藏"
                            : "所有成员可查看群成员列表",
                        isOn: Binding(
                            get: { !group.isMembersHidden },
                            set: { setFlag("hideMembers", value: !$0, onText: "群成员信息已隐藏", offText: "群成员信息已对所有人可见") }
                        )
                    )
                    if isOwner {
                        settingToggle(
                            icon: "person.badge.shield.checkmark.fill",
                            title: "进群验证",
                            subtitle: group.joinApprovalRequired
                                ? "进群需要群主或管理员审核"
                                : "任何人都可以直接加入群聊",
                            isOn: Binding(
                                get: { group.joinApprovalRequired },
                                set: { setFlag("joinApproval", value: $0, onText: "已开启进群验证", offText: "已关闭进群验证") }
                            )
                        )
                    }
                } header: {
                    Text("群设置")
                }
            }

            Section {
                Button {
                    if isOwner {
                        showDisbandConfirm = true
                    } else {
                        showLeaveConfirm = true
                    }
                } label: {
                    Text(isOwner ? "解散群聊" : "退出群聊")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable {
            await load(force: true)
            await loadRequests()
        }
    }

    private var membersHidden: Bool {
        (detail?.membersHidden ?? false) && !isManager
    }

    private func settingToggle(
        icon: String,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        OCSettingRow(icon: icon, title: title, subtitle: subtitle) {
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(OCTheme.primary)
                .disabled(settingsBusy)
        }
        .listRowInsets(EdgeInsets())
    }

    private func setFlag(_ key: String, value: Bool, onText: String, offText: String) {
        guard !settingsBusy else { return }
        settingsBusy = true
        Task {
            do {
                _ = try await GroupService.update(groupId, body: [key: value])
                await load(force: true)
                GroupEvents.changed(groupId)
                await app.refreshConversations()
                app.showToast(value ? onText : offText)
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            settingsBusy = false
        }
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            let value = try await GroupService.detail(groupId)
            detail = value
            errorText = nil
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }

    private func loadRequests() async {
        guard isManager else {
            joinRequests = []
            return
        }
        do {
            joinRequests = try await GroupService.joinRequests(groupId)
        } catch {
            // 申请列表失败不阻塞群管理其它入口。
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

    private func finishExit(message: String) {
        if let conversation = app.conversations.first(where: { $0.groupId == groupId }) {
            app.removeConversation(id: conversation.id)
        }
        GroupEvents.changed(groupId)
        GroupEvents.left(groupId)
        app.showToast(message)
        Task { await app.refreshConversations() }
        dismiss()
    }
}

/// 转让群主：选择成员后二次确认。sheet 内使用纯 SwiftUI 布局，不再嵌套导航容器。
private struct TransferOwnerSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int
    let members: [GroupMember]
    let meId: Int
    let currentOwnerId: Int
    let onTransferred: () -> Void

    @State private var target: GroupMember?
    @State private var busyId: Int?

    private var candidates: [GroupMember] {
        members.filter { member in
            member.user.id != meId
                && member.user.id != currentOwnerId
                && !member.isOwnerMember
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if candidates.isEmpty {
                OCEmptyState(
                    icon: "person.crop.circle.badge.exclamationmark",
                    title: "暂无可转让的成员",
                    subtitle: "群内只有你一位成员时无法转让群主"
                )
                Spacer(minLength: 0)
            } else {
                memberList
            }
        }
        .background(OCTheme.background)
        .presentationDetents([.medium, .large])
        .confirmationDialog(
            "确认转让群主",
            isPresented: Binding(
                get: { target != nil },
                set: { if !$0 { target = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("转让群主", role: .destructive) {
                if let target { transfer(target) }
            }
            Button("取消", role: .cancel) { target = nil }
        } message: {
            Text("转让后你将变为普通成员，由 \(target?.displayName ?? "该成员") 管理群聊。")
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                Text("转让群主")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                Button("取消") { dismiss() }
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Text("选择一个成员成为新群主，此操作不可撤销。")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private var memberList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(candidates) { member in
                    Button {
                        target = member
                    } label: {
                        HStack(spacing: 12) {
                            OCAvatar(
                                url: member.user.avatar,
                                size: 42,
                                name: member.displayName,
                                vipLevel: member.user.effectiveVipLevel,
                                pretty: member.user.isPretty
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.displayName)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                if !member.user.orangeNumber.isEmpty {
                                    Text("橘子号 \(member.user.orangeNumber)")
                                        .font(.system(size: 11))
                                        .foregroundColor(OCTheme.secondaryText)
                                }
                            }
                            Spacer(minLength: 8)
                            if busyId == member.user.id {
                                ProgressView().scaleEffect(0.8)
                            } else if member.isAdminMember {
                                GroupRoleTag(title: "管理员", color: OCTheme.groupPretty)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 60)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busyId != nil)
                    OCDivider()
                }
            }
        }
    }

    private func transfer(_ member: GroupMember) {
        guard busyId == nil else { return }
        busyId = member.user.id
        Task {
            do {
                _ = try await GroupService.transferOwner(groupId, userId: member.user.id)
                app.showToast("群主已转让给 \(member.displayName)")
                onTransferred()
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busyId = nil
            target = nil
        }
    }
}
