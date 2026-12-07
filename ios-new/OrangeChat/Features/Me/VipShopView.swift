import SwiftUI

/// 会员商城：等级列表与购买（橘子币支付，需支付密码）。
struct VipShopView: View {
    @EnvironmentObject private var app: AppState

    @State private var levels: [VipLevel] = []
    @State private var coins = 0
    @State private var loading = true
    @State private var errorText: String?
    @State private var selected: VipLevel?
    @State private var pendingLevel: VipLevel?
    @State private var showPasswordPrompt = false
    @State private var password = ""
    @State private var submitting = false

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

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                balanceBar
                if loading && levels.isEmpty {
                    OCLoadingView()
                } else if let errorText, levels.isEmpty {
                    OCErrorView(message: errorText, retry: { Task { await load() } })
                } else if levels.isEmpty {
                    OCEmptyState(icon: "crown", title: "暂无可购买的会员")
                } else {
                    ForEach(levels) { level in
                        levelCard(level)
                    }
                }
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("会员商城")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .confirmationDialog(
            "将扣除 \(Formatters.coins(selected?.priceCoins ?? 0)) 橘子币，有效期 \(selected?.durationDays ?? 0) 天。",
            isPresented: Binding(
                get: { selected != nil },
                set: { if !$0 { selected = nil } }
            ),
            titleVisibility: .visible,
            presenting: selected
        ) { level in
            Button("确认购买") { buy(level) }
            Button("取消", role: .cancel) {}
        } title: { level in
            Text("开通\(level.name.isEmpty ? "会员" : level.name)")
        }
        .alert("输入支付密码", isPresented: $showPasswordPrompt) {
            SecureField("6 位支付密码", text: $password)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("确认支付") {
                if let level = pendingLevel {
                    purchase(level, password: password)
                }
            }
        } message: {
            Text("购买会员需要验证支付密码")
        }
    }

    private var balanceBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "dollarsign.circle.fill")
                .foregroundColor(OCTheme.coin)
            Text("我的橘子币")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 8)
            Text(Formatters.coins(coins))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(OCTheme.text)
            NavigationLink {
                WalletView()
            } label: {
                Text("去充值")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .ocCardStyle()
    }

    private func levelCard(_ level: VipLevel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "crown.fill")
                    .foregroundColor(level.level > 0 ? OCTheme.gold : OCTheme.tertiaryText)
                Text(level.name.isEmpty ? "VIP\(level.level)" : level.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.goldText)
                if level.level == currentLevel {
                    OCTag(text: "当前")
                }
                Spacer(minLength: 6)
                if level.priceCoins > 0 {
                    Text("\(Formatters.coins(level.priceCoins)) 币")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(OCTheme.goldText)
                } else {
                    Text("免费")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }

            if level.durationDays > 0 {
                Text("有效期 \(level.durationDays) 天")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if !level.descriptionText.isEmpty {
                Text(level.descriptionText)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if !level.benefits.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(level.benefits.prefix(6).enumerated()), id: \.offset) { item in
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(OCTheme.gold)
                            Text(item.element)
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.text)
                        }
                    }
                }
            }

            HStack {
                Spacer(minLength: 0)
                Button {
                    selected = level
                } label: {
                    Text(level.level == currentLevel ? "续费" : "购买")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 22)
                        .frame(height: 32)
                        .background(level.isEnabled ? OCTheme.goldGradient : LinearGradient(
                            colors: [OCTheme.skeletonStrong, OCTheme.skeletonWeak],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!level.isEnabled)
            }
        }
        .padding(16)
        .background(OCTheme.cream)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func load() async {
        loading = true
        if let config = app.publicConfig, !config.vipLevels.isEmpty {
            levels = config.vipLevels.sorted { $0.sortOrder < $1.sortOrder }
            coins = app.me?.coinBalance ?? 0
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

    private func buy(_ level: VipLevel) {
        password = ""
        let needsPassword = app.me?.hasPaymentPasswordSet ?? false
        if !needsPassword {
            purchase(level, password: nil)
            return
        }
        pendingLevel = level
        showPasswordPrompt = true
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
                app.showToast("开通成功")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }
}