import SwiftUI
import UIKit

/// 我的：与 Android `MeScreen` 的 LazyColumn 逐项对齐。
///
/// item 顺序（Android 事实来源）：
/// me-hero → me-vip → 6dp 间隔 → me-assets → me-account → me-more。
/// 每张分组卡内部的标题条、行顺序、行内容、分割线缩进都按 Android 组件实现。
struct MeView: View {
    @EnvironmentObject private var app: AppState

    @AppStorage(ThemeMode.storageKey) private var themeModeRaw = ThemeMode.system.rawValue

    private var me: User? { app.me }
    private var themeMode: ThemeMode { ThemeMode.resolve(themeModeRaw) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Color.clear.frame(height: 8)

                MeHeroView(user: me, onQr: { showQr = true })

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
        .toolbar(.hidden, for: .navigationBar)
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
        .navigationDestination(isPresented: navAccountSwitch) { AccountSwitchView() }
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
    private var navAccountSwitch: Binding<Bool> { Binding(get: { showAccountSwitch }, set: { showAccountSwitch = $0 }) }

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

// MARK: - me-hero：头像 / 昵称（徽章）/ 橘子号 / 签名

/// 对齐 Android `MeHero`：头像 100（圆底，不带会员环）→ 8 → 昵称行（27 ExtraBold + 徽章）
/// → 7 → 橘子号（带复制图标）→ 9 → 签名 + 手绘下划线；右上角 38 圆二维码按钮。
struct MeHeroView: View {
    let user: User?
    var onQr: () -> Void = {}

    private var vipLevel: Int { user?.effectiveVipLevel ?? 0 }
    private var pretty: Bool { user?.isPretty ?? false }
    private var hasBadges: Bool { vipLevel > 0 || pretty }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(OCTheme.meAvatarBase)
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
                .padding(.top, 16)

                HStack(spacing: 6) {
                    Text(user?.displayName ?? "橘子用户")
                        .font(OCFont.heavy(27))
                        .foregroundColor(
                            OCTheme.nicknameColor(
                                vipLevel: vipLevel,
                                pretty: pretty,
                                fallback: OCTheme.text
                            )
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if hasBadges {
                        MeHeroBadges(vipLevel: vipLevel, pretty: pretty, number: user?.orangeNumber ?? "")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)

                HStack(spacing: 5) {
                    Text("橘子号 \(user?.orangeNumber ?? "")")
                        .font(OCFont.regular(12.5))
                        .foregroundColor(OCTheme.meSub)
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.meSub)
                }
                .padding(.top, 7)
                .contentShape(Rectangle())
                .onTapGesture {
                    let orange = user?.orangeNumber ?? ""
                    guard !orange.isEmpty else { return }
                    UIPasteboard.general.string = orange
                }

                VStack(spacing: 1) {
                    Text(signatureText)
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.meSignatureInk)
                        .lineLimit(1)
                        .frame(maxWidth: 260)
                    MeSignatureUnderline()
                        .frame(width: 180, height: 4)
                }
                .padding(.top, 9)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)

            Button(action: onQr) {
                ZStack {
                    Circle().fill(OCTheme.meQrFill)
                    Circle().stroke(OCTheme.meQrBorder, lineWidth: 1)
                    Image(systemName: "qrcode")
                        .font(.system(size: 19))
                        .foregroundColor(OCTheme.meQrIcon)
                }
                .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("我的二维码")
            .padding(.trailing, 16)
        }
    }

    private var signatureText: String {
        let value = (user?.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "让每一次聊天都甜甜的" : value
    }
}

/// 昵称旁徽章：会员原图徽章 + 紧凑靓号胶囊（对齐 Android `CompactPremiumBadges`）。
private struct MeHeroBadges: View {
    let vipLevel: Int
    let pretty: Bool
    let number: String

    private var trimmedNumber: String {
        number.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        HStack(spacing: 3) {
            if vipLevel > 0 {
                OCVipBadge(level: vipLevel)
            }
            if pretty {
                OCCompactPrettyBadge(number: trimmedNumber, showNumber: !trimmedNumber.isEmpty)
            }
        }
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

// MARK: - me-vip：已开通 / 未开通 两种会员卡

/// 已开通：暗金渐变卡（圆角 22）+ 皇冠 + 等级 + 竖线 + 到期/剩余天数 + 续费胶囊
/// + 3 高进度条 + 权益胶囊（FlowRow 换行）。未开通：金色渐变卡 + 「开通会员」+「立即开通」。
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

    private var activeCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                MeCrownIcon()
                    .frame(width: 23, height: 23)
                Color.clear.frame(width: 7, height: 1)

                Text(levelName)
                    .font(OCFont.bold(15))
                    .foregroundColor(OCTheme.vipCardTitle)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 0)

