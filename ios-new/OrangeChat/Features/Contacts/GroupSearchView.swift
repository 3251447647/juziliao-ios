import SwiftUI

/// 搜索群聊：按群名 / 群号查找，已加入的进入群资料，未加入的进入申请页。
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
        content
            .background(OCTheme.background)
            .navigationTitle("搜索群聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .searchable(
                text: $keyword,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索群名称或群号"
            )
            .onSubmit(of: .search) {
                Task { await search() }
            }
            .task(id: keyword) {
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
    }

    @ViewBuilder
    private var content: some View {
        if loading && results.isEmpty {
            OCLoadingView(text: "正在搜索群聊…")
        } else if let errorText {
            OCErrorView(message: errorText) {
                Task { await search() }
            }
        } else if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            myGroupList
        } else if searched && results.isEmpty {
            OCEmptyState(
                icon: "magnifyingglass",
                title: "没有找到相关群聊",
                subtitle: "试试完整的群名称或群号"
            )
        } else {
            resultList
        }
    }

    private var myGroupList: some View {
        List {
            if myGroups.isEmpty {
                Section {
                    OCEmptyState(
                        icon: "person.3",
                        title: "还没有加入群聊",
                        subtitle: "在上方输入群名称或群号搜索"
                    )
                }
            } else {
                Section {
                    ForEach(myGroups) { conversation in
                        if let groupId = conversation.groupId, groupId > 0 {
                            NavigationLink {
                                GroupProfileView(groupId: groupId)
                            } label: {
                                HStack(spacing: 12) {
                                    OCAvatar(
                                        url: conversation.avatar,
                                        size: 44,
                                        corner: 12,
                                        name: conversation.displayTitle,
                                        isGroup: true
                                    )
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(conversation.displayTitle)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundColor(OCTheme.text)
                                            .lineLimit(1)
                                        Text("\(GroupText.memberCount(conversation.memberCount ?? 0)) · 已加入")
                                            .font(.system(size: 11))
                                            .foregroundColor(OCTheme.secondaryText)
                                    }
                                    Spacer(minLength: 8)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(OCTheme.tertiaryText)
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 62)
                            }
                            .listRowInsets(EdgeInsets())
                        }
                    }
                } header: {
                    Text("我加入的群聊")
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
    }

    private var resultList: some View {
        List {
            Section {
                ForEach(results) { item in
                    resultRow(item)
                        .listRowInsets(EdgeInsets())
                }
            } header: {
                Text("搜索结果")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await search() }
    }

    @ViewBuilder
    private func resultRow(_ item: GroupSearchItem) -> some View {
        if item.isMember {
            NavigationLink {
                GroupProfileView(groupId: item.id)
            } label: {
                rowContent(item)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                GroupApplyView(groupId: item.id, initialPending: item.requestPending)
            } label: {
                rowContent(item)
            }
            .buttonStyle(.plain)
        }
    }

    private func rowContent(_ item: GroupSearchItem) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: item.avatar,
                size: 44,
                corner: 12,
                name: item.displayName,
                isGroup: true
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(item.displayName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if item.banned {
                        GroupRoleTag(title: "已封禁", color: OCTheme.danger)
                    } else if item.isMember {
                        GroupRoleTag(title: "已加入", color: OCTheme.primary)
                    } else if item.requestPending {
                        GroupRoleTag(title: "待审核", color: OCTheme.warning)
                    }
                }
                HStack(spacing: 8) {
                    if !item.displayNo.isEmpty {
                        Text("群号 \(item.displayNo)")
                    }
                    Text(GroupText.memberCount(item.memberCount))
                }
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                if !item.notice.isEmpty {
                    Text(item.notice.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 66)
        .contentShape(Rectangle())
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
