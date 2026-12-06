import SwiftUI
import Foundation
import UIKit

/// 群资料页：群头像 / 群名（靓号紫）+ 成员数·群号复制、建群时间、成员情况，
/// 底部固定「分享群聊 / 编辑资料（管理员）/ 发消息」；全部设置项收敛到全屏 GroupManageView。
@MainActor
struct GroupProfileView: View {
    let groupId: Int

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?

    @State private var showShare = false
    @State private var showInvite = false
    @State private var showReportAlert = false
    @State private var reportReason = ""
    @State private var reporting = false

    @State private var openedConversation: Conversation?
    @State private var showChat = false
    @State private var openingChat = false

    @State private var showLeaveConfirm = false
    @State private var showDisbandConfirm = false
    @State private var leaving = false

    @State private var supportOpening = false
    @State private var supportConversation: Conversation?
    @State private var showSupportChat = false

    private var group: Group? { detail?.group }

    private var myRole: String? {
        if let role = detail?.myRole, !role.isEmpty { return role }
        return detail?.members.first(where: { $0.user.id == app.me?.id })?.role
    }

    private var isOwner: Bool {
        myRole == "owner" || group?.ownerId == app.me?.id
    }

    private var isAdmin: Bool {
        if isOwner { return true }
        if myRole == "admin" { return true }
        return detail?.members.first(where: { $0.user.id == app.me?.id })?.isAdminMember == true
    }

    private var isManager: Bool { isOwner || isAdmin }

    private var membersHiddenForMe: Bool {
        guard let detail else { return false }
        return detail.isMembersHidden && !isManager
    }

    private var hasPretty: Bool { group?.hasPrettyId ?? false }

    private var memberCount: Int {
        guard let detail else { return 0 }
        return max(0, detail.group.memberCount ?? detail.members.count)
    }

    private var isBanned: Bool { group?.isBanned ?? false }

