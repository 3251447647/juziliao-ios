import Foundation
import SwiftUI

// MARK: - 发送接口响应

/// POST /conversations/:id/red-packets、/transfers、/gifts 的公共外层：
/// { message, redPacketId|transferId|giftOrderId, coins }。
struct MoneySendResponse: Decodable {
    var message: Message?
    var redPacketId: Int = 0
    var transferId: Int = 0
    var giftOrderId: Int = 0
    var coins: Int = 0

    private enum CodingKeys: String, CodingKey {
        case message, redPacketId, transferId, giftOrderId, coins
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        message = try? c.decodeIfPresent(Message.self, forKey: .message)
        redPacketId = MoneyDecode.int(c, .redPacketId)
        transferId = MoneyDecode.int(c, .transferId)
        giftOrderId = MoneyDecode.int(c, .giftOrderId)
        coins = MoneyDecode.int(c, .coins)
    }
}

/// GET /gifts/catalog 响应：{ prettyIds: [...], vipLevels: [...] }。
struct GiftCatalogResponse: Decodable {
    var prettyIds: [GiftCatalogPrettyId] = []
    var vipLevels: [GiftCatalogVip] = []

    private enum CodingKeys: String, CodingKey { case prettyIds, vipLevels }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        prettyIds = ((try? c.decodeIfPresent([GiftCatalogPrettyId].self, forKey: .prettyIds))) ?? []
        vipLevels = ((try? c.decodeIfPresent([GiftCatalogVip].self, forKey: .vipLevels))) ?? []
    }
}

struct GiftCatalogPrettyId: Decodable, Identifiable, Hashable {
    var id: Int = 0
    var number: String = ""
    var title: String = ""
    var priceCoins: Int = 0
    var categoryName: String = ""

    private enum CodingKeys: String, CodingKey { case id, number, title, priceCoins, categoryName }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = MoneyDecode.int(c, .id)
        number = MoneyDecode.string(c, .number)
        title = MoneyDecode.string(c, .title)
        priceCoins = MoneyDecode.int(c, .priceCoins)
        categoryName = MoneyDecode.string(c, .categoryName)
    }
}

struct GiftCatalogVip: Decodable, Identifiable, Hashable {
    var level: Int = 0
    var name: String = ""
    var priceCoins: Int = 0
    var durationDays: Int = 0

    var id: Int { level }

    private enum CodingKeys: String, CodingKey { case level, name, priceCoins, durationDays }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        level = MoneyDecode.int(c, .level)
        name = MoneyDecode.string(c, .name)
        priceCoins = MoneyDecode.int(c, .priceCoins)
        durationDays = MoneyDecode.int(c, .durationDays)
    }
}

enum MoneyDecode {
    static func int<C: CodingKey>(_ container: KeyedDecodingContainer<C>, _ key: C) -> Int {
        if let value = try? container.decode(Int.self, forKey: key) { return value }
        if let value = try? container.decode(Double.self, forKey: key) { return Int(value) }
        if let value = try? container.decode(String.self, forKey: key), let number = Int(value) {
            return number
        }
        return 0
    }

    static func string<C: CodingKey>(_ container: KeyedDecodingContainer<C>, _ key: C) -> String {
        if let value = try? container.decode(String.self, forKey: key) { return value }
        if let value = try? container.decode(Int.self, forKey: key) { return String(value) }
        return ""
    }
}

// MARK: - 发送通道

enum MoneyComposerKind: String, Identifiable {
    case redPacket
    case transfer
    case gift

    var id: String { rawValue }

    var title: String {
        switch self {
        case .redPacket: return "发红包"
        case .transfer: return "转账"
        case .gift: return "送礼物"
        }
    }
}

/// 礼物目录里的一行，红包/转账/礼物共用同一个表单视图。
enum GiftSelection: Hashable {
    case pretty(GiftCatalogPrettyId)
    case vip(GiftCatalogVip)

    var priceCoins: Int {
        switch self {
        case .pretty(let item): return item.priceCoins
        case .vip(let item): return item.priceCoins
        }
    }

    var displayName: String {
        switch self {
        case .pretty(let item):
            let number = item.number
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? "靓号 \(number)" : "靓号 \(number)（\(title)）"
        case .vip(let item):
            let days = item.durationDays
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return days > 0 ? "\(name)（\(days) 天）" : name
        }
    }

    var giftType: String {
        switch self {
        case .pretty: return "pretty_id"
        case .vip: return "vip"
        }
    }
}

