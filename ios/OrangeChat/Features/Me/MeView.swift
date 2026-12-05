import SwiftUI
import Foundation
import UIKit

@MainActor
struct MeView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(ThemeMode.storageKey) private var themeModeRaw = ThemeMode.system.rawValue

    @State private var shop: ShopResponse?
    @State private var membershipLoaded = false
    @State private var appeared = false
    @State private var vipOptionsCache: [VipLevel] = []

    private static let membershipDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private var user: User? { app.me }
    private var vipLevel: Int { user?.effectiveVipLevel ?? 0 }
    private var isPretty: Bool { user?.isPretty ?? false }

    private var displayName: String {
        let value = (user?.displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子用户" : value
    }

    private var orangeNumber: String {
        (user?.orangeNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var numberText: String {
        orangeNumber.isEmpty ? "—" : orangeNumber
    }

    private var signature: String {
        let value = (user?.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "让每一次聊天都甜甜的" : value
    }

    private var currentAccount: String {
        let value = (user?.account ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        if let matched = app.accounts.first(where: { $0.userId == user?.id }) {
            return (matched.account ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    private var themeMode: ThemeMode { ThemeMode.resolve(themeModeRaw) }

    private var vipOptions: [VipLevel] {
        if !vipOptionsCache.isEmpty { return vipOptionsCache }
        return Self.sortedVipLevels(app.publicConfig?.vipLevels ?? shop?.vipOptions ?? [])
    }

    private static func sortedVipLevels(_ options: [VipLevel]) -> [VipLevel] {
        options.sorted { lhs, rhs in
            if lhs.sortKey != rhs.sortKey { return lhs.sortKey < rhs.sortKey }
            return lhs.level < rhs.level
        }
    }

    private func rebuildVipOptionsCache() {
        let options = Self.sortedVipLevels(app.publicConfig?.vipLevels ?? shop?.vipOptions ?? [])
        if options != vipOptionsCache {
            vipOptionsCache = options
        }
    }

    private var membershipOption: VipLevel? {
        guard vipLevel > 0 else { return nil }
        return vipOptions.first { $0.level == vipLevel }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            pageBackground
            decorationLayer

            ScrollView(showsIndicators: false) {
                VStack(spacing: 13) {
                    header
                        .meAppear(appeared, index: 0, reduceMotion: reduceMotion)
                    membershipCard
                        .meAppear(appeared, index: 1, reduceMotion: reduceMotion)
                    assetsCard
                        .meAppear(appeared, index: 2, reduceMotion: reduceMotion)
                    accountCard
                        .meAppear(appeared, index: 3, reduceMotion: reduceMotion)
                    moreCard
                        .meAppear(appeared, index: 4, reduceMotion: reduceMotion)
                    footer
                        .meAppear(appeared, index: 5, reduceMotion: reduceMotion)
                }
                .padding(.top, 8)
                .padding(.bottom, 56)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            guard !appeared else { return }
            appeared = true
        }
        .onChange(of: app.publicConfig?.vipLevels) { _ in
            rebuildVipOptionsCache()
        }
        .task {
            await loadMembershipData()
            rebuildVipOptionsCache()
        }
    }

    // MARK: - 背景与装饰

    private var pageBackground: some View {
        ZStack {
            LinearGradient(
                colors: [
                    OCTheme.dynamic(light: 0xFFE6BE, dark: 0x1A140D),
                    OCTheme.dynamic(light: 0xFFF4E0, dark: 0x16120C),
                    OCTheme.dynamic(light: 0xFFFBF6, dark: 0x0F0F12)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color(hex: 0xFFA21F).opacity(0.45), Color.clear],
                center: UnitPoint(x: 0.25, y: 0.0),
                startRadius: 12,
                endRadius: 360
            )
            RadialGradient(
                colors: [Color(hex: 0xFFC55C).opacity(0.36), Color.clear],
                center: UnitPoint(x: 0.82, y: 0.12),
                startRadius: 10,
                endRadius: 270
            )
            RadialGradient(
                colors: [Color(hex: 0xFFB347).opacity(0.16), Color.clear],
                center: UnitPoint(x: 1.0, y: 0.66),
                startRadius: 10,
                endRadius: 300
            )
        }
        .ignoresSafeArea()
    }

    private var decorationLayer: some View {
        GeometryReader { proxy in
            ZStack {
                MeFloatingOrangeSlice(
                    size: 210,
                    baseRotation: -22,
                    rotationDrift: 7,
                    floatX: 8,
                    floatY: 12,
                    duration: 10,
                    opacity: 0.52
                )
                .position(x: 26, y: 12)

                MeFloatingOrangeSlice(
                    size: 250,
                    baseRotation: 24,
                    rotationDrift: -8,
                    floatX: -10,
                    floatY: 14,
                    duration: 13,
                    opacity: 0.38
                )
                .position(x: proxy.size.width + 34, y: proxy.size.height * 0.58)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - 头部

    private var header: some View {
        VStack(spacing: 0) {
            MeAvatar(
                url: user?.avatar,
                displayName: displayName
            )
            .padding(.top, 8)
            .padding(.bottom, 5)

            nicknameRow

            numberButton
                .padding(.top, 7)

            if !currentAccount.isEmpty {
                Text("账号 \(currentAccount)")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, 5)
            }

            signatureView
                .padding(.top, 9)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .background {
            Circle()
                .fill(Color(hex: 0xFFB13D).opacity(0.26))
                .frame(width: 250, height: 250)
                .blur(radius: 55)
                .offset(y: 10)
        }
        .overlay(alignment: .topTrailing) {
            qrButton
                .padding(.top, 2)
                .padding(.trailing, 18)
        }
    }

    private var qrButton: some View {
        NavigationLink(destination: MyQRCodeView().meNavigationBarVisible()) {
            Image(systemName: "qrcode")
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(Color(hex: 0x8A4A00))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.58)))
                .overlay(Circle().stroke(Color.white.opacity(0.82), lineWidth: 1))
                .shadow(color: Color(hex: 0xFF8A1E).opacity(0.2), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(OCPressButtonStyle())
        .accessibilityLabel("我的二维码")
    }

    private var nicknameRow: some View {
        HStack(spacing: 6) {
            MeSparkle(size: 16, rotation: -10, tint: nicknameAccent)
            MeOutlinedName(text: displayName, vipLevel: vipLevel, pretty: isPretty)
                .layoutPriority(1)
            if vipLevel > 0 {
                OCVipBadge(level: vipLevel, height: 20, animated: true)
                    .fixedSize()
            }
            if isPretty && !orangeNumber.isEmpty {
                OCPrettyBadge(text: orangeNumber, height: 20)
                    .fixedSize()
            }
            MeSparkle(size: 12, rotation: 12, tint: nicknameAccent)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 2)
    }

    /// 靓号红优先，其次按会员等级取色；普通用户使用正文色。
    private var nicknameAccent: Color {
        if isPretty { return OCTheme.pretty }
        if vipLevel > 0 { return OCTheme.vipName(vipLevel) }
        return OCTheme.gold
    }

    private var numberButton: some View {
        Button {
            copyOrangeNumber()
        } label: {
            HStack(spacing: 5) {
                Text("橘子号 \(numberText)")
                    .font(.system(size: isPretty ? 13 : 14, weight: .semibold))
                    .foregroundColor(isPretty ? OCTheme.prettyDeep : OCTheme.goldText)
                    .lineLimit(1)
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor((isPretty ? OCTheme.prettyDeep : OCTheme.goldText).opacity(0.82))
            }
            .padding(.horizontal, isPretty ? 11 : 8)
            .frame(height: isPretty ? 28 : 26)
            .background {
                if isPretty {
                    Capsule()
                        .fill(OCTheme.prettyRowFill)
                        .overlay(Capsule().stroke(OCTheme.pretty.opacity(0.22), lineWidth: 0.8))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(OCPressButtonStyle())
        .disabled(orangeNumber.isEmpty)
        .accessibilityLabel("复制橘子号")
    }

    private var signatureView: some View {
        VStack(spacing: -1) {
            Text(signature)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.goldSubText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: 300)

            MeSignatureUnderline()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(hex: 0xFFB13D).opacity(0.15),
                            Color(hex: 0xFF8A1E).opacity(0.9),
                            Color(hex: 0xFFB13D).opacity(0.2)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                )
                .frame(width: 182, height: 9)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 会员卡

    @ViewBuilder
    private var membershipCard: some View {
        SwiftUI.Group {
            if vipLevel > 0 {
                activeMembershipCard
            } else {
                joinMembershipCard
            }
        }
        .padding(.horizontal, 16)
    }

    private var activeMembershipCard: some View {
        let level = vipLevel
        let option = membershipOption
        let title = app.vipName(for: level)
        let perks = membershipPerks(level: level)
        let expiry = membershipExpiryText
        let days = membershipDaysLeft
        let progress = membershipProgress(option: option)
        let cardShape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(OCTheme.goldGradient)
                        .shadow(color: OCTheme.gold.opacity(0.55), radius: 6, x: 0, y: 1)

                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(OCTheme.goldGradient)
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)

                    OCVipBadge(level: level, height: 18, animated: true)
                }

                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color.clear, OCTheme.gold.opacity(0.55), Color.clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 0.7, height: 36)

                VStack(alignment: .leading, spacing: 1) {
                    Text(expiry)
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("剩余")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.62))
                        if let days {
                            Text("\(days)")
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .foregroundStyle(OCTheme.goldGradient)
                            Text("天")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.62))
                        } else {
                            Text("长期")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(OCTheme.goldGradient)
                        }
                    }
                }
                .layoutPriority(1)

                Spacer(minLength: 2)

                NavigationLink(destination: VipShopView().meNavigationBarVisible()) {
                    Text("续费")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(Color(hex: 0x3A2A12))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(OCTheme.goldGradient)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.55), lineWidth: 0.7))
                        .shadow(color: OCTheme.gold.opacity(0.35), radius: 7, x: 0, y: 3)
                }
                .buttonStyle(OCPressButtonStyle())
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0xFFE9A6), OCTheme.gold],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, proxy.size.width * CGFloat(appeared ? progress : 0)))
                        .shadow(color: OCTheme.gold.opacity(0.45), radius: 4)
                }
            }
            .frame(height: 4)
            .padding(.top, 12)
            .animation(reduceMotion ? nil : .easeOut(duration: 1.1).delay(0.35), value: appeared)

            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(height: 0.5)
                .padding(.top, 11)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), alignment: .leading),
                    GridItem(.flexible(), alignment: .leading)
                ],
                spacing: 8
            ) {
                ForEach(perks) { perk in
                    HStack(spacing: 5) {
                        Image(systemName: perk.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(perk.title)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundColor(OCTheme.goldLight.opacity(0.92))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 9)
        }
        .padding(14)
        .background {
            ZStack {
                cardShape.fill(OCTheme.memberCardGradient)
                RadialGradient(
                    colors: [OCTheme.gold.opacity(0.26), Color.clear],
                    center: .bottomTrailing,
                    startRadius: 2,
                    endRadius: 220
                )
                RadialGradient(
                    colors: [Color(hex: 0xFFE6A6).opacity(0.1), Color.clear],
                    center: .topLeading,
                    startRadius: 2,
                    endRadius: 170
                )
            }
            .clipShape(cardShape)
        }
        .overlay {
            cardShape.strokeBorder(
                LinearGradient(
                    colors: [
                        OCTheme.gold.opacity(0.65),
                        OCTheme.gold.opacity(0.22),
                        OCTheme.gold.opacity(0.5)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
        }
        .overlay {
            if !reduceMotion {
                MeGoldShimmer()
                    .clipShape(cardShape)
            }
        }
        .shadow(color: OCTheme.gold.opacity(0.18), radius: 14, x: 0, y: 7)
    }

    private var joinMembershipCard: some View {
        let cardShape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return NavigationLink(destination: VipShopView().meNavigationBarVisible()) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(OCTheme.goldGradient)
                        .frame(width: 42, height: 42)
                    Image(systemName: "crown.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                }
                .shadow(color: OCTheme.gold.opacity(0.35), radius: 8, x: 0, y: 3)

                VStack(alignment: .leading, spacing: 3) {
                    Text("开通会员")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(Color(hex: 0x5B3200))
                    Text("等级徽章 · 专属昵称色 · 会员标识")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: 0x8A5A12))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("好友/群上限提升 · 新功能优先体验")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: 0x8A5A12).opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                Spacer(minLength: 4)

                Text("立即开通")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(hex: 0x3A2A12))
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(OCTheme.goldGradient)
                    .clipShape(Capsule())
            }
            .padding(16)
            .background {
                cardShape.fill(
                    LinearGradient(
                        colors: [Color(hex: 0xFFF9EC), Color(hex: 0xFFE4B0)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay(cardShape.strokeBorder(OCTheme.gold.opacity(0.38), lineWidth: 0.9))
            .shadow(color: OCTheme.gold.opacity(0.12), radius: 10, x: 0, y: 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(OCPressButtonStyle())
    }

    // MARK: - 分区

    private var assetsCard: some View {
        MeSectionCard(title: "资产与商城") {
            HStack(alignment: .top, spacing: 0) {
                assetLink(
                    icon: "wallet.pass.fill",
                    title: "橘子币钱包",
                    colors: [Color(hex: 0xFFCC66), Color(hex: 0xFF8A1E)],
                    destination: WalletView()
                )
                assetLink(
                    icon: "number.circle.fill",
                    title: "靓号商城",
                    colors: [Color(hex: 0xFF8A8F), Color(hex: 0xE5484D)],
                    destination: PrettyIdShopView()
                )
                assetLink(
                    icon: "crown.fill",
                    title: "会员商城",
                    colors: [Color(hex: 0xFFD976), Color(hex: 0xF0A21E)],
                    destination: VipShopView()
                )
                assetLink(
                    icon: "heart.fill",
                    title: "我的收藏",
                    colors: [Color(hex: 0xFFA0B8), Color(hex: 0xFF5D8F)],
                    destination: FavoritesView()
                )
            }
            .padding(.horizontal, 6)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 16)
    }

    private func assetLink<Destination: View>(
        icon: String,
        title: String,
        colors: [Color],
        destination: Destination
    ) -> some View {
        NavigationLink(destination: destination.meNavigationBarVisible()) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: colors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 46, height: 46)
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                }
                .shadow(color: (colors.last ?? Color.clear).opacity(0.3), radius: 7, x: 0, y: 4)

                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(OCPressButtonStyle())
        .frame(maxWidth: .infinity)
    }

    private var accountCard: some View {
        MeSectionCard(title: "账号与资料") {
            VStack(spacing: 0) {
                menuLink(
                    icon: "pencil",
                    title: "编辑个人信息",
                    tint: OCTheme.dynamic(light: 0x3F3F46, dark: 0xC9C9D1),
                    destination: EditProfileView()
                )
                OCRowDivider(leading: 52)
                menuLink(
                    icon: "lock.shield",
                    title: "个人权限与隐私",
                    tint: OCTheme.dynamic(light: 0x3F3F46, dark: 0xC9C9D1),
                    destination: PermissionsPrivacyView()
                )
            }
            .padding(.bottom, 4)
        }
        .padding(.horizontal, 16)
    }

    private var moreCard: some View {
        MeSectionCard(title: "更多") {
            VStack(spacing: 0) {
                menuLink(
                    icon: "questionmark.circle",
                    title: "帮助与反馈",
                    tint: OCTheme.secondaryText,
                    destination: HelpFeedbackView()
                )
                OCRowDivider(leading: 52)
                menuLink(
                    icon: "arrow.triangle.2.circlepath",
                    title: "切换橘子账号",
                    tint: OCTheme.secondaryText,
                    destination: AccountSwitchView()
                )
                OCRowDivider(leading: 52)
                themeRow
                OCRowDivider(leading: 52)
                otherSettingsRow
            }
            .padding(.bottom, 4)
        }
        .padding(.horizontal, 16)
    }

    /// 其他设置入口：进入完整设置页。
    private var otherSettingsRow: some View {
        NavigationLink(destination: SettingsView().meNavigationBarVisible()) {
            HStack(spacing: 12) {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 24, height: 24)
                Text("其他设置")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.45))
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(OCPressButtonStyle())
    }

    /// 深色模式在「我的」直接三选一，无需进设置页。
    private var themeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 24, height: 24)

            Text("深色模式")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)

            Spacer(minLength: 6)

            HStack(spacing: 2) {
                ForEach(ThemeMode.allCases) { mode in
                    Button {
                        guard themeModeRaw != mode.rawValue else { return }
                        themeModeRaw = mode.rawValue
                        OCHaptics.selection()
                    } label: {
                        Text(mode.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(themeMode == mode ? .white : OCTheme.secondaryText)
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(
                                Capsule().fill(themeMode == mode ? OCTheme.primary : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(OCTheme.fieldBackground)
            .clipShape(Capsule())
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
    }

    private func menuLink<Destination: View>(
        icon: String,
        title: String,
        tint: Color,
        destination: Destination
    ) -> some View {
        NavigationLink(destination: destination.meNavigationBarVisible()) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(tint)
                    .frame(width: 24, height: 24)
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.45))
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(OCPressButtonStyle())
    }

    private var footer: some View {
        Text("橘子聊 v\(AppInfo.versionLine)")
            .font(.system(size: 11))
            .foregroundColor(OCTheme.secondaryText.opacity(0.65))
            .frame(maxWidth: .infinity)
            .padding(.top, 3)
    }

    // MARK: - 会员数据

    private var membershipExpiryText: String {
        guard let expire = user?.vipExpireAt, expire > 0 else { return "长期有效" }
        let date = Date(timeIntervalSince1970: TimeInterval(expire) / 1000)
        return "有效期至 \(Self.membershipDateFormatter.string(from: date))"
    }

    private var membershipDaysLeft: Int? {
        guard let expire = user?.vipExpireAt, expire > 0 else { return nil }
        let seconds = TimeInterval(expire) / 1000 - Date().timeIntervalSince1970
        return max(0, Int(ceil(seconds / 86_400)))
    }

    private func membershipProgress(option: VipLevel?) -> Double {
        guard let expire = user?.vipExpireAt, expire > 0 else { return 1 }
        let duration = max(1, option?.durationDays ?? 365)
        let days = membershipDaysLeft ?? 0
        return min(1, max(0, Double(days) / Double(duration)))
    }

    /// 只展示客户端已实现、可感知的会员权益，不写不存在的功能。
    private func membershipPerks(level: Int) -> [MeMembershipPerk] {
        var perks: [MeMembershipPerk] = [
            MeMembershipPerk(icon: "seal.fill", title: "会员专属徽章"),
            MeMembershipPerk(icon: "star.fill", title: "\(vipToneName(level))昵称"),
            MeMembershipPerk(icon: "circle.dashed", title: "会员等级展示")
        ]
        let limit = app.publicConfig?.membershipLimit(for: level)
        if let friendLimit = limit?.friendLimit, friendLimit > 0 {
            perks.append(MeMembershipPerk(icon: "person.2.fill", title: "好友上限 \(friendLimit)"))
        } else {
            perks.append(MeMembershipPerk(icon: "person.2.fill", title: "好友上限提升"))
        }
        if let memberLimit = limit?.normalGroupMemberLimit, memberLimit > 0 {
            perks.append(MeMembershipPerk(icon: "person.3.fill", title: "群成员 \(memberLimit)"))
        } else {
            perks.append(MeMembershipPerk(icon: "person.3.fill", title: "群成员上限提升"))
        }
        perks.append(MeMembershipPerk(icon: "bolt.fill", title: "新功能优先体验"))
        return perks
    }

    private func vipToneName(_ level: Int) -> String {
        switch level {
        case 4...: return "黑金"
        case 3: return "红色"
        case 2: return "蓝色"
        case 1: return "绿色"
        default: return "专属"
        }
    }

    private func loadMembershipData() async {
        guard !membershipLoaded else { return }
        membershipLoaded = true

        await app.loadPublicConfig()
        guard (app.publicConfig?.vipLevels ?? []).isEmpty, shop == nil else { return }

        do {
            let response: ShopResponse = try await APIClient.shared.fetchShop()
            shop = response
            app.updateCoins(response.coins)
        } catch {}
    }

    // MARK: - 操作

    private func copyOrangeNumber() {
        guard !orangeNumber.isEmpty else { return }
        UIPasteboard.general.string = orangeNumber
        app.showToast("橘子号已复制")
    }
}

// MARK: - 头像

private struct MeAvatar: View {
    let url: String?
    let displayName: String

    var body: some View {
        OCAvatar(
            url: url,
            size: 104,
            name: displayName
        )
        .frame(width: 124, height: 124)
        .accessibilityLabel(Text(displayName))
    }
}

// MARK: - 昵称与签名

private struct MeMembershipPerk: Identifiable {
    let icon: String
    let title: String

    var id: String { title }
}

private struct MeOutlinedName: View {
    let text: String
    let vipLevel: Int
    let pretty: Bool

    private var nameColor: Color {
        OCTheme.nicknameColor(vipLevel: vipLevel, pretty: pretty, fallback: OCTheme.text)
    }

    private let offsets: [CGSize] = [
        CGSize(width: -1.3, height: 0),
        CGSize(width: 1.3, height: 0),
        CGSize(width: 0, height: -1.3),
        CGSize(width: 0, height: 1.3),
        CGSize(width: -1.0, height: -1.0),
        CGSize(width: 1.0, height: -1.0),
        CGSize(width: -1.0, height: 1.0),
        CGSize(width: 1.0, height: 1.0)
    ]

    var body: some View {
        ZStack {
            ForEach(0..<offsets.count, id: \.self) { index in
                Text(text)
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundColor(OCTheme.dynamic(light: 0xFFFFFF, dark: 0x0F0F12))
                    .offset(x: offsets[index].width, y: offsets[index].height)
            }

            Text(text)
                .font(.system(size: 30, weight: .heavy))
                .foregroundColor(nameColor)
                .shadow(color: nameColor.opacity(0.38), radius: 5, x: 0, y: 2)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .frame(maxWidth: 236)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct MeSparkle: View {
    let size: CGFloat
    var rotation: Double = 0
    var tint: Color = OCTheme.gold

    var body: some View {
        MeSparkleShape()
            .fill(
                LinearGradient(
                    colors: [tint.opacity(0.45), tint],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: size, height: size)
            .rotationEffect(.degrees(rotation))
            .shadow(color: tint.opacity(0.45), radius: 4)
    }
}

private struct MeSparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let halfWidth = rect.width / 2
        let halfHeight = rect.height / 2
        let pinchWidth = halfWidth * 0.16
        let pinchHeight = halfHeight * 0.16

        var path = Path()
        path.move(to: CGPoint(x: center.x, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: center.y),
            control: CGPoint(x: center.x + pinchWidth, y: center.y - pinchHeight)
        )
        path.addQuadCurve(
            to: CGPoint(x: center.x, y: rect.maxY),
            control: CGPoint(x: center.x + pinchWidth, y: center.y + pinchHeight)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: center.y),
            control: CGPoint(x: center.x - pinchWidth, y: center.y + pinchHeight)
        )
        path.addQuadCurve(
            to: CGPoint(x: center.x, y: rect.minY),
            control: CGPoint(x: center.x - pinchWidth, y: center.y - pinchHeight)
        )
        path.closeSubpath()
        return path
    }
}

private struct MeSignatureUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        let width = rect.width
        let height = rect.height
        var path = Path()
        path.move(to: CGPoint(x: width * 0.01, y: height * 0.58))
        path.addCurve(
            to: CGPoint(x: width * 0.99, y: height * 0.34),
            control1: CGPoint(x: width * 0.3, y: height * 1.0),
            control2: CGPoint(x: width * 0.7, y: height * 0.02)
        )
        return path
    }
}

// MARK: - 金币

// MARK: - 分区卡片

private struct MeSectionCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(OCTheme.gradient)
                    .frame(width: 3.5, height: 18)
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 50)

            content
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color(hex: 0x8A5A12).opacity(0.06), radius: 12, x: 0, y: 5)
    }
}

