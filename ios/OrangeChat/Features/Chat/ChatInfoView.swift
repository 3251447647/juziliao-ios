import SwiftUI
import Foundation
import UIKit

private enum MemberGridEntry: Identifiable {
    case member(GroupMember)
    case invite
    case remove

    var id: String {
        switch self {
        case .member(let member): return "member-\(member.user.id)"
        case .invite: return "invite"
        case .remove: return "remove"
        }
    }
}

@MainActor
struct ChatInfoView: View {
    let conversation: Conversation

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var groupDetail: GroupDetailResponse?
    @State private var peerDetail: UserDetail?
    @State private var loading = true
    @State private var errorText: String?

    @State private var showInvite = false
    @State private var showLeaveConfirm = false
    @State private var showDisbandConfirm = false
    @State private var showDeleteChatConfirm = false
    @State private var showDeleteFriendConfirm = false

    @State private var editName = ""
    @State private var showNameAlert = false

    @State private var memberQuery = ""
    @State private var groupNicknameTarget: GroupMember?
    @State private var editGroupNickname = ""
    @State private var showGroupNicknameAlert = false
    @State private var savingGroupNickname = false

    @State private var editNotice = ""
    @State private var showNoticeEditor = false
    @State private var showNoticePreview = false

    @State private var editRemark = ""
    @State private var showRemarkAlert = false

    @State private var joinRequests: [GroupJoinRequest] = []
    /// 入群申请同意/拒绝进行中，防止连点重复提交。
    @State private var joinRequestBusy = false

    @State private var showShareGroup = false
    @State private var blockedUserIds: Set<Int> = []
    @State private var showBlockConfirm = false
    @State private var showUnblockConfirm = false
    @State private var blocking = false

    @State private var showShareFriend = false
    @State private var hideMembersBusy = false
    @State private var localMembersHidden: Bool?
    @State private var supportOpening = false
    @State private var supportConversation: Conversation?
    @State private var showSupportChat = false

    private var current: Conversation {
        app.conversations.first(where: { $0.id == conversation.id }) ?? conversation
    }

    private var groupId: Int? {
        current.groupId ?? conversation.groupId
    }

    private var groupConversation: Conversation {
        guard let groupId else { return current }
        return app.conversations.first(where: { $0.isGroup && $0.groupId == groupId }) ?? current
    }

    private var myGroupRole: String? {
        if let role = groupDetail?.myRole, !role.isEmpty { return role }
        return groupDetail?.members.first(where: { $0.user.id == app.me?.id })?.role
    }

    private var isOwner: Bool {
        myGroupRole == "owner"
            || groupDetail?.group.ownerId == app.me?.id
            || groupConversation.groupIsOwner
            || (groupConversation.groupOwnerId ?? 0) == (app.me?.id ?? -1)
    }

    private var isAdmin: Bool {
        if myGroupRole == "admin" { return true }
        return groupDetail?.members.first(where: { $0.user.id == app.me?.id })?.isAdminMember == true
    }

    private var isManager: Bool { isOwner || isAdmin }

    /// 群成员信息隐藏（服务端字段 + 本地开关即时值）。
    private var membersHidden: Bool {
        if let localMembersHidden { return localMembersHidden }
        if let detail = groupDetail { return detail.isMembersHidden }
        return groupConversation.isMembersHidden
    }

    /// 普通成员在隐藏成员时看不到成员列表。
    private var membersHiddenForMe: Bool { membersHidden && !isManager }

    private var groupBanned: Bool {
        (groupDetail?.group.isBanned ?? false) || groupConversation.isBanned
    }

    private var groupBanText: String {
        let reason = (groupDetail?.group.banReasonText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !reason.isEmpty { return reason }
        let fallback = groupConversation.banReasonText
        return fallback.isEmpty ? "违反平台规范" : fallback
    }

    private var groupOwnerVipExpired: Bool {
        groupDetail?.group.isOwnerVipExpired ?? groupConversation.isOwnerVipExpired
    }

    private var groupMemberLimitExceeded: Bool {
        groupDetail?.group.isMemberLimitExceeded ?? groupConversation.isMemberLimitExceeded
    }

    private var groupNeedsRenew: Bool {
        groupDetail?.group.needsOwnerRenew ?? groupConversation.needsOwnerRenew
    }

    private var showsLimitNotice: Bool {
        current.isGroup && !groupBanned && (groupOwnerVipExpired || groupMemberLimitExceeded || groupNeedsRenew)
    }

    private var limitNoticeText: String {
        let currentCount = groupDetail?.group.memberCount ?? current.memberCount ?? 0
        let limit = groupDetail?.group.effectiveMemberLimit ?? current.effectiveMemberLimit
        let progress = (limit ?? 0) > 0 ? "\(currentCount)/\(limit ?? 0)" : "\(currentCount)"
        let exceeded = groupMemberLimitExceeded || ((limit ?? 0) > 0 && currentCount > (limit ?? 0))
        if isManager {
            return "会员已到期，群人数 \(progress)\(exceeded ? " 超限" : "")，请续费"
        }
        return "群主会员已到期，人数已达上限"
    }

    private var peerId: Int? {
        current.peerId ?? conversation.peerId
    }

    private var peerVipLevel: Int {
        peerDetail?.user.effectiveVipLevel ?? current.effectivePeerVipLevel
    }

    private var peerIsPretty: Bool {
        peerDetail?.user.isPretty ?? current.peerIsPretty
    }

    private var peerOrangeNumber: String {
        (peerDetail?.user.orangeNumber ?? current.peerOrangeId ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        infoSheets
    }

    private var infoBase: some View {
        ScrollView {
            VStack(spacing: 14) {
                if current.isGroup && groupBanned {
                    groupContent
                } else if loading {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else if current.isGroup {
                    groupContent
                } else {
                    directContent
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 30)
        }
        .background(
            (current.isGroup ? OCTheme.dynamic(light: 0xF2F2F4, dark: 0x0F0F12) : OCTheme.background)
                .ignoresSafeArea()
        )
        .ocNavigationTitle(current.isGroup ? "聊天信息" : "聊天详情")
        .ocHidesTabBar()
        .onChange(of: editGroupNickname) { (value: String) in
            if value.count > 20 {
                editGroupNickname = String(value.prefix(20))
            }
        }
    }

    private var infoChrome: some View {
        infoBase
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if current.isGroup && !groupBanned {
                    Button {
                        showShareGroup = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(OCTheme.text)
                    }
                    .accessibilityLabel("分享群名片")
                }
            }
        }
        .navigationDestination(isPresented: $showSupportChat) {
            if let conversation = supportConversation {
                ChatScreen(conversation: conversation)
            }
        }
        .task {
            await load()
        }
        .onAppear {
            guard groupDetail != nil else { return }
            Task { await load() }
        }
        .refreshable {
            await load()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocJumpToChatMessage)) { (notification: Notification) in
            guard let id = notification.userInfo?["conversationId"] as? Int,
                  id == current.id else { return }
            // 搜索页先自行退场，这里再退回聊天页定位消息。
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                dismiss()
            }
        }
    }

