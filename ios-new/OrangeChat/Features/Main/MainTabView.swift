import SwiftUI

@MainActor
struct MainTabView: View {
    @EnvironmentObject private var app: AppState
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                HomeView()
            }
            .tabItem {
                Label("首页", systemImage: "bubble.left.and.bubble.right.fill")
            }
            .tag(0)

            NavigationStack {
                ContactsView()
            }
            .tabItem {
                Label("通讯录", systemImage: "person.2.fill")
            }
            .tag(1)

            NavigationStack {
                DiscoverView()
            }
            .tabItem {
                Label("发现", systemImage: "safari.fill")
            }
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
    }
}
