import SwiftUI
import Foundation

enum NoticeScope {
    case all
    case system
    case group

    func matches(_ notice: Notice) -> Bool {
        switch self {
        case .all:
            return true
        case .system:
            return notice.type == "system"
        case .group:
            return notice.type.hasPrefix("group")
        }
    }

    var navigationTitle: String {
        switch self {
        case .all: return "通知"
        case .system: return "系统通知"
        case .group: return "群聊通知"
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: return "暂无通知"
        case .system: return "暂无系统通知"
        case .group: return "暂无群聊通知"
        }
    }

    var emptySubtitle: String {
        switch self {
        case .all: return "好友申请、群聊通知会显示在这里"
        case .system: return "金币变动、赠送与平台消息会显示在这里"
        case .group: return "群邀请、群公告与成员变动会显示在这里"
        }
    }
}

@MainActor
struct NoticesView: View {
    var scope: NoticeScope = .all

    @EnvironmentObject private var app: AppState

    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = true
    @State private var detailNotice: Notice?
    /// 首次进入系统通知页时批量标记已展示的未读；页面内刷新不重复处理。
    @State private var didMarkRead = false

    private var visibleNotices: [Notice] {
        app.notices.filter { scope.matches($0) }
    }

    private var visibleUnreadCount: Int {
        visibleNotices.filter { !$0.isRead }.count
    }

    var body: some View {
        SwiftUI.Group {
            if loading && visibleNotices.isEmpty {
                OCLoadingView()
                    .padding(.top, 100)
            } else if visibleNotices.isEmpty {
                ScrollView {
                    if let error = app.noticesError {
                        OCErrorView(message: error) {
                            Task { await load() }
                        }
                        .padding(.top, 80)
                    } else {
                        OCEmptyState(
                            icon: "bell",
                            title: scope.emptyTitle,
                            subtitle: scope.emptySubtitle
                        )
                        .padding(.top, 80)
                    }
                }
                .refreshable {
                    await load()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleNotices) { notice in
                            Button {
                                app.markNoticeRead(notice)
                                detailNotice = notice
                            } label: {
                                noticeRow(notice)
                            }
                            .buttonStyle(.plain)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                            .onAppear {
                                if notice.id == visibleNotices.last?.id, hasMore, !loadingMore {
                                    Task { await loadMore() }
                                }
                            }
                            if notice.id != visibleNotices.last?.id {
                                OCRowDivider(leading: 62)
                            }
                        }
                        if loadingMore {
                            OCLoadingView()
                        }
                    }
                    .animation(.easeInOut(duration: 0.22), value: visibleNotices.map { $0.id })
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .padding(.bottom, 30)
                }
                .refreshable {
                    await load()
                }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle(scope.navigationTitle)
        .ocHidesTabBar()
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("全部已读") {
                    app.markAllNoticesRead()
                }
                .font(.system(size: 14))
                .foregroundColor(visibleUnreadCount > 0 ? OCTheme.primary : OCTheme.secondaryText)
                .disabled(visibleUnreadCount == 0)
            }
        }
        .task {
            await load()
            loading = false
            markSystemNoticesReadIfNeeded()
        }
        .sheet(item: $detailNotice) { notice in
            NoticeDetailSheet(notice: notice)
        }
    }

    private func noticeRow(_ notice: Notice) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(iconColor(notice.type).opacity(0.12))
                    .frame(width: 38, height: 38)
                Image(systemName: iconName(notice.type))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(iconColor(notice.type))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 6) {
                    Text(notice.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(TimeText.feed(notice.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    if !notice.isRead {
                        OCDot()
                            .fixedSize()
                    }
                }
                Text(notice.body)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func iconName(_ type: String) -> String {
        switch type {
        case "friend_request": return "person.badge.plus"
        case "group_invite": return "person.3.fill"
        case "group_notice": return "megaphone.fill"
        case "group_join", "group_join_request": return "person.badge.plus"
        case "system": return "megaphone.fill"
        default: return "bell.fill"
        }
    }

    private func iconColor(_ type: String) -> Color {
        switch type {
        case "friend_request": return OCTheme.primary
        case "group_invite": return Color(hex: 0x4C9AFF)
        case "group_notice": return Color(hex: 0xFFB13D)
        case "group_join", "group_join_request": return OCTheme.primary
        case "system": return OCTheme.gold
        default: return OCTheme.secondaryText
        }
    }

    private func load() async {
        await app.refreshNotices()
        hasMore = true
    }

    /// 仅系统通知页首次进入时执行；依赖刷新后的 visibleNotices，避免标记未展示项。
    private func markSystemNoticesReadIfNeeded() {
        guard !didMarkRead else { return }
        didMarkRead = true
        switch scope {
        case .system:
            app.markNoticesRead(visibleNotices)
        case .all, .group:
            break
        }
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, let last = app.notices.last else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let response: NoticeListResponse = try await APIClient.shared.get(
                "/notices",
                query: ["before": "\(last.id)", "limit": "50"]
            )
            app.mergeNotices(response.notices, append: true)
            hasMore = response.hasMore ?? false
        } catch {
            hasMore = false
        }
    }
}

// MARK: - 通知详情

private struct NoticeDetailSheet: View {
    let notice: Notice

    @Environment(\.dismiss) private var dismiss

    private var title: String {
        let value = notice.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "通知" : value
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(TimeText.feed(notice.createdAt))
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)

                    Rectangle()
                        .fill(OCTheme.separator)
                        .frame(height: 0.5)
                        .padding(.vertical, 2)

                    Text(notice.body)
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .lineSpacing(6)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    OCNavTitle(title: "通知详情")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") {
                        dismiss()
                    }
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.primary)
                }
            }
        }
    }
}
