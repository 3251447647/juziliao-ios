import SwiftUI

// MARK: - 通讯录 / 群聊专用组件
// 尺寸、字号、颜色全部对齐 Android `ui/screens/contacts/*` 与 `ui/components`：
// 中间档字号走 OCFont.regular/medium/semibold/bold（见 Core/ThemeTokens.swift），
// 颜色走 OCTheme.* 语义色，页面内不出现裸字号与裸色值。

/// Android `CountBadge`：高 18、水平 5、10sp Medium、99+ 截断。
struct OCContactBadge: View {
    let count: Int

    var body: some View {
        SwiftUI.Group {
            if count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(OCFont.medium(10))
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

// MARK: - 分割线 / 卡片

/// Android `HorizontalDivider(thickness = 0.5.dp)` + `padding(start = inset)`。
struct OCRowDivider: View {
    var inset: CGFloat = 16
    var trailing: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.leading, inset)
            .padding(.trailing, trailing)
    }
}

/// Android `Surface(shape = RoundedCornerShape(corner))` 白底卡片。
struct OCCardBox<Content: View>: View {
    var corner: CGFloat = OCTheme.cardRadius
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

// MARK: - 搜索入口

/// Android `ContactSearchRow`：高 36、圆角 9、底色 background、13sp。
struct OCContactsSearchRow: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(OCFont.regular(16))
                .foregroundColor(OCTheme.secondaryText)
            Text("搜索")
                .font(OCFont.regular(13))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .background(OCTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

// MARK: - 入口行

/// Android `ContactEntryRow`：34 图标块（圆角 10、橙底、19 图标）+ 15 标题 + 角标 + 17 箭头。
/// 行内顺序：图标块 → 11 间距 → 标题(weight) → 可选角标 → 6 → 箭头；上下 8、左右 14/10。
struct OCContactEntryRow<Trailing: View>: View {
    var icon: String
    var title: String
    var showsChevron: Bool = true
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(OCTheme.orangeSoft)
                Image(systemName: icon)
                    .font(OCFont.regular(19))
                    .foregroundColor(OCTheme.orange)
            }
            .frame(width: 34, height: 34)

            Text(title)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)

            Spacer(minLength: 8)
            trailing()
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(17))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.leading, 6)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .contentShape(Rectangle())
    }
}

extension OCContactEntryRow where Trailing == EmptyView {
    init(icon: String, title: String, showsChevron: Bool = true) {
        self.init(icon: icon, title: title, showsChevron: showsChevron) {
            EmptyView()
        }
    }
}

// MARK: - 顶栏标题（Android PageScaffold title + subtitle）

/// Android `AppTopBar`：17 SemiBold 标题 + 下方 11 辅助色副标题，居中两行。
struct OCNavTitle: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(OCFont.semibold(17))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 字母头 / 索引

/// Android `ContactLetterHeader`：底色 background，11 Medium 辅助色。
struct OCLetterHeader: View {
    let letter: String

    var body: some View {
        HStack {
            Text(letter)
                .font(OCFont.medium(11))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(OCTheme.background)
    }
}

/// Android `LetterIndex`：9sp，有联系人时橙色，否则辅助色 35%。
struct OCLetterIndexBar: View {
    let letters: [String]
    let enabled: Set<String>
    var onPick: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(letters, id: \.self) { letter in
                Text(letter)
                    .font(OCFont.regular(9))
                    .foregroundColor(
                        enabled.contains(letter)
                            ? OCTheme.orange
                            : OCTheme.secondaryText.opacity(0.35)
                    )
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if enabled.contains(letter) { onPick(letter) }
                    }
            }
        }
    }
}

// MARK: - 好友行

/// Android `FriendRow`：头像 48（圆角 14）+ 12 间距 + 昵称/VIP 角标 + 3 + 在线点与签名；上下 8、左 16 右 18。
/// 分割线左缩 76 由页面负责。
struct OCFriendRow: View {
    let user: User
    var name: String? = nil
    var badge: Int = 0
    var showsChevron: Bool = false
    var background: Color = OCTheme.card

