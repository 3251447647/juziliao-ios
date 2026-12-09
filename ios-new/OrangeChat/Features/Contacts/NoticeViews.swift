import SwiftUI

/// 群通知：进群申请（同意 / 拒绝）+ 群成员变动 / 上下管理员 / 被移出群等通知。
/// 对齐 Android `GroupNoticesScreen.kt`：顶部筛选胶囊（全部 / 待处理 / 已处理），
/// 「进群申请」分组卡片可当场处理，下面按时间倒序展示群通知，点击跳到群资料。
struct GroupNoticesView: View {
    @EnvironmentObject private var app: AppState

    @State private var notices: [Notice] = []
    @State private var managedRequests: [ManagedGroupRequests] = []
    @State private var invitations: [GroupInvitation] = []
    @State private var busyInvitationId: Int?
    @State private var loading = true
    @State private var errorText: String?
    @State private var busyRequestId: Int?
    @State private var filter: Filter = .all
    @State private var autoMarked = false

    private enum Filter: String, CaseIterable {
        case all = "全部"
        case pending = "待处理"
        case handled = "已处理"
    }

    private struct ManagedGroupRequests: Identifiable {
        let groupId: Int
        let groupName: String
        let requests: [GroupJoinRequest]
        var id: Int { groupId }
    }

    private var pendingRequestCount: Int {
        managedRequests.reduce(0) { $0 + $1.requests.count }
    }

    private var unreadCount: Int {
        notices.filter { !$0.isRead }.count
    }

    private var visibleRequests: [ManagedGroupRequests] {
        filter == .handled ? [] : managedRequests
    }

    private var visibleNotices: [Notice] {
        switch filter {
        case .all: return notices
        case .pending: return notices.filter { !$0.isRead }
        case .handled: return notices.filter { $0.isRead }
        }
    }

    private var visibleInvitations: [GroupInvitation] {
        filter == .handled ? [] : invitations
    }

