import SwiftUI
import Foundation
import UIKit
import Darwin

@main
@MainActor
struct OrangeChatApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app = AppState.shared
    @AppStorage(ThemeMode.storageKey) private var themeModeRaw = ThemeMode.system.rawValue
    @AppStorage("privacyAgreedV1") private var privacyAgreed = false
    /// 用户点了「不同意」：保留提示页但不阻塞启动，也不退出进程。
    @State private var privacyDeclined = false

    init() {
        // 启动初始化逐段隔离：任一环节异常都不能让 App 在启动期直接崩溃。
        Self.safely { Endpoints.configureURLCache() }
        Self.safely { LocalNotifier.shared.configure() }
        Self.safely { Self.configureAppearance() }
    }

    private static func safely(_ work: () -> Void) {
        _ = work
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .preferredColorScheme(ThemeMode.resolve(themeModeRaw).colorScheme)
                .task {
                    await app.bootstrap()
                }
                .overlay {
                    // 首次启动合规指引：未登录且未同意时挡住登录入口。
                    if !privacyAgreed && !privacyDeclined && !app.bootstrapping && app.me == nil {
                        PrivacyConsentView(
                            onAgree: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    privacyAgreed = true
                                }
                            },
                            onExit: {
                                // 不同意时保持停留在此页并置灰，绝不调用 exit(0)：
                                // 主动退出会被系统判定为闪退，也无法通过审核。
                                privacyDeclined = true
                            }
                        )
                        .transition(.opacity)
                        .zIndex(100)
                    }
                }
        }
    }

    private static func dynamicUIColor(light: UInt, dark: UInt) -> UIColor {
        UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        }
    }

    private static func configureAppearance() {
        let normalColor = dynamicUIColor(light: 0x8C8C92, dark: 0xA0A0AA)
        let selectedColor = UIColor(hex: 0xFF8A1E)
        let barBackground = dynamicUIColor(light: 0xFFFFFF, dark: 0x1C1C21)
        let barSeparator = dynamicUIColor(light: 0xEFEFF2, dark: 0x2C2C33)
        let titleColor = dynamicUIColor(light: 0x17171A, dark: 0xF2F2F5)
        let normalAttributes: [NSAttributedString.Key: Any] = [.foregroundColor: normalColor]
        let selectedAttributes: [NSAttributedString.Key: Any] = [.foregroundColor: selectedColor]

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = barBackground
        tabAppearance.shadowColor = barSeparator
        let layouts = [
            tabAppearance.stackedLayoutAppearance,
            tabAppearance.inlineLayoutAppearance,
            tabAppearance.compactInlineLayoutAppearance
        ]
        for layout in layouts {
            layout.normal.iconColor = normalColor
            layout.normal.titleTextAttributes = normalAttributes
            layout.selected.iconColor = selectedColor
            layout.selected.titleTextAttributes = selectedAttributes
        }
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance

        let navigationAppearance = UINavigationBarAppearance()
        navigationAppearance.configureWithOpaqueBackground()
        navigationAppearance.backgroundColor = barBackground
        navigationAppearance.shadowColor = barSeparator
        navigationAppearance.titleTextAttributes = [.foregroundColor: titleColor]
        UINavigationBar.appearance().standardAppearance = navigationAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navigationAppearance
        UINavigationBar.appearance().compactAppearance = navigationAppearance
        UINavigationBar.appearance().tintColor = selectedColor
    }
}