    private var subtitle: String {
        let signature = (user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !signature.isEmpty { return signature }
        return user.online == true ? "在线" : "离线"
    }

    private var premiumTag: String? {
        if user.isPretty { return "靓" }
        if user.effectiveVipLevel > 0 { return "VIP\(user.effectiveVipLevel)" }
        return nil
    }

    var body: some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: user.avatar,
                size: 48,
                corner: OCTheme.avatarRadius,
                name: user.displayName,
                vipLevel: user.effectiveVipLevel,
                pretty: user.isPretty
            )
            // Android: Column { Row(昵称 + 角标); Spacer(3); Row(在线点 + 签名) }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(name ?? user.displayName)
                        .font(OCFont.medium(15))
                        .ocNameStyle(vipLevel: user.effectiveVipLevel, pretty: user.isPretty)
                        .lineLimit(1)
                    if let premiumTag {
                        if user.isPretty {
                            OCPrettyTag()
                        } else {
                            OCTag(text: premiumTag)
                        }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 5) {
                    if user.online == true {
                        Circle()
                            .fill(OCTheme.green)
                            .frame(width: 6, height: 6)
                    }
                    Text(subtitle)
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if badge > 0 {
                OCContactBadge(count: badge)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(17))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(background)
        .contentShape(Rectangle())
    }
}

// MARK: - 群聊行

/// Android `GroupChatRow`：48 头像（圆角 14）+ 15 昵称 + 12 人数 + 未读角标。
struct OCGroupChatRow: View {
    let conversation: Conversation
    var showsChevron: Bool = false
    var background: Color = OCTheme.card

    private var pretty: Bool { conversation.groupHasPretty ?? false }

    private var subtitle: String {
        let count = conversation.memberCount ?? 0
        return count > 0 ? "\(count)人" : "群聊"
    }

    var body: some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: conversation.avatar,
                size: 48,
                corner: OCTheme.avatarRadius,
                name: conversation.displayTitle,
                isGroup: true,
                pretty: pretty
            )
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(conversation.displayTitle)
                        .font(OCFont.medium(15))
                        .foregroundColor(pretty ? OCTheme.groupPretty : OCTheme.text)
                        .lineLimit(1)
                    if pretty {
                        OCGroupPrettyTag()
                    }
                    Spacer(minLength: 0)
                }
                Text(subtitle)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                    .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            if conversation.unread > 0 {
                OCContactBadge(count: conversation.unread)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(17))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(background)
        .contentShape(Rectangle())
    }
}

/// Android `CompactPrettyBadge`：浅红底 + 红字 + 细描边的小写「靓」胶囊。
struct OCPrettyTag: View {
    var body: some View {
        Text("靓")
            .font(OCFont.bold(9))
            .foregroundColor(OCTheme.pretty)
            .padding(.horizontal, 5)
            .frame(height: 14)
            .background(OCTheme.prettySoft)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(OCTheme.prettyBadgeBorder, lineWidth: 0.6))
    }
}

/// Android `GroupPrettyBadge`：「群靓」小胶囊。
struct OCGroupPrettyTag: View {
    var body: some View {
        Text("群靓")
            .font(OCFont.bold(9))
            .foregroundColor(OCTheme.groupPretty)
            .padding(.horizontal, 5)
            .frame(height: 14)
            .background(OCTheme.prettySoft)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(OCTheme.groupPretty.opacity(0.35), lineWidth: 0.6))
    }
}

// MARK: - 通讯录分组行

/// Android `ContactGroupRow`：40 图标块（圆角 12、21 图标）+ 15 Medium 名称 + 12 人数。
struct OCContactGroupRow: View {
    var title: String
    var countText: String
    var icon: String
    var showsChevron: Bool = true
    /// Android `ContactGroupRow` 的 end padding 是 8；带「更多」按钮时由外层承担这段留白。
    var trailing: CGFloat = 8

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(OCTheme.orangeSoft)
                Image(systemName: icon)
                    .font(OCFont.regular(21))
                    .foregroundColor(OCTheme.orange)
            }
            .frame(width: 40, height: 40)

            Text(title)
                .font(OCFont.medium(15))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)

            Spacer(minLength: 8)
            Text(countText)
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(17))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, trailing)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
    }
}

