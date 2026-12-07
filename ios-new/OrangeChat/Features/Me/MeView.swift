import SwiftUI
import UIKit

/// 我的：头像 / 昵称 / 橘子号、会员卡、资产四宫格、账号与资料、更多。
/// 全部尺寸对齐 Android `MeScreen`：奶油底、居中大头像 100、昵称 27 ExtraBold、
/// 会员卡圆角 22、资产入口 48 圆角 15、分组卡片圆角 20 带橙色标题条。
struct MeView: View {
    @EnvironmentObject private var app: AppState

    @AppStorage(ThemeMode.storageKey) private var themeModeRaw = ThemeMode.system.rawValue

    private var me: User? { app.me }
    private var themeMode: ThemeMode { ThemeMode.resolve(themeModeRaw) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                MeHeroView(user: me, onQr: { showQr = true }, onEdit: { showEdit = true })

                MeVipCardView(
                    user: me,
                    levelName: me.map { app.vipName(for: $0.effectiveVipLevel) } ?? "会员",
                    totalDays: 365
                ) { showVip = true }

                Color.clear.frame(height: 6)

                MeSectionCard(title: "资产与商城") {
                    HStack(spacing: 0) {
                        MeAssetShortcut(
                            icon: "wallet.bifold.fill",
                            label: "橘子币钱包",
                            colors: OCTheme.assetWalletGradient
                        ) { showWallet = true }
                        MeAssetShortcut(
                            icon: "diamond.fill",
                            label: "靓号商城",
                            colors: OCTheme.assetPrettyGradient
                        ) { showPrettyShop = true }
                        MeAssetShortcut(
                            icon: "crown.fill",
                            label: "会员商城",
                            colors: OCTheme.assetVipGradient
                        ) { showVip = true }
                        MeAssetShortcut(
                            icon: "heart.fill",
                            label: "我的收藏",
                            colors: OCTheme.assetFavoriteGradient
                        ) { showFavorites = true }
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 2)
                    .padding(.bottom, 14)

                    Color.clear.frame(height: 4)
                }

                MeSectionCard(title: "账号与资料") {
                    MeLinkRow(icon: "square.and.pencil", title: "编辑个人信息") { showEdit = true }
                    MeRowDivider()
                    MeLinkRow(icon: "shield.fill", title: "个人权限与隐私") { showPermissions = true }
                    Color.clear.frame(height: 4)
                }

                MeSectionCard(title: "更多") {
                    MeLinkRow(icon: "questionmark.circle", title: "帮助与反馈") { showHelp = true }
                    MeRowDivider()
                    MeLinkRow(icon: "arrow.triangle.2.circlepath", title: "切换橘子账号") { showAccountSwitch = true }
                    MeRowDivider()
                    MeThemeModeRow(selected: themeMode) { mode in
                        themeModeRaw = mode.rawValue
                    }
                    MeRowDivider()
                    MeLinkRow(icon: "gearshape.fill", title: "其他设置") { showSettings = true }
                    Color.clear.frame(height: 4)
                }

                Color.clear.frame(height: 28)
            }
        }
        .background(OCTheme.meCream)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("我的")
        .refreshable { await app.refreshMe() }
        .task { await app.refreshMe() }
        .navigationDestination(isPresented: navWallet) { WalletView() }
        .navigationDestination(isPresented: navPrettyShop) { PrettyIdShopView() }
        .navigationDestination(isPresented: navVip) { VipShopView() }
        .navigationDestination(isPresented: navFavorites) { FavoritesView() }
        .navigationDestination(isPresented: navEdit) { EditProfileView() }
        .navigationDestination(isPresented: navPermissions) { PermissionsPrivacyView() }
        .navigationDestination(isPresented: navHelp) { HelpFeedbackView() }
        .navigationDestination(isPresented: navSettings) { SettingsView() }
        .navigationDestination(isPresented: navQr) { MyQRCodeView() }
        .overlay {
            if showAccountSwitch {
                NavigationStack {
                    AccountSwitchView()
                        .toolbar {
                            ToolbarItem(placement: .navigationBarLeading) {
                                Button("关闭") { showAccountSwitch = false }
                            }
                        }
                }
            }
        }
    }

    private var navWallet: Binding<Bool> { Binding(get: { showWallet }, set: { showWallet = $0 }) }
    private var navPrettyShop: Binding<Bool> { Binding(get: { showPrettyShop }, set: { showPrettyShop = $0 }) }
    private var navVip: Binding<Bool> { Binding(get: { showVip }, set: { showVip = $0 }) }
    private var navFavorites: Binding<Bool> { Binding(get: { showFavorites }, set: { showFavorites = $0 }) }
    private var navEdit: Binding<Bool> { Binding(get: { showEdit }, set: { showEdit = $0 }) }
    private var navPermissions: Binding<Bool> { Binding(get: { showPermissions }, set: { showPermissions = $0 }) }
    private var navHelp: Binding<Bool> { Binding(get: { showHelp }, set: { showHelp = $0 }) }
    private var navSettings: Binding<Bool> { Binding(get: { showSettings }, set: { showSettings = $0 }) }
    private var navQr: Binding<Bool> { Binding(get: { showQr }, set: { showQr = $0 }) }

    @State private var showWallet = false
    @State private var showPrettyShop = false
    @State private var showVip = false
    @State private var showFavorites = false
    @State private var showEdit = false
    @State private var showPermissions = false
    @State private var showHelp = false
    @State private var showSettings = false
    @State private var showQr = false
    @State private var showAccountSwitch = false
}

