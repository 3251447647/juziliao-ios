import SwiftUI

/// 用户资料页：发消息 / 添加好友 / 拉黑。
struct UserProfileView: View {
    @EnvironmentObject private var app: AppState
    let userId: Int

    @State private var user: User?
    @State private var isFriend = false
    @State private var requestPending = false
    @State private var blocked = false
    @State private var loading = true
    @State private var errorText: String?
    @State private var showApplySheet = false
    @State private var applyMessage = ""
    @State private var submitting = false
    @State private var showBlockConfirm = false
    @State private var showUnblockConfirm = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                profileCard

                if let user {
                    actionCard(user)
                    actionsBar
                }

                if errorText != nil && user == nil {
                    OCErrorView(message: errorText ?? "加载失败", retry: { Task { await load() } })
                }
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("个人资料")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(isPresented: $showApplySheet) {
            applySheet
        }
        .confirmationDialog("将对方加入黑名单后，对方无法再给你发消息。", isPresented: $showBlockConfirm, titleVisibility: .visible) {
            Button("拉黑", role: .destructive) { setBlocked(true) }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("解除黑名单后，对方可以再次联系你。", isPresented: $showUnblockConfirm, titleVisibility: .visible) {
            Button("解除拉黑") { setBlocked(false) }
            Button("取消", role: .cancel) {}
        }
        .toolbar(.hidden, for: .tabBar)
    }

    @ViewBuilder
    private var profileCard: some View {
        VStack(spacing: 12) {
            OCAvatar(
                url: user?.avatar,
                size: 88,
                corner: 26,
                name: user?.displayName ?? "",
                vipLevel: user?.effectiveVipLevel ?? 0,
                pretty: user?.isPretty ?? false
            )
            HStack(spacing: 6) {
                Text(user?.displayName ?? "橘子用户")
                    .font(.system(size: 19, weight: .semibold))
                    .ocNameStyle(vipLevel: user?.effectiveVipLevel ?? 0, pretty: user?.isPretty ?? false)
                if let level = user?.effectiveVipLevel, level > 0 {
                    OCTag(text: app.vipName(for: level))
                }
            }
            if let orange = user?.orangeNumber, !orange.isEmpty {
                Text("橘子号 \(orange)")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if let signature = user?.signature, !signature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(signature)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }
            if loading && user == nil {
                OCLoadingView()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .ocCardStyle()
    }

    private func actionCard(_ user: User) -> some View {
        OCSectionCard {
            VStack(spacing: 0) {
                OCSettingRow(icon: "info.circle", title: "性别", showsChevron: false) {
                    Text(user.genderText)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                OCDivider()
                OCSettingRow(icon: "mappin.and.ellipse", title: "地区", showsChevron: false) {
                    Text(regionText(user))
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var actionsBar: some View {
        VStack(spacing: 10) {
            if isFriend {
                NavigationLink {
                    ConversationEntryView(conversation: placeholderConversation)
                } label: {
                    Text("发消息")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(OCTheme.gradient)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            } else if requestPending {
                OCPrimaryButton(title: "已申请，等待验证", enabled: false) {}
            } else if user?.id ?? 0 > 0 {
                OCPrimaryButton(title: "添加好友", loading: submitting, enabled: !submitting) {
                    applyMessage = ""
                    showApplySheet = true
                }
            } else {
                OCPrimaryButton(title: "添加好友", enabled: false) {}
            }

            HStack(spacing: 10) {
                Button {
                    if blocked {
                        showUnblockConfirm = true
                    } else {
                        showBlockConfirm = true
                    }
                } label: {
                    Text(blocked ? "解除拉黑" : "拉黑")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(OCTheme.danger.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(user == nil)
            }
        }
        .padding(.top, 4)
    }

    private var applySheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("附言")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                OCInputField(placeholder: "我是…（选填）", text: $applyMessage, submitLabel: .done)
                OCPrimaryButton(title: "发送申请", loading: submitting, enabled: !submitting, action: sendApply)
                Spacer(minLength: 0)
            }
            .padding(20)
            .background(OCTheme.background)
            .navigationTitle("添加好友")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { showApplySheet = false }
                }
            }
        }
        .presentationDetents([.height(260)])
    }

    private func regionText(_ user: User) -> String {
        let value = (user.region ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未填写" : value
    }

    private var placeholderConversation: Conversation {
        var item = Conversation()
        item.id = 0
        item.type = "direct"
        item.title = user?.displayName ?? ""
        item.avatar = user?.avatar
        item.peerId = userId
        return item
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            let detail: UserDetail = try await APIClient.shared.get(Endpoints.Path.user(userId))
            user = detail.user
            isFriend = detail.isFriend ?? (app.friends.contains { $0.user.id == userId })
            requestPending = detail.requestPending ?? false
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }

    private func sendApply() {
        guard !submitting else { return }
        submitting = true
        Task {
            do {
                let text = applyMessage.trimmingCharacters(in: .whitespacesAndNewlines)
                _ = try await app.sendFriendRequest(to: userId, message: text)
                requestPending = true
                showApplySheet = false
                app.showToast("好友申请已发送")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }

    private func setBlocked(_ value: Bool) {
        Task {
            do {
                if value {
                    let _: EmptyResponse = try await APIClient.shared.post("/users/\(userId)/block")
                    app.showToast("已加入黑名单")
                } else {
                    let _: EmptyResponse = try await APIClient.shared.delete("/users/\(userId)/block")
                    app.showToast("已解除拉黑")
                }
                blocked = value
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }
}
