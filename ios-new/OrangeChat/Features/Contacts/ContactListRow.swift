import SwiftUI

/// 通讯录 / 发现 / 我的 共用的列表行：方形图标 + 标题 + 副标题 + 尾部 + 箭头。
/// 尺寸对齐 Android：图标块 40dp（圆角 13）、标题 16 SemiBold、副标题 11、箭头 18。
struct OCIconRow<Trailing: View>: View {
    var icon: String
    var tint: Color = OCTheme.primary
    let title: String
    var subtitle: String? = nil
    var showsChevron: Bool = true
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 11) {
            OCIconSquare(icon: icon, tint: tint, size: 40, corner: 13, iconSize: 23, fill: OCTheme.orangeSoft)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            trailing()
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 18)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

extension OCIconRow where Trailing == EmptyView {
    init(
        icon: String,
        tint: Color = OCTheme.primary,
        title: String,
        subtitle: String? = nil,
        showsChevron: Bool = true
    ) {
        self.init(icon: icon, tint: tint, title: title, subtitle: subtitle, showsChevron: showsChevron) {
            EmptyView()
        }
    }
}

// MARK: - 发现页入口行

/// 发现页入口行：40dp 圆角 13 图标块 + 16 SemiBold 标题 + 11 副标题 + 18 箭头。
/// 对齐 Kotlin `DiscoverRow`，通讯录 / 我的页同款结构。
struct OCFeatureRow<Trailing: View>: View {
    var icon: String
    var tint: Color = OCTheme.primary
    var title: String
    var subtitle: String? = nil
    var titleWeight: Font.Weight = .semibold
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 11) {
            OCIconSquare(icon: icon, tint: tint, size: 40, corner: 13, iconSize: 23, fill: OCTheme.orangeSoft)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: titleWeight))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            trailing()
            Image(systemName: "chevron.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 18)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .toolbar(.hidden, for: .tabBar)
    }
}

extension OCFeatureRow where Trailing == EmptyView {
    init(
        icon: String,
        tint: Color = OCTheme.primary,
        title: String,
        subtitle: String? = nil,
        titleWeight: Font.Weight = .semibold
    ) {
        self.init(icon: icon, tint: tint, title: title, subtitle: subtitle, titleWeight: titleWeight) {
            EmptyView()
        }
    }
}

/// 兼容旧调用（页面历史上用 OCIconTile 绘制图标块）：等同 OCIconSquare，40 圆角 13 橙色底。
struct OCIconTile: View {
    var icon: String
    var tint: Color = OCTheme.primary
    var size: CGFloat = 40

    var body: some View {
        OCIconSquare(icon: icon, tint: tint, size: size, corner: size * 0.325, iconSize: size * 0.575)
        .toolbar(.hidden, for: .tabBar)
    }
}

// MARK: - 通用列表行

/// 好友 / 搜索结果通用行：头像 + 昵称（会员 / 靓号配色）+ 橘子号 + 右侧角标。
struct OCContactRow: View {
    let user: User
    var name: String? = nil
    var showsChevron: Bool = true
    var badge: Int = 0

    var body: some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: user.avatar,
                size: 44,
                name: user.displayName,
                vipLevel: user.effectiveVipLevel,
                pretty: user.isPretty
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(name ?? user.displayName)
                        .font(.system(size: 15, weight: .medium))
                        .ocNameStyle(vipLevel: user.effectiveVipLevel, pretty: user.isPretty)
                        .lineLimit(1)
                    if user.effectiveVipLevel > 0 {
                        OCTag(text: "VIP\(user.effectiveVipLevel)")
                    }
                }
                if !user.orangeNumber.isEmpty {
                    Text("橘子号 \(user.orangeNumber)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            OCCountBadge(count: badge)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .toolbar(.hidden, for: .tabBar)
    }
}

/// 列表分组的小标题。
struct OCListHeader: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundColor(OCTheme.secondaryText)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .toolbar(.hidden, for: .tabBar)
    }
}

/// 页面内的轻量占位提示（信息缺失时使用，不崩）。
struct OCHintText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundColor(OCTheme.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .padding(.horizontal, 24)
        .toolbar(.hidden, for: .tabBar)
    }
}

/// 页面 / 操作失败时的可读文案。
enum OCPageError {
    static func text(of error: Error) -> String {
        if let apiError = error as? APIClientError {
            return apiError.message
        }
        let text = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "操作失败，请稍后重试" : text
    }
}
