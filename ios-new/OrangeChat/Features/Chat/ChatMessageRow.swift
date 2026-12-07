import Foundation
import SwiftUI

struct ChatImageTarget: Identifiable {
    let id: String
    let url: URL
}

enum ChatMedia {
    /// 气泡内图片宽高比，按 180pt 宽、最大 240pt 高做钳制。
    static func aspectRatio(for message: Message) -> CGFloat {
        let size = MediaContent.size(from: message.content)
        var ratio: CGFloat = 4.0 / 3.0
        if let size, size.width > 0, size.height > 0 {
            ratio = CGFloat(size.width) / CGFloat(size.height)
        } else if let width = message.mediaWidth, let height = message.mediaHeight, width > 0, height > 0 {
            ratio = CGFloat(width) / CGFloat(height)
        }
        let minRatio: CGFloat = 180.0 / 240.0
        let maxRatio: CGFloat = 240.0 / 120.0
        return min(max(ratio, minRatio), maxRatio)
    }

    static func imageURL(for message: Message) -> URL? {
        Endpoints.mediaURL(message.mediaUrl ?? MediaContent.mediaURL(from: message.content))
    }

    static func isSticker(_ message: Message) -> Bool {
        message.type == "image" && MediaContent.isSticker(from: message.content)
    }
}

// MARK: - 消息行

struct ChatMessageRow: View {
    let message: Message
    let card: ChatCardPayload?
    let isMine: Bool
    let showName: Bool
    let senderName: String
    let roleLabel: String
    let myAvatar: String?
    let myName: String
    let selecting: Bool
    let selected: Bool
    let isPlayingVoice: Bool
    let onImageTap: (URL) -> Void
    let onCardTap: () -> Void
    let onVoiceTap: () -> Void
    let onLongPress: () -> Void
    let onSelectToggle: () -> Void
    let onReplyTap: (Int) -> Void

