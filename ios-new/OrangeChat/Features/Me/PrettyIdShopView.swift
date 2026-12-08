import SwiftUI

private struct PrettyCategoryItem: Identifiable {
    let id: Int
    let name: String
    let count: Int
}

/// 列表中按分类分组的一段（分类 id + 该分类的靓号）。
private struct PrettyCategoryGroup: Identifiable {
    let key: Int
    let items: [PrettyIdOffer]

    var id: Int { key }
}

/// 靓号商城：与 Android `PrettyIdShopScreen` 对齐。
///
/// 结构：ShopHeader（圆角 20 奶油卡：42 渐变圆标 + 余额 / 标语 + 两个目标 Tab）
/// → [群模式] GroupSelector（圆角 16 白卡）
/// → CategoryTabs（横向滚动胶囊）
/// → 列表：每个分类一个标题行（3×13 橙条 + 14 SemiBold + N 个）+ 两列卡片
/// （编号 19 Bold + 徽章 → 标题 11 → 分割线 → 价格 14 Semibold + 购买胶囊）。
struct PrettyIdShopView: View {
    @EnvironmentObject private var app: AppState

    @State private var targetType = "user"
    @State private var shop: ShopResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var selectedCategoryId: Int?

    @State private var groups: [GroupSummary] = []
    @State private var groupsLoading = false
    @State private var groupsError: String?
    @State private var selectedGroupId: Int?

    @State private var selectedOffer: PrettyIdOffer?
    @State private var showConfirm = false
    @State private var showPasswordPrompt = false
    @State private var paymentPassword = ""
    @State private var passwordError: String?
    @State private var submitting = false

    @State private var showSetupPassword = false
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var setupError: String?

    private var coins: Int {
        shop?.coins ?? app.me?.coinBalance ?? 0
    }

    private var selectedGroup: GroupSummary? {
        guard let id = selectedGroupId else { return nil }
        return groups.first { $0.id == id }
    }

    private var rawOffers: [PrettyIdOffer] {
        (shop?.prettyIds ?? []).filter { !$0.displayNumber.isEmpty && $0.isAvailable }
    }

