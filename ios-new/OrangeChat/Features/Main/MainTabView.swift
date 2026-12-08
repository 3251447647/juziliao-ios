import SwiftUI

/// 主框架：四个 Tab。
///
/// 底部 Tab 栏只在四个根页面（首页 / 通讯录 / 发现 / 我的）显示，
/// 二级页面各自在 body 末尾声明 `.toolbar(.hidden, for: .tabBar)` 隐藏。
@MainActor
struct MainTabView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var tabs = MainTabRouter.shared

    var body: some View {
        TabView(selection: $tabs.selection) {
            NavigationStack {
                HomeView()
            }
            .tabItem {
                Label("首页", systemImage: "bubble.left.and.bubble.right.fill")
            }
            .tag(MainTabRouter.Tab.home.rawValue)

            NavigationStack {
                ContactsView()
            }
            .tabItem {
                Label("通讯录", systemImage: "person.2.fill")
            }
            .tag(MainTabRouter.Tab.contacts.rawValue)

            NavigationStack {
                DiscoverView()
            }
            .tabItem {
                Label("发现", systemImage: "safari.fill")
            }
            .tag(MainTabRouter.Tab.discover.rawValue)

            NavigationStack {
                MeView()
            }
            .tabItem {
                Label("我的", systemImage: "person.crop.circle.fill")
            }
            .tag(MainTabRouter.Tab.mine.rawValue)
        }
        .tint(OCTheme.orange)
    }
}

/// 根 Tab 选中态：首页空态「去通讯录」等跨页跳转用它切换（对应 Android `nav.resetTo(MainTab)`）。
@MainActor
final class MainTabRouter: ObservableObject {
    enum Tab: Int {
        case home = 0
        case contacts = 1
        case discover = 2
        case mine = 3
    }

    static let shared = MainTabRouter()
    @Published var selection: Int = Tab.home.rawValue

    private init() {}

    func select(_ tab: Tab) {
        selection = tab.rawValue
    }
}