    private var groupConversation: Conversation? {
        app.conversations.first(where: { $0.isGroup && $0.groupId == groupId })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, detail == nil {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else if let detail {
                    if detail.group.isBanned {
                        bannedContent(detail.group)
                    } else {
                        headerCard(detail)
                        descriptionCard(detail.group)
                        memberStatsCard(detail)
                        shareCard
                        infoCard(detail)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 26)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("群资料")
        .ocHidesTabBar()
        .toolbar {
            if !isBanned {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showShare = true
                        } label: {
                            Label("分享群聊", systemImage: "square.and.arrow.up")
                        }
                        Button(role: .destructive) {
                            reportReason = ""
                            showReportAlert = true
                        } label: {
                            Label("举报", systemImage: "exclamationmark.bubble")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundColor(OCTheme.text)
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("更多操作")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let detail, !detail.group.isBanned {
                bottomBar(detail)
            }
        }
        .refreshable {
            await load()
        }
        .task {
            await load()
        }
        .onAppear {
            guard detail != nil else { return }
            Task { await load() }
        }
        .navigationDestination(isPresented: $showChat) {
            if let openedConversation {
                ChatScreen(conversation: openedConversation)
            }
        }
        .navigationDestination(isPresented: $showSupportChat) {
            if let supportConversation {
                ChatScreen(conversation: supportConversation)
            }
        }
        .sheet(isPresented: $showShare) {
            GroupShareView(groupId: groupId) { sent in
                app.showToast("已分享给 \(sent) 位好友")
            }
        }
        .sheet(isPresented: $showInvite) {
            InviteMembersView(
                groupId: groupId,
                existingMemberIds: Set((detail?.members ?? []).map { $0.user.id })
            ) { response in
                if var current = detail {
                    current.group = response.group
                    current.members = response.members
                    detail = current
                }
                app.showToast("已邀请新成员")
            }
        }
        .alert("举报群聊", isPresented: $showReportAlert) {
            TextField("请填写举报原因", text: $reportReason, axis: .vertical)
                .lineLimit(2...4)
            Button("取消", role: .cancel) {}
            Button("提交") {
                submitReport()
            }
            .disabled(reporting || reportReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("举报信息仅用于平台审核，不会展示给群成员。")
        }
        .alert("退出群聊", isPresented: $showLeaveConfirm) {
            Button("退出", role: .destructive) {
                leaveGroup()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后将不再接收该群聊的消息。")
        }
        .alert("解散群聊", isPresented: $showDisbandConfirm) {
            Button("解散", role: .destructive) {
                disbandGroup()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("解散后群聊与聊天记录将被删除，所有成员都无法继续聊天。")
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupChanged)) { notification in
            if let group = notification.userInfo?["group"] as? Group, group.id == groupId {
                if var current = detail {
                    current.group = group
                    if let hidden = group.membersHidden {
                        current.membersHidden = hidden
                    }
                    detail = current
                }
            } else if let gid = notification.userInfo?["groupId"] as? Int, gid == groupId {
                Task { await load() }
            }
        }
    }

    // MARK: - 头部

    private func headerCard(_ detail: GroupDetailResponse) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let group = detail.group
        return VStack(spacing: 12) {
            OCAvatar(
                url: group.avatar,
                size: 88,
                corner: 22,
                name: group.name,
                isGroup: true,
                pretty: group.hasPrettyId
            )
            .padding(.top, 4)

            HStack(spacing: 6) {
                Text(group.name)
                    .font(.system(size: 21, weight: .bold))
                    .ocGroupNameStyle(pretty: group.hasPrettyId)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if group.hasPrettyId {
                    OCGroupPrettyBadge()
                        .fixedSize()
                }
            }
            .padding(.horizontal, 8)

            HStack(spacing: 6) {
                Text("\(memberCount) 位成员")
                    .font(.system(size: 12.5))
                    .foregroundColor(OCTheme.secondaryText)

                Text("·")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.6))

                Text("群号 \(group.groupNumber)")
                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)

                Button {
                    copyGroupNumber(group.groupNumber)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 26, height: 26)
                        .background(OCTheme.fieldBackground)
                        .clipShape(Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制群号")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .background(OCTheme.card)
        .clipShape(shape)
        .overlay(shape.stroke(OCTheme.separator, lineWidth: 0.6))
    }

    // MARK: - 群简介

    private func descriptionCard(_ group: Group) -> some View {
        let shape = RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous)
        let text = group.descriptionText
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
                Text("群简介")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
            }
            Text(text.isEmpty ? "暂无群简介" : text)
                .font(.system(size: 13))
                .foregroundColor(text.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(shape)
        .overlay(shape.stroke(OCTheme.separator, lineWidth: 0.6))
    }

    // MARK: - 成员情况

    private func memberStatsCard(_ detail: GroupDetailResponse) -> some View {
        let stats = detail.group.memberStats
        let shape = RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous)
        return SwiftUI.Group {
            if membersHiddenForMe {
                HStack(spacing: 8) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                    Text("群成员信息已隐藏")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(OCTheme.card)
                .clipShape(shape)
            } else {
                NavigationLink {
                    MemberManageView(groupId: groupId, groupName: detail.group.name, canManage: isManager)
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "person.3.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(OCTheme.primary)
                            Text("成员情况")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(OCTheme.text)
                            Spacer(minLength: 0)
                            Text("群成员")
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.secondaryText)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(OCTheme.secondaryText.opacity(0.6))
                        }

                        if let stats, stats.hasAnyValue {
                            HStack(spacing: 8) {
                                if let active = stats.activeCount, active >= 0 {
                                    statPill(icon: "bolt.fill", text: "今日活跃 \(active) 人")
                                }
                                if let total = stats.totalCount, total > 0 {
                                    statPill(icon: "person.2.fill", text: "共 \(total) 人")
                                }
                            }
                            if let gender = stats.genderText {
                                statLine(icon: "person.2.circle", text: gender)
                            }
                            if let region = stats.regionText {
                                statLine(icon: "mappin.and.ellipse", text: region)
                            }
                        } else {
                            Text("暂无成员统计")
                                .font(.system(size: 12.5))
                                .foregroundColor(OCTheme.secondaryText)
                        }

                        Text("\(memberCount) 位成员")
                            .font(.system(size: 11.5))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OCTheme.card)
                    .clipShape(shape)
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func statPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
        }
        .foregroundColor(OCTheme.primaryDark)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(OCTheme.primary.opacity(0.1))
        .clipShape(Capsule())
    }

    private func statLine(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
    }

    // MARK: - 群二维码 / 邀请成员

    private var shareCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                NavigationLink {
                    GroupQrView(groupId: groupId)
                } label: {
                    OCMenuRow(
                        icon: "qrcode",
                        title: "群二维码",
                        subtitle: "扫码加入群聊，可保存群名片"
                    )
                }
                .buttonStyle(.plain)

                if !membersHiddenForMe {
                    OCRowDivider(leading: 14)

                    Button {
                        showInvite = true
                    } label: {
                        OCMenuRow(
                            icon: "person.badge.plus",
                            title: "邀请成员",
                            subtitle: "从好友中选择并发送邀请"
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 建群时间 / 简介 / 公告

    private func infoCard(_ detail: GroupDetailResponse) -> some View {
        let group = detail.group
        return OCSectionCard {
            VStack(spacing: 0) {
                infoRow(icon: "calendar", title: "建群时间", value: createdText(group.createdAt))

                OCRowDivider(leading: 14)
                NavigationLink {
                    GroupNoticeView(groupId: groupId, groupName: group.name, canManage: isManager)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "megaphone.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OCTheme.primary)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("群公告")
                                .font(.system(size: 14))
                                .foregroundColor(OCTheme.text)
                            Text(group.noticeText.isEmpty ? "暂无群公告" : group.noticeText)
                                .font(.system(size: 11.5))
                                .foregroundColor(OCTheme.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.6))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                OCRowDivider(leading: 14)
                NavigationLink {
                    GroupManageView(groupId: groupId, groupName: group.name)
                } label: {
                    OCMenuRow(
                        icon: "gearshape",
                        title: isManager ? "群管理" : "群设置",
                        subtitle: isManager ? "成员、群资料与群设置" : "聊天设置与退出群聊"
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func infoRow(icon: String, title: String, value: String, multiline: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 18)
                .padding(.top, 1)
            Text(title)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12.5))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.trailing)
                .lineLimit(multiline ? 4 : 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, multiline ? 13 : 0)
        .frame(minHeight: multiline ? nil : 48)
    }

    private func createdText(_ value: Int64?) -> String {
        guard let value, value > 0 else { return "—" }
        let date = Date(timeIntervalSince1970: TimeInterval(value) / 1000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // MARK: - 底部按钮

    private func bottomBar(_ detail: GroupDetailResponse) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
            HStack(spacing: 10) {
                bottomButton(title: "分享群聊", icon: "square.and.arrow.up", filled: false) {
                    showShare = true
                }
                if isManager {
                    NavigationLink {
                        GroupProfileEditView(groupId: groupId)
                    } label: {
                        bottomButtonLabel(title: "编辑资料", icon: "pencil", filled: false)
                    }
                    .buttonStyle(.plain)
                }
                bottomButton(
                    title: openingChat ? "正在打开…" : "发消息",
                    icon: "bubble.left.fill",
                    filled: true
                ) {
                    openChat()
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 9)
            .padding(.bottom, 8)
        }
        .background(OCTheme.inputBarFill)
    }

    private func bottomButton(
        title: String,
        icon: String,
        filled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            bottomButtonLabel(title: title, icon: icon, filled: filled)
        }
        .buttonStyle(OCPressButtonStyle())
        .disabled(openingChat)
    }

    private func bottomButtonLabel(title: String, icon: String, filled: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundColor(filled ? .white : OCTheme.text)
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .background(
            SwiftUI.Group {
                if filled {
                    OCTheme.gradient
                } else {
                    OCTheme.fieldBackground
                }
            }
        )
        .clipShape(Capsule())
    }

    // MARK: - 封禁

    private func bannedContent(_ group: Group) -> some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(OCTheme.danger)
                    Text("群聊已被封禁")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(OCTheme.danger)
                    Spacer(minLength: 0)
                }
                Text(group.banReasonText.isEmpty ? "违反平台规范" : group.banReasonText)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.dangerSoftFill)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            if isOwner {
                Button {
                    openSupport()
                } label: {
                    bannedButtonLabel(
                        title: supportOpening ? "连接客服中…" : "联系在线客服",
                        color: OCTheme.primary
                    )
                }
                .buttonStyle(.plain)
                .disabled(supportOpening)

                Button {
                    showDisbandConfirm = true
                } label: {
                    bannedButtonLabel(title: "解散群聊", color: OCTheme.danger)
                }
                .buttonStyle(.plain)
                .disabled(leaving)
            } else {
                Button {
                    showLeaveConfirm = true
                } label: {
                    bannedButtonLabel(title: "退出群聊", color: OCTheme.danger)
                }
                .buttonStyle(.plain)
                .disabled(leaving)
            }
        }
        .padding(.top, 4)
    }

    private func bannedButtonLabel(title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(color)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func openSupport() {
        guard !supportOpening else { return }
        supportOpening = true
        Task {
            defer { supportOpening = false }
            do {
                supportConversation = try await app.openSupportConversation()
                showSupportChat = true
            } catch {
                app.showToast((error as? ApiError)?.message ?? "客服会话创建失败，请稍后重试")
            }
        }
    }

    // MARK: - 操作

    private func copyGroupNumber(_ value: String) {
        let number = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty else { return }
        UIPasteboard.general.string = number
        app.showToast("群号已复制")
    }

    private func submitReport() {
        let reason = reportReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty, !reporting else { return }
        reporting = true
        Task {
            defer { reporting = false }
            do {
                try await APIClient.shared.reportGroup(groupId: groupId, reason: reason)
                app.showToast("举报已提交")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "举报失败，请稍后重试")
            }
        }
    }

    private func openChat() {
        if let found = groupConversation {
            openedConversation = found
            showChat = true
            return
        }
        guard !openingChat else { return }
        openingChat = true
        Task {
            await app.refreshConversations()
            if let found = app.conversations.first(where: { $0.isGroup && $0.groupId == groupId }) {
                openedConversation = found
                showChat = true
            } else {
                app.showToast("请从首页进入群聊")
            }
            openingChat = false
        }
    }

    private func leaveGroup() {
        guard !leaving else { return }
        leaving = true
        Task {
            defer { leaving = false }
            do {
                let _: EmptyResponse = try await APIClient.shared.post("/groups/\(groupId)/leave")
                if let conversation = groupConversation {
                    app.removeConversationLocally(conversation.id, notify: true)
                }
                app.showToast("已退出群聊")
                dismiss()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "退出失败")
            }
        }
    }

    private func disbandGroup() {
        guard !leaving else { return }
        leaving = true
        Task {
            defer { leaving = false }
            let conversationId = groupConversation?.id
            if await app.disbandGroup(groupId, conversationId: conversationId) {
                dismiss()
            }
        }
    }

    // MARK: - 数据

    private func load() async {
        if detail == nil {
            loading = true
        }
        errorText = nil
        do {
            detail = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
        } catch let error as ApiError {
            if detail == nil { errorText = error.message }
        } catch {
            if detail == nil { errorText = "网络异常，请稍后重试" }
        }
        loading = false
    }
}
