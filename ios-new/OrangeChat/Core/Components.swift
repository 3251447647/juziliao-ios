import SwiftUI
import Foundation
import UIKit
import ImageIO

// MARK: - Logo

struct OCLogo: View {
    var size: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image("Logo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            // 素材自带白色方底：浅色下保持原样，深色下裁掉四角白底。
            .clipShape(
                RoundedRectangle(
                    cornerRadius: colorScheme == .dark ? size * 0.23 : 0,
                    style: .continuous
                )
            )
    }
}

// MARK: - 头像

/// 头像：异步加载 + 首字兜底。加载失败、地址为空、加载中都不显示空白方块。
struct OCAvatar: View {
    let url: String?
    var size: CGFloat = 44
    var corner: CGFloat? = nil
    var name: String = ""
    var isGroup: Bool = false
    var vipLevel: Int = 0
    var pretty: Bool = false

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var resolvedURL: URL? { Endpoints.mediaURL(url) }
    private var radius: CGFloat { corner ?? size / 2 }

    private var cachedImage: UIImage? {
        guard let resolvedURL else { return nil }
        return ImagePipeline.shared.cached(for: resolvedURL, maxPixelSize: size * displayScale)
    }

    var body: some View {
        ZStack {
            if isGroup {
                OCTheme.groupAvatarGradient
            } else {
                OCTheme.avatarGradient
            }
            if let shown = image ?? cachedImage {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFill()
            } else if isGroup {
                Image(systemName: "person.3.fill")
                    .font(.system(size: size * 0.46, weight: .regular))
                    .foregroundColor(.white.opacity(0.92))
            } else {
                Text(NameInitial.avatarText(name))
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if isGroup {
                EmptyView()
            } else if pretty {
                OCNameRing(color: OCTheme.pretty)
                    .frame(width: size, height: size)
                    .allowsHitTesting(false)
            } else if vipLevel > 0 {
                OCNameRing(color: OCTheme.vipRing.opacity(0.9))
                    .frame(width: size, height: size)
                    .allowsHitTesting(false)
            }
        }
        .task(id: taskKey) {
            image = nil
            await load()
        }
    }

    private var taskKey: String {
        "\(url ?? "")-\(Int(size))-\(Int(displayScale))"
    }

    private func load() async {
        guard let target = resolvedURL else {
            image = nil
            return
        }
        guard image == nil else { return }
        let loaded = await ImagePipeline.shared.image(for: target, maxPixelSize: size * displayScale)
        guard !Task.isCancelled else { return }
        if reduceMotion {
            image = loaded
        } else {
            withAnimation(.easeOut(duration: 0.18)) {
                image = loaded
            }
        }
    }
}

/// 会员 / 靓号头像描边：细环，不压暗内容。
private struct OCNameRing: View {
    let color: Color

    var body: some View {
        Circle()
            .strokeBorder(color, lineWidth: 1.5)
    }
}

// MARK: - 角标

struct OCBadge: View {
    let count: Int
    var muted: Bool = false

    var body: some View {
        SwiftUI.Group {
            if muted {
                Circle()
                    .fill(OCTheme.danger)
                    .frame(width: 8, height: 8)
            } else if count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(OCTheme.card)
                    .padding(.horizontal, 5)
                    .frame(height: 18)
                    .background(OCTheme.danger)
                    .clipShape(Capsule())
            }
        }
        .accessibilityHidden(count <= 0 && !muted)
    }
}

/// 小圆点（未读 / 有新内容）。
struct OCDot: View {
    var color: Color = OCTheme.danger
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

// MARK: - 空态 / 错误 / 加载

struct OCEmptyState: View {
    var icon: String = "bubble.left.and.bubble.right"
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(OCTheme.primary.opacity(0.1))
                    .frame(width: 88, height: 88)
                Image(systemName: icon)
                    .font(.system(size: 34, weight: .light))
                    .foregroundColor(OCTheme.primary)
            }
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(OCTheme.text)
                .multilineTextAlignment(.center)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                        .padding(.horizontal, 20)
                        .frame(height: 36)
                        .background(OCTheme.primary.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
    }
}

struct OCErrorView: View {
    let message: String
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(OCTheme.primary.opacity(0.1))
                    .frame(width: 88, height: 88)
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 34, weight: .light))
                    .foregroundColor(OCTheme.primary)
            }
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
            if let retry {
                Button(action: retry) {
                    Text("重试")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .frame(height: 36)
                        .background(OCTheme.gradient)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
    }
}

struct OCLoadingView: View {
    var text: String = "加载中…"

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.85)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}

// MARK: - 按钮 / 输入框

struct OCPrimaryButton: View {
    let title: String
    var loading: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                OCTheme.gradient
                if loading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    Text(title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .clipShape(Capsule())
            .opacity(enabled ? 1 : 0.45)
        }
        .buttonStyle(OCPressButtonStyle())
        .disabled(!enabled || loading)
    }
}

/// 次要按钮：白底、橙字（危险操作红字），高度 44、圆角 22（对齐 Android SecondaryButton）。
struct OCSecondaryButton: View {
    let title: String
    var color: Color = OCTheme.orange
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(enabled ? color : OCTheme.secondaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.horizontal, 18)
        }
        .buttonStyle(OCPressButtonStyle())
        .disabled(!enabled)
    }
}

struct OCPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct OCInputField: View {
    let placeholder: String
    @Binding var text: String
    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType? = nil
    var submitLabel: SubmitLabel = .next
    var onSubmit: (() -> Void)? = nil
    /// 输入框底色：Android AppTextField 默认 CardWhite（白底 + 1px Divider 描边 + 圆角 14）。
    var fieldFill: Color = OCTheme.card

    @State private var revealed = false

