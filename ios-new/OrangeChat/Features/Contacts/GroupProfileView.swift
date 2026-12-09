import SwiftUI
import UIKit

/// 群资料：头像 / 群名 / 群号 / 简介 / 建群时间 / 成员情况 + 底部固定操作。
/// 版式对齐 `GroupProfileScreen.kt`：主卡圆角 22、88 头像（圆角 26）、底部 3 个 44 高按钮。
struct GroupProfileView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var descriptionExpanded = false
    @State private var memberRoute = false
    @State private var showChat = false
    @State private var chatConversation: Conversation?
    @State private var showLeaveConfirm = false
    @State private var showDisbandConfirm = false
    @State private var supportConnecting = false
    @State private var menuOpen = false
    @State private var showShare = false
    @State private var showQr = false
    @State private var showReport = false

    private var meId: Int { app.me?.id ?? 0 }
    private var group: Group { detail?.group ?? Group() }
    private var members: [GroupMember] { detail?.memberList ?? [] }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var membersHidden: Bool { (detail?.membersHidden ?? false) && !isManager }
    private var banned: Bool { group.isBanned }
    private var memberTotal: Int { max(group.memberCount ?? 0, members.count) }

    private var conversation: Conversation? {
        app.conversations.first { $0.isGroup && $0.groupId == groupId }
    }

    // MARK: 业务

    var body: some View {
        VStack(spacing: 0) {
            // Android `PageScaffold(actions = ...)`：右上角 MoreVert → DropdownMenu「分享群聊」「举报」
            OCAppTopBar(title: "群资料", onBack: { dismiss() }) {
                OCTopMenu(iconColor: OCTheme.text, enabled: detail != nil && !banned, isOpen: $menuOpen)
            }

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .overlay {
            if menuOpen {
                OCTopMenuOverlay(isOpen: $menuOpen, items: menuItems, topPadding: 52, trailingPadding: 8)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
            let changed = GroupEvents.groupId(from: note)
            guard changed == 0 || changed == groupId else { return }
            Task { await load(force: true) }
        }
        .navigationDestination(isPresented: $showChat) {
            if let conversation = chatConversation {
                ConversationEntryView(conversation: conversation)
            }
        }
        .navigationDestination(isPresented: $memberRoute) {
            MemberManageView(groupId: groupId)
        }
        .overlay {
            if showShare {
                ShareGroupSheet(groupId: groupId)
            }
            if showQr {
                GroupQrView(groupId: groupId, onClose: { showQr = false })
            }
            if showReport {
                ReportGroupSheet(groupId: groupId)
            }
            if showLeaveConfirm {
                OCConfirmOverlay(
                    title: "退出群聊",
                    message: "退出后将不再接收该群消息，聊天记录仍保留在本机。",
                    confirmText: "退出",
                    danger: true,
                    onConfirm: {
                        showLeaveConfirm = false
                        leaveGroup()
                    },
                    onDismiss: { showLeaveConfirm = false }
                )
            }
            if showDisbandConfirm {
                OCConfirmOverlay(
                    title: "解散群聊",
                    message: "解散后群聊将被删除，所有成员将被移出，且无法恢复。",
                    confirmText: "解散",
                    danger: true,
                    onConfirm: {
                        showDisbandConfirm = false
                        disbandGroup()
                    },
                    onDismiss: { showDisbandConfirm = false }
                )
            }
        }
    }

    /// Android `GroupProfileScreen` 的 DropdownMenu 两项：分享群聊（橙）、举报（红）。
    private var menuItems: [OCTopMenuItem] {
        [
            OCTopMenuItem(title: "分享群聊", symbol: "square.and.arrow.up", tint: OCTheme.orange) {
                showShare = true
            },
            OCTopMenuItem(title: "举报", symbol: "exclamationmark.triangle", tint: OCTheme.danger, danger: true) {
                showReport = true
            }
        ]
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let detail {
            if banned {
                bannedContent(detail)
            } else {
                profileScroll(detail)
            }
        } else {
            OCErrorView(message: errorText ?? "群资料加载失败") {
                Task { await load(force: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func profileScroll(_ detail: GroupDetailResponse) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    heroCard
                    descriptionCard
                    createdAtCard
                    statsCard
                    Color.clear.frame(height: 18)
                }
            }
            .refreshable { await load(force: true) }
            bottomBar
        }
    }

    private var heroCard: some View {
        VStack(spacing: 0) {
            OCAvatar(
                url: group.avatar,
                size: 88,
                corner: 26,
                name: group.displayName,
                isGroup: true,
                pretty: group.hasPretty
            )
            HStack(spacing: 5) {
                Text(group.displayName)
                    .font(OCFont.bold(20))
                    .foregroundColor(group.hasPretty ? OCTheme.groupPretty : OCTheme.text)
                    .lineLimit(1)
                if group.hasPretty {
                    OCGroupPrettyTag()
                }
            }
            .padding(.top, 12)

            HStack(spacing: 4) {
                Text("\(memberTotal) 位成员 · 群号 \(groupNoText)")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                Button(action: copyGroupNo) {
                    Image(systemName: "doc.on.doc")
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.orange)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 22)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var groupNoText: String {
        let number = (group.groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return number.isEmpty ? "\(groupId)" : number
    }

    private var descriptionText: String {
        (group.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var descriptionCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("群简介")
                .font(OCFont.semibold(15))
                .foregroundColor(OCTheme.text)
            if descriptionText.isEmpty {
                Text("暂无群简介")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 8)
            } else {
                Text(descriptionText)
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(6)
                    .lineLimit(descriptionExpanded ? nil : 6)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                Text(descriptionExpanded ? "收起" : "展开")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.orange)
                    .padding(.top, 6)
                    .onTapGesture { descriptionExpanded.toggle() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    private var createdAtCard: some View {
        HStack(spacing: 0) {
            Text("建群时间")
                .font(OCFont.regular(14))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
            Text((group.createdAt ?? 0) > 0 ? TimeText.full(group.createdAt ?? 0) : "未知")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    private var statsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("成员情况")
                    .font(OCFont.semibold(15))
                    .foregroundColor(OCTheme.text)
                if !membersHidden {
                    Spacer(minLength: 0)
                    Text("\(memberTotal) 人")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                    Image(systemName: "chevron.right")
                        .font(OCFont.regular(17))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.leading, 2)
                }
            }
            if membersHidden {
                Text("群成员信息已隐藏")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 10)
            } else if let stats = detail?.memberStats, statsHasData(stats) {
                // Android `MemberStatsCard`：最近发言在先生成行，性别与地区各间距 7。
                // Android：标题行后 Spacer(10)，各 StatLine 之间 Spacer(7)。
                statLine(label: "最近发言", value: "\(stats.activeCount) 人")
                    .padding(.top, 10)
                if stats.male + stats.female + stats.unknown > 0 {
                    statLine(label: "性别分布", value: genderLine(stats))
                        .padding(.top, 7)
                }
                if !stats.regions.isEmpty {
                    statLine(label: "地区", value: regionLine(stats))
                        .padding(.top, 7)
                }
            } else {
                Text("暂无成员统计")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if !membersHidden { memberRoute = true }
        }
    }

    private func statsHasData(_ stats: GroupMemberStats) -> Bool {
        stats.activeCount > 0 || stats.male > 0 || stats.female > 0
            || stats.unknown > 0 || !stats.regions.isEmpty
    }

    private func genderLine(_ stats: GroupMemberStats) -> String {
        var parts: [String] = []
        if stats.male > 0 { parts.append("男 \(stats.male)") }
        if stats.female > 0 { parts.append("女 \(stats.female)") }
        if stats.unknown > 0 { parts.append("未知 \(stats.unknown)") }
        return parts.joined(separator: " · ")
    }

    private func regionLine(_ stats: GroupMemberStats) -> String {
        stats.regions.prefix(4).map { "\($0.name) \($0.count)" }.joined(separator: " · ")
    }

    private func statLine(label: String, value: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
            Text(value)
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.text)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 9) {
            Button {
                showQr = true
            } label: {
                bottomButton(title: "群二维码", icon: "qrcode", filled: false)
            }
            .buttonStyle(.plain)

            Button {
                showShare = true
            } label: {
                bottomButton(title: "分享群聊", icon: "square.and.arrow.up", filled: false)
            }
            .buttonStyle(.plain)

            if isManager {
                NavigationLink {
                    GroupEditView(groupId: groupId)
                } label: {
                    bottomButton(title: "编辑资料", icon: "pencil", filled: false)
                }
                .buttonStyle(.plain)
            }

            Button(action: openChat) {
                bottomButton(title: "发消息", icon: "bubble.left.fill", filled: true)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(OCTheme.card)
    }

    private func bottomButton(title: String, icon: String, filled: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(OCFont.regular(16))
            Text(title)
                .font(OCFont.semibold(13))
                .lineLimit(1)
        }
        .foregroundColor(filled ? OCTheme.card : OCTheme.orangeDeep)
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .background(filled ? OCTheme.orange : OCTheme.orangeSoft)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: 封禁态

    private func bannedContent(_ detail: GroupDetailResponse) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    ZStack {
                        Circle()
                            .fill(OCTheme.danger.opacity(0.1))
                            .frame(width: 52, height: 52)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(OCFont.regular(28))
                            .foregroundColor(OCTheme.danger)
                    }
                    Text("群聊已被封禁")
                        .font(OCFont.bold(17))
                        .foregroundColor(OCTheme.text)
                        .padding(.top, 12)
                    if !group.name.isEmpty {
                        Text(group.name)
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                            .padding(.top, 4)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("封禁原因")
                            .font(OCFont.regular(11.5))
                            .foregroundColor(OCTheme.secondaryText)
                        Text(
                            (group.banReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "违反社区规范"
                                : (group.banReason ?? "")
                        )
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.text)
                        .lineSpacing(6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 18)
                    Text("封禁期间无法查看成员、公告与群资料，也无法发送消息。")
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 14)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 24)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.top, 18)

                if isOwner {
                    bannedButton(title: "解散群聊", color: OCTheme.danger, action: { showDisbandConfirm = true })
                        .padding(.top, 16)
                    bannedButton(
                        title: supportConnecting ? "正在连接…" : "联系在线客服",
                        color: OCTheme.orange,
                        enabled: !supportConnecting,
                        icon: "headphones",
                        action: contactSupport
                    )
                    .padding(.top, 10)
                } else {
                    bannedButton(title: "退出群聊", color: OCTheme.danger, action: { showLeaveConfirm = true })
                        .padding(.top, 16)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    private func bannedButton(
        title: String,
        color: Color,
        enabled: Bool = true,
        icon: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(OCFont.regular(18))
                        .foregroundColor(.white)
                }
                Text(title)
                    .font(OCFont.semibold(15))
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(enabled ? color : color.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: 业务

    private func openChat() {
        guard let conversation else {
            app.showToast("你还没有该群的会话")
            return
        }
        chatConversation = conversation
        showChat = true
    }

    private func copyGroupNo() {
        let number = groupNoText
        guard !number.isEmpty else { return }
        UIPasteboard.general.string = number
        app.showToast("群号 \(number) 已复制")
    }

    private func leaveGroup() {
        Task {
            do {
                try await GroupService.leave(groupId)
                await app.refreshConversations()
                GroupEvents.left(groupId)
                app.showToast("已退出群聊")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func disbandGroup() {
        Task {
            do {
                try await GroupService.disband(groupId)
                await app.refreshConversations()
                GroupEvents.left(groupId)
                app.showToast("群聊已解散")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func contactSupport() {
        guard !supportConnecting else { return }
        supportConnecting = true
        Task {
            supportConnecting = false
            app.showToast("请前往「我的 - 帮助与反馈」联系客服")
        }
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            detail = try await GroupService.detail(groupId)
            errorText = nil
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }
}