/// 分段选项：红包类型 / 礼物分类共用。
struct ChatSegOption: Identifiable, Hashable {
    let id: String
    let title: String
}

/// 群聊里可选接收人（红包专属 / 礼物接收人）。
struct MoneyReceiver: Identifiable, Hashable {
    let id: Int
    let name: String
    let avatar: String?
}

// MARK: - 发送表单

/// 对齐 Android `MoneyComposerDialog`：表单 → 支付密码两步。
/// 红包：金额/个数/祝福语；转账：金额/备注；礼物：选礼物 + 接收人。
/// 所有金额走「橘子币」，由服务端 `requirePaymentPassword` 校验支付密码。
@MainActor
struct ChatMoneySheet: View {
    let kind: MoneyComposerKind
    let conversationId: Int
    let isGroup: Bool
    let peerId: Int
    let peerName: String
    let myUserId: Int
    let coins: Int
    let hasPaymentPassword: Bool
    let receivers: [MoneyReceiver]
    /// 发送成功后回传落库消息（含卡片 payload），由聊天页合并进列表。
    let onSent: (Message) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppState

    @State private var packetKind = "lucky"
    @State private var amount = ""
    @State private var count = ""
    @State private var greeting = "恭喜发财，大吉大利"
    @State private var note = ""
    @State private var targetUserId = 0
    @State private var giftReceiverId = 0
    @State private var formError: String?

    @State private var catalog: GiftCatalogResponse?
    @State private var catalogLoading = false
    @State private var catalogError: String?
    @State private var giftTab = "pretty"
    @State private var selectedGift: GiftSelection?

    @State private var step = 0
    @State private var password = ""
    @State private var passwordWasSet = false
    @State private var showSetupHint = false
    @State private var sending = false
    @State private var sendError: String?

    /// 是否要先设置支付密码：本地已知未设置，或首次发送被服务端告知未设置。
    private var needsPasswordSetup: Bool {
        (!hasPaymentPassword && !passwordWasSet) || showSetupHint
    }

    private var groupReceivers: [MoneyReceiver] {
        receivers.filter { $0.id != myUserId }
    }

