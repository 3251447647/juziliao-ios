import SwiftUI

/// 聊天信息：单聊显示对方资料与会话开关；群聊显示公告、成员与群管理入口。
@MainActor
struct ChatInfoView: View {
    let conversationId: Int

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: ChatConversationDetailResponse?
    @State private var groupDetail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var pinned = false
    @State private var muted = false
    @State private var updating = false
    @State private var showClearConfirm = false
    @State private var clearing = false
    @State private var showNotice = false
    @State private var showSearch = false

    private var meId: Int { app.me?.id ?? 0 }
    private var conversation: Conversation {
        detail?.conversation ?? app.conversation(id: conversationId) ?? Conversation()
    }
    private var isGroup: Bool { conversation.isGroup }

    private var peer: User? {
        guard !isGroup else { return nil }
        if let user = detail?.members.first(where: { $0.id > 0 && $0.id != meId }) {
            return user
        }
        if let peerId = conversation.peerId,
           let friend = app.friends.first(where: { $0.user.id == peerId }) {
            return friend.user
        }
        return nil
    }

    private var groupMembers: [GroupMember] {
        if let list = groupDetail?.memberList, !list.isEmpty {
            return list
        }
        return detail?.memberDetails ?? []
    }

    private var membersHidden: Bool {
        detail?.membersHidden ?? groupDetail?.membersHidden ?? false
    }

    private var groupMemberCount: Int {
        if let count = groupDetail?.group.memberCount, count > 0 { return count }
        if !groupMembers.isEmpty { return groupMembers.count }
        return max(0, conversation.memberCount ?? 0)
    }

