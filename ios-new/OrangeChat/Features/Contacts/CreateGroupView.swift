import SwiftUI

/// 建群：群头像、群名称、从好友中多选成员。
struct CreateGroupView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var avatarURL: String?
    @State private var uploadingAvatar = false
    @State private var selected: Set<Int> = []
    @State private var keyword = ""
    @State private var submitting = false

    private var friends: [Friend] {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sorted = app.friends.sorted { $0.displayName < $1.displayName }
        guard !text.isEmpty else { return sorted }
        return sorted.filter { friend in
            friend.displayName.lowercased().contains(text)
                || friend.user.displayName.lowercased().contains(text)
                || friend.user.orangeNumber.contains(text)
        }
    }

    private var canSubmit: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !submitting
            && !uploadingAvatar
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerCard
                if app.friends.isEmpty {
                    emptyFriendsCard
                } else {
                    memberCard
                }
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("创建群聊")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: submit) {
                    if submitting {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Text("创建")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .disabled(!canSubmit)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .task { await app.refreshFriends() }
    }

    private var headerCard: some View {
        VStack(spacing: 14) {
            GroupAvatarField(
                avatarURL: $avatarURL,
                uploading: $uploadingAvatar,
                name: name
            )
            VStack(alignment: .leading, spacing: 6) {
                Text("群名称")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                OCInputField(placeholder: "给群聊起个名字（1-30 字）", text: $name, submitLabel: .done)
                    .onChange(of: name) { value in
                        if value.count > 30 { name = String(value.prefix(30)) }
                    }
            }
            HStack(spacing: 6) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.primary)
                Text("已选 \(selected.count) 人，群内共 \(selected.count + 1) 人")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .ocCardStyle()
    }

    private var emptyFriendsCard: some View {
        VStack(spacing: 8) {
            OCEmptyState(
                icon: "person.2",
                title: "还没有好友",
                subtitle: "先添加好友，再邀请他们加入群聊"
            )
            NavigationLink {
                AddFriendView()
            } label: {
                Text("去添加好友")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .ocCardStyle()
    }

    private var memberCard: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(12)
            OCDivider(inset: 16)
            ForEach(friends) { friend in
                friendRow(friend)
                OCDivider(inset: 68)
            }
        }
        .ocCardStyle()
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText)
            TextField("搜索好友", text: $keyword)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.text)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
            if !keyword.isEmpty {
                Button {
                    keyword = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func friendRow(_ friend: Friend) -> some View {
        Button {
            toggle(friend.user.id)
        } label: {
            HStack(spacing: 12) {
                OCAvatar(
                    url: friend.user.avatar,
                    size: 44,
                    name: friend.user.displayName,
                    vipLevel: friend.user.effectiveVipLevel,
                    pretty: friend.user.isPretty
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(friend.displayName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if !friend.user.orangeNumber.isEmpty {
                        Text("橘子号 \(friend.user.orangeNumber)")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: selected.contains(friend.user.id)
                      ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundColor(selected.contains(friend.user.id)
                                     ? OCTheme.primary : OCTheme.tertiaryText)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ userId: Int) {
        if selected.contains(userId) {
            selected.remove(userId)
        } else {
            selected.insert(userId)
        }
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            app.showToast("请输入群名称")
            return
        }
        guard trimmed.count <= 30 else {
            app.showToast("群名称最多 30 个字符")
            return
        }
        guard !submitting, !uploadingAvatar else { return }
        submitting = true
        let ids = selected.sorted()
        let avatar = avatarURL ?? ""
        Task {
            do {
                let response = try await GroupService.create(
                    name: trimmed,
                    avatar: avatar,
                    memberIds: ids
                )
                if let conversation = response.conversation {
                    app.upsertConversation(conversation)
                }
                await app.refreshConversations()
                app.showToast("群聊已创建")
                GroupEvents.changed(response.group.id)
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }
}
