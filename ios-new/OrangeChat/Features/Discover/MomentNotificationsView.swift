import SwiftUI

/// 朋友圈互动通知：点赞 / 评论列表，分页与标已读。
/// 对齐 Android `MomentNotificationsScreen`：卡片水平 12、圆角 16、内边距 12、引用块奶油底。
struct MomentNotificationsView: View {
    @EnvironmentObject private var app: AppState

    @Binding var moments: [Moment]
    let onMomentChanged: (Moment) -> Void

    @State private var items: [MomentNotificationItem] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var marking = false

    private let pageSize = 20

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                content
            }
            .padding(.vertical, 8)
        }
        .background(OCTheme.background)
        .navigationTitle("互动消息")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await loadFirstPage() }
        .task { await loadFirstPage() }
    }

    @ViewBuilder
    private var content: some View {
        if loading && items.isEmpty {
            OCLoadingView(text: "正在加载互动消息…")
                .padding(.vertical, 24)
        } else if let errorText, items.isEmpty {
            OCErrorView(message: errorText, retry: { Task { await loadFirstPage() } })
                .padding(.vertical, 24)
        } else if items.isEmpty {
            OCEmptyState(
                icon: "bell",
                title: "还没有新的互动",
                subtitle: "好友点赞或评论你的动态后会出现在这里"
            )
            .padding(.vertical, 24)
        } else {
            ForEach(items) { item in
                notificationRow(item)
                    .onAppear {
                        if item.id == items.last?.id {
                            Task { await loadMore() }
                        }
                    }
            }
            if hasMore || loadingMore {
                OCLoadingView(text: "加载中…")
                    .onAppear {
                        Task { await loadMore() }
                    }
            }
        }
    }

    @ViewBuilder
    private func notificationRow(_ item: MomentNotificationItem) -> some View {
        if let moment = moments.first(where: { $0.id == item.momentId }) {
            NavigationLink {
                MomentDetailView(moment: moment, onChanged: onMomentChanged)
            } label: {
                card(item)
            }
            .buttonStyle(.plain)
        } else {
            Button {
                app.showToast("动态已删除或不可见")
            } label: {
                card(item)
            }
            .buttonStyle(.plain)
        }
    }

    private func card(_ item: MomentNotificationItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            OCAvatar(
                url: item.actor?.avatar,
                size: 42,
                corner: 12,
                name: item.actor?.displayName ?? "",
                vipLevel: item.actor?.vipLevel ?? 0,
                pretty: item.actor?.prettyId ?? false
            )
            VStack(alignment: .leading, spacing: 0) {
                header(item)
                Text(actionText(item))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(item.read ? OCTheme.secondaryText : OCTheme.orange)
                    .padding(.top, 2)
                if item.type == "comment", !item.commentText.isEmpty {
                    Text("「\(item.commentText)」")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineSpacing(17 - 12 - 2)
                        .lineLimit(2)
                        .padding(.top, 3)
                }
                quote(item)
                    .padding(.top, 7)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 12)
    }

    private func header(_ item: MomentNotificationItem) -> some View {
        HStack(spacing: 4) {
            Text(item.actor?.displayName ?? "好友")
                .font(.system(size: 14, weight: .semibold))
                .ocNameStyle(
                    vipLevel: item.actor?.vipLevel ?? 0,
                    pretty: item.actor?.prettyId ?? false
                )
                .lineLimit(1)
            if (item.actor?.vipLevel ?? 0) > 0 || (item.actor?.prettyId ?? false) {
                if (item.actor?.vipLevel ?? 0) > 0 {
                    OCVipBadge(level: item.actor?.vipLevel ?? 0)
                }
                if item.actor?.prettyId ?? false {
                    OCCompactPrettyBadge(number: item.actor?.orangeId ?? "")
                }
            }
            Spacer(minLength: 5)
            if !item.read {
                OCBadgeDot(size: 6)
                Color.clear.frame(width: 5, height: 1)
            }
            Text(TimeText.relative(item.createdAt))
                .font(.system(size: 10))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
        }
    }

    private func quote(_ item: MomentNotificationItem) -> some View {
        HStack(spacing: 8) {
            if let imageURL = Endpoints.mediaURL(item.momentImage) {
                AsyncImage(url: imageURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        OCTheme.fieldBackground
                    }
                }
                .frame(width: 44, height: 44)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            Text(quoteText(item))
                .font(.system(size: 12))
                .foregroundColor(OCTheme.text)
                .lineSpacing(17 - 12 - 2)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(OCTheme.creamQuote)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func quoteText(_ item: MomentNotificationItem) -> String {
        let text = item.momentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        if !item.momentImage.isEmpty { return "[图片]" }
        return "动态已删除或不可见"
    }

    private func actionText(_ item: MomentNotificationItem) -> String {
        item.type == "comment" ? "评论了你的动态" : "赞了你的动态"
    }

    private func loadFirstPage() async {
        if items.isEmpty {
            loading = true
        }
        do {
            let page: MomentNotificationPage = try await APIClient.shared.get(
                Endpoints.Path.momentNotifications,
                query: ["limit": "\(pageSize)"]
            )
            items = page.notifications
            hasMore = page.hasMore && !page.notifications.isEmpty
            errorText = nil
            loading = false
            if page.notifications.contains(where: { !$0.read }) {
                markAllRead()
            }
            return
        } catch {
            let text = OCPageError.text(of: error)
            errorText = text
            if !items.isEmpty {
                app.showToast(text)
            }
        }
        loading = false
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, !loading, let last = items.last else { return }
        loadingMore = true
        do {
            let page: MomentNotificationPage = try await APIClient.shared.get(
                Endpoints.Path.momentNotifications,
                query: ["limit": "\(pageSize)", "before": "\(last.id)"]
            )
            let existing = Set(items.map { $0.id })
            let fresh = page.notifications.filter { !existing.contains($0.id) }
            items.append(contentsOf: fresh)
            // 用去重后的新增数判断：若整页都是重复项，不能继续请求。
            hasMore = page.hasMore && !fresh.isEmpty
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
        loadingMore = false
    }

    private func markAllRead() {
        guard !marking else { return }
        guard items.contains(where: { !$0.read }) else { return }
        marking = true
        Task {
            do {
                let _: MomentReadResponse = try await APIClient.shared.post(
                    Endpoints.Path.momentNotifications + "/read",
                    body: [String: Any]()
                )
                for index in items.indices {
                    items[index].read = true
                }
                await app.refreshMomentNotifications()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            marking = false
        }
    }
}

// MARK: - 接口模型

struct MomentNotificationItem: Decodable, Identifiable {
    var id: Int = 0
    var type: String = "like"
    var momentId: Int = 0
    var commentId: Int?
    var read: Bool = false
    var createdAt: Int64 = 0
    var actor: UserBrief?
    var momentText: String = ""
    var momentImage: String = ""
    var commentText: String = ""

    private enum CodingKeys: String, CodingKey {
        case id, type, momentId, commentId, read, createdAt
        case actor, momentText, momentImage, commentText
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? "like"
        momentId = (try? c.decodeIfPresent(Int.self, forKey: .momentId)) ?? 0
        commentId = try? c.decodeIfPresent(Int.self, forKey: .commentId)
        read = (try? c.decodeIfPresent(Bool.self, forKey: .read)) ?? false
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? 0
        actor = try? c.decodeIfPresent(UserBrief.self, forKey: .actor)
        momentText = (try? c.decodeIfPresent(String.self, forKey: .momentText)) ?? ""
        momentImage = (try? c.decodeIfPresent(String.self, forKey: .momentImage)) ?? ""
        commentText = (try? c.decodeIfPresent(String.self, forKey: .commentText)) ?? ""
    }
}

struct MomentNotificationPage: Decodable {
    var notifications: [MomentNotificationItem] = []
    var hasMore: Bool = false
    var unreadCount: Int = 0

    private enum CodingKeys: String, CodingKey { case notifications, hasMore, unreadCount }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        notifications = (try? c.decodeIfPresent([MomentNotificationItem].self, forKey: .notifications)) ?? []
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
        unreadCount = (try? c.decodeIfPresent(Int.self, forKey: .unreadCount)) ?? 0
    }
}

struct MomentReadResponse: Decodable {
    var unreadCount: Int = 0

    private enum CodingKeys: String, CodingKey { case unreadCount }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        unreadCount = (try? c.decodeIfPresent(Int.self, forKey: .unreadCount)) ?? 0
    }
}
