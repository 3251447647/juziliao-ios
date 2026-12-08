import SwiftUI

/// 会员等级徽章：Android `VipBadge` 用 `badge_vip_lvN` 原图，仅按高度 17dp 等比缩放。
/// iOS 使用同源素材 BadgeVIP1..4（1200×413 等宽胶囊），高度同样固定 17。
struct OCVipBadge: View {
    let level: Int

    private var assetName: String {
        switch level {
        case 4...: return "BadgeVIP4"
        case 3: return "BadgeVIP3"
        case 2: return "BadgeVIP2"
        default: return "BadgeVIP1"
        }
    }

    var body: some View {
        if level > 0 {
            Image(assetName)
                .resizable()
                .scaledToFit()
                .frame(height: 17)
                .accessibilityLabel("会员 LV\(level)")
        }
    }
}

/// 靓号胶囊：严格对齐 Android `CompactPrettyBadge` + `BadgeCapsule`。
/// 高 18、圆角 50、底色 PrettySoft、0.8dp 描边 PrettyLight@62%、左右内边距 6。
/// 「靓」原图 14dp；号码 9.5sp ExtraBold，最长 72dp。
/// 仿 Android `Box.wrapContentSize()` 的固有尺寸：最外层用固定尺寸乘法表约束，
/// 不被父级 HStack 拉伸或压缩，保证与 Android 完全一致的宽度。
struct OCCompactPrettyBadge: View {
    let number: String
    var showNumber: Bool = true

    private let capsuleHeight: CGFloat = 18
    private let horizontalPadding: CGFloat = 6
    private let iconSize: CGFloat = 14
    private let iconGap: CGFloat = 3
    private let numberMaxWidth: CGFloat = 72

    private var trimmed: String {
        number.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 名称行徽章区限宽需要预估宽度：左右内边距 12 + 靓号图标 14 + 间距 3 + 号码（封顶 72）。
    static func contentWidth(_ number: String) -> CGFloat {
        let trimmed = number.trimmingCharacters(in: .whitespacesAndNewlines)
        let numberWidth = min(72, CGFloat(trimmed.count) * 8)
        return 6 + 14 + 3 + numberWidth + 6
    }

    private var showsIcon: Bool { showNumber }
    private var showsNumber: Bool { showNumber && !trimmed.isEmpty }

    var body: some View {
        HStack(spacing: 0) {
            if showsIcon {
                Image("BadgePretty")
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
                if showsNumber {
                    Color.clear.frame(width: iconGap, height: 1)
                }
            }
            if showsNumber {
                Text(trimmed)
                    .font(OCFont.badgeCapsule)
                    .foregroundColor(OCTheme.pretty)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: numberMaxWidth, alignment: .leading)
            }
            if !showsIcon {
                Text("靓")
                    .font(OCFont.badgeCapsule)
                    .foregroundColor(OCTheme.pretty)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, horizontalPadding)
        .frame(height: capsuleHeight)
        .background(OCTheme.prettySoft)
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke(OCTheme.prettyLight.opacity(0.62), lineWidth: 0.8)
        )
        .fixedSize(horizontal: true, vertical: true)
    }
}

/// 群靓号胶囊：Android `GroupPrettyBadge`，只显示「群靓」。
struct OCGroupPrettyBadge: View {
    /// 名称行徽章区限宽需要预估宽度：左右内边距 12 + 「群靓」9.5 Heavy ≈ 19。
    static let contentWidth: CGFloat = 32

    var body: some View {
        Text("群靓")
            .font(OCFont.badgeCapsule)
            .foregroundColor(OCTheme.pretty)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(OCTheme.prettySoft)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(OCTheme.prettyLight.opacity(0.62), lineWidth: 0.8)
            )
    }
}

/// 群主 / 管理员角标：Android `GroupRoleBadge`。
/// 群主为 Gold 底白字；管理员为 OrangeSoft 底 OrangeDeep 字 + 0.6dp 橙描边，圆角 4。
struct OCGroupRoleBadge: View {
    let label: String

    private var isOwner: Bool { label == "群主" }

    var body: some View {
        Text(label)
            .font(OCFont.roleTag)
            .foregroundColor(isOwner ? .white : OCTheme.orangeDeep)
            .lineLimit(1)
            .padding(.horizontal, 2)
            .padding(.vertical, 0.5)
            .background(isOwner ? OCTheme.gold : OCTheme.orangeSoft)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay {
                if !isOwner {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(OCTheme.orange.opacity(0.55), lineWidth: 0.6)
                }
            }
    }
}
