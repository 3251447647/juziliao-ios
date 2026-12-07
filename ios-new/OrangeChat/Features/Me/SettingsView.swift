import SwiftUI
import UIKit

/// 设置：注销账号、通知、缓存、关于、协议、退出登录。
/// 对齐 Android `SettingsScreen`：分组卡片圆角 16、行内边距 15/13、图标块 30 圆角 9、
/// 标题 15 + 副标题 11、箭头 17、分割线左边距 54。
struct SettingsView: View {
    @EnvironmentObject private var app: AppState

    @AppStorage("oc.notifyEnabled") private var notifyEnabled = true
    @AppStorage("oc.notifyPreview") private var notifyPreview = true

    @State private var cacheBytes: Int64 = 0
    @State private var showLogoutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var deletePassword = ""
    @State private var deleting = false
    @State private var loggingOut = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                OCSectionCard {
                    SettingsRow(
                        icon: "trash.fill",
                        title: "注销账号",
                        subtitle: "永久删除账号与数据，不可恢复",
                        titleColor: OCTheme.danger
                    ) {
                        deletePassword = ""
                        showDeleteConfirm = true
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)

                SettingsSectionTitle(text: "消息通知")
                OCSectionCard {
                    SettingsRow(
                        icon: "bell.fill",
                        title: "接收新消息通知",
                        subtitle: notifyEnabled ? "系统通知：已开启" : "系统通知：已关闭"
                    ) {
                        notificationsButton = true
                    }
                    SettingsDivider()
                    SettingsRow(
                        icon: "text.bubble.fill",
                        title: "通知显示消息详情",
                        subtitle: "关闭后通知只提示有新消息"
                    ) {
                        notifyPreview.toggle()
                    }
                }
                .padding(.horizontal, 14)

                SettingsSectionTitle(text: "通用")
                OCSectionCard {
                    SettingsRow(
                        icon: "trash.circle.fill",
                        title: "清除缓存",
                        subtitle: "图片缓存 \(Formatters.fileSize(cacheBytes))"
                    ) {
                        showClearConfirm = true
                    }
                }
                .padding(.horizontal, 14)

                SettingsSectionTitle(text: "关于")
                OCSectionCard {
                    SettingsRow(
                        icon: "info.circle.fill",
                        title: "关于橘子聊",
                        subtitle: "版本 v\(AppInfo.shortVersion)、版本更新与下载"
                    ) {
                        showAbout = true
                    }
                    SettingsDivider()
                    SettingsRow(
                        icon: "shield.fill",
                        title: "用户协议",
                        subtitle: "服务条款与用户行为规范"
                    ) {
                        showAgreement = true
                    }
                    SettingsDivider()
                    SettingsRow(
                        icon: "globe.asia.australia.fill",
                        title: "隐私政策",
                        subtitle: "个人信息收集、使用与保护"
                    ) {
                        showPrivacy = true
                    }
                }
                .padding(.horizontal, 14)

                Color.clear.frame(height: 14)

                OCSectionCard {
                    Button {
                        guard !loggingOut else { return }
                        showLogoutConfirm = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 17))
                                .foregroundColor(OCTheme.danger)
                            Text(loggingOut ? "退出中…" : "退出登录")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(OCTheme.danger)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)

                Text("橘子聊 v\(AppInfo.shortVersion)")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
            }
        }
        .background(OCTheme.background)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: refreshCacheSize)
        .confirmationDialog("清除缓存", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清除", role: .destructive) { clearCache() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除已下载的图片缓存，不会删除聊天记录。")
        }
        .confirmationDialog("退出登录", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("退出", role: .destructive) { logout() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后需要重新登录才能继续聊天。")
        }
        .alert("注销账号", isPresented: $showDeleteConfirm) {
            SecureField("请输入登录密码确认", text: $deletePassword)
            Button("取消", role: .cancel) {}
            Button(deleting ? "注销中…" : "确认注销", role: .destructive) { deleteAccount() }
        } message: {
            Text("注销后账号、聊天记录、好友关系与虚拟资产将被永久删除且无法恢复，请确认已备份重要内容。")
        }
        .navigationDestination(isPresented: $showAbout) { AboutView() }
        .overlay {
            if showAgreement {
                LegalTextView(document: .userAgreement) { showAgreement = false }
            }
            if showPrivacy {
                LegalTextView(document: .privacyPolicy) { showPrivacy = false }
            }
        }
        .onChange(of: notificationsButton) { _ in
            guard notificationsButton else { return }
            notificationsButton = false
            openSystemSettings()
        }
    }

    @State private var showClearConfirm = false
    @State private var showAbout = false
    @State private var showAgreement = false
    @State private var showPrivacy = false
    @State private var notificationsButton = false

    // MARK: - 行

    private func refreshCacheSize() {
        cacheBytes = Self.cacheSize()
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func clearCache() {
        URLCache.shared.removeAllCachedResponses()
        ImagePipeline.shared.clear()
        let tmp = FileManager.default.temporaryDirectory
        if let items = try? FileManager.default.contentsOfDirectory(atPath: tmp.path) {
            for name in items where name.hasPrefix("oc-") {
                let url = tmp.appendingPathComponent(name)
                try? FileManager.default.removeItem(at: url)
            }
        }
        refreshCacheSize()
        app.showToast("缓存已清除")
    }

    private func logout() {
        guard !loggingOut else { return }
        loggingOut = true
        Task {
            await app.logout()
            loggingOut = false
        }
    }

    private func deleteAccount() {
        guard !deleting else { return }
        let password = deletePassword
        deleting = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.me,
                    body: ["password": password]
                )
                deleting = false
                await app.logout()
                app.showToast("账号已注销")
            } catch {
                deleting = false
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private static func cacheSize() -> Int64 {
        var total: Int64 = 0
        if let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            total += folderSize(cache)
        }
        total += Int64(URLCache.shared.currentDiskUsage)
        return total
    }

    private static func folderSize(_ url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            total += Int64(size)
        }
        return total
    }
}

// MARK: - 设置行

/// 设置分组标题：12sp、左边距 4、下边距 6。
struct SettingsSectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 18)
            .padding(.bottom, 6)
            .padding(.top, 14)
    }
}

/// 设置行：30dp 橙色图标块（圆角 9）、15sp 标题、11sp 副标题、17 箭头。
struct SettingsRow: View {
    let icon: String
    let title: String
    var subtitle: String = ""
    var titleColor: Color = OCTheme.text
    var subtitleColor: Color = OCTheme.secondaryText
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: icon)
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15))
                        .foregroundColor(titleColor)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(subtitleColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 17)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 设置分组内分割线：左边距 54。
struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.leading, 54)
    }
}