// MARK: - 顶部：头像 / 昵称 / 橘子号 / 签名

/// 对齐 Android `MeHero`：头像框 100 圆角 50，昵称 27 ExtraBold，橘子号 12.5，签名带手绘下划线。
struct MeHeroView: View {
    let user: User?
    var onQr: () -> Void = {}
    var onEdit: () -> Void = {}

    private var vipLevel: Int { user?.effectiveVipLevel ?? 0 }
    private var pretty: Bool { user?.isPretty ?? false }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onEdit) {
                ZStack {
                    Circle()
                        .fill(OCTheme.meAvatarBase)
                    OCAvatar(
                        url: user?.avatar,
                        size: 100,
                        corner: 50,
                        name: user?.displayName ?? "",
                        vipLevel: 0,
                        pretty: false
                    )
                }
                .frame(width: 100, height: 100)
            }
            .buttonStyle(.plain)
            .padding(.top, 16)

            HStack(spacing: 6) {
                Text(user?.displayName ?? "橘子用户")
                    .font(.system(size: 27, weight: .heavy))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if vipLevel > 0 {
                    OCTag(text: "VIP\(vipLevel)")
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)

            HStack(spacing: 5) {
                Text("橘子号 \(user?.orangeId ?? "")")
                    .font(.system(size: 12.5))
                    .foregroundColor(OCTheme.meSub)
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.meSub)
            }
            .padding(.top, 7)
            .contentShape(Rectangle())
            .onTapGesture {
                let orange = user?.orangeId ?? ""
                guard !orange.isEmpty else { return }
                UIPasteboard.general.string = orange
            }

            Text(signatureText)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.meSignatureInk)
                .lineLimit(1)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
                .padding(.bottom, 2)
                .overlay(alignment: .bottom) {
                    MeSignatureUnderline()
                        .frame(height: 6)
                        .offset(y: 3)
                }
                .padding(.top, 9)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            Button(action: onQr) {
                ZStack {
                    Circle()
                        .fill(OCTheme.meQrFill)
                    Circle()
                        .stroke(OCTheme.meQrBorder, lineWidth: 1)
                    Image(systemName: "qrcode")
                        .font(.system(size: 19))
                        .foregroundColor(OCTheme.meQrIcon)
                }
                .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("我的二维码")
            .padding(.top, 8)
            .padding(.trailing, 16)
        }
    }

    private var signatureText: String {
        let value = (user?.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "让每一次聊天都甜甜的" : value
    }
}

/// 签名下方的细波浪线（对齐 Android Canvas 手绘路径）。
private struct MeSignatureUnderline: View {
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            Path { path in
                path.move(to: CGPoint(x: 1, y: height * 0.55))
                path.addCurve(
                    to: CGPoint(x: width - 1, y: height * 0.72),
                    control1: CGPoint(x: width * 0.28, y: height * 0.18),
                    control2: CGPoint(x: width * 0.66, y: height * 1.1)
                )
            }
            .stroke(
                LinearGradient(
                    colors: [
                        OCTheme.meSignatureLine.opacity(0),
                        OCTheme.meSignatureLine.opacity(0.28),
                        OCTheme.meSignatureLine.opacity(0.48),
                        OCTheme.meSignatureLine.opacity(0.24)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )
        }
    }
}

// MARK: - 会员卡

/// 已开通：暗金渐变卡（圆角 22）+ 皇冠 + 等级 + 到期 + 剩余天数 + 进度条 + 权益胶囊。
/// 未开通：金色渐变卡 + 「开通会员」+ 「立即开通」胶囊。
struct MeVipCardView: View {
    let user: User?
    let levelName: String
    var totalDays: Int = 365
    var onOpen: () -> Void = {}

    private var level: Int { user?.effectiveVipLevel ?? 0 }
    private var expireAt: Int64 { user?.vipExpireAt ?? 0 }
    private var hasExpiry: Bool { expireAt > 0 }

