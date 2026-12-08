import SwiftUI

/// 主框架：四个 Tab。
///
/// 底部 Tab 栏只在四个根页面（首页 / 通讯录 / 发现 / 我的）显示，
/// 二级页面各自在 body 末尾声明 `.toolbar(.hidden, for: .tabBar)` 隐藏。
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
        .tint(OCTheme.orange)
    }

}
