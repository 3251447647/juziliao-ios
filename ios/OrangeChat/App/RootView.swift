import SwiftUI
import Foundation
import UserNotifications

@MainActor
struct RootView: View {
    @EnvironmentObject private var app: AppState

    @AppStorage(ThemeMode.storageKey) private var themeModeRaw = ThemeMode.system.rawValue
    @AppStorage("notificationPromptShownV1") private var notificationPromptShown = false

    @State private var showNotificationPrompt = false

    private var themeMode: ThemeMode { ThemeMode.resolve(themeModeRaw) }

    var body: some View {
        ZStack {
            if app.bootstrapping {
                SplashView()
                    .transition(.opacity)
            } else if app.isBanned {
                // 封禁优先于主界面，避免继续发起受限接口请求。
                BanView()
                    .transition(.opacity)
            } else if app.me != nil {
                // 切号后重建主界面，丢弃上一账号遗留的导航栈与页面状态。
                MainTabView()
                    .id(app.me?.id)
                    .transition(.opacity)
            } else {
                LoginView()
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(themeMode.colorScheme)
        .animation(.easeInOut(duration: 0.2), value: app.bootstrapping)
        .animation(.easeInOut(duration: 0.2), value: app.me?.id)
        .animation(.easeInOut(duration: 0.2), value: app.isBanned)
        .animation(.easeInOut(duration: 0.2), value: app.callSession?.localId)
        // 通话浮层放在 RootView 顶层，任何页面（含切号后的新导航栈）都能弹出。
        .overlay {
            if let session = app.callSession {
                CallOverlayView(session: session, media: app.callMedia)
                    .transition(.opacity)
                    .zIndex(30)
            }
        }
        .overlay(alignment: .top) {
            if let toast = app.toast {
                OCToastBanner(text: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .zIndex(10)
            }
        }
        .overlay {
            if showNotificationPrompt {
                NotificationPermissionPrompt(
                    onLater: {
                        notificationPromptShown = true
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showNotificationPrompt = false
                        }
                    },
                    onEnable: {
                        notificationPromptShown = true
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showNotificationPrompt = false
                        }
                        LocalNotifier.shared.requestAuthorization()
                    }
                )
                .transition(.opacity)
                .zIndex(50)
            }
        }
        .alert(
            "需要权限",
            isPresented: Binding(
                get: { app.permissionAlertText != nil },
                set: { if !$0 { app.permissionAlertText = nil } }
            )
        ) {
            Button("去设置") {
                app.permissionAlertText = nil
                OCPermission.openSettings()
            }
            Button("取消", role: .cancel) {
                app.permissionAlertText = nil
            }
        } message: {
            Text(app.permissionAlertText ?? "")
        }
        .task(id: app.me?.id) {
            await evaluateNotificationPrompt()
        }
        .onChange(of: app.bootstrapping) { value in
            guard !value else { return }
            Task { await evaluateNotificationPrompt() }
        }
    }

    /// 通知授权说明只弹一次；已授权/已拒绝则直接记下，不再打扰。
    private func evaluateNotificationPrompt() async {
        guard !app.bootstrapping, app.me != nil, !notificationPromptShown else { return }
        // 通知权限查询失败时直接跳过提示，不能影响主界面。
        let status = await LocalNotifier.shared.authorizationStatusSafe()
        guard app.me != nil else { return }
        if status == .notDetermined {
            withAnimation(.easeInOut(duration: 0.2)) {
                showNotificationPrompt = true
            }
        } else {
            notificationPromptShown = true
        }
    }
}
