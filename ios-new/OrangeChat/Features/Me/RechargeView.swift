import SwiftUI
import UIKit
import CoreImage

/// 充值橘子币：与 Android `RechargeScreen` 的 LazyColumn 逐项对齐。
///
/// item 顺序：recharge-head（余额头图）→ recharge-amount（充值金额卡）
/// → recharge-channel（支付方式卡）→ recharge-submit（确认按钮 + 说明）
/// → recharge-orders-title（充值订单标题）→ 订单空态 / 订单行 → 16 底部间隔。
/// 下单成功后弹出与 Android `RechargePayDialog` 同结构的支付弹层。
struct RechargeView: View {
    @EnvironmentObject private var app: AppState

    @State private var options: RechargeOptions?
    @State private var loading = true
    @State private var errorText: String?

    @State private var amountText = ""
    @State private var inputError: String?
    @State private var channel = ""
    @State private var submitting = false
    @State private var submitError: String?

    @State private var orders: [RechargeOrder] = []
    @State private var ordersLoading = false
    @State private var created: RechargeCreateResult?
    @State private var currentOrder: RechargeOrder?
    @State private var pollTask: Task<Void, Never>?
    @State private var showPay = false

    private let quickAmounts = [1, 5, 10, 20, 50, 100]
    private let maxYuan = 1_000_000

    private var coins: Int { app.me?.coinBalance ?? 0 }

    private var rechargeEnabled: Bool {
        options?.enabled == true
    }

    private var channelCodes: [String] {
        guard let options else { return [] }
        var result: [String] = []
        if options.channels.alipay { result.append("alipay") }
        if options.channels.wechat { result.append("wechat") }
        if options.channels.usdt { result.append("usdt") }
        return result
    }

