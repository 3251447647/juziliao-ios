import SwiftUI
import UIKit

/// 群资料：头像 / 群名 / 群号 / 简介 / 成员预览 / 公告与二维码入口。
struct GroupProfileView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?

    private var meId: Int { app.me?.id ?? 0 }
    private var group: Group { detail?.group ?? Group() }
    private var members: [GroupMember] { detail?.memberList ?? [] }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var membersHidden: Bool {
        (detail?.membersHidden ?? false) && !isManager
    }

    private var conversation: Conversation? {
        app.conversations.first { $0.isGroup && $0.groupId == groupId }
    }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("群资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupLeft)) { note in
                guard GroupEvents.groupId(from: note) == groupId else { return }
                dismiss()
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView(text: "正在加载群资料…")
        } else if let detail {
            profileScroll(detail)
        } else {
            OCErrorView(message: errorText ?? "群资料加载失败") {
                Task { await load(force: true) }
            }
        }
    }

    private func profileScroll(_ detail: GroupDetailResponse) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard
                if group.isBanned {
                    bannedBanner
                }
                chatButton
                membersCard
                entryCard
                manageCard
            }
            .padding(16)
        }
    }

    private var headerCard: some View {
        VStack(spacing: 12) {
            OCAvatar(
                url: group.avatar,
                size: 88,
                corner: 26,
                name: group.displayName,
                isGroup: true
            )
            HStack(spacing: 6) {
                Text(group.displayName)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if group.hasPretty {
                    OCTag(text: "靓号", colors: [OCTheme.groupPretty, OCTheme.groupPretty])
                }
            }
            HStack(spacing: 10) {
                Text("群号 \(group.groupNo ?? "")")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                Text("·")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.tertiaryText)
                Text(GroupText.memberCount(group.memberCount ?? members.count))
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if !descriptionText.isEmpty {
                Text(descriptionText)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
            }
            Button(action: copyGroupNo) {
                Text("复制群号")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .ocCardStyle()
    }

    private var descriptionText: String {
        (group.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var bannedBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
            Text("群聊已被封禁" + (group.banReasonText.isEmpty ? "" : "：\(group.banReasonText)"))
                .font(.system(size: 12))
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundColor(OCTheme.danger)
        .padding(12)
        .background(OCTheme.dangerSoftFill)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var chatButton: some View {
        if let conversation {
            NavigationLink {
                ConversationEntryView(conversation: conversation)
            } label: {
                Text("进入群聊")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        } else {
            Button {
                Task { await app.refreshConversations() }
            } label: {
                Text("同步会话后进入群聊")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var membersCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("群成员")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text("\(group.memberCount ?? members.count)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 8)
                if !membersHidden {
                    NavigationLink {
                        MemberManageView(groupId: groupId)
                    } label: {
                        HStack(spacing: 2) {
                            Text("查看全部")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            if membersHidden {
                OCHintText(text: "该群已隐藏成员信息，仅群主和管理员可查看")
            } else if members.isEmpty {
                OCHintText(text: "暂无成员信息")
            } else {
                memberStrip
            }
        }
        .padding(.bottom, 14)
        .ocCardStyle()
    }

    private var memberStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(Array(members.prefix(10))) { member in
                    NavigationLink {
                        GroupMemberSettingsView(groupId: groupId, userId: member.user.id)
                    } label: {
                        memberTile(member)
                    }
                    .buttonStyle(.plain)
                }
                NavigationLink {
                    InviteMembersView(groupId: groupId)
                } label: {
                    VStack(spacing: 5) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(OCTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                .frame(width: 44, height: 44)
                            Image(systemName: "plus")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        Text("邀请")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .frame(width: 52)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
    }

    private func memberTile(_ member: GroupMember) -> some View {
        VStack(spacing: 5) {
            OCAvatar(
                url: member.user.avatar,
                size: 44,
                name: member.displayName,
                vipLevel: member.user.effectiveVipLevel,
                pretty: member.user.isPretty
            )
            Text(member.displayName)
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
                .frame(width: 52)
        }
    }

    private var entryCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                NavigationLink {
                    GroupNoticeView(groupId: groupId)
                } label: {
                    OCSettingRow(
                        icon: "megaphone.fill",
                        title: "群公告",
                        subtitle: GroupText.noticeSummary(
                            group.notice,
                            imageCount: group.noticeImages?.count ?? 0
                        ),
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                OCDivider()
                NavigationLink {
                    GroupQrView(groupId: groupId)
                } label: {
                    OCSettingRow(
                        icon: "qrcode",
                        title: "群二维码",
                        subtitle: "扫码申请加入群聊",
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                OCDivider()
                NavigationLink {
                    InviteMembersView(groupId: groupId)
                } label: {
                    OCSettingRow(
                        icon: "person.badge.plus",
                        title: "邀请好友入群",
                        subtitle: "只能邀请自己的好友",
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 4)
        }
    }

    private var manageCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                NavigationLink {
                    GroupManageView(groupId: groupId)
                } label: {
                    OCSettingRow(
                        icon: isManager ? "gearshape.fill" : "info.circle.fill",
                        title: isManager ? "群管理" : "群设置",
                        subtitle: isManager
                            ? "成员、入群申请、禁言、黑名单与群设置"
                            : "群成员、群公告、二维码与退出群聊",
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                if isOwner {
                    OCDivider()
                    NavigationLink {
                        GroupEditView(groupId: groupId)
                    } label: {
                        OCSettingRow(
                            icon: "pencil",
                            title: "编辑群资料",
                            subtitle: "群头像、名称、简介与搜索开关",
                            showsChevron: true
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func copyGroupNo() {
        let number = (group.groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty else {
            app.showToast("暂无群号")
            return
        }
        UIPasteboard.general.string = number
        app.showToast("群号 \(number) 已复制")
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            let value = try await GroupService.detail(groupId)
            detail = value
            errorText = nil
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }
}
