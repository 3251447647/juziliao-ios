import SwiftUI
import Foundation
import UIKit

// MARK: - Logo

struct OCLogo: View {
    var size: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image("Logo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            // 素材自带白色方底：浅色下不裁切保持原样，深色下裁掉四角白底。
            .clipShape(
                RoundedRectangle(
                    cornerRadius: colorScheme == .dark ? size * 0.23 : 0,
                    style: .continuous
                )
            )
    }
}

// MARK: - 头像

/// 全站头像统一原样展示：不再绘制会员金环、靓号红环与光晕。
/// 保留 vipLevel / pretty / glow 参数仅为兼容既有调用方。
struct OCAvatar: View {
    let url: String?
    let size: CGFloat
    var corner: CGFloat? = nil
    var name: String = ""
    var isGroup: Bool = false
    var vipLevel: Int = 0
    var pretty: Bool = false
    var glow: Bool = true

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var resolvedURL: URL? { Endpoints.mediaURL(url) }

    /// 同步内存缓存命中：列表行重建时立即出图，不等异步回调。
    private var cachedImage: UIImage? {
        ImageCache.shared.cached(for: resolvedURL, maxPixelSize: size * displayScale)
    }
    private var radius: CGFloat { corner ?? size / 2 }

    var body: some View {
        ZStack {
            OCTheme.gradient
            if let shown = image ?? cachedImage {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else if isGroup {
                Image(systemName: "person.3.fill")
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundColor(.white)
            } else {
                Text(initial)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onChange(of: resolvedURL) { _ in
            image = nil
        }
        .task(id: "\(url ?? "")-\(Int(size))-\(Int(displayScale))") {
            let loaded = await ImageCache.shared.image(
                for: resolvedURL,
                maxPixelSize: size * displayScale
            )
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

    private var initial: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "橘" }
        return String(first)
    }
}

// MARK: - VIP / 靓号徽章（V1–V9）

struct OCVipBadge: View {
    let level: Int
    var height: CGFloat = 15
    /// 会员徽章默认开启克制动画；性能敏感列表可显式传 false 保持静态。
    var animated: Bool = true
    /// 低强度流光开关；尺寸与布局不受影响。
    var shimmer: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    @State private var sweep = false

    private var breathing: Bool { animated && !reduceMotion }

    private var shimmering: Bool { shimmer && !reduceMotion }

    private var imageName: String {
        switch level {
        case 4...: return "BadgeVIP4"
        case 3: return "BadgeVIP3"
        case 2: return "BadgeVIP2"
        default: return "BadgeVIP1"
        }
    }

    private var glowColor: Color {
        switch level {
        case 4...: return Color(hex: 0xE8B94A)
        case 3: return Color(hex: 0xD94A3A)
        case 2: return Color(hex: 0x4A8BE8)
        default: return Color(hex: 0x63B84A)
        }
    }

    var body: some View {
        Image(imageName)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(height: height)
            .scaleEffect(breathing ? (pulse ? 1.035 : 0.975) : 1)
            .shadow(
                color: glowColor.opacity(breathing ? (pulse ? 0.55 : 0.18) : 0.22),
                radius: breathing ? (pulse ? 7 : 2) : 2
            )
            .overlay {
                if shimmering {
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0),
                            Color.white.opacity(breathing ? 0.75 : 0.45),
                            Color.white.opacity(0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: max(10, height * 1.5))
                    .rotationEffect(.degrees(18))
                    .offset(x: sweep ? height * 2.4 : -height * 2.4)
                    .blendMode(.plusLighter)
                    .mask(
                        Image(imageName)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(height: height)
                    )
                    .allowsHitTesting(false)
                }
            }
            .onAppear {
                guard breathing || shimmering else { return }
                if breathing {
                    withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                }
                if shimmering {
                    withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false)) {
                        sweep = true
                    }
                }
            }
    }
}

/// 胶囊扫光 + 轻微呼吸，2.8s 循环；reduceMotion 时完全静态，尺寸不变。
private struct OCCapsuleShine: View {
    var height: CGFloat
    var animated: Bool
    var intensity: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweep = false