// MARK: - 装饰

private struct MeGoldShimmer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        GeometryReader { proxy in
            LinearGradient(
                colors: [
                    Color.clear,
                    Color(hex: 0xFFE7A8).opacity(0.22),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: 86)
            .rotationEffect(.degrees(16))
            .offset(x: phase ? proxy.size.width + 100 : -140, y: -30)
            .animation(
                reduceMotion ? nil : .linear(duration: 4.2).repeatForever(autoreverses: false),
                value: phase
            )
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion, !phase else { return }
            phase = true
        }
    }
}

private struct MeFloatingOrangeSlice: View {
    let size: CGFloat
    let baseRotation: Double
    let rotationDrift: Double
    let floatX: CGFloat
    let floatY: CGFloat
    let duration: Double
    let opacity: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        MeOrangeSlice(size: size)
            .opacity(opacity)
            .rotationEffect(.degrees(baseRotation + (phase ? rotationDrift : -rotationDrift)))
            .offset(x: phase ? floatX : -floatX, y: phase ? floatY : -floatY)
            .animation(
                reduceMotion ? nil : .easeInOut(duration: duration).repeatForever(autoreverses: true),
                value: phase
            )
            .onAppear {
                guard !reduceMotion, !phase else { return }
                phase = true
            }
    }
}

