import SwiftUI
import Foundation

/// 黑名单管理：GET /users/blocked 列表，逐条解除 DELETE /users/{id}/block。
@MainActor
struct BlacklistView: View {
    @EnvironmentObject private var app: AppState

    @State private var users: [User] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var unblockingId: Int?
    @State private var unblockTarget: User?
    @State private var showUnblockConfirm = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading && users.isEmpty {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, users.isEmpty {
                    OCErrorView(message: errorText) {
                        Task { await load(showLoading: true) }
                    }
                    .padding(.top, 60)
                } else if users.isEmpty {
                    OCEmptyState(
                        icon: "hand.raised.slash",
                        title: "黑名单为空",
                        subtitle: "你还没有拉黑任何用户"
                    )
                    .padding(.top, 60)
                } else {
                    OCSectionCard {
                        ForEach(users) { user in
                            row(user)
                            if user.id != users.last?.id {
                                OCRowDivider(leading: 66)
                            }
                        }
                    }

                    Text("被拉黑的用户无法给你发消息，也看不到你的朋友圈更新。")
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
        .alert("解除黑名单", isPresented: $showUnblockConfirm, presenting: unblockTarget) { user in
            Button("解除", role: .destructive) {
                unblock(user)
            }
            Button("取消", role: .cancel) {
                unblockTarget = nil
            }
        } message: { user in
            Text("解除后，\(user.displayName) 可以重新给你发消息，也能看到你的朋友圈更新。")
        }
    }

    private func row(_ user: User) -> some View {
        HStack(spacing: 12) {
            OCAvatar(
                url: user.avatar,
                size: 44,
                corner: 11,
                name: user.displayName
            )

            VStack(alignment: .leading, spacing: 4) {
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
                showUnblockConfirm = true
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
            .opacity(unblockingId == nil || unblockingId == user.id ? 1 : 0.5)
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
            let response = try await APIClient.shared.fetchBlockedUsers()
            users = response.users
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

    private func unblock(_ user: User) {
        guard unblockingId == nil else { return }
        unblockingId = user.id
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.unblockUser(userId: user.id)
                users.removeAll(where: { $0.id == user.id })
                unblockTarget = nil
                app.showToast("已解除黑名单")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "解除失败")
            }
            unblockingId = nil
        }
    }
}