    @State private var suppressTap = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if selecting && !isMine {
                selectionMark
            }
            if !isMine {
                avatar
            }
            bodyColumn
            if isMine {
                avatar
            }
            if selecting && isMine {
                selectionMark
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
        .background(selected ? OCTheme.primarySoft.opacity(0.85) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            if selecting {
                onSelectToggle()
            }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                if selecting {
                    onSelectToggle()
                } else {
                    suppressTap = true
                    onLongPress()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.90) {
                        suppressTap = false
                    }
                }
            }
        )
    }

    private var avatar: some View {
        OCAvatar(
            url: isMine ? myAvatar : message.sender?.avatar,
            size: 38,
            corner: 12,
            name: isMine ? myName : senderName,
            isGroup: false
        )
    }

    private var bodyColumn: some View {
        VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
            if showName {
                nameLine
            }
            if let reply = message.replyTo, !message.isRecalled {
                ChatReplyQuote(reply: reply, isMine: isMine) {
                    if let id = reply.messageId, id > 0 {
                        onReplyTap(id)
                    }
                }
                .allowsHitTesting(!selecting)
            }
            content
                .allowsHitTesting(!selecting)
        }
        .frame(maxWidth: 300, alignment: isMine ? .trailing : .leading)
    }

    private var nameLine: some View {
        HStack(spacing: 4) {
            Text(senderName)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
            if !roleLabel.isEmpty {
                Text(roleLabel)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(roleLabel == "群主" ? OCTheme.goldText : OCTheme.primary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(OCTheme.primarySoft)
                    .clipShape(Capsule())
            }
        }
        .padding(.leading, 4)
    }

    private var selectionMark: some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 20, weight: .medium))
            .foregroundColor(selected ? OCTheme.primary : OCTheme.tertiaryText)
            .frame(width: 24, height: 38)
    }

    @ViewBuilder
    private var content: some View {
        if message.isRecalled {
            Text(isMine ? "你撤回了一条消息" : "对方撤回了一条消息")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.tertiaryText)
                .padding(.vertical, 4)
        } else if let card {
            ChatCardBubble(card: card, isMine: isMine, onTap: handleCardTap)
        } else if ChatCardPayload.isCardContent(message.content) {
            genericBubble(text: "[卡片消息]")
        } else if message.type == "image" {
            imageContent
        } else if message.type == "voice" {
            voiceContent
        } else if message.type == "video" {
            genericBubble(text: "[视频]")
        } else {
            textContent
        }
    }

    private var textContent: some View {
        let text = MediaContent.text(from: message.content)
            ?? (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatBubble(isMine: isMine) {
            Text(text.isEmpty ? "[空消息]" : text)
                .font(.system(size: 15))
                .foregroundColor(isMine ? OCTheme.bubbleTextMine : OCTheme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var imageContent: some View {
        if ChatMedia.isSticker(message) {
            stickerContent
        } else if let url = ChatMedia.imageURL(for: message) {
            Button {
                handleImageTap(url)
            } label: {
                imageView(url: url, ratio: ChatMedia.aspectRatio(for: message))
            }
            .buttonStyle(.plain)
        } else {
            genericBubble(text: "[图片]")
        }
    }

    private func imageView(url: URL, ratio: CGFloat) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
            case .failure:
                imageFallback
            default:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(OCTheme.fieldBackground)
            }
        }
        .frame(width: 180, height: max(120, 180 / ratio))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var imageFallback: some View {
        ZStack {
            OCTheme.fieldBackground
            Image(systemName: "photo")
                .font(.system(size: 24))
                .foregroundColor(OCTheme.tertiaryText)
        }
    }

    @ViewBuilder
    private var stickerContent: some View {
        if let url = ChatMedia.imageURL(for: message) {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFit()
                } else {
                    imageFallback
                }
            }
            .frame(width: 110, height: 110)
        } else {
            Text("[表情]")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
                .padding(10)
                .background(OCTheme.bubbleOther)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.bubbleRadius, style: .continuous))
        }
    }

    private var voiceContent: some View {
        Button(action: handleVoiceTap) {
            ChatBubble(isMine: isMine) {
                HStack(spacing: 7) {
                    Image(systemName: isPlayingVoice ? "waveform.circle.fill" : "waveform")
                        .font(.system(size: 15))
                        .foregroundColor(isMine ? .white : OCTheme.primary)
                    Text("\(max(1, message.duration ?? 0))\"")
                        .font(.system(size: 14))
                        .foregroundColor(isMine ? OCTheme.bubbleTextMine : OCTheme.text)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func genericBubble(text: String) -> some View {
        ChatBubble(isMine: isMine) {
            Text(text)
                .font(.system(size: 15))
                .foregroundColor(isMine ? OCTheme.bubbleTextMine : OCTheme.text)
        }
    }

    private func handleImageTap(_ url: URL) {
        if suppressTap {
            suppressTap = false
        } else {
            onImageTap(url)
        }
    }

    private func handleCardTap() {
        if suppressTap {
            suppressTap = false
        } else {
            onCardTap()
        }
    }

    private func handleVoiceTap() {
        if suppressTap {
            suppressTap = false
        } else {
            onVoiceTap()
        }
    }
}

// MARK: - 引用块

private struct ChatReplyQuote: View {
    let reply: ReplyTo
    let isMine: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 2) {
                Text(reply.displaySenderName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(isMine ? OCTheme.primaryDark : OCTheme.primary)
                    .lineLimit(1)
                Text(reply.displayPreview)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: 230, alignment: .leading)
            .background(OCTheme.quoteFill)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 气泡

struct ChatBubble<Content: View>: View {
    let isMine: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(bubbleBackground)
            .clipShape(
                RoundedRectangle(cornerRadius: OCTheme.bubbleRadius, style: .continuous)
            )
    }

    private var bubbleBackground: AnyShapeStyle {
        if isMine {
            return AnyShapeStyle(OCTheme.bubbleMine)
        }
        return AnyShapeStyle(OCTheme.bubbleOther)
    }
}

// MARK: - 图片查看

struct ChatImageViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .padding(12)
        }
        .onTapGesture { dismiss() }
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.2))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(16)
        }
    }
}
