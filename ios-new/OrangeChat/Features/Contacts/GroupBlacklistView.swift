import SwiftUI

/// 群黑名单：仅群主 / 管理员可见，支持查看原因与移出。
/// 版式对齐 `GroupBlacklistScreen.kt`：卡片圆角 16、46 圆形头像、列表内边距 14/12。
struct GroupBlacklistView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var entries: [GroupBlacklistEntry] = []
    @State private var loaded = false
    @State private var loading = true
    @State private var errorText: String?
    @State private var removingId: Int?
    @State private var target: GroupBlacklistEntry?

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "黑名单管理", onBack: { dismiss() })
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
            .overlay {
                if let target {
                    OCConfirmOverlay(
                        title: "移出黑名单",
                        message: "确定将「\(target.displayName)」移出黑名单吗？移出后对方可以重新申请入群。",
                        confirmText: "移出",
                        danger: true,
                        onConfirm: {
                            self.target = nil
                            remove(target)
                        },
                        onDismiss: { self.target = nil }
                    )
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && !loaded {
            OCLoadingView()
                .frame(maxHeight: .infinity)
        } else if let errorText, entries.isEmpty {
            OCErrorView(message: errorText) {
                Task { await load(force: true) }
            }
            .frame(maxHeight: .infinity)
        } else {
            // Android: LazyColumn(contentPadding 14/12) { 说明文字 + 8间距 + （空态 | 卡片行 + 8间距）+ 16 }
            entryList
        }
    }

    private var entryList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Text("共 \(entries.count) 人。被拉黑的成员会被移出群聊，且无法重新申请入群。")
                    .font(OCFont.regular(11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 4)
                Color.clear.frame(height: 8)
                if entries.isEmpty {
                    emptyBlacklist
                } else {
                    ForEach(entries) { entry in
                        entryRow(entry)
                            .padding(.bottom, 8)
                    }
                }
                Color.clear.frame(height: 16)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .refreshable { await load(force: true) }
    }

    private var emptyBlacklist: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(OCTheme.card)
                    .frame(width: 64, height: 64)
                Image(systemName: "hand.raised.fill")
                    .font(OCFont.regular(30))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.6))
            }
            Text("黑名单为空")
                .font(OCFont.medium(15))
                .foregroundColor(OCTheme.text)
                .padding(.top, 14)
            Text("被拉黑并移出群聊的成员会显示在这里")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 5)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
    }

    private func entryRow(_ entry: GroupBlacklistEntry) -> some View {
        // Android `BlacklistRow`：Surface(圆角 16) → Row(14/12) → 46 圆头像 → 10 → 文本列 → 8 → 移出按钮；行下 0.5 分割线。
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OCAvatar(
                    url: entry.avatar,
                    size: 46,
                    corner: 23,
                    name: entry.displayName,
                    vipLevel: entry.vipLevel,
                    pretty: entry.prettyId
                )
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.displayName)
                        .font(OCFont.medium(14.5))
                        .ocNameStyle(vipLevel: entry.vipLevel, pretty: entry.prettyId)
                        .lineLimit(1)
                    Text(
                        entry.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "未填写原因"
                            : "原因：\(entry.reason)"
                    )
                    .font(OCFont.regular(11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
                    .padding(.top, 3)
                    if entry.createdAt > 0 {
                        Text(TimeText.full(entry.createdAt))
                            .font(OCFont.regular(10.5))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                            .padding(.top, 2)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    target = entry
                } label: {
                    Text(removingId == entry.userId ? "处理中" : "移出黑名单")
                        .font(OCFont.medium(12))
                        .foregroundColor(removingId == nil ? OCTheme.orange : OCTheme.secondaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(removingId != nil)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            OCRowDivider(inset: 0)
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func remove(_ entry: GroupBlacklistEntry) {
        guard removingId == nil else { return }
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
        if !force, loaded { return }
        if !loaded { loading = true }
        do {
            entries = try await GroupService.blacklist(groupId)
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loaded = true
        loading = false
    }
}
