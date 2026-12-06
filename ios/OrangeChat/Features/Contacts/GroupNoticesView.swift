import SwiftUI
import Foundation

/// 群聊通知分类：全部 / 待处理（未读通知或存在待审申请） / 已处理（已读通知）。
private enum GroupNoticeFilter: String, CaseIterable, Identifiable, Hashable {
    case all
    case pending
    case done

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .pending: return "待处理"
        case .done: return "已处理"
        }
    }
}

@MainActor
struct GroupNoticesView: View {
    @EnvironmentObject private var app: AppState

    /// 各群待审进群申请总数。没有全局接口，进页时对“自己是群主/管理员”的群并发统计一次。
    @State private var pendingJoinRequestCount = 0
    @State private var filter: GroupNoticeFilter = .all
    /// 首次进入本页时批量标记展示的群成员变动通知，之后页面内刷新不重复处理。
    @State private var didMarkRead = false

    /// 只保留群成员变动类通知（白名单与老数据兜底见 Notice.isGroupActionNotice）；
    /// 群公告通知不再展示。
    private var groupNotices: [Notice] {
        app.notices.filter { $0.isGroupActionNotice }
    }

    private var filteredNotices: [Notice] {
        switch filter {
        case .all:
            return groupNotices
        case .pending:
            return groupNotices.filter { !$0.isRead }
        case .done:
            return groupNotices.filter { $0.isRead }
        }
    }

