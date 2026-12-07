import SwiftUI

/// 钱包：余额卡、本月收支、账单流水分页、提现记录与提现申请。
/// 对齐 Android `WalletScreen`：余额卡圆角 20（38sp 金额 + 白底/描边胶囊）、
/// 本月收支卡圆角 16、账单行 32dp 图标 + 15sp 金额。
struct WalletView: View {
    @EnvironmentObject private var app: AppState

    @State private var coins = 0
    @State private var transactions: [WalletTransaction] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = false
    @State private var errorText: String?
    @State private var showWithdraw = false
    @State private var withdrawalsExpanded = false
    @State private var withdrawals: [WithdrawRecord] = []

    private let pageSize = 10

    private var withdrawEnabled: Bool {
        app.publicConfig?.walletWithdrawEnabled ?? false
    }

    private var rechargeEnabled: Bool {
        app.publicConfig?.walletRechargeEnabled ?? true
    }

    private var minWithdraw: Int {
        app.publicConfig?.minWithdrawAmount ?? 0
    }

    private var monthStats: (income: Int, expense: Int)? {
        guard !transactions.isEmpty else { return nil }
        let calendar = Calendar.current
        let now = Date()
        guard let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) else {
            return nil
        }
        var income = 0
        var expense = 0
        for item in transactions {
            let created = TimeText.date(item.createdAt)
            guard created >= startOfMonth else { continue }
            if item.isIncome {
                income += max(0, item.amount)
            } else {
                expense += abs(item.amount)
            }
        }
        return (income, expense)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                balanceCard

                if let stats = monthStats {
                    monthStatsCard(stats)
                        .padding(.top, 12)
                }

                sectionTitle(icon: "doc.text.fill", title: "账单流水", trailing: transactions.isEmpty ? nil : "共 \(transactions.count) 笔")

                listSection

                if withdrawEnabled {
                    sectionTitle(icon: "creditcard.fill", title: "提现记录", trailing: withdrawals.isEmpty ? nil : "\(withdrawals.count) 笔")
                    withdrawSection
                }

