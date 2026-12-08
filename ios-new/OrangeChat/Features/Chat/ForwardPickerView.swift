import Foundation
import SwiftUI

/// 转发选择器：最近单聊 / 群聊 / 好友可多选，逐条原样转发到目标会话。
@MainActor
struct ForwardPickerView: View {
    let messages: [Message]
    let excludingConversationId: Int

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedConversationIds = Set<Int>()
    @State private var selectedFriendIds = Set<Int>()
    @State private var sending = false
    @State private var progress = 0
    @State private var total = 0
    @State private var errorText: String?

    private var directConversations: [Conversation] {
        app.conversations.filter { !$0.isGroup && $0.id != excludingConversationId }
    }

    private var groupConversations: [Conversation] {
        app.conversations.filter { $0.isGroup && $0.id != excludingConversationId }
    }

    private var friendOnly: [Friend] {
        app.friends.filter { friend in
            !app.conversations.contains { !$0.isGroup && $0.peerId == friend.user.id }
        }
    }

    private var targetCount: Int {
        selectedConversationIds.count + selectedFriendIds.count
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            separator
            if sending {
                sendingLine
            }
            if let errorText {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            content
        }
        .background(OCTheme.background)
        .presentationDetents([.large])
        .interactiveDismissDisabled(sending)
        .task {
            if app.friends.isEmpty {
                await app.refreshFriends()
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button("取消") {
                dismiss()
            }
            .font(.system(size: 15))
            .foregroundColor(OCTheme.secondaryText)
            .disabled(sending)

            Spacer(minLength: 0)

            VStack(spacing: 2) {
                Text(messages.count > 1 ? "转发 \(messages.count) 条消息" : "转发给")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text(targetCount > 0 ? "已选 \(targetCount) 个会话" : "可多选")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            Spacer(minLength: 0)

            Button {
                send()
            } label: {
                Text(sending ? "转发中" : "发送")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(targetCount > 0 ? OCTheme.primary : OCTheme.tertiaryText)
            }
            .disabled(targetCount == 0 || sending)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(OCTheme.card)
    }

    private var separator: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
    }

    private var sendingLine: some View {
        HStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.8)
            Text(total > 0 ? "转发中 \(progress)/\(total)" : "准备中…")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var content: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if !directConversations.isEmpty {
                    sectionHeader("最近聊天", hint: "单聊")
                    ForEach(directConversations) { conversation in
                        conversationRow(conversation)
                    }
                }
                if !groupConversations.isEmpty {
                    sectionHeader("群聊", hint: "\(groupConversations.count) 个")
                    ForEach(groupConversations) { conversation in
                        conversationRow(conversation)
                    }
                }
                sectionHeader("好友", hint: friendOnly.isEmpty ? "已在最近聊天中" : "\(friendOnly.count) 位")
                if friendOnly.isEmpty {
                    Text("最近聊天已覆盖全部好友，可直接在上方选择。")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                } else {
                    ForEach(friendOnly) { friend in
                        friendRow(friend)
                    }
                }
            }
            .padding(.bottom, 30)
        }
    }

    private func sectionHeader(_ title: String, hint: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(OCTheme.text)
            Text(hint)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private func conversationRow(_ conversation: Conversation) -> some View {
        let selected = selectedConversationIds.contains(conversation.id)
        let subtitle = conversation.isGroup
            ? "\(max(0, conversation.memberCount ?? 0)) 人群聊"
            : "最近聊天"
        return selectionRow(
            selected: selected,
            avatar: conversation.avatar,
            isGroup: conversation.isGroup,
            title: conversation.displayTitle,
            subtitle: subtitle
        ) {
            toggleConversation(conversation.id)
        }
    }

    private func friendRow(_ friend: Friend) -> some View {
        let selected = selectedFriendIds.contains(friend.user.id)
        let subtitle = friend.user.orangeNumber.isEmpty ? "好友" : "橘子号 \(friend.user.orangeNumber)"
        return selectionRow(
            selected: selected,
            avatar: friend.user.avatar,
            isGroup: false,
            title: friend.displayName,
            subtitle: subtitle
        ) {
            toggleFriend(friend.user.id)
        }
    }

    private func selectionRow(
        selected: Bool,
        avatar: String?,
        isGroup: Bool,
        title: String,
        subtitle: String,
        onTap: @escaping () -> Void
    ) -> some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                OCAvatar(url: avatar, size: 42, corner: 12, name: title, isGroup: isGroup)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundColor(selected ? OCTheme.primary : OCTheme.tertiaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(OCTheme.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleConversation(_ id: Int) {
        if selectedConversationIds.contains(id) {
            selectedConversationIds.remove(id)
        } else {
            selectedConversationIds.insert(id)
        }
    }

    private func toggleFriend(_ id: Int) {
        if selectedFriendIds.contains(id) {
            selectedFriendIds.remove(id)
        } else {
            selectedFriendIds.insert(id)
        }
    }

    private func send() {
        guard !sending else { return }
        let forwards = messages.filter { ChatMessageKit.canForward($0) }
        guard !forwards.isEmpty else {
            errorText = "该消息不支持转发"
            return
        }
        guard targetCount > 0 else {
            errorText = "请选择转发对象"
            return
        }
        sending = true
        errorText = nil
        progress = 0
        total = 0

        Task {
            var targets = Array(selectedConversationIds)
            var failures = 0
            for friendId in selectedFriendIds {
                do {
                    let conversation = try await app.openDirectConversation(userId: friendId)
                    if !targets.contains(conversation.id) {
                        targets.append(conversation.id)
                    }
                } catch {
                    failures += 1
                }
            }

            total = targets.count * forwards.count
            var sent = 0
            for targetId in targets {
                for message in forwards {
                    do {
                        _ = try await app.sendMessage(
                            conversationId: targetId,
                            type: message.type,
                            content: message.content ?? "",
                            mediaUrl: message.mediaUrl ?? "",
                            duration: message.duration ?? 0
                        )
                        sent += 1
                        progress = sent
                    } catch {
                        failures += 1
                    }
                }
            }

            sending = false
            if sent > 0 && failures == 0 {
                app.showToast(forwards.count > 1 ? "已转发 \(sent) 条" : "已转发")
                dismiss()
            } else if sent > 0 {
                errorText = "已转发 \(sent) 条，部分会话失败"
                app.showToast(errorText ?? "部分转发失败")
            } else {
                errorText = "转发失败，请稍后重试"
                app.showToast(errorText ?? "转发失败")
            }
        }
    }
}
