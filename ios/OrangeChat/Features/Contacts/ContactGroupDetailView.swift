import SwiftUI
import Foundation

extension Notification.Name {
    /// 分组增删改或成员变更后通知联系人页刷新分组列表。
    static let ocContactGroupsChanged = Notification.Name("oc.contactGroupsChanged")
}

/// 分组详情：默认展示「我的好友」或自建分组内的好友，右上角可多选管理成员。
@MainActor
struct ContactGroupDetailView: View {
    @EnvironmentObject private var app: AppState

    @State private var currentGroup: ContactGroup?
    @State private var editing = false
    @State private var selectedIds: Set<Int> = []
    @State private var saving = false
    @State private var editorKeyword = ""

    init(group: ContactGroup?) {
        _currentGroup = State(initialValue: group)
    }

    private var isAllFriends: Bool { currentGroup == nil }

    private var titleText: String {
        currentGroup?.displayName ?? "我的好友"
    }

    private var sortedFriends: [Friend] {
        app.friends.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    private var memberIdSet: Set<Int> {
        if let currentGroup {
            return Set(currentGroup.memberIds)
        }
        return Set(app.friends.map { $0.user.id })
    }

    private var displayedFriends: [Friend] {
        if editing { return sortedFriends }
        let ids = memberIdSet
        return sortedFriends.filter { ids.contains($0.user.id) }
    }

    private var memberCount: Int { memberIdSet.count }

    /// 管理成员时的候选好友：按昵称/橘子号过滤，好友多时也能快速找到。
    private var editorFriends: [Friend] {
        let keyword = editorKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return sortedFriends }
        return sortedFriends.filter {
            $0.displayName.localizedCaseInsensitiveContains(keyword) ||
                $0.user.orangeNumber.localizedCaseInsensitiveContains(keyword)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard

                if editing {
                    editorCard
                } else {
                    membersCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 30)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle(titleText)
        .ocHidesTabBar()
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if !isAllFriends {
                    if editing {
                        Button("取消") {
                            editing = false
                            selectedIds = []
                        }
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.secondaryText)

                        Button(saving ? "保存中…" : "保存") {
                            saveMembers()
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                        .disabled(saving)
                    } else {
                        Button("管理成员") {
                            beginEditing()
                        }
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.primary)
                    }
                }
            }
        }
        .task {
            if app.friends.isEmpty {
                await app.refreshFriends()
            }
        }
    }

    private var headerCard: some View {
        OCSectionCard {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(OCTheme.primary.opacity(0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: isAllFriends ? "person.2.fill" : "folder.fill")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(titleText)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text(memberCount > 0 ? "\(memberCount) 位好友" : "暂无好友")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
    }

    private var membersCard: some View {
        OCSectionCard {
            if displayedFriends.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "person.2")
                        .font(.system(size: 30, weight: .light))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.55))
                    Text(isAllFriends ? "还没有好友" : "分组内还没有好友")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                    if !isAllFriends {
                        Text("点右上角「管理成员」从好友中选择")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                ForEach(displayedFriends) { friend in
                    NavigationLink(destination: UserProfileView(userId: friend.user.id)) {
                        memberRow(friend)
                    }
                    .buttonStyle(.plain)

                    if friend.id != displayedFriends.last?.id {
                        OCRowDivider(leading: 62)
                    }
                }
            }
        }
    }

    private var editorCard: some View {
        OCSectionCard {
            HStack(spacing: 10) {
                Text("选择好友")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.text)
                Spacer()
                Text("已选 \(selectedIds.count) 人")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                Button("全选") {
                    selectedIds = Set(sortedFriends.map { $0.user.id })
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.primary)
                .disabled(sortedFriends.isEmpty)
                Button("清空") {
                    selectedIds = []
                }
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .disabled(selectedIds.isEmpty)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            OCRowDivider(leading: 14)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                TextField("搜索昵称或橘子号", text: $editorKeyword)
                    .font(.system(size: 13))
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                if !editorKeyword.isEmpty {
                    Button {
                        editorKeyword = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            OCRowDivider(leading: 14)

            if sortedFriends.isEmpty {
                Text("还没有好友，无法添加成员")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else if editorFriends.isEmpty {
                Text("没有找到匹配的好友")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else {
                ForEach(editorFriends) { friend in
                    Button {
                        toggle(friend.user.id)
                    } label: {
                        editorRow(friend)
                    }
                    .buttonStyle(.plain)

                    if friend.id != editorFriends.last?.id {
                        OCRowDivider(leading: 62)
                    }
                }
            }
        }
    }

    private func memberRow(_ friend: Friend) -> some View {
        let vipLevel = friend.user.effectiveVipLevel
        let pretty = friend.user.isPretty
        return HStack(spacing: 12) {
            OCAvatar(
                url: friend.user.avatar,
                size: 44,
                corner: 10,
                name: friend.displayName,
                vipLevel: vipLevel,
                pretty: pretty,
                glow: false
            )

            VStack(alignment: .leading, spacing: 3) {
                OCUserNameLine(
                    name: friend.displayName,
                    vipLevel: vipLevel,
                    pretty: pretty,
                    prettyNumber: friend.user.orangeNumber,
                    font: .system(size: 15, weight: .medium),
                    badgeHeight: 13,
                    animatedBadges: false
                )

                Text(signatureText(friend))
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText.opacity(0.5))
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func editorRow(_ friend: Friend) -> some View {
        let selected = selectedIds.contains(friend.user.id)
        return HStack(spacing: 12) {
            OCAvatar(
                url: friend.user.avatar,
                size: 40,
                corner: 10,
                name: friend.displayName
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(friend.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(friend.user.orangeNumber.isEmpty ? "橘子用户" : "橘子号 \(friend.user.orangeNumber)")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 21, weight: .regular))
                .foregroundColor(selected ? OCTheme.primary : OCTheme.secondaryText.opacity(0.45))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func signatureText(_ friend: Friend) -> String {
        let signature = (friend.user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return signature.isEmpty ? "暂无签名" : signature
    }

    private func beginEditing() {
        selectedIds = memberIdSet
        editing = true
    }

    private func toggle(_ userId: Int) {
        if selectedIds.contains(userId) {
            selectedIds.remove(userId)
        } else {
            selectedIds.insert(userId)
        }
    }

    private func saveMembers() {
        guard let target = currentGroup, !saving else { return }
        let friendIds = Set(app.friends.map { $0.user.id })
        let ids = selectedIds.filter { friendIds.contains($0) }.sorted()
        saving = true
        Task {
            defer { saving = false }
            do {
                let updated = try await APIClient.shared.setContactGroupMembers(
                    id: target.id,
                    userIds: ids
                )
                currentGroup = updated
                selectedIds = []
                editing = false
                NotificationCenter.default.post(name: .ocContactGroupsChanged, object: nil)
                app.showToast("分组成员已更新")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "保存失败，请稍后重试")
            }
        }
    }
}
