import SwiftUI

/// 添加好友：橘子号 / 昵称搜索，结果行带验证方式提示与「添加」按钮。
/// 版式对齐 `AddFriendScreen.kt`：搜索卡圆角 16、44 头像（圆角 12）、30 高操作按钮。
struct AddFriendView: View {
    @EnvironmentObject private var app: AppState
    @State var initialKeyword: String = ""

    @State private var query = ""
    @State private var results: [User] = []
    @State private var loading = false
    @State private var searched = false
    @State private var errorText: String?
    @State private var pendingIds: Set<Int> = []
    @State private var details: [Int: UserDetail] = [:]
    @State private var checkingIds: Set<Int> = []
    @State private var sending = false

    @State private var addTarget: User?
    @State private var questionUser: User?
    @State private var questionText = ""
    @State private var showAddDialog = false
    @State private var showAnswerDialog = false

    var body: some View {
        VStack(spacing: 0) {
            // Android: Column { Surface(搜索卡, 外边距 14) ; 结果区 }
            searchCard
            resultContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(OCTheme.background)
        .navigationTitle("添加好友")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { applyInitialKeywordIfNeeded() }
        .task(id: query) {
            await runSearch()
        }
        .overlay {
            if showAddDialog, let user = addTarget {
                OCInputOverlay(
                    title: "添加好友",
                    placeholder: "填写验证语",
                    initialValue: "我是橘子聊用户",
                    confirmText: "发送",
                    maxLength: 60,
                    onConfirm: { message in
                        showAddDialog = false
                        send(to: user, message: message, answer: nil)
                    },
                    onDismiss: { showAddDialog = false }
                )
            }
            if showAnswerDialog {
                answerOverlay
            }
        }
    }

    // MARK: 搜索卡

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(OCFont.regular(18))
                    .foregroundColor(OCTheme.secondaryText)
                ZStack(alignment: .leading) {
                    if query.isEmpty {
                        Text("输入橘子号或昵称")
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    TextField("", text: $query)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.text)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(OCFont.regular(16))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Text("通过橘子号精确查找，或输入昵称搜索")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 8)
                .padding(.leading, 4)
        }
        .padding(12)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(14)
    }

    // MARK: 结果

    @ViewBuilder
    private var resultContent: some View {
        if loading {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText {
            OCErrorView(message: errorText) {
                Task { await runSearch(force: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !searched {
            OCContactsEmpty(
                icon: "person.crop.circle.badge.questionmark",
                title: "输入橘子号或昵称",
                hint: "找到好友后可以发送添加申请"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else if results.isEmpty {
            OCContactsEmpty(
                icon: "person.crop.circle.badge.questionmark",
                title: "没有找到相关用户",
                hint: "换个橘子号或昵称试试"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(results) { user in
                        resultRow(user)
                        OCRowDivider(inset: 72)
                    }
                    Color.clear.frame(height: 16)
                }
            }
        }
    }

    private func resultRow(_ user: User) -> some View {
        let detail = details[user.id]
        let blocked = detail?.friendRequestsBlocked == true
        let questionMode = detail?.friendAddMode == "question"
        let isPending = (user.requestPending ?? false) || pendingIds.contains(user.id)
        // Android `UserResultRow`：Row(16/10) → 44 头像(圆角 12) → 12 → 文本列(weight) → 8 → 右侧动作。
        return HStack(spacing: 12) {
            NavigationLink {
                UserProfileView(userId: user.id)
            } label: {
                HStack(spacing: 12) {
                    OCAvatar(
                        url: user.avatar,
                        size: 44,
                        corner: 12,
                        name: user.displayName,
                        vipLevel: user.effectiveVipLevel,
                        pretty: user.isPretty
                    )
                    VStack(alignment: .leading, spacing: 0) {
                        Text(user.displayName)
                            .font(OCFont.medium(15))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                        Text("橘子号 \(user.orangeNumber)")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                            .padding(.top, 2)
                        if let hint = modeHint(detail), !hint.isEmpty,
                           user.isFriend != true, !isPending {
                            Text(hint)
                                .font(OCFont.regular(10))
                                .foregroundColor(blocked ? OCTheme.danger : OCTheme.secondaryText)
                                .lineLimit(1)
                                .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            actionView(user, detail: detail, isPending: isPending, blocked: blocked, questionMode: questionMode)
                .padding(.leading, 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func actionView(
        _ user: User,
        detail: UserDetail?,
        isPending: Bool,
        blocked: Bool,
        questionMode: Bool
    ) -> some View {
        if user.isFriend == true {
            HStack(spacing: 4) {
                Image(systemName: "checkmark")
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                Text("已添加")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
            }
        } else if isPending {
            Text("等待验证")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
        } else if blocked {
            Text("不可添加")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
        } else if checkingIds.contains(user.id) {
            Text("查询中…")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
        } else {
            OCSmallActionButton(title: questionMode ? "答题" : "添加") {
                prepareAdd(user)
            }
        }
    }

    private func modeHint(_ detail: UserDetail?) -> String? {
        guard let detail else { return nil }
        if detail.friendRequestsBlocked == true { return "已禁止加好友" }
        switch detail.friendAddMode {
        case "question":
            let question = (detail.friendQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return "验证问题：\(question.isEmpty ? "请输入答案" : question)"
        case "verify":
            return "需要验证信息"
        case "confirm":
            return "需要对方确认"
        default:
            return "可直接添加"
        }
    }

    // MARK: 回答问题弹窗

    private var answerOverlay: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .onTapGesture { showAnswerDialog = false }
            OCDialogCard {
                Text("回答问题")
                    .font(OCFont.semibold(17))
                    .foregroundColor(OCTheme.text)
                Text(questionText.isEmpty ? "对方设置了好友验证问题" : questionText)
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(OCTheme.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.top, 12)
                TextField("输入你的答案", text: $answer)
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                    .padding(.horizontal, 11)
                    .frame(height: 48)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(OCTheme.separator, lineWidth: 1)
                    )
                    .padding(.top, 12)
                    .onChange(of: answer) { value in
                        // 服务端验证答案上限 100 字，本地先截断，避免提交后才报错。
                        if value.count > 100 { answer = String(value.prefix(100)) }
                    }
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    OCDialogActionButton(title: "取消") {
                        showAnswerDialog = false
                    }
                    OCDialogActionButton(
                        title: "发送申请",
                        primary: true,
                        enabled: !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending
                    ) {
                        let target = questionUser
                        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                        showAnswerDialog = false
                        if let target {
                            send(to: target, message: "我是橘子聊用户", answer: text)
                        }
                    }
                }
                .padding(.top, 18)
            }
        }
    }

    @State private var answer = ""

    // MARK: 业务

    private func runSearch(force: Bool = false) async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = []
            searched = false
            errorText = nil
            loading = false
            return
        }
        if !force {
            do {
                try await Task.sleep(nanoseconds: 350_000_000)
            } catch {
                return
            }
        }
        guard !Task.isCancelled else { return }
        loading = true
        errorText = nil
        do {
            let response: UserListResponse = try await APIClient.shared.get(
                Endpoints.Path.usersSearch,
                query: ["q": text]
            )
            results = response.users.filter { $0.id != app.me?.id }
            searched = true
        } catch {
            results = []
            errorText = OCPageError.text(of: error)
            searched = true
        }
        loading = false
        await loadDetails()
    }

    private func loadDetails() async {
        let targets = results.prefix(20).filter { details[$0.id] == nil }
        guard !targets.isEmpty else { return }
        var merged = details
        for user in targets {
            if let detail: UserDetail = try? await APIClient.shared.get(
                Endpoints.Path.user(user.id)
            ) {
                merged[user.id] = detail
            }
        }
        details = merged
    }

    private func prepareAdd(_ user: User) {
        if let cached = details[user.id] {
            handleAdd(user, detail: cached)
            return
        }
        guard !checkingIds.contains(user.id) else { return }
        checkingIds.insert(user.id)
        Task {
            do {
                let detail: UserDetail = try await APIClient.shared.get(Endpoints.Path.user(user.id))
                details[user.id] = detail
                handleAdd(user, detail: detail)
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            checkingIds.remove(user.id)
        }
    }

    private func handleAdd(_ user: User, detail: UserDetail) {
        if detail.friendRequestsBlocked == true {
            app.showToast("对方已禁止加好友")
        } else if detail.friendAddMode == "question" {
            questionUser = user
            questionText = (detail.friendQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            answer = ""
            showAnswerDialog = true
        } else {
            addTarget = user
            showAddDialog = true
        }
    }

    private func send(to user: User, message: String, answer: String?) {
        guard !sending else { return }
        sending = true
        Task {
            do {
                if let answer, !answer.isEmpty {
                    var body: APIClient.JSONBody = [
                        "toUserId": user.id,
                        "message": message,
                        "answer": answer
                    ]
                    if message.isEmpty { body.removeValue(forKey: "message") }
                    let _: EmptyResponse = try await APIClient.shared.post(
                        Endpoints.Path.friendRequests,
                        body: body
                    )
                    await app.refreshRequests()
                } else {
                    _ = try await app.sendFriendRequest(to: user.id, message: message)
                }
                pendingIds.insert(user.id)
                app.showToast("好友申请已发送")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            sending = false
        }
    }

    /// 首次进入时带出通讯录搜索词。
    private func applyInitialKeywordIfNeeded() {
        let value = initialKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty, !value.isEmpty else { return }
        query = value
    }
}
