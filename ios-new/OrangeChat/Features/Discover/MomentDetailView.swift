import SwiftUI

/// 朋友圈详情：完整正文、图片全屏、点赞与全部评论（评论操作复用评论面板）。
struct MomentDetailView: View {
    @EnvironmentObject private var app: AppState

    @State private var moment: Moment
    @State private var viewer: ImageViewerRequest?
    @State private var showComments = false

    let onChanged: (Moment) -> Void

    init(moment: Moment, onChanged: @escaping (Moment) -> Void = { _ in }) {
        _moment = State(initialValue: moment)
        self.onChanged = onChanged
    }

    private var author: User { moment.user ?? User() }
    private var imageURLs: [String] { Array(moment.images.prefix(9)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                authorRow
                if !moment.displayText.isEmpty {
                    Text(moment.displayText)
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !imageURLs.isEmpty {
                    imageGrid
                }
                actionRow
                commentList
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("动态详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .fullScreenCover(item: $viewer) { request in
            ImageViewer(urls: request.urls, initialIndex: request.initialIndex)
        }
        .sheet(isPresented: $showComments) {
            MomentCommentSheet(moment: moment) { updated in
                apply(updated)
            }
        }
    }

    private var authorRow: some View {
        HStack(spacing: 10) {
            OCAvatar(
                url: author.avatar,
                size: 44,
                corner: 12,
                name: author.displayName,
                vipLevel: author.effectiveVipLevel,
                pretty: author.isPretty
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(author.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .ocNameStyle(vipLevel: author.effectiveVipLevel, pretty: author.isPretty)
                Text(TimeText.relative(moment.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 0)
        }
    }

    private var imageGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(imageURLs.enumerated()), id: \.offset) { item in
                MomentImageThumb(url: item.element)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewer = ImageViewerRequest(urls: imageURLs, initialIndex: item.offset)
                    }
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 18) {
            Button(action: toggleLike) {
                Label(
                    moment.likeCount > 0 ? "\(moment.likeCount)" : "赞",
                    systemImage: moment.liked ? "heart.fill" : "heart"
                )
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(moment.liked ? OCTheme.primary : OCTheme.secondaryText)
            }
            .buttonStyle(.plain)

            Button {
                showComments = true
            } label: {
                Label(
                    moment.comments.isEmpty ? "评论" : "\(moment.comments.count)",
                    systemImage: "bubble.right"
                )
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var commentList: some View {
        if moment.comments.isEmpty {
            Text("还没有评论，来说两句吧")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.vertical, 8)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("评论 \(moment.comments.count)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                ForEach(moment.comments) { comment in
                    commentRow(comment)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func commentRow(_ comment: MomentComment) -> some View {
        HStack(alignment: .top, spacing: 8) {
            OCAvatar(
                url: comment.user?.avatar,
                size: 28,
                corner: 9,
                name: comment.user?.displayName ?? ""
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(comment.user?.displayName ?? "好友")
                        .font(.system(size: 12, weight: .semibold))
                        .ocNameStyle(
                            vipLevel: comment.user?.effectiveVipLevel ?? 0,
                            pretty: comment.user?.isPretty ?? false
                        )
                    Text(TimeText.relative(comment.createdAt))
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.tertiaryText)
                }
                Text(comment.text)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let reply = comment.replyToUser, !reply.displayName.isEmpty {
                    Text("回复 \(reply.displayName)")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func toggleLike() {
        let original = moment
        moment.liked = !original.liked
        moment.likeCount = max(0, original.likeCount + (original.liked ? -1 : 1))
        Task {
            do {
                let result: MomentLikeResponse = try await APIClient.shared.post(
                    Endpoints.Path.momentLike(original.id)
                )
                moment.liked = result.liked
                moment.likeCount = result.likeCount
                onChanged(moment)
            } catch {
                moment = original
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func apply(_ updated: Moment) {
        moment = updated
        onChanged(updated)
    }
}
