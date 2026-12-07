import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// 充值橘子币：充值渠道、金额、下单、二维码 / USDT 信息、订单状态轮询。
struct RechargeView: View {
    @EnvironmentObject private var app: AppState

    @State private var options: RechargeOptions?
    @State private var loading = true
    @State private var errorText: String?

    @State private var amountText = ""
    @State private var channel = ""
    @State private var submitting = false
    @State private var submitError: String?

    @State private var orders: [RechargeOrder] = []
    @State private var ordersLoading = false
    @State private var created: RechargeCreateResult?
    @State private var currentOrder: RechargeOrder?
    @State private var paidOrderId: Int?
    @State private var pollTask: Task<Void, Never>?

    private let quickAmounts = [1, 5, 10, 20, 50, 100]
    private let maxFen = 100_000_000

    private var coins: Int { app.me?.coinBalance ?? 0 }

    private var rechargeEnabled: Bool {
        options?.enabled == true && app.publicConfig?.walletRechargeEnabled != false
    }

    private var channelCodes: [String] {
        guard let options else { return [] }
        var result: [String] = []
        if options.channels.alipay { result.append("alipay") }
        if options.channels.wechat { result.append("wechat") }
        if options.channels.usdt { result.append("usdt") }
        return result
    }

    private var minFen: Int { options?.minFen ?? 0 }
    private var maxAllowedFen: Int { options?.maxFen ?? 0 }

