import SwiftUI

/// 申请加群：未加入的用户查看群资料并提交进群申请 / 直接加入。
/// 版式对齐 `GroupApplyScreen.kt`：主卡圆角 16、72 头像（圆角 20）、简介 10 圆角浅底块。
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
    @State private var showApplyDialog = false

    private var group: Group { preview?.group ?? Group() }
    private var banned: Bool { preview?.banned ?? group.isBanned }
    private var limitReached: Bool { preview?.limitReached ?? false }
    private var needApproval: Bool { preview?.group.joinApprovalRequired ?? true }
    private var displayName: String { group.displayName }
    private var prettyNumber: String { group.hasPretty ? group.prettyNumber : "" }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("群聊资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task {
                pending = initialPending || (preview?.requestPending ?? false)
                await load()
            }
            .overlay {
                if showApplyDialog {
                    OCInputOverlay(
                        title: "申请加入群聊",
                        placeholder: "填写申请留言",
                        initialValue: "我想加入群聊",
                        confirmText: "发送申请",
                        maxLength: 100,
                        onConfirm: { message in
                            showApplyDialog = false
                            apply(message)
                        },
                        onDismiss: { showApplyDialog = false }
                    )
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && preview == nil {
            OCLoadingView()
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
            VStack(spacing: 0) {
                if banned {
                    banner(
                        text: "群聊已被封禁："
                            + (banReason.isEmpty ? "违反社区规范" : banReason),
                        danger: true
                    )
                }
                if limitReached {
                    banner(text: limitText, danger: false)
                }
                headerCard
                    .padding(14)
            }
        }
    }

    private var banReason: String {
        let value = (preview?.banReason ?? group.banReason ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value
    }

    private var displayCount: Int {
        preview?.memberCount ?? group.memberCount ?? 0
    }

    private var displayLimit: Int {
        preview?.displayLimit ?? group.effectiveMemberLimitValue
    }

    private var limitText: String {
        if displayLimit > 0 {
            return "群主会员已到期，群人数已达上限（\(displayCount)/\(displayLimit)）"
        }
        return "群主会员已到期，群人数已达上限"
    }

    private func banner(text: String, danger: Bool) -> some View {
        Text(text)
            .font(OCFont.regular(11.5))
            .foregroundColor(danger ? OCTheme.danger : OCTheme.orangeDeep)
            .lineSpacing(5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(danger ? OCTheme.danger.opacity(0.1) : OCTheme.orangeSoft)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
    }

    private var headerCard: some View {
        VStack(spacing: 0) {
            OCAvatar(
                url: group.avatar,
                size: 72,
                corner: 20,
                name: displayName,
                isGroup: true,
                pretty: group.hasPretty
            )
            HStack(spacing: 5) {
                Text(displayName)
                    .font(OCFont.bold(18))
                    .foregroundColor(group.hasPretty ? OCTheme.groupPretty : OCTheme.text)
                    .lineLimit(1)
                if group.hasPretty {
                    OCGroupPrettyTag()
                }
            }
            .padding(.top, 12)

            Text(
                displayLimit > 0
                    ? "\(displayCount) 位成员 / 上限 \(displayLimit)"
                    : "\(displayCount) 位成员"
            )
            .font(OCFont.regular(12))
            .foregroundColor(OCTheme.secondaryText)
            .padding(.top, 6)

            Text(descriptionText)
                .font(OCFont.regular(12))
                .foregroundColor(
                    descriptionText == "暂无群简介"
                        ? OCTheme.secondaryText.opacity(0.7)
                        : OCTheme.text
                )
                .lineSpacing(5)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(OCTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.top, 14)

            actionArea
                .padding(.top, 18)

            HStack(spacing: 5) {
                Image(systemName: "person.badge.plus")
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.orange)
                Text(needApproval ? "申请通过后即可查看群聊与群成员" : "加入后即可查看群聊与群成员")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.top, 8)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var descriptionText: String {
        let value = (group.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "暂无群简介" : value
    }

    @ViewBuilder
    private var actionArea: some View {
        if banned {
            disabledButton("群聊已被封禁")
        } else if limitReached {
            disabledButton("群人数已达上限，暂时无法加入")
        } else if pending {
            disabledButton("等待群主或管理员验证")
        } else if needApproval {
            OCPrimaryButton(
                title: "申请加入群聊",
                loading: applying,
                enabled: !applying
            ) {
                showApplyDialog = true
            }
            Text("该群需要验证，申请通过后即可加入")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 8)
        } else {
            OCPrimaryButton(
                title: "加入群聊",
                loading: joining,
                enabled: !joining,
                action: joinDirectly
            )
            Text("该群无需验证，点击即可加入")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 8)
        }
    }

    private func disabledButton(_ title: String) -> some View {
        Text(title)
            .font(OCFont.regular(15))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(OCTheme.background)
            .clipShape(Capsule())
    }

    // MARK: 业务

    private func apply(_ message: String) {
        guard !applying, !pending else { return }
        applying = true
        Task {
            do {
                _ = try await GroupService.requestJoin(groupId, message: message)
                pending = true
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
                GroupEvents.changed(groupId)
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
            let value: GroupPreviewResponse = try await GroupService.preview(groupId)
            preview = value
            if value.requestPending {
                pending = true
            }
            errorText = nil
        } catch {
            if preview == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }
}
