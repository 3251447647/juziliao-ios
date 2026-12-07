import SwiftUI
import PhotosUI

/// 朋友圈列表：文字 + 九宫格图片，点赞 / 评论。
struct MomentsView: View {
    @EnvironmentObject private var app: AppState
    @State private var moments: [Moment] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var showComposer = false
    @State private var previewImage: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if loading && moments.isEmpty {
                    OCLoadingView(text: "正在加载朋友圈…")
                        .padding(.top, 40)
                } else if let errorText, moments.isEmpty {
                    OCErrorView(message: errorText, retry: { Task { await load(showLoading: true) } })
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
                        MomentRow(
                            moment: moment,
                            onLike: { toggleLike(moment) },
                            onPreview: { image in previewImage = image },
                            onComment: { updated in
                                if let index = moments.firstIndex(where: { $0.id == updated.id }) {
                                    moments[index] = updated
                                }
                            }
                        )
                    }
                }
            }
            .padding(12)
        }
        .background(OCTheme.background)
        .navigationTitle("朋友圈")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showComposer = true
                } label: {
                    Image(systemName: "camera.fill")
                }
            }
        }
        .refreshable { await load(showLoading: false) }
        .task { await load(showLoading: moments.isEmpty) }
        .sheet(isPresented: $showComposer) {
            MomentComposerView { created in
                showComposer = false
                if let created {
                    moments.insert(created, at: 0)
                }
            }
        }
        .fullScreenCover(item: Binding(
            get: { previewImage.map { MomentImageBox(url: $0) } },
            set: { previewImage = $0?.url }
        )) { box in
            MomentImagePreview(url: box.url) { previewImage = nil }
        }
    }

    private func load(showLoading: Bool) async {
        if showLoading { loading = true }
        do {
            let page: MomentsPage = try await APIClient.shared.get(
                Endpoints.Path.moments,
                query: ["limit": "30"]
            )
            moments = page.moments
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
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
                if let current = moments.firstIndex(where: { $0.id == moment.id }) {
                    moments[current] = original
                }
                app.showToast(OCPageError.text(of: error))
            }
        }
    }
}

/// fullScreenCover 需要 Identifiable。
private struct MomentImageBox: Identifiable {
    let url: String

    var id: String { url }
}

private struct MomentImagePreview: View {
    let url: String
    let onClose: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AsyncImage(url: Endpoints.mediaURL(url)) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else if phase.error != nil {
                    Text("图片加载失败")
                        .foregroundColor(.white.opacity(0.8))
                } else {
                    ProgressView().tint(.white)
                }
            }
            .padding(12)
        }
        .onTapGesture {
            onClose()
            dismiss()
        }
        .onDisappear(perform: onClose)
    }
}

/// 单条朋友圈。
private struct MomentRow: View {
    let moment: Moment
    let onLike: () -> Void
    let onPreview: (String) -> Void
    let onComment: (Moment) -> Void

    private var author: User { moment.user ?? User() }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            OCAvatar(
                url: author.avatar,
                size: 42,
                corner: 12,
                name: author.displayName,
                vipLevel: author.effectiveVipLevel,
                pretty: author.isPretty
            )
            VStack(alignment: .leading, spacing: 8) {
                header
                if !moment.displayText.isEmpty {
                    Text(moment.displayText)
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !moment.images.isEmpty {
                    imageGrid
                }
                footer
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .ocCardStyle()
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
            Text(Formatters.relative(moment.createdAt))
                .font(.system(size: 11))
                .foregroundColor(OCTheme.tertiaryText)
        }
    }

    private var imageGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)
        let images = Array(moment.images.prefix(9))
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(images.enumerated()), id: \.offset) { item in
                MomentThumb(url: item.element)
                    .contentShape(Rectangle())
                    .onTapGesture { onPreview(item.element) }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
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

                NavigationLink {
                    MomentDetailView(moment: moment) { updated in
                        onComment(updated)
                    }
                } label: {
                    Label(
                        moment.comments.isEmpty ? "评论" : "\(moment.comments.count)",
                        systemImage: "bubble.right"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }

            if !moment.comments.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(moment.comments.prefix(3)) { comment in
                        Text(commentText(comment))
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(2)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    func commentText(_ comment: MomentComment) -> String {
        let name = comment.user?.displayName ?? "好友"
        if let reply = comment.replyToUser, !reply.displayName.isEmpty {
            return "\(name) 回复 \(reply.displayName)：\(comment.text)"
        }
        return "\(name)：\(comment.text)"
    }

}


private struct MomentThumb: View {
    let url: String

    var body: some View {
        GeometryReader { geo in
            AsyncImage(url: Endpoints.mediaURL(url), transaction: Transaction(animation: .easeOut(duration: 0.18))) { phase in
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
            .frame(width: geo.size.width, height: geo.size.width)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// 朋友圈详情：完整文字、图片、评论列表与评论输入。
struct MomentDetailView: View {
    @EnvironmentObject private var app: AppState
    let moment: Moment
    let onChanged: (Moment) -> Void

    @State private var comments: [MomentComment] = []
    @State private var draft = ""
    @State private var submitting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    OCAvatar(
                        url: moment.user?.avatar,
                        size: 44,
                        corner: 12,
                        name: moment.user?.displayName ?? ""
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(moment.user?.displayName ?? "好友")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                        Text(Formatters.relative(moment.createdAt))
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    Spacer(minLength: 0)
                }

                if !moment.displayText.isEmpty {
                    Text(moment.displayText)
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ForEach(Array(moment.images.prefix(9).enumerated()), id: \.offset) { item in
                    AsyncImage(url: Endpoints.mediaURL(item.element)) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(OCTheme.fieldBackground)
                                .frame(height: 160)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                HStack {
                    Label("\(moment.likeCount)", systemImage: moment.liked ? "heart.fill" : "heart")
                        .foregroundColor(moment.liked ? OCTheme.primary : OCTheme.secondaryText)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 13))

                OCSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        if comments.isEmpty {
                            Text("还没有评论，来说两句吧")
                                .font(.system(size: 13))
                                .foregroundColor(OCTheme.secondaryText)
                        } else {
                            ForEach(comments) { comment in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(comment.user?.displayName ?? "好友")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(OCTheme.text)
                                    Text(comment.text)
                                        .font(.system(size: 13))
                                        .foregroundColor(OCTheme.secondaryText)
                                }
                            }
                        }
                        HStack(spacing: 8) {
                            OCInputField(placeholder: "评论…", text: $draft, submitLabel: .send) {
                                submit()
                            }
                            Button("发送") { submit() }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                                 ? OCTheme.tertiaryText : OCTheme.primary)
                                .disabled(submitting)
                        }
                    }
                    .padding(14)
                }
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("动态详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { comments = moment.comments }
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !submitting else { return }
        submitting = true
        Task {
            do {
                let response: MomentCommentResponse = try await APIClient.shared.post(
                    Endpoints.Path.momentComments(moment.id),
                    body: ["text": text]
                )
                comments.append(response.comment)
                draft = ""
                var updated = moment
                updated.comments = comments
                onChanged(updated)
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }
}