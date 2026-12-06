import SwiftUI
import Foundation

@MainActor
struct PrettyIdShopView: View {
    @EnvironmentObject private var app: AppState

    @State private var targetType: String
    @State private var userShop: ShopResponse?
    @State private var groupShop: ShopResponse?
    @State private var loadingUser = true
    @State private var loadingGroup = false
    @State private var errorUser: String?
    @State private var errorGroup: String?

    @State private var selectedCategoryId: Int?

    @State private var myGroups: [Group] = []
    @State private var groupListLoading = false
    @State private var groupListError: String?
    @State private var selectedGroupId: Int?

    @State private var selectedOffer: PrettyIdOffer?
    @State private var showConfirm = false
    @State private var buyingId: String?
    @State private var showCreateGroup = false
    @State private var passwordTarget: PrettyIdOffer?
    @State private var showPaymentPasswordSetup = false
    @State private var paymentPassword = ""
    @State private var passwordError: String?
    @State private var submittingPassword = false

    init(targetType: String = "user") {
        _targetType = State(initialValue: targetType == "group" ? "group" : "user")
    }

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private var currentShop: ShopResponse? {
        targetType == "group" ? groupShop : userShop
    }

    private var currentLoading: Bool {
        targetType == "group" ? loadingGroup : loadingUser
    }

    private var currentError: String? {
        targetType == "group" ? errorGroup : errorUser
    }

    private var currentCoins: Int {
        app.me?.coins ?? currentShop?.coins ?? 0
    }

    private var selectedGroup: Group? {
        guard let selectedGroupId else { return nil }
        return myGroups.first(where: { $0.id == selectedGroupId })
    }

    private var selectedGroupName: String {
        selectedGroup?.name ?? "所选群聊"
    }

    /// 后端分类为空（旧服务端）时，从靓号本身归并分类，保证横向分类 Tab 可用。
    private var categories: [PrettyCategory] {
        if let list = currentShop?.categories, !list.isEmpty {
            return list
        }
        var order: [Int] = []
        var grouped: [Int: PrettyCategory] = [:]
        for offer in rawOffers {
            let id = offer.categoryId ?? 0
            if grouped[id] == nil {
                order.append(id)
                grouped[id] = PrettyCategory(
                    id: id,
                    name: offer.categoryDisplayName,
                    count: nil,
                    sortOrder: nil
                )
            }
        }
        return order.compactMap { grouped[$0] }
    }

    private var rawOffers: [PrettyIdOffer] {
        let source: [PrettyIdOffer]
        if let currentShop {
            source = currentShop.prettyIds ?? []
        } else if targetType == "user" {
            source = app.publicConfig?.prettyIds ?? []
        } else {
            source = []
        }
        return source.filter { offer in
            let value = (offer.targetType ?? "user").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let type = value == "group" ? "group" : "user"
            return type == targetType
                && !offer.displayNumber.isEmpty
                && offer.isAvailable
        }
    }

    private var offers: [PrettyIdOffer] {
        guard let selectedCategoryId else { return rawOffers }
        return rawOffers.filter { ($0.categoryId ?? 0) == selectedCategoryId }
    }

