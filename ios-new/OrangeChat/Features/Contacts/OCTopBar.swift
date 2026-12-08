import SwiftUI

// MARK: - 统一顶栏（对齐 Android AppTopBar / PageScaffold）

/// Android `AppTopBar`：白底、56 高、底部 0.5 分割线；
/// 返回按钮靠左（44×44，左内边距 2），标题居中（17 SemiBold，左右各留 64），
/// 右侧 actions 行贴右（右内边距 2）。群聊子页面统一用它替换系统导航栏。
struct OCAppTopBar<Actions: View>: View {
    var title: String
    var subtitle: String? = nil
    var titleColor: Color = OCTheme.text
    var onBack: (() -> Void)? = nil
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let onBack {
                    HStack(spacing: 0) {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(OCFont.medium(19))
                                .foregroundColor(OCTheme.text)
                                .frame(width: 44, height: 44)
                                .padding(.leading, 2)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("返回")
                        Spacer(minLength: 0)
                    }
                }

                VStack(spacing: 0) {
                    Text(title)
                        .font(OCFont.semibold(17))
                        .foregroundColor(titleColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .multilineTextAlignment(.center)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 64)

                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        actions()
                    }
                    .padding(.trailing, 2)
                }
            }
            .frame(height: 56)

            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
        .background(OCTheme.card)
    }
}

extension OCAppTopBar where Actions == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        titleColor: Color = OCTheme.text,
        onBack: (() -> Void)? = nil
    ) {
        self.init(title: title, subtitle: subtitle, titleColor: titleColor, onBack: onBack) {
            EmptyView()
        }
    }
}

// MARK: - 右上角「三个点」菜单（对齐 Android MoreVert + DropdownMenu）

/// Android `DropdownMenuItem` 的一项：15sp 文案 + 20 着色图标。
struct OCTopMenuItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    var danger: Bool = false
    let action: () -> Void

    init(
        title: String,
        symbol: String,
        tint: Color = OCTheme.orange,
        danger: Bool = false,
        action: @escaping () -> Void
    ) {
        self.id = title
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.danger = danger
        self.action = action
    }
}

/// Android `IconButton(MoreVert)` + 可选的右侧第二个按钮（群成员设置齿轮）。
struct OCTopMenu<Trailing: View>: View {
    var iconColor: Color = OCTheme.text
    var enabled: Bool = true
    @Binding var isOpen: Bool
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 0) {
            Button {
                isOpen = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(OCFont.regular(20))
                    .foregroundColor(iconColor)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel("更多")

            trailing()
        }
    }
}

extension OCTopMenu where Trailing == EmptyView {
    init(iconColor: Color = OCTheme.text, enabled: Bool = true, isOpen: Binding<Bool>) {
        self.init(iconColor: iconColor, enabled: enabled, isOpen: isOpen) {
            EmptyView()
        }
    }
}

/// Android `DropdownMenu` 展开面板：贴右上角，宽 168、圆角 6、投影，每项 44 高。
/// 挂页面级 `.overlay`，避免被封面 `.clipped()` 裁掉，同时保证空白处点击可关闭。
struct OCTopMenuOverlay: View {
    @Binding var isOpen: Bool
    let items: [OCTopMenuItem]
    var topPadding: CGFloat = 52
    var trailingPadding: CGFloat = 12

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { isOpen = false }

            VStack(spacing: 0) {
                ForEach(items) { item in
                    Button {
                        isOpen = false
                        item.action()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.symbol)
                                .font(OCFont.regular(17))
                                .foregroundColor(item.tint)
                                .frame(width: 20)
                            Text(item.title)
                                .font(OCFont.regular(15))
                                .foregroundColor(item.danger ? OCTheme.danger : OCTheme.text)
                                .lineLimit(1)
                            Spacer(minLength: 18)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(width: 168)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .shadow(color: OCTheme.menuShadow, radius: 10, x: 0, y: 4)
            .padding(.top, topPadding)
            .padding(.trailing, trailingPadding)
        }
    }
}
