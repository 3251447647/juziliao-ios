import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// 充值橘子币：余额头图、金额、支付方式、下单、二维码 / USDT 信息、订单状态轮询。
/// 对齐 Android `RechargeScreen`：余额卡圆角 18、金额卡 / 支付方式卡圆角 20 带橙色标题条、
/// 快捷金额胶囊 32 高、渠道块 84 高。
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
    @State private var pollTask: Task<Void, Never>?

    private let quickAmounts = [1, 5, 10, 20, 50, 100]
    private let maxYuan = 1_000_000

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
        guard fen > 0 else { return nil }
        if let minFen = options?.minFen, minFen > 0, fen < minFen {
            return "单笔最低充值 \(yuanText(minFen)) 元"
        }
        if let maxFen = options?.maxFen, maxFen > 0, fen > maxFen {
            return "单笔最高充值 \(yuanText(maxFen)) 元"
        }
        if Double(amountText) ?? 0 > Double(maxYuan) {
            return "单笔最高充值 \(maxYuan) 元"
        }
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
                    if let order = activeOrder {
                        paymentCard(order)
                    }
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

    // MARK: - 余额头图

    private var balanceHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "yensign.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(OCTheme.card)
                Text("橘子币余额")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.card.opacity(0.9))
                Spacer(minLength: 6)
                if let rate = options?.coinRate, rate > 0 {
                    Text("1 元 = \(rateText(rate)) 橘子币")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.card.opacity(0.85))
                }
            }
            Text(Formatters.coins(coins))
                .font(.system(size: 34, weight: .bold))
                .foregroundColor(OCTheme.card)
                .lineLimit(1)
                .padding(.top, 8)
            Text("充值实时到账，可用于会员、靓号等消费")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.card.opacity(0.85))
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(OCTheme.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(14)
    }

    // MARK: - 金额

    private var amountCard: some View {
        RechargeSectionCard(title: "充值金额") {
            VStack(alignment: .leading, spacing: 0) {
                Text("金额（元）")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.text)
                HStack(spacing: 8) {
                    TextField("请输入充值金额", text: $amountText)
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .keyboardType(.decimalPad)
                        .onChange(of: amountText) { value in
                            let clean = sanitizeAmount(value)
                            if clean != value { amountText = clean }
                            submitError = nil
                        }
                    Text("元")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous)
                        .stroke(amountError == nil ? OCTheme.separator : OCTheme.danger, lineWidth: 1)
                )
                .padding(.top, 8)

                FlowLayout(spacing: 8) {
                    ForEach(quickAmounts, id: \.self) { value in
                        quickChip(value)
                    }
                }
                .padding(.top, 12)

                if estimatedCoins > 0 {
                    Text("预计到账 \(estimatedCoins) 橘子币")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.orange)
                        .padding(.top, 12)
                }

                if let amountError {
                    Text(amountError)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.danger)
                        .padding(.top, 6)
                } else if let hint = rangeHint {
                    Text(hint)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 6)
                }
            }
            .padding(.leading, 15)
            .padding(.trailing, 15)
            .padding(.bottom, 16)
        }
    }

    private var rangeHint: String? {
        let minFen = options?.minFen ?? 0
        let maxFen = options?.maxFen ?? 0
        if minFen > 0 && maxFen > 0 { return "单笔 \(yuanText(minFen)) - \(yuanText(maxFen)) 元" }
        if minFen > 0 { return "单笔最低 \(yuanText(minFen)) 元" }
        if maxFen > 0 { return "单笔最高 \(yuanText(maxFen)) 元" }
        return nil
    }

    private func quickChip(_ value: Int) -> some View {
        let selected = amountText.trimmingCharacters(in: .whitespacesAndNewlines) == "\(value)"
        return Button {
            amountText = "\(value)"
            submitError = nil
        } label: {
            Text("\(value) 元")
                .font(.system(size: 12, weight: selected ? .medium : .regular))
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
    }

    // MARK: - 支付方式

    private var channelCard: some View {
        RechargeSectionCard(title: "支付方式") {
            VStack(alignment: .leading, spacing: 0) {
                if channelCodes.isEmpty {
                    Text("暂无可用支付方式")
                        .font(.system(size: 12))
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

    private func channelOption(_ code: String) -> some View {
        let selected = channel == code
        return Button {
            channel = code
            submitError = nil
        } label: {
            VStack(spacing: 6) {
                Image(systemName: channelIcon(code))
                    .font(.system(size: 20))
                    .foregroundColor(selected ? OCTheme.orange : OCTheme.secondaryText)
                Text(channelTitle(code))
                    .font(.system(size: 13, weight: selected ? .medium : .regular))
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
    }

    // MARK: - 提交

    private var submitArea: some View {
        VStack(spacing: 10) {
            Button(action: submit) {
                Text(submitting ? "下单中…" : "确认充值")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.card)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
                    .opacity(canSubmit ? 1 : 0.5)
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)

            if let submitError {
                Text(submitError)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .multilineTextAlignment(.center)
            }
            Text("支付完成后自动到账，若长时间未到账可返回本页刷新")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    // MARK: - 支付信息

    private func paymentCard(_ order: RechargeOrder) -> some View {
        RechargeSectionCard(title: order.channel == "usdt" ? "USDT 转账" : "扫码支付") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(channelTitle(order.channel))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(OCTheme.text)
                    Text(order.statusTitle)
                        .font(.system(size: 11))
                        .foregroundColor(orderStatusColor(order))
                    Spacer(minLength: 6)
                    Text("¥\(yuanText(order.amountFen))")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                }

                if order.isPaid {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 28))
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
                    Button("刷新订单状态") {
                        Task { await pollOnce(order.id) }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.orange)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 15)
            .padding(.bottom, 16)
        }
    }

    private func epayBlock(_ order: RechargeOrder) -> some View {
        let qr = (created?.qrCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackQR = order.qrCode.trimmingCharacters(in: .whitespacesAndNewlines)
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
                .font(.system(size: 13))
                .foregroundColor(OCTheme.orange)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(OCTheme.orangeSoft)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .buttonStyle(.plain)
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
                    UIPasteboard.general.string = activeUSDTAddress
                    app.showToast("已复制")
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.orange)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(OCTheme.orangeSoft)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }
            infoRow("转账金额", activeUSDTAmount.isEmpty ? "—" : "\(activeUSDTAmount) USDT", color: OCTheme.orange)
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

    private var ordersTitle: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.text.fill")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.orange)
            Text("充值订单")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
            if !orders.isEmpty {
                Text("最近 \(orders.count) 笔")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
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

    private func orderRow(_ order: RechargeOrder) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("\(channelTitle(order.channel))充值")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(OCTheme.text)
                    Text(order.statusTitle)
                        .font(.system(size: 11))
                        .foregroundColor(orderStatusColor(order))
                }
                Text("¥\(yuanText(order.amountFen)) · \(order.coins) 橘子币")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                if order.createdAt > 0 {
                    Text(TimeText.full(order.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            Spacer(minLength: 8)
            Text(order.isPaid ? "+\(order.coins)" : "\(order.coins)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(order.isPaid ? OCTheme.goldBrand : OCTheme.secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func orderStatusColor(_ order: RechargeOrder) -> Color {
        if order.isPaid { return OCTheme.online }
        if order.isClosed { return OCTheme.danger }
        return OCTheme.orange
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
                if let order = currentOrder, order.isPending {
                    startPolling(order.id)
                }
            } catch {
                submitError = OCPageError.text(of: error)
            }
            submitting = false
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
            if order.isPaid { await app.refreshMe() }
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

    private func channelIcon(_ code: String) -> String {
        switch code {
        case "alipay": return "a.circle.fill"
        case "wechat": return "message.fill"
        case "usdt": return "bitcoinsign.circle.fill"
        default: return "creditcard.fill"
        }
    }

    private func channelTitle(_ code: String) -> String {
        switch code {
        case "alipay": return "支付宝"
        case "wechat": return "微信支付"
        case "usdt": return "USDT"
        default: return "在线支付"
        }
    }

    private func openPayURL(_ raw: String) {
        guard let url = URL(string: raw) else {
            app.showToast("支付链接无效")
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

/// 充值页分组卡：白底圆角 20 + 橙色标题条 16 Bold。
struct RechargeSectionCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                    .font(.system(size: 16, weight: .bold))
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

/// 换行布局：用于快捷金额胶囊（对齐 Compose FlowRow）。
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

/// 二维码渲染（CIQRCodeGenerator）。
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
                        .font(.system(size: 11))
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