// MARK: - 标题

/// Android `ManageSectionTitle`：12 辅助色，左缩进 4。
struct OCSectionLabel: View {
    let title: String
    var leading: CGFloat = 4
    var top: CGFloat = 14
    var bottom: CGFloat = 6

    var body: some View {
        Text(title)
            .font(OCFont.regular(12))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, leading)
            .padding(.top, top)
            .padding(.bottom, bottom)
    }
}

/// Android `GroupListHeader`：12 辅助色标题 + 右侧橙色「新建」。
struct OCListHeaderRow: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 8)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Image(systemName: "plus")
                            .font(OCFont.regular(14))
                        Text(actionTitle)
                            .font(OCFont.regular(12))
                    }
                    .foregroundColor(OCTheme.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 群管理行 / 开关行

/// Android `ManageRow`：32 图标块（圆角 9、18 图标）+ 15 标题 + 11.5 副标题 + 17 箭头。
struct OCManageRow: View {
    var icon: String
    var title: String
    var subtitle: String? = nil
    var danger: Bool = false
    var enabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(iconFill)
                    Image(systemName: icon)
                        .font(OCFont.regular(18))
                        .foregroundColor(iconColor)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(OCFont.regular(15))
                        .foregroundColor(titleColor)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(OCFont.regular(11.5))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(17))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var iconFill: Color {
        if !enabled { return OCTheme.chipBg }
        return danger ? OCTheme.danger.opacity(0.1) : OCTheme.orangeSoft
    }

    private var iconColor: Color {
        if !enabled { return OCTheme.secondaryText.opacity(0.5) }
        return danger ? OCTheme.danger : OCTheme.orange
    }

    private var titleColor: Color {
        if !enabled { return OCTheme.secondaryText }
        return danger ? OCTheme.danger : OCTheme.text
    }
}

/// Android `ManageSwitchRow`：可选 32 图标块 + 15 标题 + 11.5 副标题 + 橙色开关。
struct OCManageSwitchRow: View {
    var icon: String? = nil
    var title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var enabled: Bool = true
    var onToggle: ((Bool) -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let icon {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: icon)
                        .font(OCFont.regular(18))
                        .foregroundColor(enabled ? OCTheme.orange : OCTheme.secondaryText)
                }
                .frame(width: 32, height: 32)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(OCFont.regular(15))
                    .foregroundColor(enabled ? OCTheme.text : OCTheme.secondaryText)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(OCTheme.orange)
                .disabled(!enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onChange(of: isOn) { value in
            onToggle?(value)
        }
    }
}

// MARK: - 按钮

/// Android `SmallActionButton`：高 30、圆角 15、12sp。
struct OCSmallActionButton: View {
    let title: String
    var filled: Bool = true
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(OCFont.regular(12))
                .foregroundColor(textColor)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var textColor: Color {
        if !filled { return enabled ? OCTheme.orange : OCTheme.secondaryText }
        return OCTheme.card
    }

    @ViewBuilder
    private var background: some View {
        if !filled {
            OCTheme.card
        } else if enabled {
            OCTheme.gradient
        } else {
            OCTheme.separator
        }
    }
}

/// Android `SecondaryButton`：高 44、胶囊、白底、橙字 / 危险红字。
struct OCPlainSecondaryButton: View {
    let title: String
    var danger: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(OCFont.regular(15))
                .foregroundColor(
                    !enabled ? OCTheme.secondaryText : (danger ? OCTheme.danger : OCTheme.orange)
                )
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(OCTheme.card)
                .clipShape(Capsule())
        }
        .buttonStyle(OCPressButtonStyle())
        .disabled(!enabled)
    }
}

/// 状态胶囊（已添加 / 已拒绝 / 等待验证）。
struct OCStatusPill: View {
    let title: String
    var danger: Bool = false

