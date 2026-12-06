import SwiftUI
import Foundation

/// 好友名片分享：多选好友，上限取 publicConfig.groupShareMaxCount（默认 10）。
/// 与服务端 `POST /users/:id/share {userIds}` 对应，生成 user_card 卡片。
@MainActor
struct FriendCardShareView: View {
    let userId: Int
    var userName: String = ""
    var onShared: ((Int) -> Void)? = nil

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIds: Set<Int> = []
    @State private var submitting = false
    @State private var errorText: String?

    private var maxCount: Int {
        min(50, max(1, app.publicConfig?.groupShareMaxCount ?? 10))
    }

    private var isFull: Bool {
        selectedIds.count >= maxCount
    }

    private var titleName: String {
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "好友名片" : "\(name)的名片"
    }

    private var selectableFriends: [Friend] {
        app.friends.filter { $0.user.id != userId }
    }

    /// 最近聊过且仍为好友的单聊会话：置顶优先、活跃时间倒序，供快捷选择。
    private var recentFriendConversations: [Conversation] {
        app.conversations.filter { conversation in
            guard !conversation.isGroup, let peerId = conversation.peerId else { return false }
            return selectableFriends.contains { $0.user.id == peerId }
        }
    }

    var body: some View {
        NavigationStack {
            SwiftUI.Group {
                if selectableFriends.isEmpty {
                    OCEmptyState(
                        icon: "person.badge.plus",
                        title: "还没有好友",
                        subtitle: "先添加好友，再分享名片"
                    )
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            if !recentFriendConversations.isEmpty {
                                OCRecentChatsSection(
                                    conversations: recentFriendConversations,
                                    currentUserId: app.me?.id ?? 0,
                                    selectedPeerIds: selectedIds
                                ) { conversation in
                                    if let peerId = conversation.peerId {
                                        toggle(peerId)
                                    }
                                }
                            }

                            Text("选择好友，将「\(titleName)」以卡片消息发送到与对方的单聊")
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)

                            LazyVStack(spacing: 0) {
                                ForEach(selectableFriends) { friend in
                                    Button {
                                        toggle(friend.user.id)
                                    } label: {
                                        friendRow(friend)
                                    }
                                    .buttonStyle(.plain)
                                    if friend.id != selectableFriends.last?.id {
                                        OCRowDivider(leading: 70)
                                    }
                                }
                            }
                            .background(OCTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                        }
                        .padding(16)
                    }
                }
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("分享好友名片")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(submitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(submitting ? "分享中…" : "分享") {
                        submit()
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedIds.isEmpty || submitting)
                }
            }
            .safeAreaInset(edge: .bottom) {
                footer
            }
            .overlay(alignment: .bottom) {
                if let errorText {
                    OCToastBanner(text: errorText)
                        .padding(.bottom, 76)
                }
            }
            .task {
                await app.loadPublicConfig()
                await app.refreshFriends()
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("已选 \(selectedIds.count)/\(maxCount)")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(isFull ? OCTheme.danger : OCTheme.secondaryText)
            Spacer()
            Text("最多 \(maxCount) 位好友")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.horizontal, 20)
        .frame(height: 44)
        .background(OCTheme.card)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func friendRow(_ friend: Friend) -> some View {
        let selected = selectedIds.contains(friend.user.id)
        let vipLevel = friend.user.effectiveVipLevel
        let pretty = friend.user.isPretty
        return HStack(spacing: 12) {
            OCAvatar(
                url: friend.user.avatar,
                size: 42,
                name: friend.displayName,
                vipLevel: vipLevel,
                pretty: pretty
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(friend.displayName)
                        .font(.system(size: 15))
                        .ocNameStyle(vipLevel: vipLevel, pretty: pretty, fallback: OCTheme.text)
                        .lineLimit(1)
                    if vipLevel > 0 {
                        OCVipBadge(level: vipLevel, height: 13, animated: false, shimmer: false)
                            .fixedSize()
                    }
                    if pretty && !friend.user.orangeNumber.isEmpty {
                        OCPersonalPrettyBadge(number: friend.user.orangeNumber, animated: false)
                            .fixedSize()
                    }
                }
                let signature = (friend.user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !signature.isEmpty {
                    Text(signature)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 21))
                .foregroundColor(selected ? OCTheme.primary : OCTheme.separator)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func toggle(_ id: Int) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
            return
        }
        guard selectedIds.count < maxCount else {
            app.showToast("最多选择 \(maxCount) 位好友")
            return
        }
        selectedIds.insert(id)
    }

    private func submit() {
        guard !selectedIds.isEmpty, !submitting else { return }
        submitting = true
        errorText = nil
        Task {
            do {
                let response = try await APIClient.shared.shareUser(
                    userId: userId,
                    userIds: Array(selectedIds),
                    clientId: UUID().uuidString
                )
                let sent = response.sentCount
                if sent <= 0 {
                    errorText = "分享失败，请确认对方仍是你的好友"
                } else {
                    if let onShared {
                        onShared(sent)
                    } else {
                        app.showToast("已分享给 \(sent) 位好友")
                    }
                    dismiss()
                }
            } catch {
                errorText = (error as? ApiError)?.message ?? "分享失败，请稍后重试"
            }
            submitting = false
        }
    }
}