                Color.clear.frame(height: 20)
            }
        }
        .background(OCTheme.background)
        .navigationTitle("橘子币钱包")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await loadFirstPage() }
        .task { await loadFirstPage() }
        .onChange(of: app.me?.coins) { value in
            if let value { coins = max(0, value) }
        }
        .sheet(isPresented: $showWithdraw) {
            WithdrawSheet(coins: coins, minAmount: minWithdraw) {
                showWithdraw = false
                Task { await loadFirstPage() }
            }
        }
    }

    // MARK: - 余额

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "yensign.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.card.opacity(0.92))
                Text("橘子币余额")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.card.opacity(0.9))
                Spacer(minLength: 0)
            }

            Text(Formatters.coins(coins))
                .font(.system(size: 38, weight: .bold))
                .foregroundColor(OCTheme.card)
                .lineLimit(1)
                .padding(.top, 6)

            if rechargeEnabled || withdrawEnabled {
                HStack(spacing: 10) {
                    if rechargeEnabled {
                        Button {
                            showRecharge = true
                        } label: {
                            Text("充值")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(OCTheme.orangeDeep)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(OCTheme.card)
                                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    if withdrawEnabled {
                        Button {
                            showWithdraw = true
                        } label: {
                            Text("提现")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(OCTheme.card)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(OCTheme.card.opacity(0.18))
                                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 21, style: .continuous)
                                        .stroke(OCTheme.card.opacity(0.55), lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 10)
            } else {
                Color.clear.frame(height: 8)
            }

            Text("橘子币可用于会员、靓号、红包与礼物")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.card.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(OCTheme.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .navigationDestination(isPresented: $showRecharge) {
            RechargeView()
        }
    }

    @State private var showRecharge = false

    private func monthStatsCard(_ stats: (income: Int, expense: Int)) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                Text("本月收入")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                Text(stats.income == 0 ? "0" : "+\(Formatters.coins(stats.income))")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(OCTheme.green)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(OCTheme.separator)
                .frame(width: 0.5, height: 30)

            VStack(spacing: 4) {
                Text("本月支出")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                Text(stats.expense == 0 ? "0" : "-\(Formatters.coins(stats.expense))")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
    }

    private func sectionTitle(icon: String, title: String, trailing: String?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.orange)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    // MARK: - 账单

    @ViewBuilder
    private var listSection: some View {
        if loading && transactions.isEmpty {
            OCLoadingView(text: "账单加载中")
                .frame(height: 200)
        } else if let errorText, transactions.isEmpty {
            OCErrorView(message: errorText, retry: { Task { await loadFirstPage() } })
        } else if transactions.isEmpty {
            OCEmptyState(
                icon: "doc.text",
                title: "还没有账单",
                subtitle: "充值、签到与消费记录会显示在这里"
            )
            .frame(height: 240)
        } else {
            VStack(spacing: 0) {
                ForEach(transactions) { item in
                    transactionRow(item)
                    if item.id != transactions.last?.id {
                        Rectangle()
                            .fill(OCTheme.separator)
                            .frame(height: 0.5)
                            .padding(.leading, 58)
                    }
                }
                if hasMore {
                    Button {
                        Task { await loadMore() }
                    } label: {
                        Text(loadingMore ? "加载中…" : "加载更多")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.orange)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(loadingMore)
                }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 14)
        }
    }

    private func transactionRow(_ item: WalletTransaction) -> some View {
        let visual = txVisual(item.type)
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(visual.tint.opacity(0.12))
                Image(systemName: visual.icon)
                    .font(.system(size: 16))
                    .foregroundColor(visual.tint)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.isEmpty ? typeTitle(item.type) : item.title)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(TimeText.full(item.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 8)
            Text(item.amount > 0 ? "+\(Formatters.coins(item.amount))" : Formatters.coins(item.amount))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(item.amount > 0 ? OCTheme.green : OCTheme.text)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func txVisual(_ type: String) -> (icon: String, tint: Color) {
        switch type {
        case "checkin": return ("checkmark.circle.fill", OCTheme.goldBrand)
        case "recharge": return ("wallet.bifold.fill", OCTheme.green)
        case "vip": return ("crown.fill", OCTheme.goldBrand)
        case "pretty_id": return ("diamond.fill", OCTheme.orange)
        case "gift": return ("gift.fill", OCTheme.orange)
        case "red_packet", "red_packet_claim", "red_packet_refund": return ("envelope.fill", OCTheme.danger)
        case "transfer", "transfer_accept", "transfer_refund": return ("arrow.left.arrow.right", OCTheme.orange)
        case "withdraw_hold", "withdraw_refund": return ("creditcard.fill", OCTheme.orange)
        default: return ("yensign.circle.fill", OCTheme.orange)
        }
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

    // MARK: - 提现记录

    @ViewBuilder
    private var withdrawSection: some View {
        if withdrawals.isEmpty {
            Text("暂无提现记录")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 14)
        } else {
            let shown = withdrawalsExpanded ? withdrawals : Array(withdrawals.prefix(3))
            VStack(spacing: 0) {
                ForEach(shown) { record in
                    withdrawRow(record)
                    if record.id != shown.last?.id || withdrawals.count > 3 {
                        Rectangle()
                            .fill(OCTheme.separator)
                            .frame(height: 0.5)
                            .padding(.leading, 16)
                    }
                }
                if withdrawals.count > 3 {
                    Button {
                        withdrawalsExpanded.toggle()
                    } label: {
                        Text(withdrawalsExpanded ? "收起" : "展开全部 \(withdrawals.count) 笔")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 14)
        }
    }

    private func withdrawRow(_ record: WithdrawRecord) -> some View {
        let status = withdrawStatus(record.status)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("提现 \(record.amount) 橘子币")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(OCTheme.text)
                    Text(status.0)
                        .font(.system(size: 11))
                        .foregroundColor(status.1)
                }
                Text(withdrawMethodLabel(record.method)
                     + (record.createdAt > 0 ? " · \(TimeText.full(record.createdAt))" : ""))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                if !record.remark.isEmpty {
                    Text(record.remark)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func withdrawMethodLabel(_ method: String) -> String {
        switch method {
        case "wechat": return "微信"
        case "alipay": return "支付宝"
        default: return method.isEmpty ? "收款码" : method
        }
    }

    private func withdrawStatus(_ status: String) -> (String, Color) {
        switch status.lowercased() {
        case "pending", "processing": return ("审核中", OCTheme.secondaryText)
        case "approved", "paid", "success": return ("已到账", OCTheme.goldBrand)
        case "rejected", "failed": return ("已拒绝", OCTheme.danger)
        default: return (status.isEmpty ? "审核中" : status, OCTheme.secondaryText)
        }
    }

    // MARK: - 数据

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
        await loadWithdrawals()
        loading = false
    }

    private func loadWithdrawals() async {
        guard withdrawEnabled else { return }
        do {
            let list: WithdrawListResponse = try await APIClient.shared.get("/wallet/withdrawals")
            withdrawals = list.withdrawals
        } catch {
            return
        }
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

/// 提现：填写金额与收款信息，需支付密码。
/// 对齐 Android `WithdrawDialog`：弹层圆角 24、金额输入、渠道胶囊、说明文字。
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

    private let methods: [(key: String, title: String)] = [("wechat", "微信"), ("alipay", "支付宝")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("申请提现")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 8)
                    Button("取消") { onFinish() }
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.secondaryText)
                        .disabled(submitting)
                }

                HStack {
                    Text("可提现余额")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer(minLength: 8)
                    Text("\(Formatters.coins(coins)) 橘子币")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.orange)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(OCTheme.creamSurface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text("提现金额")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.text)
                OCInputField(placeholder: "提现金额（橘子币）", text: $amountText, keyboard: .numberPad)
                    .onChange(of: amountText) { value in
                        let digits = String(value.filter { $0.isNumber }.prefix(9))
                        if digits != value { amountText = digits }
                    }

                HStack(spacing: 8) {
                    ForEach(methods, id: \.key) { item in
                        methodButton(item.title, key: item.key)
                    }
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
                    .foregroundColor(OCTheme.secondaryText)

                Button(action: submit) {
                    Text(submitting ? "提交中…" : "提交申请")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(OCTheme.card)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(OCTheme.gradient)
                        .clipShape(Capsule())
                        .opacity(submitting ? 0.6 : 1)
                }
                .buttonStyle(.plain)
                .disabled(submitting)
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.large])
    }

    private func methodButton(_ title: String, key: String) -> some View {
        let selected = method == key
        return Button {
            method = key
        } label: {
            Text(title)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? OCTheme.orange : OCTheme.secondaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(selected ? OCTheme.orangeSoft : OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(selected ? OCTheme.orange.opacity(0.45) : Color.clear, lineWidth: 1)
                )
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
