import SwiftUI
import Foundation

/// 全屏「TA 的动态」：封面/头像/昵称/签名 + 分页动态列表，
/// 复用 MomentCardView 的九宫格、点赞、评论展示，图片可查看大图。
@MainActor
struct UserMomentsView: View {
    let user: User
    var previewMoments: [Moment] = []

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var moments: [Moment] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = true
    @State private var errorText: String?
    @State private var likeInFlight: Set<Int> = []
    @State private var viewerItem: ImageViewerItem?

    @State private var commentTarget: Moment?
    @State private var replyToComment: MomentComment?
    @State private var commentText = ""
    @State private var showCommentInput = false

    @State private var deleteTarget: Moment?
    @State private var showDeleteConfirm = false
    @State private var deletingCommentIds: Set<Int> = []

    private var myId: Int { app.me?.id ?? 0 }

    private var signature: String {
        (user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var displayName: String {
        user.displayName
    }

    private var isSelf: Bool {
        user.id == myId
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    header

                    if loading && moments.isEmpty {
                        OCLoadingView()
                            .padding(.top, 60)
                    } else if let errorText, moments.isEmpty {
                        OCErrorView(message: errorText) {
                            Task { await reload() }
                        }
                        .padding(.top, 50)
                    } else if moments.isEmpty {
                        OCEmptyState(
                            icon: "photo.on.rectangle.angled",
                            title: "还没有动态",
                            subtitle: isSelf ? "发布第一条动态，记录生活" : "对方还没有发布动态"
                        )
                        .padding(.top, 50)
                    } else {
                        ForEach(moments) { moment in
                            MomentCardView(
                                moment: moment,
                                currentUserId: myId,
                                onLike: { toggleLike(moment) },
                                onComment: { beginComment(moment, reply: nil) },
                                onReply: { comment in beginComment(moment, reply: comment) },
                                onDelete: {
                                    deleteTarget = moment
                                    showDeleteConfirm = true
                                },
                                onDeleteComment: { comment in
                                    deleteComment(moment, comment)
                                },
                                onImageTap: { index in openViewer(moment, index: index) }
                            )
                            .onAppear {
                                if moment.id == moments.last?.id {
                                    Task { await loadMore() }
                                }
                            }
                        }

                        if loadingMore {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .scaleEffect(0.7)
                                Text("加载中…")
                                    .font(.system(size: 12))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                            .padding(.vertical, 10)
                        } else if !hasMore {
                            Text("没有更多动态了")
                                .font(.system(size: 11.5))
                                .foregroundColor(OCTheme.secondaryText)
                                .padding(.vertical, 10)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("TA 的动态")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .refreshable {
                await reload()
            }
            .task {
                if moments.isEmpty, !previewMoments.isEmpty {
                    moments = Array(previewMoments.prefix(6))
                }
                await reload()
            }
            .alert(commentAlertTitle, isPresented: $showCommentInput) {
                TextField("说点什么…", text: $commentText)
                Button("取消", role: .cancel) {
                    commentTarget = nil
                    replyToComment = nil
                }
                Button("发送") {
                    submitComment()
                }
            }
            .alert("删除动态", isPresented: $showDeleteConfirm) {
                Button("删除", role: .destructive) {
                    deleteMoment()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后不可恢复。")
            }
            .fullScreenCover(item: $viewerItem) { item in
                ImageViewer(item: item)
            }
        }
    }

    // MARK: - 头部

    private var header: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                cover
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                HStack(alignment: .bottom, spacing: 12) {
                    OCAvatar(
                        url: user.avatar,
                        size: 66,
                        corner: 18,
                        name: displayName,
                        vipLevel: user.effectiveVipLevel,
                        pretty: user.isPretty
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(OCTheme.card, lineWidth: 3)
                    )

                    VStack(alignment: .leading, spacing: 5) {
                        OCUserNameLine(
                            name: displayName,
                            vipLevel: user.effectiveVipLevel,
                            pretty: user.isPretty,
                            prettyNumber: user.orangeNumber,
                            font: .system(size: 18, weight: .semibold),
                            fallback: OCTheme.text,
                            badgeHeight: 14,
                            animatedBadges: false
                        )
                        Text(signature.isEmpty ? "这个人很懒，什么都没写" : signature)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(2)
                    }
                    .padding(.bottom, 2)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private var cover: some View {
        if let url = Endpoints.mediaURL(user.momentCover) {
            OCRemoteImage(url: url, maxWidth: 900, maxHeight: 400, minWidth: 200)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .clipped()
        } else {
            LinearGradient(
                colors: [Color(hex: 0xFF9A24), Color(hex: 0xFFC15A)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    // MARK: - 交互

    private var commentAlertTitle: String {
        if let reply = replyToComment {
            return "回复 \(reply.user.displayName)"
        }
        return "评论"
    }

    private func beginComment(_ moment: Moment, reply: MomentComment?) {
        commentTarget = moment
        replyToComment = reply
        commentText = ""
        showCommentInput = true
    }

    private func toggleLike(_ moment: Moment) {
        guard !likeInFlight.contains(moment.id) else { return }
        OCHaptics.impact(.light)
        likeInFlight.insert(moment.id)
        let oldLiked = moment.liked ?? false
        let oldCount = moment.likeCount ?? 0
        updateMoment(id: moment.id) { item in
            item.liked = !oldLiked
            item.likeCount = max(0, oldCount + (oldLiked ? -1 : 1))
        }
        Task {
            do {
                let response: MomentLikeResponse = try await APIClient.shared.post("/moments/\(moment.id)/like")
                updateMoment(id: moment.id) { item in
                    item.liked = response.liked
                    item.likeCount = response.likeCount
                }
            } catch {
                updateMoment(id: moment.id) { item in
                    item.liked = oldLiked
                    item.likeCount = oldCount
                }
                app.showErrorToast(error, fallback: "操作失败")
            }
            likeInFlight.remove(moment.id)
        }
    }

    private func submitComment() {
        guard let target = commentTarget else { return }
        let text = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            commentTarget = nil
            replyToComment = nil
            return
        }
        var body: [String: Any] = ["text": text]
        if let replyToComment {
            body["replyToCommentId"] = replyToComment.id
        }
        Task {
            do {
                let response: MomentCommentResponse = try await APIClient.shared.post(
                    "/moments/\(target.id)/comments",
                    body: body
                )
                updateMoment(id: target.id) { item in
                    var comments = item.comments ?? []
                    comments.append(response.comment)
                    item.comments = comments
                }
            } catch {
                app.showErrorToast(error, fallback: "评论失败")
            }
        }
        commentTarget = nil
        replyToComment = nil
        commentText = ""
    }

    private func deleteMoment() {
        guard let target = deleteTarget else { return }
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete("/moments/\(target.id)")
                moments.removeAll(where: { $0.id == target.id })
                app.showToast("已删除")
            } catch {
                app.showErrorToast(error, fallback: "删除失败")
            }
        }
        deleteTarget = nil
    }

    private func deleteComment(_ moment: Moment, _ comment: MomentComment) {
        guard comment.user.id == myId || moment.user.id == myId else { return }
        guard !deletingCommentIds.contains(comment.id) else { return }
        deletingCommentIds.insert(comment.id)
        Task {
            defer { deletingCommentIds.remove(comment.id) }
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    "/moments/\(moment.id)/comments/\(comment.id)"
                )
                updateMoment(id: moment.id) { item in
                    item.comments?.removeAll(where: { $0.id == comment.id })
                }
                app.showToast("评论已删除")
            } catch {
                app.showErrorToast(error, fallback: "删除评论失败")
            }
        }
    }

    private func openViewer(_ moment: Moment, index: Int) {
        let images = (moment.images ?? []).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !images.isEmpty else { return }
        viewerItem = ImageViewerItem(
            urls: images.map { Endpoints.mediaURL($0) },
            initialIndex: index
        )
    }

    private func updateMoment(id: Int, update: (inout Moment) -> Void) {
        guard let index = moments.firstIndex(where: { $0.id == id }) else { return }
        update(&moments[index])
    }

    // MARK: - 数据

    private func reload() async {
        if moments.isEmpty {
            loading = true
        }
        errorText = nil
        do {
            let page = try await APIClient.shared.fetchUserMoments(userId: user.id, limit: 20)
            moments = page.moments
            hasMore = page.hasMore ?? false
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if moments.isEmpty {
                errorText = error.message
            } else {
                app.showToast(error.message)
            }
        } catch {
            if moments.isEmpty { errorText = "网络异常，请稍后重试" }
        }
        loading = false
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, let last = moments.last else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await APIClient.shared.fetchUserMoments(
                userId: user.id,
                limit: 20,
                before: last.id
            )
            let existing = Set(moments.map { $0.id })
            moments.append(contentsOf: page.moments.filter { !existing.contains($0.id) })
            hasMore = page.hasMore ?? false
        } catch {
            app.showErrorToast(error, fallback: "加载失败")
        }
    }
}
