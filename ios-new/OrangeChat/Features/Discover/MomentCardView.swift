import SwiftUI

/// 朋友圈单条卡片：作者、正文、九宫格、点赞 / 评论、自己动态的删除入口。
/// 尺寸与间距对齐 Android `MomentsScreen.MomentCard`：
/// 卡片水平 12、圆角 16、内边距 14/14/14/10，头像 44 圆角 14，九宫格间距 5、圆角 10。
struct MomentCardView: View {
    let moment: Moment
    let isMine: Bool
    var showsAuthorLink: Bool = true
    var myId: Int = 0
    var onReply: ((MomentComment) -> Void)? = nil
    var onDeleteComment: ((MomentComment) -> Void)? = nil
    let onLike: () -> Void
    let onComment: () -> Void
    let onDelete: () -> Void
    let onPreview: (Int) -> Void

    /// 当前用户 id：由 MeView / 朋友圈入口统一传入（默认 0 时不显示评论删除）。
    private var author: User { moment.user ?? User() }
    private var imageURLs: [String] { Array(moment.images.prefix(9)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if !moment.displayText.isEmpty {
                Text(moment.displayText)
                    .font(.system(size: 14.5))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(22 - 14.5 - 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }

            if !imageURLs.isEmpty {
                MomentImageGrid(urls: imageURLs, onTap: onPreview)
                    .padding(.top, 10)
            }

            Rectangle()
                .fill(OCTheme.momentHairline)
                .frame(height: 0.6)
                .padding(.top, 9)

            footer

            if !moment.comments.isEmpty {
                commentsPreview
                    .padding(.top, 8)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        .padding(.horizontal, 12)
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 10) {
            authorAvatar
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(author.displayName)
                        .font(.system(size: 14.5, weight: .semibold))
                        .ocNameStyle(vipLevel: author.effectiveVipLevel, pretty: author.isPretty)
                        .lineLimit(1)
                    if author.effectiveVipLevel > 0 {
                        OCTag(text: "VIP\(author.effectiveVipLevel)")
                    }
                }
                Text(TimeText.relative(moment.createdAt))
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 6)
            if isMine {
                Menu {
                    Button(role: .destructive, action: onDelete) {
                        Label("删除动态", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 18))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("删除动态")
            }
        }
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
            size: 44,
            corner: 14,
            name: author.displayName,
            vipLevel: author.effectiveVipLevel,
            pretty: author.isPretty
        )
    }

    // MARK: - 点赞 / 评论

