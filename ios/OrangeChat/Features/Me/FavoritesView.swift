import SwiftUI
import Foundation

@MainActor
struct FavoritesView: View {
    @EnvironmentObject private var app: AppState

    @State private var favorites: [FavoriteItem] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = true
    @State private var errorText: String?

    var body: some View {
        SwiftUI.Group {
            if loading && favorites.isEmpty {
                OCLoadingView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if favorites.isEmpty {
                if let errorText {
                    OCErrorView(message: errorText) {
                        Task { await load(reset: true) }
                    }
                } else {
                    OCEmptyState(
                        icon: "star",
                        title: "还没有收藏",
                        subtitle: "长按消息即可收藏"
                    )
                }
            } else {
                List {
                    ForEach(favorites) { favorite in
                        NavigationLink {
                            FavoriteDetailView(favorite: favorite) { removedId in
                                favorites.removeAll { $0.id == removedId }
                            }
                        } label: {
                            favoriteRow(favorite)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                        .listRowBackground(OCTheme.card)
                        .listRowSeparatorTint(OCTheme.separator)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                unfavorite(favorite)
                            } label: {
                                Label("取消收藏", systemImage: "star.slash")
                            }
                        }
                        .contextMenu {
                            Button(role: .destructive) {
                                unfavorite(favorite)
                            } label: {
                                Label("取消收藏", systemImage: "star.slash")
                            }
                        }
                        .onAppear {
                            if favorite.id == favorites.last?.id, hasMore, !loadingMore {
                                Task { await loadMore() }
                            }
                        }
                    }

                    if loadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                                .scaleEffect(0.8)
                            Text("加载中…")
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.secondaryText)
                            Spacer()
                        }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable {
                    await load(reset: true)
                }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("我的收藏")
        .ocHidesTabBar()
        .task {
            if app.conversations.isEmpty {
                await app.refreshConversations()
            }
            if favorites.isEmpty {
                await load(reset: true)
            }
        }
    }

    private func favoriteRow(_ favorite: FavoriteItem) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(OCTheme.primary.opacity(0.12))
                    .frame(width: 40, height: 40)
                Image(systemName: iconName(favorite.message.type))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(conversationTitle(favorite))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(TimeText.feed(favorite.createdAt ?? favorite.message.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Text(preview(favorite.message))
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func conversationTitle(_ favorite: FavoriteItem) -> String {
        let title = (favorite.conversationTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? (favorite.conversationType == "group" ? "群聊" : "聊天") : title
    }

    private func preview(_ message: Message) -> String {
        if message.recalled == true { return "撤回了一条消息" }
        let text = Format.messagePreview(ChatMessage.from(message))
        return text.isEmpty ? "暂无内容" : text
    }

    private func iconName(_ type: String) -> String {
        switch type {
        case "image": return "photo"
        case "voice": return "waveform"
        case "system": return "info.circle"
        default: return "text.bubble"
        }
    }

    private func load(reset: Bool) async {
        if reset {
            loading = true
        }
        defer {
            loading = false
            loadingMore = false
        }
        do {
            let response: FavoritesResponse = try await APIClient.shared.fetchFavorites(
                before: reset ? nil : favorites.last?.id
            )
            if reset {
                favorites = response.favorites
            } else {
                let existing = Set(favorites.map { $0.id })
                favorites.append(contentsOf: response.favorites.filter { !existing.contains($0.id) })
            }
            hasMore = response.hasMore ?? false
            errorText = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if favorites.isEmpty || reset {
                errorText = error.message
            } else {
                app.showToast(error.message)
            }
        } catch {
            if favorites.isEmpty || reset {
                errorText = "网络异常，请稍后重试"
            } else {
                app.showToast("网络异常，请稍后重试")
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !loadingMore else { return }
        loadingMore = true
        await load(reset: false)
    }

    private func unfavorite(_ favorite: FavoriteItem) {
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.unfavorite(messageId: favorite.message.id)
                favorites.removeAll(where: { $0.id == favorite.id })
                app.showToast("已取消收藏")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "取消收藏失败")
            }
        }
    }
}
