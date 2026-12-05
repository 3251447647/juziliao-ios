import SwiftUI
import Foundation
import UIKit
import AVKit
import AVFoundation

@MainActor
struct ChatMessageRow: View {
    let message: ChatMessage
    let previous: ChatMessage?
    let isGroup: Bool
    let isMine: Bool
    let peerReadId: Int
    let showReadState: Bool
    let onRetry: () -> Void
    let onImageTap: () -> Void
    let onVoiceTap: () -> Void
    let onLookup: (String) -> Void
    var onAvatarTap: (() -> Void)? = nil
    var onMention: (() -> Void)? = nil
    var onLongPress: (() -> Void)? = nil
    var onReplyTap: ((Int) -> Void)? = nil
    var onMentionUser: ((Int) -> Void)? = nil
    var onCardTap: ((ChatCard) -> Void)? = nil
    var onCallCardTap: ((ChatCard) -> Void)? = nil
    var onNoticeTap: (() -> Void)? = nil
    var onGroupCardTap: ((ChatCard) -> Void)? = nil
    var onUserCardTap: ((ChatCard) -> Void)? = nil
    var mentionDirectory: [String: Int] = [:]
    var mentionRevision: Int = 0
    var isHighlighted: Bool = false
    var isActionSelected: Bool = false
    /// 单聊对方昵称：用于通话卡片的「我打给 X / X 打给我」。
    var peerName: String = ""

    @EnvironmentObject private var app: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var player = VoicePlayer.shared
    @State private var phoneNumber: String?
    @State private var videoPlayer: AVPlayer?
    @State private var mediaPixelSize: CGSize?
    @State private var captionExpanded = false
    @State private var noticeExpanded = false
    @State private var noticeViewerItem: ImageViewerItem?
    @State private var videoFullScreenItem: VideoPlaybackItem?

    var body: some View {
        rowBody
            .fullScreenCover(item: $noticeViewerItem) { item in
                ImageViewer(item: item)
            }
    }

    private var rowBody: some View {
        VStack(spacing: 8) {
            if TimeText.shouldShowSeparator(message, previous: previous) {
                Text(TimeText.messageSeparator(message.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.04))
                    .clipShape(Capsule())
                    .padding(.vertical, 2)
            }

            if message.isSystem {
                interactive(
                    Text(message.content)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 2)
                )
            } else if message.isRecalled {
                interactive(
                    Text(message.recallText(isMine: isMine))
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 2)
                )
            } else {
                contentRow
            }

