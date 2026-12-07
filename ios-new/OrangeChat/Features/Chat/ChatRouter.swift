import SwiftUI

/// 会话导航路由：会话列表点击时把目标会话交给首页的 NavigationStack。
/// 用单个状态变量 + 单个 navigationDestination 实现，避免多个
/// navigationDestination(isPresented:) 在 NavigationStack 里互相干扰。
@MainActor
final class ChatRouter: ObservableObject {
    static let shared = ChatRouter()
    @Published var conversationId: Int?

    private init() {}

    func open(_ conversationId: Int) {
        self.conversationId = conversationId
    }
}

enum NavigationRouter {
    @MainActor
    static func openConversation(_ conversationId: Int) {
        ChatRouter.shared.open(conversationId)
    }
}