    private var totalCategoryCount: String {
        "\(rawOffers.count)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard
                targetTabs

                if targetType == "group" {
                    groupSelector
                }

                categoryTabs

                content
            }
            .padding(.bottom, 28)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("靓号商城")
        .ocHidesTabBar()
        .refreshable {
            await reloadCurrent()
            if targetType == "group" {
                await loadGroupList()
            }
        }
        .task {
            if targetType == "group" {
                await loadGroupShop(showLoading: true)
            } else {
                await loadUserShop(showLoading: true)
            }
            await loadGroupList()
        }
        .onChange(of: targetType) { value in
            selectedCategoryId = nil
            if value == "group" {
                if groupShop == nil {
                    Task { await loadGroupShop(showLoading: true) }
                }
                if myGroups.isEmpty {
                    Task { await loadGroupList() }
                }
            } else if userShop == nil {
                Task { await loadUserShop(showLoading: true) }
            }
        }
        .navigationDestination(isPresented: $showCreateGroup) {
            CreateGroupView()
        }
        .onChange(of: showCreateGroup) { presented in
            if !presented {
                Task { await loadGroupList() }
            }
        }
        .alert(
            targetType == "group" ? "购买群靓号" : "购买个人靓号",
            isPresented: $showConfirm,
            presenting: selectedOffer
        ) { offer in
            Button("确认购买") {
                beginBuy(offer)
            }
            Button("取消", role: .cancel) {}
        } message: { offer in
            if targetType == "group" {
                Text("确认为「\(selectedGroupName)」花费 \(offer.priceCoins) 橘子币购买群靓号 \(offer.displayNumber)？")
            } else {
                Text("确认花费 \(offer.priceCoins) 橘子币购买靓号 \(offer.displayNumber)（\(offer.displayTitle)）？")
            }
        }
        .sheet(item: $passwordTarget) { offer in
            OCPaymentPasswordPrompt(
                title: targetType == "group" ? "购买群靓号" : "购买个人靓号",
                summary: purchaseSummary(offer),
                password: $paymentPassword,
                errorText: passwordError,
                submitting: submittingPassword,
                onCancel: { passwordTarget = nil },
                onConfirm: { buy(offer) }
            )
        }
        .navigationDestination(isPresented: $showPaymentPasswordSetup) {
            EditProfileView(initialAccountSheet: .paymentPassword)
        }
    }

    private func purchaseSummary(_ offer: PrettyIdOffer) -> String {
        if targetType == "group" {
            return "确认为「\(selectedGroupName)」花费 \(offer.priceCoins) 橘子币购买群靓号 \(offer.displayNumber)？"
        }
        return "确认花费 \(offer.priceCoins) 橘子币购买靓号 \(offer.displayNumber)（\(offer.displayTitle)）？"
    }

    // MARK: - 顶部

    private var headerCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(OCTheme.gradient)
                    .frame(width: 44, height: 44)
                Image(systemName: targetType == "group" ? "person.3.fill" : "number.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("橘子币余额")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                Text(Format.coins(currentCoins))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(OCTheme.text)
                Text(targetType == "group" ? "为群挑选专属群靓号" : "为自己挑选专属橘子号")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.secondaryText)
            }

            Spacer()

            Text("靓号唯一 ·\n先到先得")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(OCTheme.primaryDark)
                .multilineTextAlignment(.trailing)
                .lineSpacing(2)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .background(
            LinearGradient(
                colors: [OCTheme.dynamic(light: 0xFFF3E2, dark: 0x1C1C21), OCTheme.card],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OCTheme.dynamic(light: 0xFFE7C8, dark: 0x2C2C33), lineWidth: 1)
        )
        .padding(.horizontal, 14)
        .padding(.top, 8)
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
            withAnimation(.easeInOut(duration: 0.18)) {
                targetType = value
            }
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
            .background(
                SwiftUI.Group {
                    if selected {
                        if value == "group" {
                            OCTheme.prettyGradient
                        } else {
                            OCTheme.gradient
                        }
                    } else {
                        Color.clear
                    }
                }
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 分类

    private var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryTab(id: nil, title: "全部", count: totalCategoryCount)
                ForEach(categories) { category in
                    let count = rawOffers.filter { ($0.categoryId ?? 0) == category.id }.count
                    categoryTab(
                        id: category.id,
                        title: category.name,
                        count: category.count.map { "\($0)" } ?? "\(count)"
                    )
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private func categoryTab(id: Int?, title: String, count: String) -> some View {
        let selected = selectedCategoryId == id
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedCategoryId = id
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                Text(count)
                    .font(.system(size: 10, weight: .medium))
                    .opacity(0.8)
            }
            .foregroundColor(selected ? .white : OCTheme.secondaryText)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(selected ? OCTheme.prettySolid : OCTheme.card)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(selected ? Color.clear : OCTheme.separator, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 群选择

    private var groupSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("选择我的群")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if groupListLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                } else {
                    Text("仅支持自己创建的群")
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }

            if groupListLoading && myGroups.isEmpty {
                OCLoadingView(text: "正在读取你的群聊…")
            } else if let groupListError, myGroups.isEmpty {
                OCErrorView(message: groupListError) {
                    Task { await loadGroupList() }
                }
                .padding(.vertical, 8)
            } else if myGroups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.3")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(OCTheme.pretty)
                    Text("还没有自己的群")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(OCTheme.text)
                    Text("创建一个群后即可购买群靓号")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                    Button {
                        showCreateGroup = true
                    } label: {
                        Text("去创建")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 22)
                            .frame(height: 36)
                            .background(OCTheme.gradient)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(myGroups) { group in
                            groupChip(group)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        .padding(.horizontal, 14)
    }

    private func groupChip(_ group: Group) -> some View {
        let selected = selectedGroupId == group.id
        return Button {
            selectedGroupId = group.id
        } label: {
            HStack(spacing: 8) {
                OCAvatar(
                    url: group.avatar,
                    size: 38,
                    corner: 11,
                    name: group.name,
                    isGroup: true,
                    pretty: group.hasPrettyId
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.name)
                        .font(.system(size: 13, weight: .medium))
                        .ocGroupNameStyle(pretty: group.hasPrettyId)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text("\(group.memberCount ?? 0) 人")
                            .font(.system(size: 10))
                            .foregroundColor(OCTheme.secondaryText)
                        if group.hasPrettyId {
                            OCGroupPrettyBadge(height: 12)
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(selected ? OCTheme.prettyRowFill : OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? OCTheme.pretty.opacity(0.7) : Color.clear, lineWidth: 1.2)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 列表内容

    @ViewBuilder
    private var content: some View {
        if targetType == "group" && selectedGroup == nil {
            promptCard(icon: "hand.point.up.left.fill", text: "请先选择一个群，再挑选群靓号")
        } else if currentLoading && currentShop == nil {
            OCLoadingView()
                .padding(.top, 40)
        } else if let currentError, rawOffers.isEmpty {
            OCErrorView(message: currentError) {
                Task { await reloadCurrent() }
            }
            .padding(.top, 20)
        } else if offers.isEmpty {
            OCEmptyState(
                icon: "number.circle",
                title: selectedCategoryId == nil ? "暂无可购买的靓号" : "该分类暂无靓号",
                subtitle: targetType == "group" ? "请切换分类或稍后再来看看" : nil
            )
            .padding(.top, 20)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(OCTheme.pretty)
                        .frame(width: 3, height: 13)
                    Text(targetType == "group" ? "群靓号精选" : "个人靓号精选")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer()
                    Text("\(offers.count) 个")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .padding(.horizontal, 18)

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(offers) { offer in
                        offerCard(offer)
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }

    private func promptCard(icon: String, text: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(OCTheme.pretty)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
            Spacer()
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 14)
    }

    private func offerCard(_ offer: PrettyIdOffer) -> some View {
        let owned = isOwned(offer)
        let buying = buyingId == offer.displayNumber
        let disabled = owned || buyingId != nil || (targetType == "group" && selectedGroup == nil)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(offer.displayNumber)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Spacer(minLength: 0)
                if targetType == "group" {
                    OCGroupPrettyBadge(height: 15)
                } else {
                    OCPrettyBadge(height: 15)
                }
            }

            Text("\(offer.categoryDisplayName) · \(offer.displayTitle)")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .padding(.top, 4)

            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
                .padding(.vertical, 10)

            HStack(spacing: 6) {
                Text("\(offer.priceCoins) 币")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.goldDeep)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    guard !disabled else { return }
                    selectedOffer = offer
                    showConfirm = true
                } label: {
                    Text(owned ? "使用中" : (buying ? "购买中…" : "购买"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(owned ? OCTheme.prettyDeep : .white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(
                            SwiftUI.Group {
                                if owned {
                                    OCTheme.prettyRowFill
                                } else {
                                    OCTheme.prettyGradient
                                }
                            }
                        )
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(owned ? OCTheme.pretty.opacity(0.35) : Color.clear, lineWidth: 1)
        )
        .opacity(targetType == "group" && selectedGroup == nil ? 0.62 : 1)
    }

    private func isOwned(_ offer: PrettyIdOffer) -> Bool {
        if targetType == "group" {
            guard let group = selectedGroup else { return false }
            return group.prettyNumber == offer.displayNumber
        }
        return app.me?.orangeNumber == offer.displayNumber
    }

    // MARK: - 数据

    private func loadUserShop(showLoading: Bool = false) async {
        if showLoading && userShop == nil {
            loadingUser = true
        }
        await app.loadPublicConfig()
        do {
            let response = try await APIClient.shared.fetchShop(targetType: "user")
            userShop = response
            app.updateCoins(response.coins)
            errorUser = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if userShop == nil {
                await app.loadPublicConfig(force: true)
                if rawOffers.isEmpty {
                    errorUser = error.message
                }
            }
        } catch {
            if userShop == nil {
                await app.loadPublicConfig(force: true)
                if rawOffers.isEmpty {
                    errorUser = "网络异常，请稍后重试"
                }
            }
        }
        loadingUser = false
    }

    private func loadGroupShop(showLoading: Bool = false) async {
        if showLoading && groupShop == nil {
            loadingGroup = true
        }
        do {
            let response = try await APIClient.shared.fetchShop(targetType: "group")
            groupShop = response
            app.updateCoins(response.coins)
            errorGroup = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if groupShop == nil {
                errorGroup = error.message
            }
        } catch {
            if groupShop == nil {
                errorGroup = "网络异常，请稍后重试"
            }
        }
        loadingGroup = false
    }

    private func loadGroupList() async {
        guard !groupListLoading else { return }
        groupListLoading = true
        defer { groupListLoading = false }
        do {
            let response = try await APIClient.shared.fetchMyGroups()
            // 只要自己是群主的群；旧服务端可能不返回 ownerId，此时按接口语义视为本人群。
            myGroups = response.groups.filter { group in
                guard let ownerId = group.ownerId, ownerId > 0 else { return true }
                return ownerId == app.me?.id
            }
            groupListError = nil
            if let selectedGroupId, !myGroups.contains(where: { $0.id == selectedGroupId }) {
                self.selectedGroupId = myGroups.first?.id
            }
            if selectedGroupId == nil {
                selectedGroupId = myGroups.first?.id
            }
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if myGroups.isEmpty {
                groupListError = error.message
            }
        } catch {
            if myGroups.isEmpty {
                groupListError = "网络异常，请稍后重试"
            }
        }
    }

    private func reloadCurrent() async {
        if targetType == "group" {
            await loadGroupShop(showLoading: groupShop == nil)
            await loadGroupList()
        } else {
            await loadUserShop(showLoading: userShop == nil)
        }
    }

    private func buy(_ offer: PrettyIdOffer) {
        guard buyingId == nil, !offer.displayNumber.isEmpty else { return }
        let password = paymentPassword
        guard password.count == 6 else {
            passwordError = "请输入 6 位支付密码"
            return
        }
        if targetType == "group", selectedGroup == nil {
            app.showToast("请先选择要购买的群")
            return
        }
        buyingId = offer.displayNumber
        submittingPassword = true
        passwordError = nil
        Task {
            do {
                let response = try await app.purchasePrettyId(
                    offer.displayNumber,
                    targetType: targetType,
                    groupId: targetType == "group" ? selectedGroup?.id : nil,
                    paymentPassword: password
                )
                submittingPassword = false
                passwordTarget = nil
                if targetType == "group" {
                    if let updated = response.group,
                       let index = myGroups.firstIndex(where: { $0.id == updated.id }) {
                        myGroups[index] = updated
                    } else {
                        await loadGroupList()
                    }
                    await app.refreshConversations()
                    app.showToast("群靓号购买成功")
                } else {
                    app.showToast("购买成功")
                }
                await reloadCurrent()
            } catch let error as ApiError {
                submittingPassword = false
                if error.code == "PAYMENT_PASSWORD_INVALID" {
                    passwordError = "支付密码错误，请重试"
                    buyingId = nil
                    return
                }
                if error.code == "PAYMENT_PASSWORD_NOT_SET" {
                    passwordTarget = nil
                    buyingId = nil
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        showPaymentPasswordSetup = true
                    }
                    return
                }
                passwordTarget = nil
                switch error.code {
                case "INSUFFICIENT_COINS":
                    app.showToast("橘子币不足，请先获取橘子币")
                case "ID_TAKEN":
                    app.showToast(targetType == "group" ? "该群靓号已被占用" : "该靓号已被抢购")
                case "ALREADY_OWNED":
                    app.showToast(targetType == "group" ? "该群已拥有靓号" : "你已拥有靓号")
                case "NOT_FOR_SALE":
                    app.showToast("该靓号已下架")
                case "NOT_GROUP_OWNER", "FORBIDDEN":
                    app.showToast("仅群主可购买群靓号")
                case "GROUP_NOT_FOUND":
                    app.showToast("群聊不存在或已解散")
                default:
                    app.showToast(error.message)
                }
                if error.code == "NOT_FOR_SALE" || error.code == "ID_TAKEN" {
                    await reloadCurrent()
                }
            } catch {
                submittingPassword = false
                passwordTarget = nil
                app.showToast("网络异常，请稍后重试")
            }
            buyingId = nil
        }
    }

    /// 弹出支付密码弹窗；未设置密码时不发起请求。
    private func beginBuy(_ offer: PrettyIdOffer) {
        guard buyingId == nil else { return }
        guard app.me?.hasPaymentPasswordSet ?? false else {
            // 等确认 alert 退场后再推「编辑资料 - 支付密码」，避免两个 presentation 冲突。
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                showPaymentPasswordSetup = true
            }
            return
        }
        if targetType == "group", selectedGroup == nil {
            app.showToast("请先选择要购买的群")
            return
        }
        paymentPassword = ""
        passwordError = nil
        // 等确认 alert 退场后再拉起密码弹窗，避免两个 presentation 冲突。
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            passwordTarget = offer
        }
    }
}
