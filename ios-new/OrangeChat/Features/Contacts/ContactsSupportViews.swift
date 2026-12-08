import SwiftUI

/// 从通讯录 / 搜索结果进入会话：直接渲染真实聊天页。
struct ConversationEntryView: View {
    let conversation: Conversation

    var body: some View {
        ChatView(
            conversationId: conversation.id,
            fallbackTitle: conversation.displayTitle
        )
        .toolbar(.hidden, for: .tabBar)
    }
}

/// 通知列表：群通知 / 系统通知共用。
struct NoticesView: View {
    @EnvironmentObject private var app: AppState
    let type: String
    let title: String
    @State private var marking = false

    private var items: [Notice] {
        let filtered: [Notice]
        if type == "group" {
            filtered = app.notices.filter { $0.type == "group" }
        } else {
            filtered = app.notices.filter { $0.type != "friend" && $0.type != "group" }
        }
        return filtered.sorted { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
    }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(marking ? "处理中…" : "全部已读") {
                        guard !marking else { return }
                        marking = true
                        Task {
                            await app.markAllNoticesRead()
                            marking = false
                        }
                    }
                    .font(OCFont.regular(14))
                    .disabled(marking || items.isEmpty)
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .task { await app.refreshNotices() }
    }

    @ViewBuilder
    private var content: some View {
        if items.isEmpty {
            // Android: LazyColumn 内 fillParentMaxSize 的 EmptyState（居中）
            OCContactsEmpty(
                icon: "bell.slash",
                title: "暂无\(title)",
                hint: "系统消息与相关通知会出现在这里"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { notice in
                        noticeRow(notice)
                    }
                    Color.clear.frame(height: 12)
                }
            }
            .refreshable { await app.refreshNotices() }
        }
    }

    /// Android `NoticeRow`：Surface(圆角 16) + padding(14/5)，内部 38 图标块 + 11 + 文本列。
    private func noticeRow(_ notice: Notice) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: noticeIcon(notice.type))
                        .font(OCFont.regular(20))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Text(notice.title.isEmpty ? "通知" : notice.title)
                            .font(notice.isRead ? OCFont.regular(14) : OCFont.semibold(14))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                        if !notice.isRead {
                            Circle()
                                .fill(OCTheme.danger)
                                .frame(width: 6, height: 6)
                                .padding(.leading, 6)
                        }
                        Spacer(minLength: 8)
                        Text(TimeText.conversation(notice.createdAt))
                            .font(OCFont.regular(10))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                    if !notice.body.isEmpty {
                        Text(notice.body)
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineSpacing(6)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { app.markNoticeRead(notice) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
    }

    private func noticeIcon(_ type: String) -> String {
        switch type {
        case "friend_request": return "person.badge.plus"
        case "group_invite": return "person.3.fill"
        case "group_notice": return "megaphone.fill"
        default: return "bell.fill"
        }
    }
}
