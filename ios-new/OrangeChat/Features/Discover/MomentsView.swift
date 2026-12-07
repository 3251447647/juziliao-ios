import SwiftUI

/// 朋友圈列表：分页、点赞、评论、删除自己的动态、九宫格全屏预览。
struct MomentsView: View {
    @EnvironmentObject private var app: AppState

    @State private var moments: [Moment] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var showComposer = false
    @State private var viewer: ImageViewerRequest?
    @State private var commentTarget: Moment?
    @State private var deleteTarget: Moment?
    @State private var notificationUnread = 0

    private let pageSize = 20

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                content
            }
            .padding(12)
        }
        .background(OCTheme.background)
        .navigationTitle("朋友圈")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 16) {
                    NavigationLink {
                        MomentNotificationsView(moments: $moments, onMomentChanged: apply)
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "bell")
                                .font(.system(size: 17, weight: .medium))
                            if notificationUnread > 0 {
                                Circle()
                                    .fill(OCTheme.danger)
                                    .frame(width: 7, height: 7)
                                    .offset(x: 3, y: -2)
                            }
                        }
                    }
                    .accessibilityLabel("互动消息")

                    Button {
                        showComposer = true
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 17, weight: .medium))
                    }
                    .accessibilityLabel("发布动态")
                }
            }
        }
        .refreshable {
            await loadFirstPage()
            await loadNotificationBadge()
        }
        .task {
            if moments.isEmpty {
                await loadFirstPage()
            }
        }
        .onAppear {
            Task { await loadNotificationBadge() }
        }
        .sheet(isPresented: $showComposer) {
            MomentComposerView { created in
                showComposer = false
                if let created {
                    moments.insert(created, at: 0)
                }
            }
        }
        .sheet(item: $commentTarget) { moment in
            MomentCommentSheet(moment: moment) { updated in
                apply(updated)
            }
        }
        .fullScreenCover(item: $viewer) { request in
            ImageViewer(urls: request.urls, initialIndex: request.initialIndex)
        }
        .confirmationDialog(
            "删除后不可恢复，确定删除这条动态吗？",
            isPresented: Binding(
                get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let moment = deleteTarget {
                    deleteMoment(moment)
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading && moments.isEmpty {
            OCLoadingView(text: "正在加载朋友圈…")
                .padding(.top, 40)
        } else if let errorText, moments.isEmpty {
            OCErrorView(message: errorText, retry: { Task { await loadFirstPage() } })
                .padding(.top, 30)
        } else if moments.isEmpty {
            OCEmptyState(
                icon: "photo.on.rectangle.angled",
                title: "还没有朋友圈动态",
                subtitle: "发布第一条动态，和好友分享此刻",
                actionTitle: "发布动态",
                action: { showComposer = true }
            )
            .padding(.top, 20)
        } else {
            ForEach(moments) { moment in
                MomentCardView(
                    moment: moment,
                    isMine: moment.user?.id == app.me?.id,
                    onLike: { toggleLike(moment) },
                    onComment: { commentTarget = moment },
                    onDelete: { deleteTarget = moment },
                    onPreview: { index in
                        viewer = ImageViewerRequest(urls: moment.images, initialIndex: index)
                    }
                )
                .onAppear {
                    if moment.id == moments.last?.id {
                        Task { await loadMore() }
                    }
                }
            }

            if hasMore {
                OCLoadingView(text: loadingMore ? "正在加载更多…" : "上拉加载更多")
                    .onAppear {
                        Task { await loadMore() }
                    }
            } else {
                Text("没有更多了")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
                    .padding(.vertical, 14)
            }
        }
    }

    private func apply(_ updated: Moment) {
        guard let index = moments.firstIndex(where: { $0.id == updated.id }) else { return }
        moments[index] = updated
    }

    private func loadFirstPage() async {
        if moments.isEmpty {
            loading = true
        }
        do {
            let page: MomentsPage = try await APIClient.shared.get(
                Endpoints.Path.moments,
                query: ["limit": "\(pageSize)"]
            )
            moments = page.moments
            hasMore = page.hasMore && !page.moments.isEmpty
            errorText = nil
        } catch {
            let text = OCPageError.text(of: error)
            errorText = text
            if !moments.isEmpty {
                app.showToast(text)
            }
        }
        loading = false
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, !loading, let last = moments.last else { return }
        loadingMore = true
        do {
            let page: MomentsPage = try await APIClient.shared.get(
                Endpoints.Path.moments,
                query: ["limit": "\(pageSize)", "before": "\(last.id)"]
            )
            let existing = Set(moments.map { $0.id })
            let fresh = page.moments.filter { !existing.contains($0.id) }
            moments.append(contentsOf: fresh)
            hasMore = page.hasMore && !fresh.isEmpty
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
        loadingMore = false
    }

    private func loadNotificationBadge() async {
        do {
            let page: MomentNotificationPage = try await APIClient.shared.get(
                Endpoints.Path.momentNotifications,
                query: ["limit": "1"]
            )
            notificationUnread = page.unreadCount
        } catch {
            return
        }
    }

    private func toggleLike(_ moment: Moment) {
        guard let index = moments.firstIndex(where: { $0.id == moment.id }) else { return }
        let original = moments[index]
        moments[index].liked = !original.liked
        moments[index].likeCount = max(0, original.likeCount + (original.liked ? -1 : 1))
        Task {
            do {
                let result: MomentLikeResponse = try await APIClient.shared.post(
                    Endpoints.Path.momentLike(moment.id)
                )
                guard let current = moments.firstIndex(where: { $0.id == moment.id }) else { return }
                moments[current].liked = result.liked
                moments[current].likeCount = result.likeCount
            } catch {
                apply(original)
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func deleteMoment(_ moment: Moment) {
        deleteTarget = nil
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(Endpoints.Path.moments + "/\(moment.id)")
                moments.removeAll { $0.id == moment.id }
                app.showToast("已删除")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }
}
