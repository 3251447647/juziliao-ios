import SwiftUI
import Foundation
import UIKit

@MainActor
struct ForwardPickerView: View {
    let messages: [ChatMessage]
    let onSent: ((_ sent: Int, _ failed: Int, _ error: String?) -> Void)?

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var sendingKey: String?

    init(message: ChatMessage) {
        self.messages = [message]
        self.onSent = nil
    }

    init(
        messages: [ChatMessage],
        onSent: ((_ sent: Int, _ failed: Int, _ error: String?) -> Void)? = nil
    ) {
        self.messages = messages
        self.onSent = onSent
    }

    private var keyword: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var groups: [Conversation] {
        let list = app.groupConversations
        guard !keyword.isEmpty else { return list }
        return list.filter { $0.title.localizedCaseInsensitiveContains(keyword) }
    }

    private var friends: [Friend] {
        guard !keyword.isEmpty else { return app.friends }
        return app.friends.filter { friend in
            friend.displayName.localizedCaseInsensitiveContains(keyword)
                || friend.user.displayName.localizedCaseInsensitiveContains(keyword)
                || friend.user.orangeNumber.localizedCaseInsensitiveContains(keyword)
        }
    }

    private var hasTargets: Bool {
        !groups.isEmpty || !friends.isEmpty || !recentConversations.isEmpty
    }

    /// 未输入搜索词时展示最近聊天（置顶优先、活跃时间倒序）。
    private var recentConversations: [Conversation] {
        keyword.isEmpty ? app.conversations : []
    }

