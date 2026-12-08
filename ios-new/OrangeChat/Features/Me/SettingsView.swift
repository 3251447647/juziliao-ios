import SwiftUI
import UIKit

/// 设置：与 Android `SettingsScreen` 的滚动 Column 逐段对齐。
///
/// 顺序：SectionLabel("账号与安全") → 注销账号卡
/// → 14 → SectionLabel("通知与聊天") → 新消息通知 / 清除缓存卡
/// → 14 → SectionLabel("关于") → 关于橘子聊 / 用户协议 / 隐私政策卡
/// → 14 → 退出登录卡 → 14 → 版本号（居中）。
struct SettingsView: View {
    @EnvironmentObject private var app: AppState

    @AppStorage("oc.notifyEnabled") private var notifyEnabled = true

    @State private var cacheBytes: Int64 = 0
    @State private var showLogoutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var deletePassword = ""
    @State private var deleting = false
    @State private var loggingOut = false
    @State private var showClearConfirm = false
    @State private var showAbout = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 14)
                SettingsSectionTitle(text: "账号与安全")
                OCSectionCard(corner: 16) {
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

                Color.clear.frame(height: 14)
                SettingsSectionTitle(text: "通知与聊天")
                OCSectionCard(corner: 16) {
                    SettingsRow(
                        icon: "bell.fill",
                        title: "新消息通知",
                        subtitle: notifyEnabled ? "系统通知：已开启" : "系统通知：已关闭，点击去开启",
                        subtitleColor: notifyEnabled ? OCTheme.secondaryText : OCTheme.danger
                    ) {
                        openSystemSettings()
                    }
                    SettingsDivider()
                    SettingsRow(
                        icon: "trash.circle.fill",
                        title: "清除缓存",
                        subtitle: "图片缓存 \(Formatters.fileSize(cacheBytes))"
                    ) {
                        showClearConfirm = true
                    }
                }
                .padding(.horizontal, 14)

                Color.clear.frame(height: 14)
                SettingsSectionTitle(text: "关于")
                OCSectionCard(corner: 16) {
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

                OCSectionCard(corner: 16) {
                    Button {
                        guard !loggingOut else { return }
                        showLogoutConfirm = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 18))
                                .foregroundColor(OCTheme.danger)
                            Text(loggingOut ? "退出中…" : "退出登录")
                                .font(OCFont.medium(15))
                                .foregroundColor(OCTheme.danger)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)

                Color.clear.frame(height: 14)
                Text("橘子聊 v\(AppInfo.shortVersion)")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 14)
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
            Text("将清除已下载的图片缓存，不会删除聊天记录。确定继续？")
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
        .navigationDestination(isPresented: $showAgreement) { UserAgreementView() }
        .navigationDestination(isPresented: $showPrivacy) { PrivacyPolicyView() }
    }

    @State private var showAgreement = false
    @State private var showPrivacy = false

    // MARK: - 行为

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

// MARK: - 分区标题 / 行 / 分割线

/// SettingsSectionTitle：12sp 副文字色，left 4 / bottom 6（外层再留 14 上间距）。
struct SettingsSectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(OCFont.regular(12))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 18)
            .padding(.bottom, 6)
    }
}

/// SettingsRow：30 橙色图标块（圆角 9）+ 9 + 15 标题 / 11 副标题 + 17 箭头，内边距 15/13。
struct SettingsRow: View {
    let icon: String
    let title: String
    var subtitle: String = ""
    var titleColor: Color = OCTheme.text
    var subtitleColor: Color = OCTheme.secondaryText
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: icon)
                        .font(.system(size: 17))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 30, height: 30)

                Color.clear.frame(width: 9, height: 1)

                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(OCFont.regular(15))
                        .foregroundColor(titleColor)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(OCFont.regular(11))
                            .foregroundColor(subtitleColor)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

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

/// SettingsDivider：左边距 54、0.5 高。
struct SettingsDivider: View {
    var body: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.leading, 54)
    }
}