    private var running: Bool { animated && !reduceMotion }

    var body: some View {
        GeometryReader { geo in
            LinearGradient(
                colors: [
                    Color.white.opacity(0),
                    Color.white.opacity(intensity),
                    Color.white.opacity(0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: max(10, geo.size.width * 0.42))
            .offset(x: sweep ? geo.size.width + 6 : -geo.size.width * 0.42 - 6)
            .blendMode(.plusLighter)
        }
        .frame(height: height)
        .mask(Capsule())
        .allowsHitTesting(false)
        .onAppear {
            guard running else { return }
            withAnimation(.linear(duration: 2.8).repeatForever(autoreverses: false)) {
                sweep = true
            }
        }
    }
}

/// 群成员格会员图标：与 Android badge_member_lv1..4 资源一一对应。
struct OCMemberVipBadge: View {
    let level: Int
    var size: CGFloat = 16

    private var imageName: String {
        switch level {
        case 4...: return "BadgeMember4"
        case 3: return "BadgeMember3"
        case 2: return "BadgeMember2"
        default: return "BadgeMember1"
        }
    }

    var body: some View {
        Image(imageName)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("会员徽章")
    }
}

/// 成员格徽章行：会员图标 + 靓号胶囊，固定 16 高并垂直居中。
struct OCMemberBadges: View {
    let vipLevel: Int
    let pretty: Bool
    var height: CGFloat = 16

    var body: some View {
        HStack(spacing: 3) {
            if vipLevel > 0 {
                OCMemberVipBadge(level: vipLevel, size: height)
            }
            if pretty {
                OCPersonalPrettyBadge(number: "", height: height, animated: false)
            }
        }
        .frame(height: height, alignment: .center)
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// 个人靓号徽章：一个胶囊内显示「靓 + 号码」，垂直居中，全站统一高度 18 / 字号 10。
struct OCPersonalPrettyBadge: View {
    let number: String
    var height: CGFloat = 18
    /// 列表可传 false 关闭扫光；开启时仅轻微扫光/呼吸，不改尺寸。
    var animated: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var breathing: Bool { animated && !reduceMotion }

    private var trimmedNumber: String {
        number.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var fontSize: CGFloat { height >= 18 ? 10 : min(10, max(8, height * 0.58)) }

    private var iconSize: CGFloat { height >= 18 ? 14 : min(14, max(8, height - 3)) }

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            if trimmedNumber.isEmpty {
                Text("靓")
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .foregroundColor(OCTheme.pretty)
                    .lineLimit(1)
                    .frame(height: height, alignment: .center)
            } else {
                Image("BadgePretty")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
                Text(trimmedNumber)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .foregroundColor(OCTheme.pretty)
                    .lineLimit(1)
                    .frame(height: height, alignment: .center)
            }
        }
        .padding(.horizontal, 5)
        .frame(height: height, alignment: .center)
        .background(OCTheme.prettyBadgeFill)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(OCTheme.prettyBadgeBorder, lineWidth: 0.7))
        .overlay {
            if animated && !reduceMotion {
                OCCapsuleShine(height: height, animated: animated, intensity: 0.5)
            }
        }
        .scaleEffect(breathing ? (pulse ? 1.03 : 0.99) : 1)
        .onAppear {
            guard breathing else { return }
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(trimmedNumber.isEmpty ? "靓号" : "靓号 \(trimmedNumber)")
    }
}

/// 群靓号徽章：胶囊内只显示「群靓」，不展示群靓号号码。
struct OCGroupPrettyBadge: View {
    var height: CGFloat = 18
    var animated: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var breathing: Bool { animated && !reduceMotion }

    private var fontSize: CGFloat { height >= 18 ? 10 : min(10, max(8, height * 0.58)) }

    var body: some View {
        Text("群靓")
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundColor(OCTheme.pretty)
            .lineLimit(1)
            .frame(height: height, alignment: .center)
            .padding(.horizontal, 6)
            .background(OCTheme.prettyBadgeFill)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(OCTheme.prettyBadgeBorder, lineWidth: 0.7))
            .overlay {
                if animated && !reduceMotion {
                    OCCapsuleShine(height: height, animated: animated, intensity: 0.45)
                }
            }
            .scaleEffect(breathing ? (pulse ? 1.03 : 0.99) : 1)
            .onAppear {
                guard breathing else { return }
                withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("群靓号")
    }
}

/// 旧名称保留，内部统一到个人「靓 + 号码」样式。
struct OCPrettyBadge: View {
    var text: String = ""
    var height: CGFloat = 18

    var body: some View {
        OCPersonalPrettyBadge(number: text, height: height)
    }
}

// MARK: - 群类型徽章

struct OCGroupTypeBadge: View {
    let type: String
    var height: CGFloat = 16

    private var normalized: String {
        let value = type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "super", "supergroup", "super_group": return "super"
        case "supreme", "supremegroup", "supreme_group": return "supreme"
        default: return "normal"
        }
    }

    private var title: String {
        switch normalized {
        case "super": return "超级群"
        case "supreme": return "至尊群"
        default: return "普通群"
        }
    }

    private var fill: Color {
        switch normalized {
        case "super": return OCTheme.dynamic(light: 0x6E5BFF, dark: 0x9E8DFF)
        case "supreme": return OCTheme.goldDeep
        default: return OCTheme.dynamic(light: 0x8C8C92, dark: 0xA0A0AA)
        }
    }

    var body: some View {
        Text(title)
            .font(.system(size: max(9, height * 0.62), weight: .semibold))
            .foregroundColor(fill)
            .padding(.horizontal, max(4, height * 0.32))
            .frame(height: height)
            .background(fill.opacity(0.12))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(fill.opacity(0.25), lineWidth: 0.8))
    }
}

// MARK: - 统一奶油色 toast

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
    }
}

