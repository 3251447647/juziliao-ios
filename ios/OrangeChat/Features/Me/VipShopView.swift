import SwiftUI
import Foundation

@MainActor
struct VipShopView: View {
    @EnvironmentObject private var app: AppState

    @State private var shop: ShopResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var selectedLevel: VipLevel?
    @State private var showConfirm = false
    @State private var buyingLevel: Int?
    @State private var passwordTarget: VipLevel?
    @State private var showPaymentPasswordSetup = false
    @State private var paymentPassword = ""
    @State private var passwordError: String?
    @State private var submittingPassword = false

    private var headerTextColor: Color { Color(hex: 0x5B3B00) }

    private var options: [VipLevel] {
        let source: [VipLevel]
        if let shop {
            source = shop.vipOptions
        } else {
            source = app.publicConfig?.vipLevels ?? []
        }
        return source
            .filter { $0.isEnabled }
            .sorted { lhs, rhs in
                if lhs.sortKey != rhs.sortKey { return lhs.sortKey < rhs.sortKey }
                return lhs.level < rhs.level
            }
    }

    private var coins: Int {
        if let coins = app.me?.coins {
            return coins
        }
        return shop?.coins ?? 0
    }

    private var currentLevel: Int {
        app.me?.effectiveVipLevel ?? 0
    }

    private var confirmTitle: String {
        guard let selectedLevel else { return "开通会员" }
        return "开通\(selectedLevel.name)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard
                benefitGuide

                if loading && shop == nil {
                    OCLoadingView()
                        .padding(.top, 30)
                } else if let errorText, shop == nil {
                    OCErrorView(message: errorText) {
                        Task { await load(showLoading: true) }
                    }
                    .padding(.top, 20)
                } else if options.isEmpty {
                    OCEmptyState(icon: "crown", title: "暂无可开通的会员")
                        .padding(.top, 30)
                } else {
                    VStack(spacing: 10) {
                        ForEach(options) { option in
                            levelCard(option)
                        }
                    }
                    .padding(.horizontal, 14)
                }

                Spacer(minLength: 30)
            }
            .padding(.bottom, 24)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("会员商城")
        .ocHidesTabBar()
        .refreshable {
            await load()
        }
        .task {
            await load(showLoading: shop == nil)
        }
        .alert(confirmTitle, isPresented: $showConfirm, presenting: selectedLevel) { option in
            Button("开通") {
                beginBuy(option)
            }
            Button("取消", role: .cancel) {}
        } message: { option in
            Text("确认花费 \(option.priceCoins) 橘子币开通 \(option.durationDays) 天\(vipDisplayName(option))？")
        }
        .sheet(item: $passwordTarget) { option in
            OCPaymentPasswordPrompt(
                title: paymentTitle(for: option),
                summary: "确认花费 \(option.priceCoins) 橘子币开通 \(option.durationDays) 天\(vipDisplayName(option))？",
                password: $paymentPassword,
                errorText: passwordError,
                submitting: submittingPassword,
                onCancel: { passwordTarget = nil },
                onConfirm: { buy(option) }
            )
        }
        .navigationDestination(isPresented: $showPaymentPasswordSetup) {
            EditProfileView(initialAccountSheet: .paymentPassword)
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(headerTextColor)
                Text("橘子会员")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(headerTextColor)
            }

            Text("余额 \(Format.coins(coins)) 橘子币")
                .font(.system(size: 12))
                .foregroundColor(headerTextColor.opacity(0.85))

            if currentLevel > 0 {
                HStack(spacing: 6) {
                    OCVipBadge(level: currentLevel, height: 15)
                    Text("当前 \(app.vipName(for: currentLevel)) · \(vipToneName(currentLevel))昵称")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(headerTextColor)
                }
                .padding(.top, 4)
            } else {
                Text("等级徽章 · 专属昵称色 · 好友/群上限提升")
                    .font(.system(size: 12))
                    .foregroundColor(headerTextColor)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        .background(OCTheme.goldGradient)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    private var benefitGuide: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "crown.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(OCTheme.goldDeep)
                    Text("会员尊享权益")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                }

