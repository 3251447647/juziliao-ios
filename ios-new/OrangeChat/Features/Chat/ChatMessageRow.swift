import Foundation
import UIKit
import SwiftUI

struct ChatImageTarget: Identifiable {
    let id: String
    let url: URL
}

enum ChatMedia {
    /// Android `mediaBubbleSize`：最大 240×320、最小边 48，按图片真实宽高比钳制。
    static func bubbleSize(for message: Message) -> CGSize {
        let ratio = aspectRatio(for: message)
        let maxWidth: CGFloat = 240
        let maxHeight: CGFloat = 320
        let minSide: CGFloat = 48
        var width = maxWidth
        var height = width / ratio
        if height > maxHeight {
            height = maxHeight
            width = height * ratio
        }
        if width < minSide {
            width = minSide
            height = width / ratio
        }
        if height < minSide {
            height = minSide
            width = height * ratio
        }
        return CGSize(
            width: min(max(width, minSide), maxWidth),
            height: min(max(height, minSide), maxHeight)
        )
    }

    /// Android `stickerBubbleSize`：最大边 120、最小边 36，保持宽高比。
    static func stickerSize(for message: Message) -> CGSize {
        let ratio = aspectRatio(for: message)
        let maxEdge: CGFloat = 120
        let minEdge: CGFloat = 36
        if ratio >= 1 {
            return CGSize(width: maxEdge, height: min(max(maxEdge / ratio, minEdge), maxEdge))
        }
        return CGSize(width: min(max(maxEdge * ratio, minEdge), maxEdge), height: maxEdge)
    }

    static func aspectRatio(for message: Message) -> CGFloat {
        let size = MediaContent.size(from: message.content)
        var ratio: CGFloat = 4.0 / 3.0
        if let size, size.width > 0, size.height > 0 {
            ratio = CGFloat(size.width) / CGFloat(size.height)
        } else if let width = message.mediaWidth, let height = message.mediaHeight, width > 0, height > 0 {
            ratio = CGFloat(width) / CGFloat(height)
        }
        guard ratio.isFinite, ratio > 0 else { return 4.0 / 3.0 }
        return ratio
    }

    static func imageURL(for message: Message) -> URL? {
        // mediaUrl 可能为空串（如本地乐观消息/部分回退路径），此时不能直接 ?? 交给 content，
        // 否则 mediaUrl=="" 会被当成有效值而不回退到 content.url，最终解析成 nil → 灰底占位。
        let trimmed = message.mediaUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let raw = trimmed.isEmpty ? MediaContent.mediaURL(from: message.content) : trimmed
        return Endpoints.mediaURL(raw)
    }

    /// 与主地址相对的那个来源（mediaUrl ⇄ content.url），供加载失败时重试。
    static func altImageURL(for message: Message) -> URL? {
        let trimmed = message.mediaUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fromContent = MediaContent.mediaURL(from: message.content)
        let raw = trimmed.isEmpty ? trimmed : fromContent
        return Endpoints.mediaURL(raw)
    }

    static func isSticker(_ message: Message) -> Bool {
        message.type == "image" && MediaContent.isSticker(from: message.content)
    }

