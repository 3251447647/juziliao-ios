import SwiftUI
import UIKit

/// 收藏详情：图片 / 视频 / 文字等完整内容，支持复制、取消收藏、回到原聊天。
struct FavoriteDetailView: View {
    let favorite: FavoriteItem
    var onRemoved: ((Int) -> Void)? = nil

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var removing = false
    @State private var showRemoveConfirm = false
    @State private var viewer: ImageViewerRequest?
    @State private var videoURL: String?

    private var message: Message { favorite.message }

    private var conversationTitle: String {
        let value = (favorite.conversationTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return favorite.conversationType == "group" ? "群聊" : "聊天"
    }

    private var mediaURL: URL? {
        let raw = (message.mediaUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty { return Endpoints.mediaURL(raw) }
        return Endpoints.mediaURL(MediaContent.mediaURL(from: message.content))
    }

    private var plainText: String {
        if let value = MediaContent.text(from: message.content), !value.isEmpty { return value }
        return (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var typeName: String {
        if message.recalled == true { return "已撤回" }
        if message.isVideo { return "视频" }
        switch message.type {
        case "image": return "图片"
        case "voice": return "语音"
        case "video": return "视频"
        case "call": return "通话"
        case "group_notice": return "群公告"
        case "system": return "系统消息"
        default: return "文本"
        }
    }

    private var favoriteTime: String {
        let value = favorite.createdAt ?? message.createdAt
        return TimeText.messageSeparator(value)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    headerCard
                    metaCard
                    contentCard
                }
                .padding(16)
            }
            actionBar
        }
        .background(OCTheme.background)
        .navigationTitle("收藏详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .confirmationDialog(
            "取消后该内容将从收藏列表移除，不影响原聊天记录。",
            isPresented: $showRemoveConfirm,
            titleVisibility: .visible
        ) {
            Button("取消收藏", role: .destructive) { unfavorite() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定取消收藏这条消息？")
        }
        .fullScreenCover(item: $viewer) { request in
            ImageViewer(urls: request.urls, initialIndex: request.initialIndex)
        }
        .fullScreenCover(isPresented: Binding(
            get: { videoURL != nil },
            set: { if !$0 { videoURL = nil } }
        )) {
            VideoPlayerView(url: videoURL ?? "", title: "视频")
        }
    }

    private var headerCard: some View {
        HStack(spacing: 12) {
            OCIconTile(
                icon: favorite.conversationType == "group" ? "person.3.fill" : "bubble.left.fill",
                size: 46
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(conversationTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(favorite.conversationType == "group" ? "群聊收藏" : "聊天收藏")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 6)
        }
        .padding(14)
        .ocCardStyle()
    }

    private var metaCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                metaRow("收藏时间", favoriteTime)
                OCDivider()
                metaRow("发送者", message.senderName)
                OCDivider()
                metaRow("消息类型", typeName)
            }
        }
    }

    private func metaRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 10)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
    }

    private var contentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("完整内容")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            contentView
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ocCardStyle()
    }

    @ViewBuilder
    private var contentView: some View {
        if message.recalled == true {
            Text("该消息已撤回，仅保留收藏记录")
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
        } else if message.isVideo {
            videoView
        } else {
            switch message.type {
            case "image":
                imageView
            case "voice":
                Label("语音 \(TimeText.duration(message.duration ?? 0))", systemImage: "waveform")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
            case "call", "group_notice", "system":
                Text(plainText.isEmpty ? typeName : plainText)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            default:
                Text(plainText.isEmpty ? "暂无内容" : plainText)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var imageView: some View {
        if let url = mediaURL {
            Button {
                viewer = ImageViewerRequest(urls: [url.absoluteString])
            } label: {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        ZStack {
                            OCTheme.fieldBackground
                            ProgressView()
                        }
                        .frame(height: 200)
                    }
                }
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            if !plainText.isEmpty {
                Text(plainText)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text("[图片已失效]")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.secondaryText)
        }
    }

    @ViewBuilder
    private var videoView: some View {
        if let url = mediaURL {
            Button {
                videoURL = url.absoluteString
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(OCTheme.fieldBackground)
                            .frame(width: 64, height: 64)
                        Image(systemName: "play.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(OCTheme.primary)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("视频消息")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(OCTheme.text)
                        Text(TimeText.duration(message.duration ?? 0))
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !plainText.isEmpty {
                Text(plainText)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text("[视频已失效]")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.secondaryText)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            actionButton(icon: "doc.on.doc", title: "复制", tint: OCTheme.text) {
                copyContent()
            }
            actionButton(icon: "star.slash", title: removing ? "取消中…" : "取消收藏", tint: OCTheme.danger) {
                if !removing { showRemoveConfirm = true }
            }
            if let conversationId = message.conversationId, conversationId > 0 {
                NavigationLink {
                    ChatView(conversationId: conversationId)
                } label: {
                    actionLabel(icon: "bubble.left.and.bubble.right.fill", title: "原聊天", tint: OCTheme.primary)
                }
                .buttonStyle(.plain)
            } else {
                actionButton(icon: "bubble.left.and.bubble.right.fill", title: "原聊天", tint: OCTheme.tertiaryText) {
                    app.showToast("原会话不存在或已删除")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(OCTheme.card)
        .overlay(alignment: .top) {
            Rectangle().fill(OCTheme.separator).frame(height: 0.5)
        }
    }

    private func actionButton(
        icon: String,
        title: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            actionLabel(icon: icon, title: title, tint: tint)
        }
        .buttonStyle(OCPressButtonStyle())
        .disabled(removing)
    }

    private func actionLabel(icon: String, title: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
        .foregroundColor(tint)
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
    }

    private func copyContent() {
        let text: String
        if message.recalled == true {
            text = ""
        } else if let url = mediaURL, message.type == "image" || message.isVideo {
            text = url.absoluteString
        } else {
            text = plainText
        }
        guard !text.isEmpty else {
            app.showToast("没有可复制的内容")
            return
        }
        UIPasteboard.general.string = text
        app.showToast("已复制")
    }

    private func unfavorite() {
        guard !removing else { return }
        removing = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.unfavorite(message.id)
                )
                onRemoved?(favorite.id)
                app.showToast("已取消收藏")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            removing = false
        }
    }
}