    private var fen: Int {
        let value = Double(amountText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        guard value.isFinite, value > 0 else { return 0 }
        return Int((value * 100).rounded())
    }

    private var estimatedCoins: Int {
        guard fen > 0, let rate = options?.coinRate, rate > 0 else { return 0 }
        return max(0, Int((Double(fen) * rate / 100).rounded(.down)))
    }

    private var amountError: String? {
        if let inputError { return inputError }
        guard fen > 0 else { return nil }
        if let minFen = options?.minFen, minFen > 0, fen < minFen {
            return "单笔最低充值 \(yuanText(minFen)) 元"
        }
        if let maxFen = options?.maxFen, maxFen > 0, fen > maxFen {
            return "单笔最高充值 \(yuanText(maxFen)) 元"
        }
        return nil
    }

    private var rangeHint: String? {
        let minFen = options?.minFen ?? 0
        let maxFen = options?.maxFen ?? 0
        if minFen > 0 && maxFen > 0 { return "单笔 \(yuanText(minFen)) - \(yuanText(maxFen)) 元" }
        if minFen > 0 { return "单笔最低 \(yuanText(minFen)) 元" }
        if maxFen > 0 { return "单笔最高 \(yuanText(maxFen)) 元" }
        return nil
    }

    private var canSubmit: Bool {
        rechargeEnabled
            && !channelCodes.isEmpty
            && channelCodes.contains(channel)
            && amountError == nil
            && fen > 0
            && !submitting
    }

    private var activeOrder: RechargeOrder? {
        currentOrder ?? created?.order
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                balanceHeader

                if loading && options == nil {
                    OCLoadingView()
                        .padding(.top, 30)
                } else if let errorText, options == nil {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 20)
                } else if !rechargeEnabled {
                    OCEmptyState(
                        icon: "creditcard",
                        title: "充值功能暂未开放",
                        subtitle: "可稍后再来查看"
                    )
                    .padding(.top, 20)
                } else {
                    amountCard
                    channelCard
                    submitArea
                    ordersTitle
                    ordersSection
                    Color.clear.frame(height: 16)
                }
            }
            .padding(.bottom, 20)
        }
        .background(OCTheme.background)
        .navigationTitle("充值橘子币")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable {
            await load(showLoading: false)
            await loadOrders()
        }
        .task {
            if options == nil { await load() }
        }
        .onDisappear {
            pollTask?.cancel()
            pollTask = nil
        }
        .sheet(isPresented: $showPay, onDismiss: {
            showPay = false
        }) {
            RechargePaySheet(
                result: created,
                order: activeOrder,
                channel: channel,
                usdtRate: options?.usdtRate ?? 0
            ) {
                showPay = false
            } onRefresh: {
                Task {
                    if let order = activeOrder { await pollOnce(order.id) }
                }
            }
        }
    }

    // MARK: - recharge-head

    /// 余额头图：圆角 18 品牌渐变 + 18 图标 + 13 标题 + 权重 + 汇率 11 + 34 Bold 余额 + 11 说明。
    private var balanceHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "yensign.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(.white)
                Text("橘子币余额")
                    .font(OCFont.regular(13))
                    .foregroundColor(.white.opacity(0.9))
                Spacer(minLength: 0)
                if let rate = options?.coinRate, rate > 0 {
                    Text("1 元 = \(rateText(rate)) 橘子币")
                        .font(OCFont.regular(11))
                        .foregroundColor(.white.opacity(0.85))
                }
            }
            Color.clear.frame(height: 8)
            Text("\(coins)")
                .font(OCFont.bold(34))
                .foregroundColor(.white)
                .lineLimit(1)
            Color.clear.frame(height: 6)
            Text("充值实时到账，可用于会员、靓号等消费")
                .font(OCFont.regular(11))
                .foregroundColor(.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(OCTheme.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(14)
    }

    // MARK: - recharge-amount

    private var amountCard: some View {
        RechargeSectionCard(title: "充值金额") {
            VStack(alignment: .leading, spacing: 0) {
                Text("金额（元）")
                    .font(OCFont.medium(13))
                    .foregroundColor(OCTheme.text)
                Color.clear.frame(height: 8)

                HStack(spacing: 8) {
                    TextField("请输入充值金额", text: $amountText)
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.text)
                        .keyboardType(.decimalPad)
                        .onChange(of: amountText) { value in
                            let clean = sanitizeAmount(value)
                            if clean != value { amountText = clean }
                            inputError = nil
                            let number = Double(clean) ?? 0
                            if number > Double(maxYuan) { inputError = "单笔最高充值 \(maxYuan) 元" }
                        }
                    Text("元")
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous)
                        .stroke(amountError == nil ? OCTheme.separator : OCTheme.danger, lineWidth: 1)
                )

                FlowLayout(spacing: 8) {
                    ForEach(quickAmounts, id: \.self) { value in
                        quickChip(value)
                    }
                }
                .padding(.top, 12)

                if estimatedCoins > 0 {
                    Text("预计到账 \(estimatedCoins) 橘子币")
                        .font(OCFont.medium(13))
                        .foregroundColor(OCTheme.orange)
                        .padding(.top, 12)
                }

                if let amountError {
                    Text(amountError)
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.danger)
                        .padding(.top, 6)
                } else if let rangeHint {
                    Text(rangeHint)
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 6)
                }
            }
            .padding(.leading, 15)
            .padding(.trailing, 15)
            .padding(.bottom, 16)
        }
    }

    /// QuickAmountChip：32 高、圆角 16、选中橙奶油底 + 橙描边。
    private func quickChip(_ value: Int) -> some View {
        let selected = amountText.trimmingCharacters(in: .whitespacesAndNewlines) == "\(value)"
        return Button {
            amountText = "\(value)"
            inputError = nil
        } label: {
            Text("\(value) 元")
                .font(selected ? OCFont.medium(12) : OCFont.regular(12))
                .foregroundColor(selected ? OCTheme.orange : OCTheme.text)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background(selected ? OCTheme.orangeSoft : OCTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(selected ? OCTheme.orange.opacity(0.45) : OCTheme.separator, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(submitting)
    }

    // MARK: - recharge-channel

    private var channelCard: some View {
        RechargeSectionCard(title: "支付方式") {
            VStack(alignment: .leading, spacing: 0) {
                if channelCodes.isEmpty {
                    Text("暂无可用支付方式")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                } else {
                    HStack(spacing: 10) {
                        ForEach(channelCodes, id: \.self) { code in
                            channelOption(code)
                        }
                    }
                }
            }
            .padding(.leading, 15)
            .padding(.trailing, 15)
            .padding(.bottom, 16)
        }
    }

    /// ChannelOption：84 高、圆角 14、22 图标 + 6 + 13 文案。
    private func channelOption(_ code: String) -> some View {
        let selected = channel == code
        return Button {
            channel = code
            inputError = nil
        } label: {
            VStack(spacing: 6) {
                Image(systemName: channelIcon(code))
                    .font(.system(size: 22))
                    .foregroundColor(selected ? OCTheme.orange : OCTheme.secondaryText)
                Text(channelLabel(code))
                    .font(selected ? OCFont.medium(13) : OCFont.regular(13))
                    .foregroundColor(selected ? OCTheme.orange : OCTheme.text)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 84)
            .background(selected ? OCTheme.orangeSoft : OCTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? OCTheme.orange.opacity(0.45) : OCTheme.separator, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(submitting)
    }

    // MARK: - recharge-submit

    private var submitArea: some View {
        VStack(spacing: 10) {
            OCPrimaryButton(
                title: submitting ? "下单中…" : "确认充值",
                loading: submitting,
                enabled: canSubmit
            ) {
                submit()
            }
            if let submitError {
                Text(submitError)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.danger)
                    .multilineTextAlignment(.center)
            }
            Text("支付完成后自动到账，若长时间未到账可返回本页刷新")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    // MARK: - recharge-orders

    private var ordersTitle: some View {
        HStack(spacing: 0) {
            Image(systemName: "doc.text.fill")
                .font(.system(size: 16))
                .foregroundColor(OCTheme.orange)
                .frame(width: 16, height: 16)
            Color.clear.frame(width: 6, height: 1)
            Text("充值订单")
                .font(OCFont.semibold(14))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var ordersSection: some View {
        if ordersLoading && orders.isEmpty {
            OCLoadingView()
        } else if orders.isEmpty {
            OCEmptyState(icon: "doc.text", title: "暂无充值记录")
                .frame(height: 180)
        } else {
            VStack(spacing: 0) {
                ForEach(orders) { order in
                    orderRow(order)
                    if order.id != orders.last?.id {
                        Rectangle()
                            .fill(OCTheme.separator)
                            .frame(height: 0.5)
                            .padding(.leading, 16)
                    }
                }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 14)
        }
    }

    /// RechargeOrderRow：渠道名 + 充值 + 状态 → 金额/币数/USDT → 时间 → 右侧币数（已到账金色）。
    private func orderRow(_ order: RechargeOrder) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("\(channelLabel(order.channel))充值")
                        .font(OCFont.medium(14))
                        .foregroundColor(OCTheme.text)
                    Text(order.statusTitle)
                        .font(OCFont.regular(11))
                        .foregroundColor(orderStatusColor(order))
                }
                Color.clear.frame(height: 2)
                Text("¥\(yuanText(order.amountFen)) · \(order.coins) 橘子币\(usdtSuffix(order))")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                if order.createdAt > 0 {
                    Color.clear.frame(height: 2)
                    Text(TimeText.full(order.createdAt))
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            Text(order.isPaid ? "+\(order.coins)" : "\(order.coins)")
                .font(OCFont.semibold(15))
                .foregroundColor(order.isPaid ? OCTheme.gold : OCTheme.secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(OCTheme.card)
    }

    private func usdtSuffix(_ order: RechargeOrder) -> String {
        guard order.channel == "usdt" else { return "" }
        let value = order.usdtAmount.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value != "0" else { return "" }
        return " · \(value) USDT"
    }

    private func orderStatusColor(_ order: RechargeOrder) -> Color {
        if order.isPaid { return OCTheme.gold }
        if order.isClosed { return OCTheme.danger }
        return OCTheme.secondaryText
    }

    // MARK: - 数据

    private func load(showLoading: Bool = true) async {
        if showLoading && options == nil { loading = true }
        await app.loadPublicConfig()
        do {
            let value: RechargeOptions = try await APIClient.shared.get("/wallet/recharge/options")
            options = value
            errorText = nil
        } catch {
            if let fallback = app.publicConfig?.recharge {
                options = fallback
            } else if options == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        normalizeChannel()
        loading = false
        await loadOrders()
    }

    private func normalizeChannel() {
        if channel.isEmpty || !channelCodes.contains(channel) {
            channel = channelCodes.first ?? ""
        }
    }

    private func loadOrders() async {
        guard !ordersLoading else { return }
        ordersLoading = true
        do {
            let response: RechargeOrdersResponse = try await APIClient.shared.get(
                "/wallet/recharge/orders",
                query: ["limit": "20"]
            )
            orders = response.orders
        } catch {
            orders = []
        }
        ordersLoading = false
    }

    private func submit() {
        guard canSubmit else { return }
        submitting = true
        submitError = nil
        Task {
            do {
                let body: APIClient.JSONBody = [
                    "amountFen": fen,
                    "channel": channel
                ]
                let result: RechargeCreateResult = try await APIClient.shared.post(
                    "/wallet/recharge",
                    body: body
                )
                created = result
                currentOrder = result.order
                amountText = ""
                await loadOrders()
                submitting = false
                showPay = true
                // 与 Android 一致：非 USDT 且带支付链接时直接拉起第三方支付页。
                if result.order.channel != "usdt",
                   let raw = URL(string: result.payUrl.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    UIApplication.shared.open(raw, options: [:], completionHandler: nil)
                }
                if let order = currentOrder, order.isPending {
                    startPolling(order.id)
                }
            } catch {
                submitError = OCPageError.text(of: error)
                submitting = false
            }
        }
    }

    private func startPolling(_ orderId: Int) {
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled { return }
                await pollOnce(orderId)
                if let order = currentOrder, !order.isPending { return }
            }
        }
    }

    private func pollOnce(_ orderId: Int) async {
        do {
            let response: RechargeOrderResponse = try await APIClient.shared.get("/wallet/recharge/\(orderId)")
            let order = response.order
            currentOrder = order
            if order.isPaid {
                await app.refreshMe()
                showPay = false
                app.showToast("充值到账 \(order.coins) 橘子币")
            }
            await loadOrders()
        } catch {
            return
        }
    }

    private func sanitizeAmount(_ value: String) -> String {
        var result = ""
        var dot = false
        for character in value {
            if character.isNumber {
                result.append(character)
            } else if character == ".", !dot {
                dot = true
                result.append(character)
            }
            if result.count > 12 { break }
        }
        return result
    }

    private func yuanText(_ fenValue: Int) -> String {
        let yuan = Double(fenValue) / 100
        if yuan == yuan.rounded() { return String(Int(yuan)) }
        return String(format: "%.2f", yuan)
    }

    private func rateText(_ rate: Double) -> String {
        if rate == rate.rounded() { return String(Int(rate)) }
        return String(format: "%.2f", rate)
    }

    private func channelLabel(_ code: String) -> String {
        switch code {
        case "alipay": return "支付宝"
        case "wechat": return "微信"
        case "usdt": return "USDT"
        default: return code.isEmpty ? "在线支付" : code
        }
    }

    private func channelIcon(_ code: String) -> String {
        switch code {
        case "alipay": return "wallet.bifold.fill"
        case "wechat": return "bubble.left.fill"
        case "usdt": return "bitcoinsign.circle.fill"
        default: return "creditcard.fill"
        }
    }
}

/// 充值页分组卡：白底圆角 20 + 橙色标题条 16 Bold，标题区 15/15/15/10。
struct RechargeSectionCard<Content: View>: View {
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
            .padding(.bottom, 10)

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

/// 换行布局：用于快捷金额胶囊与会员权益胶囊（对齐 Compose FlowRow）。
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return CGSize(width: maxWidth > 0 ? maxWidth : usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 支付弹层：对齐 Android `RechargePayDialog`。
/// 标题 + 关闭 → 引导文案 → 210 二维码 → 金额 → 预计到账 → USDT 复制行 / 再次打开支付页
/// → 轮询状态 → 关闭 / 刷新状态 两个按钮。
private struct RechargePaySheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL
    let result: RechargeCreateResult?
    let order: RechargeOrder?
    let channel: String
    let usdtRate: Double
    let onClose: () -> Void
    let onRefresh: () -> Void

    private var payChannel: String {
        let value = (result?.order.channel ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? channel : value
    }

    private var isUsdt: Bool { payChannel == "usdt" }

    private var address: String {
        (result?.usdtAddress ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var usdtAmount: String {
        let value = (result?.usdtAmount ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return order?.usdtAmount ?? ""
    }

    private var qrContent: String {
        if isUsdt { return address }
        return (result?.qrCode ?? "")
    }

    private var payURL: String {
        (result?.payUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .center, spacing: 0) {
                HStack {
                    Text(isUsdt ? "USDT 转账" : "扫码支付")
                        .font(OCFont.semibold(17))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 18))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(width: 28, height: 28)
                            .background(OCTheme.chipBg)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Color.clear.frame(height: 6)
                Text(isUsdt ? "请向以下地址转入对应数量的 USDT" : "请使用\(channelLabel(payChannel))扫码完成支付")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(height: 14)

                if qrContent.isEmpty {
                    Text("二维码暂不可用，请使用下方支付链接")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                } else {
                    RechargeQRCodeView(text: qrContent, size: 210)
                }

                Color.clear.frame(height: 10)
                Text(isUsdt ? "转账数量 \(usdtAmount) USDT" : "支付金额 ¥\(yuanText(result?.order.amountFen ?? 0))")
                    .font(OCFont.semibold(15))
                    .foregroundColor(OCTheme.text)
                Color.clear.frame(height: 4)
                Text("预计到账 \(result?.order.coins ?? 0) 橘子币")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.orange)

                if isUsdt {
                    Color.clear.frame(height: 14)
                    copyRow("收款地址", address.isEmpty ? "请联系客服获取收款地址" : address, tip: "地址已复制")
                    Color.clear.frame(height: 8)
                    copyRow("转账数量（USDT）", usdtAmount, tip: "数量已复制")
                    if usdtRate > 0 {
                        Color.clear.frame(height: 8)
                        Text("参考汇率 1 USDT ≈ \(rateText(usdtRate)) 元")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if !payURL.isEmpty {
                    Button {
                        if let url = URL(string: payURL) { openURL(url) }
                    } label: {
                        Text("再次打开支付页面")
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.orange)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }

                Color.clear.frame(height: 14)
                HStack(spacing: 6) {
                    if order?.isPending == true {
                        ProgressView().scaleEffect(0.6)
                    }
                    Text(statusText)
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)

                Color.clear.frame(height: 16)
                HStack(spacing: 10) {
                    OCSecondaryButton(title: "关闭", action: onClose)
                    OCPrimaryButton(title: "刷新状态", action: onRefresh)
                }
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.large])
    }

    private var statusText: String {
        if order?.isPaid == true { return "支付完成，橘子币已到账" }
        if order?.isClosed == true { return "订单已关闭，请重新下单" }
        return isUsdt ? "转账确认后自动到账，请耐心等待" : "支付完成后自动到账，请勿关闭页面"
    }

    private func copyRow(_ label: String, _ value: String, tip: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                Text(value)
                    .font(OCFont.medium(12))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("复制") {
                UIPasteboard.general.string = value
                app.showToast(tip)
            }
            .font(OCFont.semibold(12))
            .foregroundColor(OCTheme.orange)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(OCTheme.chipBg)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func channelLabel(_ code: String) -> String {
        switch code {
        case "alipay": return "支付宝"
        case "wechat": return "微信"
        case "usdt": return "USDT"
        default: return code.isEmpty ? "在线支付" : code
        }
    }

    private func yuanText(_ fenValue: Int) -> String {
        let yuan = Double(fenValue) / 100
        if yuan == yuan.rounded() { return String(Int(yuan)) }
        return String(format: "%.2f", yuan)
    }

    private func rateText(_ rate: Double) -> String {
        if rate == rate.rounded() { return String(Int(rate)) }
        return String(format: "%.2f", rate)
    }
}

/// 二维码渲染（CIQRCodeGenerator，不依赖第三方）。
struct RechargeQRCodeView: View {
    let text: String
    var size: CGFloat = 170

    var body: some View {
        SwiftUI.Group {
            if let image = Self.make(text) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                ZStack {
                    OCTheme.fieldBackground
                    Text("二维码不可用")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
        }
        .frame(width: size, height: size)
        .padding(6)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OCTheme.separator, lineWidth: 1)
        )
    }

    static func make(_ text: String) -> UIImage? {
        guard !text.isEmpty,
              let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}