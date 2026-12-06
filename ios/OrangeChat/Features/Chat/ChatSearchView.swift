import SwiftUI
import Foundation

extension Notification.Name {
    /// 聊天记录搜索结果点击后，通知聊天页进入会话并定位到对应消息（与 Android requestMessageHighlight 对齐）。
    static let ocJumpToChatMessage = Notification.Name("oc.jumpToChatMessage")
}

/// 会话内「查找聊天记录」独立页面：本地缓存 + 服务端搜索，结果点击回到会话并定位消息。
@MainActor
struct ChatSearchView: View {
    let conversationId: Int
    var groupId: Int? = nil
    var title: String = ""

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var messages: [ChatMessage] = []
    @State private var remoteMessages: [ChatMessage] = []
    @State private var loading = false
    @State private var searchingRemote = false
    @State private var errorText: String?
    @FocusState private var searchFocused: Bool

    private var keyword: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var pageSubtitle: String? {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return groupId == nil ? nil : "群聊"
    }

    private var results: [ChatMessage] {
        guard !keyword.isEmpty else { return [] }
        var seen = Set<String>()
        return (messages + remoteMessages)
            .filter { message in
                guard seen.insert(message.localId).inserted else { return false }
                return matches(message)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar

            SwiftUI.Group {
                if keyword.isEmpty {
                    OCEmptyState(
                        icon: "magnifyingglass",
                        title: "查找聊天记录",
                        subtitle: "输入关键词，在本会话的聊天记录中查找"
                    )
                    .padding(.top, 60)
                } else if results.isEmpty {
                    if loading {
                        OCLoadingView()
                            .padding(.top, 80)
                    } else if let errorText, messages.isEmpty {
                        OCErrorView(message: errorText) {
                            Task { await load() }
                        }
                        .padding(.top, 60)
                    } else {
                        OCEmptyState(
                            icon: "text.magnifyingglass",
                            title: "没有找到相关记录",
                            subtitle: "换个关键词试试"
                        )
                        .padding(.top, 60)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(results) { message in
                                Button {
                                    select(message)
                                } label: {
                                    resultRow(message)
                                }
                                .buttonStyle(.plain)
                                if message.id != results.last?.id {
                                    OCRowDivider(leading: 62)
                                }
                            }
                        }
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                        .padding(16)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !keyword.isEmpty && !results.isEmpty {
                Text("共 \(results.count) 条记录 · 已加载 \(messages.count + remoteMessages.count) 条")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(OCTheme.card)
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle(
            "查找聊天记录",
            subtitle: pageSubtitle
        )
        .ocHidesTabBar()
        .task {
            await load()
            focusSearchField()
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            TextField("搜索聊天记录", text: $query)
                .font(.system(size: 15))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit {
                    Task { await searchRemote() }
                }
            if !query.isEmpty {
                Button {
                    query = ""
                    remoteMessages = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(OCTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func resultRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 10) {
            OCAvatar(
                url: message.senderAvatar,
                size: 36,
                corner: 10,
                name: message.senderName
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(message.senderId == app.me?.id ? "我" : displayName(message))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(TimeText.conversation(message.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Text(displayText(message))
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    /// 点击结果：进入会话并定位消息；导航栈中的资料/设置页会依次退场。
    private func select(_ message: ChatMessage) {
        NotificationCenter.default.post(
            name: .ocOpenConversation,
            object: nil,
            userInfo: ["conversationId": conversationId]
        )
        NotificationCenter.default.post(
            name: .ocJumpToChatMessage,
            object: nil,
            userInfo: [
                "conversationId": conversationId,
                "messageId": message.serverId ?? 0,
                "localId": message.localId
            ]
        )
        dismiss()
    }

    private func focusSearchField() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            searchFocused = true
        }
    }

    private func displayName(_ message: ChatMessage) -> String {
        let name = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "橘子用户" : name
    }

    private func displayText(_ message: ChatMessage) -> String {
        if message.isRecalled { return "撤回了一条消息" }
        if let card = message.card {
            let preview = card.previewText
            return preview.isEmpty ? "[卡片消息]" : preview
        }
        switch message.type {
        case "image":
            if message.isSticker { return "[表情]" }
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

    private func matches(_ message: ChatMessage) -> Bool {
        let text = displayText(message) + " " + displayName(message)
        return text.range(of: keyword, options: .caseInsensitive) != nil
    }

    private func load() async {
        let cachedKey = "messages-\(conversationId)"
        if let cached = CacheStore.shared.load(MessagesCache.self, key: cachedKey), !cached.messages.isEmpty {
            merge(cached.messages)
        }
        loading = true
        errorText = nil
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversationId)/messages",
                query: ["limit": "100"]
            )
            let incoming = page.messages.reversed().map { ChatMessage.from($0) }
            merge(incoming)
        } catch let error as ApiError {
            if messages.isEmpty { errorText = error.message }
        } catch {
            if messages.isEmpty { errorText = "网络异常，请稍后重试" }
        }
        loading = false
    }

    /// 服务端会话内搜索：GET /messages/search?conversationId=，补充本地缓存未覆盖的历史消息。
    private func searchRemote() async {
        let text = keyword
        guard !text.isEmpty, !searchingRemote else { return }
        searchingRemote = true
        defer { searchingRemote = false }
        do {
            let page = try await APIClient.shared.searchMessages(
                q: text,
                limit: 50,
                conversationId: conversationId
            )
            let hits = page.results.map { ChatMessage.from($0.message) }
            var existing = Set(remoteMessages.map { $0.localId })
            for hit in hits where !existing.contains(hit.localId) {
                remoteMessages.append(hit)
                existing.insert(hit.localId)
            }
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            // 服务端搜索失败时保留本地过滤结果，不阻塞。
        } catch {
            // 忽略网络异常，保留本地结果。
        }
    }

    private func merge(_ incoming: [ChatMessage]) {
        var existing = Set(messages.map { $0.localId })
        for message in incoming where !existing.contains(message.localId) {
            messages.append(message)
            existing.insert(message.localId)
        }
        messages.sort { $0.createdAt < $1.createdAt }
    }
}
