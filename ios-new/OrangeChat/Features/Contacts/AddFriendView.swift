import SwiftUI

/// 添加朋友：输入橘子号 / 昵称 / 群号搜索，找到后发好友申请或申请进群。
struct AddFriendView: View {
    @EnvironmentObject private var app: AppState
    @State var initialKeyword: String = ""

    @State private var keyword = ""
    @State private var results: [User] = []
    @State private var groups: [GroupSummary] = []
    @State private var searching = false
    @State private var searched = false
    @State private var errorText: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    OCInputField(
                        placeholder: "橘子号 / 昵称 / 群号",
                        text: $keyword,
                        submitLabel: .search,
                        onSubmit: { search() }
                    )
                    Button("搜索", action: search)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 64, height: 44)
                        .background(OCTheme.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .disabled(searching)
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            } footer: {
                Text("通过橘子号可以精确查找，也可以用昵称搜索。")
            }

            if searching {
                Section {
                    OCLoadingView(text: "搜索中…")
                }
            } else if let errorText {
                Section {
                    OCErrorView(message: errorText, retry: search)
                }
            } else if searched && results.isEmpty && groups.isEmpty {
                Section {
                    OCEmptyState(icon: "person.crop.circle.badge.questionmark", title: "没有找到相关用户或群聊")
                }
            }

            if !results.isEmpty {
                Section("用户") {
                    ForEach(results) { user in
                        NavigationLink {
                            UserProfileView(userId: user.id)
                        } label: {
                            OCContactRow(user: user)
                        }
                        .listRowInsets(EdgeInsets())
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                quickAdd(user)
                            } label: {
                                Text("加好友")
                            }
                            .tint(OCTheme.primary)
                        }
                    }
                }
            }

            if !groups.isEmpty {
                Section("群聊") {
                    ForEach(groups) { group in
                        NavigationLink {
                            GroupJoinView(group: group)
                        } label: {
                            groupRow(group)
                        }
                        .listRowInsets(EdgeInsets())
                    }
                }
            }
        }
        .navigationTitle("添加朋友")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let value = initialKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard keyword.isEmpty, !value.isEmpty else { return }
            keyword = value
            search()
        }
    }

    private func groupRow(_ group: GroupSummary) -> some View {
        let subtitle = groupSubtitle(group)
        let isMember = group.isMember == true
        let level = group.vipLevel ?? 0
        return HStack(spacing: 12) {
            OCAvatar(url: group.avatar, size: 44, corner: 12, name: group.displayName, isGroup: true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(group.displayName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if level > 0 {
                        OCTag(text: "群VIP\(level)")
                    }
                }
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if isMember {
                Text("已加入")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 60)
    }

    private func groupSubtitle(_ group: GroupSummary) -> String {
        var parts: [String] = []
        if let no = group.groupNo, !no.isEmpty {
            parts.append("群号 \(no)")
        }
        parts.append("\(Formatters.count(group.memberCount ?? 0)) 人")
        return parts.joined(separator: " · ")
    }

    private func quickAdd(_ user: User) {
        Task {
            do {
                let detail: UserDetail = try await APIClient.shared.get(Endpoints.Path.user(user.id))
                if detail.isFriend == true {
                    app.showToast("已经是好友了")
                    return
                }
                if detail.requestPending == true {
                    app.showToast("已发送过申请，等待对方通过")
                    return
                }
                if detail.friendRequestsBlocked == true {
                    app.showToast("对方已禁止加好友")
                    return
                }
                _ = try await app.sendFriendRequest(to: user.id, message: "我是橘子聊用户")
                app.showToast("好友申请已发送")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func search() {
        let value = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            app.showToast("请输入橘子号、昵称或群号")
            return
        }
        guard !searching else { return }
        searching = true
        errorText = nil
        Task {
            do {
                async let userTask: UserListResponse = APIClient.shared.get(
                    Endpoints.Path.usersSearch,
                    query: ["q": value]
                )
                async let groupTask: GroupListResponse = APIClient.shared.get(
                    Endpoints.Path.groupsSearch,
                    query: ["q": value]
                )
                let userResult = try await userTask
                let groupResult = try? await groupTask
                results = userResult.users.filter { $0.id != app.me?.id }
                groups = groupResult?.groups ?? []
            } catch {
                results = []
                groups = []
                errorText = OCPageError.text(of: error)
            }
            searched = true
            searching = false
        }
    }
}

/// 群搜索结果页：展示群信息并申请加入。
struct GroupJoinView: View {
    @EnvironmentObject private var app: AppState
    let group: GroupSummary
    @State private var message = ""
    @State private var submitting = false
    @State private var pending = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    OCAvatar(url: group.avatar, size: 76, corner: 20, name: group.displayName, isGroup: true)
                    Text(group.displayName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .padding(.top, 8)

                OCSectionCard {
                    VStack(spacing: 12) {
                        OCSettingRow(icon: "text.bubble", title: "验证消息")
                        OCInputField(placeholder: "自我介绍（选填）", text: $message, submitLabel: .done)
                            .padding(.horizontal, 16)
                        OCPrimaryButton(
                            title: buttonTitle,
                            loading: submitting,
                            enabled: !submitting && !requested && !inGroup,
                            action: join
                        )
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 16)
        }
        .background(OCTheme.background)
        .navigationTitle("群聊资料")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let no = group.groupNo, !no.isEmpty { parts.append("群号 \(no)") }
        parts.append("\(Formatters.count(group.memberCount ?? 0)) 人")
        return parts.joined(separator: " · ")
    }

    private var inGroup: Bool { group.isMember ?? false }

    private var requested: Bool { pending || (group.requestPending ?? false) }

    private var buttonTitle: String {
        if inGroup { return "已在群中" }
        if requested { return "已申请，等待审核" }
        return "申请加入"
    }

    private func join() {
        guard !submitting else { return }
        submitting = true
        Task {
            do {
                let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
                var body: APIClient.JSONBody = [:]
                if !text.isEmpty { body["message"] = text }
                let _: EmptyResponse = try await APIClient.shared.post(
                    "/groups/\(group.id)/join-requests",
                    body: body
                )
                pending = true
                app.showToast("已发送入群申请")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }
}

/// 会话占位页：聊天页由聊天模块提供，这里避免通讯录里的群聊入口无处可去。
/// 从群聊/联系人等处进入会话：直接渲染真实聊天页。
struct ConversationEntryView: View {
    let conversation: Conversation

    var body: some View {
        ChatView(
            conversationId: conversation.id,
            fallbackTitle: conversation.displayTitle
        )
        .toolbar(.hidden, for: .tabBar)
    }
}

/// 通知列表：群通知 / 系统通知共用。
struct NoticesView: View {
    @EnvironmentObject private var app: AppState
    let type: String
    let title: String
    @State private var marking = false

    private var items: [Notice] {
        let filtered: [Notice]
        if type == "group" {
            filtered = app.notices.filter { $0.type == "group" }
        } else {
            filtered = app.notices.filter { $0.type != "friend" && $0.type != "group" }
        }
        return filtered.sorted { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
    }

    var body: some View {
        List {
            if items.isEmpty {
                Section {
                    OCEmptyState(icon: "bell.slash", title: "暂无\(title)")
                }
            } else {
                Section {
                    ForEach(items) { notice in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                if !notice.isRead {
                                    OCDot(size: 7)
                                }
                                Text(notice.title.isEmpty ? title : notice.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                Text(Formatters.feed(notice.createdAt))
                                    .font(.system(size: 11))
                                    .foregroundColor(OCTheme.tertiaryText)
                            }
                            if !notice.body.isEmpty {
                                Text(notice.body)
                                    .font(.system(size: 13))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .onTapGesture { app.markNoticeRead(notice) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await app.refreshNotices() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(marking ? "处理中…" : "全部已读") {
                    guard !marking else { return }
                    marking = true
                    Task {
                        await app.markAllNoticesRead()
                        marking = false
                    }
                }
                .font(.system(size: 14))
                .disabled(marking || items.isEmpty)
            }
        }
        .task { await app.refreshNotices() }
    }
}