    private var isEmpty: Bool {
        visibleRequests.isEmpty && visibleNotices.isEmpty && visibleInvitations.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(OCTheme.background)
        .navigationTitle("群聊通知")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await load(showError: true) }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { _ in
            Task { await load(showError: false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocNoticesChanged)) { _ in
            guard !loading else { return }
            notices = NoticeRouting.notices(app.notices, in: .group)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases, id: \.rawValue) { item in
                    OCNoticeFilterChip(
                        title: item.rawValue,
                        count: item == .pending ? unreadCount + pendingRequestCount : 0,
                        selected: filter == item
                    ) {
                        filter = item
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading && notices.isEmpty && managedRequests.isEmpty {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText, notices.isEmpty && managedRequests.isEmpty {
            OCErrorView(message: errorText) {
                Task {
                    loading = true
                    await load(showError: true)
                    loading = false
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if !visibleInvitations.isEmpty {
                        OCSectionLabel(title: "群邀请", leading: 6)
                        ForEach(visibleInvitations) { invitation in
                            OCGroupInvitationCard(
                                invitation: invitation,
                                busy: busyInvitationId != nil,
                                onAccept: { handleInvitation(invitation, accept: true) },
                                onReject: { handleInvitation(invitation, accept: false) }
                            )
                        }
                    }
                    if !visibleRequests.isEmpty {
                        OCSectionLabel(title: "进群申请", leading: 6)
                        ForEach(visibleRequests) { item in
                            OCGroupJoinRequestCard(
                                groupName: item.groupName,
                                requests: item.requests,
                                busyRequestId: busyRequestId,
                                onApprove: { handle(item.groupId, request: $0, approve: true) },
                                onReject: { handle(item.groupId, request: $0, approve: false) }
                            )
                        }
                    }
                    if !visibleNotices.isEmpty {
                        OCSectionLabel(title: "群聊通知", leading: 6)
                        ForEach(visibleNotices) { notice in
                            if isMemberScoped(notice) {
                                NavigationLink {
                                    GroupProfileView(groupId: notice.refId ?? 0)
                                } label: {
                                    OCGroupNoticeRow(
                                        notice: notice,
                                        groupTitle: groupTitle(for: notice),
                                        groupAvatar: groupAvatar(for: notice)
                                    )
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(TapGesture().onEnded {
                                    markRead(notice)
                                })
                                .disabled((notice.refId ?? 0) <= 0)
                            } else {
                                // 被移出群聊 / 申请被拒后已不是群成员，进群资料页会 403。
                                Button {
                                    markRead(notice)
                                } label: {
                                    OCGroupNoticeRow(
                                        notice: notice,
                                        groupTitle: groupTitle(for: notice),
                                        groupAvatar: groupAvatar(for: notice)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if isEmpty {
                        OCContactsEmpty(
                            icon: "bell.slash",
                            title: emptyText,
                            hint: "群邀请、成员变动、管理员调整会显示在这里"
                        )
                        .frame(maxWidth: .infinity, minHeight: 320, alignment: .center)
                    }
                    Color.clear.frame(height: 16)
                }
            }
            .refreshable { await load(showError: true) }
        }
    }

    private var emptyText: String {
        switch filter {
        case .all: return "暂无群聊通知"
        case .pending: return "没有待处理的通知"
        case .handled: return "没有已处理的通知"
        }
    }

    /// 非成员通知（被移出群聊 / 申请被拒）不能进群成员详情页，否则服务端返回 403。
    private func isMemberScoped(_ notice: Notice) -> Bool {
        let action = NoticeRouting.normalizedAction(notice)
        return action != "member_removed" && action != "join_rejected"
    }

    private func groupTitle(for notice: Notice) -> String {
        guard let groupId = notice.refId else { return "" }
        return app.conversations.first { $0.isGroup && $0.groupId == groupId }?.displayTitle ?? ""
    }

    private func groupAvatar(for notice: Notice) -> String {
        guard let groupId = notice.refId else { return "" }
        return app.conversations.first { $0.isGroup && $0.groupId == groupId }?.avatar ?? ""
    }

    private func markRead(_ notice: Notice) {
        guard !notice.isRead else { return }
        app.markNoticeRead(notice)
        if let index = notices.firstIndex(where: { $0.id == notice.id }) {
            notices[index].read = true
        }
    }

    private func handle(_ groupId: Int, request: GroupJoinRequest, approve: Bool) {
        guard busyRequestId == nil else { return }
        busyRequestId = request.id
        Task {
            do {
                if approve {
                    try await GroupService.approveJoinRequest(groupId, requestId: request.id)
                    await app.refreshConversations()
                } else {
                    try await GroupService.rejectJoinRequest(groupId, requestId: request.id)
                }
                managedRequests = managedRequests.compactMap { item in
                    guard item.groupId == groupId else { return item }
                    let rest = item.requests.filter { $0.id != request.id }
                    return rest.isEmpty ? nil : ManagedGroupRequests(
                        groupId: item.groupId,
                        groupName: item.groupName,
                        requests: rest
                    )
                }
                app.showToast(approve ? "已同意入群" : "已拒绝")
                await app.refreshNoticeBadges()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busyRequestId = nil
        }
    }

    private func handleInvitation(_ invitation: GroupInvitation, accept: Bool) {
        guard busyInvitationId == nil else { return }
        busyInvitationId = invitation.id
        Task {
            do {
                if accept {
                    try await GroupService.acceptGroupInvitation(invitation.id)
                    await app.refreshConversations()
                } else {
                    try await GroupService.rejectGroupInvitation(invitation.id)
                }
                invitations.removeAll { $0.id == invitation.id }
                app.showToast(accept ? "已加入群聊" : "已拒绝邀请")
                GroupEvents.changed(invitation.group.id)
                // 服务端把待处理群邀请计入群通知角标，处理后必须重拉，否则红点不消。
                await app.refreshNoticeBadges()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busyInvitationId = nil
        }
    }

    private func load(showError: Bool) async {
        if notices.isEmpty && managedRequests.isEmpty { loading = true }
        await app.refreshNotices(scope: .group)
        notices = NoticeRouting.notices(app.notices, in: .group)
        managedRequests = await loadManagedRequests()
        invitations = (try? await GroupService.groupInvitations()) ?? []
        if let message = app.noticesError, notices.isEmpty, managedRequests.isEmpty, showError {
            errorText = message
        } else {
            errorText = nil
        }
        if !autoMarked {
            autoMarked = true
            let unread = notices.filter { !$0.isRead }
            if !unread.isEmpty {
                notices = notices.map { notice in
                    var copy = notice
                    copy.read = true
                    return copy
                }
                app.markNoticesRead(unread, category: .group)
            }
        }
        loading = false
    }

    private func loadManagedRequests() async -> [ManagedGroupRequests] {
        let groups = app.conversations.filter {
            $0.isGroup && ($0.groupId ?? 0) > 0 && $0.isManager
        }
        guard !groups.isEmpty else { return [] }
        var result: [ManagedGroupRequests] = []
        for group in groups {
            guard let groupId = group.groupId else { continue }
            let requests = (try? await GroupService.joinRequests(groupId)) ?? []
            let pending = requests.filter { $0.isPending }
            if !pending.isEmpty {
                result.append(
                    ManagedGroupRequests(
                        groupId: groupId,
                        groupName: group.displayTitle,
                        requests: pending
                    )
                )
            }
        }
        return result
    }
}

/// 系统通知：后台公告、金币 / 会员 / 审核结果等「其他关于 APP 的通知」。
/// 对齐 Android `NotificationsScreen.kt`：进入自动已读、点开弹正文、支持全部已读。
struct SystemNoticesView: View {
    @EnvironmentObject private var app: AppState

    @State private var notices: [Notice] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var dialog: Notice?
    @State private var autoMarked = false

    private var unreadCount: Int {
        notices.filter { !$0.isRead }.count
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(OCTheme.background)
            .navigationTitle("系统通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if unreadCount > 0 {
                        Button("全部已读") {
                            markAllRead()
                        }
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.orange)
                    }
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .task { await load(showError: true) }
            .onReceive(NotificationCenter.default.publisher(for: .ocNoticesChanged)) { _ in
                guard !loading else { return }
                notices = NoticeRouting.notices(app.notices, in: .system)
            }
            .overlay {
                if let dialog {
                    ZStack {
                        OCTheme.dialogScrim
                            .ignoresSafeArea()
                            .onTapGesture { self.dialog = nil }
                        OCDialogCard {
                            Text(dialog.title.isEmpty ? "系统通知" : dialog.title)
                                .font(OCFont.bold(18))
                                .foregroundColor(OCTheme.text)
                            ScrollView {
                                Text(dialog.body)
                                    .font(OCFont.regular(14))
                                    .foregroundColor(OCTheme.creamMuted)
                                    .lineSpacing(7)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 320)
                            .padding(.top, 8)
                            HStack {
                                Spacer(minLength: 0)
                                OCDialogActionButton(title: "知道了", primary: true) {
                                    self.dialog = nil
                                }
                            }
                            .padding(.top, 20)
                        }
                    }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && notices.isEmpty {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText, notices.isEmpty {
            OCErrorView(message: errorText) {
                Task {
                    loading = true
                    await load(showError: true)
                    loading = false
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if notices.isEmpty {
            OCContactsEmpty(
                icon: "bell.slash",
                title: "暂无系统通知",
                hint: "系统消息与金币变动通知会出现在这里"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 8)
                    ForEach(notices) { notice in
                        OCNoticeRow(notice: notice) {
                            open(notice)
                        }
                    }
                    Color.clear.frame(height: 12)
                }
            }
            .refreshable { await load(showError: true) }
        }
    }

    private func open(_ notice: Notice) {
        if !notice.isRead {
            app.markNoticeRead(notice)
            if let index = notices.firstIndex(where: { $0.id == notice.id }) {
                notices[index].read = true
            }
        }
        dialog = notice
    }

    private func markAllRead() {
        let unread = notices.filter { !$0.isRead }
        guard !unread.isEmpty else { return }
        notices = notices.map { notice in
            var copy = notice
            copy.read = true
            return copy
        }
        app.markNoticesRead(unread, category: .system)
    }

    private func load(showError: Bool) async {
        if notices.isEmpty { loading = true }
        await app.refreshNotices(scope: .system)
        notices = NoticeRouting.notices(app.notices, in: .system)
        if app.noticesError != nil, notices.isEmpty, showError {
            errorText = app.noticesError
        } else {
            errorText = nil
        }
        if !autoMarked {
            autoMarked = true
            let unread = notices.filter { !$0.isRead }
            if !unread.isEmpty {
                notices = notices.map { notice in
                    var copy = notice
                    copy.read = true
                    return copy
                }
                app.markNoticesRead(unread, category: .system)
            }
        }
        loading = false
    }
}
