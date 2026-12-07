import SwiftUI
import Foundation
import UIKit

// MARK: - 行模型

/// 消息列表里的一个 item：数据行或时间分隔行。
/// 用简单的 struct 而不是视图包装：LazyVStack 每行只做一次分支渲染。
@MainActor
private struct ChatItem: Identifiable {
    enum Kind {
        case separator(String)
        case message(Message)
    }

    let id: String
    let kind: Kind
}

// MARK: - 已读回执去重

/// 按会话记住本次进程内已上报的最大 serverId：
/// 页面重建（返回再进入）时 @State 会重置，避免重复 POST，也避免漏报。
@MainActor
private enum ChatReadStore {
    private static var sent: [Int: Int] = [:]

    static func lastSent(conversationId: Int) -> Int {
        sent[conversationId] ?? 0
    }

    static func markSent(_ messageId: Int, conversationId: Int) {
        if messageId > (sent[conversationId] ?? 0) {
            sent[conversationId] = messageId
        }
    }
}

// MARK: - 聊天页

/// 结构精简的聊天页。
///
/// 视图层级（固定 VStack，最多 4 层）：
/// ```
/// VStack
/// ├─ header（返回 / 头像 / 标题 / 刷新）
/// ├─ 分割线
/// ├─ ScrollViewReader > ScrollView > LazyVStack
/// │     ├─ “查看更早的消息”按钮（hasMore 时）
/// │     └─ ForEach(items)：时间分隔行 / 消息行（HStack > VStack > 气泡文本或图片）
/// ├─ 分割线
/// └─ inputBar（错误提示 + 输入框 + 发送按钮）
/// ```
///
/// 稳定性取舍：
/// - 不用 safeAreaInset、不用 GeometryReader + PreferenceKey、行内不测量不回写 @State；
/// - 不嵌套 NavigationStack / navigationDestination，返回走 dismiss；
/// - 行模型在数据变化时一次性算好（`rebuildItems`），body 只做渲染；
/// - 收发沿用 Core 的 APIClient / AppState / OCTheme / OCAvatar / ImageCache / ChatDrafts。
@MainActor
struct ChatView: View {
    let conversation: Conversation

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var messages: [Message] = []
    @State private var items: [ChatItem] = []
    @State private var hasMore = false
    @State private var loading = true
    @State private var loadingOlder = false
    @State private var loadError: String?
    @State private var sendError: String?
    @State private var draft = ""
    @State private var sending = false

    private var myId: Int {
        app.me?.id ?? 0
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            divider
            messageList
            divider
            inputBar
        }
        .background(OCTheme.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .task {
            draft = ChatDrafts.get(conversationId: conversation.id) ?? ""
            await reload()
        }
        .onAppear {
            app.currentChatId = conversation.id
        }
        .onDisappear {
            ChatDrafts.set(draft, conversationId: conversation.id)
            if app.currentChatId == conversation.id {
                app.currentChatId = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocNewMessage)) { note in
            guard let message = note.userInfo?["message"] as? Message,
                  message.conversationId == conversation.id else { return }
            upsert(message)
            markReadIfNeeded()
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
    }

    // MARK: 标题栏

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            OCAvatar(
                url: conversation.avatar,
                size: 32,
                corner: 9,
                name: conversation.title,
                isGroup: conversation.isGroup
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(displayTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if let subtitle = headerSubtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Button {
                Task { await reload() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(loading ? OCTheme.secondaryText : OCTheme.text)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(loading)
        }
        .padding(.horizontal, 6)
        .frame(height: 50)
        .background(OCTheme.card)
    }

    private var displayTitle: String {
        let title = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        return conversation.isGroup ? "群聊" : "聊天"
    }

    private var headerSubtitle: String? {
        if conversation.isBanned { return "该群已被封禁" }
        guard conversation.isGroup, let count = conversation.memberCount, count > 0 else { return nil }
        return "\(count) 名成员"
    }

    // MARK: 消息列表

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if hasMore {
                        Button {
                            Task { await loadOlder(proxy: proxy) }
                        } label: {
                            HStack(spacing: 6) {
                                if loadingOlder {
                                    ProgressView().scaleEffect(0.7)
                                }
                                Text(loadingOlder ? "加载中…" : "查看更早的消息")
                                    .font(.system(size: 13))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(items) { item in
                        itemView(item)
                            .id(item.id)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomID)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .overlay(placeholder)
            .task(id: scrollToken) {
                await scrollToBottom(proxy: proxy)
            }
        }
    }

    private static let bottomID = "oc.chat.bottom"

    /// 滚动触发令牌：首屏 / 刷新 / 加载更多 / 发送 / 新消息都会改变它。
    /// 粘在 `.task(id:)` 上：每次变化跑一次，只做一次 scrollTo，不写任何 @State。
    private var scrollToken: String {
        let lastId = messages.last?.id ?? 0
        let firstId = messages.first?.id ?? 0
        return "\(firstId)-\(lastId)-\(items.count)"
    }

    private func scrollToBottom(proxy: ScrollViewProxy) async {
        // 让一帧给 LazyVStack 完成排版，再滚到底部，避免滚到旧内容末尾。
        try? await Task.sleep(nanoseconds: 50_000_000)
        guard !Task.isCancelled else { return }
        proxy.scrollTo(Self.bottomID, anchor: .bottom)
    }

    @ViewBuilder
    private var placeholder: some View {
        if loading && messages.isEmpty {
            ProgressView()
        } else if messages.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.system(size: 34))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.5))
                Text(loadError ?? "还没有消息，打个招呼吧")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                if loadError != nil {
                    Button("重试") {
                        Task { await reload() }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
                }
            }
        }
    }