    private var footer: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Button(action: onLike) {
                HStack(spacing: 4) {
                    Image(systemName: moment.liked ? "heart.fill" : "heart")
                        .font(.system(size: 17))
                        .foregroundColor(moment.liked ? OCTheme.orange : OCTheme.secondaryText)
                    Text(moment.liked ? "已赞" : "赞")
                        .font(.system(size: 12, weight: moment.liked ? .medium : .regular))
                        .foregroundColor(moment.liked ? OCTheme.orange : OCTheme.secondaryText)
                    if moment.likeCount > 0 {
                        Text("\(moment.likeCount)")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(moment.liked ? "取消点赞" : "点赞")

            Button(action: onComment) {
                HStack(spacing: 4) {
                    Image(systemName: "bubble.right")
                        .font(.system(size: 17))
                        .foregroundColor(OCTheme.secondaryText)
                    Text("评论")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    if !moment.comments.isEmpty {
                        Text("\(moment.comments.count)")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 评论

    private var commentsPreview: some View {
        VStack(spacing: 0) {
            ForEach(Array(moment.comments.enumerated()), id: \.element.id) { pair in
                commentRow(pair.element)
                    .padding(.vertical, 5)
                if pair.offset != moment.comments.count - 1 {
                    Rectangle()
                        .fill(OCTheme.momentCommentHairline)
                        .frame(height: 0.5)
                        .padding(.vertical, 3)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.creamQuote)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func commentRow(_ comment: MomentComment) -> some View {
        let canDelete = myId > 0 && (comment.user?.id == myId || moment.user?.id == myId)
        return HStack(alignment: .top, spacing: 7) {
            OCAvatar(
                url: comment.user?.avatar,
                size: 28,
                corner: OCTheme.avatarCommentRadius,
                name: comment.user?.displayName ?? ""
            )
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    Text(comment.user?.displayName ?? "好友")
                        .font(.system(size: 11.5, weight: .medium))
                        .ocNameStyle(
                            vipLevel: comment.user?.effectiveVipLevel ?? 0,
                            pretty: comment.user?.isPretty ?? false
                        )
                        .lineLimit(1)
                    if (comment.user?.effectiveVipLevel ?? 0) > 0 {
                        OCTag(text: "VIP\(comment.user?.effectiveVipLevel ?? 0)")
                    }
                }
                HStack(alignment: .top, spacing: 4) {
                    commentBody(comment)
                    if canDelete, let onDeleteComment {
                        Button {
                            onDeleteComment(comment)
                        } label: {
                            Text("删除")
                                .font(.system(size: 10))
                                .foregroundColor(OCTheme.secondaryText)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func commentBody(_ comment: MomentComment) -> some View {
        var text = Text("")
        if let reply = comment.replyToUser,
           !reply.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = text + Text("回复 ").foregroundColor(OCTheme.text)
                + Text(reply.displayName).foregroundColor(OCTheme.orange).fontWeight(.medium)
                + Text("：").foregroundColor(OCTheme.text)
        }
        text = text + Text(comment.text).foregroundColor(OCTheme.text)
        return text
            .font(.system(size: 12))
            .lineSpacing(18 - 12 - 2)
            .fixedSize(horizontal: false, vertical: true)
            .onTapGesture { onReply?(comment) }
    }
}

/// 朋友圈九宫格：1 张 4:3、2 张两列、4 张 2×2、其余 3 列，间距 5、圆角 10（对齐 Android）。
struct MomentImageGrid: View {
    let urls: [String]
    let onTap: (Int) -> Void

    var body: some View {
        let images = Array(urls.prefix(9))
        if images.count == 1 {
            GeometryReader { proxy in
                MomentImageThumb(url: images[0], corner: 12, heightRatio: 3.0 / 4.0)
                    .frame(width: proxy.size.width * 0.72, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { onTap(0) }
            }
            .aspectRatio(0.72 * 4.0 / 3.0, contentMode: .fit)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if images.count == 2 {
            GeometryReader { proxy in
                let side = (proxy.size.width - 5) / 2
                HStack(spacing: 5) {
                    ForEach(Array(images.enumerated()), id: \.offset) { pair in
                        thumb(pair.element, index: pair.offset)
                            .frame(width: side, height: side)
                    }
                }
            }
            .aspectRatio(2.06, contentMode: .fit)
        } else if images.count == 4 {
            GeometryReader { proxy in
                let side = (proxy.size.width - 5) / 2
                VStack(spacing: 5) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 5) {
                            ForEach(0..<2, id: \.self) { column in
                                thumb(images[row * 2 + column], index: row * 2 + column)
                                    .frame(width: side, height: side)
                            }
                        }
                    }
                }
            }
            .aspectRatio(1.012, contentMode: .fit)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            GeometryReader { proxy in
                let side = (proxy.size.width - 10) / 3
                VStack(spacing: 5) {
                    ForEach(0..<rows(images.count), id: \.self) { row in
                        HStack(spacing: 5) {
                            ForEach(0..<3, id: \.self) { column in
                                let index = row * 3 + column
                                if index < images.count {
                                    thumb(images[index], index: index)
                                        .frame(width: side, height: side)
                                } else {
                                    Color.clear.frame(width: side, height: side)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .aspectRatio(gridAspect(images.count), contentMode: .fit)
        }
        .toolbar(.hidden, for: .tabBar)
    }

    /// 单图按容器宽度 72% 展示（对齐 Android `fillMaxWidth(0.72f)`）。

    private func rows(_ count: Int) -> Int { (count + 2) / 3 }

    /// 3 列网格整体宽高比：`3 / (rows * 1 + spacing)`（近似，用于占位定高）。
    private func gridAspect(_ count: Int) -> CGFloat {
        let rowCount = CGFloat(rows(count))
        return (rowCount * 1.0) / (rowCount + 0.035)
    }

    private func thumb(_ url: String, index: Int) -> some View {
        MomentImageThumb(url: url, corner: 10, heightRatio: 1)
            .contentShape(Rectangle())
            .onTapGesture { onTap(index) }
    }
}

/// 朋友圈缩略图：正方形裁切、失败占位、加载中转圈。
struct MomentImageThumb: View {
    let url: String
    var corner: CGFloat = 10
    var heightRatio: CGFloat = 1

    var body: some View {
        Color.clear
            .aspectRatio(heightRatio, contentMode: .fit)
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
                                .font(.system(size: 16))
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
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .toolbar(.hidden, for: .tabBar)
    }
}

