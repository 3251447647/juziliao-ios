import SwiftUI

/// 朋友圈单条卡片：作者、正文、九宫格、点赞 / 评论、自己动态的删除入口。
/// 由朋友圈列表与「TA 的动态」共用。
struct MomentCardView: View {
    let moment: Moment
    let isMine: Bool
    var showsAuthorLink: Bool = true
    let onLike: () -> Void
    let onComment: () -> Void
    let onDelete: () -> Void
    let onPreview: (Int) -> Void

    private var author: User { moment.user ?? User() }
    private var imageURLs: [String] { Array(moment.images.prefix(9)) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            authorAvatar
            VStack(alignment: .leading, spacing: 8) {
                header
                if !moment.displayText.isEmpty {
                    Text(moment.displayText)
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !imageURLs.isEmpty {
                    imageGrid
                }
                footer
                commentsPreview
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .ocCardStyle()
    }

    @ViewBuilder
    private var authorAvatar: some View {
        if showsAuthorLink && author.id > 0 {
            NavigationLink {
                UserMomentsView(
                    userId: author.id,
                    name: author.displayName,
                    avatar: author.avatar
                )
            } label: {
                avatarView
            }
            .buttonStyle(.plain)
        } else {
            avatarView
        }
    }

    private var avatarView: some View {
        OCAvatar(
            url: author.avatar,
            size: 42,
            corner: 12,
            name: author.displayName,
            vipLevel: author.effectiveVipLevel,
            pretty: author.isPretty
        )
    }

    private var header: some View {
        HStack(spacing: 5) {
            Text(author.displayName)
                .font(.system(size: 14, weight: .semibold))
                .ocNameStyle(vipLevel: author.effectiveVipLevel, pretty: author.isPretty)
                .lineLimit(1)
            if author.effectiveVipLevel > 0 {
                OCTag(text: "VIP\(author.effectiveVipLevel)")
            }
            Spacer(minLength: 6)
            Text(TimeText.relative(moment.createdAt))
                .font(.system(size: 11))
                .foregroundColor(OCTheme.tertiaryText)
            if isMine {
                Menu {
                    Button(role: .destructive, action: onDelete) {
                        Label("删除动态", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(OCTheme.tertiaryText)
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("动态操作")
            }
        }
    }

    private var imageGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(imageURLs.enumerated()), id: \.offset) { item in
                MomentImageThumb(url: item.element)
                    .contentShape(Rectangle())
                    .onTapGesture { onPreview(item.offset) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Button(action: onLike) {
                Label(
                    moment.likeCount > 0 ? "\(moment.likeCount)" : "赞",
                    systemImage: moment.liked ? "heart.fill" : "heart"
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(moment.liked ? OCTheme.primary : OCTheme.secondaryText)
            }
            .buttonStyle(.plain)

            Button(action: onComment) {
                Label(
                    moment.comments.isEmpty ? "评论" : "\(moment.comments.count)",
                    systemImage: "bubble.right"
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var commentsPreview: some View {
        if !moment.comments.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(moment.comments) { comment in
                    Text(commentLine(comment))
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onTapGesture(perform: onComment)
        }
    }

    private func commentLine(_ comment: MomentComment) -> String {
        let name = comment.user?.displayName ?? "好友"
        if let reply = comment.replyToUser, !reply.displayName.isEmpty {
            return "\(name) 回复 \(reply.displayName)：\(comment.text)"
        }
        return "\(name)：\(comment.text)"
    }
}

/// 朋友圈缩略图：正方形裁切、失败占位、加载中转圈。
struct MomentImageThumb: View {
    let url: String

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AsyncImage(
                    url: Endpoints.mediaURL(url),
                    transaction: Transaction(animation: .easeOut(duration: 0.18))
                ) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else if phase.error != nil {
                        ZStack {
                            OCTheme.fieldBackground
                            Image(systemName: "photo")
                                .foregroundColor(OCTheme.tertiaryText)
                        }
                    } else {
                        ZStack {
                            OCTheme.fieldBackground
                            ProgressView().scaleEffect(0.6)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
