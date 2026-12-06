import SwiftUI
import Foundation
import UserNotifications

@MainActor
struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var scenePhase

    @State private var cacheSize: Int64 = 0
    @State private var showClearConfirm = false
    @State private var showLogoutConfirm = false
    @State private var showDeleteAccount = false
    @State private var loggingOut = false
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var notificationBannerDismissed = false
    @State private var showNotificationPrompt = false

    private var notificationStatusText: String {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral:
            return "已开启"
        case .denied:
            return "已关闭"
        case .notDetermined:
            return "未开启"
        @unknown default:
            return "未知"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if notificationStatus == .denied && !notificationBannerDismissed {
                    notificationBanner
                        .padding(.horizontal, 16)
                }

                sectionTitle("通知与存储")

                OCSectionCard {
                    Button {
                        handleNotificationTap()
                    } label: {
                        settingsRow(title: "新消息通知", value: notificationStatusText)
                    }
                    .buttonStyle(.plain)

                    OCRowDivider(leading: 16)

                    Button {
                        showClearConfirm = true
                    } label: {
                        settingsRow(title: "清除缓存", value: Format.fileSize(cacheSize))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                sectionTitle("账号与安全")

                OCSectionCard {
                    Button {
                        showDeleteAccount = true
                    } label: {
                        settingsRow(title: "注销账号", value: "")
                    }
                    .buttonStyle(.plain)

                    OCRowDivider(leading: 16)

                    Button {
                        showLogoutConfirm = true
                    } label: {
                        HStack {
                            Text(loggingOut ? "退出中…" : "退出登录")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(OCTheme.danger)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(loggingOut)
                }
                .padding(.horizontal, 16)

                sectionTitle("协议与隐私")

                OCSectionCard {
                    NavigationLink(destination: UserAgreementView()) {
                        settingsRow(title: "用户协议", value: "")
                    }
                    .buttonStyle(.plain)

                    OCRowDivider(leading: 16)

                    NavigationLink(destination: PrivacyPolicyView()) {
                        settingsRow(title: "隐私政策", value: "")
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                sectionTitle("关于")

                OCSectionCard {
                    NavigationLink(destination: AboutView()) {
                        settingsRow(title: "关于橘子聊", value: AppInfo.shortVersion)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 20)
            }
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("设置")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .navigationDestination(isPresented: $showDeleteAccount) {
            DeleteAccountView()
        }
        .task {
            cacheSize = Int64(URLCache.shared.currentDiskUsage)
            await app.loadPublicConfig()
            await refreshNotificationStatus()
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            Task { await refreshNotificationStatus() }
        }
        .overlay {
            if showNotificationPrompt {
                NotificationPermissionPrompt(
                    onLater: {
                        showNotificationPrompt = false
                    },
                    onEnable: {
                        showNotificationPrompt = false
                        LocalNotifier.shared.requestAuthorization()
                        Task {
                            try? await Task.sleep(nanoseconds: 350_000_000)
                            await refreshNotificationStatus()
                        }
                    }
                )
                .transition(.opacity)
            }
        }
        .alert("退出登录", isPresented: $showLogoutConfirm) {
            Button("退出", role: .destructive) {
                performLogout()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后需要重新登录才能继续聊天。")
        }
        .alert("清除缓存", isPresented: $showClearConfirm) {
            Button("清除", role: .destructive) {
                Endpoints.clearImageCache()
                cacheSize = 0
                app.showToast("缓存已清除")
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除已缓存的图片，聊天记录不会丢失。")
        }
    }

    private var notificationBanner: some View {
        HStack(spacing: 9) {
            Image(systemName: "bell.slash.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(OCTheme.danger)

            Text("通知已关闭，收不到新消息提醒")
                .font(.system(size: 12.5))
                .foregroundColor(OCTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("去开启") {
                LocalNotifier.shared.openSystemSettings()
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(OCTheme.primary)
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    notificationBannerDismissed = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭通知提醒")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(OCTheme.dangerSoftFill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 2)
    }

    private func settingsRow(
        title: String,
        value: String,
        showsChevron: Bool = true
    ) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
            Spacer()
            if !value.isEmpty {
                Text(value)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.55))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .contentShape(Rectangle())
    }

    private func performLogout() {
        guard !loggingOut else { return }
        loggingOut = true
        Task {
            await app.logout(clearLocalData: true)
            loggingOut = false
        }
    }

    private func handleNotificationTap() {
        if notificationStatus == .notDetermined {
            showNotificationPrompt = true
        } else {
            LocalNotifier.shared.openSystemSettings()
        }
    }

    private func refreshNotificationStatus() async {
        notificationStatus = await LocalNotifier.shared.authorizationStatus()
    }
}
