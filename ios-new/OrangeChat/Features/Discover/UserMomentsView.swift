import SwiftUI

/// 某人的朋友圈：封面头图 + 头像昵称 + 动态列表，分页、点赞、评论、全屏预览。
/// 对齐 Android `UserMomentsScreen`：封面 180 高、头像 64、卡片间距 8。
struct UserMomentsView: View {
    @EnvironmentObject private var app: AppState

    let userId: Int
    let name: String
    let avatar: String?

    @State private var user: User?
    @State private var moments: [Moment] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var viewer: ImageViewerRequest?
    @State private var commentTarget: MomentCommentTarget?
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
        let resolved = user?.displayName ?? name
        let value = resolved.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? (isMine ? (app.me?.displayName ?? "我") : "TA") : value
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                hero
                content
            }
            .padding(.bottom, 10)
        }
        .background(OCTheme.background)
        .navigationTitle(isMine ? "我的动态" : "\(displayName) 的动态")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await loadFirstPage() }
        .task {
            if moments.isEmpty {
                await loadFirstPage()
            }
        }
        .sheet(item: $commentTarget) { target in
            MomentCommentSheet(moment: target.moment, initialReply: target.reply) { updated in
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

    // MARK: - 头图

    private var hero: some View {
        VStack(spacing: 0) {
            ZStack {
                Rectangle().fill(OCTheme.profileCoverGradient)
                if let cover = user?.momentCover, !cover.isEmpty {
                    AsyncImage(url: Endpoints.mediaURL(cover)) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Color.clear
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 180)
            .clipped()

            HStack(spacing: 12) {
                OCAvatar(
                    url: user?.avatar ?? avatar,
                    size: 64,
                    corner: 32,
                    name: displayName,
                    vipLevel: user?.effectiveVipLevel ?? 0,
                    pretty: user?.isPretty ?? false
                )
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(displayName)
                            .font(.system(size: 17, weight: .bold))
                            .ocNameStyle(
                                vipLevel: user?.effectiveVipLevel ?? 0,
                                pretty: user?.isPretty ?? false
                            )
                            .lineLimit(1)
                        if let level = user?.effectiveVipLevel, level > 0 {
                            OCTag(text: "VIP\(level)")
                        }
                    }
                    Text(signatureText)
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Color.clear.frame(height: 8)
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
        .padding(.bottom, 10)
    }

    private var signatureText: String {
        let value = (user?.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "这个人很懒，什么都没写" : value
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
                VStack(spacing: 0) {
                    MomentCardView(
                        moment: moment,
                        isMine: moment.user?.id == app.me?.id,
                        showsAuthorLink: false,
                        myId: app.me?.id ?? 0,
                        compact: true,
                        onReply: { comment in
                            commentTarget = MomentCommentTarget(moment: moment, reply: comment)
                        },
                        onDeleteComment: { comment in deleteComment(moment, comment: comment) },
                        onLike: { toggleLike(moment) },
                        onComment: { commentTarget = MomentCommentTarget(moment: moment, reply: nil) },
                        onDelete: { deleteTarget = moment },
                        onPreview: { index in
                            viewer = ImageViewerRequest(urls: moment.images, initialIndex: index)
                        }
                    )
                    Color.clear.frame(height: 8)
                }
                .onAppear {
                    if moment.id == moments.last?.id {
                        Task { await loadMore() }
                    }
                }
            }
            if hasMore || loadingMore {
                OCLoadingView(text: "加载中…")
                    .onAppear {
                        Task { await loadMore() }
                    }
            } else {
                Text("没有更多了")
                    .font(OCFont.captionSmall)
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
        }
    }

    // MARK: - 数据

    private func apply(_ updated: Moment) {
        guard let index = moments.firstIndex(where: { $0.id == updated.id }) else { return }
        moments[index] = updated
    }

    /// 评论行「删除」：直接调接口，不再只打开面板。
    private func deleteComment(_ moment: Moment, comment: MomentComment) {
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    "\(Endpoints.Path.momentComments(moment.id))/\(comment.id)"
                )
                if let index = moments.firstIndex(where: { $0.id == moment.id }) {
                    moments[index].comments.removeAll { $0.id == comment.id }
                }
                app.showToast("评论已删除")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func loadFirstPage() async {
        if moments.isEmpty {
            loading = true
        }
        do {
            let page: MomentsPage = try await APIClient.shared.get(
                Endpoints.Path.userMoments(userId),
                query: ["limit": "\(pageSize)"]
            )
            moments = page.moments
            hasMore = page.hasMore && !page.moments.isEmpty
            if let first = page.moments.first, let author = first.user {
                user = author
            }
            errorText = nil
        } catch {
            let text = OCPageError.text(of: error)
            errorText = text
            if !moments.isEmpty {
                app.showToast(text)
            }
        }
        if user == nil {
            await loadUser()
        }
        loading = false
    }

    private func loadUser() async {
        do {
            let detail: UserDetail = try await APIClient.shared.get(Endpoints.Path.user(userId))
            user = detail.user
        } catch {
            return
        }
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, !loading, let last = moments.last else { return }
        loadingMore = true
        do {
            let page: MomentsPage = try await APIClient.shared.get(
                Endpoints.Path.userMoments(userId),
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