    @ViewBuilder
    private func itemView(_ item: ChatItem) -> some View {
        switch item.kind {
        case .separator(let text):
            Text(text)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(OCTheme.fieldBackground)
                .clipShape(Capsule())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
        case .message(let message):
            if message.type == "system" {
                systemRow(message)
            } else {
                bubbleRow(message)
            }
        }
    }

    private func systemRow(_ message: Message) -> some View {
        Text(message.content ?? "")
            .font(.system(size: 12))
            .foregroundColor(OCTheme.secondaryText)
            .multilineTextAlignment(.center)
            .lineLimit(6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
    }

    private func bubbleRow(_ message: Message) -> some View {
        let mine = isMine(message)
        let name = conversation.isGroup && !mine ? senderName(message) : ""
        return HStack(alignment: .bottom, spacing: 8) {
            if mine {
                Spacer(minLength: 48)
            } else {
                OCAvatar(url: message.sender?.avatar, size: 32, corner: 9, name: senderName(message))
            }

            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                if !name.isEmpty {
                    Text(name)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                bubbleContent(message, mine: mine)
            }

            if !mine {
                Spacer(minLength: 48)
            }
        }
    }

    @ViewBuilder
    private func bubbleContent(_ message: Message, mine: Bool) -> some View {
        if message.recalled == true {
            Text(mine ? "你撤回了一条消息" : "\(senderName(message)) 撤回了一条消息")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if message.type == "image", !MediaContent.isSticker(from: message.content) {
            OCChatImage(url: message.mediaUrl)
                .frame(width: imageSize(message).width, height: imageSize(message).height)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            Text(bodyText(message))
                .font(.system(size: 15))
                .foregroundColor(mine ? .white : OCTheme.text)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(bubbleBackground(mine: mine))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .textSelection(.enabled)
        }
    }

    private func bubbleBackground(mine: Bool) -> AnyShapeStyle {
        mine ? AnyShapeStyle(OCTheme.bubbleGradient) : AnyShapeStyle(OCTheme.card)
    }

    /// 图片显示尺寸：原始宽高比缩到最长边 200pt，缺尺寸时退回 160 方图。
    private func imageSize(_ message: Message) -> CGSize {
        guard let media = message.mediaSize else { return CGSize(width: 160, height: 160) }
        let ratio = media.aspectRatio
        if ratio >= 1 {
            return CGSize(width: 200, height: max(80, 200 / ratio))
        }
        return CGSize(width: max(80, 160 * ratio), height: 200)
    }

    // MARK: 输入栏

    private var inputBar: some View {
        VStack(spacing: 0) {
            if let sendError {
                Text(sendError)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
            }

            HStack(spacing: 8) {
                TextField("发消息…", text: $draft, axis: .vertical)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1...4)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(OCTheme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .onChange(of: draft) { value in
                        ChatDrafts.set(value, conversationId: conversation.id)
                        if sendError != nil { sendError = nil }
                    }

                Button {
                    Task { await send() }
                } label: {
                    Text(sending ? "发送中" : "发送")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 34)
                        .background(sendButtonBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(OCTheme.inputBarFill)
    }

    private var canSend: Bool {
        !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sendButtonBackground: AnyShapeStyle {
        canSend ? AnyShapeStyle(OCTheme.bubbleGradient) : AnyShapeStyle(OCTheme.secondaryText.opacity(0.35))
    }

    // MARK: 数据

    private func reload() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["limit": "50"]
            )
            messages = stableSorted(page.messages)
            hasMore = page.hasMore ?? false
            loadError = nil
            rebuildItems()
            markReadIfNeeded()
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            loadError = error.message
        } catch {
            loadError = "网络异常，请稍后重试"
        }
    }

    private func loadOlder(proxy: ScrollViewProxy) async {
        guard hasMore, !loadingOlder, let firstId = messages.first?.id else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["before": "\(firstId)", "limit": "30"]
            )
            let existing = Set(messages.map { $0.id })
            let older = page.messages.filter { !existing.contains($0.id) }
            guard !older.isEmpty else {
                hasMore = false
                return
            }
            messages = stableSorted(older + messages)
            hasMore = page.hasMore ?? false
            rebuildItems()
            // 保持阅读位置：滚到原第一条消息，新加载的历史留在上方。
            proxy.scrollTo(messageIdAnchor(firstId), anchor: .top)
        } catch {
            app.showToast("加载失败，请稍后重试")
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        sending = true
        sendError = nil
        defer { sending = false }
        do {
            let response = try await APIClient.shared.sendMessage(
                conversationId: conversation.id,
                type: "text",
                content: text,
                clientId: UUID().uuidString
            )
            upsert(response.message)
            if draft.trimmingCharacters(in: .whitespacesAndNewlines) == text {
                draft = ""
                ChatDrafts.clear(conversationId: conversation.id)
            }
            markReadIfNeeded()
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            sendError = "发送失败：\(error.message)"
        } catch {
            sendError = "发送失败，请检查网络后重试"
        }
    }

    private func messageIdAnchor(_ id: Int) -> String {
        "m-\(id)"
    }

    /// 写入一条消息：已存在则原位替换（发送回包与实时推送可能重复），否则按时间去重插入。
    private func upsert(_ message: Message) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else if let last = messages.last, last.createdAt > message.createdAt {
            messages = stableSorted(messages + [message])
        } else {
            messages.append(message)
        }
        rebuildItems()
    }

    private func stableSorted(_ list: [Message]) -> [Message] {
        list.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id < rhs.id
        }
    }