    private var peerLabel: String {
        let value = peerName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "对方" : value
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if step == 0 {
                            formContent
                        } else {
                            passwordContent
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
                }
                bottomAction
            }
            .background(OCTheme.background)
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundColor(OCTheme.secondaryText)
                        .disabled(sending)
                }
            }
        }
        .presentationDetents([.large])
        .task {
            selectedGift = nil
            if kind == .gift {
                await loadCatalog()
            }
            // 初始选中人：单聊固定为对方，群聊默认第一个可送成员。
            if giftReceiverId <= 0 {
                giftReceiverId = isGroup ? (groupReceivers.first?.id ?? 0) : peerId
            }
            if targetUserId <= 0 {
                targetUserId = groupReceivers.first?.id ?? 0
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    // MARK: 表单

    @ViewBuilder
    private var formContent: some View {
        balanceLine
        switch kind {
        case .redPacket: redPacketForm
        case .transfer: transferForm
        case .gift: giftForm
        }
        if let formError {
            Text(formError)
                .font(OCFont.bodySmall)
                .foregroundColor(OCTheme.danger)
        }
    }

    private var balanceLine: some View {
        Text("余额 \(coins) 橘子币")
            .font(OCFont.bodySmall)
            .foregroundColor(OCTheme.secondaryText)
    }

    @ViewBuilder
    private var redPacketForm: some View {
        if isGroup {
            segRow(
                options: [
                    ChatSegOption(id: "lucky", title: "拼手气"),
                    ChatSegOption(id: "average", title: "平均"),
                    ChatSegOption(id: "exclusive", title: "专属")
                ],
                selected: packetKind,
                onSelect: { packetKind = $0 }
            )
        }
        fieldCard(title: "金额（橘子币）") {
            TextField("请输入金额", text: $amount)
                .keyboardType(.numberPad)
                .font(OCFont.titleMedium)
                .foregroundColor(OCTheme.text)
        }
        if isGroup && packetKind != "exclusive" {
            fieldCard(title: "个数") {
                TextField("2–100 个", text: $count)
                    .keyboardType(.numberPad)
                    .font(OCFont.bodyLarge)
                    .foregroundColor(OCTheme.text)
            }
        }
        if isGroup && packetKind == "exclusive" {
            receiverPicker(
                title: "领取人",
                selected: targetUserId,
                onSelect: { targetUserId = $0 }
            )
        }
        fieldCard(title: "祝福语") {
            TextField("恭喜发财，大吉大利", text: $greeting)
                .font(OCFont.bodyLarge)
                .foregroundColor(OCTheme.text)
        }
    }

    @ViewBuilder
    private var transferForm: some View {
        fieldCard(title: "转账给对方") {
            Text(peerLabel)
                .font(OCFont.bodyLarge)
                .foregroundColor(OCTheme.text)
        }
        fieldCard(title: "金额（橘子币）") {
            TextField("请输入金额", text: $amount)
                .keyboardType(.numberPad)
                .font(OCFont.titleMedium)
                .foregroundColor(OCTheme.text)
        }
        fieldCard(title: "备注") {
            TextField("选填，最多 100 字", text: $note)
                .font(OCFont.bodyLarge)
                .foregroundColor(OCTheme.text)
        }
    }

    @ViewBuilder
    private var giftForm: some View {
        receiverPicker(
            title: "接收人",
            selected: giftReceiverId,
            onSelect: { giftReceiverId = $0 },
            allowPeerOnly: !isGroup
        )
        if catalogLoading {
            OCLoadingView(text: "加载礼物…")
                .frame(maxWidth: .infinity)
        } else if let catalogError {
            VStack(spacing: 8) {
                Text(catalogError)
                    .font(OCFont.bodySmall)
                    .foregroundColor(OCTheme.secondaryText)
                OCSecondaryButton(title: "重试") {
                    Task { await loadCatalog() }
                }
            }
        } else if let catalog {
            if !catalog.prettyIds.isEmpty {
                segRow(
                    options: giftCatalogTabs(catalog: catalog),
                    selected: giftTab,
                    onSelect: { giftTab = $0 }
                )
            }
            if giftTab == "vip" {
                ForEach(catalog.vipLevels) { item in
                    giftRow(
                        title: item.name,
                        subtitle: item.durationDays > 0 ? "\(item.durationDays) 天会员" : "会员",
                        price: item.priceCoins,
                        selected: selectedGift == .vip(item)
                    ) {
                        selectedGift = .vip(item)
                    }
                }
            } else {
                ForEach(catalog.prettyIds) { item in
                    giftRow(
                        title: "靓号 \(item.number)",
                        subtitle: item.categoryName.isEmpty ? item.title : item.categoryName,
                        price: item.priceCoins,
                        selected: selectedGift == .pretty(item)
                    ) {
                        selectedGift = .pretty(item)
                    }
                }
            }
            if catalog.prettyIds.isEmpty && catalog.vipLevels.isEmpty {
                Text("暂无可赠送的礼物")
                    .font(OCFont.bodySmall)
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
        }
        if let formError {
            Text(formError)
                .font(OCFont.bodySmall)
                .foregroundColor(OCTheme.danger)
        }
    }

    private func giftCatalogTabs(catalog: GiftCatalogResponse) -> [ChatSegOption] {
        var tabs: [ChatSegOption] = []
        if !catalog.prettyIds.isEmpty { tabs.append(ChatSegOption(id: "pretty", title: "靓号")) }
        if !catalog.vipLevels.isEmpty { tabs.append(ChatSegOption(id: "vip", title: "会员")) }
        if tabs.isEmpty { tabs.append(ChatSegOption(id: "pretty", title: "靓号")) }
        return tabs
    }

    private func segRow(
        options: [ChatSegOption],
        selected: String,
        onSelect: @escaping (String) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            ForEach(options) { option in
                Button {
                    onSelect(option.id)
                } label: {
                    Text(option.title)
                        .font(.system(size: 12.5, weight: selected == option.id ? .semibold : .regular))
                        .foregroundColor(selected == option.id ? OCTheme.orange : OCTheme.secondaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(selected == option.id ? OCTheme.orangeSoft : OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func receiverPicker(
        title: String,
        selected: Int,
        onSelect: @escaping (Int) -> Void,
        allowPeerOnly: Bool = false
    ) -> some View {
        let options: [MoneyReceiver] = allowPeerOnly
            ? [MoneyReceiver(id: peerId, name: peerLabel, avatar: nil)]
            : groupReceivers
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(OCFont.bodySmall)
                .foregroundColor(OCTheme.secondaryText)
            if options.isEmpty {
                Text("暂无可选成员")
                    .font(OCFont.bodySmall)
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(options) { member in
                            Button {
                                onSelect(member.id)
                            } label: {
                                VStack(spacing: 4) {
                                    OCAvatar(
                                        url: member.avatar,
                                        size: 42,
                                        corner: 12,
                                        name: member.name
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(
                                                selected == member.id ? OCTheme.orange : Color.clear,
                                                lineWidth: 2
                                            )
                                    )
                                    Text(member.name)
                                        .font(.system(size: 11))
                                        .foregroundColor(
                                            selected == member.id ? OCTheme.orange : OCTheme.secondaryText
                                        )
                                        .lineLimit(1)
                                        .frame(maxWidth: 56)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func fieldCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(OCFont.bodySmall)
                .foregroundColor(OCTheme.secondaryText)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func giftRow(
        title: String,
        subtitle: String,
        price: Int,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "gift.fill")
                    .font(.system(size: 18))
                    .foregroundColor(OCTheme.orange)
                    .frame(width: 34, height: 34)
                    .background(OCTheme.orangeSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(OCFont.bodyLarge)
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(OCFont.captionSmall)
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Text("\(price) 橘子币")
                    .font(OCFont.bodySmallMedium)
                    .foregroundColor(OCTheme.goldText)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundColor(selected ? OCTheme.orange : OCTheme.separator)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 支付密码

    @ViewBuilder
    private var passwordContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(stepSummary)
                .font(OCFont.bodyMedium)
                .foregroundColor(OCTheme.text)
            Text(needsPasswordSetup
                 ? "首次消费需设置 6 位数字支付密码，设置后仅用于站内消费验证"
                 : "请输入 6 位支付密码确认")
                .font(OCFont.bodySmall)
                .foregroundColor(OCTheme.secondaryText)
            SecureField("6 位支付密码", text: $password)
                .keyboardType(.numberPad)
                .font(OCFont.titleMedium)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onChange(of: password) { value in
                    let digits = value.filter { $0.isNumber }
                    if digits != value { password = String(digits.prefix(6)) }
                    if password.count > 6 { password = String(password.prefix(6)) }
                    sendError = nil
                }
            if let sendError {
                Text(sendError)
                    .font(OCFont.bodySmall)
                    .foregroundColor(OCTheme.danger)
            }
        }
    }

    private var stepSummary: String {
        switch kind {
        case .redPacket:
            let value = amount
            let pieces = isGroup && packetKind != "exclusive" ? max(1, Int(count) ?? 1) : 1
            return "发红包 \(value) 橘子币 · \(pieces) 个"
        case .transfer:
            return "转账 \(amount) 橘子币给 \(peerLabel)"
        case .gift:
            guard let selectedGift else { return "送礼物" }
            return "赠送 \(selectedGift.displayName) · \(selectedGift.priceCoins) 橘子币"
        }
    }

    @ViewBuilder
    private var bottomAction: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
            if step == 0 {
                OCPrimaryButton(title: "下一步") { goPassword() }
                    .padding(16)
            } else {
                HStack(spacing: 12) {
                    OCSecondaryButton(title: "上一步") {
                        step = 0
                        password = ""
                        sendError = nil
                    }
                    OCPrimaryButton(title: sending ? "处理中…" : "确认支付", loading: sending) {
                        confirmPassword()
                    }
                }
                .padding(16)
            }
        }
        .background(OCTheme.card)
    }

    // MARK: 逻辑

    private func goPassword() {
        formError = nil
        switch buildDraft() {
        case .failure(let message):
            formError = message
        case .success:
            password = ""
            sendError = nil
            step = 1
        }
    }

    private enum DraftResult {
        case success
        case failure(String)
    }

    private func buildDraft() -> DraftResult {
        let trimmedAmount = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .redPacket:
            guard let value = Int(trimmedAmount), value > 0 else { return .failure("请输入红包金额") }
            if value > 100000 { return .failure("红包金额不能超过 100000") }
            if !isGroup {
                guard peerId > 0 else { return .failure("对方资料加载中，请稍后重试") }
                return .success
            }
            if packetKind == "exclusive" {
                if targetUserId <= 0 { return .failure("请选择领取人") }
                return .success
            }
            guard let pieces = Int(count.trimmingCharacters(in: .whitespacesAndNewlines)),
                  (2...100).contains(pieces) else {
                return .failure("红包个数需为 2–100")
            }
            if value < pieces { return .failure("红包金额不能少于红包个数") }
            return .success
        case .transfer:
            guard peerId > 0 else { return .failure("对方资料加载中，请稍后重试") }
            guard let value = Int(trimmedAmount), value > 0 else { return .failure("请输入转账金额") }
            if value > 100000 { return .failure("转账金额不能超过 100000") }
            return .success
        case .gift:
            guard let gift = selectedGift else { return .failure("请选择礼物") }
            let receiver = receiverIdForSend
            if receiver <= 0 { return .failure("请选择接收人") }
            if receiver == myUserId { return .failure("不能给自己赠送礼物") }
            if gift.priceCoins > coins { return .failure("橘子币不足，请先充值") }
            return .success
        }
    }

    private var receiverIdForSend: Int {
        isGroup ? giftReceiverId : peerId
    }

    private func confirmPassword() {
        guard !sending else { return }
        if step == 0 { return }
        let value = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count == 6, value.allSatisfy({ $0.isNumber }) else {
            sendError = "请输入 6 位支付密码"
            return
        }
        sending = true
        sendError = nil
        Task {
            if needsPasswordSetup {
                let failure = await setupPaymentPassword(value)
                if let failure {
                    sendError = failure
                    sending = false
                    return
                }
                passwordWasSet = true
                showSetupHint = false
            }
            await send(value)
            sending = false
        }
    }

    private func setupPaymentPassword(_ value: String) async -> String? {
        do {
            let _: EmptyResponse = try await APIClient.shared.post(
                "/me/payment-password",
                body: ["newPassword": value]
            )
            await app.refreshMe()
            return nil
        } catch {
            return OCPageError.text(of: error)
        }
    }

    private func send(_ passwordValue: String) async {
        let clientId = UUID().uuidString
        do {
            let response: MoneySendResponse
            switch kind {
            case .redPacket:
                var body: [String: Any] = [
                    "kind": isGroup ? packetKind : "exclusive",
                    "amount": Int(amount.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0,
                    "paymentPassword": passwordValue,
                    "clientId": clientId,
                    "greeting": greeting.trimmingCharacters(in: .whitespacesAndNewlines)
                ]
                if isGroup {
                    if packetKind == "exclusive" {
                        body["count"] = 1
                        body["targetUserId"] = targetUserId
                    } else {
                        body["count"] = Int(count.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                    }
                } else {
                    body["count"] = 1
                    body["targetUserId"] = peerId
                }
                response = try await APIClient.shared.post(
                    "/conversations/\(conversationId)/red-packets",
                    body: body
                )
            case .transfer:
                let body: [String: Any] = [
                    "amount": Int(amount.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0,
                    "note": note.trimmingCharacters(in: .whitespacesAndNewlines),
                    "paymentPassword": passwordValue,
                    "clientId": clientId
                ]
                response = try await APIClient.shared.post(
                    "/conversations/\(conversationId)/transfers",
                    body: body
                )
            case .gift:
                guard let gift = selectedGift else {
                    sendError = "请选择礼物"
                    return
                }
                var body: [String: Any] = [
                    "receiverId": receiverIdForSend,
                    "giftType": gift.giftType,
                    "paymentPassword": passwordValue,
                    "clientId": clientId
                ]
                switch gift {
                case .pretty(let item): body["prettyId"] = item.id
                case .vip(let item): body["vipLevel"] = item.level
                }
                response = try await APIClient.shared.post(
                    "/conversations/\(conversationId)/gifts",
                    body: body
                )
            }
            if let message = response.message, message.id > 0 {
                onSent(message)
            }
            await app.refreshMe()
            await app.refreshConversations()
            dismiss()
        } catch let error as APIClientError {
            sendError = error.message
            if error.code == "PAYMENT_PASSWORD_NOT_SET" {
                passwordWasSet = false
                showSetupHint = true
                password = ""
            } else if error.code == "PAYMENT_PASSWORD_INVALID" {
                password = ""
            }
        } catch {
            sendError = "发送失败，请稍后重试"
        }
    }

    private func loadCatalog() async {
        catalogLoading = true
        catalogError = nil
        do {
            let response: GiftCatalogResponse = try await APIClient.shared.get("/gifts/catalog")
            catalog = response
            if response.prettyIds.isEmpty && !response.vipLevels.isEmpty {
                giftTab = "vip"
            }
        } catch {
            catalogError = OCPageError.text(of: error)
        }
        catalogLoading = false
    }
}