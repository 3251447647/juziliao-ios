import SwiftUI

/// 搜索群聊：按群名 / 群号查找，入群申请走 `GroupApplyScreen.kt` 对应行为（申请 / 直接加入）。
/// Android 无独立搜索页，版式沿用通讯录行：44 头像（圆角 12）+ 15 标题 + 11 副标题。
struct GroupSearchView: View {
    @EnvironmentObject private var app: AppState

    @State private var keyword = ""
    @State private var results: [GroupSearchItem] = []
    @State private var loading = false
    @State private var searched = false
    @State private var errorText: String?

    private var myGroups: [Conversation] {
        app.conversations
            .filter { $0.isGroup && !$0.isBanned && ($0.groupId ?? 0) > 0 }
            .sorted { $0.sortKey > $1.sortKey }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            content
        }
        .background(OCTheme.background)
        .navigationTitle("搜索群聊")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: keyword) {
            await debouncedSearch()
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(OCFont.regular(18))
                .foregroundColor(OCTheme.secondaryText)
            ZStack(alignment: .leading) {
                if keyword.isEmpty {
                    Text("搜索群名称或群号")
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.secondaryText)
                }
                TextField("", text: $keyword)
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.text)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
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
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if loading && results.isEmpty {
            OCLoadingView()
                .frame(maxHeight: .infinity)
        } else if let errorText {
            OCErrorView(message: errorText) {
                Task { await search() }
            }
            .frame(maxHeight: .infinity)
        } else if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            myGroupList
        } else if searched && results.isEmpty {
            OCContactsEmpty(
                icon: "magnifyingglass",
                title: "没有找到相关群聊",
                hint: "试试完整的群名称或群号"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            resultList
        }
    }

    private var myGroupList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if myGroups.isEmpty {
                    OCContactsEmpty(
                        icon: "person.3",
                        title: "还没有加入群聊",
                        hint: "在上方输入群名称或群号搜索"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else {
                    OCListHeaderRow(title: "我加入的群聊（\(myGroups.count)）")
                    ForEach(myGroups) { conversation in
                        if let groupId = conversation.groupId, groupId > 0 {
                            NavigationLink {
                                GroupProfileView(groupId: groupId)
                            } label: {
                                OCGroupChatRow(conversation: conversation, showsChevron: true)
                            }
                            .buttonStyle(.plain)
                            OCRowDivider(inset: 76)
                        }
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    private var resultList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(results.enumerated()), id: \.offset) { index, item in
                    NavigationLink {
                        if item.isMember {
                            GroupProfileView(groupId: item.id)
                        } else {
                            GroupApplyView(groupId: item.id, initialPending: item.requestPending)
                        }
                    } label: {
                        rowContent(item)
                    }
                    .buttonStyle(.plain)
                    if index < results.count - 1 {
                        OCRowDivider(inset: 72)
                    }
                }
                Color.clear.frame(height: 16)
            }
        }
        .refreshable { await search() }
    }

    private func rowContent(_ item: GroupSearchItem) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: item.avatar,
                size: 44,
                corner: 12,
                name: item.displayName,
                isGroup: true,
                pretty: !item.prettyId.isEmpty
            )
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.displayName)
                        .font(OCFont.medium(15))
                        .foregroundColor(!item.prettyId.isEmpty ? OCTheme.groupPretty : OCTheme.text)
                        .lineLimit(1)
                    if item.banned {
                        GroupRoleTag(title: "已封禁", color: OCTheme.danger)
                    } else if item.isMember {
                        GroupRoleTag(title: "已加入", color: OCTheme.orange)
                    } else if item.requestPending {
                        GroupRoleTag(title: "待审核", color: OCTheme.warning)
                    }
                }
                HStack(spacing: 8) {
                    if !item.displayNo.isEmpty {
                        Text("群号 \(item.displayNo)")
                    }
                    Text("\(item.memberCount) 人")
                }
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                if !item.notice.isEmpty {
                    Text(item.notice.replacingOccurrences(of: "\n", with: " "))
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(OCFont.regular(17))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private func debouncedSearch() async {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = []
            searched = false
            errorText = nil
            loading = false
            return
        }
        do {
            try await Task.sleep(nanoseconds: 350_000_000)
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        await search()
    }

    private func search() async {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = []
            searched = false
            errorText = nil
            return
        }
        loading = true
        do {
            results = try await GroupService.search(text)
            errorText = nil
            searched = true
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }
}
