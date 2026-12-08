import SwiftUI

/// 收藏项无 id 冲突风险，但弹窗需要 Identifiable，这里提供一个轻量包装。
private struct FavoriteDeleteBox: Identifiable {
    let item: FavoriteItem

    var id: String { "\(item.id)-\(item.message.id)" }
}

/// 我的收藏：与 Android `FavoritesScreen` 对齐。
///
/// 列表上下 8 内边距；每行白底 14/12：42 类型图标块（圆角 11）+ 10
/// → 会话标题 14 Medium + 6 + 时间 10 → 3 → 预览 13 两行 → 「取消收藏」11；
/// 行与行之间 0.5 分割线（左边距 70）；末尾 footer（加载中 / 没有更多了）。
struct FavoritesView: View {
    @EnvironmentObject private var app: AppState

    @State private var items: [FavoriteItem] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var pendingDelete: FavoriteDeleteBox?

    private let pageSize = 30

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if loading && items.isEmpty {
                    OCLoadingView()
                } else if let errorText, items.isEmpty {
                    OCErrorView(message: errorText) {
                        Task { await loadFirstPage() }
                    }
                } else if items.isEmpty {
                    OCEmptyState(
                        icon: "bubble.left",
                        title: "还没有收藏",
                        subtitle: "长按消息即可收藏"
                    )
                } else {
                    ForEach(items) { item in
                        favoriteRow(item)
                        Rectangle()
                            .fill(OCTheme.separator)
                            .frame(height: 0.5)
                            .padding(.leading, 70)
                    }
                    footer
                }
            }
            .padding(.vertical, 8)
        }
        .background(OCTheme.background)
        .navigationTitle("我的收藏")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await loadFirstPage() }
        .task { await loadFirstPage() }
        .confirmationDialog(
            "取消后该消息将从收藏中移除。",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("移除", role: .destructive) {
                if let box = pendingDelete { remove(box.item) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("取消收藏后可在收藏列表重新添加。")
        }
    }

    @ViewBuilder
    private var footer: some View {
        if loadingMore {
            OCLoadingView(text: "加载中…")
        } else if hasMore {
            Button {
                Task { await loadMore() }
            } label: {
                Text("加载更多")
                    .font(OCFont.medium(13))
                    .foregroundColor(OCTheme.orange)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Text("没有更多了")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.tertiaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
        }
    }

    /// FavoriteRow：42 类型图标块（圆角 11）+ 10 + 标题/时间 + 预览 + 「取消收藏」11。
    private func favoriteRow(_ item: FavoriteItem) -> some View {
        let message = item.message
        return HStack(spacing: 0) {
            NavigationLink {
                FavoriteDetailView(favorite: item) { removedId in
                    items.removeAll { $0.id == removedId }
                }
            } label: {
                HStack(spacing: 0) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(OCTheme.background)
                        Image(systemName: favoriteIcon(message.type))
                            .font(.system(size: 20))
                            .foregroundColor(OCTheme.orange)
                    }
                    .frame(width: 42, height: 42)

                    Color.clear.frame(width: 10, height: 1)

                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Text(conversationTitle(item))
                                .font(OCFont.medium(14))
                                .foregroundColor(OCTheme.text)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Text(TimeText.conversation(item.createdAt ?? message.createdAt))
                                .font(OCFont.regular(10))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        Color.clear.frame(height: 3)
                        Text(favoritePreview(message))
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Color.clear.frame(width: 6, height: 1)

            Button {
                pendingDelete = FavoriteDeleteBox(item: item)
            } label: {
                Text("取消收藏")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(height: 30)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(OCTheme.card)
    }

    private func conversationTitle(_ item: FavoriteItem) -> String {
        let value = (item.conversationTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "聊天" : value
    }

    private func favoriteIcon(_ type: String) -> String {
        switch type {
        case "image": return "photo.fill"
        case "voice": return "mic.fill"
        case "video": return "video.fill"
        default: return "bubble.left"
        }
    }

    private func favoritePreview(_ message: Message) -> String {
        let value = preview(message).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "[消息]" : value
    }

    private func preview(_ message: Message) -> String {
        if message.recalled == true { return "该消息已撤回" }
        if let text = MediaContent.text(from: message.content), !text.isEmpty { return text }
        let raw = (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "[\(message.type)]" : raw
    }

    private func loadFirstPage() async {
        loading = items.isEmpty
        do {
            let page: FavoritesResponse = try await APIClient.shared.get(
                Endpoints.Path.favorites,
                query: ["limit": "\(pageSize)"]
            )
            items = page.favorites
            hasMore = page.hasMore && !page.favorites.isEmpty
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, let last = items.last else { return }
        loadingMore = true
        do {
            let page: FavoritesResponse = try await APIClient.shared.get(
                Endpoints.Path.favorites,
                query: ["before": "\(last.id)", "limit": "\(pageSize)"]
            )
            let existing = Set(items.map { $0.id })
            let fresh = page.favorites.filter { !existing.contains($0.id) }
            items.append(contentsOf: fresh)
            hasMore = page.hasMore && !fresh.isEmpty
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
        loadingMore = false
    }

    private func remove(_ item: FavoriteItem) {
        let messageId = item.message.id
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(Endpoints.Path.unfavorite(messageId))
                items.removeAll { $0.id == item.id }
                app.showToast("已取消收藏")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }
}