    private var infoAlerts: some View {
        infoChrome
        .alert("修改群名称", isPresented: $showNameAlert) {
            TextField("群名称", text: $editName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                saveGroupName()
            }
        }
        .alert("修改群昵称", isPresented: $showGroupNicknameAlert) {
            TextField("群昵称（可清空）", text: $editGroupNickname)
            Button("取消", role: .cancel) {}
            Button("保存") {
                saveGroupNickname()
            }
        } message: {
            Text("最多 20 个字，留空则恢复显示用户昵称。")
        }
        .alert("设置备注", isPresented: $showRemarkAlert) {
            TextField("备注名", text: $editRemark)
            Button("取消", role: .cancel) {}
            Button("保存") {
                saveRemark()
            }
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
        .alert("删除聊天记录", isPresented: $showDeleteChatConfirm) {
            Button("删除", role: .destructive) {
                deleteChat()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(deleteChatMessage)
        }
        .alert("解除好友关系", isPresented: $showDeleteFriendConfirm) {
            Button("解除", role: .destructive) {
                deleteFriend()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("解除好友关系并清空本机聊天记录。重新添加好友后可重新拉取历史消息。")
        }
        .alert("加入黑名单", isPresented: $showBlockConfirm) {
            Button("加入黑名单", role: .destructive) {
                setBlocked(true)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("加入黑名单后将同时解除好友关系，对方无法再给你发消息。")
        }
        .alert("解除黑名单", isPresented: $showUnblockConfirm) {
            Button("解除", role: .destructive) {
                setBlocked(false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("解除后将不再拦截对方消息，好友关系不会自动恢复。")
        }
    }

    private var infoSheets: some View {
        infoAlerts
        .sheet(isPresented: $showNoticeEditor) {
            noticeEditor
        }
        .sheet(isPresented: $showNoticePreview) {
            noticePreviewSheet
        }
        .sheet(isPresented: $showInvite) {
            if let groupId {
                InviteMembersView(
                    groupId: groupId,
                    existingMemberIds: Set((groupDetail?.members ?? []).map { $0.user.id })
                ) { response in
                    groupDetail = GroupDetailResponse(
                        group: response.group,
                        members: response.members,
                        myRole: groupDetail?.myRole
                    )
                    syncConversation(response.group)
                    app.showToast("已邀请新成员")
                }
            }
        }
        .sheet(isPresented: $showShareGroup) {
            if let groupId {
                GroupShareView(groupId: groupId) { sent in
                    app.showToast("已分享给 \(sent) 位好友")
                }
            }
        }
        .sheet(isPresented: $showShareFriend) {
            if let peerId {
                FriendCardShareView(
                    userId: peerId,
                    userName: peerDetail?.user.displayName ?? current.title
                ) { sent in
                    app.showToast("已分享给 \(sent) 位好友")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupChanged)) { (notification: Notification) in
            guard current.isGroup else { return }
            if let group = notification.userInfo?["group"] as? Group, group.id == groupId {
                let previousHidden = membersHidden
                refreshGroupFromLocal(group)
                if membersHidden != previousHidden {
                    Task { await load() }
                }
            } else if let gid = notification.userInfo?["groupId"] as? Int, gid == groupId {
                Task { await load() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocConversationRemoved)) { (notification: Notification) in
            guard let id = notification.userInfo?["conversationId"] as? Int,
                  id == current.id else { return }
            dismiss()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupJoinRequestsChanged)) { (notification: Notification) in
            guard let gid = notification.userInfo?["groupId"] as? Int, gid == groupId else { return }
            Task { await loadJoinRequests(groupId: gid) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupMemberMuted)) { (notification: Notification) in
            guard let gid = notification.userInfo?["groupId"] as? Int,
                  gid == groupId,
                  let uid = notification.userInfo?["userId"] as? Int,
                  let mutedUntil = notification.userInfo?["mutedUntil"] as? Int64,
                  var detail = groupDetail,
                  let index = detail.members.firstIndex(where: { $0.user.id == uid }) else {
                return
            }
            detail.members[index].mutedUntil = mutedUntil
            groupDetail = detail
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupMemberUpdated)) { (notification: Notification) in
            guard let gid = notification.userInfo?["groupId"] as? Int,
                  gid == groupId,
                  let member = notification.userInfo?["member"] as? GroupMember,
                  var detail = groupDetail,
                  let index = detail.members.firstIndex(where: { $0.user.id == member.user.id }) else {
                return
            }
            detail.members[index] = member
            groupDetail = detail
        }
    }

    // MARK: - 群聊

    private var groupContent: some View {
        VStack(spacing: 12) {
            if groupBanned {
                bannedGroupContent
            } else if let detail = groupDetail {
                groupStatusCard(detail)
                groupHeader(detail)
                joinRequestsCard
                groupMembersCard(detail)
                groupChatSettingsCard
                groupSettingsCard(detail)
                groupActionButton
            }
        }
    }

    /// 群封禁后只保留封禁原因与退出/解散、联系客服两个出口。
    private var bannedGroupContent: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text("群聊已被封禁")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.danger)
                    Text(groupBanText)
                        .font(.system(size: 12.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.dangerSoftFill)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            if isOwner {
                Button {
                    openSupport()
                } label: {
                    Text(supportOpening ? "连接客服中…" : "联系在线客服")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(supportOpening)

                Button {
                    showDisbandConfirm = true
                } label: {
                    Text("解散群聊")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(OCTheme.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    showLeaveConfirm = true
                } label: {
                    Text("退出群聊")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(OCTheme.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 4)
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

    /// 封禁 / 群主会员到期提示，与群聊顶部保持一致。
    @ViewBuilder
    private func groupStatusCard(_ detail: GroupDetailResponse) -> some View {
        if groupBanned {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text("群聊已被封禁：\(groupBanText)")
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(3)
                Spacer(minLength: 0)
            }
            .foregroundColor(OCTheme.danger)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(OCTheme.dangerSoftFill)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else if showsLimitNotice {
            HStack(spacing: 8) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(hex: 0xB7791F))
                Text(limitNoticeText)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(Color(hex: 0x8A5A12))
                    .lineLimit(3)
                Spacer(minLength: 4)
                if isManager {
                    NavigationLink(destination: VipShopView()) {
                        Text("去续费")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(OCTheme.primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(OCTheme.dynamic(light: 0xFFF6E6, dark: 0x3A2D18))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func groupManageDestination(_ detail: GroupDetailResponse) -> some View {
        GroupManageView(groupId: detail.group.id, groupName: detail.group.name)
    }

    private func groupHeader(_ detail: GroupDetailResponse) -> some View {
        HStack(spacing: 14) {
            NavigationLink(destination: GroupProfileView(groupId: detail.group.id)) {
                HStack(spacing: 14) {
                    OCAvatar(
                        url: detail.group.avatar,
                        size: 82,
                        corner: 41,
                        name: detail.group.name,
                        isGroup: true,
                        pretty: hasGroupPretty
                    )

                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 5) {
                            Text(detail.group.name)
                                .font(.system(size: 21, weight: .bold))
                                .ocGroupNameStyle(pretty: hasGroupPretty)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                            if hasGroupPretty {
                                OCGroupPrettyBadge()
                            }
                        }

                        HStack(spacing: 6) {
                            Text("群号 \(detail.group.groupNumber)")
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundColor(OCTheme.secondaryText)
                                .lineLimit(1)

                            Text(detail.group.isSearchable ? "可被搜索" : "不可被搜索")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(OCTheme.secondaryText)
                                .padding(.horizontal, 6)
                                .frame(height: 19)
                                .background(OCTheme.fieldBackground)
                                .clipShape(Capsule())
                        }
                    }

                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            NavigationLink(destination: GroupQrView(groupId: detail.group.id)) {
                Image(systemName: "qrcode")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("群二维码")

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 10)
    }

    /// 待审入群申请。群主/管理员在聊天信息页直接处理，不必再进「群聊通知 → 进群申请」两层。
    /// 数据由 loadJoinRequests 拉取；没有待审申请时不占位。
    @ViewBuilder
    private var joinRequestsCard: some View {
        if let groupId, (isOwner || isAdmin), !joinRequests.isEmpty {
            OCSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "person.badge.plus")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(OCTheme.primary)
                        Text("入群申请")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                        Text("\(joinRequests.count) 条待处理")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(OCTheme.primary)
                        Spacer(minLength: 0)
                    }

                    ForEach(joinRequests) { request in
                        HStack(spacing: 10) {
                            OCAvatar(
                                url: request.applicantUser?.avatar,
                                size: 38,
                                name: request.applicantUser?.displayName ?? "",
                                vipLevel: request.applicantUser?.effectiveVipLevel ?? 0,
                                pretty: request.applicantUser?.isPretty ?? false
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(request.applicantUser?.displayName ?? "橘子用户")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                    .lineLimit(1)
                                Text((request.message?.isEmpty == false ? request.message : nil) ?? "申请加入群聊")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Button("拒绝") { handleJoinRequest(request, approve: false, groupId: groupId) }
                                .font(.system(size: 12.5))
                                .foregroundColor(OCTheme.secondaryText)
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(OCTheme.fieldBackground)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            Button("同意") { handleJoinRequest(request, approve: true, groupId: groupId) }
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background(OCTheme.gradient)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    private func handleJoinRequest(_ request: GroupJoinRequest, approve: Bool, groupId: Int) {
        guard !joinRequestBusy else { return }
        joinRequestBusy = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.handleGroupJoinRequest(
                    groupId: groupId,
                    requestId: request.id,
                    approve: approve
                )
                app.showToast(approve ? "已同意入群" : "已拒绝申请")
                // 就地移除，不等下一次刷新；随后再拉一次与服务器对齐。
                joinRequests.removeAll { $0.id == request.id }
                await loadJoinRequests(groupId: groupId)
                if approve { await load() }
            } catch {
                app.showToast((error as? ApiError)?.message ?? "操作失败")
            }
            joinRequestBusy = false
        }
    }

    private func groupMembersCard(_ detail: GroupDetailResponse) -> some View {
        VStack(spacing: 0) {
            NavigationLink(destination: MemberManageView(
                groupId: detail.group.id,
                groupName: detail.group.name,
                canManage: isManager
            )) {
                HStack(spacing: 6) {
                    Text("群成员")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer()
                    if membersHiddenForMe {
                        Text("已隐藏")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                    } else {
                        Text(groupMemberCountText)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(membersHiddenForMe)
            .padding(.horizontal, 16)
            .padding(.top, 15)
            .padding(.bottom, 12)

            if membersHiddenForMe {
                membersHiddenRow
            } else {
                memberSearchField
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)

                if membersHidden && detail.members.isEmpty {
                    membersHiddenRow
                } else {
                    if filteredGroupMembers(detail).isEmpty {
                        Text("没有找到匹配的成员")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5),
                        spacing: 12
                    ) {
                        ForEach(memberGridEntries(detail)) { entry in
                            memberGridItem(entry, detail: detail)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                }
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// 首屏最多 13 位成员，末尾永远跟邀请/移除两格。
    private func memberGridEntries(_ detail: GroupDetailResponse) -> [MemberGridEntry] {
        let members = filteredGroupMembers(detail).prefix(13).map { MemberGridEntry.member($0) }
        return Array(members) + [.invite, .remove]
    }

    @ViewBuilder
    private func memberGridItem(_ entry: MemberGridEntry, detail: GroupDetailResponse) -> some View {
        switch entry {
        case .member(let member):
            NavigationLink(destination: UserProfileView(userId: member.user.id, groupId: detail.group.id)) {
                compactMemberCell(member)
            }
            .buttonStyle(.plain)
            .contextMenu {
                if isOwner || isAdmin {
                    Button {
                        beginEditGroupNickname(member)
                    } label: {
                        Label("修改群昵称", systemImage: "pencil")
                    }
                }
            }
        case .invite:
            Button {
                showInvite = true
            } label: {
                memberActionTile(
                    icon: "plus",
                    title: "邀请",
                    tint: OCTheme.primary,
                    fill: OCTheme.primary.opacity(0.12)
                )
            }
            .buttonStyle(.plain)
        case .remove:
            if isManager {
                NavigationLink(destination: MemberManageView(
                    groupId: detail.group.id,
                    groupName: detail.group.name,
                    canManage: true
                )) {
                    memberActionTile(
                        icon: "minus",
                        title: "移除",
                        tint: OCTheme.danger,
                        fill: OCTheme.danger.opacity(0.1)
                    )
                }
                .buttonStyle(.plain)
            } else {
                memberActionTile(
                    icon: "minus",
                    title: "移除",
                    tint: OCTheme.secondaryText.opacity(0.6),
                    fill: OCTheme.fieldBackground,
                    enabled: false
                )
            }
        }
    }

    private func memberActionTile(
        icon: String,
        title: String,
        tint: Color,
        fill: Color,
        enabled: Bool = true
    ) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(fill)
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(tint)
            }
            Text(title)
                .font(.system(size: 10.5))
                .foregroundColor(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Color.clear
                .frame(height: 16)
        }
        .frame(maxWidth: .infinity)
        .opacity(enabled ? 1 : 0.7)
        .allowsHitTesting(enabled)
    }

    private var membersHiddenRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            Text("群成员信息已隐藏")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private var memberSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            TextField("搜索昵称 / 群昵称 / 橘子号", text: $memberQuery)
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
            if !memberQuery.isEmpty {
                Button {
                    memberQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func memberRoleRank(_ member: GroupMember) -> Int {
        if member.isOwnerMember { return 0 }
        if member.isAdminMember { return 1 }
        return 2
    }

    private func orderedGroupMembers(_ detail: GroupDetailResponse) -> [GroupMember] {
        detail.members
            .enumerated()
            .sorted { lhs, rhs in
                let left = memberRoleRank(lhs.element)
                let right = memberRoleRank(rhs.element)
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }
            .map { $0.element }
    }

    private func filteredGroupMembers(_ detail: GroupDetailResponse) -> [GroupMember] {
        let ordered = orderedGroupMembers(detail)
        let keyword = memberQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return ordered }
        return ordered.filter { member in
            member.displayName.localizedCaseInsensitiveContains(keyword)
                || member.user.displayName.localizedCaseInsensitiveContains(keyword)
                || (member.groupNickname ?? "").localizedCaseInsensitiveContains(keyword)
                || member.user.orangeNumber.localizedCaseInsensitiveContains(keyword)
        }
    }

    private func beginEditGroupNickname(_ member: GroupMember) {
        groupNicknameTarget = member
        editGroupNickname = member.groupNickname ?? ""
        showGroupNicknameAlert = true
    }

    private func saveGroupNickname() {
        guard let groupId, let target = groupNicknameTarget, !savingGroupNickname else { return }
        let value = String(editGroupNickname.prefix(20))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        savingGroupNickname = true
        Task {
            do {
                let response = try await APIClient.shared.updateGroupNickname(
                    groupId: groupId,
                    userId: target.user.id,
                    groupNickname: value
                )
                if var detail = groupDetail,
                   let index = detail.members.firstIndex(where: { $0.user.id == target.user.id }) {
                    detail.members[index] = response.member
                    groupDetail = detail
                }
                showGroupNicknameAlert = false
                app.showToast(value.isEmpty ? "已清除群昵称" : "群昵称已更新")
                await load()
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["groupId": groupId]
                )
            } catch {
                app.showToast((error as? ApiError)?.message ?? "修改群昵称失败")
            }
            savingGroupNickname = false
        }
    }

    private func groupSettingsCard(_ detail: GroupDetailResponse) -> some View {
        OCSectionCard {
            groupNameRow(detail)

            OCRowDivider(leading: 16)

            groupNoticeRow(detail)

            OCRowDivider(leading: 16)

            NavigationLink(destination: groupManageDestination(detail)) {
                settingsRow(
                    title: "群管理",
                    value: isOwner || isAdmin
                        ? "加群设置、成员管理"
                        : (membersHidden ? "群设置" : "查看群成员")
                )
            }
            .buttonStyle(.plain)

            if isManager {
                OCRowDivider(leading: 16)

                groupToggleRow(
                    title: "成员信息可见",
                    isOn: !membersHidden,
                    disabled: hideMembersBusy
                ) {
                    setHideMembers(!membersHidden)
                }

                if isOwner || isAdmin {
                    OCRowDivider(leading: 16)

                    groupToggleRow(
                        title: "全员禁言",
                        isOn: detail.group.allMuted ?? false
                    ) {
                        setAllMuted(!(detail.group.allMuted ?? false))
                    }
                }
            }
        }
    }

    private var groupChatSettingsCard: some View {
        OCSectionCard {
            HStack(spacing: 6) {
                Text("聊天设置")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 15)
            .padding(.bottom, 10)

            OCRowDivider(leading: 16)

            groupToggleRow(title: "置顶聊天", isOn: groupConversation.isPinned) {
                Task { await app.togglePinned(groupConversation) }
            }

            OCRowDivider(leading: 16)

            groupToggleRow(title: "消息免打扰", isOn: groupConversation.isMuted) {
                Task { await app.toggleMuted(groupConversation) }
            }

            OCRowDivider(leading: 16)

            NavigationLink(
                destination: ChatSearchView(
                    conversationId: current.id,
                    groupId: current.groupId,
                    title: current.title
                )
            ) {
                settingsRow(title: "查找聊天记录", value: "仅搜索本群聊天内容")
            }
            .buttonStyle(.plain)

            OCRowDivider(leading: 16)

            Button {
                showDeleteChatConfirm = true
            } label: {
                settingsRow(title: "删除聊天记录", value: "", destructive: true)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func groupNameRow(_ detail: GroupDetailResponse) -> some View {
        if isOwner {
            Button {
                editName = detail.group.name
                showNameAlert = true
            } label: {
                settingsRow(title: "群名称", value: detail.group.name)
            }
            .buttonStyle(.plain)
        } else {
            settingsRow(title: "群名称", value: detail.group.name, showsChevron: false)
        }
    }

    @ViewBuilder
    private func groupNoticeRow(_ detail: GroupDetailResponse) -> some View {
        let editable = isOwner || isAdmin
        Button {
            if editable {
                editNotice = detail.group.notice ?? ""
                showNoticeEditor = true
            } else {
                showNoticePreview = true
            }
        } label: {
            settingsRow(title: "群公告", value: noticeText)
        }
        .buttonStyle(.plain)
    }

    private func settingsRow(
        title: String,
        value: String,
        destructive: Bool = false,
        showsChevron: Bool = true
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 15.5))
                .foregroundColor(destructive ? OCTheme.danger : OCTheme.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            if !value.isEmpty {
                Text(value)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.55))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 55)
        .contentShape(Rectangle())
    }

    private func groupToggleRow(
        title: String,
        isOn: Bool,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 15.5))
                .foregroundColor(OCTheme.text)
            Spacer()
            Toggle(
                "",
                isOn: Binding(
                    get: { isOn },
                    set: { _ in action() }
                )
            )
            .labelsHidden()
            .tint(OCTheme.primary)
            .disabled(disabled)
        }
        .padding(.horizontal, 16)
        .frame(height: 55)
    }

    private func compactMemberCell(_ member: GroupMember) -> some View {
        VStack(spacing: 4) {
            OCAvatar(
                url: member.user.avatar,
                size: 44,
                name: member.displayName,
                vipLevel: member.user.effectiveVipLevel,
                pretty: member.user.isPretty
            )
            .overlay(alignment: .topTrailing) {
                if member.isOwnerMember {
                    memberRoleBadge(icon: "crown.fill", color: OCTheme.primary)
                        .offset(x: 2, y: -2)
                } else if member.isAdminMember {
                    memberRoleBadge(icon: "shield.fill", color: Color(hex: 0x4C9AFF))
                        .offset(x: 2, y: -2)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if member.isMuted {
                    Image(systemName: "mic.slash.fill")
                        .font(.system(size: 6.5, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 14, height: 14)
                        .background(OCTheme.danger)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(OCTheme.card, lineWidth: 1.2))
                        .offset(x: -2, y: 2)
                }
            }
            .frame(width: 52, height: 52)

            Text(member.displayName)
                .font(.system(size: 10.5))
                .ocNameStyle(
                    vipLevel: member.user.effectiveVipLevel,
                    pretty: member.user.isPretty,
                    fallback: OCTheme.secondaryText
                )
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)

            SwiftUI.Group {
                if member.user.effectiveVipLevel > 0 || member.user.isPretty {
                    OCMemberBadges(
                        vipLevel: member.user.effectiveVipLevel,
                        pretty: member.user.isPretty,
                        height: 16
                    )
                } else {
                    Color.clear
                }
            }
            .frame(height: 16, alignment: .center)
        }
        .frame(maxWidth: .infinity)
    }

    private func memberRoleBadge(icon: String, color: Color) -> some View {
        Image(systemName: icon)
            .font(.system(size: 6.5, weight: .bold))
            .foregroundColor(.white)
            .frame(width: 12, height: 12)
            .background(color)
            .clipShape(Circle())
            .overlay(Circle().stroke(OCTheme.card, lineWidth: 1))
    }

    private var groupActionButton: some View {
        Button {
            if isOwner {
                showDisbandConfirm = true
            } else {
                showLeaveConfirm = true
            }
        } label: {
            Text(isOwner ? "解散群聊" : "退出群聊")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(OCTheme.danger)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private func deleteChat() {
        let conversationId = current.id
        Task {
            if await app.deleteConversation(conversationId) {
                NotificationCenter.default.post(
                    name: .ocConversationRemoved,
                    object: nil,
                    userInfo: ["conversationId": conversationId]
                )
                dismiss()
            }
        }
    }

    /// 拉黑/解除拉黑后返回会话列表：先退出聊天信息页，再让聊天页自行 pop。
    private func returnToList() {
        let conversationId = current.id
        dismiss()
        NotificationCenter.default.post(
            name: .ocConversationRemoved,
            object: nil,
            userInfo: ["conversationId": conversationId]
        )
    }

    private func setBlocked(_ blocked: Bool) {
        guard let peerId, !blocking else { return }
        blocking = true
        Task {
            do {
                if blocked {
                    let _: EmptyResponse = try await APIClient.shared.blockUser(userId: peerId)
                    blockedUserIds.insert(peerId)
                    await app.refreshFriends()
                    await app.refreshConversations()
                    app.showToast("已加入黑名单")
                } else {
                    let _: EmptyResponse = try await APIClient.shared.unblockUser(userId: peerId)
                    blockedUserIds.remove(peerId)
                    app.showToast("已解除黑名单")
                }
                returnToList()
            } catch {
                app.showToast((error as? ApiError)?.message ?? (blocked ? "加入黑名单失败" : "解除黑名单失败"))
            }
            blocking = false
        }
    }

    private func loadBlockedState() async {
        guard !current.isGroup else { return }
        do {
            let response = try await APIClient.shared.fetchBlockedUsers()
            blockedUserIds = Set(response.users.map { $0.id })
        } catch {
            // 黑名单状态加载失败不阻塞页面，保持默认未拉黑。
        }
    }

    private func disbandGroup() {
        guard let groupId else { return }
        let conversationId = current.id
        Task {
            if await app.disbandGroup(groupId, conversationId: conversationId) {
                NotificationCenter.default.post(
                    name: .ocConversationRemoved,
                    object: nil,
                    userInfo: ["conversationId": conversationId]
                )
                dismiss()
            }
        }
    }

    private var hasGroupPretty: Bool {
        if let group = groupDetail?.group { return group.hasPrettyId }
        return current.groupIsPretty
    }

    private var groupMemberCountText: String {
        let count = groupDetail?.group.memberCount
            ?? current.memberCount
            ?? groupDetail?.members.count
            ?? 0
        let limit = groupDetail?.group.effectiveMemberLimit ?? groupDetail?.group.memberLimit
        guard let limit, limit > 0 else {
            return "\(count) 人"
        }
        return "\(count)/\(limit) 人"
    }

    private var noticeText: String {
        let notice = groupDetail?.group.notice?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return notice.isEmpty ? "未设置" : notice
    }

    // MARK: - 单聊

    private var directContent: some View {
        VStack(spacing: 14) {
            OCSectionCard {
                VStack(spacing: 12) {
                    OCAvatar(
                        url: peerDetail?.user.avatar ?? current.avatar,
                        size: 76,
                        name: peerDetail?.user.displayName ?? current.title,
                        vipLevel: peerVipLevel,
                        pretty: peerIsPretty
                    )
                    HStack(spacing: 5) {
                        OCUserNameLine(
                            name: peerDetail?.user.displayName ?? current.title,
                            vipLevel: peerVipLevel,
                            pretty: peerIsPretty,
                            prettyNumber: peerOrangeNumber,
                            font: .system(size: 19, weight: .semibold),
                            badgeHeight: 15,
                            animatedBadges: false
                        )
                    }
                    if let user = peerDetail?.user {
                        HStack(spacing: 5) {
                            Text("橘子号 \(user.orangeNumber)")
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.secondaryText)
                            Button {
                                copyOrangeNumber(user.orangeNumber)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
            }

            OCSectionCard {
                Button {
                    if let peerId {
                        editRemark = app.friendRemark(for: peerId) ?? ""
                        showRemarkAlert = true
                    }
                } label: {
                    HStack {
                        Text("备注")
                            .font(.system(size: 15))
                            .foregroundColor(OCTheme.text)
                        Spacer()
                        Text(remarkText)
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.6))
                    }
                    .padding(16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let peerId {
                    OCRowDivider(leading: 16)
                    NavigationLink(destination: UserProfileView(userId: peerId)) {
                        HStack {
                            Text("查看资料")
                                .font(.system(size: 15))
                                .foregroundColor(OCTheme.text)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.secondaryText.opacity(0.6))
                        }
                        .padding(16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            directSettingsCard

            Button {
                showDeleteFriendConfirm = true
            } label: {
                Text("解除好友")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(OCTheme.danger)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
    }

    private var directSettingsCard: some View {
        OCSectionCard {
            groupToggleRow(title: "置顶", isOn: current.isPinned) {
                Task { await app.togglePinned(current) }
            }

            OCRowDivider(leading: 16)

            groupToggleRow(title: "免打扰", isOn: current.isMuted) {
                Task { await app.toggleMuted(current) }
            }

            OCRowDivider(leading: 16)

            NavigationLink(
                destination: ChatSearchView(
                    conversationId: current.id,
                    groupId: nil,
                    title: current.title
                )
            ) {
                settingsRow(title: "搜索聊天记录", value: "按关键词查找")
            }
            .buttonStyle(.plain)

            OCRowDivider(leading: 16)

            Button {
                showShareFriend = true
            } label: {
                settingsRow(title: "分享好友名片", value: "选择好友发送 TA 的名片")
            }
            .buttonStyle(.plain)

            OCRowDivider(leading: 16)

            Button {
                if isPeerBlocked {
                    showUnblockConfirm = true
                } else {
                    showBlockConfirm = true
                }
            } label: {
                settingsRow(
                    title: isPeerBlocked ? "解除黑名单" : "加入黑名单",
                    value: isPeerBlocked ? "不再拦截对方消息" : "同时解除好友关系",
                    destructive: !isPeerBlocked
                )
            }
            .buttonStyle(.plain)

            OCRowDivider(leading: 16)

            Button {
                showDeleteChatConfirm = true
            } label: {
                settingsRow(title: "删除聊天记录", value: "", destructive: true)
            }
            .buttonStyle(.plain)
        }
    }

    private var isPeerBlocked: Bool {
        guard let peerId else { return false }
        return blockedUserIds.contains(peerId)
    }

    private var deleteChatMessage: String {
        current.isGroup
            ? "删除后聊天记录将从会话列表移除，不会退出群聊。"
            : "删除后聊天记录将从会话列表移除，对方不受影响。"
    }

    private func copyOrangeNumber(_ value: String) {
        let number = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty else { return }
        UIPasteboard.general.string = number
        app.showToast("橘子号已复制")
    }

    private var remarkText: String {
        guard let peerId else { return "未设置" }
        let remark = (app.friendRemark(for: peerId) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return remark.isEmpty ? "未设置" : remark
    }

    // MARK: - 数据

    private func load() async {
        if groupDetail == nil && peerDetail == nil {
            loading = true
        }
        errorText = nil
        if current.isGroup {
            guard let groupId else {
                errorText = "群聊不存在"
                loading = false
                return
            }
            do {
                let detail: GroupDetailResponse = try await APIClient.shared.get("/groups/\(groupId)")
                groupDetail = detail
                localMembersHidden = detail.isMembersHidden
                syncConversation(detail.group)
                if isOwner || isAdmin {
                    await loadJoinRequests(groupId: groupId)
                } else {
                    joinRequests = []
                }
            } catch let error as ApiError {
                if error.code == "GROUP_MEMBERS_HIDDEN" {
                    localMembersHidden = true
                    app.showToast(error.message)
                } else if groupDetail == nil {
                    errorText = error.message
                }
            } catch {
                if groupDetail == nil { errorText = "网络异常，请稍后重试" }
            }
        } else {
            guard let peerId else {
                errorText = "用户不存在"
                loading = false
                return
            }
            do {
                let detail: UserDetail = try await APIClient.shared.get("/users/\(peerId)")
                peerDetail = detail
                await loadBlockedState()
            } catch let error as ApiError {
                if peerDetail == nil { errorText = error.message }
            } catch {
                if peerDetail == nil { errorText = "网络异常，请稍后重试" }
            }
        }
        loading = false
    }

    private func loadJoinRequests(groupId: Int) async {
        do {
            let response: GroupJoinRequestsResponse = try await APIClient.shared.fetchGroupJoinRequests(groupId: groupId)
            joinRequests = response.requests.filter { $0.isPending }
        } catch {
            joinRequests = []
        }
    }

    private func saveGroupName() {
        guard let groupId else { return }
        let name = editName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            app.showToast("群名称不能为空")
            return
        }
        Task {
            do {
                let response: GroupResponse = try await APIClient.shared.patch(
                    "/groups/\(groupId)",
                    body: ["name": name]
                )
                if var detail = groupDetail {
                    detail.group = response.group
                    groupDetail = detail
                }
                syncConversation(response.group)
                showNameAlert = false
            } catch {
                app.showToast((error as? ApiError)?.message ?? "修改失败")
            }
        }
    }

    private var noticeEditor: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TextEditor(text: $editNotice)
                    .font(.system(size: 15))
                    .padding(12)
                    .scrollContentBackground(.hidden)
                    .background(OCTheme.background)
                Spacer(minLength: 0)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("群公告")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        showNoticeEditor = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveNotice()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var noticePreviewSheet: some View {
        NavigationStack {
            ScrollView {
                Text(noticeText)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(16)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("群公告")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") {
                        showNoticePreview = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func saveNotice() {
        guard let groupId else { return }
        let notice = editNotice.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let response: GroupResponse = try await APIClient.shared.patch(
                    "/groups/\(groupId)",
                    body: ["notice": notice]
                )
                if var detail = groupDetail {
                    detail.group = response.group
                    groupDetail = detail
                }
                syncConversation(response.group)
                showNoticeEditor = false
                app.showToast("群公告已更新")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "修改失败")
            }
        }
    }

    private func saveRemark() {
        guard let peerId else { return }
        let remark = editRemark.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                try await app.updateRemark(userId: peerId, remark: remark)
                showRemarkAlert = false
                app.showToast("备注已保存")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "保存失败")
            }
        }
    }

    private func leaveGroup() {
        guard let groupId else { return }
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post("/groups/\(groupId)/leave")
                app.removeConversationLocally(conversation.id, notify: true)
                dismiss()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "退出失败")
            }
        }
    }

    private func deleteFriend() {
        guard let peerId else { return }
        Task {
            do {
                let conversationId = try await app.deleteFriend(userId: peerId)
                if let conversationId, conversationId > 0 {
                    NotificationCenter.default.post(
                        name: .ocConversationRemoved,
                        object: nil,
                        userInfo: ["conversationId": conversationId]
                    )
                }
                app.showToast("已解除好友并清空本机聊天记录")
                dismiss()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "解除好友失败")
            }
        }
    }

    private func syncConversation(_ group: Group) {
        guard var conversation = app.conversations.first(where: { $0.id == conversation.id }) else { return }
        conversation.title = group.name
        conversation.avatar = group.avatar
        conversation.memberCount = group.memberCount
        conversation.groupVipLevel = group.vipLevel
        conversation.groupVipExpireAt = group.vipExpireAt
        conversation.groupPretty = group.hasPrettyId
        conversation.groupHasPretty = group.hasPrettyId
        conversation.groupPrettyId = group.prettyNumber
        conversation.allMuted = group.allMuted
        conversation.groupNo = group.groupNo
        conversation.membersHidden = group.membersHidden
        conversation.ownerVipExpired = group.ownerVipExpired
        conversation.ownerVipLevel = group.ownerVipLevel
        conversation.effectiveMemberLimit = group.effectiveMemberLimit
        conversation.memberLimitExceeded = group.memberLimitExceeded
        conversation.ownerRenewRequired = group.ownerRenewRequired
        conversation.banned = group.banned
        conversation.banReason = group.banReason
        app.upsertConversation(conversation)
    }

    private func setAllMuted(_ value: Bool) {
        guard let groupId else { return }
        Task {
            do {
                let response = try await APIClient.shared.updateGroup(
                    groupId: groupId,
                    allMuted: value
                )
                if var detail = groupDetail {
                    detail.group = response.group
                    groupDetail = detail
                }
                syncConversation(response.group)
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["group": response.group]
                )
                app.showToast(value ? "已开启全员禁言" : "已关闭全员禁言")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "设置失败")
            }
        }
    }

    /// 群主/管理员设置「成员信息可见」：PATCH hideMembers。
    private func setHideMembers(_ hide: Bool) {
        guard let groupId, isManager, !hideMembersBusy else { return }
        hideMembersBusy = true
        Task {
            do {
                let response = try await APIClient.shared.updateGroup(
                    groupId: groupId,
                    hideMembers: hide
                )
                localMembersHidden = hide
                if var detail = groupDetail {
                    detail.group = response.group
                    detail.membersHidden = hide
                    groupDetail = detail
                }
                syncConversation(response.group)
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["group": response.group]
                )
                app.showToast(hide ? "已隐藏群成员信息" : "群成员信息已可见")
                if !hide {
                    await load()
                }
            } catch {
                app.showErrorToast(error, fallback: "设置失败")
            }
            hideMembersBusy = false
        }
    }

    private func refreshGroupFromLocal(_ group: Group) {
        guard var detail = groupDetail else {
            Task { await load() }
            return
        }
        detail.group = group
        if let hidden = group.membersHidden {
            localMembersHidden = hidden
            detail.membersHidden = hidden
        }
        groupDetail = detail
        syncConversation(group)
        if let count = group.memberCount, count != detail.members.count {
            // 成员进出后重新拉取，保证九宫格准确
            Task { await load() }
        }
    }
}

/// 转让群主：搜索昵称/群昵称/橘子号选人，回调后由父视图二次确认。
@MainActor
private struct TransferOwnerSheet: View {
    let groupName: String
    let members: [GroupMember]
    let onSelect: (GroupMember) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filteredMembers: [GroupMember] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return members }
        return members.filter { member in
            let groupNickname = (member.groupNickname ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return member.displayName.localizedCaseInsensitiveContains(keyword)
                || member.user.displayName.localizedCaseInsensitiveContains(keyword)
                || groupNickname.localizedCaseInsensitiveContains(keyword)
                || member.user.orangeNumber.localizedCaseInsensitiveContains(keyword)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                    TextField("搜索昵称 / 群昵称 / 橘子号", text: $query)
                        .font(.system(size: 14))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                if filteredMembers.isEmpty {
                    OCEmptyState(
                        icon: "person.crop.circle.badge.questionmark",
                        title: "没有匹配的成员",
                        subtitle: "换个昵称、群昵称或橘子号试试"
                    )
                    .padding(.top, 40)
                    Spacer(minLength: 0)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(filteredMembers) { member in
                                Button {
                                    onSelect(member)
                                } label: {
                                    HStack(spacing: 12) {
                                        OCAvatar(
                                            url: member.user.avatar,
                                            size: 42,
                                            corner: 11,
                                            name: member.displayName
                                        )
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(member.displayName)
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundColor(OCTheme.text)
                                                .lineLimit(1)
                                            if member.hasGroupNickname {
                                                Text("昵称：\(member.user.displayName)")
                                                    .font(.system(size: 11))
                                                    .foregroundColor(OCTheme.secondaryText)
                                                    .lineLimit(1)
                                            } else if !member.user.orangeNumber.isEmpty {
                                                Text("橘子号 \(member.user.orangeNumber)")
                                                    .font(.system(size: 11))
                                                    .foregroundColor(OCTheme.secondaryText)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12))
                                            .foregroundColor(OCTheme.secondaryText.opacity(0.55))
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if member.id != filteredMembers.last?.id {
                                    OCRowDivider(leading: 70)
                                }
                            }
                        }
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                        .padding(.horizontal, 16)
                        .padding(.bottom, 30)
                    }
                }
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("转让群主", subtitle: groupName.isEmpty ? nil : groupName)
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

@MainActor
struct InviteMembersView: View {
    let groupId: Int
    let existingMemberIds: Set<Int>
    let onDone: (GroupMembersResponse) -> Void

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIds: Set<Int> = []
    @State private var submitting = false
    @State private var errorText: String?

    private var candidates: [Friend] {
        app.friends.filter { !existingMemberIds.contains($0.user.id) }
    }

    var body: some View {
        NavigationStack {
            SwiftUI.Group {
                if candidates.isEmpty {
                    OCEmptyState(
                        icon: "person.badge.plus",
                        title: "暂无可邀请的好友",
                        subtitle: "先添加好友，再邀请进群"
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(candidates) { friend in
                                Button {
                                    toggle(friend.user.id)
                                } label: {
                                    HStack(spacing: 12) {
                                        OCAvatar(url: friend.user.avatar, size: 42, name: friend.displayName)
                                        Text(friend.displayName)
                                            .font(.system(size: 15))
                                            .foregroundColor(OCTheme.text)
                                        Spacer()
                                        Image(systemName: selectedIds.contains(friend.user.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 21))
                                            .foregroundColor(selectedIds.contains(friend.user.id) ? OCTheme.primary : OCTheme.separator)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                OCRowDivider(leading: 70)
                            }
                        }
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                        .padding(16)
                    }
                }
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("邀请成员")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(submitting ? "邀请中…" : "邀请") {
                        submit()
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedIds.isEmpty || submitting)
                }
            }
            .overlay(alignment: .bottom) {
                if let errorText {
                    OCToastBanner(text: errorText)
                        .padding(.bottom, 24)
                }
            }
            .task {
                await app.refreshFriends()
            }
        }
    }

    private func toggle(_ id: Int) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    private func submit() {
        guard !selectedIds.isEmpty, !submitting else { return }
        submitting = true
        errorText = nil
        Task {
            do {
                let response: GroupMembersResponse = try await APIClient.shared.post(
                    "/groups/\(groupId)/members",
                    body: ["userIds": Array(selectedIds)]
                )
                await app.refreshConversations()
                onDone(response)
                dismiss()
            } catch {
                errorText = (error as? ApiError)?.message ?? "邀请失败"
            }
            submitting = false
        }
    }
}
