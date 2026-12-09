import SwiftUI
import PhotosUI
import UIKit

/// 朋友圈列表：封面头图、分页、点赞、评论、删除自己的动态、九宫格全屏预览。
/// 结构对齐 Android `MomentsScreen`：顶栏「朋友圈」+ 互动消息（未读数字）+ 发表两枚图标，
/// 列表首项为 198 高封面，其后为卡片（水平 12）+ 8 间距，底部 ListFooter。
struct MomentsView: View {
    @EnvironmentObject private var app: AppState

    @State private var moments: [Moment] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var showComposer = false
    @State private var showNotifications = false
    @State private var viewer: ImageViewerRequest?
    @State private var commentTarget: MomentCommentTarget?
    @State private var deleteTarget: Moment?
    @State private var coverPickerItems: [PhotosPickerItem] = []
    @State private var showCoverPicker = false
    @State private var coverUploading = false

    private let pageSize = 20

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                MomentsCoverView(
                    user: app.me,
                    uploading: coverUploading,
                    onPick: { showCoverPicker = true }
                )
                content
            }
        }
        .background(OCTheme.background)
        .navigationTitle("朋友圈")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    showNotifications = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "bell")
                            .font(OCFont.iconBar)
                            .foregroundColor(OCTheme.text)
                            .frame(width: 32, height: 32)
                        if app.momentNotificationUnread > 0 {
                            OCCountBadge(count: app.momentNotificationUnread)
                                .offset(x: 10, y: -6)
                        }
                    }
                }
                .accessibilityLabel("互动消息")

                Button {
                    showComposer = true
                } label: {
                    Image(systemName: "camera.fill")
                        .font(OCFont.iconBar)
                        .foregroundColor(OCTheme.text)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("发表动态")
            }
        }
        .refreshable {
            await loadFirstPage()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMomentsChanged)) { _ in
            // 停留在朋友圈页时，好友发新动态/点赞/评论也能自动刷新（与 Android 一致）。
            Task { await loadFirstPage() }
        }
        .task {
            if moments.isEmpty {
                await loadFirstPage()
            }
        }
        .photosPicker(
            isPresented: $showCoverPicker,
            selection: $coverPickerItems,
            maxSelectionCount: 1,
            matching: .images
        )
        .onChange(of: coverPickerItems) { _ in
            uploadCover()
        }
        .sheet(isPresented: $showComposer) {
            MomentComposerView { created in
                showComposer = false
                if let created {
                    moments.insert(created, at: 0)
                }
            }
        }
        .navigationDestination(isPresented: $showNotifications) {
            MomentNotificationsView(moments: $moments, onMomentChanged: apply)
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

    @ViewBuilder
    private var content: some View {
        if loading && moments.isEmpty {
            OCLoadingView(text: "正在加载朋友圈…")
                .padding(.vertical, 30)
        } else if let errorText, moments.isEmpty {
            OCErrorView(message: errorText, retry: { Task { await loadFirstPage() } })
                .padding(.vertical, 24)
        } else if moments.isEmpty {
            OCEmptyState(
                icon: "photo.on.rectangle",
                title: "还没有动态，发一条吧",
                actionTitle: "发布动态",
                action: { showComposer = true }
            )
            .padding(.vertical, 24)
        } else {
            ForEach(moments) { moment in
                VStack(spacing: 0) {
                    MomentCardView(
                        moment: moment,
                        isMine: moment.user?.id == app.me?.id,
                        myId: app.me?.id ?? 0,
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

    private func uploadCover() {
        guard let item = coverPickerItems.first, !coverUploading else { return }
        coverUploading = true
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let normalized = ImageTool.normalized(image, maxDimension: 1600) {
                do {
                    let url = try await APIClient.shared.uploadImage(normalized)
                    // 服务端只注册了 PATCH /me；用 PUT 会 404，封面永远改不掉。
                    let _: User = try await APIClient.shared.patch(Endpoints.Path.me, body: ["momentCover": url])
                    await app.refreshMe()
                    app.showToast("封面已更新")
                } catch {
                    app.showToast(OCPageError.text(of: error))
                }
            }
            coverPickerItems = []
            coverUploading = false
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

    /// 删除评论：直接调 DELETE /moments/:id/comments/:commentId，成功后从本地移除。
    /// 之前这里只打开评论面板，按钮写着「删除」却不删。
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

/// 朋友圈封面：198 高渐变 / 自定义封面、右上「换封面」、左上文案、左下头像昵称。
/// 对齐 Android `MomentsCover`：左上文案、右上胶囊、左下头像 52 + 昵称 17 Bold + 橘子号 11 + 会员名。
struct MomentsCoverView: View {
    let user: User?
    var uploading: Bool = false
    var onPick: () -> Void = {}

    @EnvironmentObject private var app: AppState

    private var cover: String {
        (user?.momentCover ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            coverLayer

            Text("记录生活的甜")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.card.opacity(0.82))
                .padding(.top, 18)
                .padding(.leading, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Button(action: onPick) {
                HStack(spacing: 5) {
                    if uploading {
                        ProgressView()
                            .scaleEffect(0.6)
                            .tint(OCTheme.card)
                            .frame(width: 13, height: 13)
                        Text("上传中")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.card)
                    } else {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.card)
                        Text("换封面")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.card)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.4))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(uploading)
            .padding(.top, 12)
            .padding(.trailing, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

            HStack(spacing: 11) {
                OCAvatar(
                    url: user?.avatar,
                    size: 52,
                    corner: 26,
                    name: user?.displayName ?? "",
                    vipLevel: user?.effectiveVipLevel ?? 0,
                    pretty: user?.isPretty ?? false
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(user?.displayName ?? "橘子用户")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(OCTheme.card)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text("橘子号 \(user?.orangeId ?? "")")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.card.opacity(0.84))
                        if let level = user?.effectiveVipLevel, level > 0 {
                            Text(app.vipName(for: level))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(OCTheme.goldLight)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(OCTheme.card.opacity(0.18))
                                .clipShape(Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 20)
            .padding(.trailing, 20)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 198)
        .clipped()
    }

    @ViewBuilder
    private var coverLayer: some View {
        if cover.isEmpty {
            ZStack {
                Rectangle().fill(OCTheme.momentCoverGradient)
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let height = proxy.size.height
                    Circle()
                        .fill(Color.white.opacity(0.12))
                        .frame(width: width, height: width)
                        .position(x: width * 0.92, y: -height * 0.06)
                    Circle()
                        .fill(OCTheme.goldLight.opacity(0.16))
                        .frame(width: width * 0.64, height: width * 0.64)
                        .position(x: width * 0.04, y: height * 0.96)
                }
            }
        } else {
            ZStack {
                AsyncImage(url: Endpoints.mediaURL(cover)) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Rectangle().fill(OCTheme.momentCoverGradient)
                    }
                }
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.70)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(1)
            }
        }
    }
}