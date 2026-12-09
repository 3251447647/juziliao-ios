import SwiftUI
import UIKit

/// 本机安装包版本：Info.plist 的 CFBundleShortVersionString / CFBundleVersion。
enum AppBuildInfo {
    static var versionName: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// 与 Android versionCode 同源比较；缺失或非数字时按 0 处理（不会误报新版本）。
    static var versionCode: Int {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
            return 0
        }
        return Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    /// 服务端下发的版本是否比本机新：先比版本名（1.2.3 逐段），再比构建号。
    static func isNewer(latest: AppVersionInfo) -> Bool {
        let remote = latest.versionName.trimmingCharacters(in: .whitespacesAndNewlines)
        let local = versionName
        if !remote.isEmpty, !local.isEmpty {
            let order = compare(remote, local)
            if order != 0 { return order > 0 }
        }
        return latest.versionCode > 0 && latest.versionCode > versionCode
    }

    /// 逐段比较 "4.7.0" 与 "4.6.1"；返回 1 表示 lhs 更新，-1 表示更旧，0 相同。
    private static func compare(_ lhs: String, _ rhs: String) -> Int {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(left.count, right.count)
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b ? 1 : -1 }
        }
        return 0
    }
}

/// 版本检查的进程内状态，对齐 Android `AppUpdateState`。
///
/// - 首启（登录后）只请求一次 `/app/version`，网络失败静默，不打扰用户；
/// - 回到首页时按 10 分钟节流复查，用户装了新版本后不必杀进程；
/// - 「稍后再说」只影响非强制更新，强制更新由 RootView 全屏遮罩接管。
@MainActor
final class AppUpdateCenter: ObservableObject {
    static let shared = AppUpdateCenter()

    /// iOS 不能应用内安装 ipa：引导到安装页手动安装。
    static let installPage = "https://qm.mmdu.top/v/NotP410"

    @Published private(set) var candidate: AppVersionInfo?
    @Published private(set) var dismissed = false

    private var checked = false
    private var checking = false
    private var lastCheckAt: Date?

    private init() {}

    /// 首启检查：整次运行只成功请求一次。
    func checkIfNeeded() async {
        guard !checked else { return }
        await check()
    }

    /// 回首页复查：距离上次检查不足 interval 时直接跳过。
    func refreshIfStale(_ interval: TimeInterval = 600) async {
        if let last = lastCheckAt, Date().timeIntervalSince(last) < interval { return }
        await check()
    }

    func dismiss() {
        dismissed = true
    }

    func openInstallPage() {
        guard let url = URL(string: Self.installPage),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            let latest: AppVersionInfo = try await APIClient.shared.get(Endpoints.Path.appVersion)
            lastCheckAt = Date()
            checked = true
            // 不能用 versionCode 与 Android 对比：服务端只有一个 appVersionCode，
            // iOS 构建号（113）与 Android（~50）量级不同，比大小会永远判为「无需更新」。
            // 改为按版本名（语义化）比较，相同再回退看构建号。
            guard AppBuildInfo.isNewer(latest: latest) else { return }
            if candidate?.versionName == latest.versionName,
               candidate?.versionCode == latest.versionCode { return }
            // 发现新版本（含比上次弹过的更新）时重新弹出，否则用户点过「稍后再说」
            // 后同一进程内再也不会看到更新提醒。
            dismissed = false
            candidate = latest
        } catch {
            // 网络失败静默，节流窗口过后再试。
            lastCheckAt = Date()
        }
    }
}

// MARK: - 弹窗

/// 非强制更新弹窗：样式对齐 Android `UpdateDialog`——点遮罩不关闭，只能「稍后再说」。
struct AppUpdateDialog: View {
    let info: AppVersionInfo
    let onLater: () -> Void
    let onUpdate: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { /* 遮罩吃掉点击，避免误关 */ }

            AppUpdateCard(info: info, force: false, onLater: onLater, onUpdate: onUpdate)
                .padding(.horizontal, 28)
                .frame(maxWidth: 460)
        }
    }
}

/// 强制更新遮罩：全屏拦截，未更新前不可操作其它页面（对齐 Android `ForcedUpdateOverlay`）。
struct ForcedUpdateOverlay: View {
    let info: AppVersionInfo
    let onUpdate: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { /* 强制更新期间拦截所有点击 */ }

            AppUpdateCard(info: info, force: true, onLater: nil, onUpdate: onUpdate)
                .padding(.horizontal, 24)
                .frame(maxWidth: 460)
        }
    }
}

/// Android `UpdateCard`：56 渐变图标 + 标题 + 版本胶囊 + 说明块 +（稍后再说 / 立即更新）+ 脚注。
private struct AppUpdateCard: View {
    let info: AppVersionInfo
    let force: Bool
    let onLater: (() -> Void)?
    let onUpdate: () -> Void

    private var notes: String {
        info.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var title: String {
        force ? "需要更新后才能继续使用" : "发现新版本"
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(OCTheme.gradient)
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: 56, height: 56)

            Text(title)
                .font(OCFont.bold(18))
                .foregroundColor(OCTheme.text)
                .multilineTextAlignment(.center)
                .padding(.top, 14)

            Text("v\(info.versionName)")
                .font(OCFont.semibold(12.5))
                .foregroundColor(OCTheme.orangeDeep)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(OCTheme.orangeSoft.opacity(0.5))
                .clipShape(Capsule())
                .padding(.top, 8)

            if !notes.isEmpty {
                ScrollView {
                    Text(notes)
                        .font(OCFont.regular(12.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineSpacing(7.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(OCTheme.creamSurface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 14)
            }

            actionRow
                .padding(.top, 18)

            Text("更新不会删除聊天记录")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText.opacity(0.75))
                .padding(.top, 10)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// Android：稍后 14 Medium 奶油底，立即更新 14 SemiBold 橙底；权重 1 : 1.2。
    @ViewBuilder
    private var actionRow: some View {
        if force {
            Button(action: onUpdate) {
                Text("立即更新")
                    .font(OCFont.semibold(14))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(OCTheme.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
        } else {
            GeometryReader { geo in
                let laterWidth = max(0, (geo.size.width - 10) / 2.2)
                HStack(spacing: 10) {
                    Button {
                        onLater?()
                    } label: {
                        Text("稍后再说")
                            .font(OCFont.medium(14))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(width: laterWidth, height: 46)
                            .background(OCTheme.creamSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button(action: onUpdate) {
                        Text("立即更新")
                            .font(OCFont.semibold(14))
                            .foregroundColor(.white)
                            .frame(width: laterWidth * 1.2, height: 46)
                            .background(OCTheme.orange)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 46)
        }
    }
}