    private var noticeText: String {
        let value = groupDetail?.group.notice
            ?? conversation.groupNotice
            ?? conversation.notice
            ?? ""
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var noticeImages: [String] {
        groupDetail?.group.noticeImages ?? conversation.groupNoticeImages ?? conversation.noticeImages ?? []
    }

    private var noticeUpdatedAt: Int64? {
        groupDetail?.group.noticeUpdatedAt ?? conversation.groupNoticeUpdatedAt ?? conversation.noticeUpdatedAt
    }

    @ViewBuilder
    private var contentBody: some View {
        if loading {
            OCLoadingView(text: "加载聊天信息…")
        } else if let errorText, detail == nil {
            OCErrorView(message: errorText) {
                Task { await load() }
            }
        } else {
            listContent
        }
    }

    var body: some View {
        contentBody
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OCTheme.background.ignoresSafeArea())
        .navigationTitle("聊天信息")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .alert("清空聊天记录", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                clearChat()
            }
        } message: {
            Text("将删除本机会话与聊天记录，服务端也会隐藏该会话；对方不受影响，操作后无法恢复。")
        }
        .sheet(isPresented: $showNotice) {
            ChatGroupNoticeSheet(
                notice: noticeText,
                images: noticeImages,
                updatedAt: noticeUpdatedAt
            )
        }
        .sheet(isPresented: $showSearch) {
            ChatSearchView(
                conversationId: conversationId,
                title: conversation.displayTitle,
                localMessages: []
            ) { _ in
                showSearch = false
            }
        }
    }

    private var listContent: some View {
        List {
            headerSection
            if isGroup {
                noticeSection
            }
            searchSection
            settingsSection
            if isGroup {
                membersSection
                manageSection
            }
            clearSection
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private var searchSection: some View {
        Section {
            Button {
                showSearch = true
            } label: {
                settingLabel(icon: "magnifyingglass", title: "查找聊天记录")
            }
            .buttonStyle(.plain)
        }
        .listRowBackground(OCTheme.card)
    }

    private var headerSection: some View {
        Section {
            if let peer {
                NavigationLink {
                    UserProfileView(userId: peer.id)
                } label: {
                    headerRow(peer: peer)
                }
            } else {
                headerRow(peer: nil)
            }
        }
        .listRowBackground(OCTheme.card)
    }

    private func headerRow(peer: User?) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: isGroup ? conversation.avatar : peer?.avatar,
                size: 58,
                corner: 16,
                name: headerTitle,
                isGroup: isGroup
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(headerTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(headerSubtitle)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                if !signatureText.isEmpty {
                    Text(signatureText)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                        .lineLimit(1)
                }
                if isGroup && conversation.isBanned {
                    Text("该群已被封禁")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(OCTheme.danger)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var headerTitle: String {
        if isGroup {
            let name = groupDetail?.group.displayName ?? ""
            return name.isEmpty ? conversation.displayTitle : name
        }
        return peer?.displayName ?? conversation.displayTitle
    }

    private var headerSubtitle: String {
        if isGroup {
            let base = "\(groupMemberCount) 位成员"
            let no = groupDetail?.group.groupNo ?? conversation.groupNo ?? ""
            return no.isEmpty ? base : "\(base) · 群号 \(no)"
        }
        if let peer {
            let orange = peer.orangeNumber
            return orange.isEmpty ? "橘子聊用户" : "橘子号 \(orange)"
        }
        return "橘子聊用户"
    }

    private var signatureText: String {
        if isGroup {
            let description = groupDetail?.group.description ?? ""
            return description.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (peer?.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var noticeSection: some View {
        Section {
            Button {
                if noticeText.isEmpty && noticeImages.isEmpty { return }
                showNotice = true
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(noticeText.isEmpty ? "暂无群公告" : noticeText)
                        .font(.system(size: 14))
                        .foregroundColor(noticeText.isEmpty ? OCTheme.tertiaryText : OCTheme.text)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    if let updated = noticeUpdatedAt, updated > 0 {
                        Text("更新于 \(TimeText.messageSeparator(updated))")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.tertiaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(noticeText.isEmpty && noticeImages.isEmpty)
        } header: {
            Text("群公告")
        }
        .listRowBackground(OCTheme.card)
    }

    private var settingsSection: some View {
        Section("会话设置") {
            Toggle(isOn: pinnedBinding) {
                settingLabel(icon: "pin.fill", title: "置顶聊天")
            }
            .tint(OCTheme.primary)
            .disabled(updating)

            Toggle(isOn: mutedBinding) {
                settingLabel(icon: "bell.slash.fill", title: "消息免打扰")
            }
            .tint(OCTheme.primary)
            .disabled(updating)
        }
        .listRowBackground(OCTheme.card)
    }

    private var pinnedBinding: Binding<Bool> {
        Binding(
            get: { pinned },
            set: { value in setPinned(value) }
        )
    }

    private var mutedBinding: Binding<Bool> {
        Binding(
            get: { muted },
            set: { value in setMuted(value) }
        )
    }

    private func settingLabel(icon: String, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.primary)
                .frame(width: 24)
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
        }
    }

    private var membersSection: some View {
        Section {
            if membersHidden {
                Text("群成员已隐藏")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
            } else if groupMembers.isEmpty {
                Text("暂无成员信息")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                ForEach(Array(groupMembers.prefix(50))) { member in
                    memberRow(member)
                }
                if groupMembers.count > 50 {
                    Text("仅展示前 50 位成员")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
        } header: {
            HStack {
                Text("群成员")
                Spacer(minLength: 0)
                Text("\(groupMemberCount) 人")
            }
        }
        .listRowBackground(OCTheme.card)
    }

    private func memberRow(_ member: GroupMember) -> some View {
        // Android `GroupInfoScreen.MembersCard.onMemberClick`：push UserProfile(userId, groupId)。
        NavigationLink {
            UserProfileView(userId: member.user.id, groupId: groupId)
        } label: {
            HStack(spacing: 10) {
                OCAvatar(
                    url: member.user.avatar,
                    size: 36,
                    corner: 10,
                    name: member.displayName
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(member.displayName)
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if !memberRole(member).isEmpty {
                        Text(memberRole(member))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(memberRole(member) == "群主" ? OCTheme.goldText : OCTheme.primary)
                    }
                }
                Spacer(minLength: 0)
                if member.isMuted {
                    Image(systemName: "bell.slash.fill")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func memberRole(_ member: GroupMember) -> String {
        if member.isOwnerMember { return "群主" }
        if member.isAdminMember { return "管理员" }
        return ""
    }

    private var groupId: Int? {
        if let id = groupDetail?.group.id, id > 0 { return id }
        if let id = conversation.groupId, id > 0 { return id }
        return nil
    }

    private var manageSection: some View {
        Section("群设置") {
            if let groupId {
                NavigationLink {
                    GroupManageView(groupId: groupId)
                } label: {
                    OCSettingRow(
                        icon: "gearshape.fill",
                        title: "群管理",
                        subtitle: "成员、公告与权限设置"
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("群信息加载中…")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .listRowBackground(OCTheme.card)
    }

    private var clearSection: some View {
        Section {
            Button(role: .destructive) {
                showClearConfirm = true            } label: {
                HStack {
                    Spacer(minLength: 0)
                    Text(clearing ? "清空中…" : "清空聊天记录")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.danger)
                    Spacer(minLength: 0)
                }
                .frame(height: 44)
            }
            .buttonStyle(.plain)
            .disabled(clearing)
        } footer: {
            Text("删除后本机不再显示该会话；服务端会隐藏你的会话记录，不影响对方。")
        }
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            let response: ChatConversationDetailResponse = try await APIClient.shared.get(
                Endpoints.Path.conversation(conversationId)
            )
            detail = response
            pinned = response.conversation.isPinned
            muted = response.conversation.isMuted
            if response.conversation.isGroup,
               let groupId = response.conversation.groupId,
               groupId > 0 {
                let loaded: GroupDetailResponse? = try? await APIClient.shared.get(
                    Endpoints.Path.group(groupId)
                )
                groupDetail = loaded
            }
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }

    private func setPinned(_ value: Bool) {
        guard !updating else { return }
        let previous = pinned
        pinned = value
        updating = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.patch(
                    Endpoints.Path.conversation(conversationId),
                    body: ["pinned": value]
                )
                applyLocalConversation()
                app.showToast(value ? "已置顶" : "已取消置顶")
            } catch {
                pinned = previous
                app.showToast(OCPageError.text(of: error))
            }
            updating = false
        }
    }

    private func setMuted(_ value: Bool) {
        guard !updating else { return }
        let previous = muted
        muted = value
        updating = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.patch(
                    Endpoints.Path.conversation(conversationId),
                    body: ["muted": value]
                )
                applyLocalConversation()
                app.showToast(value ? "已开启免打扰" : "已关闭免打扰")
            } catch {
                muted = previous
                app.showToast(OCPageError.text(of: error))
            }
            updating = false
        }
    }

    private func applyLocalConversation() {
        guard var item = app.conversation(id: conversationId) else { return }
        item.pinned = pinned
        item.muted = muted
        app.upsertConversation(item)
    }

    private func clearChat() {
        guard !clearing else { return }
        clearing = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.conversation(conversationId)
                )
                app.removeConversation(id: conversationId)
                app.showToast("聊天记录已清空")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            clearing = false
        }
    }
}

private struct ChatGroupNoticeSheet: View {
    let notice: String
    let images: [String]
    let updatedAt: Int64?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("群公告")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(width: 30, height: 30)
                            .background(OCTheme.fieldBackground)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                Text(notice.isEmpty ? "暂无群公告" : notice)
                    .font(.system(size: 15))
                    .foregroundColor(notice.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let updatedAt, updatedAt > 0 {
                    Text("更新于 \(TimeText.messageSeparator(updatedAt))")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                }
                ForEach(images, id: \.self) { raw in
                    if let url = Endpoints.mediaURL(raw) {
                        AsyncImage(url: url) { phase in
                            if case .success(let image) = phase {
                                image
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                OCTheme.fieldBackground
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.medium, .large])
    }
}

private struct ChatConversationDetailResponse: Decodable {
    var conversation: Conversation = Conversation()
    var members: [User] = []
    var memberDetails: [GroupMember] = []
    var membersHidden: Bool = false

    private enum CodingKeys: String, CodingKey {
        case conversation, members, memberDetails, membersHidden
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        conversation = ((try? container.decodeIfPresent(Conversation.self, forKey: .conversation)))
            ?? Conversation()
        members = ((try? container.decodeIfPresent([User].self, forKey: .members))) ?? []
        memberDetails = ((try? container.decodeIfPresent([GroupMember].self, forKey: .memberDetails))) ?? []
        membersHidden = ((try? container.decodeIfPresent(Bool.self, forKey: .membersHidden))) ?? false
    }
}