    private var remainingDays: Int {
        guard hasExpiry else { return 0 }
        let dayMillis: Int64 = 24 * 60 * 60 * 1000
        let remain = max(0, expireAt - TimeText.nowMillis())
        return Int((remain + dayMillis - 1) / dayMillis)
    }

    private var progress: CGFloat {
        guard hasExpiry else { return 1 }
        let total = max(totalDays, remainingDays, 1)
        return min(1, max(0, CGFloat(remainingDays) / CGFloat(total)))
    }

    var body: some View {
        ZStack(alignment: .top) {
            if level > 0, user != nil {
                activeCard
            } else {
                openCard
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 18)
    }

    private static let benefits = ["等级昵称色", "专属等级徽章", "好友与群人数上限提升", "专属客服"]
    private static let benefitIcons = ["paintpalette.fill", "sparkles", "person.2.fill", "headphones"]

    private var activeCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                MeCrownIcon()
                    .frame(width: 23, height: 23)
                HStack(spacing: 0) {
                    Text(levelName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(OCTheme.vipCardTitle)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(OCTheme.gold.opacity(0.30))
                    .frame(width: 1, height: 34)
                    .padding(.leading, 4)

                VStack(alignment: .leading, spacing: 1) {
                    Text(hasExpiry ? "有效期至 \(TimeText.day(expireAt))" : "长期有效")
                        .font(.system(size: 9.5))
                        .foregroundColor(OCTheme.vipCardSub)
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text("剩余 ")
                            .font(.system(size: 10))
                            .foregroundColor(OCTheme.vipCardSub)
                        Text(hasExpiry ? "\(remainingDays)" : "∞")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(OCTheme.goldLight)
                        Text(" 天")
                            .font(.system(size: 10))
                            .foregroundColor(OCTheme.vipCardSub)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 6)

                Button(action: onOpen) {
                    Text("续费")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(OCTheme.goldInk)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(
                            LinearGradient(
                                colors: OCTheme.vipRenewPillColors,
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
            }

            progressBar
                .padding(.top, 10)

            FlowBenefits
                .padding(.top, 11)

            Color.clear.frame(height: 12)
        }
        .padding(.leading, 15)
        .padding(.trailing, 13)
        .padding(.top, 13)
        .background(
            LinearGradient(
                colors: OCTheme.meVipCardColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            OCTheme.gold.opacity(0.65),
                            OCTheme.goldLight.opacity(0.18),
                            OCTheme.gold.opacity(0.42)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: OCTheme.orangeLight.opacity(0.2), radius: 7, x: 0, y: 6)
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(OCTheme.card.opacity(0.13))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: OCTheme.vipProgressColors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(0, proxy.size.width * progress))
            }
        }
        .frame(height: 3)
    }

    private var FlowBenefits: some View {
        HStack(spacing: 5) {
            ForEach(Array(Self.benefits.enumerated()), id: \.offset) { pair in
                HStack(spacing: 3) {
                    Image(systemName: Self.benefitIcons[pair.offset % Self.benefitIcons.count])
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.goldLight)
                    Text(pair.element)
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.vipCardChipText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.07))
                .clipShape(Capsule())
            }
        }
    }

    private var openCard: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                MeCrownIcon()
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("开通会员")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(OCTheme.goldInk)
                        .lineLimit(1)
                    Text("等级昵称色 · 专属等级徽章 · 人数上限提升")
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.goldInk.opacity(0.68))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text("立即开通")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(OCTheme.orangeSoft)
                    .padding(.horizontal, 13)
                    .frame(height: 30)
                    .background(Color(hex: 0x33240C))
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 15)
            .background(
                LinearGradient(
                    colors: OCTheme.goldOpenCardColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(OCTheme.gold.opacity(0.40), lineWidth: 1)
            )
            .shadow(color: OCTheme.orangeLight.opacity(0.2), radius: 6, x: 0, y: 6)
        }
        .buttonStyle(.plain)
    }
}

