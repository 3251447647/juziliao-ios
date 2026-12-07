import SwiftUI

/// 黑名单管理：GET /users/blocked，逐条解除 DELETE /users/{id}/block。
struct BlacklistView: View {
    @EnvironmentObject private var app: AppState

    @State private var users: [User] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var unblockingId: Int?
    @State private var unblockTarget: User?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading && users.isEmpty {
                    OCLoadingView().padding(.top, 70)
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
                    OCSectionCard {
                        VStack(spacing: 0) {
                            ForEach(users) { user in
                                row(user)
                                if user.id != users.last?.id { OCDivider() }
                            }
                        }
                    }
                    Text("被拉黑的用户无法给你发消息，也看不到你的朋友圈更新。")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 20)
            }
            .padding(16)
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
            Text("解除后，\(unblockTarget?.displayName ?? "对方") 可以重新给你发消息。")
        }
    }

    private func row(_ user: User) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: user.avatar,
                size: 44,
                corner: 11,
                name: user.displayName,
                vipLevel: user.effectiveVipLevel,
                pretty: user.isPretty
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(user.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(user.orangeNumber.isEmpty ? "橘子号未设置" : "橘子号 \(user.orangeNumber)")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                unblockTarget = user
            } label: {
                Text(unblockingId == user.id ? "解除中…" : "解除")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(unblockingId != nil)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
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