    var body: some View {
        Text(title)
            .font(OCFont.regular(11))
            .foregroundColor(danger ? OCTheme.danger : OCTheme.orange)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(danger ? OCTheme.dangerSoftFill : OCTheme.orangeSoft)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - 空态

/// Android `EmptyState`：96 圆形橙底图标 + 15 标题 + 12 提示 + 橙色按钮。
struct OCContactsEmpty: View {
    var icon: String
    let title: String
    var hint: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(OCTheme.orangeSoft)
                    .frame(width: 96, height: 96)
                Image(systemName: icon)
                    .font(OCFont.regular(42))
                    .foregroundColor(OCTheme.orange)
            }
            Text(title)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
                .multilineTextAlignment(.center)
                .padding(.top, 18)
            if let hint, !hint.isEmpty {
                Text(hint)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
            }
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.card)
                        .padding(.horizontal, 22)
                        .frame(height: 40)
                        .background(OCTheme.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 14)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
    }
}

/// 列表内联空态 + 可导航动作（Android `ContactEmptyHint` 的按钮换成 NavigationLink）。
struct OCEmptyHintLink<Destination: View>: View {
    var icon: String
    let title: String
    let actionTitle: String
    @ViewBuilder var destination: () -> Destination

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(OCFont.regular(34))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
            Text(title)
                .font(OCFont.regular(13))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 8)
            NavigationLink {
                destination()
            } label: {
                Text(actionTitle)
                    .font(OCFont.medium(13))
                    .foregroundColor(OCTheme.orange)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
    }
}

/// 95 圆形空态 + 可导航动作按钮（Android `EmptyState` 的 action 换成 NavigationLink）。
struct OCEmptyStateLink<Destination: View>: View {
    var icon: String
    let title: String
    var hint: String? = nil
    let actionTitle: String
    @ViewBuilder var destination: () -> Destination

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(OCTheme.orangeSoft)
                    .frame(width: 96, height: 96)
                Image(systemName: icon)
                    .font(OCFont.regular(42))
                    .foregroundColor(OCTheme.orange)
            }
            Text(title)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
                .multilineTextAlignment(.center)
                .padding(.top, 18)
            if let hint, !hint.isEmpty {
                Text(hint)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
            }
            NavigationLink {
                destination()
            } label: {
                Text(actionTitle)
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.card)
                    .padding(.horizontal, 22)
                    .frame(height: 40)
                    .background(OCTheme.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 14)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
    }
}

/// Android `ContactEmptyHint`：34 淡图标 + 13 标题 + 13 橙色动作（列表内联，居中）。
struct OCContactEmptyHint: View {
    var icon: String
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon)
                .font(OCFont.regular(34))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
            Text(title)
                .font(OCFont.regular(13))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 8)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(OCFont.medium(13))
                        .foregroundColor(OCTheme.orange)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
    }
}

// MARK: - 弹窗

/// Android `DialogFrame`：圆角 24、creamSurface 底、内边距 20。
struct OCDialogCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(OCTheme.creamSurface)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.dialogRadius, style: .continuous))
        .padding(.horizontal, 40)
    }
}

struct OCDialogActionButton: View {
    let title: String
    var primary: Bool = false
    var danger: Bool = false
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(OCFont.semibold(14))
                .foregroundColor(textColor)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var textColor: Color {
        if !enabled { return OCTheme.secondaryText.opacity(0.45) }
        if primary { return .white }
        return danger ? OCTheme.danger : OCTheme.text
    }

    @ViewBuilder
    private var background: some View {
        if !primary {
            OCTheme.creamAlt
        } else if danger {
            OCTheme.danger
        } else {
            OCTheme.orange
        }
    }
}

/// 通用确认弹窗（对齐 Android ConfirmDialog）。
struct OCConfirmOverlay: View {
    let title: String
    let message: String
    var confirmText: String = "确定"
    var danger: Bool = false
    let onConfirm: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }
            OCDialogCard {
                Text(title)
                    .font(OCFont.bold(18))
                    .foregroundColor(OCTheme.text)
                Text(message)
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.creamMuted)
                    .lineSpacing(7)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    OCDialogActionButton(title: "取消", action: onDismiss)
                    OCDialogActionButton(
                        title: confirmText,
                        primary: true,
                        danger: danger,
                        action: onConfirm
                    )
                }
                .padding(.top, 20)
            }
        }
    }
}