// MARK: - 会员 / 靓号昵称配色

struct OCNameModifier: ViewModifier {
    let vipLevel: Int
    let pretty: Bool
    let fallback: Color

    func body(content: Content) -> some View {
        content.foregroundColor(
            OCTheme.nicknameColor(vipLevel: vipLevel, pretty: pretty, fallback: fallback)
        )
    }
}

extension View {
    func ocNameStyle(
        vipLevel: Int,
        pretty: Bool,
        fallback: Color = OCTheme.text
    ) -> some View {
        modifier(OCNameModifier(vipLevel: vipLevel, pretty: pretty, fallback: fallback))
    }

    /// 群名称：有群靓号时统一使用紫色，未开通时保持原有颜色。
    func ocGroupNameStyle(
        pretty: Bool,
        fallback: Color = OCTheme.text
    ) -> some View {
        foregroundColor(pretty ? OCTheme.groupPretty : fallback)
    }
}

/// 统一的「昵称 + VIP/靓号」行：徽章固定昵称右侧，单行不换行；列表场景传入 animatedBadges = false。
struct OCUserNameLine: View {
    let name: String
    var vipLevel: Int = 0
    var pretty: Bool = false
    var prettyNumber: String? = nil
    var font: Font = .system(size: 15, weight: .medium)
    var fallback: Color = OCTheme.text
    var badgeHeight: CGFloat = 13
    var animatedBadges: Bool = false
    var lineLimit: Int = 1
    var spacing: CGFloat = 2

    private var trimmedName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }

    private var prettyText: String {
        (prettyNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(spacing: spacing) {
            Text(trimmedName)
                .font(font)
                .ocNameStyle(vipLevel: vipLevel, pretty: pretty, fallback: fallback)
                .lineLimit(lineLimit)
                .truncationMode(.tail)
                .minimumScaleFactor(0.82)
                .layoutPriority(2)

            if vipLevel > 0 {
                OCVipBadge(
                    level: vipLevel,
                    height: max(11, badgeHeight),
                    animated: false,
                    shimmer: animatedBadges
                )
                .fixedSize()
                .layoutPriority(1)
            }

            if pretty {
                OCPersonalPrettyBadge(
                    number: prettyText,
                    height: max(13, badgeHeight + 2),
                    animated: animatedBadges
                )
                .fixedSize()
                .layoutPriority(1)
            }
        }
        .lineLimit(lineLimit)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 居中导航标题

struct OCNavTitle: View {
    let title: String
    var subtitle: String? = nil
    var size: CGFloat = 17
    var weight: Font.Weight = .semibold

    var body: some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.system(size: size, weight: weight))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .allowsHitTesting(false)
    }
}

