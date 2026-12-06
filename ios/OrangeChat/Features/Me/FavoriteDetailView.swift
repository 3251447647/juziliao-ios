import SwiftUI
import Foundation
import UIKit

/// 收藏详情：展示会话 / 收藏时间 / 发送者 / 类型 / 完整内容，并提供复制、取消收藏、回到原聊天。
@MainActor
struct FavoriteDetailView: View {
    let favorite: FavoriteItem
    /// 取消收藏成功后的回调，用于让列表同步移除该条并刷新。
    var onRemoved: ((Int) -> Void)? = nil

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var viewerItem: ImageViewerItem?
    @State private var removing = false

    @State private var phoneNumber: String?
    @State private var lookupUserId: Int?
    @State private var showLookupUser = false
    @State private var lookupGroup: GroupSummary?
    @State private var showLookupGroup = false
    @State private var lookupChoice: LookupResponse?
    @State private var unknownNumber: String?
    @State private var lookingUp = false

    @State private var chatConversation: Conversation?
    @State private var showChat = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private var message: Message { favorite.message }
    private var chat: ChatMessage { ChatMessage.from(message) }
    private var plainContent: String {
        (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var card: ChatCard? { ChatCard.parse(plainContent) }

    private var conversationTitle: String {
        let title = (favorite.conversationTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? (favorite.conversationType == "group" ? "群聊" : "聊天") : title
    }

    private var favoriteTimeText: String {
        let milliseconds = favorite.createdAt ?? message.createdAt
        guard milliseconds > 0 else { return "—" }
        let date = Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
        return Self.timeFormatter.string(from: date)
    }

    private var senderName: String {
        let name = (message.senderGroupNickname ?? message.sender?.nickname ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "未知发送者" : name
    }

    private var typeName: String {
        if chat.isVideo { return "视频" }
        switch message.type {
        case "text":
            guard let card else { return "文本" }
            switch card.kind {
            case "user_card": return "个人名片"
            case "group_card": return "群名片"
            case "red_packet": return "红包"
            case "transfer": return "转账"
            case "gift": return "礼物"
            case "call", "meeting": return "通话"
            case "group_notice": return "群公告"
            default: return "卡片消息"
            }
        case "image": return "图片"
        case "voice": return "语音"
        case "video": return "视频"
        case "call": return "通话"
        case "group_notice": return "群公告"
        case "system": return "系统消息"
        default: return "消息"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard
                metaCard
                contentCard
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("收藏详情")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .safeAreaInset(edge: .bottom) { actionBar }
        .fullScreenCover(item: $viewerItem) { item in
            ImageViewer(item: item)
        }
        .navigationDestination(isPresented: $showLookupUser) {
            if let lookupUserId {
                UserProfileView(userId: lookupUserId)
            }
        }
        .navigationDestination(isPresented: $showLookupGroup) {
            if let lookupGroup {
                GroupPreviewView(group: lookupGroup)
            }
        }
        .navigationDestination(isPresented: $showChat) {
            if let chatConversation {
                ChatScreen(conversation: chatConversation)
            }
        }
        .confirmationDialog(
            lookupChoice != nil || unknownNumber != nil
                ? (lookupChoice != nil ? "找到多个结果" : "未找到 \(unknownNumber ?? "")")
                : "号码 \(phoneNumber ?? "")",
            isPresented: Binding(
                get: { lookupChoice != nil || unknownNumber != nil || phoneNumber != nil },
                set: { value in
                    if !value {
                        lookupChoice = nil
                        unknownNumber = nil
                        phoneNumber = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            if let user = lookupChoice?.user {
                Button("查看用户 \(user.displayName)") {
                    lookupUserId = user.id
                    showLookupUser = true
                    lookupChoice = nil
                }
            }
            if let group = lookupChoice?.group {
                Button("查看群聊 \(group.name)") {
                    lookupGroup = group
                    showLookupGroup = true
                    lookupChoice = nil
                }
            }
            if unknownNumber != nil {
                Button("复制号码") {
                    if let value = unknownNumber {
                        UIPasteboard.general.string = value
                        app.showToast("号码已复制")
                    }
                    unknownNumber = nil
                }
                Button("拨号") {
                    if let value = unknownNumber {
                        openDial(value)
                    }
                    unknownNumber = nil
                }
            }
            if phoneNumber != nil {
                Button("复制号码") {
                    if let value = phoneNumber {
                        UIPasteboard.general.string = value
                        app.showToast("号码已复制")
                    }
                    phoneNumber = nil
                }
                Button("查询号码") {
                    if let value = phoneNumber {
                        phoneNumber = nil
                        performLookup(value)
                    }
                }
                Button("拨号") {
                    if let value = phoneNumber {
                        openDial(value)
                    }
                    phoneNumber = nil
                }
            }
            Button("取消", role: .cancel) {
                lookupChoice = nil
                unknownNumber = nil
                phoneNumber = nil
            }
        }
    }

    // MARK: - 卡片

    private var headerCard: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(OCTheme.primary.opacity(0.12))
                    .frame(width: 48, height: 48)
                Image(systemName: favorite.conversationType == "group" ? "person.3.fill" : "bubble.left.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(conversationTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(favorite.conversationType == "group" ? "群聊" : "聊天")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private var metaCard: some View {
        VStack(spacing: 0) {
            metaRow(title: "收藏时间", value: favoriteTimeText)
            OCRowDivider(leading: 16)
            metaRow(title: "发送者", value: senderName)
            OCRowDivider(leading: 16)
            metaRow(title: "消息类型", value: typeName)
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func metaRow(title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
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
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    @ViewBuilder
    private var contentView: some View {
        if message.recalled == true {
            Text("该消息已撤回")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.secondaryText)
        } else if let card {
            cardContent(card)
        } else if chat.isVideo {
            videoContent
        } else {
            switch message.type {
            case "image":
                imageContent
            case "voice":
                voiceContent
            default:
                textContent
            }
        }
    }

    private var textContent: some View {
        let text = plainContent.isEmpty ? "暂无内容" : plainContent
        return Text(TextLinkifier.attributed(text, isMine: false))
            .font(.system(size: 15))
            .lineSpacing(4)
            .tint(OCTheme.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .environment(\.openURL, OpenURLAction { url in
                handleLink(url)
                return .handled
            })
    }

    private var imageContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let url = Endpoints.mediaURL(message.mediaUrl) {
                Button {
                    viewerItem = ImageViewerItem(urls: [url], initialIndex: 0)
                } label: {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 320)
                        case .failure:
                            imagePlaceholder
                        default:
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(OCTheme.fieldBackground)
                                ProgressView()
                            }
                            .frame(height: 180)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                Text("[图片]")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.secondaryText)
            }

            if let caption = chat.imageCaption, !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var imagePlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(OCTheme.fieldBackground)
            Image(systemName: "photo")
                .font(.system(size: 24))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(height: 180)
        .frame(maxWidth: .infinity)
    }

    private var videoContent: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(OCTheme.fieldBackground)
                    .frame(width: 56, height: 56)
                Image(systemName: "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("视频消息")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                if chat.duration > 0 {
                    Text("时长 \(chat.duration)″")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                if let caption = chat.imageCaption, !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private var voiceContent: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(OCTheme.primary)
            Text("语音消息")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(OCTheme.text)
            if chat.duration > 0 {
                Text("\(chat.duration)″")
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 0)
        }
    }

    private func cardContent(_ card: ChatCard) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(OCTheme.primary.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: cardIcon(card.kind))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(typeName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                let summary = card.previewText
                if !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(3)
                }
                if card.kind == "user_card", !card.userCardOrangeId.isEmpty {
                    Text("橘子号 \(card.userCardOrangeId)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func cardIcon(_ kind: String) -> String {
        switch kind {
        case "user_card": return "person.crop.square"
        case "group_card": return "person.3.fill"
        case "red_packet": return "envelope.fill"
        case "transfer": return "arrow.left.arrow.right"
        case "gift": return "gift.fill"
        case "call", "meeting": return "phone.fill"
        case "group_notice": return "megaphone.fill"
        default: return "rectangle.on.rectangle"
        }
    }

    // MARK: - 底部操作

    private var actionBar: some View {
        HStack(spacing: 10) {
            actionButton(icon: "doc.on.doc", title: "复制", tint: OCTheme.text) {
                copyContent()
            }
            actionButton(icon: "star.slash", title: "取消收藏", tint: OCTheme.danger) {
                unfavorite()
            }
            actionButton(icon: "bubble.left.and.bubble.right.fill", title: "打开聊天", tint: OCTheme.primary) {
                openOriginalChat()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func actionButton(
        icon: String,
        title: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(tint)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(OCPressButtonStyle())
        .disabled(removing || lookingUp)
    }

    // MARK: - 操作实现

    private var copyText: String {
        if message.recalled == true { return "" }
        if let card { return card.previewText }
        switch message.type {
        case "image":
            return Endpoints.mediaURL(message.mediaUrl)?.absoluteString ?? "[图片]"
        case "video":
            return Endpoints.mediaURL(message.mediaUrl)?.absoluteString ?? "[视频]"
        case "voice":
            return "[语音] \(chat.duration)″"
        default:
            return plainContent
        }
    }

    private func copyContent() {
        let text = copyText
        guard !text.isEmpty else {
            app.showToast("暂无可复制内容")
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
                let _: EmptyResponse = try await APIClient.shared.unfavorite(messageId: message.id)
                onRemoved?(favorite.id)
                app.showToast("已取消收藏")
                dismiss()
            } catch {
                removing = false
                app.showToast((error as? ApiError)?.message ?? "取消收藏失败")
            }
        }
    }

    private func openOriginalChat() {
        guard let conversationId = message.conversationId else {
            app.showToast("会话不存在或已删除")
            return
        }
        if let conversation = app.conversations.first(where: { $0.id == conversationId }) {
            chatConversation = conversation
            showChat = true
            return
        }
        Task {
            await app.refreshConversations()
            await MainActor.run {
                if let conversation = app.conversations.first(where: { $0.id == conversationId }) {
                    chatConversation = conversation
                    showChat = true
                } else {
                    app.showToast("会话不存在或已删除")
                }
            }
        }
    }

    // MARK: - 链接 / 号码

    private func handleLink(_ url: URL) {
        if let lookup = TextLinkifier.lookupNumber(from: url) {
            performLookup(lookup)
            return
        }
        if let phone = TextLinkifier.phoneNumber(from: url) {
            phoneNumber = phone
            return
        }
        UIApplication.shared.open(url)
    }

    private func performLookup(_ value: String) {
        let keyword = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, !lookingUp else { return }
        lookingUp = true
        Task {
            defer { lookingUp = false }
            do {
                let response: LookupResponse = try await APIClient.shared.lookup(keyword)
                if response.user != nil, response.group != nil {
                    lookupChoice = response
                } else if let user = response.user {
                    lookupUserId = user.id
                    showLookupUser = true
                } else if let group = response.group {
                    lookupGroup = group
                    showLookupGroup = true
                } else {
                    unknownNumber = keyword
                }
            } catch {
                app.showToast((error as? ApiError)?.message ?? "查询失败")
            }
        }
    }

    private func openDial(_ value: String) {
        let digits = value.filter { "0123456789+".contains($0) }
        guard !digits.isEmpty, let url = URL(string: "tel://\(digits)") else { return }
        UIApplication.shared.open(url)
    }
}
