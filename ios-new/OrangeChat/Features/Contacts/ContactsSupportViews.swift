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
        ScrollView {
            LazyVStack(spacing: 0) {
                if items.isEmpty {
                    OCContactsEmpty(icon: "bell.slash", title: "暂无\(title)")
                        .padding(.top, 40)
                } else {
                    ForEach(items) { notice in
                        noticeRow(notice)
                        OCRowDivider(inset: 16)
                    }
                }
            }
        }
        .background(OCTheme.card)
        .refreshable { await app.refreshNotices() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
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
        .task { await app.refreshNotices() }
    }

    private func noticeRow(_ notice: Notice) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if !notice.isRead {
                    OCDot(size: 7)
                }
                Text(notice.title.isEmpty ? title : notice.title)
                    .font(OCFont.medium(15))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(TimeText.conversation(notice.createdAt))
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if !notice.body.isEmpty {
                Text(notice.body)
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { app.markNoticeRead(notice) }
    }
}
