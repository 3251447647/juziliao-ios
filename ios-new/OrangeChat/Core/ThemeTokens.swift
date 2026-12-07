import SwiftUI

/// 补充 Android 页面用到、Theme.swift 九档字号未覆盖的精确取值。
/// 全部来自 Kotlin 源码里的 `fontSize = xx.sp`，页面不再写裸字号。
extension OCFont {
    /// 13sp SemiBold：公告标题等
    static let bodyCompactSemibold = Font.system(size: 13, weight: .semibold)
    /// 9.5sp Heavy：靓号 / 群靓胶囊文字
    static let badgeCapsule = Font.system(size: 9.5, weight: .heavy)
    /// 9sp SemiBold：群主 / 管理员角标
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
