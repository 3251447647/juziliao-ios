import SwiftUI
import Foundation

@MainActor
struct MomentNotificationsView: View {
    var onOpenMoment: (Int) -> Void

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var notifications: [MomentNotification] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if loading && notifications.isEmpty {
                    OCLoadingView()
                        .padding(.top, 60)
                } else if notifications.isEmpty {
                    if let errorText {
                        OCErrorView(message: errorText) {
                            Task { await load(reset: true) }
                        }
                        .padding(.top, 60)
                    } else {
                        OCEmptyState(
                            icon: "bell.badge",
                            title: "还没有新的互动",
                            subtitle: "好友点赞或评论你的动态后会出现在这里"
                        )
                        .padding(.top, 60)
                    }
                } else {
                    ForEach(notifications) { item in
                        notificationRow(item)
                            .onAppear {
                                if item.id == notifications.last?.id, hasMore, !loadingMore {
                                    Task { await load(reset: false) }
                                }
                            }
                    }

                    if loadingMore {
                        OCLoadingView()
                            .padding(.vertical, 10)
                    }

                    if !hasMore, !notifications.isEmpty {
                        Text("没有更多互动了")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                            .padding(.vertical, 14)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .refreshable {
            await load(reset: true)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("互动消息")
        .toolbar(.hidden, for: .tabBar)
        .task {
            await load(reset: true)
        }
    }

    private func notificationRow(_ item: MomentNotification) -> some View {
        Button {
            open(item)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                OCAvatar(
                    url: item.actor?.avatar,
                    size: 42,
                    corner: 13,
                    name: item.actor?.nickname ?? ""
                )

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(actorName(item))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                        if !item.isRead {
                            Circle()
                                .fill(OCTheme.danger)
                                .frame(width: 6, height: 6)
                        }
                        Spacer(minLength: 0)
                        Text(TimeText.feed(item.createdAt))
                            .font(.system(size: 10))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }

                    Text(item.isLike ? "赞了你的动态" : "评论了你的动态")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(item.isRead ? OCTheme.secondaryText : OCTheme.primaryDark)

                    if item.isComment && !item.comment.isEmpty {
                        Text("「\(item.comment)」")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(2)
                    }

                    HStack(spacing: 8) {
                        if !item.imageURL.isEmpty {
                            OCSquareRemoteImage(url: Endpoints.mediaURL(item.imageURL), displaySize: 44)
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        Text(quoteText(item))
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OCTheme.dynamic(light: 0xF8F6F2, dark: 0x26262C))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func actorName(_ item: MomentNotification) -> String {
        let name = (item.actor?.nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "橘子用户" : name
    }

    private func quoteText(_ item: MomentNotification) -> String {
        if !item.text.isEmpty { return item.text }
        return item.imageURL.isEmpty ? "动态已删除或不可见" : "[图片]"
    }

    private func open(_ item: MomentNotification) {
        guard let momentId = item.momentId, momentId > 0 else {
            app.showToast("动态已删除或不可见")
            return
        }
        dismiss()
        onOpenMoment(momentId)
    }

    private func load(reset: Bool) async {
        if reset {
            loading = notifications.isEmpty
            errorText = nil
        } else {
            guard hasMore, !loadingMore else { return }
            loadingMore = true
        }
        defer {
            loading = false
            loadingMore = false
        }
        do {
            let before = reset ? nil : notifications.last?.id
            let page = try await APIClient.shared.fetchMomentNotifications(before: before, limit: 20)
            if reset {
                notifications = page.items
            } else {
                let existing = Set(notifications.map { $0.id })
                notifications += page.items.filter { !existing.contains($0.id) }
            }
            hasMore = page.hasMorePages && !page.items.isEmpty
            errorText = nil
            await markAllRead(force: reset)
        } catch {
            let message = (error as? ApiError)?.message ?? "加载失败，请稍后重试"
            if notifications.isEmpty {
                errorText = message
            } else {
                app.showToast(message)
            }
            hasMore = false
        }
    }

    private func markAllRead(force: Bool) async {
        guard force || notifications.contains(where: { !$0.isRead }) else { return }
        for index in notifications.indices {
            notifications[index].read = true
        }
        await app.markMomentNotificationsRead()
    }
}
