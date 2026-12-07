import SwiftUI

private struct PrettyCategoryItem: Identifiable {
    let id: Int
    let name: String
    let count: Int
}

/// 靓号商城：个人 / 群靓号，分类筛选，橘子币购买（需支付密码）。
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

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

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
            return list.map { PrettyCategoryItem(id: $0.id, name: $0.displayName, count: $0.count) }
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

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                headerCard
                targetTabs
                if targetType == "group" { groupSelector }
                categoryTabs
                content
            }
            .padding(.bottom, 28)
        }
        .background(OCTheme.background)
        .navigationTitle("靓号商城")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await reload() }
        .task {
            if shop == nil { await loadShop(showLoading: true) }
        }
        .onAppear {
            if targetType == "group" { Task { await loadGroups() } }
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

    // MARK: - 顶部

    private var headerCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(OCTheme.gradient)
                    .frame(width: 44, height: 44)
                Image(systemName: targetType == "group" ? "person.3.fill" : "star.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("橘子币余额")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                Text(Formatters.coins(coins))
                    .font(.system(size: 23, weight: .bold))
                    .foregroundColor(OCTheme.text)
            }
            Spacer(minLength: 6)
            Text("靓号唯一 · 先到先得")
                .font(.system(size: 10))
                .foregroundColor(OCTheme.primaryDark)
                .multilineTextAlignment(.trailing)
        }
        .padding(14)
        .background(OCTheme.cream)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    private var targetTabs: some View {
        HStack(spacing: 5) {
            targetTab(title: "个人靓号", icon: "person.fill", value: "user")
            targetTab(title: "群靓号", icon: "person.3.fill", value: "group")
        }
        .padding(4)
        .background(OCTheme.card)
        .clipShape(Capsule())
        .padding(.horizontal, 14)
    }

    private func targetTab(title: String, icon: String, value: String) -> some View {
        let selected = targetType == value
        return Button {
            guard targetType != value else { return }
            targetType = value
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(selected ? .white : OCTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(selected ? OCTheme.gradient : LinearGradient(
                colors: [Color.clear, Color.clear],
                startPoint: .leading,
                endPoint: .trailing
            ))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 群选择

    private var groupSelector: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("选择我的群")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if groupsLoading {
                    ProgressView().scaleEffect(0.7)
                } else {
                    Text("仅支持自己创建的群")
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            if groupsLoading && groups.isEmpty {
                OCLoadingView(text: "正在读取你的群聊…")
            } else if let groupsError, groups.isEmpty {
                Button {
                    Task { await loadGroups() }
                } label: {
                    Text("\(groupsError)  点击重试")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            } else if groups.isEmpty {
                HStack(spacing: 8) {
                    Text("还没有自己的群，创建群后即可购买群靓号")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer(minLength: 6)
                    NavigationLink {
                        CreateGroupView()
                    } label: {
                        Text("去创建")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OCTheme.primary)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(groups) { group in
                            groupChip(group)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(12)
        .ocCardStyle()
        .padding(.horizontal, 14)
    }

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
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(selected ? OCTheme.primary : OCTheme.text)
                        .lineLimit(1)
                    Text("\(group.memberCount ?? 0) 人")
                        .font(.system(size: 9))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(selected ? OCTheme.primary.opacity(0.1) : OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? OCTheme.primary.opacity(0.55) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 分类与列表

    private var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip(id: nil, title: "全部", count: rawOffers.count)
                ForEach(categories) { category in
                    categoryChip(id: category.id, title: category.name, count: category.count)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private func categoryChip(id: Int?, title: String, count: Int) -> some View {
        let selected = selectedCategoryId == id
        return Button {
            selectedCategoryId = id
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                Text("\(count)")
                    .font(.system(size: 10))
                    .opacity(0.8)
            }
            .foregroundColor(selected ? .white : OCTheme.text)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(selected ? OCTheme.prettySolid : OCTheme.card)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(selected ? Color.clear : OCTheme.separator, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        if targetType == "group" && selectedGroup == nil {
            OCEmptyState(
                icon: "person.3",
                title: "请先选择一个群",
                subtitle: "群靓号会绑定到你选择的群"
            )
            .padding(.top, 14)
        } else if loading && shop == nil {
            OCLoadingView().padding(.top, 40)
        } else if let errorText, rawOffers.isEmpty {
            OCErrorView(message: errorText) {
                Task { await loadShop(showLoading: true) }
            }
            .padding(.top, 20)
        } else if offers.isEmpty {
            OCEmptyState(
                icon: "number.circle",
                title: selectedCategoryId == nil ? "暂无可购买的靓号" : "该分类暂无靓号",
                subtitle: "新靓号会不定期上架，稍后再来看看"
            )
            .padding(.top, 14)
        } else {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(offers) { offer in
                    offerCard(offer)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private func offerCard(_ offer: PrettyIdOffer) -> some View {
        let owned = isOwned(offer)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(offer.displayNumber)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Spacer(minLength: 0)
                if targetType == "group" {
                    PrettyTextBadge(text: "群靓号", color: OCTheme.groupPretty)
                } else {
                    PrettyTextBadge(text: "靓号", color: OCTheme.pretty)
                }
            }
            Text(offer.displayTitle)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .padding(.top, 4)
            OCDivider(inset: 0)
                .padding(.vertical, 9)
            HStack(spacing: 5) {
                Text("\(Formatters.coins(offer.priceCoins)) 币")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.goldDeep)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    guard !owned else { return }
                    selectedOffer = offer
                    showConfirm = true
                } label: {
                    Text(owned ? "使用中" : "购买")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(owned ? OCTheme.pretty : .white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(owned ? OCTheme.pretty.opacity(0.1) : OCTheme.prettySolid)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(owned)
            }
        }
        .padding(13)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(owned ? OCTheme.pretty.opacity(0.35) : Color.clear, lineWidth: 1)
        )
    }

    private var confirmMessage: String {
        guard let offer = selectedOffer else { return "" }
        var text = "确认花费 \(Formatters.coins(offer.priceCoins)) 橘子币购买 \(offer.displayNumber)"
        text += "（\(offer.displayTitle)）"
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
            app.updateCoins(response.coins)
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
            showPasswordPrompt = false
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 260_000_000)
                showPasswordPrompt = true
            }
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
                    showPasswordPrompt = false
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 260_000_000)
                        showPasswordPrompt = true
                    }
                } else {
                    app.showToast(message)
                }
            }
            submitting = false
        }
    }
}

private struct PrettyTextBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(color)
            .padding(.horizontal, 5)
            .frame(height: 15)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
    }
}
