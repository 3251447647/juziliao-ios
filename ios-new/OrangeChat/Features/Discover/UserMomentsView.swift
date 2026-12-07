import SwiftUI

/// 某人的朋友圈列表：分页、点赞、评论、全屏预览；本人可删除自己的动态。
struct UserMomentsView: View {
    @EnvironmentObject private var app: AppState

    let userId: Int
    let name: String
    let avatar: String?

    @State private var moments: [Moment] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var viewer: ImageViewerRequest?
    @State private var commentTarget: Moment?
    @State private var deleteTarget: Moment?

    private let pageSize = 20

    init(userId: Int, name: String = "", avatar: String? = nil) {
        self.userId = userId
        self.name = name
        self.avatar = avatar
    }

    init(user: User) {
        self.userId = user.id
        self.name = user.displayName
        self.avatar = user.avatar
    }

    private var isMine: Bool { userId == app.me?.id }

    private var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? (isMine ? app.me?.displayName ?? "我" : "TA") : value
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                header
                content
            }
            .padding(12)
        }
        .background(OCTheme.background)
        .navigationTitle(isMine ? "我的朋友圈" : "\(displayName)的朋友圈")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await loadFirstPage() }
        .task {
            if moments.isEmpty {
                await loadFirstPage()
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

    private var header: some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: avatar,
                size: 58,
                corner: 16,
                name: displayName,
                vipLevel: 0,
                pretty: false
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(displayName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(isMine ? "这里是你发布过的动态" : "TA 发布的动态")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .ocCardStyle()
    }

    @ViewBuilder
    private var content: some View {
        if loading && moments.isEmpty {
            OCLoadingView(text: "正在加载动态…")
                .padding(.top, 28)
        } else if let errorText, moments.isEmpty {
            OCErrorView(message: errorText, retry: { Task { await loadFirstPage() } })
                .padding(.top, 20)
        } else if moments.isEmpty {
            OCEmptyState(
                icon: "photo.on.rectangle.angled",
                title: isMine ? "你还没有发布动态" : "还没有可见的动态",
                subtitle: isMine ? "从朋友圈右上角发布第一条动态" : "对方可能设置了动态可见范围"
            )
            .padding(.top, 10)
        } else {
            ForEach(moments) { moment in
                MomentCardView(
                    moment: moment,
                    isMine: moment.user?.id == app.me?.id,
                    showsAuthorLink: false,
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
                    .padding(.vertical, 12)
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
                "\(Endpoints.Path.user(userId))/moments",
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
                "\(Endpoints.Path.user(userId))/moments",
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

    private func toggleLike(_ moment: Moment) {
        guard let index = moments.firstIndex(where: { $0.id == moment.id }) else { return }
        let original = moments[index]
        moments[index].liked = !original.liked
        moments[index].likeCount = max(0, original.likeCount + (original.liked ? -1 : 1))
        Task {
            do {
                let result: MomentLikeResponse = try await APIClient.shared.post(
                    Endpoints.Path.momentLike(original.id)
                )
                guard let current = moments.firstIndex(where: { $0.id == original.id }) else { return }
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
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.moments + "/\(moment.id)"
                )
                moments.removeAll { $0.id == moment.id }
                app.showToast("已删除")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }
}
