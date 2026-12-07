import SwiftUI

/// 设置：通知、清缓存、关于、退出登录、注销账号。
struct SettingsView: View {
    @EnvironmentObject private var app: AppState

    @AppStorage("oc.notifyEnabled") private var notifyEnabled = true
    @AppStorage("oc.notifyPreview") private var notifyPreview = true

    @State private var cacheBytes: Int64 = 0
    @State private var showLogoutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var deletePassword = ""
    @State private var deleting = false

    var body: some View {
        List {
            Section {
                Toggle(isOn: $notifyEnabled) {
                    notificationLabel(icon: "bell.badge.fill", title: "接收新消息通知")
                }
                .tint(OCTheme.primary)
                Toggle(isOn: $notifyPreview) {
                    notificationLabel(icon: "text.bubble.fill", title: "通知显示消息详情")
                }
                .tint(OCTheme.primary)
            } header: {
                Text("通知")
            } footer: {
                Text("关闭后仍可正常接收消息，只是不再弹出系统通知。")
            }

            Section("通用") {
                Button {
                    clearCache()
                } label: {
                    OCSettingRow(icon: "trash.fill", iconColor: OCTheme.warning, title: "清理缓存", showsChevron: false) {
                        Text(Formatters.fileSize(cacheBytes))
                            .font(.system(size: 13))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .listRowBackground(OCTheme.card)
                NavigationLink {
                    MyQRCodeView()
                } label: {
                    OCSettingRow(icon: "qrcode", title: "我的二维码")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(OCTheme.card)
            }

            Section("关于") {
                OCSettingRow(icon: "info.circle.fill", iconColor: OCTheme.secondaryText, title: "当前版本", showsChevron: false) {
                    Text(AppInfo.versionLine)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(OCTheme.card)
                NavigationLink {
                    AboutView()
                } label: {
                    OCSettingRow(icon: "doc.text.fill", iconColor: OCTheme.secondaryText, title: "关于橘子聊")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(OCTheme.card)
            }

            Section {
                Button(role: .destructive) {
                    showLogoutConfirm = true
                } label: {
                    HStack {
                        Spacer()
                        Text("退出登录")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(OCTheme.danger)
                        Spacer()
                    }
                    .frame(height: 46)
                }
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    deletePassword = ""
                    showDeleteConfirm = true
                } label: {
                    HStack {
                        Spacer()
                        Text("注销账号")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.tertiaryText)
                        Spacer()
                    }
                    .frame(height: 40)
                }
                .buttonStyle(.plain)
            } footer: {
                Text("注销后账号与数据将无法恢复，请谨慎操作。")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: refreshCacheSize)
        .confirmationDialog("确定退出当前账号？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                Task { await app.logout() }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("注销账号", isPresented: $showDeleteConfirm) {
            SecureField("登录密码", text: $deletePassword)
            Button("取消", role: .cancel) {}
            Button("确认注销", role: .destructive) { deleteAccount() }
        } message: {
            Text("注销后账号、好友关系与聊天记录将被删除且不可恢复，请输入登录密码确认。")
        }
    }

    private func notificationLabel(icon: String, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.primary)
                .frame(width: 24)
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
        }
    }

    private func refreshCacheSize() {
        cacheBytes = Self.cacheSize()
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
        app.showToast("缓存已清理")
    }

    private func deleteAccount() {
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