import SwiftUI
import Foundation

@MainActor
struct AddFriendView: View {
    @EnvironmentObject private var app: AppState

    @State private var query = ""
    @State private var users: [User] = []
    @State private var searching = false
    @State private var searched = false
    @State private var errorText: String?
    @State private var addingUserId: Int?
    @State private var profileUserId: Int?
    @State private var showProfile = false
    @State private var addTarget: User?
    @State private var showAddSheet = false
    @State private var addMode = "anyone"
    @State private var addQuestion = ""
    @State private var addMessage = "我是橘子聊用户"
    @State private var addAnswer = ""
    @State private var addError: String?
    @State private var sendingRequest = false
    @FocusState private var focused: Bool

    private var keyword: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

            ScrollView {
                if keyword.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "person.badge.plus")
                            .font(.system(size: 30, weight: .light))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.6))
                        Text("输入橘子号或昵称搜索")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(.top, 100)
                } else if searching && users.isEmpty {
                    OCLoadingView(text: "搜索中…")
                        .padding(.top, 80)
                } else if let errorText, users.isEmpty {
                    OCErrorView(message: errorText) {
                        Task { await search() }
                    }
                    .padding(.top, 70)
                } else if users.isEmpty && searched {
                    OCEmptyState(
                        icon: "questionmark.circle",
                        title: "没有找到该用户",
                        subtitle: "确认橘子号或昵称后重试"
                    )
                    .padding(.top, 50)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(users) { user in
                            userRow(user)
                            if user.id != users.last?.id {
                                OCRowDivider(leading: 16)
                            }
                        }
                    }
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 30)
                }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("添加好友")
        .ocHidesTabBar()
        .navigationDestination(isPresented: $showProfile) {
            if let profileUserId {
                UserProfileView(userId: profileUserId)
            }
        }
        .task(id: query) {
            await search()
        }
        .sheet(isPresented: $showAddSheet) {
            addFriendSheet
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                focused = true
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.secondaryText)
            TextField("输入橘子号或昵称", text: $query)
                .font(.system(size: 15))
                .focused($focused)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
    }

    private func userRow(_ user: User) -> some View {
        let alreadyFriend = user.isFriend == true || app.friends.contains(where: { $0.user.id == user.id })
        let pending = user.requestPending == true || app.outgoingRequests.contains(where: {
            $0.isPending && $0.toUser?.id == user.id
        })
        let blocked = user.friendRequestsBlocked == true
        return HStack(spacing: 12) {
            Button {
                profileUserId = user.id
                showProfile = true
            } label: {
                HStack(spacing: 12) {
                    OCAvatar(
                        url: user.avatar,
                        size: 48,
                        name: user.displayName,
                        vipLevel: user.effectiveVipLevel,
                        pretty: user.isPretty
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Text(user.displayName)
                                .font(.system(size: 15, weight: .medium))
                                .ocNameStyle(
                                    vipLevel: user.effectiveVipLevel,
                                    pretty: user.isPretty,
                                    fallback: OCTheme.text
                                )
                                .lineLimit(1)
                            if user.effectiveVipLevel > 0 {
                                OCVipBadge(level: user.effectiveVipLevel, height: 12, animated: false, shimmer: false)
                                    .fixedSize()
                            }
                            if user.isPretty, !user.orangeNumber.isEmpty {
                                OCPrettyBadge(text: user.orangeNumber, height: 12)
                                    .fixedSize()
                            }
                        }
                        Text("橘子号 \(user.orangeNumber)")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                        if let hint = addModeHint(user, isFriend: alreadyFriend, isPending: pending) {
                            Text(hint)
                                .font(.system(size: 10.5))
                                .foregroundColor(blocked ? OCTheme.danger : OCTheme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            if alreadyFriend {
                Text("已添加")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(OCTheme.fieldBackground)
                    .clipShape(Capsule())
            } else if pending {
                Text("等待验证")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.primary)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
            } else if blocked {
                Text("已禁止")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(OCTheme.fieldBackground)
                    .clipShape(Capsule())
            } else {
                Button {
                    prepareAdd(user)
                } label: {
                    Text(addingUserId == user.id ? "加载中…" : "添加")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(OCTheme.gradient)
                        .clipShape(Capsule())
                        .opacity(addingUserId == nil || addingUserId == user.id ? 1 : 0.5)
                }
                .buttonStyle(.plain)
                .disabled(addingUserId != nil)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func search() async {
        let text = keyword
        errorText = nil
        if text.isEmpty {
            users = []
            searching = false
            searched = false
            return
        }
        searching = true
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }
        do {
            let response: UserListResponse = try await APIClient.shared.get(
                "/users/search",
                query: ["q": text]
            )
            guard !Task.isCancelled else { return }
            users = response.users.filter { $0.id != app.me?.id }
            searched = true
        } catch {
            guard !Task.isCancelled else { return }
            users = []
            searched = true
            errorText = (error as? ApiError)?.message ?? "网络异常，请稍后重试"
        }
        searching = false
    }

    private func prepareAdd(_ user: User) {
        guard addingUserId == nil else { return }
        addingUserId = user.id
        Task {
            defer { addingUserId = nil }
            do {
                let detail: UserDetail = try await APIClient.shared.get("/users/\(user.id)")
                updateUser(user.id, with: detail)

                if detail.friendRequestsBlocked == true {
                    app.showToast("对方已关闭好友申请")
                } else if detail.isFriend == true {
                    app.showToast("你们已经是好友了")
                } else if detail.requestPending == true {
                    app.showToast("已有待处理的好友申请")
                } else {
                    addTarget = detail.user
                    addMode = normalizedMode(detail.friendAddMode)
                    addQuestion = (detail.friendQuestion ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    addMessage = "我是橘子聊用户"
                    addAnswer = ""
                    addError = nil
                    showAddSheet = true
                }
            } catch let error as ApiError {
                if case .unauthorized = error { return }
                app.showToast(error.message)
            } catch {
                app.showToast("网络异常，请稍后重试")
            }
        }
    }

    private func updateUser(_ userId: Int, with detail: UserDetail) {
        guard let index = users.firstIndex(where: { $0.id == userId }) else { return }
        users[index].friendRequestsBlocked = detail.friendRequestsBlocked
        users[index].friendAddMode = detail.friendAddMode
        users[index].friendQuestion = detail.friendQuestion
        if let isFriend = detail.isFriend { users[index].isFriend = isFriend }
        if let pending = detail.requestPending { users[index].requestPending = pending }
    }

    /// 搜索结果行的加好友方式提示：直接复用搜索返回的字段，不再预取用户详情。
    private func addModeHint(_ user: User, isFriend: Bool, isPending: Bool) -> String? {
        guard !isFriend, !isPending else { return nil }
        if user.friendRequestsBlocked == true { return "已被禁止" }
        guard let mode = user.friendAddMode else { return nil }
        switch normalizedMode(mode) {
        case "question":
            return "需要回答问题"
        case "verify", "confirm":
            return "需要验证"
        default:
            return "可直接添加"
        }
    }

    private func normalizedMode(_ value: String?) -> String {
        let key = (value ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch key {
        case "verify", "question", "confirm":
            return key
        default:
            return "anyone"
        }
    }

    private var addFriendSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let target = addTarget {
                        HStack(spacing: 11) {
                            OCAvatar(
                                url: target.avatar,
                                size: 48,
                                name: target.displayName,
                                vipLevel: target.effectiveVipLevel,
                                pretty: target.isPretty
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text(target.displayName)
                                    .font(.system(size: 16, weight: .semibold))
                                    .ocNameStyle(
                                        vipLevel: target.effectiveVipLevel,
                                        pretty: target.isPretty,
                                        fallback: OCTheme.text
                                    )
                                    .lineLimit(1)
                                Text("橘子号 \(target.orangeNumber)")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                            Spacer()
                        }
                    }

                    if addMode == "question" {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("对方的验证问题", systemImage: "questionmark.bubble.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(OCTheme.primaryDark)
                            Text(addQuestion.isEmpty ? "对方未设置具体问题，可直接填写答案。" : addQuestion)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(OCTheme.toastText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(OCTheme.toastFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(OCTheme.toastBorder, lineWidth: 1)
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("我的答案")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(OCTheme.secondaryText)
                            TextField("请输入问题答案", text: $addAnswer)
                                .font(.system(size: 15))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .padding(12)
                                .background(OCTheme.fieldBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .onChange(of: addAnswer) { value in
                                    if value.count > 100 {
                                        addAnswer = String(value.prefix(100))
                                    }
                                }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(addMode == "question" ? "验证消息（可选）" : "验证消息")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        TextField("我是橘子聊用户", text: $addMessage, axis: .vertical)
                            .font(.system(size: 15))
                            .lineLimit(2...4)
                            .padding(12)
                            .background(OCTheme.fieldBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onChange(of: addMessage) { value in
                                if value.count > 100 {
                                    addMessage = String(value.prefix(100))
                                }
                            }
                    }

                    if let addError {
                        OCFieldError(text: addError)
                    }

                    Text("对方同意后自动成为好友并创建单聊。")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .padding(20)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("添加到通讯录")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        showAddSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sendingRequest ? "发送中…" : "发送") {
                        sendRequest()
                    }
                    .fontWeight(.semibold)
                    .disabled(sendingRequest)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sendRequest() {
        guard let target = addTarget, !sendingRequest else { return }
        let message = addMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = addAnswer.trimmingCharacters(in: .whitespacesAndNewlines)

        if addMode == "question", answer.isEmpty {
            addError = "请填写验证问题的答案"
            return
        }
        if (addMode == "verify" || addMode == "confirm"), message.isEmpty {
            addError = "请填写验证消息"
            return
        }

        sendingRequest = true
        addError = nil
        Task {
            do {
                _ = try await app.sendFriendRequest(
                    to: target.id,
                    message: message.isEmpty ? "我是橘子聊用户" : message,
                    answer: addMode == "question" ? answer : nil
                )
                if let index = users.firstIndex(where: { $0.id == target.id }) {
                    users[index].requestPending = true
                }
                showAddSheet = false
                app.showToast("好友申请已发送")
            } catch let error as ApiError {
                switch error.code {
                case "FRIEND_REQUESTS_BLOCKED":
                    if let index = users.firstIndex(where: { $0.id == target.id }) {
                        users[index].friendRequestsBlocked = true
                    }
                    showAddSheet = false
                    app.showToast("对方已关闭好友申请")
                case "FRIEND_ANSWER_REQUIRED":
                    addError = addQuestion.isEmpty ? "请填写验证答案" : "答案不正确，请重新填写"
                case "REQUEST_EXISTS":
                    if let index = users.firstIndex(where: { $0.id == target.id }) {
                        users[index].requestPending = true
                    }
                    showAddSheet = false
                    app.showToast("已有待处理的好友申请")
                case "ALREADY_FRIENDS":
                    if let index = users.firstIndex(where: { $0.id == target.id }) {
                        users[index].isFriend = true
                    }
                    showAddSheet = false
                    app.showToast("你们已经是好友了")
                default:
                    addError = error.message
                }
            } catch {
                addError = "网络异常，请稍后重试"
            }
            sendingRequest = false
        }
    }
}
