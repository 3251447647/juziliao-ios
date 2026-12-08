import SwiftUI
import UIKit
import PhotosUI

/// 钱包：与 Android `WalletScreen` 的 LazyColumn 逐项对齐。
///
/// item 顺序：wallet-balance → wallet-month-stats（有数据时）→ wallet-bills-title
/// → 账单（loading / empty / error / 列表 + 分页器）→ wallet-withdraw-title + 提现记录
/// → 20 底部间隔。提现申请沿用 Android `WithdrawDialog` 的分段结构。
struct WalletView: View {
    @EnvironmentObject private var app: AppState

    @State private var coins = 0
    @State private var transactions: [WalletTransaction] = []
    @State private var loading = true
    @State private var errorText: String?

    @State private var billPage = 1
    @State private var billTotal = 0
    @State private var pageTxs: [WalletTransaction] = []
    @State private var billLoading = true
    @State private var billFailed = false
    @State private var billCache: [Int: [WalletTransaction]] = [:]

    @State private var showWithdraw = false
    @State private var showRecharge = false
    @State private var rechargeOptionsEnabled = false
    @State private var rechargeOptionsTried = false
    @State private var withdrawalsExpanded = false
    @State private var withdrawals: [WithdrawRecord] = []

    private let pageSize = 10

    private var withdrawEnabled: Bool {
        app.publicConfig?.walletWithdrawEnabled ?? false
    }