/// 通用输入弹窗（对齐 Android InputDialog）。
struct OCInputOverlay: View {
    let title: String
    let placeholder: String
    var initialValue: String = ""
    var confirmText: String = "确定"
    var maxLength: Int = 200
    var lines: Int = 2
    let onConfirm: (String) -> Void
    let onDismiss: () -> Void

    @State private var text: String

    init(
        title: String,
        placeholder: String,
        initialValue: String = "",
        confirmText: String = "确定",
        maxLength: Int = 200,
        lines: Int = 2,
        onConfirm: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.title = title
        self.placeholder = placeholder
        self.initialValue = initialValue
        self.confirmText = confirmText
        self.maxLength = maxLength
        self.lines = lines
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
        _text = State(initialValue: initialValue)
    }

    var body: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }
            OCDialogCard {
                Text(title)
                    .font(OCFont.bold(18))
                    .foregroundColor(OCTheme.text)
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text)
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.text)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: CGFloat(lines) * 24)
                        .onChange(of: text) { value in
                            if value.count > maxLength {
                                text = String(value.prefix(maxLength))
                            }
                        }
                    if text.isEmpty {
                        Text(placeholder)
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.secondaryText)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(OCTheme.separator, lineWidth: 1)
                )
                .padding(.top, 14)
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    OCDialogActionButton(title: "取消", action: onDismiss)
                    OCDialogActionButton(
                        title: confirmText,
                        primary: true,
                        enabled: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        action: { onConfirm(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    )
                }
                .padding(.top, 18)
            }
        }
    }
}

// MARK: - 群号胶囊

/// Android `GroupNumberBadge`：高 18 胶囊，群靓紫底、群号透明描边。
struct OCGroupNumberBadge: View {
    var prettyId: String? = nil
    var groupNo: String

    private var pretty: Bool {
        !(prettyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var text: String {
        if pretty { return "群靓 \(prettyId ?? "")" }
        return groupNo.isEmpty ? "" : "群号 \(groupNo)"
    }

    private var tint: Color { pretty ? OCTheme.groupPretty : OCTheme.secondaryText }

    var body: some View {
        Text(text)
            .font(OCFont.medium(10))
            .foregroundColor(tint)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(pretty ? OCTheme.groupPretty.opacity(0.1) : Color.clear)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(tint.opacity(0.35), lineWidth: 0.8))
    }
}

// MARK: - 通知列表（群通知 / 系统通知共用）

/// Android `NoticeRow`：38 圆角图标块 + 标题 + 未读圆点 + 时间 + 最多 3 行正文。
/// 群通知页复用同一版式，仅额外显示「处理人」。
struct OCNoticeRow: View {
    let notice: Notice
    var actorName: String = ""
    let onTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: iconName)
                        .font(OCFont.regular(20))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        Text(notice.title.isEmpty ? "通知" : notice.title)
                            .font(notice.isRead ? OCFont.regular(14) : OCFont.semibold(14))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                        if !notice.isRead {
                            Circle()
                                .fill(OCTheme.danger)
                                .frame(width: 6, height: 6)
                                .padding(.leading, 6)
                        }
                        Spacer(minLength: 8)
                        Text(TimeText.list(notice.createdAt))
                            .font(OCFont.regular(10))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                    if !notice.body.isEmpty {
                        Text(notice.body)
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineSpacing(6)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    if !actorName.isEmpty {
                        Text("处理人：\(actorName)")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                            .lineLimit(1)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
    }

    private var iconName: String {
        switch notice.type {
        case "friend_request": return "person.badge.plus"
        case "group_invite": return "person.3.fill"
        case "group_notice": return "megaphone.fill"
        default: return "bell.fill"
        }
    }
}

/// Android `GroupNoticeRow`：左侧 40 圆形头像（优先操作人，其次群头像），
/// 标题优先群名，正文最多 2 行，未读时标题加粗并带圆点。
struct OCGroupNoticeRow: View {
    let notice: Notice
    var groupTitle: String = ""
    var groupAvatar: String = ""

    private var actor: User? {
        guard let actor = notice.actor, actor.id > 0 else { return nil }
        return actor
    }

