import SwiftUI

/// 我的：头像 / 昵称 / 橘子号、钱包、常用入口。
struct MeView: View {
    @EnvironmentObject private var app: AppState

    private var me: User? { app.me }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                profileHeader
                walletCard
                assetSection
                accountSection
                moreSection
                Text("橘子聊 v\(AppInfo.shortVersion)")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.tertiaryText)
                    .padding(.vertical, 12)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(OCTheme.background)
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await app.refreshMe() }
        .task { await app.refreshMe() }
    }

    private var profileHeader: some View {
        NavigationLink {
            EditProfileView()
        } label: {
            HStack(spacing: 14) {
                OCAvatar(
                    url: me?.avatar,
                    size: 64,
                    corner: 20,
                    name: me?.displayName ?? "",
                    vipLevel: me?.effectiveVipLevel ?? 0,
                    pretty: me?.isPretty ?? false
                )
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(me?.displayName ?? "橘子用户")
                            .font(.system(size: 18, weight: .semibold))
                            .ocNameStyle(vipLevel: me?.effectiveVipLevel ?? 0, pretty: me?.isPretty ?? false)
                            .lineLimit(1)
                        if let level = me?.effectiveVipLevel, level > 0 {
                            OCTag(text: app.vipName(for: level))
                        }
                    }
                    Text(orangeLine)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    if let signature = me?.signature,
                       !signature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(signature)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.tertiaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .ocCardStyle()
        }
        .buttonStyle(.plain)
    }

    private var orangeLine: String {
        let orange = me?.orangeNumber ?? ""
        return orange.isEmpty ? "点击完善个人资料" : "橘子号 \(orange)"
    }

    private var walletCard: some View {
        NavigationLink {
            WalletView()
        } label: {
            HStack(spacing: 14) {
                OCIconTile(icon: "dollarsign.circle.fill", tint: OCTheme.coin, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text("橘子币")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                    Text(Formatters.coins(me?.coinBalance ?? 0))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(OCTheme.text)
                }
                Spacer(minLength: 6)
                Text("钱包")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .ocCardStyle()
        }
        .buttonStyle(.plain)
    }

    private var assetSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            OCListHeader(title: "资产与商城")
            OCSectionCard {
                VStack(spacing: 0) {
                    NavigationLink { WalletView() } label: {
                        OCIconRow(icon: "creditcard.fill", tint: OCTheme.coin, title: "橘子币钱包") {
                            Text(Formatters.coins(me?.coinBalance ?? 0))
                                .font(.system(size: 13))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { RechargeView() } label: {
                        OCIconRow(icon: "plus.circle.fill", tint: OCTheme.primary, title: "充值橘子币")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { PrettyIdShopView() } label: {
                        OCIconRow(icon: "number.circle.fill", tint: OCTheme.pretty, title: "靓号商城")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { VipShopView() } label: {
                        OCIconRow(icon: "crown.fill", tint: OCTheme.gold, title: "会员商城")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { FavoritesView() } label: {
                        OCIconRow(icon: "star.fill", tint: OCTheme.warning, title: "我的收藏")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { MyQRCodeView() } label: {
                        OCIconRow(icon: "qrcode", title: "我的二维码")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { MeInviteView() } label: {
                        OCIconRow(icon: "gift.fill", tint: OCTheme.gold, title: "邀请好友")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            OCListHeader(title: "账号与资料")
            OCSectionCard {
                VStack(spacing: 0) {
                    NavigationLink { EditProfileView() } label: {
                        OCIconRow(icon: "person.text.rectangle.fill", title: "编辑个人信息")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { PermissionsPrivacyView() } label: {
                        OCIconRow(icon: "lock.shield.fill", tint: OCTheme.primary, title: "权限与隐私")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { AccountSwitchView() } label: {
                        OCIconRow(icon: "arrow.triangle.2.circlepath", tint: OCTheme.primary, title: "切换账号")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { HelpFeedbackView() } label: {
                        OCIconRow(icon: "questionmark.circle.fill", tint: OCTheme.secondaryText, title: "帮助与反馈")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { SettingsView() } label: {
                        OCIconRow(icon: "gearshape.fill", tint: OCTheme.secondaryText, title: "设置")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            OCListHeader(title: "更多")
            OCSectionCard {
                VStack(spacing: 0) {
                    NavigationLink { AboutView() } label: {
                        OCIconRow(icon: "info.circle.fill", tint: OCTheme.secondaryText, title: "关于橘子聊") {
                            Text(AppInfo.versionLine)
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.tertiaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { UserAgreementView() } label: {
                        OCIconRow(icon: "doc.text.fill", tint: OCTheme.secondaryText, title: "用户协议")
                    }
                    .buttonStyle(.plain)
                    OCDivider()
                    NavigationLink { PrivacyPolicyView() } label: {
                        OCIconRow(icon: "hand.raised.fill", tint: OCTheme.secondaryText, title: "隐私政策")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// 关于页：版本号与协议入口。
struct AboutView: View {
    @State private var legalDocument: LegalDocument?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                OCLogo(size: 84)
                    .padding(.top, 16)
                VStack(spacing: 6) {
                    Text("橘子聊")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Text("版本 \(AppInfo.versionLine)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                OCSectionCard {
                    VStack(spacing: 0) {
                        rowLink("用户协议", document: .userAgreement)
                        OCDivider()
                        rowLink("隐私政策", document: .privacyPolicy)
                    }
                }
                Text("© 橘子聊")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
                    .padding(.top, 8)
            }
            .padding(16)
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
            OCIconRow(icon: "doc.text.fill", tint: OCTheme.secondaryText, title: title)
        }
        .buttonStyle(.plain)
    }
}