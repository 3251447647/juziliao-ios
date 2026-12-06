import SwiftUI
import Foundation
import PhotosUI
import UIKit

@MainActor
struct WalletView: View {
    @EnvironmentObject private var app: AppState

    @State private var wallet: WalletResponse?
    @State private var loading = true
    @State private var errorText: String?

    @State private var withdrawals: [WithdrawalRecord] = []
    @State private var withdrawalsLoading = false
    @State private var withdrawalsError: String?
    @State private var showWithdrawSheet = false
    @State private var showPaymentPasswordSetup = false

    @State private var transactionPage = 0
    private let pageSize = 10

    /// 服务端分页账单：页码 -> 已加载数据；total 由分页接口给出。
    @State private var transactionPages: [Int: [WalletTransaction]] = [:]
    @State private var transactionTotal: Int?
    @State private var transactionLoadingPages: Set<Int> = []
    @State private var transactionErrors: [Int: String] = [:]
    @State private var transactionsEpoch = 0

    @State private var rechargeOptions: RechargeOptions?
    @State private var showRecharge = false

    private var coins: Int {
        if let coins = app.me?.coins {
            return coins
        }
        return wallet?.coins ?? 0
    }

    private var seededTransactionCount: Int {
        wallet?.items.count ?? 0
    }

    private var transactionTotalCount: Int {
        transactionTotal ?? seededTransactionCount
    }

    private var transactionPageCount: Int {
        max(1, Int(ceil(Double(transactionTotalCount) / Double(pageSize))))
    }

    private var currentTransactionPage: Int {
        min(max(transactionPage, 0), transactionPageCount - 1)
    }

    private var currentTransactions: [WalletTransaction] {
        transactionPages[currentTransactionPage] ?? []
    }

    private var currentTransactionsError: String? {
        transactionErrors[currentTransactionPage]
    }

    private var isCurrentTransactionsLoading: Bool {
        transactionLoadingPages.contains(currentTransactionPage)
    }

    private var rechargeEnabled: Bool {
        app.publicConfig?.walletRechargeEnabled == true && rechargeOptions?.isEnabled == true
    }

    private var withdrawEnabled: Bool {
        app.publicConfig?.withdrawEnabled == true
    }

    private struct MonthStats {
        let income: Int
        let expense: Int
    }

