import SwiftUI
import UIKit

// MARK: - 行模型

enum ChatRowKind {
    case time
    case message
    case system
}

/// 聊天列表单行：时间分隔、气泡、系统消息共用一种行模型，数据变化时一次算好。
struct ChatRow: Identifiable {
    let id: String
    let kind: ChatRowKind
    let message: Message?
    let text: String
    let isMine: Bool
    let showName: Bool
    let senderName: String
    let roleLabel: String
}

private enum ChatMedia {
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

// MARK: - 聊天页

struct ChatView: View {
    let conversationId: Int
    var fallbackTitle: String = ""

    @EnvironmentObject private var app: AppState

    @State private var rows: [ChatRow] = []
    @State private var messages: [Message] = []
    @State private var hasMore = true
    @State private var loading = true
    @State private var loadingMore = false
    @State private var loadError: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var lastSentFailed = false
    @State private var scrollTarget: String?
    @State private var previewImage: ChatImageTarget?
    @State private var didLoad = false

    private var meId: Int { app.me?.id ?? 0 }
    private var conversation: Conversation? { app.conversation(id: conversationId) }
    private var isGroup: Bool { conversation?.isGroup ?? false }
    private var title: String {
        let value = conversation?.displayTitle ?? ""
        return value.isEmpty ? fallbackTitle : value
    }