extension View {
    /// inline 模式 + 自定义标题视图，标题始终位于屏幕几何中心，右侧按钮不挤占标题。
    @MainActor
    func ocNavigationTitle(
        _ title: String,
        subtitle: String? = nil,
        size: CGFloat = 17,
        weight: Font.Weight = .semibold
    ) -> some View {
        self
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    OCNavTitle(title: title, subtitle: subtitle, size: size, weight: weight)
                }
            }
    }
}

extension View {
    /// 非四个主 Tab 根页统一隐藏底部 Tab 栏；根页（首页/通讯录/发现/我的）不加。
    @MainActor
    func ocHidesTabBar() -> some View {
        self.toolbar(.hidden, for: .tabBar)
    }
}

// MARK: - 网络图片（保持比例，限制最大尺寸）

struct OCRemoteImage: View {
    let url: URL?
    var maxWidth: CGFloat = 220
    var maxHeight: CGFloat = 260
    var minWidth: CGFloat = 90

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SwiftUI.Group {
            if let image {
                let size = fittedSize(image)
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .transition(.opacity)
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(OCTheme.fieldBackground)
                    .frame(width: max(minWidth, maxWidth * 0.75), height: maxWidth * 0.75)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 24))
                            .foregroundColor(OCTheme.secondaryText)
                    )
            }
        }
        .task(id: "\(url?.absoluteString ?? "")-\(Int(maxWidth))-\(Int(displayScale))") {
            let loaded = await ImageCache.shared.image(
                for: url,
                maxPixelSize: max(maxWidth, maxHeight) * displayScale
            )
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

    private func fittedSize(_ image: UIImage) -> CGSize {
        let width = max(image.size.width, 1)
        let height = max(image.size.height, 1)
        let scale = min(min(maxWidth / width, maxHeight / height), 1)
        return CGSize(
            width: max(minWidth, width * scale),
            height: max(60, height * scale)
        )
    }
}

// MARK: - 方形缩略图（朋友圈九宫格）

struct OCSquareRemoteImage: View {
    let url: URL?
    /// 实际显示边长（pt），用于按显示尺寸下采样；由调用方按格子宽度传入。
    var displaySize: CGFloat = 104

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            OCTheme.fieldBackground
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                Image(systemName: "photo")
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task(id: "\(url?.absoluteString ?? "")-\(Int(displaySize))-\(Int(displayScale))") {
            let loaded = await ImageCache.shared.image(
                for: url,
                maxPixelSize: displaySize * displayScale
            )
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
}

// MARK: - 按钮

/// 全局统一按压态：轻微缩放 + 降透明度，尊重「减弱动态效果」。
struct OCPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        return configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.14),
                value: configuration.isPressed
            )
    }
}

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
                        .font(.system(size: 17, weight: .semibold))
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

struct OCSecondaryButton: View {
    let title: String
    var color: Color = OCTheme.primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(color)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(color.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(OCPressButtonStyle())
    }
}

// MARK: - 输入框

struct OCInputField: View {
    let placeholder: String
    @Binding var text: String
    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType? = nil
    var submitLabel: SubmitLabel = .next
    var onSubmit: (() -> Void)? = nil
    /// 输入框底色，默认与卡片同色；白色卡片内可传入更深的填充色以区分边界。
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
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(fieldFill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OCTheme.separator, lineWidth: 1)
        )
    }
}

// MARK: - 卡片

struct OCSectionCard<Content: View>: View {
    private let content: Content
    private let corner: CGFloat