    private var categories: [PrettyCategoryItem] {
        if let list = shop?.prettyCategories, !list.isEmpty {
            return list.map { PrettyCategoryItem(id: $0.id, name: $0.name, count: $0.count) }
        }
        var order: [Int] = []
        var names: [Int: String] = [:]
        var counts: [Int: Int] = [:]
        for offer in rawOffers {
            let id = offer.categoryId ?? 0
            if names[id] == nil {
                order.append(id)
                let name = (offer.categoryName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                names[id] = name.isEmpty ? "其他靓号" : name
            }
            counts[id, default: 0] += 1
        }
        return order.map { PrettyCategoryItem(id: $0, name: names[$0] ?? "其他靓号", count: counts[$0] ?? 0) }
    }

    private var offers: [PrettyIdOffer] {
        guard let id = selectedCategoryId else { return rawOffers }
        return rawOffers.filter { ($0.categoryId ?? 0) == id }
    }

    private var groupedOffers: [PrettyCategoryGroup] {
        if let selectedCategoryId {
            return [PrettyCategoryGroup(key: selectedCategoryId, items: offers)]
        }
        var order: [Int] = []
        var map: [Int: [PrettyIdOffer]] = [:]
        for offer in rawOffers {
            let key = offer.categoryId ?? 0
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(offer)
        }
        return order.map { PrettyCategoryGroup(key: $0, items: map[$0] ?? []) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                headerCard

                if targetType == "group" {
                    groupSelector
                }

                categoryTabs

                content
                Color.clear.frame(height: 28)
            }
        }
        .background(OCTheme.background)
        .navigationTitle("靓号商城")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await reload() }
        .task {
            if shop == nil { await loadShop(showLoading: true) }
        }
        .onChange(of: targetType) { value in
            selectedCategoryId = nil
            shop = nil
            errorText = nil
            Task {
                await loadShop(showLoading: true)
                if value == "group" { await loadGroups() }
            }
        }
        .confirmationDialog(
            targetType == "group" ? "购买群靓号" : "购买个人靓号",
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button("确认购买") { beginPayment() }
            Button("取消", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
        .alert("输入支付密码", isPresented: $showPasswordPrompt) {
            SecureField("6 位支付密码", text: $paymentPassword)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("确认支付") { purchase() }
        } message: {
            if let passwordError {
                Text(passwordError)
            } else {
                Text("购买靓号将扣除 \(selectedOffer?.priceCoins ?? 0) 橘子币")
            }
        }
        .alert("设置支付密码", isPresented: $showSetupPassword) {
            SecureField("6 位数字支付密码", text: $newPassword)
                .keyboardType(.numberPad)
            SecureField("再次输入", text: $confirmPassword)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("设置并购买") { setupAndPurchase() }
        } message: {
            if let setupError {
                Text(setupError)
            } else {
                Text("购买靓号需要先设置 6 位数字支付密码，设置后仅用于站内消费验证。")
            }
        }
    }

    // MARK: - ShopHeader

    /// 圆角 20 奶油渐变卡 + 描边 1 + 内边距 14：余额行（42 渐变圆 + 11/23）→ 12 → 目标切换槽。
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    Circle().fill(OCTheme.gradient)
                    Image(systemName: "star.fill")
                        .font(.system(size: 22))
                        .foregroundColor(.white)
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 0) {
                    Text("橘子币余额")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                    Text(Formatters.coins(coins))
                        .font(OCFont.bold(23))
                        .foregroundColor(OCTheme.text)
                }
                Spacer(minLength: 0)
                Text("靓号唯一 · 先到先得")
                    .font(OCFont.regular(10))
                    .foregroundColor(OCTheme.orange)
            }

            Color.clear.frame(height: 12)
            HStack(spacing: 0) {
                targetTab(title: "个人靓号", value: "user")
                targetTab(title: "群靓号", value: "group")
            }
            .padding(3)
            .background(OCTheme.chipBg)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [Color(hex: 0xFFF3E2), OCTheme.card],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color(hex: 0xFFE7C8), lineWidth: 1)
        )
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func targetTab(title: String, value: String) -> some View {
        let selected = targetType == value
        return Button {
            guard targetType != value else { return }
            targetType = value
        } label: {
            Text(title)
                .font(selected ? OCFont.semibold(13) : OCFont.regular(13))
                .foregroundColor(selected ? .white : OCTheme.secondaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(selected ? AnyShapeStyle(OCTheme.gradient) : AnyShapeStyle(Color.clear))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - GroupSelector

    private var groupSelector: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("选择我的群")
                    .font(OCFont.semibold(13))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                Text("仅支持自己创建的群")
                    .font(OCFont.regular(10))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Color.clear.frame(height: 8)

            if groupsLoading && groups.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.7)
                    Text("正在加载群聊…")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .padding(.vertical, 8)
            } else if let groupsError, groups.isEmpty {
                Button {
                    Task { await loadGroups() }
                } label: {
                    HStack(spacing: 0) {
                        Text(groupsError)
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                        Spacer(minLength: 0)
                        Text("重试")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.orange)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if groups.isEmpty {
                Button {
                    showCreateGroup = true
                } label: {
                    HStack(spacing: 9) {
                        ZStack {
                            Circle().fill(OCTheme.orangeSoft)
                            Image(systemName: "plus")
                                .font(.system(size: 17))
                                .foregroundColor(OCTheme.orange)
                        }
                        .frame(width: 30, height: 30)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("还没有自己的群")
                                .font(OCFont.regular(13))
                                .foregroundColor(OCTheme.text)
                            Text("创建一个群后即可购买群靓号")
                                .font(OCFont.regular(10))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        Spacer(minLength: 0)
                        Text("去创建")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.orange)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(groups) { group in
                            groupChip(group)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .navigationDestination(isPresented: $showCreateGroup) {
            CreateGroupView()
        }
    }

    @State private var showCreateGroup = false

    private func groupChip(_ group: GroupSummary) -> some View {
        let selected = selectedGroupId == group.id
        return Button {
            selectedGroupId = group.id
        } label: {
            HStack(spacing: 7) {
                OCAvatar(
                    url: group.avatar,
                    size: 30,
                    corner: 9,
                    name: group.displayName,
                    isGroup: true
                )
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.displayName)
                        .font(OCFont.medium(12))
                        .foregroundColor(selected ? OCTheme.orange : OCTheme.text)
                        .lineLimit(1)
                        .frame(width: 96, alignment: .leading)
                    HStack(spacing: 3) {
                        Text("\(group.memberCount ?? 0) 人")
                            .font(OCFont.regular(9))
                            .foregroundColor(OCTheme.secondaryText)
                        if group.isPretty == true {
                            OCGroupPrettyBadge()
                        }
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(selected ? OCTheme.orangeSoft : OCTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? OCTheme.orange : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - CategoryTabs

    private var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip(id: nil, label: "全部", count: rawOffers.count)
                ForEach(categories) { category in
                    categoryChip(id: category.id, label: category.name.isEmpty ? "其他" : category.name, count: category.count)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    /// CategoryChip：12 文案 + 4 + 10 数量，选中品牌渐变白字，未选白底 + 1 描边。
    private func categoryChip(id: Int?, label: String, count: Int) -> some View {
        let selected = selectedCategoryId == id
        return Button {
            selectedCategoryId = id
        } label: {
            HStack(spacing: 4) {
                Text(label)
                    .font(selected ? OCFont.semibold(12) : OCFont.regular(12))
                    .foregroundColor(selected ? .white : OCTheme.text)
                Text(count > 99 ? "99+" : "\(count)")
                    .font(OCFont.regular(10))
                    .foregroundColor(selected ? .white.opacity(0.85) : OCTheme.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(selected ? AnyShapeStyle(OCTheme.gradient) : AnyShapeStyle(OCTheme.card))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? Color.clear : OCTheme.separator, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 列表

    @ViewBuilder
    private var content: some View {
        if targetType == "group" && selectedGroup == nil && groups.isEmpty && !groupsLoading {
            OCEmptyState(
                icon: "star.fill",
                title: "请先选择一个群",
                subtitle: "群靓号会绑定到你选择的群"
            )
            .frame(height: 260)
        } else if loading && shop == nil {
            OCLoadingView().padding(.top, 40)
        } else if let errorText, shop == nil {
            OCErrorView(message: errorText) {
                Task { await loadShop(showLoading: true) }
            }
            .padding(.top, 20)
        } else if offers.isEmpty {
            OCEmptyState(
                icon: "star.fill",
                title: targetType == "group" ? "暂无可购买的群靓号" : "暂无可购买的个人靓号",
                subtitle: "新靓号会不定期上架，稍后再来看看"
            )
            .frame(height: 260)
        } else {
            ForEach(groupedOffers) { group in
                categoryHeader(group.items)
                ForEach(Array(chunked(group.items).enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(row) { offer in
                            offerCard(offer)
                                .frame(maxWidth: .infinity)
                        }
                        if row.count == 1 {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func chunked(_ list: [PrettyIdOffer]) -> [[PrettyIdOffer]] {
        var result: [[PrettyIdOffer]] = []
        var index = 0
        while index < list.count {
            let end = min(index + 2, list.count)
            result.append(Array(list[index..<end]))
            index = end
        }
        return result
    }

    /// CategoryHeader：3×13 橙条 + 7 + 14 SemiBold 分类名 + N 个 11。
    private func categoryHeader(_ items: [PrettyIdOffer]) -> some View {
        let name = items.first?.categoryName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(OCTheme.orange)
                .frame(width: 3, height: 13)
            Color.clear.frame(width: 7, height: 1)
            Text(name.isEmpty ? "其他靓号" : name)
                .font(OCFont.semibold(14))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
            Text("\(items.count) 个")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    /// PrettyIdCard：圆角 16 白卡、内边距 14：编号 19 Bold + 4 + 徽章 → 4 → 标题 11
    /// → 10 → 分割线 → 10 → 价格 14 Semibold + 购买胶囊。
    private func offerCard(_ offer: PrettyIdOffer) -> some View {
        let owned = isOwned(offer)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(offer.displayNumber)
                    .font(OCFont.bold(19))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if targetType == "group" {
                    OCGroupPrettyBadge()
                } else {
                    OCCompactPrettyBadge(number: offer.displayNumber, showNumber: false)
                }
                Spacer(minLength: 0)
            }

            Color.clear.frame(height: 4)
            Text(offer.displayTitle)
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)

            Color.clear.frame(height: 10)
            Rectangle().fill(OCTheme.separator).frame(height: 0.5)
            Color.clear.frame(height: 10)

            HStack(spacing: 0) {
                Text("\(offer.priceCoins) 币")
                    .font(OCFont.semibold(14))
                    .foregroundColor(OCTheme.gold)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    guard !owned else { return }
                    selectedOffer = offer
                    showConfirm = true
                } label: {
                    Text(owned ? "使用中" : "购买")
                        .font(OCFont.medium(12))
                        .foregroundColor(owned ? OCTheme.orange : .white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(owned ? AnyShapeStyle(OCTheme.orangeSoft) : AnyShapeStyle(OCTheme.gradient))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(owned)
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var confirmMessage: String {
        guard let offer = selectedOffer else { return "" }
        var text = "确认花费 \(offer.priceCoins) 橘子币购买 \(offer.displayNumber)（\(offer.displayTitle)）"
        if targetType == "group", let group = selectedGroup {
            text += "\n生效群：\(group.displayName)"
        }
        text += "\n购买后原靓号不可找回。"
        return text
    }

    private func isOwned(_ offer: PrettyIdOffer) -> Bool {
        if targetType == "group" {
            guard let group = selectedGroup else { return false }
            let current = (group.prettyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return !current.isEmpty && current == offer.displayNumber
        }
        return app.me?.orangeNumber == offer.displayNumber
    }

    // MARK: - 数据

    private func loadShop(showLoading: Bool) async {
        if showLoading { loading = true }
        let requestedType = targetType
        do {
            let response: ShopResponse = try await APIClient.shared.get(
                "/shop",
                query: ["targetType": requestedType]
            )
            guard requestedType == targetType else {
                loading = false
                return
            }
            shop = response
            errorText = nil
        } catch {
            guard requestedType == targetType else {
                loading = false
                return
            }
            if shop == nil { errorText = OCPageError.text(of: error) }
        }
        loading = false
    }

    private func loadGroups() async {
        guard !groupsLoading else { return }
        groupsLoading = true
        do {
            let response: GroupListResponse = try await APIClient.shared.get(Endpoints.Path.groupsMine)
            groups = response.groups
            if let id = selectedGroupId, !groups.contains(where: { $0.id == id }) {
                selectedGroupId = groups.first?.id
            }
            if selectedGroupId == nil { selectedGroupId = groups.first?.id }
            groupsError = nil
        } catch {
            if groups.isEmpty { groupsError = OCPageError.text(of: error) }
        }
        groupsLoading = false
    }

    private func reload() async {
        await loadShop(showLoading: shop == nil)
        if targetType == "group" { await loadGroups() }
    }

    // MARK: - 购买

    private func beginPayment() {
        guard let offer = selectedOffer else { return }
        if targetType == "group", selectedGroup == nil {
            app.showToast("请先选择要购买的群")
            return
        }
        guard offer.isAvailable else {
            app.showToast("该靓号已下架")
            return
        }
        paymentPassword = ""
        passwordError = nil
        let needsSetup = app.me?.hasPaymentPasswordSet != true
        if needsSetup {
            newPassword = ""
            confirmPassword = ""
            setupError = nil
        }
        // 等确认弹窗退场后再拉起密码输入，避免两个 presentation 冲突。
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 260_000_000)
            if needsSetup {
                showSetupPassword = true
            } else {
                showPasswordPrompt = true
            }
        }
    }

    private func purchase() {
        guard !submitting else { return }
        let password = paymentPassword
        guard Validators.paymentPassword(password) == nil else {
            passwordError = "请输入 6 位支付密码"
            return
        }
        submitPurchase(password: password)
    }

    private func setupAndPurchase() {
        guard !submitting else { return }
        guard Validators.paymentPassword(newPassword) == nil else {
            setupError = "支付密码必须为 6 位数字"
            return
        }
        guard newPassword == confirmPassword else {
            setupError = "两次输入的支付密码不一致"
            return
        }
        submitting = true
        let password = newPassword
        Task {
            do {
                let _: PaymentPasswordResponse = try await APIClient.shared.post(
                    "/me/payment-password",
                    body: ["newPassword": password]
                )
                await app.refreshMe()
                showSetupPassword = false
                submitting = false
                paymentPassword = password
                submitPurchase(password: password)
            } catch {
                setupError = OCPageError.text(of: error)
                submitting = false
            }
        }
    }

    private func submitPurchase(password: String) {
        guard !submitting, let offer = selectedOffer else { return }
        submitting = true
        passwordError = nil
        var body: APIClient.JSONBody = [
            "targetType": targetType,
            "orangeId": offer.displayNumber,
            "paymentPassword": password
        ]
        if targetType == "group" {
            guard let group = selectedGroup else {
                app.showToast("请先选择要购买的群")
                submitting = false
                return
            }
            body["groupId"] = group.id
        }
        Task {
            do {
                let _: PrettyPurchaseResponse = try await APIClient.shared.post(
                    "/shop/pretty-id",
                    body: body
                )
                showPasswordPrompt = false
                showSetupPassword = false
                selectedOffer = nil
                paymentPassword = ""
                await app.refreshMe()
                await app.refreshConversations()
                await loadShop(showLoading: false)
                if targetType == "group" { await loadGroups() }
                app.showToast(targetType == "group" ? "群靓号已生效" : "购买成功")
            } catch {
                let message = OCPageError.text(of: error)
                let code = (error as? APIClientError)?.code ?? ""
                if code == "PAYMENT_PASSWORD_NOT_SET" {
                    showPasswordPrompt = false
                    newPassword = ""
                    confirmPassword = ""
                    setupError = nil
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 260_000_000)
                        showSetupPassword = true
                    }
                } else if message.contains("支付密码") {
                    passwordError = message
                } else {
                    app.showToast(message)
                }
            }
            submitting = false
        }
    }
}