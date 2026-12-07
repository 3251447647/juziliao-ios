import SwiftUI

@MainActor
struct MainTabView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var router = ChatRouter.shared
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                HomeView()
                    .navigationDestination(item: $router.conversationId) { id in
                        ChatView(conversationId: id)
                    }
            }
            .tabItem {
                Label("首页", systemImage: "bubble.left.and.bubble.right.fill")
            }
            .badge(badgeText(app.unreadTotal))
            .tag(0)

            NavigationStack {
                ContactsView()
            }
            .tabItem {
                Label("通讯录", systemImage: "person.2.fill")
            }
            .badge(badgeText(app.contactsBadge))
            .tag(1)

            NavigationStack {
                DiscoverView()
            }
            .tabItem {
                Label("发现", systemImage: "safari.fill")
            }
            .badge(badgeText(app.discoverBadge))
            .tag(2)

            NavigationStack {
                MeView()
            }
            .tabItem {
                Label("我的", systemImage: "person.crop.circle.fill")
            }
            .tag(3)
        }
        .tint(OCTheme.primary)
        .onChange(of: app.pendingOpenConversationId) { value in
            guard value != nil else { return }
            selection = 0
        }
    }

    /// 系统角标只接受文本；0 时返回 nil 以隐藏。
    private func badgeText(_ count: Int) -> Text? {
        guard count > 0 else { return nil }
        return Text(count > 99 ? "99+" : "\(count)")
    }
}
