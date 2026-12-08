import SwiftUI

/// 黑名单管理：与 Android `BlacklistScreen` 对齐。
///
/// 每行是白底卡：16/10 内边距 → 44 头像（圆角 13）+ 12 → 15 Medium 昵称 / 11.5 橘子号
/// + 「解除」13 红字；卡片底部 0.5 分割线（左边距 72），列表行间距 1。
struct BlacklistView: View {
    @EnvironmentObject private var app: AppState

    @State private var users: [User] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var unblockingId: Int?
    @State private var unblockTarget: User?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                if loading && users.isEmpty {
                    OCLoadingView()
                        .padding(.top, 70)
                } else if let errorText, users.isEmpty {
                    OCErrorView(message: errorText) {
                        Task { await load(showLoading: true) }
                    }
                    .padding(.top, 50)
                } else if users.isEmpty {
                    OCEmptyState(
                        icon: "hand.raised.slash",
                        title: "黑名单为空",
                        subtitle: "拉黑后对方将无法给你发消息，可在这里解除"
                    )
                    .padding(.top, 50)
                } else {
                    ForEach(users) { user in
                        row(user)
                    }
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(OCTheme.background)
        .navigationTitle("黑名单管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable { await load(showLoading: false) }
        .task { await load(showLoading: true) }
        .confirmationDialog(
            "解除黑名单",
            isPresented: Binding(
                get: { unblockTarget != nil },
                set: { if !$0 { unblockTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("解除", role: .destructive) {
                if let user = unblockTarget { unblock(user) }
            }
            Button("取消", role: .cancel) { unblockTarget = nil }
        } message: {
            Text("解除后，对方可以重新给你发消息或添加你为好友。")
        }
    }

    /// 黑名单行：白底、44 头像（圆角 13）、15 Medium 昵称、11.5 橘子号、红色「解除」。
    private func row(_ user: User) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                OCAvatar(
                    url: user.avatar,
                    size: 44,
                    corner: 13,
                    name: user.displayName
                )
                Color.clear.frame(width: 12, height: 1)
                VStack(alignment: .leading, spacing: 0) {
                    Text(user.displayName)
                        .font(OCFont.medium(15))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text("橘子号 \(user.orangeNumber)")
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    unblockTarget = user
                } label: {
                    Text(unblockingId == user.id ? "解除中…" : "解除")
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.danger)
                        .padding(.horizontal, 8)
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
                .disabled(unblockingId != nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(OCTheme.card)

            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
                .padding(.leading, 72)
                .background(OCTheme.card)
        }
    }

    private func load(showLoading: Bool) async {
        if showLoading { loading = true }
        do {
            let response: BlockedUsersResponse = try await APIClient.shared.get("/users/blocked")
            users = response.blocked
            errorText = nil
        } catch {
            if users.isEmpty { errorText = OCPageError.text(of: error) }
        }
        loading = false
    }

    private func unblock(_ user: User) {
        guard unblockingId == nil else { return }
        unblockingId = user.id
        unblockTarget = nil
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete("/users/\(user.id)/block")
                users.removeAll { $0.id == user.id }
                app.showToast("已解除黑名单")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            unblockingId = nil
        }
    }
}