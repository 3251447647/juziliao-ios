import SwiftUI

/// 会员商城：与 Android `VipShopScreen` 的 LazyColumn 逐项对齐。
///
/// item 顺序：vip-header（金色渐变头图：图标 + 橘子会员 + 余额 + 当前会员/开通提示）
/// → vip-benefits（会员专属权益卡：4 行图标 + 勾选）
/// → vip-{level} 等级卡（徽章 + 名称 + 价格 → 权益勾选 → 描述 → 底部「续费/开通」胶囊）
/// → vip-empty（无可开通等级）→ 20 底部间隔。
struct VipShopView: View {
    @EnvironmentObject private var app: AppState

    @State private var levels: [VipLevel] = []
    @State private var coins = 0
    @State private var loading = true
    @State private var errorText: String?
    @State private var selected: VipLevel?
    @State private var pendingLevel: VipLevel?
    @State private var showPasswordPrompt = false
    @State private var showSetupPassword = false
    @State private var password = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var passwordError: String?
    @State private var setupError: String?
    @State private var submitting = false
    @State private var showConfirm = false

    private struct ShopPayload: Decodable {
        var coins: Int = 0
        var vipLevels: [VipLevel] = []

        private enum CodingKeys: String, CodingKey { case coins, vipLevels }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            coins = ((try? c.decodeIfPresent(Int.self, forKey: .coins)) ?? nil) ?? 0
            vipLevels = ((try? c.decodeIfPresent([VipLevel].self, forKey: .vipLevels)) ?? nil) ?? []
        }
    }

    private struct PurchasePayload: Decodable {
        var user: User?
        var coins: Int?
    }

    private var currentLevel: Int { app.me?.effectiveVipLevel ?? 0 }

    private let benefitItems: [(icon: String, label: String)] = [
        ("sparkles", "专属等级徽章"),
        ("paintpalette.fill", "等级昵称色"),
        ("person.2.fill", "好友与群人数上限提升"),
        ("headphones", "专属客服")
    ]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if loading && levels.isEmpty {
                    OCLoadingView().padding(.top, 60)
                } else if let errorText, levels.isEmpty {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 40)
                } else {
                    headerCard
                    benefitsCard

                    if levels.isEmpty {
                        OCEmptyState(icon: "crown.fill", title: "暂无可开通的会员")
                            .frame(height: 260)
                    } else {
                        ForEach(levels) { level in
                            levelCard(level)
                        }
                    }
                    Color.clear.frame(height: 20)
                }
            }
        }
        .background(OCTheme.background)
        .navigationTitle("会员商城")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .confirmationDialog(
            confirmTitle,
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button("开通") { beginPayment() }
            Button("取消", role: .cancel) { selected = nil }
        } message: {
            Text(confirmMessage)
        }
        .alert("输入支付密码", isPresented: $showPasswordPrompt) {
            SecureField("6 位支付密码", text: $password)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("确认支付") { confirmPurchase() }
        } message: {
            if let passwordError {
                Text(passwordError)
            } else {
                Text(payMessage)
            }
        }
        .alert("设置支付密码", isPresented: $showSetupPassword) {
            SecureField("6 位数字支付密码", text: $newPassword)
                .keyboardType(.numberPad)
            SecureField("再次输入", text: $confirmPassword)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("设置并开通") { setupAndPurchase() }
        } message: {
            if let setupError {
                Text(setupError)
            } else {
                Text("开通会员需要先设置 6 位数字支付密码，设置后仅用于站内消费验证。")
            }
        }
    }

    // MARK: - vip-header

    /// 金色渐变头图（圆角 18、20/20 内边距）：图标 + 「橘子会员」16 Bold → 6 → 余额 12
    /// → 10 → 已有会员显示徽章 + 「当前会员」/ 否则开通提示。
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 20))
                    .foregroundColor(OCTheme.goldInk)
                Text("橘子会员")
                    .font(OCFont.bold(16))
                    .foregroundColor(OCTheme.goldInk)
                Spacer(minLength: 0)
            }

            Color.clear.frame(height: 6)
            Text("余额 \(coins) 橘子币")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.goldInk.opacity(0.85))

            Color.clear.frame(height: 10)
            HStack(spacing: 6) {
                if currentLevel > 0 {
                    OCVipBadge(level: currentLevel)
                    Text("当前会员")
                        .font(OCFont.medium(12))
                        .foregroundColor(OCTheme.goldInk)
                } else {
                    Text("开通会员，点亮等级昵称色与专属徽章")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.goldInk)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.goldVerticalGradient)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(14)
    }

    // MARK: - vip-benefits

    /// 会员专属权益卡：圆角 16、14/4 外边距、16 内边距：标题行（17 金星 + 6 + 15 SemiBold）
    /// → 4 → 副标题 11 → 10 → 4 行权益（30 圆角 10 橙奶油图标 + 10 + 13 文案 + 14 金勾）。
    private var benefitsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 17))
                    .foregroundColor(OCTheme.gold)
                Text("会员专属权益")
                    .font(OCFont.semibold(15))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
            }
            Color.clear.frame(height: 4)
            Text("等级越高，身份标识与人数上限越尊贵")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 10)

            ForEach(Array(benefitItems.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(OCTheme.orangeSoft)
                        Image(systemName: item.icon)
                            .font(.system(size: 16))
                            .foregroundColor(OCTheme.orange)
                    }
                    .frame(width: 30, height: 30)
                    Text(item.label)
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "checkmark")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.gold)
                }
                .padding(.vertical, 4)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    // MARK: - vip-{level}

    /// 等级卡：徽章 + 6 + 16 SemiBold 名称 + 价格「N 币 / N 天」13 Medium 金
    /// → 10 → 权益勾选行（13 橙勾 + 5 + 12）→ 描述 → 12 → 底部「续费/开通」胶囊。
    private func levelCard(_ level: VipLevel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                OCVipBadge(level: level.level)
                Text(level.name.isEmpty ? "会员" : level.name)
                    .font(OCFont.semibold(16))
                    .foregroundColor(OCTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(level.priceCoins) 币 / \(level.durationDays) 天")
                    .font(OCFont.medium(13))
                    .foregroundColor(OCTheme.gold)
            }

            Color.clear.frame(height: 10)
            ForEach(Array(displayBenefits(level).enumerated()), id: \.offset) { _, label in
                HStack(spacing: 5) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.orange)
                    Text(label)
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }

            if !level.descriptionText.isEmpty {
                Color.clear.frame(height: 6)
                Text(level.descriptionText)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Color.clear.frame(height: 12)
            HStack(spacing: 0) {
                Text(currentLevel >= level.level ? "已拥有该等级权益" : "解锁更多权益")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
                Button {
                    guard level.isEnabled else { return }
                    selected = level
                    showConfirm = true
                } label: {
                    Text(currentLevel > 0 ? "续费" : "开通")
                        .font(OCFont.semibold(13))
                        .foregroundColor(OCTheme.goldInk)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 7)
                        .background(OCTheme.goldGradient)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!level.isEnabled)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    /// 旧版后台文案统一映射到当前会员权益说法（对齐 Android `displayBenefit`）。
    private func displayBenefits(_ level: VipLevel) -> [String] {
        level.benefits.compactMap { raw in
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            switch text {
            case "金色昵称": return "等级昵称色"
            case "专属标识": return "专属等级徽章"
            case "至尊标识": return "至尊等级徽章"
            case "至尊群特权": return "群人数与好友上限提升"
            default:
                if text.range(of: "^V\\d\\s*标识$", options: .regularExpression) != nil {
                    return text.replacingOccurrences(of: "标识", with: "等级徽章")
                }
                return text
            }
        }
    }

    private var confirmTitle: String {
        guard let level = selected else { return "开通会员" }
        return "开通\(level.name.isEmpty ? "会员" : level.name)"
    }

    private var confirmMessage: String {
        guard let level = selected else { return "" }
        return "确认花费 \(level.priceCoins) 橘子币开通 \(level.durationDays) 天\(level.name.isEmpty ? "会员" : level.name)？"
    }

    private var payMessage: String {
        guard let level = pendingLevel ?? selected else { return "" }
        return "确认花费 \(level.priceCoins) 橘子币开通 \(level.durationDays) 天\(level.name.isEmpty ? "会员" : level.name)。"
    }

    // MARK: - 数据

    private func load() async {
        loading = levels.isEmpty
        await app.loadPublicConfig()
        if let config = app.publicConfig, !config.vipLevels.isEmpty {
            levels = config.vipLevels.sorted { $0.sortOrder < $1.sortOrder }
            coins = app.me?.coinBalance ?? 0
            errorText = nil
            loading = false
            return
        }
        do {
            let shop: ShopPayload = try await APIClient.shared.get("/shop")
            levels = shop.vipLevels.sorted { $0.sortOrder < $1.sortOrder }
            coins = shop.coins
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }

    private func beginPayment() {
        guard let level = selected else { return }
        pendingLevel = level
        password = ""
        passwordError = nil
        let needsSetup = app.me?.hasPaymentPasswordSet != true
        if needsSetup {
            newPassword = ""
            confirmPassword = ""
            setupError = nil
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 260_000_000)
            if needsSetup {
                showSetupPassword = true
            } else {
                showPasswordPrompt = true
            }
        }
    }

    private func confirmPurchase() {
        guard let level = pendingLevel, !submitting else { return }
        guard Validators.paymentPassword(password) == nil else {
            passwordError = "请输入 6 位支付密码"
            return
        }
        purchase(level, password: password)
    }

    private func purchase(_ level: VipLevel, password: String?) {
        guard !submitting else { return }
        submitting = true
        var body: APIClient.JSONBody = ["level": level.level]
        if let password, !password.isEmpty { body["paymentPassword"] = password }
        Task {
            do {
                let result: PurchasePayload = try await APIClient.shared.post("/shop/vip", body: body)
                if let user = result.user {
                    app.applyUser(user)
                } else if let newCoins = result.coins {
                    app.updateCoins(newCoins)
                }
                if let newCoins = result.coins { coins = newCoins }
                await app.refreshMe()
                showPasswordPrompt = false
                app.showToast("开通成功")
            } catch {
                let message = OCPageError.text(of: error)
                let code = (error as? APIClientError)?.code ?? ""
                if code == "PAYMENT_PASSWORD_NOT_SET" {
                    showPasswordPrompt = false
                    newPassword = ""
                    confirmPassword = ""
                    setupError = nil
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 260_000_000)
                        showSetupPassword = true
                    }
                } else if message.contains("支付密码") {
                    passwordError = message
                } else {
                    app.showToast(message)
                }
            }
            submitting = false
        }
    }

    private func setupAndPurchase() {
        guard let level = pendingLevel, !submitting else { return }
        guard Validators.paymentPassword(newPassword) == nil else {
            setupError = "支付密码必须为 6 位数字"
            return
        }
        guard newPassword == confirmPassword else {
            setupError = "两次输入的支付密码不一致"
            return
        }
        submitting = true
        let value = newPassword
        Task {
            do {
                let _: PaymentPasswordResponse = try await APIClient.shared.post(
                    "/me/payment-password",
                    body: ["newPassword": value]
                )
                await app.refreshMe()
                showSetupPassword = false
                submitting = false
                purchase(level, password: value)
            } catch {
                setupError = OCPageError.text(of: error)
                submitting = false
            }
        }
    }
}