import SwiftUI

/// 从通讯录 / 搜索结果进入会话：直接渲染真实聊天页。
struct ConversationEntryView: View {
    let conversation: Conversation
    /// 搜索命中消息时传入，进入后定位并高亮该条。
    var highlightMessageId: Int = 0

    var body: some View {
        ChatView(
            conversationId: conversation.id,
            fallbackTitle: conversation.displayTitle,
            highlightMessageId: highlightMessageId
        )
        .toolbar(.hidden, for: .tabBar)
    }
}
