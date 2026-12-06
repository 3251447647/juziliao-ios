import SwiftUI
import Foundation

/// 群黑名单（全屏）：GET /groups/:id/blacklist，逐条 DELETE 移出。
@MainActor
struct GroupBlacklistView: View {
    let groupId: Int

    @EnvironmentObject private var app: AppState

    @State private var entries: [GroupBlacklistEntry] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var removingId: Int?
    @State private var pendingRemove: GroupBlacklistEntry?
    @State private var showRemoveConfirm = false

    init(groupId: Int) {
        self.groupId = groupId
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading && entries.isEmpty {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, entries.isEmpty {
                    OCErrorView(message: errorText) {
                        Task { await load(showLoading: true) }
                    }
                    .padding(.top, 60)
                } else if entries.isEmpty {
                    OCEmptyState(
                        icon: "hand.raised.slash",
                        title: "黑名单为空",
                        subtitle: "被拉黑并移出群聊的成员会显示在这里"
                    )
                    .padding(.top, 60)
                } else {
                    OCSectionCard {
                        ForEach(entries) { entry in
                            row(entry)
                            if entry.id != entries.last?.id {
                                OCRowDivider(leading: 68)
                            }
                        }
                    }

                    Text("被拉黑并移出的成员无法重新申请加入本群，移出黑名单后可重新申请。")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 20)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("黑名单管理")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .refreshable {
            await load(showLoading: false)
        }
        .task {
            await load(showLoading: true)
        }
        .alert("移出黑名单", isPresented: $showRemoveConfirm, presenting: pendingRemove) { entry in
            Button("移出", role: .destructive) {
                remove(entry)
            }
            Button("取消", role: .cancel) {}
        } message: { entry in
            Text("确定将「\(entry.displayName)」移出黑名单吗？移出后对方可以重新申请加入群聊。")
        }
    }

    private func row(_ entry: GroupBlacklistEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            OCAvatar(
                url: entry.avatarURL,
                size: 44,
                corner: 11,
                name: entry.displayName,
                vipLevel: entry.resolvedVipLevel,
                pretty: entry.isPretty
            )

            VStack(alignment: .leading, spacing: 4) {
                OCUserNameLine(
                    name: entry.displayName,
                    vipLevel: entry.resolvedVipLevel,
                    pretty: entry.isPretty,
                    prettyNumber: entry.orangeNumber,
                    font: .system(size: 15, weight: .medium),
                    badgeHeight: 12
                )
                Text("原因：\(entry.reasonText)")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
                if !entry.timeText.isEmpty {
                    Text("拉黑时间：\(entry.timeText)")
                        .font(.system(size: 10.5))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                }
            }

            Spacer(minLength: 8)

            Button {
                pendingRemove = entry
                showRemoveConfirm = true
            } label: {
                Text(removingId == entry.id ? "移出中…" : "移出")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(removingId != nil || entry.userId <= 0)
            .opacity(removingId == nil || removingId == entry.id ? 1 : 0.5)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func load(showLoading: Bool) async {
        if showLoading {
            loading = true
        }
        do {
            let response = try await APIClient.shared.fetchGroupBlacklist(groupId: groupId)
            entries = response.entries
            errorText = nil
        } catch let error as ApiError {
            if case .unauthorized = error {
                loading = false
                return
            }
            errorText = error.message
        } catch {
            errorText = "网络异常，请稍后重试"
        }
        loading = false
    }

    private func remove(_ entry: GroupBlacklistEntry) {
        guard removingId == nil, entry.userId > 0 else { return }
        removingId = entry.id
        Task {
            defer { removingId = nil }
            do {
                let _: EmptyResponse = try await APIClient.shared.unblacklistGroupMember(
                    groupId: groupId,
                    userId: entry.userId
                )
                entries.removeAll(where: { $0.id == entry.id })
                app.showToast("已移出黑名单")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "移出失败")
            }
        }
    }
}
