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
            VStack(spacing: 12) {
                if loading && user == nil {
                    OCLoadingView(text: "正在加载资料…")
                        .padding(.top, 70)
                } else if let errorText, user == nil {
                    OCErrorView(message: errorText, retry: { Task { await load() } })
                        .padding(.top, 50)
                } else if let user {
                    profileHero(user)
                        .padding(.horizontal, 16)
                    contactCard(user)
                        .padding(.horizontal, 16)
                    actionCard(user)
                        .padding(.horizontal, 16)
                }
                Color.clear.frame(height: 22)
            }
            .padding(.top, 12)
        }
        .background(OCTheme.background)
        .navigationTitle("详细资料")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(isPresented: $showApplySheet) {
            applySheet
        }
        .confirmationDialog("加入黑名单", isPresented: $showBlockConfirm, titleVisibility: .visible) {
            Button("拉黑", role: .destructive) { setBlocked(true) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("拉黑后将解除好友关系，对方无法再给你发消息。")
        }
        .confirmationDialog("解除黑名单", isPresented: $showUnblockConfirm, titleVisibility: .visible) {
            Button("解除") { setBlocked(false) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("解除后你们仍不是好友，需要重新添加好友才能聊天。")
        }
        .toolbar(.hidden, for: .tabBar)
    }

    // MARK: - 头卡

    /// 资料卡：88 头像（圆角 22）+ 21 Bold 昵称 + 会员/靓号徽章 + 在线 + 一行摘要。
    private func profileHero(_ user: User) -> some View {
        HStack(spacing: 14) {
            OCAvatar(
                url: user.avatar,
                size: 78,
                corner: 39,
                name: user.displayName,
                vipLevel: user.effectiveVipLevel,
                pretty: user.isPretty
            )
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text(user.displayName)
                        .font(.system(size: 21, weight: .bold))
                        .ocNameStyle(vipLevel: user.effectiveVipLevel, pretty: user.isPretty)
                        .lineLimit(1)
                    if user.effectiveVipLevel > 0 {
                        OCTag(text: "VIP\(user.effectiveVipLevel)")
                    }
                }
                HStack(spacing: 6) {
                    if user.online == true {
                        onlineTag
                    }
                    Text(summary(user))
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                .padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(OCTheme.profileHeroBorder, lineWidth: 0.8)
        )
    }

    private var onlineTag: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(OCTheme.online)
                .frame(width: 5, height: 5)
            Text("在线")
                .font(.system(size: 10))
                .foregroundColor(OCTheme.onlineText)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(OCTheme.online.opacity(0.12))
        .clipShape(Capsule())
    }

    private func summary(_ user: User) -> String {
        var bits: [String] = []
        let gender = user.genderText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !gender.isEmpty { bits.append(gender) }
        let region = (user.region ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !region.isEmpty { bits.append(region) }
        let signature = (user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !signature.isEmpty { bits.append(signature) }
        return bits.isEmpty ? "这个人很懒，什么都没写" : bits.joined(separator: " · ")
    }

    // MARK: - 资料明细

    private func contactCard(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                Text("详细资料")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                HStack(spacing: 8) {
                    Text("橘子号")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 48, alignment: .leading)
                    Text(user.orangeNumber.isEmpty ? "—" : user.orangeNumber)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.text)
                    if user.isPretty {
                        OCTag(text: "靓号", colors: OCTheme.avatarGradientColors + [OCTheme.prettySolid])
                    }
                    Spacer(minLength: 0)
                }
                infoLine("性别", user.genderText)
                infoLine("地区", regionText(user))
                if !signatureText(user).isEmpty {
                    Text("个性签名")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 2)
                    Text(signatureText(user))
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 5)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func infoLine(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 48, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
        }
        .padding(.top, 9)
    }

    private func signatureText(_ user: User) -> String {
        (user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 操作

    private func actionCard(_ user: User) -> some View {
        VStack(spacing: 9) {
            if isFriend {
                NavigationLink {
                    ConversationEntryView(conversation: placeholderConversation)
                } label: {
                    Text("发消息")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.card)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OCTheme.gradient)
                        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if requestPending {
                Text("等待验证")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(OCTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
            } else {
                Button {
                    applyMessage = ""
                    showApplySheet = true
                } label: {
                    Text("添加到通讯录")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.card)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OCTheme.gradient)
                        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(user.id <= 0 || submitting)
            }

            if isFriend {
                Button {
                    if blocked {
                        showUnblockConfirm = true
                    } else {
                        showBlockConfirm = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 14))
                        Text(blocked ? "解除拉黑" : "加入黑名单")
                            .font(.system(size: 14))
                    }
                    .foregroundColor(OCTheme.danger)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(OCTheme.dangerSoftFill)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