    var body: some View {
        HStack(spacing: 8) {
            SwiftUI.Group {
                if secure && !revealed {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .font(.system(size: 15))
            .foregroundColor(OCTheme.text)
            .keyboardType(keyboard)
            .textContentType(contentType)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .submitLabel(submitLabel)
            .onSubmit { onSubmit?() }

            if secure {
                Button {
                    revealed.toggle()
                } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye")
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealed ? "隐藏密码" : "显示密码")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(fieldFill)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous)
                .stroke(OCTheme.separator, lineWidth: 1)
        )
    }
}

// MARK: - 列表行

/// 通用设置行：图标 + 标题 + 可选副标题 + 尾部内容 + 箭头。
struct OCSettingRow<Trailing: View>: View {
    var icon: String? = nil
    var iconColor: Color = OCTheme.primary
    let title: String
    var subtitle: String? = nil
    var showsChevron: Bool = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(iconColor)
                    .frame(width: 28, height: 28)
                    .background(iconColor.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing()
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

extension OCSettingRow where Trailing == EmptyView {
    init(
        icon: String? = nil,
        iconColor: Color = OCTheme.primary,
        title: String,
        subtitle: String? = nil,
        showsChevron: Bool = false
    ) {
        self.init(icon: icon, iconColor: iconColor, title: title, subtitle: subtitle, showsChevron: showsChevron) {
            EmptyView()
        }
    }
}

// MARK: - 提示

/// 顶部浮出的轻提示（奶油底色，替代系统黑底 toast）。
struct OCToastBanner: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(OCTheme.primaryDark)
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.toastText)
                .multilineTextAlignment(.center)
                .lineLimit(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(OCTheme.toastFill)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(OCTheme.toastBorder, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 4)
        .padding(.horizontal, 28)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }
}

/// 顶部 toast 容器：自动在 2.4 秒后淡出。
struct OCToastHost: ViewModifier {
    let text: String?
    let onDismiss: () -> Void
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let text, !text.isEmpty, visible {
                    OCToastBanner(text: text)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: visible)
            .task(id: text) {
                guard let text, !text.isEmpty else {
                    visible = false
                    return
                }
                visible = true
                try? await Task.sleep(nanoseconds: 2_400_000_000)
                guard !Task.isCancelled else { return }
                visible = false
                onDismiss()
            }
    }
}

extension View {
    func ocToast(_ text: String?, onDismiss: @escaping () -> Void = {}) -> some View {
        modifier(OCToastHost(text: text, onDismiss: onDismiss))
    }
}

// MARK: - 其他小组件

struct OCSectionCard<Content: View>: View {
    private let content: Content
    private let corner: CGFloat

    init(corner: CGFloat = OCTheme.cardRadius, @ViewBuilder content: () -> Content) {
        self.corner = corner
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct OCDivider: View {
    var inset: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.leading, inset)
    }
}

/// 会员 / 靓号文字徽章（统一走 9sp 粗体胶囊，配色由调用方给）。
struct OCTag: View {
    let text: String
    var colors: [Color] = [Color(hex: 0xF9D976), Color(hex: 0xE0A526)]
    var textColor: Color = .white

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(textColor)
            .padding(.horizontal, 5)
            .frame(height: 14)
            .background(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
            .clipShape(Capsule())
    }
}

extension View {
    func ocNameStyle(vipLevel: Int, pretty: Bool, fallback: Color = OCTheme.text) -> some View {
        foregroundColor(OCTheme.nicknameColor(vipLevel: vipLevel, pretty: pretty, fallback: fallback))
    }
}

// MARK: - 图片加载

/// 图片内存缓存 + 下采样：列表滚动时先读缓存命中，避免头像/图片空白一瞬。
/// 只做内存缓存，不做磁盘缓存，避免和 URLCache 重复占用。
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        cache.countLimit = 360
        cache.totalCostLimit = 80 * 1024 * 1024
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    func cached(for url: URL?, maxPixelSize: CGFloat = 0) -> UIImage? {
        guard let url else { return nil }
        return cache.object(forKey: Self.key(url, maxPixelSize) as NSString)
    }

    func image(for url: URL?, maxPixelSize: CGFloat = 0) async -> UIImage? {
        guard let url else { return nil }
        let key = Self.key(url, maxPixelSize)
        if let hit = cache.object(forKey: key as NSString) { return hit }
        guard let loaded = await download(url: url, maxPixelSize: maxPixelSize) else { return nil }
        cache.setObject(loaded, forKey: key as NSString, cost: Self.cost(loaded))
        return loaded
    }

    func clear() {
        cache.removeAllObjects()
    }

    private func download(url: URL, maxPixelSize: CGFloat) async -> UIImage? {
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        do {
            let result = try await session.data(for: request)
            let data = result.0
            let response = result.1
            if let http = response as? HTTPURLResponse {
                guard (200..<300).contains(http.statusCode) else { return nil }
                if let mime = http.mimeType, !mime.lowercased().hasPrefix("image/") { return nil }
            }
            guard !data.isEmpty else { return nil }
            if maxPixelSize > 0 {
                return Self.downsample(data: data, maxPixelSize: maxPixelSize)
            }
            return UIImage(data: data)
        } catch {
            return nil
        }
    }

    private static func key(_ url: URL, _ maxPixelSize: CGFloat) -> String {
        "\(url.absoluteString)#\(Int(max(0, maxPixelSize).rounded()))"
    }

    private static func cost(_ image: UIImage) -> Int {
        let (width, height) = image.cgImage.map { ($0.width, $0.height) } ?? (Int(image.size.width), Int(image.size.height))
        return max(1, width * height * 4)
    }

    private static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return UIImage(data: data)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(max(1, maxPixelSize.rounded()))
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: thumbnail)
    }
}