            if showReadState && isMine && message.serverId != nil {
                Text(peerReadId >= (message.serverId ?? 0) ? "已读" : "未读")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.trailing, 48)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(OCTheme.primary.opacity(isActionSelected ? 0.10 : (isHighlighted ? 0.12 : 0)))
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(OCTheme.primary.opacity(isActionSelected ? 0.45 : 0), lineWidth: 1.2)
            }
            .padding(.horizontal, -6)
            .padding(.vertical, -4)
        )
        .animation(.easeInOut(duration: 0.25), value: isHighlighted)
    }

    /// 自定义长按：弹出消息上方的悬浮工具栏，不再使用系统 contextMenu。
    private func interactive<Content: View>(_ content: Content) -> some View {
        content.simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35).onEnded { _ in
                guard let onLongPress else { return }
                OCHaptics.impact(.medium)
                onLongPress()
            }
        )
    }

    private var contentRow: some View {
        HStack(alignment: .top, spacing: 10) {
            if isMine {
                Spacer(minLength: 44)
            } else {
                avatar
            }

            interactive(VStack(alignment: isMine ? .trailing : .leading, spacing: nameSpacing) {
                if isGroup && !isMine && !message.senderName.isEmpty {
                    HStack(spacing: 4) {
                        OCUserNameLine(
                            name: message.senderName,
                            vipLevel: message.vipLevel,
                            pretty: message.isPretty,
                            prettyNumber: "",
                            font: .system(size: 12),
                            fallback: OCTheme.secondaryText,
                            badgeHeight: 12,
                            animatedBadges: false
                        )
                        if let roleTitle = message.senderGroupRoleTitle {
                            groupRoleBadge(roleTitle, isOwner: message.senderGroupRoleKey == "owner")
                        }
                    }
                    .padding(.leading, 2)
                    .frame(height: 15)
                }

                HStack(alignment: .center, spacing: 6) {
                    if isMine && message.status == .failed {
                        Button(action: onRetry) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 19))
                                .foregroundColor(OCTheme.danger)
                        }
                        .buttonStyle(.plain)
                    }
                    bubble
                }
            })

            if isMine {
                avatar
            } else {
                Spacer(minLength: 44)
            }
        }
    }

    /// 群名字与气泡整体上移：名字贴头像顶部，名字与气泡间距 3.5。
    private var nameSpacing: CGFloat {
        isGroup && !isMine ? 3.5 : 5
    }

    /// 群职务角标：群主橙金底白字，管理员浅橙底橙字，与 VIP / 靓号徽章并列展示。
    private func groupRoleBadge(_ title: String, isOwner: Bool) -> some View {
        Text(title)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundColor(isOwner ? .white : OCTheme.primaryDark)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .frame(height: 14)
            .background(
                SwiftUI.Group {
                    if isOwner {
                        OCTheme.goldGradient
                    } else {
                        OCTheme.primary.opacity(0.16)
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var avatar: some View {
        OCAvatar(
            url: message.senderAvatar,
            size: 40,
            corner: 12,
            name: message.senderName,
            vipLevel: message.vipLevel,
            pretty: message.isPretty
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture {
            _ = onAvatarTap?()
        }
        .onLongPressGesture(minimumDuration: 0.45, perform: {
            OCHaptics.impact(.medium)
            _ = onMention?()
        })
    }

    @ViewBuilder
    private var bubble: some View {
        if message.isVideo {
            videoBubble
        } else {
            switch message.type {
            case "image":
                imageBubble
            case "voice":
                voiceBubble
            default:
                if let call = message.callCard {
                    cardBubble(call)
                } else if message.isGroupNotice {
                    noticeBubble(message.groupNotice)
                } else if let card = message.card {
                    if card.isGroupCard {
                        groupCardBubble(card)
                    } else if card.isUserCard {
                        userCardBubble(card)
                    } else if card.isGroupNotice {
                        noticeBubble(message.groupNotice)
                    } else {
                        cardBubble(card)
                    }
                } else if message.content.hasPrefix(ChatCard.prefix) {
                    cardUnavailableBubble
                } else {
                    textBubble
                }
            }
        }
    }

    @ViewBuilder
    private func replyQuote(_ reply: ReplyTo, onGradient: Bool) -> some View {
        if let onReplyTap, let messageId = reply.messageId {
            Button {
                onReplyTap(messageId)
            } label: {
                replyQuoteContent(reply, onGradient: onGradient)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("定位原消息")
        } else {
            replyQuoteContent(reply, onGradient: onGradient)
        }
    }

    private func replyQuoteContent(_ reply: ReplyTo, onGradient: Bool) -> some View {
        HStack(alignment: .top, spacing: 5) {
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(onGradient ? Color.white.opacity(0.8) : OCTheme.primary.opacity(0.55))
                .frame(width: 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(reply.displaySenderName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(onGradient ? Color.white.opacity(0.95) : OCTheme.primary)
                    .lineLimit(1)
                Text(replyPreviewText(reply))
                    .font(.system(size: 11))
                    .foregroundColor(onGradient ? Color.white.opacity(0.85) : OCTheme.secondaryText)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(onGradient ? Color.white.opacity(0.18) : OCTheme.fieldBackground)
        )
    }

    private func replyPreviewText(_ reply: ReplyTo) -> String {
        let text = reply.preview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !text.isEmpty {
            return MediaContent.isSticker(from: text) ? "[表情]" : text
        }
        switch reply.type ?? "" {
        case "image":
            return "[图片]"
        case "video":
            return "[视频]"
        case "voice":
            return "[语音]"
        default:
            return "消息"
        }
    }

    private var displayedText: AttributedString {
        var value = ChatTextCache.attributed(
            message.localId,
            text: message.content,
            isMine: isMine,
            mentions: mentionDirectory,
            revision: mentionRevision
        )
        guard isActionSelected else { return value }
        let highlight = isMine ? Color.white.opacity(0.28) : OCTheme.primary.opacity(0.22)
        for range in value.runs.map({ $0.range }) {
            value[range].backgroundColor = highlight
        }
        return value
    }

    private var textBubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let reply = message.replyTo {
                replyQuote(reply, onGradient: isMine)
            }
            Text(displayedText)
            .font(.system(size: 15))
            .tint(isMine ? .white : OCTheme.primary)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(
            SwiftUI.Group {
                if isMine {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(OCTheme.bubbleGradient)
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(OCTheme.card)
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isMine
                        ? Color.white.opacity(isActionSelected ? 0.72 : 0)
                        : OCTheme.primary.opacity(isActionSelected ? 0.55 : 0),
                    lineWidth: 1.3
                )
        )
        .frame(maxWidth: 272, alignment: isMine ? .trailing : .leading)
        .environment(\.openURL, OpenURLAction { url in
            if let mentionUserId = ChatMentionLinkifier.userId(from: url) {
                onMentionUser?(mentionUserId)
                return .handled
            }
            if let lookup = TextLinkifier.lookupNumber(from: url) {
                onLookup(lookup)
                return .handled
            }
            if let phone = TextLinkifier.phoneNumber(from: url) {
                phoneNumber = phone
                return .handled
            }
            UIApplication.shared.open(url)
            return .handled
        })
        .confirmationDialog(
            "号码 \(phoneNumber ?? "")",
            isPresented: Binding(
                get: { phoneNumber != nil },
                set: { if !$0 { phoneNumber = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("复制号码") {
                UIPasteboard.general.string = phoneNumber
                phoneNumber = nil
                app.showToast("号码已复制")
            }
            Button("拨号") {
                if let value = phoneNumber {
                    let digits = value.filter { "0123456789+".contains($0) }
                    if let url = URL(string: "tel://\(digits)") {
                        UIApplication.shared.open(url)
                    }
                }
                phoneNumber = nil
            }
            Button("取消", role: .cancel) {
                phoneNumber = nil
            }
        }
    }

    private var imageBubble: some View {
        VStack(alignment: isMine ? .trailing : .leading, spacing: 5) {
            if let reply = message.replyTo {
                replyQuote(reply, onGradient: false)
                    .frame(maxWidth: 180, alignment: .leading)
            }
            if message.isSticker {
                stickerContent
            } else {
                imageContent
                if let caption = message.imageCaption {
                    captionView(caption)
                }
            }
        }
    }

    /// 自定义表情：最大边 120pt，保持宽高比，不铺满气泡。
    private var stickerDisplaySize: CGSize {
        let maxEdge: CGFloat = 120
        let minEdge: CGFloat = 36
        let pixel: CGSize?
        if let mediaPixelSize {
            pixel = mediaPixelSize
        } else if let mediaSize = message.mediaSize {
            pixel = CGSize(width: CGFloat(mediaSize.width), height: CGFloat(mediaSize.height))
        } else {
            pixel = nil
        }
        guard let pixel, pixel.width > 0, pixel.height > 0 else {
            return CGSize(width: maxEdge, height: maxEdge)
        }
        let ratio = pixel.width / pixel.height
        if ratio >= 1 {
            return CGSize(
                width: maxEdge,
                height: min(max(maxEdge / ratio, minEdge), maxEdge)
            )
        }
        return CGSize(
            width: min(max(maxEdge * ratio, minEdge), maxEdge),
            height: maxEdge
        )
    }

    private var stickerContent: some View {
        OCAdaptiveMediaImage(
            url: Endpoints.mediaURL(message.mediaUrl),
            localPath: message.localMediaPath,
            displaySize: stickerDisplaySize,
            showsBackground: false,
            cornerRadius: 8,
            onLoadSize: updateMediaPixelSize
        )
        .onChange(of: message.mediaUrl) { _ in
            mediaPixelSize = nil
        }
        .onChange(of: message.localMediaPath) { _ in
            mediaPixelSize = nil
        }
    }

    /// 图片说明：默认 3 行，可展开/收起并复制；旧消息无 text 字段时不展示。
    private func captionView(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(text)
                .font(.system(size: 13.5))
                .foregroundColor(OCTheme.text)
                .lineSpacing(2)
                .lineLimit(captionExpanded ? nil : 3)
                .frame(maxWidth: 216, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        captionExpanded.toggle()
                    }
                }

            HStack(spacing: 12) {
                if text.count > 40 || text.contains("\n") {
                    Button(captionExpanded ? "收起" : "展开") {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            captionExpanded.toggle()
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                }
                Button {
                    UIPasteboard.general.string = text
                    app.showToast("已复制")
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("复制")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
            }
            .buttonStyle(.plain)
            .foregroundColor(OCTheme.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var imageContent: some View {
        OCAdaptiveMediaImage(
            url: Endpoints.mediaURL(message.mediaUrl),
            localPath: message.localMediaPath,
            displaySize: mediaBubbleSize,
            onLoadSize: updateMediaPixelSize
        )
        .overlay {
            if message.status == .sending {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .padding(8)
                    .background(Color.black.opacity(0.35))
                    .clipShape(Circle())
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onImageTap()
        }
        .onChange(of: message.mediaUrl) { _ in
            mediaPixelSize = nil
        }
        .onChange(of: message.localMediaPath) { _ in
            mediaPixelSize = nil
        }
    }

    private var videoBubble: some View {
        VStack(alignment: isMine ? .trailing : .leading, spacing: 5) {
            if let reply = message.replyTo {
                replyQuote(reply, onGradient: false)
                    .frame(maxWidth: 180, alignment: .leading)
            }
            videoContent
        }
    }

    /// 视频与图片气泡同宽，使用 VideoPlayer 原生播放/暂停控件。
    private var videoContent: some View {
        let size = mediaBubbleSize
        return ZStack {
            if let videoPlayer {
                VideoPlayer(player: videoPlayer)
                    .allowsHitTesting(false)
            } else {
                ZStack {
                    Color.black.opacity(0.86)
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            openFullScreenVideo()
        }
        .overlay(alignment: .center) {
            Button {
                openFullScreenVideo()
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.black.opacity(0.42))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("全屏播放视频")
        }
        .overlay(alignment: .bottomTrailing) {
            if message.duration > 0 {
                Text("\(message.duration)s")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.45))
                    .clipShape(Capsule())
                    .padding(7)
            }
        }
        .overlay {
            if message.status == .sending {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .padding(8)
                    .background(Color.black.opacity(0.35))
                    .clipShape(Circle())
            }
        }
        .onAppear {
            prepareVideoPlayer()
        }
        .onChange(of: message.mediaUrl) { _ in
            prepareVideoPlayer()
        }
        .onChange(of: message.localMediaPath) { _ in
            prepareVideoPlayer()
        }
        .onDisappear {
            videoPlayer?.pause()
        }
        .fullScreenCover(item: $videoFullScreenItem) { item in
            FullScreenVideoPlayer(url: item.url)
                .ignoresSafeArea()
                .overlay(alignment: .topTrailing) {
                    Button {
                        videoFullScreenItem = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.black.opacity(0.5))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(14)
                    .accessibilityLabel("关闭视频")
                }
        }
    }

    /// 点击视频进入全屏播放（AVPlayerViewController）。
    private func openFullScreenVideo() {
        let url = message.localMediaPath.map { URL(fileURLWithPath: $0) }
            ?? Endpoints.mediaURL(message.mediaUrl)
        guard let url else {
            app.showToast("视频加载失败")
            return
        }
        videoPlayer?.pause()
        videoFullScreenItem = VideoPlaybackItem(url: url)
    }

    /// 图片/视频以实际加载尺寸为准，content 里的宽高仅做占位。
    private var mediaBubbleSize: CGSize {
        if let mediaPixelSize {
            return MediaBubbleMetrics.displaySize(for: mediaPixelSize)
        }
        if let mediaSize = message.mediaSize {
            return MediaBubbleMetrics.displaySize(
                for: CGSize(width: CGFloat(mediaSize.width), height: CGFloat(mediaSize.height))
            )
        }
        return MediaBubbleMetrics.displaySize(for: nil)
    }

    private func updateMediaPixelSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if let current = mediaPixelSize,
           abs(current.width - size.width) < 0.5,
           abs(current.height - size.height) < 0.5 {
            return
        }
        if reduceMotion {
            mediaPixelSize = size
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                mediaPixelSize = size
            }
        }
    }

    private func prepareVideoPlayer() {
        guard message.isVideo else { return }
        let url = message.localMediaPath.map { URL(fileURLWithPath: $0) }
            ?? Endpoints.mediaURL(message.mediaUrl)
        guard let url else { return }
        if let asset = videoPlayer?.currentItem?.asset as? AVURLAsset, asset.url == url {
            return
        }
        mediaPixelSize = nil
        let player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        videoPlayer = player
        loadVideoPixelSize(url)
    }

    private func loadVideoPixelSize(_ url: URL) {
        Task {
            let asset = AVURLAsset(url: url)
            let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
            guard let track = tracks.first else { return }
            let natural = (try? await track.load(.naturalSize)) ?? .zero
            let transform = (try? await track.load(.preferredTransform)) ?? .identity
            let transformed = natural.applying(transform)
            updateMediaPixelSize(
                CGSize(width: abs(transformed.width), height: abs(transformed.height))
            )
        }
    }

    private func cardBubble(_ card: ChatCard) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let reply = message.replyTo {
                replyQuote(reply, onGradient: false)
                    .frame(maxWidth: 176, alignment: .leading)
            }
            SwiftUI.Group {
                if ChatCardStyle.isCall(card) {
                    callCardContent(card)
                } else {
                    moneyCardContent(card)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture {
                if ChatCardStyle.isCall(card) {
                    onCallCardTap?(card)
                } else {
                    onCardTap?(card)
                }
            }
        }
    }

    private func userCardBubble(_ card: ChatCard) -> some View {
        let name = card.userCardNickname
        let number = card.userCardOrangeId
        let vipLevel = card.userCardVipLevel
        let pretty = card.userCardIsPretty
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(alignment: .leading, spacing: 5) {
            if let reply = message.replyTo {
                replyQuote(reply, onGradient: false)
                    .frame(maxWidth: 208, alignment: .leading)
            }
            HStack(alignment: .center, spacing: 11) {
                OCAvatar(
                    url: card.avatar,
                    size: 48,
                    corner: 13,
                    name: name,
                    vipLevel: vipLevel,
                    pretty: pretty
                )
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Text(name)
                            .font(.system(size: 15, weight: .semibold))
                            .ocNameStyle(vipLevel: vipLevel, pretty: pretty, fallback: OCTheme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        if vipLevel > 0 {
                            OCVipBadge(level: vipLevel, height: 13)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 5) {
                        if pretty, !number.isEmpty {
                            OCPersonalPrettyBadge(number: number, height: 16)
                        } else if !number.isEmpty {
                            HStack(spacing: 3) {
                                Image(systemName: "number")
                                    .font(.system(size: 8, weight: .semibold))
                                Text(number)
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                            }
                            .foregroundColor(OCTheme.secondaryText)
                            .padding(.horizontal, 5)
                            .frame(height: 18)
                            .background(OCTheme.fieldBackground)
                            .clipShape(Capsule())
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    Circle()
                        .fill(OCTheme.fieldBackground)
                        .frame(width: 26, height: 26)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 26)
            .padding(.bottom, 14)
            .frame(width: 236, alignment: .leading)
            .background(OCTheme.card)
            .clipShape(shape)
            .overlay(shape.stroke(OCTheme.dynamic(light: 0xF1E3D2, dark: 0x2C2C33), lineWidth: 0.8))
            .shadow(color: Color(hex: 0x8A5A12).opacity(0.08), radius: 10, x: 0, y: 4)
            .overlay(alignment: .topTrailing) {
                Text("个人名片")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(OCTheme.primaryDark)
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(OCTheme.primary.opacity(0.18), lineWidth: 0.7))
                    .padding(.top, 8)
                    .padding(.trailing, 14)
            }
            .contentShape(shape)
            .onTapGesture {
                if (card.userId ?? 0) > 0 {
                    onUserCardTap?(card)
                } else {
                    app.showToast("名片信息已失效")
                }
            }
        }
        .frame(width: 236, alignment: .leading)
    }

    private func groupCardBubble(_ card: ChatCard) -> some View {
        let name = ChatCardStyle.groupName(card)
        let number = (card.groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let memberCount = card.memberCount ?? 0
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(alignment: .leading, spacing: 5) {
            if let reply = message.replyTo {
                replyQuote(reply, onGradient: false)
                    .frame(maxWidth: 208, alignment: .leading)
            }
            HStack(alignment: .center, spacing: 11) {
                OCAvatar(
                    url: card.groupAvatarURL,
                    size: 56,
                    corner: 14,
                    name: name,
                    isGroup: true
                )
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        ZStack {
                            Circle()
                                .fill(OCTheme.fieldBackground)
                                .frame(width: 26, height: 26)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                    }
                    HStack(spacing: 5) {
                        if !number.isEmpty {
                            groupCardPill(icon: "number", text: "群号 \(number)")
                        }
                        if memberCount > 0 {
                            groupCardPill(icon: "person.2.fill", text: "\(memberCount) 人")
                        }
                        if number.isEmpty && memberCount <= 0 {
                            groupCardPill(icon: "person.3.fill", text: "群聊")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.top, 30)
            .padding(.bottom, 14)
            .frame(width: 236, alignment: .leading)
            .background(OCTheme.card)
            .clipShape(shape)
            .overlay(shape.stroke(OCTheme.dynamic(light: 0xF1E3D2, dark: 0x2C2C33), lineWidth: 0.8))
            .shadow(color: Color(hex: 0x8A5A12).opacity(0.08), radius: 10, x: 0, y: 4)
            .overlay(alignment: .topTrailing) {
                Text("群名片")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(OCTheme.primaryDark)
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(OCTheme.primary.opacity(0.18), lineWidth: 0.7))
                    .padding(.top, 8)
                    .padding(.trailing, 14)
            }
            .contentShape(shape)
            .onTapGesture {
                if (card.groupId ?? 0) > 0 {
                    onGroupCardTap?(card)
                } else {
                    app.showToast("群名片信息已失效")
                }
            }
        }
        .frame(width: 236, alignment: .leading)
    }

    private func groupCardPill(icon: String, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .semibold))
            Text(text)
                .font(.system(size: 9.5, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundColor(OCTheme.secondaryText)
        .padding(.horizontal, 5)
        .frame(height: 20)
        .background(OCTheme.fieldBackground)
        .clipShape(Capsule())
    }

    private var cardUnavailableBubble: some View {
        HStack(spacing: 7) {
            Image(systemName: "rectangle.on.rectangle.slash")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            Text("该卡片消息暂不可查看")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func moneyCardContent(_ card: ChatCard) -> some View {
        let palette = ChatCardStyle.palette(for: card)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 9) {
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.18))
                    Image(systemName: ChatCardStyle.icon(card))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 26, height: 26)
                if card.isTransfer {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ChatCardStyle.transferTitle(
                            receiver: transferReceiverName(card),
                            isMine: isMine
                        ))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white.opacity(0.96))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text("橘子币转账")
                            .font(.system(size: 9))
                            .foregroundColor(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                } else {
                    Text(card.isRedPacket ? "红包" : (card.isGift ? "礼物" : ChatCardStyle.bubbleTitle(card, isGroup: isGroup)))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white.opacity(0.96))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
            }

            if card.isTransfer {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .bottom, spacing: 4) {
                        Image(systemName: "yensign.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white.opacity(0.92))
                            .padding(.bottom, 4)
                        Text(ChatCardStyle.amountValue(card))
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .minimumScaleFactor(0.55)
                            .lineLimit(1)
                        Text(ChatCardStyle.amountUnit(card))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .padding(.bottom, 5)
                    }
                    .padding(.top, 12)

                    HStack(spacing: 6) {
                        Text(transferNoteText(card))
                            .font(.system(size: 9.5))
                            .foregroundColor(.white.opacity(0.82))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Text(ChatCardStyle.transferStatusText(card))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.2))
                            .clipShape(Capsule())
                    }
                    .padding(.top, 12)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if card.isGift {
                VStack(spacing: 6) {
                    Image(systemName: "gift.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundColor(.white)
                    Text(ChatCardStyle.giftPlaceholder)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.95))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ChatCardStyle.bubbleTitle(card, isGroup: isGroup))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if let caption = ChatCardStyle.cardCaption(card) {
                        Text(caption)
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    } else {
                        Text("点击查看详情")
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.78))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 13)
        .frame(width: 188, alignment: .leading)
        .background(
            ZStack {
                Image(ChatCardStyle.assetName(for: card))
                    .resizable()
                    .scaledToFill()
                    .clipped()
                LinearGradient(
                    colors: ChatCardStyle.scrimColors(for: card),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        )
        .clipShape(shape)
        .shadow(color: (palette.last ?? .black).opacity(0.24), radius: 8, x: 0, y: 4)
    }

    private func callCardContent(_ card: ChatCard) -> some View {
        HStack(spacing: 9) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.16))
                Image(systemName: ChatCardStyle.icon(card))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(ChatCardStyle.callTitle(
                    card,
                    peerName: peerDisplayName,
                    myName: app.me?.nickname ?? "",
                    senderIsMe: isMine
                ))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(ChatCardStyle.callSubtitle(card, peerName: peerDisplayName, myName: app.me?.nickname ?? ""))
                    .font(.system(size: 10))
                    .foregroundColor(.white.opacity(0.78))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.white.opacity(0.65))
        }
        .padding(.horizontal, 11)
        .frame(width: 188, height: 92)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(OCTheme.memberCardGradient)
        )
    }

    private func noticeBubble(_ payload: GroupNoticePayload?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let bodyText = noticeBodyText(payload)
        let images = noticeImageList(payload)
        let canExpand = bodyText.count > 60 || bodyText.contains("\n")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(OCTheme.primary.opacity(0.14))
                        .frame(width: 32, height: 32)
                    Image(systemName: "megaphone.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                }
                Text("群公告")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    Text("查看详情")
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundColor(OCTheme.primary)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                _ = onNoticeTap?()
            }

            Text(bodyText)
                .font(.system(size: 13.5))
                .foregroundColor(OCTheme.text)
                .lineSpacing(2)
                .lineLimit(noticeExpanded ? nil : 4)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .onTapGesture {
                    _ = onNoticeTap?()
                }

            if canExpand {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        noticeExpanded.toggle()
                    }
                } label: {
                    Text(noticeExpanded ? "收起" : "展开")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)
            }

            if !images.isEmpty {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(78), spacing: 4), count: 3),
                    alignment: .leading,
                    spacing: 4
                ) {
                    ForEach(images.indices, id: \.self) { index in
                        let raw = images[index]
                        Button {
                            noticeViewerItem = ImageViewerItem(
                                urls: images.map { Endpoints.mediaURL($0) },
                                initialIndex: index
                            )
                        } label: {
                            AsyncImage(url: Endpoints.mediaURL(raw)) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                case .failure:
                                    noticeImagePlaceholder
                                default:
                                    ProgressView()
                                        .scaleEffect(0.7)
                                }
                            }
                            .frame(width: 78, height: 78)
                            .background(OCTheme.fieldBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(width: 272, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(shape)
        .overlay(shape.stroke(OCTheme.cardBorder, lineWidth: 0.8))
        .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 3)
    }

    private func noticeBodyText(_ payload: GroupNoticePayload?) -> String {
        let notice = (payload?.notice ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !notice.isEmpty { return notice }
        return payload?.displaySummary ?? "群公告已更新"
    }

    private func noticeImageList(_ payload: GroupNoticePayload?) -> [String] {
        Array((payload?.images ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(9))
    }

    private var noticeImagePlaceholder: some View {
        ZStack {
            OCTheme.fieldBackground
            Image(systemName: "photo")
                .font(.system(size: 18))
                .foregroundColor(OCTheme.secondaryText)
        }
    }

    /// 转账收款人：优先卡片上的收款人，其次收款人是自己时用本人昵称，最后用单聊对方昵称。
    private func transferReceiverName(_ card: ChatCard) -> String {
        let candidates = [card.receiverName, card.toName]
        for candidate in candidates {
            let name = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        if let receiverId = card.receiverId, receiverId == app.me?.id {
            let nickname = (app.me?.nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !nickname.isEmpty { return nickname }
        }
        return peerDisplayName
    }

    /// 转账底部备注：无备注时按状态补一句去向说明。
    private func transferNoteText(_ card: ChatCard) -> String {
        if let caption = ChatCardStyle.cardCaption(card) { return caption }
        let status = (card.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (status.isEmpty || status == "pending") ? "24 小时内未领取自动退回" : "橘子币转账"
    }

    /// 通话记录被叫方兜底展示：优先 peerName，其次卡片上的姓名。
    private var peerDisplayName: String {
        let value = peerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        let candidates = [
            message.card?.calleeName,
            message.card?.callerName
        ]
        for candidate in candidates {
            let name = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { return name }
        }
        return "对方"
    }

    private var voiceBubble: some View {
        let active = player.playingKey == message.localId
        let baseWidth = min(180, max(84, 84 + CGFloat(max(1, message.duration)) * 2.0))
        let width = message.replyTo == nil ? baseWidth : max(150, baseWidth)
        return VStack(alignment: .leading, spacing: 5) {
            if let reply = message.replyTo {
                replyQuote(reply, onGradient: isMine)
            }
            HStack(spacing: 8) {
                if isMine {
                    Text("\(max(1, message.duration))\"")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                    VoiceWaveform(color: .white, active: active)
                } else {
                    VoiceWaveform(color: OCTheme.primary, active: active)
                    Text("\(max(1, message.duration))\"")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.text)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                onVoiceTap()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, message.replyTo == nil ? 0 : 8)
        .frame(width: width)
        .frame(minHeight: 40)
        .background(
            SwiftUI.Group {
                if isMine {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(OCTheme.bubbleGradient)
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(OCTheme.card)
                }
            }
        )
        .contentShape(Rectangle())
        .opacity(message.status == .sending ? 0.75 : 1)
    }
}

struct VoiceWaveform: View {
    var color: Color
    var active: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(color.opacity(active ? 1 : 0.75))
                    .frame(width: 3, height: CGFloat(8 + index * 4))
            }
        }
    }
}

// MARK: - 靓号 / 橘子号胶囊

/// 与 OCVipBadge 同高的小胶囊，统一带宝石图标，号码始终单行居中。
struct OCOrangeIdBadge: View {
    let number: String
    var pretty: Bool = false
    var height: CGFloat = 13

    private var tint: Color {
        pretty ? OCTheme.pretty : OCTheme.secondaryText
    }

    private var iconSize: CGFloat {
        max(10, height - 1)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            Image("BadgePretty")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)
            Text(number)
                .font(.system(size: max(8, height * 0.62), weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: true, vertical: false)
                .frame(height: height, alignment: .center)
        }
        .foregroundColor(tint)
        .padding(.horizontal, 4)
        .frame(height: height, alignment: .center)
        .background(tint.opacity(0.10))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(tint.opacity(0.24), lineWidth: 0.6))
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("号码 \(number)")
    }
}

// MARK: - @ 昵称蓝色高亮

enum ChatMentionLinkifier {
    static let scheme = "oc-mention"

    static func attributed(
        _ text: String,
        isMine: Bool,
        mentions: [String: Int]
    ) -> AttributedString {
        let ranges = mentionRanges(in: text, mentions: mentions)
        guard !ranges.isEmpty else {
            return TextLinkifier.attributed(text, isMine: isMine)
        }

        let ns = text as NSString
        let highlight = isMine ? Color(hex: 0xC7DDFF) : OCTheme.dynamic(light: 0x2563EB, dark: 0x6FA8FF)
        var output = AttributedString()
        var cursor = 0

        for entry in ranges {
            if entry.range.location > cursor {
                let plain = NSRange(location: cursor, length: entry.range.location - cursor)
                output.append(TextLinkifier.attributed(ns.substring(with: plain), isMine: isMine))
            }
            var piece = AttributedString(ns.substring(with: entry.range))
            piece.foregroundColor = highlight
            if let url = URL(string: "\(scheme):\(entry.userId)") {
                piece.link = url
            }
            output.append(piece)
            cursor = entry.range.location + entry.range.length
        }

        if cursor < ns.length {
            let rest = NSRange(location: cursor, length: ns.length - cursor)
            output.append(TextLinkifier.attributed(ns.substring(with: rest), isMine: isMine))
        }
        return output
    }

    static func userId(from url: URL) -> Int? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let raw = url.absoluteString
        let prefix = "\(scheme):"
        guard raw.lowercased().hasPrefix(prefix) else { return nil }
        return Int(String(raw.dropFirst(prefix.count)))
    }

    /// 只把完整命中成员昵称的 @ 片段标蓝，普通文本与邮箱/链接不受影响。
    private static func mentionRanges(
        in text: String,
        mentions: [String: Int]
    ) -> [(range: NSRange, userId: Int)] {
        var normalized: [String: Int] = [:]
        for (name, userId) in mentions {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, userId > 0, normalized[trimmed] == nil else { continue }
            normalized[trimmed] = userId
        }
        guard !normalized.isEmpty else { return [] }

        let names = Array(
            normalized.keys
                .sorted { $0.count > $1.count }
                .prefix(400)
        )
        let alternation = names
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: "|")
        let pattern = "(?<![A-Za-z0-9_.@/-])@(\(alternation))(?=$|[[:space:]，。！？、,.!?;；:：)】》])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        let ns = text as NSString
        return regex
            .matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { match in
                guard match.numberOfRanges > 1 else { return nil }
                let name = ns.substring(with: match.range(at: 1))
                guard let userId = normalized[name] else { return nil }
                return (match.range, userId)
            }
    }
}

// MARK: - 富文本缓存（引用 / 高亮按消息缓存）

enum ChatTextCache {
    private static var storage: [String: AttributedString] = [:]
    private static var order: [String] = []
    private static let limit = 400

    @MainActor
    static func attributed(
        _ localId: String,
        text: String,
        isMine: Bool,
        mentions: [String: Int],
        revision: Int
    ) -> AttributedString {
        let key = "\(localId)|\(revision)|\(isMine ? 1 : 0)|\(text)"
        if let cached = storage[key] {
            return cached
        }
        let value = ChatMentionLinkifier.attributed(
            text,
            isMine: isMine,
            mentions: mentions
        )
        storage[key] = value
        order.append(key)
        if order.count > limit {
            let overflow = order.count - limit
            for old in order.prefix(overflow) {
                storage.removeValue(forKey: old)
            }
            order.removeFirst(overflow)
        }
        return value
    }
}

// MARK: - 原比例媒体尺寸 / 自适应图片

enum MediaBubbleMetrics {
    static let maxWidth: CGFloat = 240
    static let maxHeight: CGFloat = 320
    static let minShortSide: CGFloat = 48

    /// 最大 240×320、短边至少 48；极端比例夹取到可显示区间，避免大片留白。
    static func displaySize(for imageSize: CGSize?) -> CGSize {
        guard let imageSize, imageSize.width > 0, imageSize.height > 0 else {
            return CGSize(width: maxWidth, height: maxWidth * 3 / 4)
        }
        let ratio = min(
            max(imageSize.width / imageSize.height, minShortSide / maxHeight),
            maxWidth / minShortSide
        )
        var width = maxWidth
        var height = width / ratio
        if height > maxHeight {
            height = maxHeight
            width = height * ratio
        }
        return CGSize(width: width.rounded(), height: height.rounded())
    }
}

/// 本地 / 远程图片统一入口：加载完成后回传 UIImage 真实尺寸（含 orientation），
/// 父视图据此重算气泡大小；未加载时按占位尺寸展示浅灰底。
private struct OCAdaptiveMediaImage: View {
    let url: URL?
    let localPath: String?
    let displaySize: CGSize
    var showsBackground: Bool = true
    var cornerRadius: CGFloat = 12
    let onLoadSize: (CGSize) -> Void

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var taskKey: String {
        "\(localPath ?? "")|\(url?.absoluteString ?? "")|\(Int(displayScale))"
    }

    var body: some View {
        ZStack {
            if showsBackground {
                OCTheme.fieldBackground
            }
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .transition(.opacity)
            } else if showsBackground {
                Image(systemName: "photo")
                    .font(.system(size: 24))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.7))
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: taskKey) {
            await load()
        }
    }

    private func load() async {
        if let local = ImageUtil.loadLocal(path: localPath) {
            apply(local)
            return
        }
        let loaded = await ImageCache.shared.image(
            for: url,
            maxPixelSize: MediaBubbleMetrics.maxHeight * displayScale
        )
        guard !Task.isCancelled else { return }
        if let loaded {
            apply(loaded)
        }
    }

    private func apply(_ loaded: UIImage) {
        onLoadSize(loaded.size)
        if reduceMotion {
            image = loaded
        } else {
            withAnimation(.easeOut(duration: 0.18)) {
                image = loaded
            }
        }
    }
}

// MARK: - 卡片文案

enum ChatCardStyle {
    static func isCall(_ card: ChatCard) -> Bool {
        card.kind == "call" || card.kind == "meeting"
    }

    static func assetName(for card: ChatCard) -> String {
        switch card.kind {
        case "red_packet":
            return "CardRedPacket"
        case "gift":
            return "CardGift"
        default:
            return "CardTransfer"
        }
    }

    static func scrimColors(for card: ChatCard) -> [Color] {
        card.kind == "gift"
            ? [Color.black.opacity(0.42), Color.black.opacity(0.18)]
            : [Color.black.opacity(0.38), Color.black.opacity(0.16)]
    }

    static func giftText(_ card: ChatCard) -> String {
        let name = (card.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        return (card.giftName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 礼物卡片不展示具体礼物名，气泡与预览统一用占位文案。
    static let giftPlaceholder = "送你一份小小的礼物"

    /// 红包类型：专属红包 / 拼手气红包 / 平均红包。
    static func redPacketKindText(_ card: ChatCard) -> String {
        card.redPacketKindName
    }

    /// 单聊红包统一显示「红包」，群聊仍按专属/平均/拼手气区分。
    static func bubbleTitle(_ card: ChatCard, isGroup: Bool) -> String {
        switch card.kind {
        case "red_packet":
            if !isGroup || card.isDirectRedPacket { return "红包" }
            return redPacketKindText(card)
        case "gift":
            return giftPlaceholder
        case "transfer":
            let amount = amountText(card)
            return amount.isEmpty ? "橘子转账" : amount
        default:
            return headline(card)
        }
    }

    /// 礼物类型（vip / pretty）在详情页的展示文案。
    static func giftTypeText(_ card: ChatCard) -> String {
        let type = (card.giftType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch type {
        case "vip": return "会员礼物"
        case "pretty": return "靓号礼物"
        default: return ""
        }
    }

    static func meetingTopic(_ card: ChatCard) -> String {
        let topic = (card.topic ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !topic.isEmpty { return topic }
        return (card.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func headline(_ card: ChatCard) -> String {
        switch card.kind {
        case "red_packet":
            return "橘子红包"
        case "transfer":
            return "橘子转账"
        case "gift":
            let name = giftText(card)
            return name.isEmpty ? giftPlaceholder : name
        case "user_card":
            return "个人名片"
        case "meeting":
            return "群会议"
        case "call":
            let title = (card.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty { return title }
            return card.callType == "video" ? "视频通话" : "语音通话"
        default:
            return "卡片消息"
        }
    }

    static func icon(_ card: ChatCard) -> String {
        switch card.kind {
        case "red_packet":
            return "yensign.circle.fill"
        case "transfer":
            return "arrow.left.arrow.right.circle.fill"
        case "gift":
            return "gift.fill"
        case "meeting":
            return "person.3.fill"
        default:
            return card.callType == "video" ? "video.fill" : "phone.fill"
        }
    }

    static func amountText(_ card: ChatCard) -> String {
        let value = (card.amount ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "" : "\(value) 橘子币"
    }

    /// 转账金额拆分为数值与单位，便于居中大字号展示。
    static func amountValue(_ card: ChatCard) -> String {
        let value = (card.amount ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子币" : value
    }

    static func amountUnit(_ card: ChatCard) -> String {
        let value = (card.amount ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "" : "橘子币"
    }

    /// 转账气泡顶部标题：我发出的显示收款人，收到的显示「转账给你」。
    static func transferTitle(receiver: String, isMine: Bool) -> String {
        guard isMine else { return "转账给你" }
        let name = receiver.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "转账给 对方" : "转账给 \(name)"
    }

    /// 气泡与卡片状态（服务端 pending / accepted / refunded）。
    static func transferStatusText(_ card: ChatCard) -> String {
        switch (card.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "accepted": return "已收款"
        case "refunded": return "已退回"
        case "expired": return "已过期"
        default: return "待收款"
        }
    }

    /// 卡片渐变：红包红、转账金橙、礼物粉紫，深色模式保持足够对比。
    static func palette(for card: ChatCard) -> [Color] {
        switch card.kind {
        case "red_packet":
            return [Color(hex: 0xFF7A5C), Color(hex: 0xE5484D), Color(hex: 0xC42F36)]
        case "gift":
            return [Color(hex: 0xFFB2C8), Color(hex: 0xF26AA6), Color(hex: 0xB94C86)]
        case "transfer":
            return [Color(hex: 0xFFC15A), Color(hex: 0xFF8A1E), Color(hex: 0xE0660A)]
        default:
            return [Color(hex: 0xFFB13D), Color(hex: 0xFF7A00)]
        }
    }

    static func callTitle(_ card: ChatCard, peerName: String, myName: String, senderIsMe: Bool = false) -> String {
        if card.kind == "meeting" {
            let topic = meetingTopic(card)
            return topic.isEmpty ? "群会议" : "群会议 · \(topic)"
        }
        let caller = (card.callerName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let callee = (card.calleeName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let mine = myName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !caller.isEmpty, !mine.isEmpty, caller == mine {
            let target = callee.isEmpty ? peerName : callee
            return "我打给 \(target)"
        }
        if !caller.isEmpty {
            return "\(caller) 打给我"
        }
        return senderIsMe ? "我打给 \(peerName)" : "\(peerName) 打给我"
    }

    static func callSubtitle(_ card: ChatCard, peerName: String, myName: String) -> String {
        if card.kind == "meeting" { return "群会议邀请 · 点击查看" }
        var parts: [String] = []
        parts.append(card.callType == "video" ? "视频通话" : "语音通话")
        if let duration = card.duration, duration > 0 {
            parts.append("通话时长 \(durationText(duration))")
        } else {
            switch (card.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "rejected", "declined": parts.append("已拒绝")
            case "missed", "no_answer", "noanswer", "timeout": parts.append("未接听")
            case "canceled", "cancelled": parts.append("已取消")
            case "busy": parts.append("对方忙线")
            case "failed": parts.append("呼叫失败")
            case "ringing", "calling", "pending": parts.append("未接听")
            default: parts.append("已结束")
            }
        }
        return parts.joined(separator: " · ")
    }

    static func durationText(_ seconds: Int) -> String {
        let safe = max(0, seconds)
        if safe >= 3600 {
            return String(format: "%d:%02d:%02d", safe / 3600, (safe % 3600) / 60, safe % 60)
        }
        return String(format: "%02d:%02d", safe / 60, safe % 60)
    }

    static func callSubtitle(_ card: ChatCard) -> String {
        if card.kind == "meeting" { return "群会议邀请" }
        return card.callType == "video" ? "视频通话" : "语音通话"
    }

    static func groupName(_ card: ChatCard) -> String {
        let name = (card.name ?? card.groupName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "群聊" : name
    }

    static func groupSubtitle(_ card: ChatCard) -> String {
        var parts: [String] = []
        let number = (card.groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !number.isEmpty {
            parts.append("群号 \(number)")
        }
        if let count = card.memberCount, count > 0 {
            parts.append("\(count) 人")
        }
        return parts.isEmpty ? "群名片" : parts.joined(separator: " · ")
    }

    /// 红包只保留祝福语、转账保留备注；礼物只显示占位文案。
    static func cardCaption(_ card: ChatCard) -> String? {
        let note = (card.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch card.kind {
        case "red_packet":
            let greeting = (card.greeting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !greeting.isEmpty { return greeting }
            return note.isEmpty ? nil : note
        case "transfer":
            return note.isEmpty ? nil : note
        case "gift":
            return nil
        default:
            return note.isEmpty ? nil : note
        }
    }
}

// MARK: - 会话/回复预览

enum ChatPreview {
    static func preview(_ message: ChatMessage) -> String {
        if message.isRecalled { return "撤回了一条消息" }
        if let call = message.callCard { return cardPreview(call) }
        if let notice = message.groupNotice {
            return "[群公告] \(notice.displaySummary)"
        }
        if let card = message.card { return cardPreview(card) }
        if message.isVideo { return "[视频]" }
        if message.isSticker { return "[表情]" }
        switch message.type {
        case "image":
            let raw = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return raw == "[表情]" ? "[表情]" : "[图片]"
        case "video":
            return "[视频]"
        case "voice":
            return "[语音]"
        case "system":
            return message.content
        default:
            return message.content
        }
    }

    static func cardPreview(_ card: ChatCard) -> String {
        switch card.kind {
        case "red_packet":
            return card.isDirectRedPacket ? "[红包]" : "[红包] \(ChatCardStyle.redPacketKindText(card))"
        case "transfer":
            let amount = ChatCardStyle.amountText(card)
            return amount.isEmpty ? "[转账]" : "[转账] \(amount)"
        case "gift":
            return "[礼物] \(ChatCardStyle.giftPlaceholder)"
        case "group_notice":
            return "[群公告]"
        case "call":
            // 有 title 时优先用它（群通话记录会带主题），否则按 callType 区分语音/视频。
            // 之前这里有两个 case "call"，第二个永远不可达，导致视频通话在列表里
            // 和语音通话无法区分。
            let cardTitle = (card.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !cardTitle.isEmpty { return "[通话] \(cardTitle)" }
            return card.callType == "video" ? "[通话] 视频通话" : "[通话] 语音通话"
        case "user_card":
            return "[个人名片] \(card.userCardNickname)"
        case "group_card":
            let name = ChatCardStyle.groupName(card)
            return name == "群聊" ? "[群名片]" : "[群名片] \(name)"
        case "meeting":
            let topic = ChatCardStyle.meetingTopic(card)
            return topic.isEmpty ? "[群会议]" : "[群会议] \(topic)"
        default:
            return "[卡片消息]"
        }
    }
}