                Rectangle()
                    .fill(OCTheme.gold.opacity(0.30))
                    .frame(width: 1, height: 34)
                Color.clear.frame(width: 9, height: 1)

                VStack(alignment: .leading, spacing: 0) {
                    Text(hasExpiry ? "有效期至 \(TimeText.day(expireAt))" : "长期有效")
                        .font(OCFont.regular(9.5))
                        .foregroundColor(OCTheme.vipCardSub)
                        .lineLimit(1)
                    Color.clear.frame(height: 1)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text("剩余 ")
                            .font(OCFont.regular(10))
                            .foregroundColor(OCTheme.vipCardSub)
                        Text(hasExpiry ? "\(remainingDays)" : "∞")
                            .font(OCFont.bold(17))
                            .foregroundColor(OCTheme.goldLight)
                            .lineLimit(1)
                        Text(" 天")
                            .font(OCFont.regular(10))
                            .foregroundColor(OCTheme.vipCardSub)
                    }
                }

                Color.clear.frame(width: 6, height: 1)

                Button(action: onOpen) {
                    Text("续费")
                        .font(OCFont.bold(12.5))
                        .foregroundColor(OCTheme.goldInk)
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(
                            LinearGradient(
                                colors: [Color(hex: 0xFFE9B2), Color(hex: 0xF0BF4F), Color(hex: 0xDCA027)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            progressBar
                .padding(.top, 10)

            MeBenefitFlow()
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

    private var openCard: some View {
        Button(action: onOpen) {
            HStack(spacing: 0) {
                MeCrownIcon()
                    .frame(width: 28, height: 28)
                Color.clear.frame(width: 10, height: 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text("开通会员")
                        .font(OCFont.bold(17))
                        .foregroundColor(OCTheme.goldInk)
                        .lineLimit(1)
                    Text("等级昵称色 · 专属等级徽章 · 人数上限提升")
                        .font(OCFont.regular(10))
                        .foregroundColor(OCTheme.goldInk.opacity(0.68))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text("立即开通")
                    .font(OCFont.semibold(11.5))
                    .foregroundColor(Color(hex: 0xFFE3A2))
                    .lineLimit(1)
                    .padding(.horizontal, 13)
                    .frame(height: 30)
                    .background(OCTheme.vipPillDark)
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

/// 会员权益胶囊：对齐 Android 的 FlowRow（宽不够时换行，间距 5）。
private struct MeBenefitFlow: View {
    private let benefits = ["等级昵称色", "专属等级徽章", "好友与群人数上限提升", "专属客服"]
    private let icons = ["paintpalette.fill", "sparkles", "person.2.fill", "headphones"]

    var body: some View {
        FlowLayout(spacing: 5) {
            ForEach(Array(benefits.enumerated()), id: \.offset) { pair in
                HStack(spacing: 3) {
                    Image(systemName: icons[pair.offset % icons.count])
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.goldLight)
                    Text(pair.element)
                        .font(OCFont.regular(10))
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
                .fill(OCTheme.crownGradient)
                RoundedRectangle(cornerRadius: w * 0.065, style: .continuous)
                    .fill(OCTheme.crownBand)
                    .frame(width: w * 0.66, height: h * 0.13)
                    .position(x: w * 0.50, y: h * 0.75 + h * 0.065)
                Circle()
                    .fill(OCTheme.crownGem)
                    .frame(width: w * 0.084, height: w * 0.084)
                    .position(x: w * 0.50, y: h * 0.52)
                Circle()
                    .fill(OCTheme.crownDot)
                    .frame(width: w * 0.064, height: w * 0.064)
                    .position(x: w * 0.15, y: h * 0.20)
                Circle()
                    .fill(OCTheme.crownDot)
                    .frame(width: w * 0.064, height: w * 0.064)
                    .position(x: w * 0.85, y: h * 0.20)
                Circle()
                    .fill(OCTheme.crownDot)
                    .frame(width: w * 0.072, height: w * 0.072)
                    .position(x: w * 0.50, y: h * 0.11)
            }
            .frame(width: w, height: h)
        }
    }
}

// MARK: - me-assets：四宫格入口

/// 资产四宫格单项：48 圆角 15 渐变图标块 + 11sp 文字，纵向 6 内边距。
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
                    .font(OCFont.regular(11))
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

/// 分组卡片：白底圆角 20、橙色标题条（3×15 圆角 2）+ 16 Bold 标题，标题区 15/15/15/9。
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
                    .font(OCFont.bold(16))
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

/// 分组内链接行：20 图标 + 15sp 标题（可选 11.5 副标题）+ 17 箭头，行内边距 15/12/14/14。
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
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(OCFont.regular(11.5))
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

/// 深色模式行：图标 + 标题 + 三段胶囊选择器（底槽 10、选中块 8、选中橙底白字）。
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
                .font(OCFont.regular(15))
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
                            .font(OCFont.medium(12))
                            .foregroundColor(isSelected ? .white : OCTheme.meSub)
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

// MARK: - 关于橘子聊

/// 对齐 Android `AboutScreen`：Logo 92（白底圆角 24）→ 名称 → 本机版本 → 服务器版本
/// → 更新卡（图标 34 + 标题/说明 + 「去下载」）→ 官方站点/用户协议/隐私政策 → 版权两行。
struct AboutView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL

    private var serverVersion: String {
        (app.publicConfig?.version ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var downloadUrl: String {
        (app.publicConfig?.downloadUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasUpdate: Bool {
        !serverVersion.isEmpty && AppInfo.isNewerVersion(serverVersion)
    }

    private var updateTitle: String {
        if serverVersion.isEmpty { return "暂时无法获取版本信息" }
        return hasUpdate ? "发现新版本 \(serverVersion)" : "已是最新版本"
    }

    private var updateHint: String {
        if serverVersion.isEmpty { return "请检查网络后重新进入本页" }
        return hasUpdate ? "建议下载新版本以获得最新功能与修复" : "你正在使用最新版本"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 34)
                OCLogo(size: 92)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                Color.clear.frame(height: 14)
                Text("橘子聊")
                    .font(OCFont.bold(22))
                    .foregroundColor(OCTheme.text)
                Color.clear.frame(height: 4)
                Text("当前版本 \(AppInfo.versionLine)")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                Text(serverVersion.isEmpty ? "服务器版本暂时无法获取" : "服务器版本 \(serverVersion)")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 2)
                Color.clear.frame(height: 16)

                updateCard
                Color.clear.frame(height: 14)
                linkCard
                Color.clear.frame(height: 30)

                Text("© 2026 橘子聊")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                Text("让每一次聊天都甜甜的")
                    .font(OCFont.regular(10))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                    .padding(.top, 4)
                Color.clear.frame(height: 30)
            }
            .padding(.horizontal, 24)
        }
        .background(OCTheme.background)
        .navigationTitle("关于橘子聊")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await app.loadPublicConfig() }
    }

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: hasUpdate ? "bell.badge.fill" : "checkmark.circle.fill")
                        .font(.system(size: 19))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(updateTitle)
                        .font(OCFont.semibold(15))
                        .foregroundColor(OCTheme.text)
                    Text(updateHint)
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Spacer(minLength: 0)
            }

            if hasUpdate, !downloadUrl.isEmpty, let url = URL(string: downloadUrl) {
                Button {
                    openURL(url)
                } label: {
                    Text("去下载")
                        .font(OCFont.semibold(14))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(OCTheme.orange)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var linkCard: some View {
        VStack(spacing: 0) {
            Button {
                if let url = URL(string: "https://juziliao.cn") { openURL(url) }
            } label: {
                AboutRow(icon: "globe.asia.australia.fill", title: "官方网站", subtitle: "https://juziliao.cn")
            }
            .buttonStyle(.plain)
            MeRowDivider()
            NavigationLink { UserAgreementView() } label: {
                AboutRow(icon: "shield.fill", title: "用户协议", subtitle: "服务条款与用户行为规范")
            }
            .buttonStyle(.plain)
            MeRowDivider()
            NavigationLink { PrivacyPolicyView() } label: {
                AboutRow(icon: "shield.fill", title: "隐私政策", subtitle: "个人信息收集、使用与保护")
            }
            .buttonStyle(.plain)
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// 关于页链接行：与 `MeLinkRow` 同尺寸，但自身不是按钮，供 NavigationLink / Button 作为 label 使用。
private struct AboutRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundColor(OCTheme.meSub)
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(OCFont.regular(11.5))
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
}