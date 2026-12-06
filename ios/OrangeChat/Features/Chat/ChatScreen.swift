import SwiftUI
import Foundation
import UIKit

/// 结构极简的聊天页：只做「打开、看消息、发文字、加载更多」。
/// 与功能完整的 ChatView 并存；当 ChatView 在部分系统版本上不稳定时用它兜底。
@MainActor
struct ChatScreen: View {
    let conversation: Conversation

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var messages: [Message] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var input = ""
    @State private var sending = false
    @State private var showInfo = false
    @FocusState private var inputFocused: Bool

    private var myId: Int { app.me?.id ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            header
            separator
            messageArea
            separator
            inputBar
        }
        .background(OCTheme.background.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await loadInitial() }
        .onReceive(NotificationCenter.default.publisher(for: .ocNewMessage)) { note in
            guard let message = note.userInfo?["message"] as? Message,
                  message.conversationId == conversation.id else { return }
            append(message)
        }
        .sheet(isPresented: $showInfo) {
            NavigationStack {
                ChatInfoView(conversation: conversation)
            }
        }
    }

    private var separator: some View {
        Rectangle().fill(OCTheme.separator).frame(height: 0.5)
    }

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
                url: conversation.avatar,
                size: 32,
                corner: 9,
                name: conversation.title,
                isGroup: conversation.isGroup
            )

            Text(conversation.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)

            Spacer(minLength: 0)

            Button {
                showInfo = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .frame(height: 48)
        .background(OCTheme.card)
    }

    private var messageArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if hasMore {
                        ProgressView()
                            .scaleEffect(0.7)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .task { await loadOlder() }
                    }

                    ForEach(messages) { message in
                        row(message)
                            .id(message.id)
                    }

                    Color.clear.frame(height: 1).id("chat-bottom")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .onAppear {
                if let last = messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .overlay {
            if loading && messages.isEmpty {
                ProgressView()
            } else if messages.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 34))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.5))
                    Text(errorText ?? "还没有消息，打个招呼吧")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ message: Message) -> some View {
        if message.type == "system" {
            Text(message.content ?? "")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        } else {
            let mine = (message.senderId ?? 0) == myId
            HStack(alignment: .top, spacing: 8) {
                if mine { Spacer(minLength: 40) }
                if !mine {
                    OCAvatar(
                        url: message.sender?.avatar,
                        size: 32,
                        corner: 9,
                        name: message.sender?.nickname ?? ""
                    )
                }
                VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                    if !mine {
                        Text(message.sender?.nickname ?? "")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    bubble(message, mine: mine)
                }
                if mine { Spacer(minLength: 40) } else { Spacer(minLength: 40) }
            }
        }
    }

    @ViewBuilder
    private func bubble(_ message: Message, mine: Bool) -> some View {
        if message.type == "image", let url = Endpoints.mediaURL(message.mediaUrl) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    Color(white: 0.9)
                }
            }
            .frame(width: 160, height: 160)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            Text(displayText(message))
                .font(.system(size: 15))
                .foregroundColor(mine ? .white : OCTheme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(mine ? OCTheme.primary : OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .textSelection(.enabled)
        }
    }

    private func displayText(_ message: Message) -> String {
        switch message.type {
        case "text": return message.content ?? ""
        case "image": return "[图片]"
        case "video": return "[视频]"
        case "voice": return "[语音]"
        case "card": return "[卡片消息]"
        default: return message.content ?? "[消息]"
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("发消息…", text: $input, axis: .vertical)
                .font(.system(size: 15))
                .lineLimit(1...4)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .focused($inputFocused)
                .disabled(sending)

            Button {
                Task { await send() }
            } label: {
                Text("发送")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(canSend ? OCTheme.primary : OCTheme.secondaryText.opacity(0.4))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(OCTheme.inputBarFill)
    }

    private var canSend: Bool {
        !sending && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func loadInitial() async {
        loading = true
        defer { loading = false }
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["limit": "50"]
            )
            messages = page.messages
            hasMore = page.hasMore ?? false
            errorText = nil
            if let last = messages.last?.id {
                app.markConversationRead(conversation.id, lastMessageId: last)
            }
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            errorText = error.message
        } catch {
            errorText = "网络异常，请稍后重试"
        }
    }

    private func loadOlder() async {
        guard hasMore, !loadingMore, let firstId = messages.first?.id else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["before": "\(firstId)", "limit": "30"]
            )
            let existing = Set(messages.map { $0.id })
            let older = page.messages.filter { !existing.contains($0.id) }
            messages.insert(contentsOf: older, at: 0)
            hasMore = page.hasMore ?? false
        } catch {
            hasMore = false
        }
    }

    private func send() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        sending = true
        input = ""
        defer { sending = false }
        do {
            let response = try await APIClient.shared.sendMessage(
                conversationId: conversation.id,
                type: "text",
                content: text,
                clientId: UUID().uuidString
            )
            append(response.message)
            if let last = messages.last?.id {
                app.markConversationRead(conversation.id, lastMessageId: last)
            }
        } catch let error as ApiError {
            app.showToast(error.message)
            input = text
        } catch {
            app.showToast("发送失败，请重试")
            input = text
        }
    }

    private func append(_ message: Message) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else {
            messages.append(message)
        }
    }
}