    var body: some View {
        VStack(spacing: 0) {
            messageArea
            inputBar
        }
        .background(OCTheme.chatBackground.ignoresSafeArea())
        .ocToast(nil)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        Task { await reload() }
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    Button {
                        app.markConversationRead(conversationId)
                    } label: {
                        Label("标记已读", systemImage: "checkmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 17))
                }
                .accessibilityLabel("更多")
            }
        }
        .task { await handleAppear() }
        .onChange(of: app.latestMessage?.id) { _ in handleRealtime() }
        .onReceive(NotificationCenter.default.publisher(for: .ocNewMessage)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let message = info["message"] as? Message else { return }
            mergeMessage(message)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageRecalled)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let messageId = info["messageId"] as? Int else { return }
            markRecalled(messageId)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageRead)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId else { return }
            rebuildRows()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageUpdated)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let message = info["message"] as? Message else { return }
            replaceMessage(message)
        }
        .fullScreenCover(item: $previewImage) { target in
            ChatImageViewer(url: target.url)
        }
    }

    // MARK: 消息区

    private var messageArea: some View {
        ZStack {
            if messages.isEmpty {
                messagePlaceholder
            } else {
                messageList
            }
            if messages.isEmpty && loading {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var messagePlaceholder: some View {
        VStack(spacing: 12) {
            if let loadError {
                OCErrorView(message: loadError) {
                    Task { await reload() }
                }
            } else if !loading {
                OCEmptyState(
                    icon: "bubble.left.and.bubble.right",
                    title: "还没有消息",
                    subtitle: isGroup ? "打个招呼，让大家认识你" : "发条消息开始聊天吧"
                )
            }
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    if loadingMore {
                        OCLoadingView(text: "加载中…")
                    } else if hasMore {
                        Text("上拉加载更多")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.tertiaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .onAppear { Task { await loadMore() } }
                    } else {
                        Text("没有更多消息了")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.tertiaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    ForEach(rows) { row in
                        rowView(row)
                            .id(row.id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .onChange(of: scrollTarget) { target in
                guard let target else { return }
                scrollTo(target, proxy: proxy)
            }
            .onAppear {
                guard let last = rows.last?.id else { return }
                proxy.scrollTo(last, anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: ChatRow) -> some View {
        switch row.kind {
        case .time:
            ChatTimeDivider(text: row.text)
        case .system:
            ChatSystemLine(text: row.text)
        case .message:
            if let message = row.message {
                ChatMessageRow(
                    message: message,
                    isMine: row.isMine,
                    isGroup: isGroup,
                    showName: row.showName,
                    senderName: row.senderName,
                    roleLabel: row.roleLabel,
                    myAvatar: app.me?.avatar,
                    myName: app.me?.displayName ?? ""
                ) { url in
                    previewImage = ChatImageTarget(id: url.absoluteString, url: url)
                }
            }
        }
    }

    // MARK: 输入栏

    private var inputBar: some View {
        VStack(spacing: 6) {
            if lastSentFailed {
                failureLine
            }
            HStack(spacing: 10) {
                inputField
                sendButton
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private var failureLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.circle.fill")
            Text("发送失败，请检查网络后重试")
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
        .foregroundColor(OCTheme.danger)
        .padding(.horizontal, 16)
    }

    private var inputField: some View {
        TextField("发消息…", text: $draft, axis: .vertical)
            .font(.system(size: 15))
            .lineLimit(1...5)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
            .submitLabel(.send)
            .onSubmit { sendText() }
    }

    private var sendButton: some View {
        Button(action: sendText) {
            Image(systemName: "paperplane.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 38, height: 38)
                .background(canSend ? OCTheme.primary : OCTheme.tertiaryText)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel("发送")
    }

    private var canSend: Bool {
        !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: 生命周期

    private func handleAppear() async {
        guard !didLoad else { return }
        didLoad = true
        await reload()
    }

    private func reload() async {
        loading = messages.isEmpty
        do {
            let page = try await app.loadMessages(conversationId: conversationId)
            messages = page.messages
            hasMore = page.hasMore
            loadError = nil
            rebuildRows()
            scrollTarget = rows.last?.id
            reportRead()
        } catch let error as APIClientError {
            loadError = error.message
        } catch {
            loadError = "网络异常，请稍后重试"
        }
        loading = false
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, !loading else { return }
        guard let first = messages.first, first.id > 0 else {
            hasMore = false
            return
        }
        loadingMore = true
        let firstRow = rows.first?.id
        do {
            let page = try await app.loadMessages(conversationId: conversationId, before: first.createdAt)
            let known = Set(messages.map { $0.id })
            let older = page.messages.filter { !known.contains($0.id) }
            messages.insert(contentsOf: older, at: 0)
            hasMore = page.hasMore && !older.isEmpty
            rebuildRows()
            scrollTarget = firstRow
        } catch {
            hasMore = true
        }
        loadingMore = false
    }

    private func handleRealtime() {
        guard let message = app.latestMessage, message.conversationId == conversationId else { return }
        mergeMessage(message)
    }

    // MARK: 消息合并

    /// 统一入口：同一 id 就地替换、新 id 追加并按 id 排序；不重复上报已读。
    private func mergeMessage(_ message: Message) {
        guard message.id > 0 else { return }
        let isNew = !messages.contains { $0.id == message.id }
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else {
            messages.append(message)
        }
        messages.sort { $0.id < $1.id }
        rebuildRows()
        scrollTarget = rows.last?.id
        if isNew && !isGroup && (message.senderId ?? 0) != meId {
            let id = message.id
            Task { await app.markConversationReadRemote(conversationId, lastMessageId: Int64(id)) }
        }
    }

    private func replaceMessage(_ message: Message) {
        guard let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
        messages[index] = message
        rebuildRows()
    }

    private func markRecalled(_ messageId: Int) {
        guard let index = messages.firstIndex(where: { $0.id == messageId }) else { return }
        messages[index].recalled = true
        rebuildRows()
    }

    private func reportRead() {
        guard !isGroup, let last = messages.last, last.id > 0, (last.senderId ?? 0) != meId else { return }
        let id = last.id
        Task { await app.markConversationReadRemote(conversationId, lastMessageId: Int64(id)) }
    }

    // MARK: 发送

    private func sendText() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        if conversation?.isBanned == true {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        sending = true
        lastSentFailed = false
        draft = ""
        Task {
            do {
                _ = try await app.sendMessage(conversationId: conversationId, text: text)
                lastSentFailed = false
            } catch let error as APIClientError {
                draft = text
                lastSentFailed = true
                app.showToast(error.message)
            } catch {
                draft = text
                lastSentFailed = true
                app.showToast("发送失败，请稍后重试")
            }
            sending = false
        }
    }

    // MARK: 行构建

    private func rebuildRows() {
        rows = ChatRowBuilder.build(messages, isGroup: isGroup, meId: meId)
    }

    private func scrollTo(_ target: String, proxy: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000)
            proxy.scrollTo(target, anchor: .bottom)
        }
    }
}

// MARK: - 行构建

private enum ChatRowBuilder {
    static func build(_ messages: [Message], isGroup: Bool, meId: Int) -> [ChatRow] {
        var result: [ChatRow] = []
        result.reserveCapacity(messages.count + 4)
        var previousTime: Int64?
        for message in messages {
            let rowKey = "m-\(message.id)"
            if TimeText.shouldShowSeparator(current: message.createdAt, previous: previousTime) {
                result.append(ChatRow(
                    id: "t-\(message.id)",
                    kind: .time,
                    message: nil,
                    text: TimeText.messageSeparator(message.createdAt),
                    isMine: false,
                    showName: false,
                    senderName: "",
                    roleLabel: ""
                ))
            }
            previousTime = message.createdAt
            if message.type == "system" || message.type == "group_notice" {
                result.append(ChatRow(
                    id: rowKey,
                    kind: .system,
                    message: message,
                    text: systemText(message),
                    isMine: false,
                    showName: false,
                    senderName: "",
                    roleLabel: ""
                ))
                continue
            }
            let isMine = (message.senderId ?? 0) == meId
            let name = senderName(message, isGroup: isGroup)
            result.append(ChatRow(
                id: rowKey,
                kind: .message,
                message: message,
                text: "",
                isMine: isMine,
                showName: isGroup && !isMine,
                senderName: name,
                roleLabel: roleLabel(message.senderGroupRole)
            ))
        }
        return result
    }

    private static func senderName(_ message: Message, isGroup: Bool) -> String {
        guard isGroup else { return message.sender?.displayName ?? "对方" }
        let groupNickname = (message.senderGroupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !groupNickname.isEmpty { return groupNickname }
        let nickname = (message.sender?.nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return nickname.isEmpty ? "群成员" : nickname
    }

    private static func roleLabel(_ role: String?) -> String {
        switch (role ?? "").lowercased() {
        case "owner": return "群主"
        case "admin": return "管理员"
        default: return ""
        }
    }

    private static func systemText(_ message: Message) -> String {
        let text = (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "系统消息" : text
    }
}

// MARK: - 时间分隔 / 系统消息

private struct ChatTimeDivider: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(OCTheme.tertiaryText)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
    }
}

private struct ChatSystemLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(OCTheme.secondaryText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - 消息行

private struct ChatMessageRow: View {
    let message: Message
    let isMine: Bool
    let isGroup: Bool
    let showName: Bool
    let senderName: String
    let roleLabel: String
    let myAvatar: String?
    let myName: String
    let onImageTap: (URL) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if !isMine {
                avatar
            }
            bodyColumn
            if isMine {
                avatar
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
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
        VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
            if showName {
                nameLine
            }
            content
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

    @ViewBuilder
    private var content: some View {
        if message.recalled ?? false {
            Text(isMine ? "你撤回了一条消息" : "对方撤回了一条消息")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.tertiaryText)
                .padding(.vertical, 4)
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
                onImageTap(url)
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
        ChatBubble(isMine: isMine) {
            HStack(spacing: 6) {
                Image(systemName: "waveform")
                    .font(.system(size: 14))
                    .foregroundColor(isMine ? .white : OCTheme.primary)
                Text("\(max(1, message.duration ?? 0))\"")
                    .font(.system(size: 14))
                    .foregroundColor(isMine ? OCTheme.bubbleTextMine : OCTheme.text)
            }
        }
    }

    private func genericBubble(text: String) -> some View {
        ChatBubble(isMine: isMine) {
            Text(text)
                .font(.system(size: 15))
                .foregroundColor(isMine ? OCTheme.bubbleTextMine : OCTheme.text)
        }
    }
}

// MARK: - 气泡

private struct ChatBubble<Content: View>: View {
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

private struct ChatImageViewer: View {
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

private struct ChatImageTarget: Identifiable {
    let id: String
    let url: URL
}