    private var title: String {
        let group = groupTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !group.isEmpty { return group }
        let own = notice.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return own.isEmpty ? "群聊通知" : own
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let actor {
                OCAvatar(
                    url: actor.avatar,
                    size: 40,
                    corner: 20,
                    name: actor.displayName
                )
            } else if !groupAvatar.isEmpty || !groupTitle.isEmpty {
                OCAvatar(
                    url: groupAvatar,
                    size: 40,
                    corner: 20,
                    name: title,
                    isGroup: true
                )
            } else {
                ZStack {
                    Circle().fill(OCTheme.background)
                    Image(systemName: "person.3.fill")
                        .font(OCFont.regular(19))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .frame(width: 40, height: 40)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(title)
                        .font(notice.isRead ? OCFont.regular(14) : OCFont.semibold(14))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if !notice.isRead {
                        Circle()
                            .fill(OCTheme.danger)
                            .frame(width: 6, height: 6)
                            .padding(.leading, 6)
                    }
                    Spacer(minLength: 8)
                    Text(TimeText.list(notice.createdAt))
                        .font(OCFont.regular(10))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                Text(notice.body)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(5)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 3)
                if let actor, !actor.nickname.isEmpty {
                    Text("处理人：\(actor.nickname)")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                        .lineLimit(1)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

/// Android `JoinRequestCard`：群名 + 人数角标，下面逐条申请人（头像 / 昵称 / 留言 / 拒绝 / 同意）。
struct OCGroupJoinRequestCard: View {
    let groupName: String
    let requests: [GroupJoinRequest]
    var busyRequestId: Int? = nil
    let onApprove: (GroupJoinRequest) -> Void
    let onReject: (GroupJoinRequest) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "person.badge.plus")
                    .font(OCFont.regular(17))
                    .foregroundColor(OCTheme.orange)
                Text(groupName.isEmpty ? "群聊" : groupName)
                    .font(OCFont.semibold(14))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                OCContactBadge(count: requests.count)
            }
            .padding(.bottom, 8)

            ForEach(Array(requests.enumerated()), id: \.element.id) { index, request in
                HStack(spacing: 9) {
                    OCAvatar(
                        url: request.user?.avatar,
                        size: 36,
                        corner: 10,
                        name: request.displayName
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(request.displayName)
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                        Text(request.message.isEmpty ? "申请加入群聊" : request.message)
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    OCSmallActionButton(
                        title: "拒绝",
                        filled: false,
                        enabled: busyRequestId == nil
                    ) {
                        onReject(request)
                    }
                    OCSmallActionButton(
                        title: "同意",
                        enabled: busyRequestId == nil
                    ) {
                        onApprove(request)
                    }
                }
                .padding(.vertical, 5)
                if index != requests.count - 1 {
                    OCRowDivider(inset: 0)
                }
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

/// 群邀请卡片：被邀请人同意 / 拒绝后才入群（服务端 /group-invitations）。
struct OCGroupInvitationCard: View {
    let invitation: GroupInvitation
    var busy: Bool = false
    let onAccept: () -> Void
    let onReject: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            OCAvatar(
                url: invitation.group.avatar,
                size: 40,
                corner: 12,
                name: invitation.group.name,
                isGroup: true
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(invitation.group.name.isEmpty ? "群聊" : invitation.group.name)
                    .font(OCFont.semibold(14))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text("\(invitation.inviter.nickname.isEmpty ? "对方" : invitation.inviter.nickname) 邀请你加入群聊")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            OCSmallActionButton(title: "拒绝", filled: false, enabled: !busy) {
                onReject()
            }
            OCSmallActionButton(title: "同意", enabled: !busy) {
                onAccept()
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

/// 通知页顶部分类筛选胶囊：Android `FilterChip`（选中橙底白字，未选中白底）。
struct OCNoticeFilterChip: View {
    let title: String
    var count: Int = 0
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(title)
                    .font(selected ? OCFont.semibold(12) : OCFont.regular(12))
                    .foregroundColor(selected ? OCTheme.card : OCTheme.text)
                if count > 0 {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(OCFont.regular(10))
                        .foregroundColor(selected ? OCTheme.card.opacity(0.88) : OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(selected ? OCTheme.orange : OCTheme.card)
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