    private var showsJoinRequestsEntry: Bool {
        filter != .done
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                filterPicker

                if showsJoinRequestsEntry {
                    entriesCard
                }

                if !filteredNotices.isEmpty {
                    noticesCard
                } else if filteredNotices.isEmpty, filter == .pending, pendingJoinRequestCount > 0 {
                    Text("有 \(pendingJoinRequestCount) 条进群申请待处理")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                } else if let error = app.noticesError, groupNotices.isEmpty {
                    OCErrorView(message: error) {
                        Task { await app.refreshNotices() }
                    }
                    .padding(.top, 30)
                } else {
                    OCEmptyState(
                        icon: "bell",
                        title: emptyTitle,
                        subtitle: emptySubtitle
                    )
                    .padding(.top, 30)
                }

                Spacer(minLength: 20)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 30)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("群聊通知")
        .ocHidesTabBar()
        .refreshable {
            await app.refreshNotices()
            await loadPendingJoinRequestCount()
        }
        .task {
            await app.refreshNotices()
            await loadPendingJoinRequestCount()
            markDisplayedReadIfNeeded()
        }
    }

    private var filterPicker: some View {
        Picker("", selection: $filter) {
            ForEach(GroupNoticeFilter.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }

    private var emptyTitle: String {
        switch filter {
        case .all: return "暂无群通知"
        case .pending: return "没有待处理通知"
        case .done: return "暂无已处理通知"
        }
    }

    private var emptySubtitle: String {
        switch filter {
        case .all: return "进群申请与成员变动会显示在这里"
        case .pending: return "新申请与未读的成员变动通知会显示在这里"
        case .done: return "已读的成员变动通知会显示在这里"
        }
    }

    /// 首次进入时标记当前展示的群通知；群公告不在 groupNotices 内，不会误标。
    private func markDisplayedReadIfNeeded() {
        guard !didMarkRead else { return }
        didMarkRead = true
        let unread = groupNotices.filter { !$0.isRead }
        app.markNoticesRead(unread)
    }

    /// 汇总“自己是群主/管理员”的群的待审申请数，供入口角标使用。
    private func loadPendingJoinRequestCount() async {
        let manageable = app.groupConversations.filter {
            guard let groupId = $0.groupId, groupId > 0 else { return false }
            // 复用 Conversation 自己的角色判断：myRole 缺失时用 groupOwnerId 兜底。
            return $0.groupCanManage(myId: app.me?.id ?? 0)
        }
        guard !manageable.isEmpty else {
            pendingJoinRequestCount = 0
            return
        }
        var total = 0
        await withTaskGroup(of: Int.self) { group in
            for conversation in manageable {
                guard let groupId = conversation.groupId else { continue }
                group.addTask {
                    do {
                        let response: GroupJoinRequestsResponse = try await APIClient.shared
                            .fetchGroupJoinRequests(groupId: groupId)
                        return response.requests.filter { $0.isPending }.count
                    } catch {
                        return 0
                    }
                }
            }
            for await count in group { total += count }
        }
        pendingJoinRequestCount = total
    }

    private var entriesCard: some View {
        OCSectionCard {
            NavigationLink(destination: GroupJoinRequestsHubView()) {
                entryRow(
                    icon: "person.badge.plus",
                    title: "进群申请",
                    subtitle: "查看并处理待审核的申请",
                    badge: pendingJoinRequestCount
                )
            }
            .buttonStyle(.plain)

        }
    }

    private var noticesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("群聊通知")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                if app.unreadGroupNoticeCount > 0 {
                    OCBadge(count: app.unreadGroupNoticeCount)
                }
                Spacer()
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(filteredNotices) { notice in
                    Button {
                        app.markNoticeRead(notice)
                    } label: {
                        groupNoticeRow(notice)
                    }
                    .buttonStyle(.plain)
                    if notice.id != filteredNotices.last?.id {
                        OCRowDivider(leading: 52)
                    }
                }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        }
    }

    private func groupNoticeRow(_ notice: Notice) -> some View {
        let conversation = groupConversation(for: notice)
        return HStack(alignment: .top, spacing: 10) {
            noticeAvatar(notice, conversation: conversation)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(groupTitleText(notice, conversation: conversation))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !notice.isRead {
                        OCDot()
                    }
                    Text(TimeText.feed(notice.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Text(notice.body)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let actor = notice.actor {
                    Text("处理人：\(actor.nickname)")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.85))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// 通知关联的群会话：用 refId 当作 groupId 在已加载会话里匹配；找不到时返回 nil。
    private func groupConversation(for notice: Notice) -> Conversation? {
        guard let refId = notice.refId, refId > 0 else { return nil }
        return app.groupConversations.first(where: { $0.groupId == refId })
    }

    /// 第一行展示群名；群已解散等 refId 缺失/会话找不到时退回通知标题。
    private func groupTitleText(_ notice: Notice, conversation: Conversation?) -> String {
        let title = (conversation?.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        let fallback = notice.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? "群聊通知" : fallback
    }

    @ViewBuilder
    private func noticeAvatar(_ notice: Notice, conversation: Conversation?) -> some View {
        if let actor = notice.actor {
            OCAvatar(
                url: actor.avatar,
                size: 32,
                corner: 16,
                name: actor.displayName,
                vipLevel: actor.effectiveVipLevel,
                pretty: actor.isPretty
            )
        } else if let conversation {
            OCAvatar(
                url: conversation.avatar,
                size: 32,
                corner: 16,
                name: conversation.title,
                isGroup: true,
                pretty: conversation.groupIsPretty
            )
        } else {
            ZStack {
                Circle()
                    .fill(OCTheme.primary.opacity(0.12))
                    .frame(width: 32, height: 32)
                Image(systemName: noticeIcon(notice))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }
        }
    }

    private func noticeIcon(_ notice: Notice) -> String {
        switch notice.actionKey {
        case "join_request": return "person.badge.plus"
        case "join_approved", "member_joined": return "checkmark.circle.fill"
        case "join_rejected", "member_removed": return "person.badge.minus"
        case "member_left": return "rectangle.portrait.and.arrow.right"
        case "admin_granted", "owner_transferred": return "crown.fill"
        case "admin_revoked": return "crown"
        case "group_disbanded": return "xmark.circle.fill"
        default: return "person.3.fill"
        }
    }

    private func entryRow(icon: String, title: String, subtitle: String, badge: Int) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(OCTheme.primary.opacity(0.12))
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer()
            if badge > 0 {
                OCBadge(count: badge)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 14)
        .frame(height: 62)
        .contentShape(Rectangle())
    }

}

@MainActor
struct GroupJoinRequestsHubView: View {
    @EnvironmentObject private var app: AppState

    private var groups: [Conversation] {
        app.groupConversations.filter { $0.groupCanManage(myId: app.me?.id ?? 0) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text("仅群主与管理员可处理进群申请")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)

                if groups.isEmpty {
                    OCEmptyState(
                        icon: "person.badge.plus",
                        title: "没有可管理的群聊",
                        subtitle: "你不是群主或管理员，无法处理进群申请"
                    )
                } else {
                    VStack(spacing: 0) {
                        ForEach(groups) { conversation in
                            if let groupId = conversation.groupId {
                                NavigationLink(
                                    destination: GroupJoinRequestsView(
                                        groupId: groupId,
                                        groupName: conversation.title
                                    )
                                ) {
                                    groupRow(conversation)
                                }
                                .buttonStyle(.plain)
                                if conversation.id != groups.last?.id {
                                    OCRowDivider(leading: 74)
                                }
                            }
                        }
                    }
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.bottom, 30)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("进群申请")
        .ocHidesTabBar()
        .task {
            await app.refreshConversations()
        }
    }

    private func groupRow(_ conversation: Conversation) -> some View {
        let pretty = conversation.groupIsPretty
        return HStack(spacing: 12) {
            OCAvatar(
                url: conversation.avatar,
                size: 44,
                corner: 12,
                name: conversation.title,
                isGroup: true,
                pretty: pretty
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(conversation.title)
                    .font(.system(size: 15, weight: .medium))
                    .ocGroupNameStyle(pretty: pretty)
                    .lineLimit(1)
                Text("查看待处理申请")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