    /// 由消息数组生成列表行：数据变化时一次性算好，body 只做渲染。
    private func rebuildItems() {
        var result: [ChatItem] = []
        result.reserveCapacity(messages.count + 4)
        var previous: Message?
        for message in messages {
            if let text = separatorText(current: message, previous: previous) {
                result.append(ChatItem(id: "t-\(message.id)", kind: .separator(text)))
            }
            result.append(ChatItem(id: messageIdAnchor(message.id), kind: .message(message)))
            previous = message
        }
        items = result
    }

    /// 时间分隔：首条显示；与上一条间隔 ≥ 5 分钟或跨天显示（与 Android 端一致）。
    private func separatorText(current: Message, previous: Message?) -> String? {
        guard current.createdAt > 0 else { return nil }
        guard let previous else { return TimeText.messageSeparator(current.createdAt) }
        let gap = current.createdAt.subtractingReportingOverflow(previous.createdAt).partialValue
        let sameDay = Calendar.current.isDate(
            TimeText.date(current.createdAt),
            inSameDayAs: TimeText.date(previous.createdAt)
        )
        if gap >= 5 * 60 * 1000 || !sameDay {
            return TimeText.messageSeparator(current.createdAt)
        }
        return nil
    }

    private func markReadIfNeeded() {
        guard let last = messages.last, last.type != "system" else { return }
        guard last.id > ChatReadStore.lastSent(conversationId: conversation.id) else { return }
        ChatReadStore.markSent(last.id, conversationId: conversation.id)
        app.markConversationRead(conversation.id, lastMessageId: last.id)
    }

    // MARK: 展示辅助

    private func isMine(_ message: Message) -> Bool {
        let senderId = message.senderId ?? message.sender?.id ?? 0
        return senderId != 0 && senderId == myId
    }

    private func senderName(_ message: Message) -> String {
        let groupNickname = (message.senderGroupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !groupNickname.isEmpty { return groupNickname }
        let nickname = (message.sender?.nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !nickname.isEmpty { return nickname }
        return isMine(message) ? "我" : "对方"
    }

    private func bodyText(_ message: Message) -> String {
        let content = message.content ?? ""
        switch message.type {
        case "text":
            return content
        case "image":
            if MediaContent.isSticker(from: content) || content == "[表情]" { return "[表情]" }
            if let caption = MediaContent.text(from: content) { return "[图片] \(caption)" }
            return "[图片]"
        case "video":
            return "[视频]"
        case "voice":
            let seconds = message.duration ?? 0
            return seconds > 0 ? "[语音] \(seconds)″" : "[语音]"
        case "group_notice":
            return "[群公告] \(content)"
        case "call":
            return "[通话]"
        case "card":
            if let text = MediaContent.text(from: content) { return "[卡片] \(text)" }
            return "[卡片消息]"
        default:
            return content.isEmpty ? "[消息]" : content
        }
    }
}

// MARK: - 异步图片

/// 固定尺寸下采样加载：命中内存缓存直接出图，未命中显示占位块。
/// 不使用 GeometryReader / 进度回调 / 尺寸回写，图片最大 200pt。
@MainActor
private struct OCChatImage: View {
    let url: String?

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale

    private var resolvedURL: URL? { Endpoints.mediaURL(url) }

    private var cached: UIImage? {
        ImageCache.shared.cached(for: resolvedURL, maxPixelSize: 400 * displayScale)
    }

    var body: some View {
        ZStack {
            OCTheme.fieldBackground
            if let shown = image ?? cached {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 22))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.6))
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .task(id: url ?? "") {
            guard let resolvedURL else { return }
            let loaded = await ImageCache.shared.image(for: resolvedURL, maxPixelSize: 400 * displayScale)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
