import SwiftUI
import Foundation

@MainActor
struct AccountSwitchView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var switchingId: Int?
    @State private var adding = false
    @State private var removeTarget: AccountSession?
    @State private var showRemoveConfirm = false

    private var currentUserId: Int { app.me?.id ?? 0 }

    private var busy: Bool { switchingId != nil || adding }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text("点击账号即可切换，本地聊天记录与缓存按账号保留。")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)

                if app.accounts.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.badge.questionmark")
                            .font(.system(size: 34, weight: .light))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                        Text("还没有可切换的账号")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(OCTheme.text)
                        Text("登录其他账号后会自动出现在这里")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(.top, 70)
                } else {
                    ForEach(app.accounts) { account in
                        accountRow(account)
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 20)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("切换账号")
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                OCPrimaryButton(title: adding ? "正在退出…" : "添加账号", loading: adding, enabled: !busy) {
                    addAccount()
                }
                Text("添加账号会退出当前登录并回到登录页，账号列表不会清空")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(OCTheme.card)
        }
        .alert("移除账号", isPresented: $showRemoveConfirm) {
            Button("移除", role: .destructive) {
                removeAccount()
            }
            Button("取消", role: .cancel) {
                removeTarget = nil
            }
        } message: {
            Text("将从本机账号列表移除 \(removeTarget?.displayName ?? "")，不影响服务端账号。")
        }
    }

    private func accountRow(_ account: AccountSession) -> some View {
        let isCurrent = account.userId == currentUserId
        return HStack(spacing: 8) {
            Button {
                switchTo(account)
            } label: {
                HStack(spacing: 12) {
                    OCAvatar(
                        url: account.avatar,
                        size: 48,
                        corner: 14,
                        name: account.displayName
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(account.displayName)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(OCTheme.text)
                                .lineLimit(1)
                            if isCurrent {
                                Text("当前")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(OCTheme.primaryDark)
                                    .padding(.horizontal, 7)
                                    .frame(height: 18)
                                    .background(OCTheme.primary.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                        }
                        Text(accountLine(account))
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    if switchingId == account.userId {
                        ProgressView()
                            .scaleEffect(0.75)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.4))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)

            if !isCurrent {
                Button {
                    removeTarget = account
                    showRemoveConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.75))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 72)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .opacity(busy && switchingId != account.userId ? 0.6 : 1)
    }

    private func accountLine(_ account: AccountSession) -> String {
        let orangeId = (account.orangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !orangeId.isEmpty {
            return "橘子号 \(orangeId)"
        }
        let value = (account.account ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return "橘子号未同步"
        }
        return "账号 \(value) · 橘子号未同步"
    }

    private func switchTo(_ account: AccountSession) {
        guard !busy, account.userId != currentUserId else { return }
        switchingId = account.userId
        Task {
            let ok = await app.switchAccount(userId: account.userId)
            switchingId = nil
            if ok {
                app.showToast("已切换账号")
                dismiss()
            } else {
                app.showToast("该账号登录已失效，请重新登录（账号列表已保留）")
            }
        }
    }

    private func addAccount() {
        guard !busy else { return }
        adding = true
        Task {
            await app.logout(clearLocalData: false)
            adding = false
            dismiss()
        }
    }

    private func removeAccount() {
        guard let target = removeTarget else { return }
        guard target.userId != currentUserId else {
            removeTarget = nil
            app.showToast("不能移除当前账号")
            return
        }
        _ = app.removeAccount(userId: target.userId)
        removeTarget = nil
        app.showToast("已移除账号")
    }
}
