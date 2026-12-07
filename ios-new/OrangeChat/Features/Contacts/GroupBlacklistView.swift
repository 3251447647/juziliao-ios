import SwiftUI

/// 群黑名单：仅群主 / 管理员可见，支持查看原因与移出黑名单。
struct GroupBlacklistView: View {
    @EnvironmentObject private var app: AppState

    let groupId: Int

    @State private var entries: [GroupBlacklistEntry] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var removingId: Int?
    @State private var target: GroupBlacklistEntry?

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("黑名单管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
            .confirmationDialog(
                "移出黑名单",
                isPresented: Binding(
                    get: { target != nil },
                    set: { if !$0 { target = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("移出黑名单") {
                    if let entry = target { remove(entry) }
                }
                Button("取消", role: .cancel) { target = nil }
            } message: {
                Text("移出后该成员可以重新申请加入群聊。")
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && entries.isEmpty {
            OCLoadingView(text: "正在加载黑名单…")
        } else if let errorText, entries.isEmpty {
            OCErrorView(message: errorText) {
                Task { await load(force: true) }
            }
        } else if entries.isEmpty {
            OCEmptyState(
                icon: "hand.raised",
                title: "黑名单为空",
                subtitle: "被拉黑并移出的成员会显示在这里"
            )
        } else {
            entryList
        }
    }

    private var entryList: some View {
        List {
            Section {
                ForEach(entries) { entry in
                    entryRow(entry)
                        .listRowInsets(EdgeInsets())
                }
            } header: {
                Text("共 \(entries.count) 人")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await load(force: true) }
    }

    private func entryRow(_ entry: GroupBlacklistEntry) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: entry.avatar,
                size: 44,
                name: entry.displayName,
                vipLevel: entry.vipLevel,
                pretty: entry.prettyId
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(entry.displayName)
                        .font(.system(size: 15, weight: .medium))
                        .ocNameStyle(vipLevel: entry.vipLevel, pretty: entry.prettyId)
                        .lineLimit(1)
                    if entry.prettyId {
                        GroupRoleTag(title: "靓号", color: OCTheme.pretty)
                    }
                }
                if !entry.orangeId.isEmpty {
                    Text("橘子号 \(entry.orangeId)")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                if !entry.reason.isEmpty {
                    Text("原因：\(entry.reason)")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                if entry.createdAt > 0 {
                    Text("拉黑于 \(GroupDateText.day(entry.createdAt))")
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
            Spacer(minLength: 8)
            Button {
                target = entry
            } label: {
                Text(removingId == entry.userId ? "处理中…" : "移出")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(removingId != nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func remove(_ entry: GroupBlacklistEntry) {
        guard removingId == nil else { return }
        target = nil
        removingId = entry.userId
        Task {
            do {
                try await GroupService.removeFromBlacklist(groupId, userId: entry.userId)
                entries.removeAll { $0.userId == entry.userId }
                GroupEvents.changed(groupId)
                app.showToast("已移出黑名单")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            removingId = nil
        }
    }

    private func load(force: Bool = false) async {
        if !force, !entries.isEmpty { return }
        if entries.isEmpty { loading = true }
        do {
            entries = try await GroupService.blacklist(groupId)
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }
}