    /// Android `VideoUtil.formatDuration`：秒数格式化成 mm:ss。
    static func durationText(_ seconds: Int) -> String {
        let total = max(0, seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - 消息行

/// 单条消息：Android `MessageItem` —— 行内边距 14/12、头像 40 圆角 12、气泡最大宽 280。
struct ChatMessageRow: View {
    let message: Message
    let card: ChatCardPayload?
    let isMine: Bool
    let showName: Bool
    let senderName: String
    let roleLabel: String
    let senderVipLevel: Int
    let senderPretty: Bool
    let senderOrangeId: String
    let myAvatar: String?
    let myName: String
    let selecting: Bool
    let selected: Bool
    let isPlayingVoice: Bool
    let readLabel: String?
    let onImageTap: (URL) -> Void
    let onVideoTap: (URL) -> Void
    let onCardTap: () -> Void
    let onVoiceTap: () -> Void
    let onLongPress: () -> Void
    let onSelectToggle: () -> Void
    let onReplyTap: (Int) -> Void
    /// Android `MessageItem.onAvatarClick`：点非本人头像 push UserProfile(userId, groupId)。
    var onAvatarTap: (() -> Void)? = nil
    /// 该条消息 @ 了我（含 @全体成员）：气泡用浅蓝底高亮，对齐 Android `mentionOnMine` 语义。
    var mentionsMe: Bool = false
    /// 搜索定位到本消息时短暂高亮（与 @我 用同一套底色，不改文字颜色）。
    var highlighted: Bool = false

    @State private var suppressTap = false

    var body: some View {
        SwiftUI.Group {
            if message.isRecalled {
                recalledLine
            } else {
                messageRow
            }
        }
    }

    // MARK: 撤回提示

    private var recalledLine: some View {
        Text(recalledText)
            .font(OCFont.captionSmall)
            .foregroundColor(OCTheme.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.45) {
                onLongPress()
            }
    }

    private var recalledText: String {
        let byAdmin = (message.recalledBy ?? 0) > 0 && message.recalledBy != message.senderId
        if byAdmin || showName { return "管理员撤回了一条消息" }
        return isMine ? "你撤回了一条消息" : "对方撤回了一条消息"
    }

    // MARK: 正常消息

    private var messageRow: some View {
        HStack(alignment: .top, spacing: 8) {
            if selecting && !isMine {
                selectionMark
            }
            if !isMine {
                avatar
            }
            if selecting && isMine {
                Spacer(minLength: 0)
            }
            bodyColumn
            // Android `MessageItem`：头像用 `Modifier.clickable(onClick = onAvatarClick)`，不参与长按菜单。
            if isMine {
                avatar
                    .highPriorityGesture(
                        TapGesture().onEnded {
                            if !selecting {
                                onAvatarTap?()
                            }
                        }
                    )
            }
            if selecting && !isMine {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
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
            size: 40,
            corner: OCTheme.avatarChatRadius,
            name: isMine ? myName : senderName,
            isGroup: false,
            vipLevel: 0,
            pretty: false
        )
        .contentShape(Circle())
        .onTapGesture {
            if selecting {
                onSelectToggle()
            } else if !isMine {
                onAvatarTap?()
            }
        }
    }

    /// 气泡列：群聊昵称在上（下 2），气泡后紧跟已读标签（上 3、右 4，10sp），与 Android `MessageItem` 一致。
    private var bodyColumn: some View {
        VStack(alignment: isMine ? .trailing : .leading, spacing: 0) {
            if showName {
                nameLine
                    .padding(.bottom, 2)
            }
            content
                .frame(maxWidth: 280, alignment: isMine ? .trailing : .leading)
                .allowsHitTesting(!selecting)
            if let readLabel {
                Text(readLabel)
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 3)
                    .padding(.trailing, 4)
            }
        }
    }

    /// 群聊对方昵称：11sp，会员/靓号配色优先、否则 TextSecondary；后接角色角标与徽章。
    /// 昵称 + 群主 + VIP + 靓号 必须从左依次紧贴，不能因为父级拉伸而散到右边：
    /// nameLine 整体 fixedSize 不参与外部拉伸，Text 自身也不再限宽拉满。
    private var nameLine: some View {
        HStack(spacing: 4) {
            Text(senderName)
                .font(OCFont.captionSmall)
                .foregroundColor(
                    OCTheme.nicknameColor(
                        vipLevel: senderVipLevel,
                        pretty: senderPretty,
                        fallback: OCTheme.secondaryText
                    )
                )
                .lineLimit(1)
                .fixedSize()
            if !roleLabel.isEmpty {
                OCGroupRoleBadge(label: roleLabel)
            }
            if senderVipLevel > 0 {
                OCVipBadge(level: senderVipLevel)
            }
            if senderPretty {
                OCCompactPrettyBadge(number: senderOrangeId, showNumber: false)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.leading, 4)
    }

    private var selectionMark: some View {
        Image(systemName: selected ? "checkmark.square.fill" : "square")
            .font(OCFont.iconLarge)
            .foregroundColor(selected ? OCTheme.orange : OCTheme.secondaryText)
            .frame(width: 24, height: 40)
    }

    @ViewBuilder
    private var content: some View {
        if let card {
            ChatCardBubble(card: card, isMine: isMine, onTap: handleCardTap)
        } else if ChatCardPayload.isCardContent(message.content) {
            genericBubble(text: "[卡片消息]")
        } else if message.type == "image" {
            if message.isVideo { videoBlock } else { imageBlock }
        } else if message.type == "voice" {
            voiceBubble
        } else if message.isVideo {
            videoBlock
        } else {
            textBubble
        }
    }

    // MARK: 文本气泡

    private var textBubble: some View {
        let raw = (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let decoded = MediaContent.text(from: message.content) ?? raw
        // 非卡片消息却携带 JSON 原文（历史/异常数据）时不在气泡里裸显，避免看到 {…}。
        let looksLikeJSON = decoded.hasPrefix("{") || decoded.hasPrefix("[")
        let shown = decoded.isEmpty ? "[空消息]" : (looksLikeJSON ? "[消息]" : decoded)
        let reply = message.replyTo
        return ChatBubble(isMine: isMine, mentionHighlight: mentionsMe || highlighted, content: {
            VStack(alignment: .leading, spacing: 6) {
                if let reply {
                    replyQuote(reply)
                }
                Text(ChatMentionDecorator.attributed(shown, isMine: isMine))
                    .font(OCFont.bodyLarge)
                    .lineSpacing(OCLineHeight.bodyLarge)
                    .foregroundColor(isMine ? OCTheme.bubbleTextMine : OCTheme.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        })
    }

    private func replyQuote(_ reply: ReplyTo) -> some View {
        // 对齐 Android：引用块在气泡内部（同底色块 + 下方 6 间距）。
        return ChatReplyQuote(reply: reply, isMine: isMine, onTap: { jumpToReply(reply) })
    }

    private func jumpToReply(_ reply: ReplyTo) {
        if let id = reply.messageId, id > 0 {
            onReplyTap(id)
        }
    }

    // MARK: 图片 / 表情

    private var imageBlock: some View {
        ChatMediaBlock(
            url: ChatMedia.imageURL(for: message),
            reply: message.replyTo,
            sticker: ChatMedia.isSticker(message),
            imageSize: ChatMedia.bubbleSize(for: message),
            stickerSize: ChatMedia.stickerSize(for: message),
            isMine: isMine,
            onImageTap: { handleImageTap($0) },
            onReplyTap: { jumpToReply($0) },
            altURL: ChatMedia.altImageURL(for: message)
        )
    }

    // MARK: 语音气泡

    private var voiceBubble: some View {
        let reply = message.replyTo
        let seconds = max(1, message.duration ?? 0)
        return Button(action: handleVoiceTap) {
            ChatBubble(isMine: isMine, content: {
                VStack(alignment: .leading, spacing: 5) {
                    if let reply {
                        replyQuote(reply)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "mic.fill")
                            .font(OCFont.iconRegular)
                            .foregroundColor(
                                isPlayingVoice
                                    ? OCTheme.orangeDeep
                                    : (isMine ? OCTheme.bubbleTextMine : OCTheme.text)
                            )
                        VoiceWaveform(
                            color: isPlayingVoice
                                ? OCTheme.orange
                                : (isMine ? OCTheme.bubbleTextMine.opacity(0.8) : OCTheme.text.opacity(0.8)),
                            seed: seconds + message.id + (message.senderId ?? 0)
                        )
                        .padding(.leading, 2)
                        Text("\(seconds)\"")
                            .font(OCFont.bodySmall)
                            .foregroundColor(isMine ? OCTheme.bubbleTextMine : OCTheme.text)
                            .padding(.leading, 2)
                    }
                }
                .frame(minWidth: 86, alignment: .leading)
            })
        }
        .buttonStyle(.plain)
    }

    private func genericBubble(text: String) -> some View {
        ChatBubble(isMine: isMine, content: {
            Text(text)
                .font(OCFont.bodyLarge)
                .lineSpacing(OCLineHeight.bodyLarge)
                .foregroundColor(isMine ? OCTheme.bubbleTextMine : OCTheme.text)
        })
    }

    // MARK: 视频气泡

    /// Android `VideoBubble`：深色底 + 居中播放圆钮 + 右下角时长（mm:ss），点按全屏播放。
    private var videoBlock: some View {
        let size = ChatMedia.bubbleSize(for: message)
        let url = ChatMedia.imageURL(for: message)
        return VStack(alignment: .leading, spacing: 5) {
            if let reply = message.replyTo {
                replyQuote(reply)
            }
            Button {
                if let url, !suppressTap {
                    onVideoTap(url)
                }
                suppressTap = false
            } label: {
                ZStack {
                    Color(hex: 0x17171C)
                    Image(systemName: "video.fill")
                        .font(OCFont.regular(26))
                        .foregroundColor(.white.opacity(0.20))
                    ZStack {
                        Circle()
                            .fill(Color(hex: 0x8A000000))
                        Image(systemName: "play.fill")
                            .font(OCFont.semibold(20))
                            .foregroundColor(.white)
                            .offset(x: 1)
                    }
                    .frame(width: 52, height: 52)
                    if let seconds = message.duration, seconds > 0 {
                        Text(ChatMedia.durationText(seconds))
                            .font(OCFont.labelSmall)
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: 0x66000000))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放视频")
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

// MARK: - 图片 / 表情块

/// 图片消息：引用块在气泡外、图片圆角 16（表情 8）、失败态灰底图标。
/// 单独成结构体，避免在消息行里堆叠多种 AsyncImage 泛型分支。
private struct ChatMediaBlock: View {
    let url: URL?
    let reply: ReplyTo?
    let sticker: Bool
    let imageSize: CGSize
    let stickerSize: CGSize
    let isMine: Bool
    let onImageTap: (URL) -> Void
    let onReplyTap: (ReplyTo) -> Void
    /// 备用地址（content.url 与 mediaUrl 取另一个），主地址加载失败时自动重试，
    /// 覆盖「mediaUrl 与 content.url 其一异常」的服务端历史数据。
    var altURL: URL? = nil

    @State private var image: UIImage? = nil
    @State private var failed = false

    private var targetSize: CGSize { sticker ? stickerSize : imageSize }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let reply {
                ChatReplyQuote(reply: reply, isMine: isMine, onTap: { onReplyTap(reply) })
            }
            if let url {
                Button {
                    onImageTap(url)
                } label: {
                    mediaBody
                }
                .buttonStyle(.plain)
            } else {
                fallback
                    .frame(width: 96, height: 96)
            }
        }
        .task(id: taskKey) { await load() }
    }

    @ViewBuilder
    private var mediaBody: some View {
        let size = targetSize
        let radius = sticker ? OCTheme.avatarCommentRadius : OCTheme.cardRadius
        ZStack {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else if failed {
                fallback
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(OCTheme.fieldBackground)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(sticker ? Color.clear : OCTheme.separator)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private var taskKey: String {
        "\(url?.absoluteString ?? "")|\(altURL?.absoluteString ?? "")"
    }

    private func load() async {
        guard let primary = url else { return }
        // 先读缓存（含头像/气泡同一 ImagePipeline 缓存）。按 @3x 取像素下采样尺寸。
        let requested = max(targetSize.width, targetSize.height)
        let pixel = max(requested * 3, 480)
        if let cached = ImagePipeline.shared.cached(for: primary, maxPixelSize: pixel) {
            image = cached
            failed = false
            return
        }
        if let hit = await ImagePipeline.shared.image(for: primary, maxPixelSize: pixel) {
            if Task.isCancelled { return }
            image = hit
            failed = false
            return
        }
        // 主地址失败：尝试备用地址（content.url / mediaUrl 的另一个）。
        if let alt = altURL, alt.absoluteString != primary.absoluteString,
           let hit = await ImagePipeline.shared.image(for: alt, maxPixelSize: pixel) {
            if Task.isCancelled { return }
            image = hit
            failed = false
            return
        }
        if Task.isCancelled { return }
        failed = true
    }

    private var fallback: some View {
        ZStack {
            OCTheme.fieldBackground
            Image(systemName: "photo")
                .font(OCFont.iconLarge)
                .foregroundColor(OCTheme.tertiaryText)
        }
    }
}

// MARK: - 语音波形

/// Android `VoiceWaveform`：12 根 4dp 圆角竖条，高度由种子决定，仅用于视觉。
private struct VoiceWaveform: View {
    let color: Color
    let seed: Int

    var body: some View {
        let bars = 12
        let width: CGFloat = 64
        let height: CGFloat = 16
        let gap = width / CGFloat(bars)
        let barWidth = gap * 0.42
        HStack(spacing: 0) {
            ForEach(0..<bars, id: \.self) { index in
                let factor = 0.3 + CGFloat((seed >> (index % 12)) & 7) / 10
                let barHeight = min(max(height * factor, 4), height)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color)
                    .frame(width: barWidth, height: barHeight)
                    .frame(width: gap)
            }
        }
        .frame(width: width, height: height, alignment: .center)
    }
}

// MARK: - 引用块

/// 气泡内引用块：Android `ReplyQuote` —— 12sp/16 行高、最多 2 行、圆角 6、内边距 8/5。
private struct ChatReplyQuote: View {
    let reply: ReplyTo
    let isMine: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            (nameText + Text("：" + reply.displayPreview))
                .font(OCFont.bodySmall)
                .lineSpacing(4)
                .foregroundColor(isMine ? OCTheme.bubbleTextMine.opacity(0.88) : OCTheme.secondaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(isMine ? OCTheme.bubbleMineQuoteFill : OCTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var nameText: Text {
        Text(reply.displaySenderName).fontWeight(.medium)
    }
}

// MARK: - 气泡

/// 气泡：Android 形状 topStart/topEnd = 16，靠头像一侧底角 = 4，另一侧 = 16；内边距 14/10。
struct ChatBubble<Content: View>: View {
    let isMine: Bool
    let content: Content
    /// 被 @ 的气泡用浅蓝底（Android `mentionOnMine`），只在对方气泡上生效。
    var mentionHighlight: Bool = false

    init(isMine: Bool, mentionHighlight: Bool = false, @ViewBuilder content: () -> Content) {
        self.isMine = isMine
        self.mentionHighlight = mentionHighlight
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                isMine
                    ? AnyShapeStyle(OCTheme.bubbleMine)
                    : (mentionHighlight
                        ? AnyShapeStyle(OCTheme.mentionBubble)
                        : AnyShapeStyle(OCTheme.bubbleOther))
            )
            .clipShape(ChatBubbleShape(isMine: isMine))
    }
}

struct ChatBubbleShape: Shape {
    let isMine: Bool

    func path(in rect: CGRect) -> Path {
        let topStart: CGFloat = 16
        let topEnd: CGFloat = 16
        let bottomEnd: CGFloat = isMine ? 4 : 16
        let bottomStart: CGFloat = isMine ? 16 : 4

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + topStart, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - topEnd, y: rect.minY))
        addCorner(
            to: &path,
            center: CGPoint(x: rect.maxX - topEnd, y: rect.minY + topEnd),
            radius: topEnd,
            start: -90,
            end: 0
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomEnd))
        addCorner(
            to: &path,
            center: CGPoint(x: rect.maxX - bottomEnd, y: rect.maxY - bottomEnd),
            radius: bottomEnd,
            start: 0,
            end: 90
        )
        path.addLine(to: CGPoint(x: rect.minX + bottomStart, y: rect.maxY))
        addCorner(
            to: &path,
            center: CGPoint(x: rect.minX + bottomStart, y: rect.maxY - bottomStart),
            radius: bottomStart,
            start: 90,
            end: 180
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + topStart))
        addCorner(
            to: &path,
            center: CGPoint(x: rect.minX + topStart, y: rect.minY + topStart),
            radius: topStart,
            start: 180,
            end: 270
        )
        path.closeSubpath()
        return path
    }

    private func addCorner(
        to path: inout Path,
        center: CGPoint,
        radius: CGFloat,
        start: Double,
        end: Double
    ) {
        guard radius > 0 else { return }
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(start),
            endAngle: .degrees(end),
            clockwise: false
        )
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
                    .font(OCFont.iconSmall)
                    .fontWeight(.bold)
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
