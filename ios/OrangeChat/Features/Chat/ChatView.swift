import SwiftUI
import Foundation
import UIKit
import AVFoundation

/// 聊天页。
///
/// 结构刻意保持扁平：VStack(header / 消息列表 / 输入栏)，最多 4 层。
/// 不使用 safeAreaInset、不在消息行里做 GeometryReader + PreferenceKey 回写、
/// 不嵌套 NavigationStack —— 这些是旧版在部分系统上卡死主线程的原因。
/// 消息气泡复用 ChatMessageRow，保证与其它页面展示一致。
@MainActor
struct ChatView: View {
    let conversation: Conversation

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var messages: [ChatMessage] = []
    @State private var loading = true
    @State private var loadingOlder = false
    @State private var hasMore = false
    @State private var loadError: String?
    @State private var inputText = ""
    @State private var sending = false
    @State private var sendError: String?
    @State private var lastReadSent = 0

    private var myId: Int { app.me?.id ?? 0 }
    private var isGroup: Bool { conversation.isGroup }

    private var current: Conversation {
        app.conversations.first(where: { $0.id == conversation.id }) ?? conversation
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            divider
            messageArea
            divider
            inputBar
        }
        .background(OCTheme.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .task { await loadInitial() }
        .onAppear {
            app.currentChatId = conversation.id
            if inputText.isEmpty, let draft = ChatDrafts.get(conversationId: conversation.id) {
                inputText = draft
            }
        }
        .onDisappear {
            app.currentChatId = nil
            let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                ChatDrafts.clear(conversationId: conversation.id)
            } else {
                ChatDrafts.set(inputText, conversationId: conversation.id)
            }
            VoicePlayer.shared.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocNewMessage)) { note in
            guard let message = note.userInfo?["message"] as? Message,
                  message.conversationId == conversation.id else { return }
            upsert(ChatMessage.from(message))
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageRecalled)) { note in
            guard let id = note.userInfo?["conversationId"] as? Int, id == conversation.id else { return }
            Task { await reloadLatest() }
        }
    }

    private var divider: some View {
        Rectangle().fill(OCTheme.separator).frame(height: 0.5)
    }

    // MARK: 顶部

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)

            OCAvatar(
                url: current.avatar,
                size: 32,
                corner: 9,
                name: current.title,
                isGroup: isGroup
            )

            Text(current.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)

            Spacer(minLength: 0)

            Button {
                Task { await reloadLatest() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .disabled(loading)
        }
        .padding(.horizontal, 8)
        .frame(height: 48)
        .background(OCTheme.card)
    }

    // MARK: 消息列表

    private var messageArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if hasMore {
                        Button {
                            Task { await loadOlder(proxy: proxy) }
                        } label: {
                            HStack(spacing: 6) {
                                if loadingOlder {
                                    ProgressView().scaleEffect(0.7)
                                }
                                Text(loadingOlder ? "加载中…" : "查看更早的消息")
                                    .font(.system(size: 12))
                                    .foregroundColor(OCTheme.primary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }

                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        row(for: message, previous: index > 0 ? messages[index - 1] : nil)
                    }

                    Color.clear.frame(height: 1).id(bottomAnchor)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.last?.localId) { _ in
                guard let last = messages.last?.id else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
            .onAppear {
                if let last = messages.last?.id {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
        }
        .overlay {
            if loading && messages.isEmpty {
                ProgressView()
            } else if messages.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 34))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.5))
                    Text(loadError ?? "还没有消息，打个招呼吧")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                    if loadError != nil {
                        Button("重试") { Task { await reloadLatest() } }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(OCTheme.primary)
                    }
                }
                .padding(.horizontal, 32)
            }
        }
    }

    private var bottomAnchor: String { "chat-bottom-\(conversation.id)" }

    @ViewBuilder
    private func row(for message: ChatMessage, previous: ChatMessage?) -> some View {
        VStack(spacing: 12) {
            if let text = separatorText(current: message, previous: previous) {
                Text(text)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(OCTheme.fieldBackground)
                    .clipShape(Capsule())
            }
            ChatMessageRow(
                message: message,
                previous: previous,
                isGroup: isGroup,
                isMine: message.senderId == myId,
                peerReadId: app.peerReads[current.id] ?? 0,
                showReadState: !isGroup && message.localId == lastOwnLocalId,
                onRetry: {},
                onImageTap: {},
                onVoiceTap: {},
                onLookup: { _ in }
            )
            .environmentObject(app)
        }
        .id(message.id)
    }

    private var lastOwnLocalId: String? {
        messages.last(where: { $0.senderId == myId && $0.serverId != nil })?.localId
    }

    /// 时间分隔：首条、间隔 ≥5 分钟或跨天时显示（与 Android 一致）。
    private func separatorText(current: ChatMessage, previous: ChatMessage?) -> String? {
        guard current.createdAt > 0 else { return nil }
        guard let previous, previous.createdAt > 0 else {
            return TimeText.messageSeparator(current.createdAt)
        }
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

            HStack(alignment: .bottom, spacing: 8) {
                TextField("发消息…", text: $inputText, axis: .vertical)
                    .font(.system(size: 15))
                    .lineLimit(1...4)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(OCTheme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .submitLabel(.send)
                    .disabled(sending)
                    .onSubmit { Task { await send() } }

                Button {
                    Task { await send() }
                } label: {
                    Text("发送")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(canSend ? AnyShapeStyle(OCTheme.primary) : AnyShapeStyle(OCTheme.secondaryText.opacity(0.35)))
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
        !sending && !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: 数据

    private func loadInitial() async {
        guard loading else { return }
        defer { loading = false }
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["limit": "50"]
            )
            messages = page.messages.reversed().map { ChatMessage.from($0) }
            hasMore = page.hasMore ?? false
            loadError = nil
            markReadIfNeeded()
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            loadError = error.message
        } catch {
            loadError = "网络异常，请稍后重试"
        }
    }

    private func reloadLatest() async {
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["limit": "50"]
            )
            messages = page.messages.reversed().map { ChatMessage.from($0) }
            hasMore = page.hasMore ?? false
            loadError = nil
            markReadIfNeeded()
        } catch {
            app.showToast("刷新失败，请稍后重试")
        }
    }

    private func loadOlder(proxy: ScrollViewProxy) async {
        guard hasMore, !loadingOlder, let oldest = messages.first(where: { $0.serverId != nil })?.serverId else {
            hasMore = false
            return
        }
        loadingOlder = true
        defer { loadingOlder = false }
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["before": "\(oldest)", "limit": "30"]
            )
            let existing = Set(messages.compactMap { $0.serverId })
            let older = page.messages
                .reversed()
                .map { ChatMessage.from($0) }
                .filter { message in
                    guard let id = message.serverId else { return true }
                    return !existing.contains(id)
                }
            guard !older.isEmpty else {
                hasMore = false
                return
            }
            let anchor = messages.first?.localId
            messages = older + messages
            hasMore = page.hasMore ?? false
            if let anchor {
                proxy.scrollTo(anchor, anchor: .top)
            }
        } catch {
            app.showToast("加载失败，请稍后重试")
        }
    }

    private func send() async {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        sending = true
        sendError = nil
        defer { sending = false }

        let localId = UUID().uuidString
        let outgoing = ChatMessage(
            localId: localId,
            serverId: nil,
            conversationId: conversation.id,
            senderId: myId,
            senderName: app.me?.nickname ?? "",
            senderAvatar: app.me?.avatar ?? "",
            type: "text",
            content: text,
            mediaUrl: "",
            duration: 0,
            createdAt: Int64(Date().timeIntervalSince1970 * 1000),
            status: .sending,
            localMediaPath: nil
        )
        messages.append(outgoing)
        inputText = ""
        ChatDrafts.clear(conversationId: conversation.id)

        do {
            let response = try await APIClient.shared.sendMessage(
                conversationId: conversation.id,
                type: "text",
                content: text,
                clientId: localId
            )
            replace(localId: localId, with: ChatMessage.from(response.message))
            markReadIfNeeded()
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            messages.removeAll(where: { $0.localId == localId })
            inputText = text
            sendError = error.message.isEmpty ? "发送失败，请重试" : error.message
        } catch {
            messages.removeAll(where: { $0.localId == localId })
            inputText = text
            sendError = "发送失败，请检查网络后重试"
        }
    }

    private func replace(localId: String, with message: ChatMessage) {
        if let index = messages.firstIndex(where: { $0.localId == localId }) {
            messages[index] = message
        } else {
            upsert(message)
        }
    }

    private func upsert(_ message: ChatMessage) {
        if let index = messages.firstIndex(where: { $0.localId == message.localId }) {
            messages[index] = message
        } else if let index = messages.firstIndex(where: {
            $0.serverId != nil && $0.serverId == message.serverId
        }) {
            messages[index] = message
        } else {
            messages.append(message)
        }
        markReadIfNeeded()
    }

    private func markReadIfNeeded() {
        let maxId = messages.compactMap { $0.serverId }.max() ?? 0
        guard maxId > 0, maxId > lastReadSent else { return }
        lastReadSent = maxId
        app.markConversationRead(conversation.id, lastMessageId: maxId)
    }
}
