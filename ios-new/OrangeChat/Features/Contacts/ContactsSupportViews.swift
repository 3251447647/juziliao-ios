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
