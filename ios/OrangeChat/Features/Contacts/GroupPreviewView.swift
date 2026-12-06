import SwiftUI
import Foundation
import UIKit

@MainActor
struct GroupPreviewView: View {
    let group: GroupSummary

    @EnvironmentObject private var app: AppState

    @State private var isMember: Bool
    @State private var requestPending: Bool
    @State private var message = ""
    @State private var applying = false
    @State private var directJoining = false
    /// 服务端返回需审核（403 GROUP_APPROVAL_REQUIRED）时回退到申请流程。
    @State private var forceApproval = false
    @State private var conversation: Conversation?
    @State private var showChat = false
    /// 非成员可访问的群预览状态：封禁 / 人数上限。接口失败时保持 nil，静默降级。
    @State private var preview: GroupPreviewResponse?

    init(group: GroupSummary) {
        self.group = group
        _isMember = State(initialValue: group.isMember ?? false)
        _requestPending = State(initialValue: group.requestPending ?? false)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard.ocCardStyle()

                descriptionCard

                if preview?.isBanned == true {
                    statusBanner(
                        icon: "hand.raised.fill",
                        title: "群聊已被封禁",
                        detail: preview?.banReasonText ?? "违反平台规范"
                    )
                }

                if preview?.isMemberLimitExceeded == true {
                    statusBanner(
                        icon: "person.2.fill",
                        title: "群人数已达上限",
                        detail: preview?.memberLimitText ?? "群成员已满，暂时无法加入"
                    )
                }

                if let conversation {
                    NavigationLink(destination: ChatScreen(conversation: conversation)) {
                        Text("进入群聊")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(OCTheme.gradient)
                            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else if isMember {
                    Button {
                        openGroupChat()
                    } label: {
                        Text("进入群聊")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(OCTheme.gradient)
                            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else if requestPending {
                    Text("已提交申请，等待群主或管理员处理")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                } else {
                    applyCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.bottom, 30)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("群资料")
        .ocHidesTabBar()
        .onAppear {
            conversation = app.conversations.first(where: { $0.groupId == group.id })
        }
        .task {
            await loadPreview()
        }
        .navigationDestination(isPresented: $showChat) {
            if let conversation {
                ChatScreen(conversation: conversation)
            }
        }
    }

    private var headerCard: some View {
        VStack(spacing: 10) {
            OCAvatar(
                url: group.avatar,
                size: 80,
                corner: 18,
                name: group.name,
                isGroup: true,
                pretty: group.hasPretty
            )
            HStack(spacing: 6) {
                Text(group.name)
                    .font(.system(size: 20, weight: .semibold))
                    .ocGroupNameStyle(pretty: group.hasPretty)
                    .lineLimit(1)
                if group.hasPretty {
                    OCGroupPrettyBadge()
                }
            }
            Text(memberCountText)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            HStack(spacing: 5) {
                Text("群号 \(group.groupNumber)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(OCTheme.secondaryText)
                Button {
                    UIPasteboard.general.string = group.groupNumber
                    app.showToast("群号已复制")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
    }

    private var applyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(requiresApproval ? "申请加入群聊" : "加入群聊")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(OCTheme.text)
            if requiresApproval {
                TextField("申请留言（可选）", text: $message)
                    .font(.system(size: 14))
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(OCTheme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text("该群无需验证，点击后直接加入")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Button {
                if requiresApproval {
                    apply()
                } else {
                    joinDirectly()
                }
            } label: {
                Text(buttonBusy ? "处理中…" : applyButtonTitle)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(OCTheme.gradient)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .opacity(buttonBusy || !canApply ? 0.6 : 1)
            }
            .buttonStyle(.plain)
            .disabled(buttonBusy || !canApply)
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private var descriptionCard: some View {
        let previewText = preview?.group.descriptionText ?? ""
        let text = previewText.isEmpty ? group.descriptionText : previewText
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
                Text("群简介")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
            }
            Text(text.isEmpty ? "暂无群简介" : text)
                .font(.system(size: 13))
                .foregroundColor(text.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private var memberCountText: String {
        let count = preview?.resolvedMemberCount ?? group.memberCount ?? 0
        return "\(count) 位成员"
    }

    /// 是否需要进群审核：预览接口返false 才可直接加入；
    /// 预览未加载 / 加载失败时按需审核处理，避免误触直接加入。
    private var requiresApproval: Bool {
        if forceApproval { return true }
        guard let preview else { return true }
        return preview.group.joinApprovalRequired
    }

    private var buttonBusy: Bool { applying || directJoining }

    private var canApply: Bool {
        guard let preview else { return true }
        return !preview.isBanned && !preview.isMemberLimitExceeded
    }

    private var applyButtonTitle: String {
        if preview?.isBanned == true { return "该群已被封禁" }
        if preview?.isMemberLimitExceeded == true { return "群人数已达上限" }
        return requiresApproval ? "申请加入" : "加入群聊"
    }

    private func statusBanner(icon: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.danger)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.danger)
                Spacer(minLength: 0)
            }
            Text(detail)
                .font(.system(size: 12.5))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.dangerSoftFill)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func loadPreview() async {
        do {
            preview = try await APIClient.shared.fetchGroupPreview(groupId: group.id)
        } catch {
            // 预览接口 404 / 网络异常时保持原有展示，不弹错误。
        }
    }

    private func apply() {
        guard !applying else { return }
        applying = true
        Task {
            do {
                let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
                let _: EmptyResponse = try await APIClient.shared.applyGroupJoin(
                    groupId: group.id,
                    message: text.isEmpty ? nil : text
                )
                requestPending = true
                app.showToast("申请已提交")
            } catch let error as ApiError {
                switch error.code {
                case "ALREADY_MEMBER":
                    isMember = true
                case "REQUEST_EXISTS":
                    requestPending = true
                default:
                    app.showToast(error.message)
                }
            } catch {
                app.showToast("网络异常，请稍后重试")
            }
            applying = false
        }
    }

    private func joinDirectly() {
        guard !directJoining else { return }
        directJoining = true
        Task {
            defer { directJoining = false }
            do {
                let response = try await APIClient.shared.joinGroup(groupId: group.id)
                isMember = true
                requestPending = false
                forceApproval = false
                conversation = response.conversation
                await app.refreshConversations()
                if conversation == nil {
                    conversation = app.conversations.first(where: { $0.groupId == group.id })
                }
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["groupId": group.id]
                )
                app.showToast("已加入群聊")
                if conversation != nil {
                    showChat = true
                }
            } catch let error as ApiError {
                switch error.code {
                case "GROUP_APPROVAL_REQUIRED":
                    forceApproval = true
                    app.showToast("该群需要验证，请提交申请")
                case "ALREADY_MEMBER":
                    isMember = true
                    openGroupChat()
                default:
                    app.showToast(error.message)
                }
            } catch {
                app.showToast("网络异常，请稍后重试")
            }
        }
    }

    private func openGroupChat() {
        Task {
            await app.refreshConversations()
            if let found = app.conversations.first(where: { $0.groupId == group.id }) {
                conversation = found
                showChat = true
            } else {
                app.showToast("请从首页进入群聊")
            }
        }
    }
}
