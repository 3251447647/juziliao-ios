import SwiftUI

/// 评论面板：查看全部评论、回复、删除自己的评论 / 自己动态下的评论。
/// 评论面板入参：带出被回复的评论，避免点「回复」后变成发新评论。
struct MomentCommentTarget: Identifiable {
    let moment: Moment
    let reply: MomentComment?
    var id: String { "\(moment.id)-\(reply?.id ?? 0)" }
}

struct MomentCommentSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let moment: Moment
    let onChanged: (Moment) -> Void

    @State private var comments: [MomentComment]
    @State private var draft = ""
    @State private var replyTarget: MomentComment?
    @State private var pendingDelete: MomentComment?
    @State private var submitting = false
    @State private var deleting = false

    private let maxLength = 500

    init(moment: Moment, initialReply: MomentComment? = nil, onChanged: @escaping (Moment) -> Void) {
        self.moment = moment
        self.onChanged = onChanged
        _comments = State(initialValue: moment.comments)
        _replyTarget = State(initialValue: initialReply)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                commentList
                inputBar
            }
            .background(OCTheme.background)
            .navigationTitle("评论")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .confirmationDialog(
            "删除后不可恢复，确定删除这条评论吗？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let comment = pendingDelete {
                    delete(comment)
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var commentList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if comments.isEmpty {
                    OCEmptyState(
                        icon: "bubble.right",
                        title: "还没有评论",
                        subtitle: "说点什么，和好友互动一下"
                    )
                } else {
                    ForEach(comments) { comment in
                        commentRow(comment)
                    }
                }
            }
            .padding(16)
        }
    }

    private func commentRow(_ comment: MomentComment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            OCAvatar(
                url: comment.user?.avatar,
                size: 32,
                corner: 10,
                name: comment.user?.displayName ?? ""
            )
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.user?.displayName ?? "好友")
                        .font(.system(size: 13, weight: .semibold))
                        .ocNameStyle(
                            vipLevel: comment.user?.effectiveVipLevel ?? 0,
                            pretty: comment.user?.isPretty ?? false
                        )
                    Text(TimeText.relative(comment.createdAt))
                        .font(.system(size: 10))
                        .foregroundColor(OCTheme.tertiaryText)
                    Spacer(minLength: 6)
                    if canDelete(comment) {
                        Menu {
                            Button(role: .destructive) {
                                pendingDelete = comment
                            } label: {
                                Label("删除评论", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(OCTheme.tertiaryText)
                                .frame(width: 24, height: 20)
                                .contentShape(Rectangle())
                        }
                    }
                }
                Text(comment.text)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let reply = comment.replyToUser, !reply.displayName.isEmpty {
                    Text("回复 \(reply.displayName)")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                }
                Button("回复") {
                    replyTarget = comment
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(OCTheme.primary)
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var inputBar: some View {
        VStack(spacing: 8) {
            if let replyTarget {
                HStack(spacing: 6) {
                    Text("回复 \(replyTarget.user?.displayName ?? "好友")")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                    Spacer(minLength: 6)
                    Button {
                        self.replyTarget = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.tertiaryText)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
            }

            HStack(spacing: 8) {
                OCInputField(
                    placeholder: replyTarget == nil ? "写评论…" : "回复…",
                    text: $draft,
                    submitLabel: .send,
                    onSubmit: submit
                )
                .onChange(of: draft) { value in
                    draft = clampedText(value)
                }

                Button(action: submit) {
                    ZStack {
                        Circle()
                            .fill(canSubmit ? OCTheme.primary : OCTheme.tertiaryText.opacity(0.5))
                            .frame(width: 40, height: 40)
                        if submitting {
                            ProgressView().tint(.white).scaleEffect(0.7)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .accessibilityLabel("发送评论")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(OCTheme.card)
    }

    private var canSubmit: Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && !submitting && !deleting
    }

    private func clampedText(_ value: String) -> String {
        // 服务端按 Unicode 码点计数，用 utf16 会把 emoji 算 2 且可能切断代理对。
        guard value.unicodeScalars.count > maxLength else { return value }
        let scalars = value.unicodeScalars.prefix(maxLength)
        return String(String.UnicodeScalarView(scalars))
    }

    private func canDelete(_ comment: MomentComment) -> Bool {
        let meId = app.me?.id ?? 0
        return comment.user?.id == meId || moment.user?.id == meId
    }

    private func submit() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !submitting else { return }
        submitting = true
        var payload: APIClient.JSONBody = ["text": text]
        if let replyTarget {
            payload["replyToCommentId"] = replyTarget.id
        }
        Task {
            do {
                let response: MomentCommentResponse = try await APIClient.shared.post(
                    Endpoints.Path.momentComments(moment.id),
                    body: payload
                )
                comments.append(response.comment)
                draft = ""
                self.replyTarget = nil
                notifyChanged()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }

    private func delete(_ comment: MomentComment) {
        guard !deleting else { return }
        pendingDelete = nil
        deleting = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    "\(Endpoints.Path.momentComments(moment.id))/\(comment.id)"
                )
                comments.removeAll { $0.id == comment.id }
                if replyTarget?.id == comment.id {
                    replyTarget = nil
                }
                notifyChanged()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            deleting = false
        }
    }

    private func notifyChanged() {
        var updated = moment
        updated.comments = comments
        onChanged(updated)
    }
}
