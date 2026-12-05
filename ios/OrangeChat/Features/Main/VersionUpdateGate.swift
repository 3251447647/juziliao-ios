import SwiftUI
import Foundation
import UIKit

/// 版本检查挂在主 Tab 外层：任何 Tab、任何子页面都能看到更新提示；
/// 强制更新时遮罩不可关闭，非强制保持原有「稍后再说」行为。
@MainActor
private struct VersionUpdateGate: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var version: AppVersion?
    @State private var showDialog = false
    @State private var dismissed = false
    @State private var openingDownload = false

    private var currentVersionCode: Int {
        Int(AppInfo.buildVersion.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private var availableVersion: AppVersion? {
        guard let version, isAvailable(version) else { return nil }
        return version
    }

    private func isAvailable(_ version: AppVersion) -> Bool {
        if version.versionCode > currentVersionCode { return true }
        if !version.versionName.isEmpty, AppInfo.isNewerVersion(version.versionName) {
            return true
        }
        return false
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if let version = availableVersion, showDialog {
                    VersionUpdateDialog(
                        version: version,
                        openingDownload: openingDownload,
                        onLater: dismissDialog,
                        onUpdate: { startUpdate(version) }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(40)
                }
            }
            .task {
                await loadAppVersion()
            }
            .onChange(of: scenePhase) { phase in
                // 回前台再查一次：审核/运维发布强制更新后不必等下次冷启动。
                guard phase == .active, !showDialog else { return }
                Task { await loadAppVersion() }
            }
    }

    private func loadAppVersion() async {
        guard let latest = try? await APIClient.shared.fetchAppVersion() else { return }
        version = latest
        if isAvailable(latest), !dismissed {
            withAnimation(.easeOut(duration: 0.2)) {
                showDialog = true
            }
        }
    }

    private func dismissDialog() {
        guard !openingDownload else { return }
        guard version?.force != true else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            showDialog = false
            dismissed = true
        }
    }

    /// iOS 不做应用内安装：唤起浏览器下载页，期间按钮显示「正在打开下载页…」。
    private func startUpdate(_ version: AppVersion) {
        guard !openingDownload, openVersionDownload(version) else { return }
        openingDownload = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            openingDownload = false
            if !version.force {
                dismissDialog()
            }
        }
    }

    @discardableResult
    private func openVersionDownload(_ version: AppVersion) -> Bool {
        guard let url = version.resolvedDownloadUrl else {
            AppState.shared.showToast("下载地址无效")
            return false
        }
        UIApplication.shared.open(url)
        return true
    }
}

extension View {
    @MainActor
    func ocVersionUpdateGate() -> some View {
        modifier(VersionUpdateGate())
    }
}

/// 新版本悬浮弹窗：图标 + 版本胶囊 + 可滚动更新说明 + 双按钮；强制更新时不可关闭。
struct VersionUpdateDialog: View {
    let version: AppVersion
    let openingDownload: Bool
    let onLater: () -> Void
    let onUpdate: () -> Void

    private var force: Bool { version.force }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    if !force, !openingDownload { onLater() }
                }

            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(OCTheme.gradient)
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 56, height: 56)

                Text("发现新版本")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(OCTheme.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, 14)

                Text("v\(version.versionName)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(OCTheme.primaryDark)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(OCTheme.primary.opacity(0.12))
                    .clipShape(Capsule())
                    .padding(.top, 8)

                if !version.notes.isEmpty {
                    UpdateNotesScrollView(text: version.notes)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(OCTheme.fieldBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.top, 14)
                }

                HStack(spacing: 10) {
                    if !force {
                        Button(action: onLater) {
                            Text("稍后再说")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(OCTheme.secondaryText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(OCTheme.fieldBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(OCPressButtonStyle())
                        .disabled(openingDownload)
                    }

                    Button(action: onUpdate) {
                        Text(openingDownload ? "正在打开下载页…" : "立即更新")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(OCTheme.primary.opacity(openingDownload ? 0.75 : 1))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(OCPressButtonStyle())
                    .disabled(openingDownload)
                }
                .padding(.top, 18)

                Text("更新不会删除聊天记录")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.75))
                    .padding(.top, 10)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 22)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: Color.black.opacity(0.2), radius: 24, x: 0, y: 10)
            .padding(.horizontal, 32)
        }
    }
}

/// 更新说明最多占 220pt，内容更短时按实际高度收缩，超出后可滚动。
private struct UpdateNotesScrollView: View {
    let text: String

    @State private var contentHeight: CGFloat = 0

    private var visibleHeight: CGFloat { min(max(contentHeight, 44), 220) }

    var body: some View {
        ScrollView(.vertical, showsIndicators: contentHeight > 220) {
            Text(text)
                .font(.system(size: 12.5))
                .foregroundColor(OCTheme.secondaryText)
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: UpdateNotesHeightKey.self,
                            value: proxy.size.height
                        )
                    }
                )
        }
        .frame(height: visibleHeight)
        .onPreferenceChange(UpdateNotesHeightKey.self) { height in
            contentHeight = height
        }
    }
}

private struct UpdateNotesHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