    private var busyConversationId: Int? {
        guard let key = sendingKey, key.hasPrefix("c-") else { return nil }
        return Int(key.dropFirst(2))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                if !recentConversations.isEmpty {
                    OCRecentChatsSection(
                        conversations: recentConversations,
                        currentUserId: app.me?.id ?? 0,
                        busyConversationId: busyConversationId
                    ) { conversation in
                        forward(to: conversation, key: "c-\(conversation.id)")
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                if !hasTargets {
                    if app.friends.isEmpty && app.groupConversations.isEmpty && app.conversations.isEmpty {
                        OCEmptyState(
                            icon: "arrowshape.turn.up.right",
                            title: "暂无可转发的会话",
                            subtitle: "先去通讯录添加好友吧"
                        )
                        .padding(.top, 60)
                    } else {
                        OCEmptyState(icon: "magnifyingglass", title: "没有找到相关内容")
                            .padding(.top, 60)
                    }
                    Spacer(minLength: 0)
                } else {
                    List {
                        if !groups.isEmpty {
                            Section {
                                ForEach(groups) { conversation in
                                    Button {
                                        forward(to: conversation, key: "g-\(conversation.id)")
                                    } label: {
                                        groupRow(conversation)
                                    }
                                    .buttonStyle(.plain)
                                    .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                                    .listRowBackground(OCTheme.card)
                                    .listRowSeparatorTint(OCTheme.separator)
                                }
                            } header: {
                                sectionHeader("群聊")
                            }
                        }

                        if !friends.isEmpty {
                            Section {
                                ForEach(friends) { friend in
                                    Button {
                                        forwardToFriend(friend, key: "u-\(friend.user.id)")
                                    } label: {
                                        friendRow(friend)
                                    }
                                    .buttonStyle(.plain)
                                    .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                                    .listRowBackground(OCTheme.card)
                                    .listRowSeparatorTint(OCTheme.separator)
                                }
                            } header: {
                                sectionHeader("好友")
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("转发到")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(sendingKey != nil)
                }
            }
            .task {
                if app.friends.isEmpty {
                    await app.refreshFriends()
                }
                if app.conversations.isEmpty {
                    await app.refreshConversations()
                }
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
            TextField("搜索好友或群聊", text: $query)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(OCTheme.secondaryText)
            .textCase(nil)
    }

    private func groupRow(_ conversation: Conversation) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: conversation.avatar,
                size: 44,
                corner: 12,
                name: conversation.title,
                isGroup: true
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(conversation.title)
                    .font(.system(size: 15, weight: .medium))
                    .ocGroupNameStyle(pretty: conversation.groupIsPretty)
                    .lineLimit(1)
                Text("群聊 · \(conversation.memberCount ?? 0) 人")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 8)
            trailingIndicator(key: "g-\(conversation.id)")
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func friendRow(_ friend: Friend) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: friend.user.avatar,
                size: 44,
                name: friend.displayName,
                vipLevel: friend.user.effectiveVipLevel,
                pretty: friend.user.isPretty
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(friend.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text("橘子号 \(friend.user.orangeNumber)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 8)
            trailingIndicator(key: "u-\(friend.user.id)")
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func trailingIndicator(key: String) -> some View {
        if sendingKey == key {
            ProgressView()
                .scaleEffect(0.8)
        } else {
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
    }

    private func forwardToFriend(_ friend: Friend, key: String) {
        guard sendingKey == nil else { return }
        sendingKey = key
        Task {
            do {
                let conversation: Conversation
                if let existing = app.conversations.first(where: {
                    !$0.isGroup && $0.peerId == friend.user.id
                }) {
                    conversation = existing
                } else {
                    let response: ConversationResponse = try await APIClient.shared.post(
                        "/conversations/direct",
                        body: ["userId": friend.user.id]
                    )
                    conversation = response.conversation
                    app.upsertConversation(conversation)
                }
                let result = await sendAll(to: conversation)
                await app.refreshConversations()
                complete(result)
            } catch {
                app.showToast((error as? ApiError)?.message ?? "转发失败")
            }
            sendingKey = nil
        }
    }

    private func forward(to conversation: Conversation, key: String) {
        guard sendingKey == nil else { return }
        sendingKey = key
        Task {
            let result = await sendAll(to: conversation)
            await app.refreshConversations()
            sendingKey = nil
            complete(result)
        }
    }

    /// 逐条发送，记录成功与失败数量（失败不阻断后续消息）。
    private func sendAll(to conversation: Conversation) async -> (sent: Int, failed: Int, error: String?) {
        var sent = 0
        var failed = 0
        var firstError: String?
        for message in messages {
            do {
                try await send(message, to: conversation)
                sent += 1
            } catch {
                failed += 1
                if firstError == nil {
                    firstError = (error as? ApiError)?.message ?? "转发失败"
                }
            }
        }
        return (sent, failed, firstError)
    }

    private func complete(_ result: (sent: Int, failed: Int, error: String?)) {
        if let onSent {
            onSent(result.sent, result.failed, result.error)
            if result.sent > 0 {
                dismiss()
            }
            return
        }
        if result.sent > 0 {
            app.showToast("已转发")
            dismiss()
        } else {
            app.showToast(result.error ?? "转发失败")
        }
    }

    private func send(_ message: ChatMessage, to conversation: Conversation) async throws {
        var body: [String: Any] = [
            "type": message.type,
            "clientId": UUID().uuidString
        ]
        switch message.type {
        case "text":
            body["content"] = message.content
        case "image", "voice", "video":
            var media = message.mediaUrl
            if media.isEmpty, let path = message.localMediaPath,
               let data = FileManager.default.contents(atPath: path) {
                switch message.type {
                case "image":
                    media = try await APIClient.shared.upload(
                        data: data,
                        filename: "forward-\(UUID().uuidString).jpg",
                        mimeType: "image/jpeg"
                    )
                case "video":
                    media = try await APIClient.shared.uploadVideo(
                        data: data,
                        clientId: UUID().uuidString
                    )
                default:
                    media = try await APIClient.shared.upload(
                        data: data,
                        filename: "forward-\(UUID().uuidString).m4a",
                        mimeType: "audio/mp4"
                    )
                }
            }
            guard !media.isEmpty else {
                throw ApiError.server(code: "NO_MEDIA", message: "消息内容已失效，无法转发")
            }
            body["mediaUrl"] = media
            switch message.type {
            case "voice":
                body["duration"] = min(3600, max(1, message.duration))
            case "video":
                // 服务端校验视频必须带 mediaUrl；时长可选，有真实值就一并转发。
                if message.duration > 0 {
                    body["duration"] = min(3600, message.duration)
                }
                body["content"] = mediaContentJSON(for: message, url: media)
            default:
                break
            }
        default:
            body["content"] = message.content
        }
        let _: MessageResponse = try await APIClient.shared.post(
            "/conversations/\(conversation.id)/messages",
            body: body
        )
    }

    /// 转发视频的 content 写入新地址与尺寸/文字说明，避免沿用原消息的旧地址。
    private func mediaContentJSON(for message: ChatMessage, url: String) -> String {
        var object: [String: Any] = ["url": url]
        if let size = message.mediaSize {
            object["width"] = size.width
            object["height"] = size.height
        }
        if let text = message.imageCaption {
            object["text"] = text
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let output = String(data: data, encoding: .utf8) else {
            return url
        }
        return output
    }
}
