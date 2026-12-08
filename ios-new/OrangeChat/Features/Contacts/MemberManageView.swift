import SwiftUI

/// 成员管理：搜索 + 群主 / 管理员 / 群成员分区 + 右侧字母索引。
/// 版式对齐 `MemberManageScreen.kt`：42 圆形头像、14.5 昵称、10.5 角色行、右缩 20。
struct MemberManageView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var keyword = ""

    private var meId: Int { app.me?.id ?? 0 }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var locked: Bool { (detail?.membersHidden ?? false) && !isManager }

    private var allMembers: [GroupMember] {
        (detail?.memberList ?? []).sorted { lhs, rhs in
            let left = rank(lhs)
            let right = rank(rhs)
            if left != right { return left < right }
            return lhs.displayName < rhs.displayName
        }
    }

    private var filteredMembers: [GroupMember] {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return allMembers }
        return allMembers.filter { member in
            member.displayName.lowercased().contains(text)
                || member.user.displayName.lowercased().contains(text)
                || member.user.orangeNumber.lowercased().contains(text)
        }
    }

    private var owners: [GroupMember] { filteredMembers.filter { $0.isOwnerMember } }
    private var admins: [GroupMember] { filteredMembers.filter { !$0.isOwnerMember && $0.isAdminMember } }

    private var normalMembers: [GroupMember] {
        filteredMembers
            .filter { !$0.isOwnerMember && !$0.isAdminMember }
            .sorted { lhs, rhs in
                let left = NameInitial.of(lhs.displayName)
                let right = NameInitial.of(rhs.displayName)
                if left == right { return lhs.displayName < rhs.displayName }
                return left < right
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "成员管理", onBack: { dismiss() })
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群成员加载失败") {
                Task { await load(force: true) }
            }
        } else if locked {
            VStack(spacing: 0) {
                Text("群成员信息已隐藏")
                    .font(OCFont.medium(15))
                    .foregroundColor(OCTheme.text)
                Text("群主或管理员开启了成员信息保护，当前无法查看成员列表。")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 40)
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            memberScroll
        }
    }

    private var memberScroll: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        searchBlock
                        if filteredMembers.isEmpty {
                            Text("没有找到匹配的成员")
                                .font(OCFont.regular(12))
                                .foregroundColor(OCTheme.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 24)
                        } else {
                            sectionBlock(title: "群主", members: owners)
                            sectionBlock(title: "管理员", members: admins)
                            normalBlock
                        }
                        Color.clear.frame(height: 24)
                    }
                    .padding(.trailing, 20)
                }
                .refreshable { await load(force: true) }

                if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !allMembers.isEmpty {
                    OCLetterIndexBar(letters: indexLetters, enabled: availableLetters) { letter in
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo("member-letter-\(letter)", anchor: .top)
                        }
                    }
                    .padding(.trailing, 2)
                }
            }
        }
    }

    private var searchBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(OCFont.regular(18))
                    .foregroundColor(OCTheme.secondaryText)
                ZStack(alignment: .leading) {
                    if keyword.isEmpty {
                        Text("搜索昵称 / 群昵称 / 橘子号")
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    TextField("", text: $keyword)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.text)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                }
                if !keyword.isEmpty {
                    Button {
                        keyword = ""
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

            Text("共 \(allMembers.count) 位成员")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func sectionBlock(title: String, members: [GroupMember]) -> some View {
        if !members.isEmpty {
            Text("\(title) · \(members.count)")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 18)
                .padding(.top, 12)
                .padding(.bottom, 5)
            ForEach(members) { member in
                NavigationLink {
                    // Android `memberClick`：nav.push(Route.UserProfile(member.user.id, groupId = groupId))
                    UserProfileView(userId: member.user.id, groupId: groupId)
                } label: {
                    memberRow(member)
                }
                .buttonStyle(.plain)
                OCRowDivider(inset: 66, trailing: 14)
            }
        }
    }

    @ViewBuilder
    private var normalBlock: some View {
        if !normalMembers.isEmpty {
            Text("群成员 · \(normalMembers.count)")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 18)
                .padding(.top, 12)
                .padding(.bottom, 5)
            ForEach(normalSections) { section in
                Text(section.letter)
                    .font(OCFont.semibold(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
                    .id("member-letter-\(section.letter)")
                ForEach(section.members) { member in
                    NavigationLink {
                        UserProfileView(userId: member.user.id, groupId: groupId)
                    } label: {
                        memberRow(member)
                    }
                    .buttonStyle(.plain)
                    OCRowDivider(inset: 66, trailing: 14)
                }
            }
        }
    }

    private var normalGroups: [(letter: String, members: [GroupMember])] {
        var result: [(letter: String, members: [GroupMember])] = []
        var current = ""
        for member in normalMembers {
            let letter = NameInitial.of(member.displayName)
            if letter != current || result.isEmpty {
                result.append((letter, []))
                current = letter
            }
            result[result.count - 1].members.append(member)
        }
        return result
    }

    private var normalSections: [MemberLetterSection] {
        normalGroups.map { MemberLetterSection(letter: $0.letter, members: $0.members) }
    }

    private var indexLetters: [String] {
        ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
         "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z", "#"]
    }

    private var availableLetters: Set<String> {
        Set(normalMembers.map { NameInitial.of($0.displayName) })
    }

    private func memberRow(_ member: GroupMember) -> some View {
        // Android `MemberRow`：Row(14/9) → 42 圆形头像 → 10 → 文本列(weight) → 16 箭头。
        HStack(spacing: 10) {
            OCAvatar(
                url: member.user.avatar,
                size: 42,
                corner: 21,
                name: member.displayName,
                vipLevel: member.user.effectiveVipLevel,
                pretty: member.user.isPretty
            )
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(member.displayName)
                        .font(OCFont.medium(14.5))
                        .ocNameStyle(vipLevel: member.user.effectiveVipLevel, pretty: member.user.isPretty)
                        .lineLimit(1)
                    if member.user.isPretty {
                        OCPrettyTag()
                    } else if member.user.effectiveVipLevel > 0 {
                        OCTag(text: "VIP\(member.user.effectiveVipLevel)")
                    }
                    if member.user.id == meId {
                        Text("我")
                            .font(OCFont.regular(10))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 4) {
                    Text(roleText(member))
                        .font(OCFont.regular(10.5))
                        .foregroundColor(roleColor(member))
                        .lineLimit(1)
                    if member.isMuted {
                        Image(systemName: "mic.slash.fill")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.danger)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(OCFont.regular(16))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(OCTheme.card)
        .contentShape(Rectangle())
    }

    private func roleText(_ member: GroupMember) -> String {
        if member.isOwnerMember { return "群主" }
        if member.isAdminMember { return "管理员" }
        if member.isMuted { return "已禁言" }
        return "群成员"
    }

    private func roleColor(_ member: GroupMember) -> Color {
        if member.isOwnerMember { return OCTheme.orange }
        if member.isAdminMember { return OCTheme.adminPurple }
        if member.isMuted { return OCTheme.danger }
        return OCTheme.secondaryText
    }

    private func rank(_ member: GroupMember) -> Int {
        if member.isOwnerMember { return 0 }
        if member.isAdminMember { return 1 }
        return 2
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

/// 群成员字母分区（普通成员按首字母分组）。
struct MemberLetterSection: Identifiable {
    let letter: String
    let members: [GroupMember]

    var id: String { letter }
}
