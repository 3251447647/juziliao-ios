import SwiftUI

/// 收藏项无 id 冲突风险，但 Alert(item:) 需要 Identifiable，这里提供一个轻量包装。
private struct FavoriteDeleteBox: Identifiable {
    let item: FavoriteItem

    var id: String { "\(item.id)-\(item.message.id)" }
}

/// 我的收藏：收藏的消息列表，可取消收藏。
struct FavoritesView: View {
    @EnvironmentObject private var app: AppState

    @State private var items: [FavoriteItem] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var pendingDelete: FavoriteDeleteBox?

    private let pageSize = 20

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if loading && items.isEmpty {
                    OCLoadingView()
                } else if let errorText, items.isEmpty {
                    OCErrorView(message: errorText, retry: { Task { await loadFirstPage() } })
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
                    if hasMore {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            Text(loadingMore ? "加载中…" : "加载更多")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(OCTheme.orange)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                        }
                        .buttonStyle(.plain)
                        .disabled(loadingMore)
                    }
                }
            }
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

    /// 收藏行：42dp 类型图标块（圆角 11）+ 标题 14 Medium + 时间 10 + 预览 13 + 「取消收藏」。
    private func favoriteRow(_ item: FavoriteItem) -> some View {
        let message = item.message
        return HStack(spacing: 10) {
            NavigationLink {
                FavoriteDetailView(favorite: item) { removedId in
                    items.removeAll { $0.id == removedId }
                }
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(OCTheme.background)
                        Image(systemName: favoriteIcon(message.type))
                            .font(.system(size: 19))
                            .foregroundColor(OCTheme.orange)
                    }
                    .frame(width: 42, height: 42)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.conversationTitle?.isEmpty == false ? (item.conversationTitle ?? "") : "聊天")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(OCTheme.text)
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            Text(TimeText.conversation(item.createdAt ?? message.createdAt))
                                .font(.system(size: 10))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        Text(favoritePreview(message))
                            .font(.system(size: 13))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                pendingDelete = FavoriteDeleteBox(item: item)
            } label: {
                Text("取消收藏")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 4)
                    .frame(height: 30)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(OCTheme.card)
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

    @ViewBuilder
    private func content(_ message: Message) -> some View {
        switch message.type {
        case "image":
            favoriteImage(message)
        case "voice":
            Label("语音 \(TimeText.duration(message.duration ?? 0))", systemImage: "waveform")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.text)
        case "video":
            Label("视频", systemImage: "video.fill")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.text)
        default:
            Text(preview(message))
                .font(.system(size: 14))
                .foregroundColor(OCTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func favoriteImage(_ message: Message) -> some View {
        let url = message.mediaUrl ?? MediaContent.mediaURL(from: message.content)
        return AsyncImage(url: Endpoints.mediaURL(url)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    OCTheme.fieldBackground
                    Image(systemName: "photo")
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
        }
        .frame(height: 150)
        .frame(maxWidth: .infinity)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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
            hasMore = page.hasMore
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