    init(
        corner: CGFloat = OCTheme.cardRadius,
        @ViewBuilder content: () -> Content
    ) {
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

// MARK: - 最近聊天快捷区（转发 / 分享选择器）

/// 横向滚动的最近聊天：置顶优先，其次按活跃时间倒序。
/// 标题与最后一条消息直接展示，避免用户只能下滑列表找目标。
struct OCRecentChatsSection: View {
    let conversations: [Conversation]
    let currentUserId: Int
    var title: String = "最近聊天"
    var selectedPeerIds: Set<Int> = []
    var busyConversationId: Int? = nil
    var limit: Int = 12
    let onSelect: (Conversation) -> Void

    private var items: [Conversation] {
        let sorted = conversations.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            let left = lhs.updatedAt ?? lhs.lastMessage?.createdAt ?? 0
            let right = rhs.updatedAt ?? rhs.lastMessage?.createdAt ?? 0
            return left > right
        }
        return Array(sorted.prefix(max(1, limit)))
    }

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    HStack(spacing: 3) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8, weight: .semibold))
                        Text("置顶优先")
                            .font(.system(size: 10))
                    }
                    .foregroundColor(OCTheme.secondaryText)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(items) { conversation in
                            Button {
                                onSelect(conversation)
                            } label: {
                                item(conversation)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func item(_ conversation: Conversation) -> some View {
        let parts = Format.conversationPreviewParts(conversation, currentUserId: currentUserId)
        let preview = parts.prefix + parts.body
        let selected = conversation.peerId.map { selectedPeerIds.contains($0) } ?? false
        let busy = busyConversationId == conversation.id
        return VStack(spacing: 5) {
            ZStack {
                OCAvatar(
                    url: conversation.avatar,
                    size: 48,
                    corner: 14,
                    name: conversation.title,
                    isGroup: conversation.isGroup,
                    vipLevel: conversation.effectivePeerVipLevel,
                    pretty: conversation.peerIsPretty
                )
                if busy {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.34))
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.8)
                }
            }
            .frame(width: 48, height: 48)
            .overlay(alignment: .topTrailing) {
                if conversation.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 16, height: 16)
                        .background(OCTheme.primary)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(OCTheme.background, lineWidth: 1.2))
                        .offset(x: 4, y: -4)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundColor(OCTheme.primary)
                        .background(Circle().fill(OCTheme.card))
                        .offset(x: 3, y: 3)
                }
            }

            Text(conversation.title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(
                    conversation.isGroup
                        ? (conversation.groupIsPretty ? OCTheme.groupPretty : OCTheme.text)
                        : OCTheme.nicknameColor(
                            vipLevel: conversation.effectivePeerVipLevel,
                            pretty: conversation.peerIsPretty,
                            fallback: OCTheme.text
                        )
                )
                .lineLimit(1)
                .frame(width: 66)

            Text(preview.isEmpty ? "暂无消息" : preview)
                .font(.system(size: 10))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .frame(width: 66)
        }
        .frame(width: 66)
        .contentShape(Rectangle())
    }
}

struct OCRowDivider: View {
    var leading: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.leading, leading)
    }
}

struct OCMenuRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var color: Color = OCTheme.primary
    var titleColor: Color = OCTheme.text
    var showsChevron: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(color.opacity(0.14))
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(color)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(titleColor)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.55))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: subtitle == nil ? 52 : 62)
        .contentShape(Rectangle())
    }
}

// MARK: - 群升级卡

struct GroupUpgradeCard: View {
    let group: Group
    var upgradeInfo: GroupUpgradeInfo?
    var busy: Bool = false
    let onUpgrade: () -> Void

    private var info: GroupUpgradeInfo? { upgradeInfo ?? group.upgradeInfo }
    private var canUpgrade: Bool { info?.isUpgradable ?? false }
    private var reason: String { info?.reasonText ?? "" }

    var body: some View {
        OCSectionCard(corner: 22) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                    Text("升级群聊")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer()
                    OCGroupTypeBadge(type: group.groupType ?? "normal", height: 17)
                }

                HStack(spacing: 9) {
                    upgradeStat(
                        title: "当前",
                        value: group.groupTypeName,
                        detail: group.memberLimitText
                    )
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                    upgradeStat(
                        title: "升级后",
                        value: info?.targetTypeName ?? "—",
                        detail: info?.targetLimitText ?? "暂无可升级方案"
                    )
                }