    /// 服务端只给最近 50 条流水：只有能确认覆盖到本月之前时才统计，避免展示不完整金额。
    private var monthStats: MonthStats? {
        let items = wallet?.items ?? []
        guard !items.isEmpty else { return nil }
        let calendar = Calendar.current
        guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) else {
            return nil
        }
        let monthStartMillis = Int64(monthStart.timeIntervalSince1970 * 1000)
        let oldest = items.map(\.createdAt).min() ?? 0
        guard items.count < 50 || oldest < monthStartMillis else { return nil }
        let monthItems = items.filter { $0.createdAt >= monthStartMillis }
        let income = monthItems.filter { $0.amount > 0 }.reduce(0) { $0 + $1.amount }
        let expense = -monthItems.filter { $0.amount < 0 }.reduce(0) { $0 + $1.amount }
        guard income > 0 || expense > 0 else { return nil }
        return MonthStats(income: income, expense: expense)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 14) {
                    balanceHeader
                        .padding(.top, 14)
                        .id(walletTopID)

                    if let monthStats {
                        monthStatsCard(monthStats)
                            .padding(.horizontal, 16)
                    }

                    if loading && wallet == nil {
                        OCLoadingView()
                            .padding(.top, 30)
                    } else if let errorText, wallet == nil {
                        OCErrorView(message: errorText) {
                            Task { await load(showLoading: true) }
                        }
                        .padding(.top, 20)
                    } else {
                        if withdrawEnabled {
                            withdrawalsCard
                                .padding(.horizontal, 16)
                        }

                        transactionsCard(proxy: proxy)
                            .padding(.horizontal, 16)
                    }

                    Spacer(minLength: 30)
                }
                .padding(.bottom, 24)
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("橘子币钱包")
        .ocHidesTabBar()
        .refreshable {
            await load(reloadTransactions: true)
        }
        .task {
            await load(showLoading: wallet == nil)
        }
        .sheet(isPresented: $showWithdrawSheet) {
            WithdrawSheet(
                balance: coins,
                onPaymentPasswordNeeded: {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        showPaymentPasswordSetup = true
                    }
                }
            ) {
                Task { await load() }
            }
            .environmentObject(app)
        }
        .navigationDestination(isPresented: $showRecharge) {
            RechargeView(initialOptions: rechargeOptions) {
                Task { await load() }
            }
            .environmentObject(app)
        }
        .navigationDestination(isPresented: $showPaymentPasswordSetup) {
            EditProfileView(initialAccountSheet: .paymentPassword)
        }
        .onChange(of: showRecharge) { shown in
            if !shown {
                Task { await load() }
            }
        }
    }

    private var walletTopID: String { "wallet-top" }

    private var balanceHeader: some View {
        ZStack(alignment: .bottomLeading) {
            OCTheme.coverGradient
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "yensign.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                    Text("橘子币余额")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.9))
                    Spacer(minLength: 0)
                    Text("用于会员与靓号")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.8))
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.coins(coins))
                        .font(.system(size: 38, weight: .bold))
                        .foregroundColor(.white)
                    Text("橘子币")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                }
                Text("可用于购买靓号、会员与更多装扮")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.8))

                if rechargeEnabled || withdrawEnabled {
                    HStack(spacing: 10) {
                        if rechargeEnabled {
                            balanceAction(icon: "plus.circle.fill", title: "充值") {
                                showRecharge = true
                            }
                        }
                        if withdrawEnabled {
                            balanceAction(icon: "arrow.up.circle.fill", title: "提现") {
                                if app.me?.hasPaymentPasswordSet ?? false {
                                    showWithdrawSheet = true
                                } else {
                                    showPaymentPasswordSetup = true
                                }
                            }
                        }
                    }
                    .padding(.top, 9)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 11, weight: .medium))
                        Text("线上充值、提现暂未开放")
                            .font(.system(size: 12))
                    }
                    .foregroundColor(.white.opacity(0.86))
                    .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
    }

    private func balanceAction(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Color.white.opacity(0.22))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.4), lineWidth: 0.8))
        }
        .buttonStyle(OCPressButtonStyle())
    }

    // MARK: - 提现记录

    private var withdrawalsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("提现记录")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if withdrawalsLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                } else if !withdrawals.isEmpty {
                    Text("共 \(withdrawals.count) 笔")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)                }
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            if withdrawalsLoading && withdrawals.isEmpty {
                OCLoadingView()
                    .padding(.vertical, 18)
            } else if let withdrawalsError, withdrawals.isEmpty {
                VStack(spacing: 8) {
                    Text(withdrawalsError)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    Button("重试") {
                        Task { await loadWithdrawals() }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else if withdrawals.isEmpty {
                OCEmptyState(icon: "arrow.up.circle", title: "还没有提现记录", subtitle: "提交提现申请后会在这里显示进度")
                    .padding(.vertical, 10)
            } else {
                ForEach(withdrawals) { record in
                    withdrawalRow(record)
                    if record.id != withdrawals.last?.id {
                        OCRowDivider(leading: 56)
                    }
                }
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func withdrawalRow(_ record: WithdrawalRecord) -> some View {
        let tint = record.isRejected ? OCTheme.danger : (record.isSettled ? OCTheme.gold : OCTheme.primary)
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: record.isRejected ? "xmark" : "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(tint)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("\(record.amount) 橘子币 · \(record.methodTitle)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if !record.receiverText.isEmpty {
                    Text(record.receiverText)
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                Text(TimeText.feed(record.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                if record.isRejected, let remark = record.remark,
                   !remark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(remark)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.danger)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 6)

            Text(record.statusTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(tint)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(tint.opacity(0.12))
                .clipShape(Capsule())
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func transactionsCard(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("账单流水")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                Text("共 \(transactionTotalCount) 笔")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            if loading && wallet == nil {
                transactionSkeleton
            } else if isCurrentTransactionsLoading && currentTransactions.isEmpty {
                transactionSkeleton
            } else if currentTransactions.isEmpty {
                if let currentTransactionsError {
                    VStack(spacing: 8) {
                        Text(currentTransactionsError)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .multilineTextAlignment(.center)
                        Button("重试") {
                            Task { await loadTransactionPage(currentTransactionPage, force: true) }
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                } else {
                    OCEmptyState(icon: "doc.text", title: "还没有账单")
                        .padding(.vertical, 10)
                }
            } else {
                ForEach(currentTransactions) { transaction in
                    transactionRow(transaction)
                    if transaction.id != currentTransactions.last?.id {
                        OCRowDivider(leading: 56)
                    }
                }
            }

            if let currentTransactionsError, !currentTransactions.isEmpty {
                OCRowDivider(leading: 0)
                HStack(spacing: 8) {
                    Text(currentTransactionsError)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button("重试") {
                        Task { await loadTransactionPage(currentTransactionPage, force: true) }
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }

            if transactionPageCount > 1 {
                OCRowDivider(leading: 0)
                pageControl(proxy: proxy)
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func pageControl(proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 12) {
            Button {
                goToTransactionPage(currentTransactionPage - 1, proxy: proxy)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .semibold))
                    Text("上一页")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundColor(currentTransactionPage > 0 ? OCTheme.primary : OCTheme.secondaryText.opacity(0.45))
                .frame(height: 30)
            }
            .buttonStyle(.plain)
            .disabled(currentTransactionPage <= 0)

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                if isCurrentTransactionsLoading {
                    ProgressView()
                        .scaleEffect(0.6)
                }
                Text("\(currentTransactionPage + 1)/\(transactionPageCount)")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundColor(OCTheme.text)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(OCTheme.fieldBackground)
            .clipShape(Capsule())

            Spacer(minLength: 0)

            Button {
                goToTransactionPage(currentTransactionPage + 1, proxy: proxy)
            } label: {
                HStack(spacing: 3) {
                    Text("下一页")
                        .font(.system(size: 12.5, weight: .medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(currentTransactionPage < transactionPageCount - 1 ? OCTheme.primary : OCTheme.secondaryText.opacity(0.45))
                .frame(height: 30)
            }
            .buttonStyle(.plain)
            .disabled(currentTransactionPage >= transactionPageCount - 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func goToTransactionPage(_ page: Int, proxy: ScrollViewProxy) {
        let target = min(max(page, 0), transactionPageCount - 1)
        guard target != currentTransactionPage else { return }
        transactionPage = target
        withAnimation(.easeInOut(duration: 0.2)) {
            proxy.scrollTo(walletTopID, anchor: .top)
        }
        // 已加载过的页直接用内存缓存，未加载的页按 offset 请求服务端。
        if transactionPages[target] == nil, transactionLoadingPages.insert(target).inserted {
            transactionErrors[target] = nil
            Task { await fetchTransactionPage(target) }
        }
    }

    private var transactionSkeleton: some View {
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { index in
                HStack(spacing: 12) {
                    Circle()
                        .fill(OCTheme.skeletonStrong)
                        .frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(OCTheme.skeletonStrong)
                            .frame(width: 110 + CGFloat((index * 23) % 60), height: 12)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(OCTheme.skeletonWeak)
                            .frame(width: 78, height: 10)
                    }
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(OCTheme.skeletonWeak)
                        .frame(width: 44, height: 12)
                }
                .padding(.horizontal, 16)
                .frame(height: 62)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func transactionRow(_ transaction: WalletTransaction) -> some View {
        let sign = transaction.amount >= 0 ? "+" : ""
        let visual = transactionVisual(transaction.type)
        let amountTint = transaction.amount >= 0 ? OCTheme.online : OCTheme.text
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(visual.tint.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: visual.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(visual.tint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(transaction.title.isEmpty ? transaction.type : transaction.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(TimeText.feed(transaction.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer()
            Text("\(sign)\(Format.coins(abs(transaction.amount)))")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(amountTint)
        }
        .padding(.horizontal, 16)
        .frame(height: 62)
    }

    /// 与安卓账单一致：按流水类型给图标与颜色，未知类型回退到通用橘子币图标。
    private func transactionVisual(_ type: String) -> (icon: String, tint: Color) {
        switch type {
        case "checkin": return ("checkmark.circle.fill", OCTheme.gold)
        case "recharge": return ("wallet.pass.fill", OCTheme.online)
        case "vip": return ("crown.fill", OCTheme.gold)
        case "pretty_id": return ("diamond.fill", OCTheme.primary)
        case "gift": return ("gift.fill", OCTheme.primary)
        case "red_packet", "red_packet_claim", "red_packet_refund":
            return ("envelope.fill", OCTheme.danger)
        case "transfer", "transfer_accept", "transfer_refund":
            return ("arrow.left.arrow.right", OCTheme.primary)
        case "withdraw_hold", "withdraw_refund":
            return ("arrow.up.circle.fill", OCTheme.primary)
        default: return ("creditcard.fill", OCTheme.primary)
        }
    }

    private func monthStatsCard(_ stats: MonthStats) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                Text("本月收入")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                Text(stats.income == 0 ? "0" : "+\(Format.coins(stats.income))")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(OCTheme.online)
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
                Text(stats.expense == 0 ? "0" : "-\(Format.coins(stats.expense))")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 数据

    private func load(showLoading: Bool = false, reloadTransactions: Bool = false) async {
        if showLoading {
            loading = true
        }
        defer { loading = false }

        if reloadTransactions {
            transactionsEpoch += 1
            transactionPages = [:]
            transactionTotal = nil
            transactionErrors = [:]
            transactionLoadingPages = []
            transactionPage = 0
        }

        await app.loadPublicConfig()

        if app.publicConfig?.walletRechargeEnabled == true {
            if let fetched = try? await APIClient.shared.fetchRechargeOptions() {
                rechargeOptions = fetched
            }
        } else {
            rechargeOptions = nil
        }

        do {
            let response: WalletResponse = try await APIClient.shared.fetchWallet()
            wallet = response
            app.updateCoins(response.coins)
            seedFirstTransactionPage(with: response.items)
            errorText = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if wallet == nil {
                errorText = error.message
            } else {
                app.showToast(error.message)
            }
        } catch {
            if wallet == nil {
                errorText = "网络异常，请稍后重试"
            } else {
                app.showToast("网络异常，请稍后重试")
            }
        }

        if wallet != nil {
            // 账单增减会移动后续页的 offset，保留第 1 页与当前页并重拉，其余页失效后按需重取。
            let visiblePage = currentTransactionPage
            transactionPages = transactionPages.filter { $0.key == 0 || $0.key == visiblePage }
            await loadTransactionPage(0, force: true)
            if currentTransactionPage > 0 {
                await loadTransactionPage(currentTransactionPage, force: true)
            }
        }

        if withdrawEnabled {
            await loadWithdrawals()
        }
    }

    /// /wallet 只给最近 50 条：先用它填满第 1 页，老账单再按页请求。
    private func seedFirstTransactionPage(with items: [WalletTransaction]) {
        guard transactionPages[0] == nil, !items.isEmpty else { return }
        transactionPages[0] = Array(items.prefix(pageSize))
        // 不足 50 条说明没有更早流水，可直接用条数当 total；满 50 条等分页接口给准确值。
        if items.count < 50 {
            transactionTotal = items.count
        }
    }

    private func loadTransactionPage(_ page: Int, force: Bool = false) async {
        let target = max(0, page)
        if !force, transactionPages[target] != nil { return }
        guard transactionLoadingPages.insert(target).inserted else { return }
        await fetchTransactionPage(target)
    }

    /// 调用前需已把 target 标记为加载中，结束时统一移除，避免列表先闪空状态。
    private func fetchTransactionPage(_ target: Int) async {
        let epoch = transactionsEpoch
        transactionErrors[target] = nil
        defer { transactionLoadingPages.remove(target) }

        do {
            let response = try await APIClient.shared.fetchWalletTransactions(
                offset: target * pageSize,
                limit: pageSize
            )
            guard epoch == transactionsEpoch else { return }
            transactionPages[target] = response.transactions
            transactionTotal = response.total
            transactionErrors[target] = nil
            clampTransactionPage()
        } catch let error as ApiError {
            guard epoch == transactionsEpoch else { return }
            if case .unauthorized = error { return }
            transactionErrors[target] = error.message
        } catch {
            guard epoch == transactionsEpoch else { return }
            transactionErrors[target] = "网络异常，请稍后重试"
        }
    }

    private func clampTransactionPage() {
        if transactionPage >= transactionPageCount {
            transactionPage = max(0, transactionPageCount - 1)
        }
    }

    private func loadWithdrawals() async {
        guard !withdrawalsLoading else { return }
        withdrawalsLoading = true
        defer { withdrawalsLoading = false }
        do {
            let list = try await APIClient.shared.fetchWithdrawals()
            withdrawals = list.sorted { $0.createdAt > $1.createdAt }
            withdrawalsError = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if case .decoding = error {
                withdrawals = []
                withdrawalsError = nil
                return
            }
            if case .server(let code, _) = error,
               code == "NOT_FOUND" || code.hasPrefix("HTTP_404") {
                withdrawals = []
                withdrawalsError = nil
                return
            }
            if withdrawals.isEmpty { withdrawalsError = error.message }
        } catch {
            if withdrawals.isEmpty { withdrawalsError = "网络异常，请稍后重试" }
        }
    }
}

// MARK: - 提现申请

@MainActor
private struct WithdrawSheet: View {
    let balance: Int
    let onPaymentPasswordNeeded: () -> Void
    let onSubmitted: () -> Void

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var amountText = ""
    @State private var method = "wechat"
    @State private var accountNo = ""
    @State private var accountName = ""
    @State private var qrImage: UIImage?
    @State private var qrUrl: String?
    @State private var uploadingQR = false
    @State private var submitting = false
    @State private var errorText: String?
    @State private var qrItem: PhotosPickerItem?
    @State private var paymentPassword = ""

    private var amount: Int {
        Int(amountText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private var passwordValid: Bool {
        paymentPassword.count == 6 && paymentPassword.allSatisfy(\.isNumber)
    }

    private var trimmedAccountNo: String {
        accountNo.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedAccountName: String {
        accountName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 与服务端一致：4-64 位，仅支持字母、数字与 @ _ - .
    private var accountNoValid: Bool {
        let value = trimmedAccountNo
        guard value.count >= 4, value.count <= 64 else { return false }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789@_.-")
        return value.allSatisfy { allowed.contains($0) }
    }

    /// 与服务端一致：2-20 字且不能全是数字。
    private var accountNameValid: Bool {
        let value = trimmedAccountName
        guard value.count >= 2, value.count <= 20 else { return false }
        return !value.allSatisfy(\.isNumber)
    }

    private var canSubmit: Bool {
        amount > 0 && amount <= balance && qrUrl != nil && passwordValid
            && accountNoValid && accountNameValid
            && !uploadingQR && !submitting
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("可提现余额")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                        Text("\(balance) 橘子币")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundColor(OCTheme.text)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    VStack(alignment: .leading, spacing: 7) {
                        Text("提现金额")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        HStack(spacing: 8) {
                            OCInputField(
                                placeholder: "请输入提现金额",
                                text: $amountText,
                                keyboard: .numberPad,
                                submitLabel: .done
                            )
                            Button("全部") {
                                amountText = "\(balance)"
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.primary)
                            .frame(width: 48, height: 48)
                            .background(OCTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        if amount > balance {
                            OCFieldError(text: "提现金额不能超过可提现余额")
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("收款方式")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        HStack(spacing: 10) {
                            methodButton(code: "wechat", title: "微信", icon: "message.fill", color: Color(hex: 0x2AAE67))
                            methodButton(code: "alipay", title: "支付宝", icon: "a.circle.fill", color: Color(hex: 0x1677FF))
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("收款账号")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        OCInputField(
                            placeholder: method == "alipay" ? "请输入支付宝账号" : "请输入微信号",
                            text: $accountNo,
                            keyboard: .asciiCapable,
                            submitLabel: .next
                        )
                        .onChange(of: accountNo) { value in
                            if value.count > 64 { accountNo = String(value.prefix(64)) }
                        }
                        if !trimmedAccountNo.isEmpty && !accountNoValid {
                            OCFieldError(text: "收款账号需 4-64 位，仅支持字母、数字与 @ _ - .")
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("真实姓名")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        OCInputField(
                            placeholder: "请输入收款人真实姓名",
                            text: $accountName,
                            contentType: .name,
                            submitLabel: .done
                        )
                        .onChange(of: accountName) { value in
                            if value.count > 20 { accountName = String(value.prefix(20)) }
                        }
                        if !trimmedAccountName.isEmpty && !accountNameValid {
                            OCFieldError(text: "真实姓名需 2-20 字，且不能全是数字")
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("收款码")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        PhotosPicker(selection: $qrItem, matching: .images) {
                            qrUploadBox
                        }
                        .buttonStyle(.plain)
                        Text("请上传微信或支付宝收款码；账号与姓名需与收款平台一致，便于审核通过后打款。")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("支付密码")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        OCInputField(
                            placeholder: "请输入 6 位支付密码",
                            text: $paymentPassword,
                            secure: true,
                            keyboard: .numberPad,
                            submitLabel: .done
                        )
                        .onChange(of: paymentPassword) { value in
                            // 只保留数字，超过 6 位截断，与服务端校验保持一致。
                            let digits = String(value.filter(\.isNumber).prefix(6))
                            if digits != value { paymentPassword = digits }
                        }
                        Text("提现与红包、转账使用同一个 6 位支付密码。")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    OCPrimaryButton(
                        title: uploadHint,
                        loading: submitting,
                        enabled: canSubmit
                    ) {
                        submit()
                    }
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(OCTheme.background.ignoresSafeArea())
            .navigationTitle("提现")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.primary)
                }
            }
            .onChange(of: qrItem) { item in
                guard let item else { return }
                Task { @MainActor in
                    defer { qrItem = nil }
                    guard let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else {
                        errorText = "图片读取失败"
                        return
                    }
                    uploadQR(image)
                }
            }
        }
    }

    private var uploadHint: String {
        if uploadingQR { return "收款码上传中…" }
        if qrUrl == nil { return "请先上传收款码" }
        if !accountNoValid { return trimmedAccountNo.isEmpty ? "请输入收款账号" : "收款账号格式不正确" }
        if !accountNameValid { return trimmedAccountName.isEmpty ? "请输入真实姓名" : "真实姓名格式不正确" }
        if !passwordValid { return "请输入 6 位支付密码" }
        return "提交提现申请"
    }

    private func methodButton(code: String, title: String, icon: String, color: Color) -> some View {
        let selected = method == code
        return Button {
            method = code
            OCHaptics.selection()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(selected ? .white : color)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(selected ? .white : OCTheme.text)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(selected ? color : OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Color.clear : OCTheme.separator, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var qrUploadBox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(OCTheme.card)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(OCTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            if let qrImage {
                Image(uiImage: qrImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 168)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                if uploadingQR {
                    Color.black.opacity(0.28)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(OCTheme.primary)
                    Text("上传收款码")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 168)
            }
        }
        .frame(height: 168)
        .contentShape(Rectangle())
    }

    private func uploadQR(_ image: UIImage) {
        guard let data = ImageUtil.jpegData(image, maxDimension: 900) else {
            errorText = "图片处理失败"
            return
        }
        qrImage = image
        qrUrl = nil
        uploadingQR = true
        errorText = nil
        Task {
            defer { uploadingQR = false }
            do {
                let url = try await APIClient.shared.upload(
                    data: data,
                    filename: "withdraw-qr-\(UUID().uuidString).jpg",
                    mimeType: "image/jpeg"
                )
                qrUrl = url
            } catch {
                qrImage = nil
                errorText = (error as? ApiError)?.message ?? "收款码上传失败，请重试"
            }
        }
    }

    private func submit() {
        guard canSubmit, let qrUrl else { return }
        errorText = nil
        submitting = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            defer { submitting = false }
            do {
                let result = try await APIClient.shared.submitWithdrawal(
                    amount: amount,
                    method: method,
                    qrUrl: qrUrl,
                    accountName: trimmedAccountName,
                    accountNo: trimmedAccountNo,
                    paymentPassword: paymentPassword
                )
                if let coins = result.coins {
                    app.updateCoins(coins)
                }
                onSubmitted()
                dismiss()
                app.showToast("提现申请已提交，等待审核")
            } catch let error as ApiError {
                if error.code == "PAYMENT_PASSWORD_NOT_SET" {
                    dismiss()
                    onPaymentPasswordNeeded()
                    return
                }
                errorText = error.message
            } catch {
                errorText = "网络异常，请稍后重试"
            }
        }
    }
}
