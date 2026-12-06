import SwiftUI
import Foundation
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

@MainActor
struct RechargeView: View {
    private let onPaid: () -> Void

    @EnvironmentObject private var app: AppState

    @State private var options: RechargeOptions?
    @State private var loading = true
    @State private var errorText: String?
    @State private var orders: [RechargeOrder] = []
    @State private var ordersLoading = false
    @State private var ordersError: String?

    @State private var amountText = ""
    @State private var channel = "alipay"
    @State private var submitting = false
    @State private var submitError: String?

    @State private var created: RechargeCreateResult?
    @State private var currentOrder: RechargeOrder?
    @State private var paidOrderId: Int?
    @State private var pollTask: Task<Void, Never>?

    init(initialOptions: RechargeOptions? = nil, onPaid: @escaping () -> Void = {}) {
        _options = State(initialValue: initialOptions)
        self.onPaid = onPaid
    }

    private var coins: Int {
        app.me?.coinBalance ?? 0
    }

    private var rechargeOpen: Bool {
        options?.isEnabled == true && app.publicConfig?.walletRechargeEnabled != false
    }

    private var coinRate: Double {
        options?.coinRateValue ?? 100
    }

    private var usdtRate: Double {
        options?.usdtRateValue ?? 1
    }

    private var minFen: Int {
        options?.minFenValue ?? 100
    }

    private var maxFen: Int {
        options?.maxFenValue ?? 1_000_000
    }

    private var channelCodes: [String] {
        guard let options else { return [] }
        return ["alipay", "wechat", "usdt"].filter { code in
            switch code {
            case "alipay": return options.alipayEnabled
            case "wechat": return options.wechatEnabled
            case "usdt": return options.usdtEnabled
            default: return false
            }
        }
    }

    private var amountYuan: Double {
        let raw = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(raw), value.isFinite, value > 0 else { return 0 }
        return value
    }

    private var amountFen: Int {
        let cents = (amountYuan * 100).rounded()
        guard cents.isFinite, cents > 0 else { return 0 }
        return Int(min(cents, 100_000_001))
    }

    private var estimatedCoins: Int {
        guard amountFen > 0 else { return 0 }
        return max(1, Int((Double(amountFen) / 100 * coinRate).rounded()))
    }

    private var estimatedUSDT: Double {
        guard usdtRate > 0 else { return 0 }
        return Double(estimatedCoins) / usdtRate
    }

    private var amountError: String? {
        guard amountFen > 0 else { return nil }
        if amountFen < minFen {
            return "单笔充值不能低于 ¥\(yuan(minFen))"
        }
        if amountFen > maxFen {
            return "单笔充值不能超过 ¥\(yuan(maxFen))"
        }
        return nil
    }

    private var canSubmit: Bool {
        rechargeOpen
            && !channelCodes.isEmpty
            && channelCodes.contains(channel)
            && amountFen >= minFen
            && amountFen <= maxFen
            && !submitting
    }

    private var activeOrder: RechargeOrder? {
        currentOrder ?? created?.order
    }

    private var usdtAddressText: String {
        let fromResult = nonEmpty(created?.usdtAddress)
        if !fromResult.isEmpty { return fromResult }
        return options?.usdtAddressValue ?? ""
    }

