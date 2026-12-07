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
                    infoCard
                    contentCard
                }
                .padding(14)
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

    /// 信息卡：16 SemiBold 会话标题 + 3 行「标签 12.5 / 值 13」。
    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(conversationTitle)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
            detailLine("收藏时间", TimeText.full(favorite.createdAt ?? message.createdAt))
            detailLine("发送者", message.senderName)
            detailLine("消息类型", typeName)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 66, alignment: .leading)
            Text(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : value)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 9)
    }

    /// 内容卡：图片 / 文本 / 语音 / 其他。
    private var contentCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            contentView
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var contentView: some View {
        if isImageLike {
            imageView
        } else if message.type == "voice" {
            Text(voiceText)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
            if let duration = message.duration, duration > 0 {
                Text("时长 \(duration) 秒")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 6)
            }
        } else {
            Text(plainText.isEmpty ? typeName : plainText)
                .font(.system(size: 15))
                .lineSpacing(22 - 15 - 2)
                .foregroundColor(OCTheme.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if message.recalled == true {
                Text("原消息已撤回，仅保留收藏记录")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 6)
            }
        }
    }

    private var voiceText: String {
        let value = plainText
        return value.isEmpty ? typeName : value
    }

    private var isImageLike: Bool {
        (message.type == "image" || message.type == "video") && message.recalled != true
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
                .frame(maxHeight: 320)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        } else {
            Text("图片已失效")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
        }
    }

    /// 底部操作条：40dp 胶囊、橙/红奶油底（对齐 Android `DetailAction`）。
    private var actionBar: some View {
        HStack(spacing: 8) {
            actionButton(title: "复制", danger: false) {
                copyContent()
            }
            actionButton(title: removing ? "取消中…" : "取消收藏", danger: true) {
                if !removing { showRemoveConfirm = true }
            }
            if let conversationId = message.conversationId, conversationId > 0 {
                NavigationLink {
                    ChatView(conversationId: conversationId)
                } label: {
                    actionLabel(title: "原聊天", danger: false)
                }
                .buttonStyle(.plain)
            } else {
                actionButton(title: "原聊天", danger: false) {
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

    private func actionButton(title: String, danger: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionLabel(title: title, danger: danger)
        }
        .buttonStyle(.plain)
        .disabled(removing)
    }

    private func actionLabel(title: String, danger: Bool) -> some View {
        Text(title)
            .font(.system(size: 13))
            .foregroundColor(danger ? OCTheme.danger : OCTheme.orange)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(danger ? OCTheme.dangerSoftFill : OCTheme.orangeSoft)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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