/// 皇冠图标：对齐 Android `CrownIcon` 的 Canvas 路径（金属渐变小皇冠）。
private struct MeCrownIcon: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: w * 0.07, y: h * 0.70))
                    path.addLine(to: CGPoint(x: w * 0.15, y: h * 0.24))
                    path.addLine(to: CGPoint(x: w * 0.34, y: h * 0.47))
                    path.addLine(to: CGPoint(x: w * 0.50, y: h * 0.15))
                    path.addLine(to: CGPoint(x: w * 0.66, y: h * 0.47))
                    path.addLine(to: CGPoint(x: w * 0.85, y: h * 0.24))
                    path.addLine(to: CGPoint(x: w * 0.93, y: h * 0.70))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0xFFF2BF), Color(hex: 0xF4C24A), Color(hex: 0xD99A17)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                RoundedRectangle(cornerRadius: w * 0.065, style: .continuous)
                    .fill(Color(hex: 0xC98A12))
                    .frame(width: w * 0.66, height: h * 0.13)
                    .position(x: w * 0.50, y: h * 0.75 + h * 0.065)
                Circle()
                    .fill(Color(hex: 0xFFF6D2))
                    .frame(width: w * 0.084, height: w * 0.084)
                    .position(x: w * 0.50, y: h * 0.52)
                Circle()
                    .fill(Color(hex: 0xFFF0B8))
                    .frame(width: w * 0.064, height: w * 0.064)
                    .position(x: w * 0.15, y: h * 0.20)
                Circle()
                    .fill(Color(hex: 0xFFF0B8))
                    .frame(width: w * 0.064, height: w * 0.064)
                    .position(x: w * 0.85, y: h * 0.20)
                Circle()
                    .fill(Color(hex: 0xFFF0B8))
                    .frame(width: w * 0.072, height: w * 0.072)
                    .position(x: w * 0.50, y: h * 0.11)
            }
            .frame(width: w, height: h)
        }
    }
}

// MARK: - 资产入口

/// 资产四宫格单项：48dp 圆角 15 渐变图标块 + 11sp 文字。
struct MeAssetShortcut: View {
    let icon: String
    let label: String
    let colors: [Color]
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Color.white.opacity(0.38), lineWidth: 1)
                    Image(systemName: icon)
                        .font(.system(size: 22))
                        .foregroundColor(.white)
                }
                .frame(width: 48, height: 48)

                Text(label)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.top, 7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 分组卡片

/// 分组卡片：白底圆角 20、橙色标题条（3×15 圆角 2）+ 16 Bold 标题。
struct MeSectionCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [OCTheme.orangeLight, OCTheme.orangeDeep],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 3, height: 15)
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, 15)
            .padding(.trailing, 15)
            .padding(.top, 15)
            .padding(.bottom, 9)

            content()
        }
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: OCTheme.meCardShadow.opacity(0.10), radius: 4, x: 0, y: 4)
        .padding(.horizontal, 14)
        .padding(.top, 12)
    }
}

/// 分组内链接行：20dp 图标 + 15sp 标题 + 17 箭头，行内边距 15/12/14/14。
struct MeLinkRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17))
                    .foregroundColor(OCTheme.meSub)
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundColor(OCTheme.meSub)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.meChevron)
                    .frame(width: 17)
            }
            .padding(.leading, 15)
            .padding(.trailing, 12)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 分组内分割线：左边距 47、右边距 15、0.6 高。
struct MeRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(OCTheme.meHairline)
            .frame(height: 0.6)
            .padding(.leading, 47)
            .padding(.trailing, 15)
    }
}

/// 深色模式行：图标 + 标题 + 三段胶囊选择器（底槽 10、选中块 8）。
struct MeThemeModeRow: View {
    let selected: ThemeMode
    var onSelect: (ThemeMode) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "moon.fill")
                .font(.system(size: 17))
                .foregroundColor(OCTheme.meSub)
                .frame(width: 20, height: 20)
            Text("深色模式")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
            Spacer(minLength: 6)
            HStack(spacing: 0) {
                ForEach(ThemeMode.allCases) { mode in
                    let isSelected = mode == selected
                    Button {
                        if !isSelected { onSelect(mode) }
                    } label: {
                        Text(mode.title)
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .foregroundColor(isSelected ? OCTheme.card : OCTheme.meSub)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(isSelected ? OCTheme.orange : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(OCTheme.chipBg)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(.leading, 15)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
    }
}

/// 关于页：版本号与协议入口。
struct AboutView: View {
    @State private var legalDocument: LegalDocument?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                OCLogo(size: 92)
                    .padding(.top, 34)
                VStack(spacing: 4) {
                    Text("橘子聊")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(OCTheme.text)
                    Text("版本 \(AppInfo.versionLine)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                OCSectionCard {
                    VStack(spacing: 0) {
                        rowLink("用户协议", document: .userAgreement)
                        OCDivider(inset: 16)
                        rowLink("隐私政策", document: .privacyPolicy)
                    }
                    .padding(.vertical, 4)
                }
                Text("橘子聊，让每一次聊天都甜甜的")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                Text("© 橘子聊")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.tertiaryText)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 30)
        }
        .background(OCTheme.background)
        .navigationTitle("关于橘子聊")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .overlay {
            if let document = legalDocument {
                LegalTextView(document: document) {
                    legalDocument = nil
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: legalDocument)
    }

    private func rowLink(_ title: String, document: LegalDocument) -> some View {
        Button {
            legalDocument = document
        } label: {
            MeLinkRow(icon: "doc.text", title: title) {
                legalDocument = document
            }
        }
        .buttonStyle(.plain)
    }
}
