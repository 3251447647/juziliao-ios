import SwiftUI

/// 钱包：余额、充值、提现、流水。
struct WalletView: View {
    @EnvironmentObject private var app: AppState

    @State private var coins = 0
    @State private var transactions: [WalletTransaction] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var showRecharge = false
    @State private var showWithdraw = false

    private let pageSize = 20

    private var rechargeEnabled: Bool {
        let config = app.publicConfig
        return (config?.walletRechargeEnabled ?? false) && (config?.recharge?.enabled ?? false)
    }

    private var withdrawEnabled: Bool {
        app.publicConfig?.walletWithdrawEnabled ?? false
    }

    private var minWithdraw: Int {
        app.publicConfig?.minWithdrawAmount ?? 0
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                balanceCard
                actionButtons
                listSection
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("钱包")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await loadFirstPage() }
        .task { await loadFirstPage() }
        .sheet(isPresented: $showRecharge) {
            RechargeSheet { newCoins in
                showRecharge = false
                if let newCoins { applyCoins(newCoins) }
                Task { await loadFirstPage() }
            }
        }
        .sheet(isPresented: $showWithdraw) {
            WithdrawSheet(coins: coins, minAmount: minWithdraw) {
                showWithdraw = false
                Task { await loadFirstPage() }
            }
        }
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("橘子币余额")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.85))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Formatters.coins(coins))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.white)
                Text("币")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.85))
            }
            Text("可用于会员、靓号、红包与转账")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(OCTheme.gradient)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button {
                if rechargeEnabled {
                    showRecharge = true
                } else {
                    app.showToast("充值功能暂未开放")
                }
            } label: {
                Text("充值")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(OCTheme.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                if withdrawEnabled {
                    showWithdraw = true
                } else {
                    app.showToast("提现功能暂未开放")
                }
            } label: {
                Text("提现")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(OCTheme.primary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var listSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            OCListHeader(title: "收支明细")
            OCSectionCard {
                if loading && transactions.isEmpty {
                    OCLoadingView()
                } else if let errorText, transactions.isEmpty {
                    OCErrorView(message: errorText, retry: { Task { await loadFirstPage() } })
                } else if transactions.isEmpty {
                    OCEmptyState(icon: "list.bullet.rectangle", title: "暂无收支记录")
                } else {
                    VStack(spacing: 0) {
                        ForEach(transactions) { item in
                            transactionRow(item)
                            OCDivider()
                        }
                        if hasMore {
                            Button {
                                Task { await loadMore() }
                            } label: {
                                Text(loadingMore ? "加载中…" : "加载更多")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(OCTheme.primary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                            }
                            .buttonStyle(.plain)
                            .disabled(loadingMore)
                        }
                    }
                }
            }
        }
    }

    private func transactionRow(_ item: WalletTransaction) -> some View {
        HStack(spacing: 12) {
            OCIconTile(
                icon: item.isIncome ? "arrow.down.left.circle.fill" : "arrow.up.right.circle.fill",
                tint: item.isIncome ? OCTheme.success : OCTheme.danger,
                size: 32
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title.isEmpty ? typeTitle(item.type) : item.title)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(Formatters.messageSeparator(item.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            Spacer(minLength: 8)
            Text(item.isIncome ? "+\(Formatters.coins(item.amount))" : Formatters.coins(item.amount))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(item.isIncome ? OCTheme.success : OCTheme.danger)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 60)
    }

    private func typeTitle(_ type: String) -> String {
        switch type {
        case "recharge": return "充值"
        case "withdraw": return "提现"
        case "transfer": return "转账"
        case "red_packet": return "红包"
        case "gift": return "礼物"
        case "vip": return "会员"
        case "pretty": return "靓号"
        case "checkin": return "签到奖励"
        case "invite": return "邀请奖励"
        default: return "橘子币变动"
        }
    }

    private func applyCoins(_ value: Int) {
        coins = max(0, value)
        app.updateCoins(coins)
    }

    private func loadFirstPage() async {
        loading = transactions.isEmpty
        do {
            let wallet: Wallet = try await APIClient.shared.get(Endpoints.Path.wallet)
            let items = wallet.transactions
            if items.count > pageSize {
                transactions = Array(items.prefix(pageSize))
                hasMore = true
            } else {
                transactions = items
                hasMore = false
            }
            applyCoins(wallet.coins)
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, let last = transactions.last else { return }
        loadingMore = true
        do {
            let page: WalletTransactionsPage = try await APIClient.shared.get(
                "/wallet/transactions",
                query: ["before": "\(last.id)", "limit": "\(pageSize)"]
            )
            let existing = Set(transactions.map { $0.id })
            let fresh = page.transactions.filter { !existing.contains($0.id) }
            transactions.append(contentsOf: fresh)
            hasMore = page.hasMore && !fresh.isEmpty
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
        loadingMore = false
    }
}

/// GET /wallet/transactions 分页结果。
struct WalletTransactionsPage: Decodable {
    var transactions: [WalletTransaction] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case transactions, hasMore }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        transactions = ((try? c.decodeIfPresent([WalletTransaction].self, forKey: .transactions)) ?? nil) ?? []
        hasMore = ((try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? nil) ?? false
    }
}

/// 充值：按服务端兑换比例估算到账橘子币，实际到账以订单为准。
private struct RechargeSheet: View {
    @EnvironmentObject private var app: AppState
    let onFinish: (Int?) -> Void

    @State private var amountText = ""
    @State private var submitting = false
    @State private var hint: String?

    private var options: RechargeOptions? { app.publicConfig?.recharge }

    private var fen: Int {
        let yuan = Double(amountText) ?? 0
        return Int((yuan * 100).rounded())
    }

    private var estimateCoins: Int {
        let rate = options?.coinRate ?? 0
        return Int((Double(fen) * rate).rounded())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("充值金额（元）")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                    OCInputField(placeholder: "请输入金额", text: $amountText, keyboard: .decimalPad)
                        .onChange(of: amountText) { value in
                            let filtered = value.filter { $0.isNumber || $0 == "." }
                            if filtered != value { amountText = filtered }
                        }
                    HStack(spacing: 10) {
                        ForEach([10, 30, 50, 100], id: \.self) { yuan in
                            Button {
                                amountText = "\(yuan)"
                            } label: {
                                Text("\(yuan) 元")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(OCTheme.primary)
                                    .padding(.horizontal, 12)
                                    .frame(height: 32)
                                    .background(OCTheme.primary.opacity(0.1))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text(estimateText)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    if let hint {
                        Text(hint)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.danger)
                    }
                    OCPrimaryButton(title: "确认充值", loading: submitting, enabled: !submitting && fen > 0, action: submit)
                }
                .padding(20)
            }
            .background(OCTheme.background)
            .navigationTitle("充值")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { onFinish(nil) }
                        .disabled(submitting)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var estimateText: String {
        guard let options else { return "充值比例暂未配置" }
        if fen <= 0 { return "1 元可获得约 \(String(format: "%.0f", options.coinRate)) 橘子币" }
        return "预计到账 \(Formatters.coins(estimateCoins)) 橘子币"
    }

    private func submit() {
        guard !submitting else { return }
        guard let options else {
            hint = "充值功能暂未开放"
            return
        }
        if options.minFen > 0, fen < options.minFen {
            hint = "最低充值 \(String(format: "%.2f", Double(options.minFen) / 100)) 元"
            return
        }
        if options.maxFen > 0, fen > options.maxFen {
            hint = "最高充值 \(String(format: "%.2f", Double(options.maxFen) / 100)) 元"
            return
        }
        hint = nil
        submitting = true
        Task {
            do {
                var body: APIClient.JSONBody = ["amountFen": fen]
                if options.channels.wechat { body["channel"] = "wechat" }
                let _: EmptyResponse = try await APIClient.shared.post("/wallet/recharge", body: body)
                app.showToast("充值订单已创建，到账后余额自动更新")
                submitting = false
                onFinish(nil)
            } catch {
                hint = OCPageError.text(of: error)
                submitting = false
            }
        }
    }
}

/// 提现：填写金额与收款信息，需支付密码。
private struct WithdrawSheet: View {
    @EnvironmentObject private var app: AppState
    let coins: Int
    let minAmount: Int
    let onFinish: () -> Void

    @State private var amountText = ""
    @State private var method = "wechat"
    @State private var accountName = ""
    @State private var accountNo = ""
    @State private var password = ""
    @State private var submitting = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("可提现余额")
                            .font(.system(size: 13))
                            .foregroundColor(OCTheme.secondaryText)
                        Spacer(minLength: 8)
                        Text("\(Formatters.coins(coins)) 橘子币")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.text)
                    }
                    OCInputField(placeholder: "提现金额（橘子币）", text: $amountText, keyboard: .numberPad)
                        .onChange(of: amountText) { value in
                            let digits = String(value.filter { $0.isNumber }.prefix(9))
                            if digits != value { amountText = digits }
                        }
                    HStack(spacing: 8) {
                        methodButton("微信", key: "wechat")
                        methodButton("支付宝", key: "alipay")
                    }
                    OCInputField(placeholder: "收款人真实姓名", text: $accountName)
                    OCInputField(placeholder: "收款账号 / 微信号", text: $accountNo)
                    OCInputField(placeholder: "支付密码（6 位）", text: $password, secure: true, keyboard: .numberPad)
                        .onChange(of: password) { value in
                            let digits = String(value.filter { $0.isNumber }.prefix(6))
                            if digits != value { password = digits }
                        }
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.danger)
                    }
                    Text(minAmount > 0 ? "最低提现 \(Formatters.coins(minAmount)) 橘子币" : "提交后由客服审核，审核通过后到账")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                    OCPrimaryButton(title: "提交申请", loading: submitting, enabled: !submitting, action: submit)
                }
                .padding(20)
            }
            .background(OCTheme.background)
            .navigationTitle("提现")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { onFinish() }
                        .disabled(submitting)
                }
            }
        }
        .presentationDetents([.large])
    }

    private func methodButton(_ title: String, key: String) -> some View {
        Button {
            method = key
        } label: {
            Text(title)
                .font(.system(size: 14, weight: method == key ? .semibold : .regular))
                .foregroundColor(method == key ? OCTheme.primary : OCTheme.secondaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(method == key ? OCTheme.primary.opacity(0.12) : OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func submit() {
        guard !submitting else { return }
        let amount = Int(amountText) ?? 0
        let name = accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = accountNo.trimmingCharacters(in: .whitespacesAndNewlines)
        if amount <= 0 {
            errorText = "请输入提现金额"
            return
        }
        if amount > coins {
            errorText = "余额不足"
            return
        }
        if minAmount > 0, amount < minAmount {
            errorText = "最低提现 \(Formatters.coins(minAmount)) 橘子币"
            return
        }
        if name.count < 2 {
            errorText = "请填写收款人真实姓名（2-20 字）"
            return
        }
        if account.count < 4 {
            errorText = "请填写正确的收款账号"
            return
        }
        if password.count != 6 {
            errorText = "支付密码为 6 位数字"
            return
        }
        errorText = nil
        submitting = true
        Task {
            do {
                let body: APIClient.JSONBody = [
                    "amount": amount,
                    "method": method,
                    "qrUrl": "",
                    "accountName": name,
                    "accountNo": account,
                    "paymentPassword": password
                ]
                let _: EmptyResponse = try await APIClient.shared.post("/wallet/withdraw", body: body)
                app.showToast("提现申请已提交")
                submitting = false
                onFinish()
            } catch {
                errorText = OCPageError.text(of: error)
                submitting = false
            }
        }
    }
}