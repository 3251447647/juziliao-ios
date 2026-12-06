import SwiftUI
import Foundation

@MainActor
struct AboutView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL

    private var websiteURL: URL? {
        URL(string: "https://juziliao.cn")
    }

    private var serverVersion: String {
        (app.publicConfig?.version ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var versionUnavailable: Bool {
        serverVersion.isEmpty
    }

    private var updateAvailable: Bool {
        !versionUnavailable && AppInfo.isNewerVersion(serverVersion)
    }

    private var downloadURL: URL? {
        let value = (app.publicConfig?.downloadUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty, let url = URL(string: value) {
            return url
        }
        return websiteURL
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    OCLogo(size: 96)
                        .padding(.top, 28)
                    Text("橘子聊")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(OCTheme.text)
                    Text("版本 \(AppInfo.versionLine)")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }

                versionCard
                    .padding(.horizontal, 16)

                OCSectionCard {
                    if let websiteURL {
                        Link(destination: websiteURL) {
                            row(title: "官网", value: "juziliao.cn")
                        }
                    }
                    OCRowDivider(leading: 16)

                    NavigationLink(destination: UserAgreementView()) {
                        row(title: "用户协议", value: "")
                    }
                    .buttonStyle(.plain)

                    OCRowDivider(leading: 16)

                    NavigationLink(destination: PrivacyPolicyView()) {
                        row(title: "隐私政策", value: "")
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 30)

                Text("© 2026 橘子聊")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    .padding(.top, 20)
                    .padding(.bottom, 30)
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("关于橘子聊")
        .ocHidesTabBar()
        .task {
            await app.loadPublicConfig()
        }
    }

    private var versionCard: some View {
        let icon = versionUnavailable
            ? "questionmark.circle.fill"
            : (updateAvailable ? "arrow.down.circle.fill" : "checkmark.circle.fill")
        let tint = versionUnavailable
            ? OCTheme.secondaryText
            : (updateAvailable ? OCTheme.primary : OCTheme.gold)
        let title = versionUnavailable
            ? "无法获取版本信息"
            : (updateAvailable ? "发现新版本 \(serverVersion)" : "已是最新版本")
        return OCSectionCard {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(tint)
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                }

                Text("当前版本 \(AppInfo.shortVersion) · 服务器版本 \(serverVersion.isEmpty ? "未知" : serverVersion)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)

                if updateAvailable {
                    Button {
                        if let url = downloadURL {
                            openURL(url)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down.circle")
                                .font(.system(size: 13, weight: .semibold))
                            Text("去下载")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 34)
                        .background(OCTheme.primary)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(OCPressButtonStyle())
                    .padding(.top, 2)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
            Spacer()
            if !value.isEmpty {
                Text(value)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .contentShape(Rectangle())
    }
}
