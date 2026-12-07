import SwiftUI

/// 申请加群：未加入的用户查看群资料并提交进群申请 / 直接加入。
struct GroupApplyView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int
    var initialPending: Bool = false

    @State private var preview: GroupPreviewResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var pending = false
    @State private var applying = false
    @State private var joining = false
    @State private var showApplyAlert = false
    @State private var applyMessage = ""

    private var group: Group { preview?.group ?? Group() }
    private var banned: Bool { preview?.banned ?? group.isBanned }
    private var limitReached: Bool { preview?.limitReached ?? false }
    private var needApproval: Bool { preview?.group.joinApprovalRequired ?? true }
    private var displayName: String {
        let value = group.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "群聊" : value
    }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("群聊资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task {
                pending = initialPending
                await load()
            }
            .alert("申请加入群聊", isPresented: $showApplyAlert) {
                TextField("附言（选填）", text: $applyMessage)
                Button("取消", role: .cancel) { applyMessage = "" }
                Button("发送申请") { apply() }
            } message: {
                Text("群主或管理员审核通过后即可加入群聊。")
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && preview == nil {
            OCLoadingView(text: "正在加载群资料…")
        } else if preview == nil {
            OCErrorView(message: errorText ?? "群资料加载失败") {
                Task { await load(force: true) }
            }
        } else {
            applyScroll
        }
    }

    private var applyScroll: some View {
        ScrollView {
            VStack(spacing: 14) {
                if banned {
                    banner(
                        text: "群聊已被封禁" + (banText.isEmpty ? "" : "：\(banText)"),
                        danger: true
                    )
                }
                if limitReached {
                    banner(text: limitText, danger: false)
                }
                headerCard
                actionArea
            }
            .padding(16)
        }
    }

    private var banText: String {
        let value = (preview?.banReason ?? group.banReason ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value
    }

    private var limitText: String {
        let limit = preview?.displayLimit ?? group.effectiveMemberLimitValue
        let count = preview?.memberCount ?? group.memberCount ?? 0
        if limit > 0 {
            return "群人数已达上限（\(count)/\(limit)），暂时无法加入"
        }
        return "群人数已达上限，暂时无法加入"
    }

    private func banner(text: String, danger: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: danger
                  ? "exclamationmark.triangle.fill"
                  : "person.3.fill")
                .font(.system(size: 14, weight: .semibold))
            Text(text)
                .font(.system(size: 12))
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundColor(danger ? OCTheme.danger : OCTheme.warning)
        .padding(12)
        .background(danger ? OCTheme.dangerSoftFill : OCTheme.gold.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var headerCard: some View {
        VStack(spacing: 12) {
            OCAvatar(
                url: group.avatar,
                size: 84,
                corner: 24,
                name: displayName,
                isGroup: true
            )
            HStack(spacing: 6) {
                Text(displayName)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if group.hasPretty {
                    OCTag(text: "靓号", colors: [OCTheme.groupPretty, OCTheme.groupPretty])
                }
            }
            HStack(spacing: 10) {
                if let no = group.groupNo, !no.isEmpty {
                    Text("群号 \(no)")
                }
                Text("·")
                Text(GroupText.memberCount(preview?.memberCount ?? group.memberCount ?? 0))
            }
            .font(.system(size: 12))
            .foregroundColor(OCTheme.secondaryText)

            if !descriptionText.isEmpty {
                Text(descriptionText)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }

            if needApproval {
                HStack(spacing: 5) {
                    Image(systemName: "person.badge.shield.checkmark")
                        .font(.system(size: 11, weight: .semibold))
                    Text("该群开启了进群验证")
                        .font(.system(size: 11))
                }
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(OCTheme.fieldBackground)
                .clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .ocCardStyle()
    }

    private var descriptionText: String {
        (group.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewBuilder
    private var actionArea: some View {
        if banned {
            disabledButton("群聊已被封禁")
        } else if limitReached {
            disabledButton("群人数已满")
        } else if pending {
            VStack(spacing: 8) {
                disabledButton("已提交申请，等待处理")
                Text("群主或管理员处理后会收到通知")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
        } else if needApproval {
            OCPrimaryButton(
                title: "申请加入",
                loading: applying,
                enabled: !applying
            ) {
                applyMessage = ""
                showApplyAlert = true
            }
        } else {
            OCPrimaryButton(
                title: "加入群聊",
                loading: joining,
                enabled: !joining,
                action: joinDirectly
            )
        }
    }

    private func disabledButton(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(OCTheme.fieldBackground)
            .clipShape(Capsule())
    }

    private func apply() {
        guard !applying, !pending else { return }
        applying = true
        let message = applyMessage
        Task {
            do {
                _ = try await GroupService.requestJoin(groupId, message: message)
                pending = true
                showApplyAlert = false
                app.showToast("申请已发送，等待群主或管理员处理")
            } catch {
                handle(error: error)
            }
            applying = false
        }
    }

    private func joinDirectly() {
        guard !joining else { return }
        joining = true
        Task {
            do {
                let response = try await GroupService.join(groupId)
                if let conversation = response.conversation {
                    app.upsertConversation(conversation)
                }
                await app.refreshConversations()
                app.showToast("已加入群聊")
                dismiss()
            } catch {
                handle(error: error)
            }
            joining = false
        }
    }

    private func handle(error: Error) {
        if let apiError = error as? APIClientError {
            switch apiError.code {
            case "REQUEST_EXISTS":
                pending = true
                app.showToast("已提交过进群申请，请等待处理")
                return
            case "ALREADY_MEMBER":
                app.showToast("你已经是该群成员")
                dismiss()
                return
            case "GROUP_JOIN_OPEN":
                joinDirectly()
                return
            case "GROUP_APPROVAL_REQUIRED":
                app.showToast("该群开启了进群验证，请提交申请")
                return
            default:
                break
            }
        }
        app.showToast(OCPageError.text(of: error))
    }

    private func load(force: Bool = false) async {
        if !force, preview != nil { return }
        if preview == nil { loading = true }
        do {
            preview = try await GroupService.preview(groupId)
            errorText = nil
        } catch {
            if preview == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }
}
