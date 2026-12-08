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

/// 颜色令牌：与 Android `ui/theme/Color.kt` 的 LightPalette / DarkPalette 一一对应。
/// 任何取色都必须走这里，页面内不要出现裸色值，才能保证两端一致。
enum OCTheme {
    static func dynamic(light: UInt, dark: UInt) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }

    // MARK: 品牌静态色（不随主题变化，对应 Kotlin 顶层 val）

    static let orange = Color(hex: 0xFF8A1E)
    static let orangeDeep = Color(hex: 0xF26A00)
    static let orangeLight = Color(hex: 0xFFB13D)
    static let orangeEnd = Color(hex: 0xFF7A00)
    static let green = Color(hex: 0x34C759)
    static let goldBrand = Color(hex: 0xD9A21B)
    static let goldRing = Color(hex: 0xF0C24B)
    static let groupPrettyPurple = Color(hex: 0x7C4DFF)
    static let prettyRed = Color(hex: 0xE5484D)

    /// Android 的 VipNameLv1..4 是静态色，深色模式不变。
    static let vipNameLv1 = Color(hex: 0x3E7D2E)
    static let vipNameLv2 = Color(hex: 0x2B5CA8)
    static let vipNameLv3 = Color(hex: 0xC0392B)
    static let vipNameLv4 = Color(hex: 0x8A6A00)

    /// 兼容旧代码 / 其他代理新增的命名（别名，语义与 Android 一一对应）。
    static let white = Color.white
    static let black = Color.black

    // MARK: 兼容别名（旧名 → Android 语义）

    static var primary: Color { orange }
    static var primaryDark: Color { orangeDeep }
    static var primarySoft: Color { orangeSoft }
    static var accent: Color { orangeDeep }

    // MARK: 页面与卡片

    static let background = dynamic(light: 0xF7F7F8, dark: 0x0F0F12)      // bg
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1C1C21)            // card
    static let fieldBackground = dynamic(light: 0xF7F7F8, dark: 0x26262C) // field
    static let surfaceSoft = dynamic(light: 0xF4F4F6, dark: 0x17171B)
    static let separator = dynamic(light: 0xEFEFF2, dark: 0x2C2C33)       // divider
    static let cardBorder = dynamic(light: 0xEFEFF2, dark: 0x2C2C33)

    // MARK: 文字

    static let text = dynamic(light: 0x17171A, dark: 0xF2F2F5)            // textMain
    static let secondaryText = dynamic(light: 0x8C8C92, dark: 0xA0A0AA)   // textSecondary
    static let tertiaryText = dynamic(light: 0xA8A8AE, dark: 0x7C7C86)    // textTertiary
    static let nickname = dynamic(light: 0x3A2618, dark: 0xF2F2F5)

    // MARK: 奶油色系（首页 / 发现 / 个人资料）

    static let cream = dynamic(light: 0xFFF8F0, dark: 0x221A12)           // creamBg
    static let creamDeep = dynamic(light: 0xFFF1E1, dark: 0x2A2118)
    static let creamSurface = dynamic(light: 0xFFFCF7, dark: 0x1C1C21)
    static let creamAlt = dynamic(light: 0xF4ECE2, dark: 0x26262C)
    static let creamBorder = dynamic(light: 0xFFE8CE, dark: 0x3A3026)
    static let creamMuted = dynamic(light: 0x7C6A58, dark: 0xA79C8E)
    static let creamInk = dynamic(light: 0x5A3C1F, dark: 0xF2DFC6)
    static let creamQuote = dynamic(light: 0xF8F6F2, dark: 0x222227)
    static let chipBg = dynamic(light: 0xF4F4F6, dark: 0x232329)

    // MARK: 列表行与提示

    static let orangeSoft = dynamic(light: 0xFFF3E6, dark: 0x2E2418)
    static let pinnedBackground = dynamic(light: 0xFFF9F3, dark: 0x231C14) // pinnedBg
    static let pinnedRow = dynamic(light: 0xF7E7D2, dark: 0x261E15)
    static let pinnedBarFill = dynamic(light: 0xFFF9F3, dark: 0x231C14)
    static let rowVipBg = dynamic(light: 0xFFF8E6, dark: 0x2A2416)
    static let rowPrettyBg = dynamic(light: 0xFFF4F2, dark: 0x2A1C1E)
    static let badgeGoldBg = dynamic(light: 0xFFF4D8, dark: 0x3A2E17)
    static let badgeGoldBorder = dynamic(light: 0xEAC77A, dark: 0x6B5320)
    static let pillBorder = dynamic(light: 0xE3E3E8, dark: 0x3A3A42)

    // MARK: 状态色

    static let danger = dynamic(light: 0xFF3B30, dark: 0xFF6B63)
    static let dangerSoftFill = dynamic(light: 0xFFECEB, dark: 0x3A1D1B)
    static let prettySoft = dynamic(light: 0xFFF0EE, dark: 0x2A1C1E)
    static let success = Color(hex: 0x34C759)
    static let online = Color(hex: 0x34C759)
    static let warning = Color(hex: 0xF5A623)

    // MARK: 浮层

    static let menuOverlay = dynamic(light: 0x322418, dark: 0x2A2A31)
    static let overlay = Color.black.opacity(0.35)
    static let heroBorder = dynamic(light: 0xFFE9D0, dark: 0x33281C)
    static var heroGradient: LinearGradient {
        LinearGradient(
            colors: [
                dynamic(light: 0xFFF3E2, dark: 0x2A2016),
                dynamic(light: 0xFFFBF6, dark: 0x211B14),
                dynamic(light: 0xFFFFFF, dark: 0x1C1C21)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
    static var homeBackground: LinearGradient { heroGradient }

    // MARK: 聊天

    /// 自己气泡：Android 用 BrandGradient（横向 0xFFB13D → 0xFF7A00）。
    static let bubbleMine = LinearGradient(
        colors: [Color(hex: 0xFFB13D), Color(hex: 0xFF7A00)],
        startPoint: .leading,
        endPoint: .trailing
    )
    static let bubbleOther = dynamic(light: 0xFFFFFF, dark: 0x26262C)
    static let bubbleTextMine = Color.white
    static let chatBackground = dynamic(light: 0xF7F7F8, dark: 0x0F0F12)
    static let inputBarFill = dynamic(light: 0xFFFFFF, dark: 0x1C1C21)
    static let quoteFill = dynamic(light: 0xF8F6F2, dark: 0x222227)

    // MARK: 会员 / 靓号

    static let gold = Color(hex: 0xD9A21B)
    static let goldLight = Color(hex: 0xF7D774)
    static let goldDeep = Color(hex: 0xD9A21B)
    static let goldText = dynamic(light: 0x8A6A00, dark: 0xF2D06B)
    static let vipRing = Color(hex: 0xF0C24B)
    static let coin = Color(hex: 0xFFB13D)
    static let pretty = Color(hex: 0xE5484D)
    static let prettySolid = Color(hex: 0xE5484D)
    static let prettyBadgeFill = dynamic(light: 0xFFF0EE, dark: 0x3A1A1C)
    static let prettyBadgeBorder = dynamic(light: 0xF2B8B8, dark: 0x5A2A2E)
    static let groupPretty = Color(hex: 0x7C4DFF)

    // MARK: 骨架屏

    // MARK: 页面专属静态色（对齐 Android 各屏顶部的 private val）

    /// 我的页奶油底：`MeCream`
    static let meCream = dynamic(light: 0xFFF7EC, dark: 0x0F0F12)
    /// 我的页主副文字：`MeSub`
    static let meSub = dynamic(light: 0x8C6A48, dark: 0xA79C8E)
    /// 我的页分割线：`MeHairline`
    static let meHairline = dynamic(light: 0xF1EBE1, dark: 0x2C2C33)
    /// 我的页箭头：`MeChevron`
    static let meChevron = dynamic(light: 0xC2B7A8, dark: 0x7C7C86)
    /// 我的页头像底座：`Color(0xFFFFE8C8)`
    static let meAvatarBase = Color(hex: 0xFFE8C8)
    /// 我的页二维码按钮底 / 描边 / 图标
    static let meQrFill = dynamic(light: 0x8CFFFFFF, dark: 0x22FFFFFF)
    static let meQrBorder = dynamic(light: 0xD9FFFFFF, dark: 0x33FFFFFF)
    static let meQrIcon = dynamic(light: 0x5C3B18, dark: 0xF2F2F5)
    /// 我的页签名文字与手绘下划线
    static let meSignatureInk = Color(hex: 0x98683C)
    static let meSignatureLine = Color(hex: 0xB97A3C)
    /// 我的页会员卡暗金渐变（比 VipCardGradient 略亮）
    static let meVipCardColors = [Color(hex: 0x2C2115), Color(hex: 0x3C2B15), Color(hex: 0x1F1912)]
    static let meVipCardGradient = LinearGradient(
        colors: [Color(hex: 0x2C2115), Color(hex: 0x3C2B15), Color(hex: 0x1F1912)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    /// 我的页卡片投影（暖色半透明）
    static let meCardShadow = Color(hex: 0xC89654)
    /// 未开通会员卡渐变
    static let goldOpenCardColors = [Color(hex: 0xFFEDC4), Color(hex: 0xFFD58C), Color(hex: 0xFFC163)]
    static let goldOpenCardGradient = LinearGradient(
        colors: [Color(hex: 0xFFEDC4), Color(hex: 0xFFD58C), Color(hex: 0xFFC163)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    /// 会员卡顶部文字 / 副文字 / 权益文字
    static let vipCardTitle = Color(hex: 0xF6DA9A)
    static let vipCardSub = Color(hex: 0xE7D6B4)
    static let vipCardChipText = Color(hex: 0xF1E3C7)
    static let goldInk = Color(hex: 0x5B3B00)
    static let vipRenewPillColors = [Color(hex: 0xFFE9B2), Color(hex: 0xFFF0BF), Color(hex: 0xDCA027)]
    static let vipRenewPillGradient = LinearGradient(
        colors: [Color(hex: 0xFFE9B2), Color(hex: 0xF0BF4F), Color(hex: 0xDCA027)],
        startPoint: .leading,
        endPoint: .trailing
    )
    static let vipProgressColors = [Color(hex: 0xFFF0BE), Color(hex: 0xF3C65B), Color(hex: 0xD9A21B)]
    static let vipProgressGradient = LinearGradient(
        colors: vipProgressColors,
        startPoint: .leading,
        endPoint: .trailing
    )
    /// 皇冠图标（Android `CrownIcon` Canvas 配色）
    static let crownGradientColors = [Color(hex: 0xFFF2BF), Color(hex: 0xF4C24A), Color(hex: 0xD99A17)]
    static let crownGradient = LinearGradient(
        colors: crownGradientColors,
        startPoint: .top,
        endPoint: .bottom
    )
    static let crownBand = Color(hex: 0xC98A12)
    static let crownGem = Color(hex: 0xFFF6D2)
    static let crownDot = Color(hex: 0xFFF0B8)
    /// 会员卡「立即开通」深色胶囊底
    static let vipPillDark = Color(hex: 0x33240C)
    /// 资产入口四宫格渐变
    static let assetWalletGradient = [Color(hex: 0xFFC46B), Color(hex: 0xF27E0C)]
    static let assetPrettyGradient = [Color(hex: 0xFF9B9B), Color(hex: 0xE5484D)]
    static let assetVipGradient = [Color(hex: 0xF8D780), Color(hex: 0xD9A21B)]
    static let assetFavoriteGradient = [Color(hex: 0xFFA0B5), Color(hex: 0xFF5C74)]

    /// 朋友圈封面渐变：`MomentCoverBrush`
    static let momentCoverGradient = LinearGradient(
        colors: [Color(hex: 0xFFB25C), Color(hex: 0xFF8A1E), Color(hex: 0xF26A00)],
        startPoint: .leading,
        endPoint: .trailing
    )
    /// 朋友圈卡片分割线
    static let momentHairline = dynamic(light: 0xF1EFEB, dark: 0x2C2C33)
    /// 朋友圈评论内分割线
    static let momentCommentHairline = dynamic(light: 0xEDEAE4, dark: 0x2C2C33)
    /// 资料页封面渐变：`ProfileCoverBrush`
    static let profileCoverGradient = LinearGradient(
        colors: [Color(hex: 0xFFC16E), Color(hex: 0xFF8A1E), Color(hex: 0xF26A00)],
        startPoint: .leading,
        endPoint: .trailing
    )
    /// 资料页头像卡描边
    static let profileHeroBorder = dynamic(light: 0xFFE9D2, dark: 0x3A3026)
    /// 单聊聊天信息页资料头渐变：`DirectHeaderBrush`
    static let directHeaderGradient = LinearGradient(
        colors: [dynamic(light: 0xFFF0DC, dark: 0x241C14), dynamic(light: 0xFFF8EF, dark: 0x1C1813)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    /// 单聊聊天信息页资料头描边
    static let directHeaderBorder = dynamic(light: 0xFFE4C8, dark: 0x3A3026)
    /// 在线标识文字 / 靓号商城余额卡描边
    static let onlineText = dynamic(light: 0x2E8B46, dark: 0x5FD37B)
    static let shopCardBorder = dynamic(light: 0xFFE7C8, dark: 0x3A3026)

    // MARK: 媒体查看

    /// 图片查看器顶栏图标：深色主题下用白色，浅色下用卡片白
    static let viewerChrome = Color.white
    /// 媒体查看页整屏底色
    static let viewerCanvas = Color.black
    /// 半透明黑色浮层（保存按钮 / 顶栏 / 播放按钮底）
    static let scrim = Color.black.opacity(0.35)
    static let scrimStrong = Color.black.opacity(0.54)
    static let scrimBar = Color.black.opacity(0.72)
    static let mediaChromeFill = Color.white.opacity(0.16)

    // MARK: Android Color.kt 其余静态色（新文件里的引用才能解析）

    /// AdminPurple 0xFF7A5AF8
    static let adminPurple = Color(hex: 0x7A5AF8)
    /// PrettyLight 0xFFFF8F8A
    static let prettyLight = Color(hex: 0xFF8F8A)
    /// 会话滑动「免打扰」底色
    static let swipeMute = Color(hex: 0x9A9AA2)
    /// 我的气泡内引用块底色
    static let bubbleMineQuoteFill = Color.white.opacity(0.2)
    /// 我的气泡内被 @ 文字
    static let mentionOnMine = Color(hex: 0xD2E6FF)
    /// 被 @ 的对方气泡底色（浅蓝，配合 mentionOnMine 的文字高亮）
    static let mentionBubble = dynamic(light: 0xEAF2FF, dark: 0x1B2740)
    /// 顶部 + 菜单投影
    static let menuShadow = Color.black.opacity(0.22)
    /// 弹窗遮罩（Android Dialog scrim ≈ 35%）
    static let dialogScrim = Color.black.opacity(0.35)

    // MARK: 骨架屏

    static let skeletonStrong = dynamic(light: 0xE6E6EA, dark: 0x26262C)
    static let skeletonWeak = dynamic(light: 0xEDEDF0, dark: 0x1F1F24)

    // MARK: 提示条（奶油底）

    static let toastFill = dynamic(light: 0xFFF8F0, dark: 0x2A2118)
    static let toastBorder = dynamic(light: 0xFFE8CE, dark: 0x4A3A22)
    static let toastText = dynamic(light: 0x5A3C1F, dark: 0xEAD9C2)

    // MARK: 渐变（对齐 Kotlin 的 Brush 定义）

    /// BrandGradient：横向 OrangeLight → OrangeEnd
    static let gradient = LinearGradient(
        colors: [Color(hex: 0xFFB13D), Color(hex: 0xFF7A00)],
        startPoint: .leading,
        endPoint: .trailing
    )
    static let coverGradient = gradient

    /// AvatarGradient：0xFFFFC46B → 0xFFFF8A1E（Kotlin 是静态色，深色不变）
    static let avatarGradientColors: [Color] = [Color(hex: 0xFFC46B), Color(hex: 0xFF8A1E)]
    static var avatarGradient: LinearGradient {
        LinearGradient(colors: avatarGradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// GroupAvatarGradient：0xFFFFB13D → 0xFFF26A00
    static let groupAvatarGradientColors: [Color] = [Color(hex: 0xFFB13D), Color(hex: 0xF26A00)]
    static var groupAvatarGradient: LinearGradient {
        LinearGradient(colors: groupAvatarGradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// VipGradient：横向 GoldLight → Gold
    static let goldGradient = LinearGradient(
        colors: [Color(hex: 0xF7D774), Color(hex: 0xD9A21B)],
        startPoint: .leading,
        endPoint: .trailing
    )

    /// GoldGradient（纵向）：0xFFF9D976 → 0xFFE0A526
    static let goldVerticalGradient = LinearGradient(
        colors: [Color(hex: 0xF9D976), Color(hex: 0xE0A526)],
        startPoint: .top,
        endPoint: .bottom
    )

    /// VipCardGradient：0xFF2B2115 → 0xFF3B2A15 → 0xFF211A12
    static let vipCardGradient = LinearGradient(
        colors: [Color(hex: 0x2B2115), Color(hex: 0x3B2A15), Color(hex: 0x211A12)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let prettyGradient = LinearGradient(
        colors: [Color(hex: 0xFF8F8A), Color(hex: 0xE5484D)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: 昵称配色（对齐 vipNicknameColor）

    static func vipName(_ level: Int) -> Color {
        switch level {
        case 4...: return OCTheme.vipNameLv4
        case 3: return OCTheme.vipNameLv3
        case 2: return OCTheme.vipNameLv2
        case 1: return OCTheme.vipNameLv1
        default: return OCTheme.nickname
        }
    }

    /// 靓号红色优先于会员色，与 Android 一致。
    static func nicknameColor(vipLevel: Int, pretty: Bool, fallback: Color = OCTheme.text) -> Color {
        if pretty { return OCTheme.pretty }
        if vipLevel > 0 { return OCTheme.vipName(vipLevel) }
        return fallback
    }

    // MARK: 尺寸（对齐 AppRadius）

    /// 卡片圆角 16
    static let cardRadius: CGFloat = 16
    /// 弹层圆角 20
    static let sheetRadius: CGFloat = 20
    /// 对话框圆角 24
    static let dialogRadius: CGFloat = 24
    /// 胶囊 50
    static let capsuleRadius: CGFloat = 50
    /// 48–50 列表头像圆角 14
    static let avatarRadius: CGFloat = 14
    /// 40 聊天气泡头像圆角 12
    static let avatarChatRadius: CGFloat = 12
    /// 28 评论头像圆角 8
    static let avatarCommentRadius: CGFloat = 8

    /// 输入框与次要容器
    static let fieldRadius: CGFloat = 14
    /// 气泡
    static let bubbleRadius: CGFloat = 14
}

/// 字号（对齐 AppTypography）
enum OCFont {
    /// 20 Bold
    static let titleLarge = Font.system(size: 20, weight: .bold)
    /// 16 SemiBold
    static let titleMedium = Font.system(size: 16, weight: .semibold)
    /// 14 Medium
    static let titleSmall = Font.system(size: 14, weight: .medium)
    /// 15 / 行高 22
    static let bodyLarge = Font.system(size: 15)
    /// 14 / 行高 20
    static let bodyMedium = Font.system(size: 14)
    /// 12 / 行高 17
    static let bodySmall = Font.system(size: 12)
    /// 14 Medium
    static let labelLarge = Font.system(size: 14, weight: .medium)
    /// 12
    static let labelMedium = Font.system(size: 12)
    /// 10
    static let labelSmall = Font.system(size: 10)

    static func title(_ size: CGFloat = 17) -> Font { .system(size: size, weight: .semibold) }
    static func body(_ size: CGFloat = 15) -> Font { .system(size: size) }
    static func caption(_ size: CGFloat = 12) -> Font { .system(size: size) }
    static let navTitle = Font.system(size: 17, weight: .semibold)

    // MARK: 介于 token 之间的字号（Android 页面内的半像素字号，统一收在这里）

    /// 11 副标题（发现页入口、说明文字）
    static let captionSmall = Font.system(size: 11)
    /// 13 次要正文
    static let bodyCompact = Font.system(size: 13)
    /// 11 Medium 辅助强调
    static let labelCaption = Font.system(size: 11, weight: .medium)
    /// 10 Medium 计数
    static let labelMicro = Font.system(size: 10, weight: .medium)
    /// 12 Medium
    static let bodySmallMedium = Font.system(size: 12, weight: .medium)
    /// 14 SemiBold
    static let titleSmallBold = Font.system(size: 14, weight: .semibold)
    /// 15 Medium
    static let bodyLargeMedium = Font.system(size: 15, weight: .medium)
    /// 15 SemiBold
    static let bodyLargeBold = Font.system(size: 15, weight: .semibold)
    /// 16 Bold
    static let titleMediumBold = Font.system(size: 16, weight: .bold)
    /// 17 Semibold
    static let titleNav = Font.system(size: 17, weight: .semibold)
    /// 18 Semibold
    static let titleLargeCompact = Font.system(size: 18, weight: .semibold)
    /// 字重辅助：页面里需要 Android 的精确 sp（11.5 / 12.5 / 17 等）时用这个，
    /// 避免直接写 `Font.system(size:)` 裸字号。参数就是 Kotlin 源码里的 sp 值。
    static func regular(_ size: CGFloat) -> Font { .system(size: size, weight: .regular) }
    static func medium(_ size: CGFloat) -> Font { .system(size: size, weight: .medium) }
    static func semibold(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
    static func bold(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }
    static func heavy(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy) }
}

/// 图标需求：Android 用 Material 图标名，iOS 用 SF Symbols。这里集中映射，
/// 页面只写语义名，找不到对应图标时退回通用图标，不崩。
enum OCSymbol {
    static func moment(_ name: String) -> String {
        switch name {
        case "photo_library": return "photo.on.rectangle"
        case "card_giftcard": return "gift.fill"
        case "photo_camera": return "camera.fill"
        case "notifications": return "bell"
        case "delete_outline": return "trash"
        case "chat_bubble_outline": return "bubble.right"
        case "favorite": return "heart.fill"
        case "favorite_border": return "heart"
        case "paid": return "yensign.circle.fill"
        case "receipt_long": return "doc.text.fill"
        case "payments": return "creditcard.fill"
        case "account_balance_wallet": return "wallet.bifold.fill"
        case "diamond": return "diamond.fill"
        case "workspace_premium": return "crown.fill"
        case "settings": return "gearshape.fill"
        case "help_outline": return "questionmark.circle"
        case "switch_account": return "arrow.triangle.2.circlepath"
        case "edit": return "square.and.pencil"
        case "shield": return "shield.fill"
        case "dark_mode": return "moon.fill"
        case "qr_code_2": return "qrcode"
        case "people_alt": return "person.2.fill"
        case "stars": return "sparkles"
        case "palette": return "paintpalette.fill"
        case "headset_mic": return "headphones"
        case "logout": return "rectangle.portrait.and.arrow.right"
        case "delete_forever": return "trash.fill"
        case "delete_sweep": return "trash.circle.fill"
        case "notifications_active": return "bell.fill"
        case "info": return "info.circle.fill"
        case "public": return "globe.asia.australia.fill"
        case "search": return "magnifyingglass"
        case "groups": return "person.3.fill"
        case "person": return "person.fill"
        case "close": return "xmark"
        case "add": return "plus"
        case "chevron_right": return "chevron.right"
        case "check": return "checkmark"
        case "block": return "hand.raised.slash"
        case "star": return "star.fill"
        case "mail": return "envelope.fill"
        default: return "circle"
        }
    }
}

/// 行高常量（SwiftUI 用 lineSpacing 表达，等于行高 - 字号）
enum OCLineHeight {
    static let bodyLarge: CGFloat = 22 - 15
    static let bodyMedium: CGFloat = 20 - 14
    static let bodySmall: CGFloat = 17 - 12
}

extension View {
    func ocCardStyle() -> some View {
        self
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    /// 列表卡片：白底 + 指定圆角（对齐 Android 的 Surface(color = CardWhite, shape = RoundedCornerShape(n))）。
    func ocCard(corner: CGFloat = OCTheme.cardRadius) -> some View {
        self
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// 胶囊分段选择器：对齐 Android 主题切换 / 靓号个人群号切换的 3dp 底槽 + 8/12dp 选中块。
enum OCSegmentStyle {
    /// 我的页深色模式：底槽 10，选中块 8，选中橙色
    case theme
    /// 靓号商城目标切换：底槽 14，选中块 12，选中品牌渐变
    case brand
}

/// 行内小字圆角图标块（30dp / 40dp 等），用于设置行与发现页入口。
struct OCIconSquare: View {
    let icon: String
    var tint: Color = OCTheme.primary
    var size: CGFloat = 40
    var corner: CGFloat = 13
    var iconSize: CGFloat = 23
    var fill: Color? = nil

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(fill ?? tint.opacity(0.12))
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundColor(tint)
        }
        .frame(width: size, height: size)
    }
}

/// 未读数字徽章：对齐 Kotlin CountBadge（高 18、水平内边距 5、10sp Medium、99+ 截断）。
struct OCCountBadge: View {
    let count: Int

    var body: some View {
        SwiftUI.Group {
            if count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(OCTheme.card)
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .frame(height: 18)
                    .background(OCTheme.danger)
                    .clipShape(Capsule())
            }
        }
    }
}

/// 红点：对齐 CountBadge(dot = true) 的 8dp 圆点。
struct OCBadgeDot: View {
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(OCTheme.danger)
            .frame(width: size, height: size)
    }
}
