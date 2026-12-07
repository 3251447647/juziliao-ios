import SwiftUI
import UIKit

extension Color {
    init(hex: UInt, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

extension UIColor {
    convenience init(hex: UInt, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

/// 外观偏好：system 跟随系统，light/dark 强制覆盖。
enum ThemeMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "oc.themeMode"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "自动"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    static func resolve(_ rawValue: String) -> ThemeMode {
        ThemeMode(rawValue: rawValue) ?? .system
    }
}

/// 颜色与尺寸令牌：浅/深色双套，跟随系统外观自动切换。
/// 主色 0xFF8A1E（品牌橙），沿用 3.x 版本的设计稿色值。
enum OCTheme {
    static func dynamic(light: UInt, dark: UInt) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }

    // MARK: 品牌色

    static let primary = Color(hex: 0xFF8A1E)
    static let primaryDark = dynamic(light: 0xF26A00, dark: 0xFF9A3C)
    static let primarySoft = dynamic(light: 0xFFF1E2, dark: 0x2A1E12)
    static let accent = dynamic(light: 0xFF7A00, dark: 0xFFB13D)

    // MARK: 基础色

    static let background = dynamic(light: 0xF7F7F8, dark: 0x0F0F12)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1C1C21)
    static let text = dynamic(light: 0x17171A, dark: 0xF2F2F5)
    static let secondaryText = dynamic(light: 0x8C8C92, dark: 0xA0A0AA)
    static let tertiaryText = dynamic(light: 0xB4B4BA, dark: 0x6E6E78)
    static let separator = dynamic(light: 0xEFEFF2, dark: 0x2C2C33)
    static let cardBorder = dynamic(light: 0xF0EDE8, dark: 0x2C2C33)
    static let fieldBackground = dynamic(light: 0xF2F2F5, dark: 0x26262C)
    static let overlay = Color.black.opacity(0.35)

    // MARK: 状态色

    static let danger = dynamic(light: 0xFF3B30, dark: 0xFF6B63)
    static let dangerSoftFill = dynamic(light: 0xFFF3F1, dark: 0x2A1715)
    static let success = Color(hex: 0x34C759)
    static let online = Color(hex: 0x34C759)
    static let warning = Color(hex: 0xF5A623)

    // MARK: 聊天

    /// 自己发出的气泡：品牌橙渐变；对方气泡：卡片色。
    static let bubbleMine = LinearGradient(
        colors: [Color(hex: 0xFFA33C), Color(hex: 0xFF7A00)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let bubbleOther = dynamic(light: 0xFFFFFF, dark: 0x26262C)
    static let bubbleTextMine = Color.white
    static let chatBackground = dynamic(light: 0xF2F3F5, dark: 0x0F0F12)
    static let inputBarFill = dynamic(light: 0xFFFFFF, dark: 0x1C1C21)
    static let pinnedBarFill = dynamic(light: 0xFFF9F3, dark: 0x1F1B16)
    static let quoteFill = dynamic(light: 0xF8F8FA, dark: 0x26262C)

    // MARK: 首页 / 我的

    static let homeFill = dynamic(light: 0xFFF8F0, dark: 0x0F0F12)
    static let cream = dynamic(light: 0xFFF7EC, dark: 0x221A12)
    static let pinnedBackground = dynamic(light: 0xF7E7D2, dark: 0x33251A)
    static let skeletonStrong = dynamic(light: 0xE6E6EA, dark: 0x26262C)
    static let skeletonWeak = dynamic(light: 0xEDEDF0, dark: 0x1F1F24)

    // MARK: 会员 / 靓号

    static let gold = Color(hex: 0xF5A623)
    static let goldLight = Color(hex: 0xFFD36E)
    static let goldDeep = dynamic(light: 0xC98600, dark: 0xE8B94A)
    static let goldText = dynamic(light: 0xA35A08, dark: 0xFFC069)
    static let vipRing = Color(hex: 0xF0C24B)
    static let coin = Color(hex: 0xFFB13D)
    static let pretty = dynamic(light: 0xE5484D, dark: 0xFF7A7E)
    static let prettySolid = dynamic(light: 0xE5484D, dark: 0xD93A40)
    static let prettyBadgeFill = dynamic(light: 0xFFEEEE, dark: 0x3A1A1C)
    static let prettyBadgeBorder = dynamic(light: 0xF2B8B8, dark: 0x5A2A2E)
    static let groupPretty = dynamic(light: 0x7C4DFF, dark: 0xA98BFF)

    // MARK: 提示

    static let toastFill = dynamic(light: 0xFFF7EA, dark: 0x2A2118)
    static let toastBorder = dynamic(light: 0xFFE1BE, dark: 0x4A3A22)
    static let toastText = dynamic(light: 0x5A3C1F, dark: 0xEAD9C2)

    // MARK: 渐变

    static let gradient = LinearGradient(
        colors: [Color(hex: 0xFFB13D), Color(hex: 0xFF7A00)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let coverGradient = LinearGradient(
        colors: [Color(hex: 0xFFB13D), Color(hex: 0xFF7A00)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let goldGradient = LinearGradient(
        colors: [Color(hex: 0xF3C55C), Color(hex: 0xE0A526)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let prettyGradient = LinearGradient(
        colors: [Color(hex: 0xFF7A7E), Color(hex: 0xE5484D)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let homeBackground = LinearGradient(
        colors: [
            dynamic(light: 0xFFF3E2, dark: 0x1A140D),
            dynamic(light: 0xFFFBF6, dark: 0x0F0F12)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// 会员昵称按等级取色，靓号红色优先。
    static func vipName(_ level: Int) -> Color {
        switch level {
        case 4...: return dynamic(light: 0x8A6A00, dark: 0xF2D06B)
        case 3: return dynamic(light: 0xC0392B, dark: 0xFF8A80)
        case 2: return dynamic(light: 0x2B5CA8, dark: 0x8FB8FF)
        case 1: return dynamic(light: 0x3E7D2E, dark: 0x9BE08A)
        default: return text
        }
    }

    static func nicknameColor(vipLevel: Int, pretty: Bool, fallback: Color = OCTheme.text) -> Color {
        if pretty { return Self.pretty }
        if vipLevel > 0 { return vipName(vipLevel) }
        return fallback
    }

    // MARK: 尺寸

    /// 图标与头像的圆角使用连续曲率，避免小尺寸上出现硬角。
    static let cardRadius: CGFloat = 16
    static let fieldRadius: CGFloat = 14
    static let avatarRadius: CGFloat = 12
    static let bubbleRadius: CGFloat = 14
    static let avatarGradientColors: [Color] = [Color(hex: 0xFFB13D), Color(hex: 0xFF8A1E)]
}

enum OCFont {
    static func title(_ size: CGFloat = 17) -> Font { .system(size: size, weight: .semibold) }
    static func body(_ size: CGFloat = 15) -> Font { .system(size: size) }
    static func caption(_ size: CGFloat = 12) -> Font { .system(size: size) }
    static let navTitle = Font.system(size: 21, weight: .bold)
}

extension View {
    func ocCardStyle() -> some View {
        self
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }
}
