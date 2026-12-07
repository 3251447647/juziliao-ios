import SwiftUI

/// 补充 Android 页面用到、Theme.swift 九档字号与中间档未覆盖的精确取值。
/// 全部来自 Kotlin 源码里的 `fontSize = xx.sp`，页面不再写裸字号。
extension OCFont {
    // MARK: 字重辅助
    // 参数就是 Android 源码里的精确 sp 值（9 / 10 / 10.5 / 11 / 11.5 / 13 / 14.5 / 19 等），
    // 避免页面里出现 `Font.system(size:)` 裸字号。
    static func regular(_ size: CGFloat) -> Font { .system(size: size, weight: .regular) }
    static func medium(_ size: CGFloat) -> Font { .system(size: size, weight: .medium) }
    static func semibold(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
    static func bold(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }

    /// 13sp SemiBold：公告标题等（13sp 常规用 bodyCompact）
    static let bodyCompactSemibold = Font.system(size: 13, weight: .semibold)
    /// 9.5sp Heavy：靓号 / 群靓胶囊文字（Android badgeTextStyle 的 ExtraBold）
    static let badgeCapsule = Font.system(size: 9.5, weight: .heavy)
    /// 9sp SemiBold：群主 / 管理员角标（Android GroupRoleBadge）
    static let roleTag = Font.system(size: 9, weight: .semibold)

    /// 13sp 图标
    static let iconSmall = Font.system(size: 13)
    /// 15sp 图标
    static let iconMedium = Font.system(size: 15)
    /// 17sp 图标
    static let iconRegular = Font.system(size: 17)
    /// 18sp 顶栏图标
    static let iconBar = Font.system(size: 18)
    /// 21sp 选择栏图标
    static let iconLarge = Font.system(size: 21)
    /// 24sp 输入栏图标
    static let iconXLarge = Font.system(size: 24)
}