    private var fen: Int {
        let value = Double(amountText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        guard value.isFinite, value > 0 else { return 0 }
        let result = Int((value * 100).rounded())
        return min(max(0, result), maxFen)
    }

    private var estimatedCoins: Int {
        guard fen > 0 else { return 0 }
        let rate = options?.coinRate ?? 0
        return max(1, Int((Double(fen) / 100 * rate).rounded()))
    }

    private var amountError: String? {
        guard fen > 0 else { return nil }
        if minFen > 0, fen < minFen { return "单笔最低充值 \(yuanText(minFen)) 元" }
        if maxAllowedFen > 0, fen > maxAllowedFen { return "单笔最高充值 \(yuanText(maxAllowedFen)) 元" }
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

    private var activeUSDTAmount: String {
        let fromResult = (created?.effectiveUSDTAmount ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !fromResult.isEmpty { return fromResult }
        return (activeOrder?.usdtAmount ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var activeUSDTAddress: String {
        let value = (created?.usdtAddress ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return (options?.usdtAddress ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                balanceCard
                if loading && options == nil {
                    OCLoadingView().padding(.top, 30)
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
                    if let order = activeOrder { paymentCard(order) }
                    ordersCard
                }
                Spacer(minLength: 24)
            }
            .padding(.bottom, 20)
        }
        .background(OCTheme.background)
        .navigationTitle("充值橘子币")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable {
            await load()
            if let order = activeOrder, order.isPending { await pollOnce(order.id) }
        }
        .task {
            if options == nil { await load() }
        }
        .onDisappear {
            pollTask?.cancel()
            pollTask = nil
        }
    }

    // MARK: - 余额

    private var balanceCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.white.opacity(0.2)).frame(width: 44, height: 44)
                Image(systemName: "dollarsign.circle.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("橘子币余额")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.9))
                Text(Formatters.coins(coins))
                    .font(.system(size: 27, weight: .bold))
                    .foregroundColor(.white)
            }
            Spacer(minLength: 6)
            Text(channel == "usdt" ? "USDT 充值" : "在线充值")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Color.white.opacity(0.2))
                .clipShape(Capsule())
        }
        .padding(18)
        .background(OCTheme.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.top, 14)
    }

    // MARK: - 金额

    private var amountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("充值金额")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if minFen > 0 {
                    Text("\(yuanText(minFen)) 元起")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("¥")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                TextField("0.00", text: $amountText)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(OCTheme.text)
                    .keyboardType(.decimalPad)
                    .onChange(of: amountText) { value in
                        let clean = sanitizeAmount(value)
                        if clean != value { amountText = clean }
                        submitError = nil
                    }
                if !amountText.isEmpty {
                    Button {
                        amountText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundColor(OCTheme.tertiaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(quickAmounts, id: \.self) { value in
                    quickAmountButton(value)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.gold)
                Text("预计到账 \(Formatters.coins(estimatedCoins)) 橘子币")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.goldText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(OCTheme.cream)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            if let amountError {
                Text(amountError)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
            }
        }
        .padding(16)
        .ocCardStyle()
        .padding(.horizontal, 14)
    }

    private func quickAmountButton(_ value: Int) -> some View {
        let selected = fen == value * 100
        return Button {
            amountText = "\(value)"
            submitError = nil
        } label: {
            Text("\(value) 元")
                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                .foregroundColor(selected ? OCTheme.primary : OCTheme.text)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(selected ? OCTheme.primary.opacity(0.12) : OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(selected ? OCTheme.primary : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 渠道

    private var channelCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("支付方式")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(OCTheme.text)
            if channelCodes.isEmpty {
                Text("暂无可用的充值渠道，请稍后再试")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                ForEach(channelCodes, id: \.self) { code in
                    channelRow(code)
                }
            }
        }
        .padding(16)
        .ocCardStyle()
        .padding(.horizontal, 14)
    }

    private func channelRow(_ code: String) -> some View {
        let selected = channel == code
        return Button {
            channel = code
            submitError = nil
        } label: {
            HStack(spacing: 12) {
                OCIconTile(icon: channelIcon(code), tint: channelColor(code), size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(channelTitle(code))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Text(channelSubtitle(code))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Spacer(minLength: 6)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundColor(selected ? OCTheme.primary : OCTheme.separator)
            }
            .padding(.horizontal, 12)
            .frame(height: 56)
            .background(selected ? OCTheme.primary.opacity(0.06) : OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? OCTheme.primary.opacity(0.5) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var submitArea: some View {
        VStack(spacing: 8) {
            OCPrimaryButton(
                title: channel == "usdt" ? "生成 USDT 收款信息" : "立即充值",
                loading: submitting,
                enabled: canSubmit,
                action: submit
            )
            if let submitError {
                Text(submitError)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .multilineTextAlignment(.center)
            }
            Text("支付完成后自动到账，请勿重复支付")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 支付卡片

    private func paymentCard(_ order: RechargeOrder) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(order.channel == "usdt" ? "USDT 转账" : "扫码支付")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                Text(order.statusTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(orderStatusColor(order))
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(orderStatusColor(order).opacity(0.12))
                    .clipShape(Capsule())
            }

            if order.isPaid {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(OCTheme.online)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("充值成功")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                        Text("\(Formatters.coins(order.coins)) 橘子币已到账")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
            } else if order.isClosed {
                Text("订单\(order.statusTitle)，请重新发起充值")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.danger)
            } else if order.channel == "usdt" {
                usdtBlock
            } else {
                epayBlock(order)
            }

            if order.isPending {
                HStack(spacing: 6) {
                    ProgressView().scaleEffect(0.7)
                    Text("每 3 秒自动查询到账状态")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                Button("刷新订单状态") {
                    Task { await pollOnce(order.id) }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.primary)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .ocCardStyle()
        .padding(.horizontal, 14)
    }

    private func epayBlock(_ order: RechargeOrder) -> some View {
        let qr = (created?.qrCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackQR = (order.qrCode).trimmingCharacters(in: .whitespacesAndNewlines)
        let payURL = (created?.payUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackPayURL = order.payUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = qr.isEmpty ? fallbackQR : qr
        let link = payURL.isEmpty ? fallbackPayURL : payURL
        return VStack(spacing: 10) {
            if !content.isEmpty {
                HStack {
                    Spacer()
                    RechargeQRCodeView(text: content, size: 170)
                    Spacer()
                }
                Text("请使用\(channelTitle(order.channel))扫码支付 ¥\(yuanText(order.amountFen))")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                Text("请在支付页面完成付款")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
            }
            if !link.isEmpty {
                Button("打开支付页面") {
                    openPayURL(link)
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(OCTheme.primary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private var usdtBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                RechargeQRCodeView(text: activeUSDTAddress, size: 166)
                Spacer()
            }
            Text("TRC20 收款地址")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
            HStack(spacing: 8) {
                Text(activeUSDTAddress.isEmpty ? "收款地址未配置" : activeUSDTAddress)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(2)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Button("复制") {
                    copy(activeUSDTAddress)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.primary)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(OCTheme.primary.opacity(0.1))
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }
            infoRow("转账金额", activeUSDTAmount.isEmpty ? "—" : "\(activeUSDTAmount) USDT", color: OCTheme.primary)
            infoRow("到账橘子币", "\(Formatters.coins(activeOrder?.coins ?? 0)) 橘子币")
            Text("请使用 TRC20 网络转账，金额须与上方完全一致，否则无法自动到账。")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func infoRow(_ title: String, _ value: String, color: Color = OCTheme.text) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
                .multilineTextAlignment(.trailing)
        }
    }

    // MARK: - 订单

    private var ordersCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("充值记录")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if ordersLoading {
                    ProgressView().scaleEffect(0.7)
                } else if !orders.isEmpty {
                    Text("最近 \(orders.count) 笔")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 46)

            if ordersLoading && orders.isEmpty {
                OCLoadingView()
            } else if orders.isEmpty {
                OCEmptyState(icon: "doc.text", title: "暂无充值记录")
                    .padding(.vertical, 4)
            } else {
                ForEach(orders) { order in
                    orderRow(order)
                    if order.id != orders.last?.id { OCDivider(inset: 56) }
                }
            }
        }
        .ocCardStyle()
        .padding(.horizontal, 14)
    }

    private func orderRow(_ order: RechargeOrder) -> some View {
        HStack(spacing: 12) {
            OCIconTile(
                icon: channelIcon(order.channel),
                tint: channelColor(order.channel),
                size: 36
            )
            VStack(alignment: .leading, spacing: 3) {
                Text("\(channelTitle(order.channel)) · \(Formatters.coins(order.coins)) 橘子币")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(TimeText.feed(order.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                Text("¥\(yuanText(order.amountFen))")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text(order.statusTitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(orderStatusColor(order))
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .background(orderStatusColor(order).opacity(0.12))
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func orderStatusColor(_ order: RechargeOrder) -> Color {
        if order.isPaid { return OCTheme.online }
        if order.isClosed { return OCTheme.danger }
        return OCTheme.primary
    }

    // MARK: - 数据

    private func load() async {
        if options == nil { loading = true }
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
        if rechargeEnabled { await loadOrders() }
    }

    private func loadOrders() async {
        guard !ordersLoading else { return }
        ordersLoading = true
        do {
            let response: RechargeOrdersResponse = try await APIClient.shared.get(
                "/wallet/recharge/orders",
                query: ["limit": "20"]
            )
            orders = response.orders.sorted { $0.id > $1.id }
            if currentOrder == nil, let pending = orders.first(where: { $0.isPending }) {
                currentOrder = pending
                startPolling(orderId: pending.id)
            }
        } catch {
            // 订单列表失败不影响充值表单。
        }
        ordersLoading = false
    }

    private func normalizeChannel() {
        let codes = channelCodes
        if !codes.contains(channel) { channel = codes.first ?? "" }
    }

    private func submit() {
        guard canSubmit, let options else { return }
        guard options.enabled else {
            submitError = "充值功能暂未开放"
            return
        }
        guard !channel.isEmpty else {
            submitError = "请选择支付方式"
            return
        }
        guard fen > 0 else {
            submitError = "请输入正确的充值金额"
            return
        }
        guard amountError == nil else {
            submitError = amountError
            return
        }
        submitError = nil
        submitting = true
        let body: APIClient.JSONBody = ["channel": channel, "amountFen": fen]
        Task {
            do {
                let result: RechargeCreateResult = try await APIClient.shared.post(
                    "/wallet/recharge",
                    body: body
                )
                created = result
                currentOrder = result.order
                amountText = ""
                await loadOrders()
                if result.order.id > 0 { startPolling(orderId: result.order.id) }
                let link = result.payUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                if channel != "usdt", !link.isEmpty { openPayURL(link) }
            } catch {
                submitError = OCPageError.text(of: error)
            }
            submitting = false
        }
    }

    private func startPolling(orderId: Int) {
        pollTask?.cancel()
        guard orderId > 0 else { return }
        pollTask = Task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 3_000_000_000)
                } catch {
                    return
                }
                if Task.isCancelled { return }
                do {
                    let response: RechargeOrderResponse = try await APIClient.shared.get(
                        "/wallet/recharge/\(orderId)"
                    )
                    await handle(response.order)
                    if response.order.isPaid || response.order.isClosed { return }
                } catch {
                    // 网络波动时继续下一轮。
                }
            }
        }
    }

    private func pollOnce(_ orderId: Int) async {
        guard orderId > 0 else { return }
        do {
            let response: RechargeOrderResponse = try await APIClient.shared.get(
                "/wallet/recharge/\(orderId)"
            )
            await handle(response.order)
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
    }

    private func handle(_ order: RechargeOrder) async {
        currentOrder = order
        if let index = orders.firstIndex(where: { $0.id == order.id }) {
            orders[index] = order
        } else if order.id > 0 {
            orders.insert(order, at: 0)
        }
        if order.isPaid {
            if paidOrderId != order.id {
                paidOrderId = order.id
                await app.refreshMe()
                app.showToast("充值到账 \(order.coins) 橘子币")
                await loadOrders()
            }
            pollTask?.cancel()
        } else if order.isClosed {
            app.showToast("订单\(order.statusTitle)，请重新下单")
            pollTask?.cancel()
        }
    }

    private func openPayURL(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let url = URL(string: value) else {
            app.showToast("支付链接无效")
            return
        }
        UIApplication.shared.open(url)
    }

    private func copy(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        UIPasteboard.general.string = value
        app.showToast("已复制")
    }

    private func sanitizeAmount(_ raw: String) -> String {
        var result = ""
        var hasDot = false
        var decimals = 0
        for character in raw {
            if character.isNumber {
                if hasDot {
                    guard decimals < 2 else { continue }
                    decimals += 1
                }
                result.append(character)
            } else if character == ".", !hasDot {
                hasDot = true
                result.append(character)
            }
        }
        if result.hasPrefix(".") { result = "0" + result }
        return result
    }

    private func yuanText(_ fen: Int) -> String {
        let value = Double(max(0, fen)) / 100
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") && text.contains(".") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text.isEmpty ? "0" : text
    }

    private func channelTitle(_ code: String) -> String {
        switch code {
        case "alipay": return "支付宝"
        case "wechat": return "微信支付"
        case "usdt": return "USDT"
        default: return code.isEmpty ? "在线支付" : code
        }
    }

    private func channelSubtitle(_ code: String) -> String {
        switch code {
        case "alipay": return "支付宝扫码支付"
        case "wechat": return "微信扫码支付"
        case "usdt": return "TRC20 网络转账"
        default: return "在线支付"
        }
    }

    private func channelIcon(_ code: String) -> String {
        switch code {
        case "alipay": return "a.circle.fill"
        case "wechat": return "message.fill"
        case "usdt": return "dollarsign.circle.fill"
        default: return "creditcard.fill"
        }
    }

    private func channelColor(_ code: String) -> Color {
        switch code {
        case "alipay": return Color(hex: 0x1677FF)
        case "wechat": return Color(hex: 0x2AAE68)
        case "usdt": return Color(hex: 0x26A17B)
        default: return OCTheme.primary
        }
    }
}

// MARK: - 二维码

private struct RechargeQRCodeView: View {
    let text: String
    var size: CGFloat = 170

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white)
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 26, weight: .light))
                        .foregroundColor(OCTheme.tertiaryText)
                    Text("二维码不可用")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OCTheme.separator, lineWidth: 0.5)
        )
        .task(id: text) {
            image = RechargeQRCode.image(text)
        }
    }
}

private enum RechargeQRCode {
    static func image(_ text: String) -> UIImage? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let data = value.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