    private var rechargeEnabled: Bool {
        app.publicConfig?.walletRechargeEnabled == true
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

    private var pageCount: Int {
        max(1, (max(billTotal, pageTxs.count) + pageSize - 1) / pageSize)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                // 余额卡始终渲染：充值/提现入口不能被 loading / error 分支吃掉。
                balanceCard

                if loading && transactions.isEmpty && errorText == nil {
                    OCLoadingView()
                        .padding(.top, 60)
                } else if let errorText, transactions.isEmpty {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 40)
                } else {
                    if let stats = monthStats {
                        monthStatsCard(stats)
                    }

                    sectionTitle(
                        icon: "doc.text.fill",
                        title: "账单流水",
                        trailing: pageTxs.isEmpty && transactions.isEmpty
                            ? nil
                            : "共 \(billTotal > 0 ? billTotal : transactions.count) 笔 · \(billPage)/\(pageCount) 页"
                    )

                    billsSection

                    if withdrawEnabled {
                        sectionTitle(
                            icon: "creditcard.fill",
                            title: "提现记录",
                            trailing: withdrawals.isEmpty ? nil : "\(withdrawals.count) 笔"
                        )
                        withdrawSection
                    }

                    Color.clear.frame(height: 20)
                }
            }
        }
        .background(OCTheme.background)
        .navigationTitle("橘子币钱包")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable {
            billCache.removeAll()
            await load()
            await loadBill(billPage)
        }
        .task {
            await load()
            await loadBill(billPage)
        }
        .onChange(of: app.me?.coins) { value in
            if let value { coins = max(0, value) }
        }
        .onChange(of: app.publicConfig?.walletWithdrawEnabled) { value in
            // 配置晚到（进入页面后拉取成功）时补拉一次提现记录。
            if value == true, withdrawals.isEmpty {
                Task { await loadWithdrawals() }
            }
        }
        .onChange(of: billPage) { page in
            Task { await loadBill(page) }
        }
        .navigationDestination(isPresented: $showRecharge) {
            RechargeView()
        }
        .sheet(isPresented: $showWithdraw) {
            WithdrawSheet(coins: coins, minAmount: minWithdraw, hasPassword: app.me?.hasPaymentPasswordSet ?? false) {
                showWithdraw = false
                billCache.removeAll()
                billPage = 1
                Task {
                    await load()
                    await loadBill(1)
                    app.showToast("提现申请已提交")
                }
            } onSetupPassword: {
                showWithdraw = false
            }
        }
    }

    // MARK: - wallet-balance

    /// 首次加载未完成时余额显示占位，避免先闪一个 0。
    private var balanceText: String {
        if loading && transactions.isEmpty && errorText == nil { return "--" }
        return Formatters.coins(coins)
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "yensign.circle.fill")
                    .font(.system(size: 17))
                    .foregroundColor(.white.opacity(0.92))
                Text("橘子币余额")
                    .font(OCFont.regular(13))
                    .foregroundColor(.white.opacity(0.9))
                Spacer(minLength: 0)
            }

            Text(balanceText)
                .font(OCFont.bold(38))
                .foregroundColor(.white)
                .lineLimit(1)
                .padding(.top, 6)

            Color.clear.frame(height: 4)

            if rechargeEnabled || withdrawEnabled {
                HStack(spacing: 10) {
                    if rechargeEnabled {
                        Button {
                            if rechargeOptionsEnabled {
                                showRecharge = true
                            } else {
                                Task {
                                    if !rechargeOptionsEnabled { await loadRechargeOptions() }
                                    if rechargeOptionsEnabled {
                                        showRecharge = true
                                    } else {
                                        app.showToast("线上充值暂未开放")
                                    }
                                }
                            }
                        } label: {
                            Text("充值")
                                .font(OCFont.semibold(14))
                                .foregroundColor(OCTheme.orangeDeep)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(OCTheme.card)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    if withdrawEnabled {
                        Button {
                            showWithdraw = true
                        } label: {
                            Text("提现")
                                .font(OCFont.medium(14))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .background(Color.white.opacity(0.18))
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(Color.white.opacity(0.55), lineWidth: 0.8)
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
                .font(OCFont.regular(11))
                .foregroundColor(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(OCTheme.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.top, 14)
    }

    /// wallet-month-stats：圆角 16、白底、上下 14，左右各占一半，中间 0.5×30 分割线。
    private func monthStatsCard(_ stats: (income: Int, expense: Int)) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text("本月收入")
                    .font(OCFont.regular(11.5))
                    .foregroundColor(OCTheme.secondaryText)
                Color.clear.frame(height: 4)
                Text(stats.income == 0 ? "0" : "+\(Formatters.coins(stats.income))")
                    .font(OCFont.bold(18))
                    .foregroundColor(OCTheme.green)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(OCTheme.separator)
                .frame(width: 0.5, height: 30)

            VStack(spacing: 0) {
                Text("本月支出")
                    .font(OCFont.regular(11.5))
                    .foregroundColor(OCTheme.secondaryText)
                Color.clear.frame(height: 4)
                Text(stats.expense == 0 ? "0" : "-\(Formatters.coins(stats.expense))")
                    .font(OCFont.bold(18))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.top, 12)
    }

    /// WalletSectionTitle：16 橙色图标 + 6 + 14 SemiBold 标题 + 权重填充 + 11.5 尾部文字。
    private func sectionTitle(icon: String, title: String, trailing: String?) -> some View {
        HStack(spacing: 0) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(OCTheme.orange)
                .frame(width: 16, height: 16)
            Color.clear.frame(width: 6, height: 1)
            Text(title)
                .font(OCFont.semibold(14))
                .foregroundColor(OCTheme.text)
            if let trailing {
                Spacer(minLength: 0)
                Text(trailing)
                    .font(OCFont.regular(11.5))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 账单列表

    @ViewBuilder
    private var billsSection: some View {
        if pageTxs.isEmpty && billLoading {
            OCLoadingView(text: "账单加载中")
                .frame(height: 200)
        } else if pageTxs.isEmpty && billTotal == 0 && !billFailed {
            OCEmptyState(
                icon: "doc.text",
                title: "还没有账单",
                subtitle: "充值、签到与消费记录会显示在这里"
            )
            .frame(height: 240)
        } else if pageTxs.isEmpty {
            Button {
                billFailed = false
                Task { await loadBill(billPage) }
            } label: {
                Text("账单加载失败，点击重试")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, 14)
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 0) {
                ForEach(pageTxs) { item in
                    transactionRow(item)
                    if item.id != pageTxs.last?.id {
                        Rectangle()
                            .fill(OCTheme.separator)
                            .frame(height: 0.5)
                            .padding(.leading, 58)
                    }
                }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 14)

            if pageCount > 1 {
                billPager
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
            }
        }
    }

    /// WalletBillPager：上一页 + 页码胶囊（24 圆）+ 下一页；卡片圆角 18、内部 12/10。
    private var billPager: some View {
        HStack(spacing: 0) {
            pagerArrow(icon: "chevron.left", text: "上一页", enabled: billPage > 1) {
                goToPage(billPage - 1)
            }
            Color.clear.frame(width: 2, height: 1)
            ForEach(Array(pageWindow.enumerated()), id: \.offset) { _, item in
                if item < 0 {
                    Text("…")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.tertiaryText)
                        .padding(.horizontal, 2)
                } else {
                    pagerChip(item) { goToPage(item) }
                    Color.clear.frame(width: 3, height: 1)
                }
            }
            Color.clear.frame(width: 2, height: 1)
            pagerArrow(icon: "chevron.right", text: "下一页", enabled: billPage < pageCount) {
                goToPage(billPage + 1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// 返回每页页码；负数（-1）表示省略号。页数少时全部展示，多时只显示首尾与当前页附近。
    private var pageWindow: [Int] {
        if pageCount <= 6 { return Array(1...max(1, pageCount)) }
        var pages = Set<Int>()
        pages.insert(1)
        pages.insert(pageCount)
        for p in (billPage - 1)...(billPage + 1) where p > 1 && p < pageCount {
            pages.insert(p)
        }
        var result: [Int] = []
        var previous: Int?
        for p in pages.sorted() {
            if let previous, p - previous > 1 { result.append(-1) }
            result.append(p)
            previous = p
        }
        return result
    }

    private func pagerArrow(icon: String, text: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundColor(enabled ? OCTheme.orange : OCTheme.tertiaryText)
                    .frame(width: 16, height: 16)
                Text(text)
                    .font(OCFont.medium(11))
                    .foregroundColor(enabled ? OCTheme.orange : OCTheme.tertiaryText)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func pagerChip(_ page: Int, action: @escaping () -> Void) -> some View {
        let selected = page == billPage
        return Button(action: action) {
            Text("\(page)")
                .font(selected ? OCFont.semibold(11) : OCFont.regular(11))
                .foregroundColor(selected ? .white : OCTheme.secondaryText)
                .frame(width: 24, height: 24)
                .background(selected ? OCTheme.orange : OCTheme.background)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(selected)
    }

    private func goToPage(_ target: Int) {
        let next = min(max(1, target), pageCount)
        guard next != billPage else { return }
        if let cached = billCache[next] {
            pageTxs = cached
        } else {
            pageTxs = []
            billLoading = true
        }
        billPage = next
    }

    /// WalletTransactionRow：32 图标（圆角 10、tint 12%）+ 10 + 标题 14 / 时间 11 + 金额 15 SemiBold。
    private func transactionRow(_ item: WalletTransaction) -> some View {
        let visual = txVisual(item.type)
        return HStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(visual.tint.opacity(0.12))
                Image(systemName: visual.icon)
                    .font(.system(size: 17))
                    .foregroundColor(visual.tint)
            }
            .frame(width: 32, height: 32)

            Color.clear.frame(width: 10, height: 1)

            VStack(alignment: .leading, spacing: 0) {
                Text(item.title.isEmpty ? (item.type.isEmpty ? "橘子币变动" : item.type) : item.title)
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Color.clear.frame(height: 2)
                Text(TimeText.full(item.createdAt))
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(item.amount > 0 ? "+\(Formatters.coins(item.amount))" : Formatters.coins(item.amount))
                .font(OCFont.semibold(15))
                .foregroundColor(item.amount > 0 ? OCTheme.green : OCTheme.text)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(OCTheme.card)
    }

    private func txVisual(_ type: String) -> (icon: String, tint: Color) {
        switch type {
        case "checkin": return ("checkmark.circle.fill", OCTheme.gold)
        case "recharge": return ("wallet.bifold.fill", OCTheme.green)
        case "vip": return ("crown.fill", OCTheme.gold)
        case "pretty_id": return ("diamond.fill", OCTheme.orange)
        case "gift": return ("gift.fill", OCTheme.orange)
        case "red_packet", "red_packet_claim", "red_packet_refund": return ("envelope.fill", OCTheme.danger)
        case "transfer", "transfer_accept", "transfer_refund": return ("arrow.left.arrow.right", OCTheme.orange)
        case "withdraw_hold", "withdraw_refund": return ("creditcard.fill", OCTheme.orange)
        default: return ("yensign.circle.fill", OCTheme.orange)
        }
    }

    // MARK: - 提现记录

    @ViewBuilder
    private var withdrawSection: some View {
        if withdrawals.isEmpty {
            Text("暂无提现记录")
                .font(OCFont.regular(12))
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
                if withdrawals.count > 3 || withdrawalsExpanded {
                    Button {
                        withdrawalsExpanded.toggle()
                    } label: {
                        Text(withdrawalsExpanded ? "收起" : "展开全部 \(withdrawals.count) 笔")
                            .font(OCFont.medium(12))
                            .foregroundColor(OCTheme.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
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
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("提现 \(record.amount) 橘子币")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.text)
                Text(status.0)
                    .font(OCFont.regular(11))
                    .foregroundColor(status.1)
                Spacer(minLength: 0)
            }
            Color.clear.frame(height: 2)
            Text(withdrawMethodLabel(record.method)
                 + (record.createdAt > 0 ? " · \(TimeText.full(record.createdAt))" : ""))
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
            let account = withdrawAccountText(record)
            if !account.isEmpty {
                Text(account)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                    .padding(.top, 2)
            }
            if !record.remark.isEmpty {
                Text(record.remark)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func withdrawAccountText(_ record: WithdrawRecord) -> String {
        let name = record.accountName.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = record.accountNo.trimmingCharacters(in: .whitespacesAndNewlines)
        let masked: String
        if account.isEmpty {
            masked = ""
        } else if account.count <= 4 {
            masked = "****"
        } else {
            masked = String(account.prefix(2)) + "***" + String(account.suffix(2))
        }
        return [name, masked].filter { !$0.isEmpty }.joined(separator: " · ")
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
        case "approved", "paid", "success": return ("已到账", OCTheme.gold)
        case "rejected", "failed": return ("已拒绝", OCTheme.danger)
        default: return (status.isEmpty ? "审核中" : status, OCTheme.secondaryText)
        }
    }

    // MARK: - 数据

    private func load() async {
        // 与 Android `WalletScreen.load()` 一致：进入钱包先刷一次公开配置，
        // 避免 publicConfig 为 nil（bootstrap 末尾才拉、且失败被吞）时充值/提现按钮被误隐藏。
        await app.loadPublicConfig(force: true)
        if transactions.isEmpty { loading = true }
        do {
            let wallet: Wallet = try await APIClient.shared.get(Endpoints.Path.wallet)
            coins = max(0, wallet.coins)
            transactions = wallet.transactions
            errorText = nil
        } catch {
            if transactions.isEmpty { errorText = OCPageError.text(of: error) }
        }
        await loadWithdrawals()
        await loadRechargeOptions()
        loading = false
    }

    /// 与 Android `load()` 一致：额外取一次 `/wallet/recharge/options`，
    /// 未开放时点「充值」只提示，不进入充值页。
    private func loadRechargeOptions() async {
        guard !rechargeOptionsTried else { return }
        rechargeOptionsTried = true
        do {
            let options: RechargeOptions = try await APIClient.shared.get("/wallet/recharge/options")
            rechargeOptionsEnabled = options.enabled
        } catch {
            rechargeOptionsTried = false
        }
    }

    private func loadBill(_ page: Int) async {
        if let cached = billCache[page] {
            pageTxs = cached
            billLoading = false
            return
        }
        billLoading = true
        do {
            let offset = (page - 1) * pageSize
            let data: WalletTransactionsPage = try await APIClient.shared.get(
                "/wallet/transactions",
                query: ["offset": "\(offset)", "limit": "\(pageSize)"]
            )
            billCache[page] = data.transactions
            billTotal = data.total
            if billPage == page { pageTxs = data.transactions }
            billFailed = false
        } catch {
            if pageTxs.isEmpty { billFailed = true }
        }
        billLoading = false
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
}

/// GET /wallet/transactions 分页结果（offset/limit + total，与 Android 一致）。
struct WalletTransactionsPage: Decodable {
    var transactions: [WalletTransaction] = []
    var total: Int = 0
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case transactions, total, hasMore }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        transactions = ((try? c.decodeIfPresent([WalletTransaction].self, forKey: .transactions)) ?? nil) ?? []
        total = ((try? c.decodeIfPresent(Int.self, forKey: .total)) ?? nil) ?? 0
        hasMore = ((try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? nil) ?? false
    }
}

/// 提现申请：对齐 Android `WithdrawDialog`。
/// 第一段：标题 + 余额说明 → 金额 → 收款方式 → 收款账号 → 真实姓名 → 收款码 → 提示 → 提交。
/// 第二段：6 位支付密码确认（未设置支付密码时引导去设置）。
private struct WithdrawSheet: View {
    @EnvironmentObject private var app: AppState
    let coins: Int
    let minAmount: Int
    let hasPassword: Bool
    let onFinish: () -> Void
    let onSetupPassword: () -> Void

    @State private var amountText = ""
    @State private var method = "wechat"
    @State private var accountName = ""
    @State private var accountNo = ""
    @State private var password = ""
    @State private var askingPassword = false
    @State private var submitting = false
    @State private var payError: String?
    @State private var pickedItem: PhotosPickerItem?
    @State private var qrImage: UIImage?
    @State private var qrUploading = false
    @State private var qrURL = ""

    private let accountNoMin = 4
    private let accountNoMax = 64
    private let accountNameMin = 2
    private let accountNameMax = 20
    private let accountPattern = "^[A-Za-z0-9@_.-]+$"

    private var amount: Int? { Int(amountText) }
    private var trimmedName: String { accountName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedAccount: String { accountNo.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var accountNoOk: Bool {
        (accountNoMin...accountNoMax).contains(trimmedAccount.count)
            && trimmedAccount.range(of: accountPattern, options: .regularExpression) != nil
    }

    private var accountNameOk: Bool {
        (accountNameMin...accountNameMax).contains(trimmedName.count)
            && !trimmedName.allSatisfy { $0.isNumber }
    }

    private var canSubmit: Bool {
        guard let amount, amount > 0, amount <= coins, accountNameOk, accountNoOk, !qrURL.isEmpty else {
            return false
        }
        if minAmount > 0, amount < minAmount { return false }
        return !submitting && !qrUploading
    }

    private var amountError: String? {
        guard let amount, amount > coins else { return nil }
        return "可提现金额不足"
    }

    private var accountNoError: String? {
        guard !trimmedAccount.isEmpty, !accountNoOk else { return nil }
        return "收款账号需 4-64 位，仅支持字母、数字与 @ _ - ."
    }

    private var accountNameError: String? {
        guard !trimmedName.isEmpty, !accountNameOk else { return nil }
        return "真实姓名需 2-20 字"
    }

    private var missingFields: String {
        if trimmedAccount.isEmpty && trimmedName.isEmpty { return "请填写收款账号与真实姓名后提交" }
        if !accountNameOk { return "真实姓名需 2-20 字" }
        if !accountNoOk { return "收款账号需 4-64 位，仅支持字母、数字与 @ _ - ." }
        if let amount, amount <= 0 { return "请输入正确的提现金额" }
        if let amount, amount > coins { return "可提现金额不足" }
        if minAmount > 0, let amount, amount < minAmount { return "最低提现 \(Formatters.coins(minAmount)) 橘子币" }
        if qrURL.isEmpty { return "请上传收款码" }
        return "提交前需要验证 6 位支付密码"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if askingPassword {
                    passwordStep
                } else {
                    formStep
                }
            }
            .padding(18)
        }
        .background(OCTheme.background)
        .presentationDetents([.large])
        .onChange(of: pickedItem) { _ in
            uploadPickedImage()
        }
    }

    // MARK: 表单

    private var formStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("申请提现")
                    .font(OCFont.semibold(17))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                Button {
                    if !submitting { onFinish() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 28, height: 28)
                        .background(OCTheme.chipBg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(submitting)
            }

            Color.clear.frame(height: 6)
            Text("余额 \(coins) 橘子币，可提现 \(coins)")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 14)

            OCInputField(placeholder: "提现金额", text: $amountText, keyboard: .numberPad)
                .onChange(of: amountText) { value in
                    let digits = String(value.filter { $0.isNumber }.prefix(9))
                    if digits != value { amountText = digits }
                }
            if let amountError {
                Text(amountError)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 4)
            }

            Color.clear.frame(height: 14)
            Text("收款方式")
                .font(OCFont.medium(13))
                .foregroundColor(OCTheme.text)
            Color.clear.frame(height: 8)
            HStack(spacing: 10) {
                methodChip("微信", key: "wechat")
                methodChip("支付宝", key: "alipay")
            }

            Color.clear.frame(height: 14)
            Text("收款账号")
                .font(OCFont.medium(13))
                .foregroundColor(OCTheme.text)
            Color.clear.frame(height: 8)
            OCInputField(placeholder: method == "alipay" ? "支付宝账号" : "微信号", text: $accountNo)
                .onChange(of: accountNo) { value in
                    if value.count > accountNoMax { accountNo = String(value.prefix(accountNoMax)) }
                }
            if let accountNoError {
                Text(accountNoError)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 4)
            }

            Color.clear.frame(height: 14)
            Text("真实姓名")
                .font(OCFont.medium(13))
                .foregroundColor(OCTheme.text)
            Color.clear.frame(height: 8)
            OCInputField(placeholder: "与账号实名一致", text: $accountName)
                .onChange(of: accountName) { value in
                    if value.count > accountNameMax { accountName = String(value.prefix(accountNameMax)) }
                }
            if let accountNameError {
                Text(accountNameError)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 4)
            }

            Color.clear.frame(height: 14)
            Text("收款码")
                .font(OCFont.medium(13))
                .foregroundColor(OCTheme.text)
            Color.clear.frame(height: 8)
            PhotosPicker(selection: $pickedItem, matching: .images) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(OCTheme.background)
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(OCTheme.separator, lineWidth: 1)
                    if let qrImage {
                        Image(uiImage: qrImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 104, height: 104)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else if qrUploading {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        VStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 24))
                                .foregroundColor(OCTheme.secondaryText)
                            Text("上传收款码")
                                .font(OCFont.regular(10))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                    }
                }
                .frame(width: 104, height: 104)
            }
            .buttonStyle(.plain)
            .disabled(submitting)

            Color.clear.frame(height: 6)
            Text("请上传本人微信/支付宝收款码，审核通过后到账")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 10)
            Text(missingFields)
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 10)

            OCPrimaryButton(
                title: submitting ? "提交中…" : "提交提现申请",
                loading: submitting,
                enabled: canSubmit
            ) {
                payError = nil
                if hasPassword {
                    askingPassword = true
                } else {
                    app.showToast("请先设置 6 位支付密码")
                    onSetupPassword()
                }
            }
        }
    }

    private func methodChip(_ title: String, key: String) -> some View {
        let selected = method == key
        return Button {
            method = key
        } label: {
            Text(title)
                .font(selected ? OCFont.medium(13) : OCFont.regular(13))
                .foregroundColor(selected ? OCTheme.orange : OCTheme.secondaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(selected ? OCTheme.orangeSoft : OCTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .stroke(selected ? OCTheme.orange.opacity(0.45) : OCTheme.separator, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(submitting)
    }

    // MARK: 支付密码

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("确认提现")
                    .font(OCFont.bold(18))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                Button {
                    if !submitting {
                        askingPassword = false
                        payError = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 28, height: 28)
                        .background(OCTheme.chipBg)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(submitting)
            }

            Color.clear.frame(height: 8)
            Text("确认提现 \(amount ?? 0) 橘子币到\(method == "alipay" ? "支付宝" : "微信")（\(trimmedName)）。")
                .font(OCFont.regular(14))
                .foregroundColor(OCTheme.secondaryText)
            Color.clear.frame(height: 14)

            OCInputField(placeholder: "6 位数字支付密码", text: $password, secure: true, keyboard: .numberPad)
                .onChange(of: password) { value in
                    let digits = String(value.filter { $0.isNumber }.prefix(6))
                    if digits != value { password = digits }
                }
            if let payError {
                Text(payError)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 4)
            }

            Color.clear.frame(height: 18)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button("取消") {
                    if !submitting {
                        askingPassword = false
                        payError = nil
                    }
                }
                .font(OCFont.regular(14))
                .foregroundColor(OCTheme.secondaryText)
                .disabled(submitting)

                Button {
                    submit()
                } label: {
                    Text(submitting ? "验证中…" : "确认支付")
                        .font(OCFont.semibold(14))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .background(OCTheme.gradient)
                        .clipShape(Capsule())
                        .opacity(password.count == 6 && !submitting ? 1 : 0.45)
                }
                .buttonStyle(.plain)
                .disabled(password.count != 6 || submitting)
            }
        }
    }

    // MARK: 逻辑

    private func uploadPickedImage() {
        guard let item = pickedItem else { return }
        qrUploading = true
        qrURL = ""
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let normalized = ImageTool.normalized(image, maxDimension: 800) {
                qrImage = normalized
                do {
                    qrURL = try await APIClient.shared.uploadImage(normalized)
                } catch {
                    payError = OCPageError.text(of: error)
                }
            } else {
                payError = "读取图片失败"
            }
            pickedItem = nil
            qrUploading = false
        }
    }

    private func submit() {
        guard !submitting, let amount, amount > 0 else { return }
        submitting = true
        payError = nil
        Task {
            do {
                let body: APIClient.JSONBody = [
                    "amount": amount,
                    "method": method,
                    "qrUrl": qrURL,
                    "accountName": trimmedName,
                    "accountNo": trimmedAccount,
                    "paymentPassword": password
                ]
                let _: EmptyResponse = try await APIClient.shared.post("/wallet/withdraw", body: body)
                submitting = false
                onFinish()
            } catch {
                payError = OCPageError.text(of: error)
                submitting = false
            }
        }
    }
}