                guideRow(
                    icon: "seal.fill",
                    color: Color(hex: 0x63B84A),
                    title: "等级徽章",
                    detail: "会员专属动态徽章，首页、通讯录、聊天与资料页同步展示。"
                )
                guideRow(
                    icon: "star.fill",
                    color: Color(hex: 0x2B5CA8),
                    title: "专属昵称色",
                    detail: "Lv1 绿、Lv2 蓝、Lv3 红、Lv4 黑金；靓号红色优先，可与会员标识同时展示。"
                )
                guideRow(
                    icon: "sparkles",
                    color: OCTheme.goldDeep,
                    title: "双标识同显",
                    detail: "会员徽章与靓号标识可同时展示，互不遮挡。"
                )
                guideRow(
                    icon: "person.2.fill",
                    color: OCTheme.primaryDark,
                    title: "好友与群上限",
                    detail: limitGuideText
                )
                guideRow(
                    icon: "bolt.fill",
                    color: Color(hex: 0x8A5A12),
                    title: "优先体验",
                    detail: "新功能与活动优先开放体验，具体以站内通知为准。"
                )
            }
            .padding(16)
        }
        .padding(.horizontal, 14)
    }

    private func guideRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.13))
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var limitGuideText: String {
        guard let limit = options
            .compactMap({ app.publicConfig?.membershipLimit(for: $0.level) })
            .max(by: { $0.level < $1.level }) else {
            return "按会员等级提升好友数量、可建群数量与群成员上限。"
        }
        var parts: [String] = []
        if let friend = limit.friendLimit, friend > 0 {
            parts.append("好友 \(friend) 人")
        }
        if let count = limit.normalGroupCount, count > 0 {
            parts.append("普通群 \(count) 个")
        }
        if let member = limit.normalGroupMemberLimit, member > 0 {
            parts.append("普通群成员 \(member) 人")
        }
        if parts.isEmpty {
            return "按会员等级提升好友数量、可建群数量与群成员上限。"
        }
        return "最高可享" + parts.joined(separator: " · ") + "，各等级以下方权益为准。"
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

    private func levelCard(_ option: VipLevel) -> some View {
        let ownsLevel = currentLevel >= option.level
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                OCVipBadge(level: option.level, height: 17)
                Text(vipDisplayName(option))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(option.priceCoins) 币 / \(option.durationDays) 天")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.gold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(curatedBenefits(option), id: \.self) { benefit in
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(OCTheme.primary)
                        Text(benefit)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
            }
            .padding(.top, 10)

            if let limit = app.publicConfig?.membershipLimit(for: option.level) {
                let summary = limitSummary(limit)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(OCTheme.goldDeep)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 7)
                }
            }

            HStack(spacing: 8) {
                Text(ownsLevel ? "已拥有该等级权益" : "解锁更多权益")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 8)
                Button {
                    guard buyingLevel == nil else { return }
                    selectedLevel = option
                    showConfirm = true
                } label: {
                    Text(buyingLevel == option.level ? "开通中…" : (currentLevel > 0 ? "续费" : "开通"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(headerTextColor)
                        .padding(.horizontal, 18)
                        .frame(height: 32)
                        .background(OCTheme.goldGradient)
                        .clipShape(Capsule())
                        .opacity(buyingLevel == nil || buyingLevel == option.level ? 1 : 0.5)
                }
                .buttonStyle(.plain)
                .disabled(buyingLevel != nil)
            }
            .padding(.top, 12)
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func curatedBenefits(_ option: VipLevel) -> [String] {
        /* 权益以后台配置为准；未配置时才用内置文案兜底。 */
        let configured = option.benefitList
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !configured.isEmpty { return configured }
        return [
            "会员专属徽章",
            "\(vipToneName(option.level))昵称",
            "好友与群上限提升"
        ]
    }

    private func limitSummary(_ limit: MembershipLimit) -> String {
        var parts: [String] = []
        if let friend = limit.friendLimit, friend > 0 { parts.append("好友 \(friend) 人") }
        if let count = limit.normalGroupCount, count > 0 { parts.append("普通群 \(count) 个") }
        if let member = limit.normalGroupMemberLimit, member > 0 { parts.append("群成员 \(member) 人") }
        if let count = limit.superGroupCount, count > 0 { parts.append("超级群 \(count) 个") }
        if let count = limit.supremeGroupCount, count > 0 { parts.append("至尊群 \(count) 个") }
        return parts.isEmpty ? "" : parts.joined(separator: " · ")
    }

    private func load(showLoading: Bool = false) async {
        if showLoading {
            loading = true
        }
        defer { loading = false }
        await app.loadPublicConfig()
        do {
            let response: ShopResponse = try await APIClient.shared.fetchShop()
            shop = response
            app.updateCoins(response.coins)
            errorText = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if shop == nil {
                await app.loadPublicConfig(force: true)
                if options.isEmpty { errorText = error.message }
            }
        } catch {
            if shop == nil {
                await app.loadPublicConfig(force: true)
                if options.isEmpty { errorText = "网络异常，请稍后重试" }
            }
        }
    }

    private func buy(_ option: VipLevel) {
        guard buyingLevel == nil, passwordTarget != nil else { return }
        let password = paymentPassword
        guard password.count == 6 else {
            passwordError = "请输入 6 位支付密码"
            return
        }
        buyingLevel = option.level
        submittingPassword = true
        passwordError = nil
        Task {
            do {
                _ = try await app.purchaseVip(level: option.level, paymentPassword: password)
                buyingLevel = nil
                submittingPassword = false
                passwordTarget = nil
                app.showToast("开通成功")
                await load()
            } catch let error as ApiError {
                buyingLevel = nil
                submittingPassword = false
                switch error.code {
                case "PAYMENT_PASSWORD_INVALID":
                    passwordError = "支付密码错误，请重试"
                case "PAYMENT_PASSWORD_NOT_SET":
                    passwordTarget = nil
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        showPaymentPasswordSetup = true
                    }
                case "INSUFFICIENT_COINS":
                    passwordTarget = nil
                    app.showToast("橘子币不足，请先获取橘子币")
                default:
                    passwordTarget = nil
                    app.showToast(error.message)
                }
            } catch {
                buyingLevel = nil
                submittingPassword = false
                passwordTarget = nil
                app.showToast("网络异常，请稍后重试")
            }
        }
    }

    /// 弹出支付密码弹窗；未设置密码时不发起请求。
    private func beginBuy(_ option: VipLevel) {
        guard buyingLevel == nil else { return }
        guard app.me?.hasPaymentPasswordSet ?? false else {
            // 等确认 alert 退场后再推「编辑资料 - 支付密码」，避免两个 presentation 冲突。
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                showPaymentPasswordSetup = true
            }
            return
        }
        paymentPassword = ""
        passwordError = nil
        // 等确认 alert 退场后再拉起密码弹窗，避免两个 presentation 冲突。
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            passwordTarget = option
        }
    }

    private func paymentTitle(for option: VipLevel) -> String {
        let name = vipDisplayName(option)
        return name == "会员" ? "开通会员" : "开通\(name)"
    }

    /// 等级名称一律取后台配置；配置缺失或名称为空时回退「会员」。
    private func vipDisplayName(_ option: VipLevel) -> String {
        let name = option.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? app.vipName(for: option.level) : name
    }
}

/// 商城购买支付密码弹窗：与红包/转账共用同一个 6 位支付密码。
struct OCPaymentPasswordPrompt: View {
    let title: String
    let summary: String
    @Binding var password: String
    var errorText: String?
    var submitting: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                Button("取消") {
                    onCancel()
                }
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
                .disabled(submitting)
            }

            Text(summary)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Text("输入 6 位支付密码")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.text)

            SecureField("6 位数字", text: $password)
                .keyboardType(.numberPad)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .frame(height: 54)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: password) { value in
                    let digits = String(value.filter { $0.isNumber }.prefix(6))
                    if digits != value {
                        password = digits
                    }
                }

            if let errorText {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            OCPrimaryButton(
                title: "确认支付",
                loading: submitting,
                enabled: password.count == 6 && !submitting
            ) {
                onConfirm()
            }

            Text("支付密码用于验证橘子币消费，可在「编辑资料 - 支付密码」中修改。")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(20)
        .background(OCTheme.background.ignoresSafeArea())
        .presentationDetents([.height(380)])
    }
}