private struct MeOrangeSlice: View {
    var size: CGFloat

    var body: some View {
        Canvas { context, canvasSize in
            let rect = CGRect(origin: .zero, size: canvasSize)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let radius = min(rect.width, rect.height) / 2

            let rindRect = CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.fill(Path(ellipseIn: rindRect), with: .color(Color(hex: 0xF08A1E)))

            let pithRadius = radius * 0.93
            let pithRect = CGRect(
                x: center.x - pithRadius,
                y: center.y - pithRadius,
                width: pithRadius * 2,
                height: pithRadius * 2
            )
            context.fill(Path(ellipseIn: pithRect), with: .color(Color(hex: 0xFFE9C4)))

            let fleshRadius = radius * 0.8
            let fleshRect = CGRect(
                x: center.x - fleshRadius,
                y: center.y - fleshRadius,
                width: fleshRadius * 2,
                height: fleshRadius * 2
            )
            context.fill(
                Path(ellipseIn: fleshRect),
                with: .radialGradient(
                    Gradient(colors: [Color(hex: 0xFFD274), Color(hex: 0xFF9F25)]),
                    center: center,
                    startRadius: 0,
                    endRadius: fleshRadius
                )
            )

            let segmentCount = 10
            let step = 360.0 / Double(segmentCount)
            for index in 0..<segmentCount {
                let middle = (Double(index) + 0.5) * step
                let half = step / 2 - 2.0
                var wedge = Path()
                wedge.move(to: center)
                wedge.addArc(
                    center: center,
                    radius: fleshRadius * 0.9,
                    startAngle: .degrees(middle - half),
                    endAngle: .degrees(middle + half),
                    clockwise: false
                )
                wedge.closeSubpath()
                context.fill(
                    wedge,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(hex: 0xFFB13D).opacity(0.95),
                            Color(hex: 0xFF8A1E).opacity(0.95)
                        ]),
                        startPoint: center,
                        endPoint: CGPoint(
                            x: center.x + fleshRadius,
                            y: center.y + fleshRadius
                        )
                    )
                )
            }

            var shine = Path()
            shine.addArc(
                center: center,
                radius: fleshRadius * 0.92,
                startAngle: .degrees(205),
                endAngle: .degrees(255),
                clockwise: false
            )
            context.stroke(
                shine,
                with: .color(Color.white.opacity(0.32)),
                lineWidth: max(1, radius * 0.035)
            )

            let coreSize = radius * 0.06
            let coreRect = CGRect(
                x: center.x - coreSize / 2,
                y: center.y - coreSize / 2,
                width: coreSize,
                height: coreSize
            )
            context.fill(
                Path(ellipseIn: coreRect),
                with: .color(Color(hex: 0xFFE9C4).opacity(0.8))
            )
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 交互样式

private struct MeAppearModifier: ViewModifier {
    let appeared: Bool
    let index: Int
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 18)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.55).delay(Double(index) * 0.06),
                value: appeared
            )
    }
}

extension View {
    func meAppear(_ appeared: Bool, index: Int, reduceMotion: Bool) -> some View {
        modifier(MeAppearModifier(appeared: appeared, index: index, reduceMotion: reduceMotion))
    }

    func meNavigationBarVisible() -> some View {
        toolbar(.visible, for: .navigationBar)
    }
}