                if !canUpgrade {
                    Text(reason.isEmpty ? "当前暂不满足升级条件" : reason)
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if canUpgrade {
                    Button(action: onUpgrade) {
                        HStack(spacing: 6) {
                            if busy {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            }
                            Text(busy ? "升级中…" : "升级群聊")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(OCTheme.gradient)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(OCPressButtonStyle())
                    .disabled(busy)
                }
            }
            .padding(16)
        }
    }

    private func upgradeStat(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundColor(OCTheme.secondaryText)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(.system(size: 10.5))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

// MARK: - 空态 / 加载 / 错误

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
                .font(.system(size: 15))
                .foregroundColor(OCTheme.secondaryText)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .frame(height: 38)
                        .background(OCTheme.gradient)
                        .clipShape(Capsule())
                }
                .buttonStyle(OCPressButtonStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 32)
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
                .font(.system(size: 15))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
            if let retry {
                Button(action: retry) {
                    Text("重试")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .frame(height: 38)
                        .background(OCTheme.gradient)
                        .clipShape(Capsule())
                }
                .buttonStyle(OCPressButtonStyle())
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .padding(.horizontal, 32)
        .onAppear {
            OCHaptics.error()
        }
    }
}

struct OCFieldError: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundColor(OCTheme.danger)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 角标

struct OCBadge: View {
    let count: Int
    var muted: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat = 1
    @State private var opacity: Double = 1

    private var isVisible: Bool { muted || count > 0 }

    var body: some View {
        SwiftUI.Group {
            if muted {
                Circle()
                    .fill(OCTheme.danger)
                    .frame(width: 8, height: 8)
            } else if count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, count > 9 ? 5 : 0)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(OCTheme.danger)
                    .clipShape(Capsule())
            }
        }
        .scaleEffect(scale)
        .opacity(opacity)
        .onAppear {
            guard isVisible, !reduceMotion else { return }
            scale = 0.5
            opacity = 0
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) {
                    scale = 1
                    opacity = 1
                }
            }
        }
        .onChange(of: count) { _ in
            guard isVisible, !reduceMotion else {
                scale = 1
                opacity = 1
                return
            }
            scale = 1.28
            opacity = 0.6
            withAnimation(.spring(response: 0.3, dampingFraction: 0.52)) {
                scale = 1
                opacity = 1
            }
        }
        .onChange(of: muted) { _ in
            guard isVisible, !reduceMotion else { return }
            scale = 0.7
            opacity = 0
            withAnimation(.spring(response: 0.3, dampingFraction: 0.65)) {
                scale = 1
                opacity = 1
            }
        }
    }
}

/// 首屏骨架：6–8 行灰色占位，alpha 在 0.35–0.7 间呼吸；减弱动态效果时保持静态。
struct OCSkeletonList: View {
    var count: Int = 7
    var showsAvatar: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var rowCount: Int { max(6, min(8, count)) }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rowCount, id: \.self) { index in
                HStack(spacing: 12) {
                    if showsAvatar {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(OCTheme.skeletonStrong)
                            .frame(width: 50, height: 50)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(OCTheme.skeletonStrong)
                            .frame(width: titleWidth(index), height: 12)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(OCTheme.skeletonWeak)
                            .frame(width: subtitleWidth(index), height: 10)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .opacity(reduceMotion ? 0.5 : (pulse ? 0.7 : 0.35))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func titleWidth(_ index: Int) -> CGFloat {
        92 + CGFloat((index * 37) % 70)
    }

    private func subtitleWidth(_ index: Int) -> CGFloat {
        150 + CGFloat((index * 53) % 90)
    }
}

struct OCDot: View {
    var color: Color = OCTheme.danger

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
    }
}

// MARK: - 通用页面背景

struct OCBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(OCTheme.background.ignoresSafeArea())
    }
}

extension View {
    func ocBackground() -> some View {
        modifier(OCBackground())
    }
}