    private var quickColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
    }

    private let quickAmounts = [1, 5, 10, 20, 50, 100]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                balanceCard
                    .padding(.top, 14)

                if loading && options == nil {
                    OCLoadingView()
                        .padding(.top, 30)
                } else if let errorText, options == nil {
                    OCErrorView(message: errorText) {
                        Task { await load(showLoading: true) }
                    }
                    .padding(.top, 20)
                } else if !rechargeOpen {
                    OCEmptyState(icon: "creditcard", title: "充值功能暂未开放", subtitle: "可稍后再来查看")
                        .padding(.top, 20)
                } else {
                    if channelCodes.isEmpty {
                        OCEmptyState(icon: "creditcard", title: "暂无可用的充值渠道", subtitle: "请稍后再试")
                    } else {
                        amountCard
                        channelCard
                        submitArea
                    }

                    if let order = activeOrder {
                        paymentCard(order)
                    }

                    ordersCard
                }

                Spacer(minLength: 30)
            }
            .padding(.bottom, 24)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("橘子币充值")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .refreshable {
            await refresh()
        }
        .task {
            await load(showLoading: options == nil)
        }
        .onDisappear {
            stopPolling()
        }
    }

    private var balanceCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 44, height: 44)
                Image(systemName: "yensign.circle.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("当前余额")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.9))
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Format.coins(coins))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                    Text("橘子币")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                }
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
        .background(OCTheme.coverGradient)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
    }

    private var amountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("充值金额")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                Text("¥\(yuan(minFen)) 起")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("¥")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(OCTheme.text)

                TextField("0.00", text: $amountText)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundColor(OCTheme.text)
                    .keyboardType(.decimalPad)
                    .textInputAutocapitalization(.never)

                if !amountText.isEmpty {
                    Button {
                        amountText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.65))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 58)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            LazyVGrid(columns: quickColumns, spacing: 8) {
                ForEach(quickAmounts, id: \.self) { value in
                    quickAmountButton(value)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.gold)
                Text("预计到账 \(Format.coins(estimatedCoins)) 橘子币")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.goldText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(OCTheme.cream)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            if channel == "usdt" {
                Text("预计需支付 \(trimNumber(estimatedUSDT)) USDT · 1 USDT ≈ \(trimNumber(usdtRate)) 橘子币")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            if let amountError {
                OCFieldError(text: amountError)
            }

            Text("单笔 ¥\(yuan(minFen)) - ¥\(yuan(maxFen))")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        .padding(.horizontal, 16)
        .onChange(of: amountText) { value in
            let cleaned = sanitizeAmount(value)
            if cleaned != value {
                amountText = cleaned
            }
        }
    }

    private func quickAmountButton(_ value: Int) -> some View {
        let selected = amountFen == value * 100
        return Button {
            amountText = "\(value)"
            OCHaptics.selection()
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
        .buttonStyle(OCPressButtonStyle())
    }

    private var channelCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("支付方式")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(OCTheme.text)

            ForEach(channelCodes, id: \.self) { code in
                channelRow(code)
            }
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func channelRow(_ code: String) -> some View {
        let meta = channelMeta(code)
        let selected = channel == code
        return Button {
            channel = code
            OCHaptics.selection()
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(meta.color.opacity(0.13))
                        .frame(width: 38, height: 38)
                    Image(systemName: meta.icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(meta.color)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(meta.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Text(meta.subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundColor(selected ? OCTheme.primary : OCTheme.separator)
            }
            .padding(.horizontal, 12)
            .frame(height: 58)
            .background(selected ? OCTheme.primary.opacity(0.06) : OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? OCTheme.primary.opacity(0.55) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func channelMeta(_ code: String) -> (title: String, subtitle: String, icon: String, color: Color) {
        switch code {
        case "alipay":
            return (
                title: "支付宝",
                subtitle: "支付宝扫码支付",
                icon: "a.circle.fill",
                color: Color(hex: 0x1677FF)
            )
        case "wechat":
            return (
                title: "微信支付",
                subtitle: "微信扫码支付",
                icon: "message.fill",
                color: Color(hex: 0x2AAE68)
            )
        case "usdt":
            return (
                title: "USDT",
                subtitle: "TRC20 网络转账",
                icon: "dollarsign.circle.fill",
                color: Color(hex: 0x26A17B)
            )
        default:
            return (
                title: code.isEmpty ? "充值" : code,
                subtitle: "在线支付",
                icon: "creditcard.fill",
                color: OCTheme.primary
            )
        }
    }

    private var submitArea: some View {
        VStack(spacing: 10) {
            OCPrimaryButton(title: submitTitle, loading: submitting, enabled: canSubmit) {
                submit()
            }

            if let submitError {
                OCFieldError(text: submitError)
            }

            Text("支付完成后自动到账，请勿重复支付")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.horizontal, 16)
    }

    private var submitTitle: String {
        if channel == "usdt" {
            return amountFen > 0 ? "生成 USDT 收款信息" : "请选择充值金额"
        }
        return amountFen > 0 ? "立即充值 ¥\(yuan(amountFen))" : "请选择充值金额"
    }

    private func paymentCard(_ order: RechargeOrder) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(order.channel == "usdt" ? "USDT 转账" : "扫码支付")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)

                Spacer()

                Text(order.statusTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(statusColor(order))
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(statusColor(order).opacity(0.12))
                    .clipShape(Capsule())
            }

            if order.isPaid {
                paidBlock(order)
            } else if order.isExpired || order.isFailed {
                failedBlock(order)
            } else if order.channel == "usdt" {
                usdtPayBlock(order)
            } else {
                epayPayBlock(order)
            }

            if order.isPending {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.7)
                    Text("每 3 秒自动查询到账状态")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)

                Button("刷新订单状态") {
                    checkNow()
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.primary)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func paidBlock(_ order: RechargeOrder) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 34))
                .foregroundColor(OCTheme.online)
            VStack(alignment: .leading, spacing: 3) {
                Text("充值成功")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text("\(Format.coins(order.coins)) 橘子币已到账")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    private func failedBlock(_ order: RechargeOrder) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(order.isExpired ? "订单已过期" : "订单支付失败")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.danger)
            Text("请重新选择金额发起充值")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    private func epayPayBlock(_ order: RechargeOrder) -> some View {
        VStack(spacing: 12) {
            let qrText = orderQRCode(order)
            let urlText = orderPayURL(order)

            if !qrText.isEmpty {
                RechargeQRCodeView(text: qrText, size: 176)
                Text("请使用\(order.channelTitle)扫码支付 ¥\(yuan(order.amountFen))")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "creditcard")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(OCTheme.primary)
                    Text("请在支付页面完成付款")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            }

            if !urlText.isEmpty {
                OCSecondaryButton(title: "打开支付页面") {
                    openPayURL(urlText)
                }
            }
        }
    }

    private func usdtPayBlock(_ order: RechargeOrder) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                RechargeQRCodeView(text: usdtAddressText, size: 172)
                Spacer()
            }

            Text("TRC20 收款地址")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)

            HStack(spacing: 8) {
                Text(usdtAddressText.isEmpty ? "收款地址未配置" : usdtAddressText)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(2)
                    .textSelection(.enabled)

                Spacer(minLength: 4)

                Button {
                    copy(usdtAddressText)
                } label: {
                    Text("复制")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(OCTheme.primary.opacity(0.1))
                        .clipShape(Capsule())
                }
                .buttonStyle(OCPressButtonStyle())
                .disabled(usdtAddressText.isEmpty)
                .opacity(usdtAddressText.isEmpty ? 0.45 : 1)
            }
            .padding(12)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            infoRow("转账金额", "\(usdtAmountText(order)) USDT", valueColor: OCTheme.primary)
            infoRow("到账橘子币", "\(Format.coins(order.coins)) 橘子币")
            infoRow("参考汇率", "1 USDT ≈ \(trimNumber(usdtRate)) 橘子币")

            Text("请使用 TRC20 网络转账，金额须与上方完全一致，否则无法自动到账。")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func infoRow(_ title: String, _ value: String, valueColor: Color = OCTheme.text) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(valueColor)
                .multilineTextAlignment(.trailing)
        }
    }

    private var ordersCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("充值记录")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if ordersLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                } else if !orders.isEmpty {
                    Text("最近 \(orders.count) 笔")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            if ordersLoading && orders.isEmpty {
                OCLoadingView()
            } else if let ordersError, orders.isEmpty {
                VStack(spacing: 8) {
                    Text(ordersError)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    Button("重试") {
                        Task { await loadOrders() }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else if orders.isEmpty {
                OCEmptyState(icon: "doc.text", title: "还没有充值记录", subtitle: "充值成功后会在这里显示")
                    .padding(.vertical, 6)
            } else {
                ForEach(orders) { order in
                    orderRow(order)
                    if order.id != orders.last?.id {
                        OCRowDivider(leading: 56)
                    }
                }
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func orderRow(_ order: RechargeOrder) -> some View {
        let meta = channelMeta(order.channel)
        let tint = statusColor(order)
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(meta.color.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: meta.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(meta.color)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("\(order.channelTitle) · \(Format.coins(order.coins)) 橘子币")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(orderDetailText(order))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 4) {
                Text(order.amountLabel)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(order.statusTitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(tint)
                    .padding(.horizontal, 7)
                    .frame(height: 18)
                    .background(tint.opacity(0.12))
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private func orderDetailText(_ order: RechargeOrder) -> String {
        let time = TimeText.feed(order.createdAt)
        if order.channelKey == "usdt" {
            return time.isEmpty ? "TRC20" : "\(time) · TRC20"
        }
        return time
    }

    private func statusColor(_ order: RechargeOrder) -> Color {
        if order.isPaid { return OCTheme.online }
        if order.isExpired || order.isFailed { return OCTheme.danger }
        return OCTheme.primary
    }

    private func orderPayURL(_ order: RechargeOrder) -> String {
        let fromResult = nonEmpty(created?.payUrl)
        return fromResult.isEmpty ? nonEmpty(order.payUrl) : fromResult
    }

    private func orderQRCode(_ order: RechargeOrder) -> String {
        let fromResult = nonEmpty(created?.qrCode)
        return fromResult.isEmpty ? nonEmpty(order.qrCode) : fromResult
    }

    private func usdtAmountText(_ order: RechargeOrder) -> String {
        let value = nonEmpty(order.usdtAmount)
        if !value.isEmpty { return value }
        let fromResult = nonEmpty(created?.usdtAmount)
        if !fromResult.isEmpty { return fromResult }
        return trimNumber(estimatedUSDT)
    }

    private func submit() {
        guard canSubmit else { return }
        ocHideKeyboard()
        submitError = nil
        submitting = true
        let fen = amountFen
        let selected = channel

        Task { @MainActor in
            defer { submitting = false }
            do {
                let result = try await APIClient.shared.createRecharge(
                    channel: selected,
                    amountFen: fen
                )
                created = result
                currentOrder = result.order

                if let order = result.order {
                    apply(order)
                    amountText = ""
                    if order.channel == "usdt" {
                        app.showToast("请按页面提示完成 USDT 转账")
                    } else {
                        openPayURL(orderPayURL(order))
                    }
                    startPolling(orderId: order.id)
                } else {
                    submitError = "订单创建异常，请稍后重试"
                }

                await loadOrders()
            } catch let error as ApiError {
                submitError = error.message
            } catch {
                submitError = "网络异常，请稍后重试"
            }
        }
    }

    private func startPolling(orderId: Int) {
        stopPolling()
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                do {
                    let order = try await APIClient.shared.fetchRechargeOrder(id: orderId)
                    guard !Task.isCancelled else { return }
                    apply(order)

                    if order.isPaid {
                        await handlePaid(order)
                        stopPolling()
                        return
                    }
                    if order.isExpired || order.isFailed {
                        app.showToast(order.isExpired ? "订单已过期，请重新下单" : "订单支付失败，请重试")
                        await loadOrders()
                        stopPolling()
                        return
                    }
                } catch let error as ApiError {
                    if case .unauthorized = error { return }
                } catch {
                }

                do {
                    try await Task.sleep(nanoseconds: 3_000_000_000)
                } catch {
                    return
                }
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func refresh() async {
        await load(showLoading: false)
        guard let order = activeOrder, order.isPending else { return }
        await pollOrderOnce(order.id)
    }

    private func checkNow() {
        guard let id = activeOrder?.id else { return }
        Task { @MainActor in
            await pollOrderOnce(id)
        }
    }

    private func pollOrderOnce(_ id: Int) async {
        do {
            let order = try await APIClient.shared.fetchRechargeOrder(id: id)
            apply(order)
            if order.isPaid {
                await handlePaid(order)
                stopPolling()
            }
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            app.showToast(error.message)
        } catch {
            app.showToast("网络异常，请稍后重试")
        }
    }

    private func handlePaid(_ order: RechargeOrder) async {
        guard paidOrderId != order.id else { return }
        paidOrderId = order.id
        await app.refreshMeFromServer()
        onPaid()
        await loadOrders()
        OCHaptics.success()
        app.showToast("充值成功，橘子币已到账")
    }

    private func apply(_ order: RechargeOrder) {
        currentOrder = order
        if let index = orders.firstIndex(where: { $0.id == order.id }) {
            orders[index] = order
        } else {
            orders.insert(order, at: 0)
            if orders.count > 20 {
                orders.removeLast(orders.count - 20)
            }
        }
    }

    private func load(showLoading: Bool = false) async {
        if showLoading { loading = true }
        defer { loading = false }

        await app.loadPublicConfig()
        normalizeChannel()

        do {
            let fetched = try await APIClient.shared.fetchRechargeOptions()
            options = fetched
            normalizeChannel()
            errorText = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if options == nil { errorText = error.message }
        } catch {
            if options == nil { errorText = "网络异常，请稍后重试" }
        }

        if options?.isEnabled == true {
            await loadOrders()
        }
    }

    private func loadOrders() async {
        guard !ordersLoading else { return }
        ordersLoading = true
        defer { ordersLoading = false }

        do {
            let list = try await APIClient.shared.fetchRechargeOrders(limit: 20)
            orders = list.sorted { $0.id > $1.id }
            ordersError = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if orders.isEmpty { ordersError = error.message }
        } catch {
            if orders.isEmpty { ordersError = "网络异常，请稍后重试" }
        }
    }

    private func normalizeChannel() {
        let available = channelCodes
        if !available.contains(channel), let first = available.first {
            channel = first
        }
    }

    private func openPayURL(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        guard let url = URL(string: value) else {
            app.showToast("支付链接无效")
            return
        }
        UIApplication.shared.open(url)
    }

    private func copy(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        UIPasteboard.general.string = value
        OCHaptics.success()
        app.showToast("已复制")
    }

    private func nonEmpty(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func yuan(_ fen: Int) -> String {
        trimNumber(Double(fen) / 100)
    }

    private func trimNumber(_ value: Double, digits: Int = 2) -> String {
        guard value.isFinite else { return "0" }
        var text = String(format: "%.\(max(0, digits))f", value)
        while text.hasSuffix("0") && text.contains(".") {
            text.removeLast()
        }
        if text.hasSuffix(".") {
            text.removeLast()
        }
        return text.isEmpty ? "0" : text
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
        if result.hasPrefix(".") {
            result = "0" + result
        }
        return result
    }
}

private struct RechargeQRCodeView: View {
    let text: String
    var size: CGFloat = 176

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .padding(10)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(Color(hex: 0xB0B0B8))
                    Text("二维码不可用")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: 0x8C8C92))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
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
