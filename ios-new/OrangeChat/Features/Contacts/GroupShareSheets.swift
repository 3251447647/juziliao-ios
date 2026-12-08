import SwiftUI

// MARK: - 群名片分享

/// Android `ShareGroupDialog`：多选好友 → POST /groups/{id}/share，
/// 结果以「已分享给 N 位好友，X 分享失败」提示。上限取 /config/public 的 groupShareMaxCount。
struct ShareGroupSheet: View {
    @EnvironmentObject private var app: AppState
    let groupId: Int
    let detail: GroupDetailResponse

    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<Int>()
    @State private var sending = false
    @State private var maxCount = 10
    @State private var loaded = false

    private var friends: [Friend] {
        app.friends
    }

    private var shareText: String {
        let group = detail.group
        let number = (group.groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "群聊「\(group.displayName)」\(number.isEmpty ? "" : "（群号 \(number)）")，来橘子聊一起聊吧"
    }

    var body: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .onTapGesture { if !sending { dismiss() } }
            VStack(alignment: .leading, spacing: 0) {
                Text("分享群名片")
                    .font(OCFont.bold(18))
                    .foregroundColor(OCTheme.text)
                Text("选择好友，群名片会以卡片消息发送给对方")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 4)

                if friends.isEmpty {
                    Text("还没有可分享的好友")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(friends) { friend in
                                Button {
                                    toggle(friend.user.id)
                                } label: {
                                    HStack(spacing: 10) {
                                        OCAvatar(
                                            url: friend.user.avatar,
                                            size: 36,
                                            corner: 11,
                                            name: friend.displayName
                                        )
                                        Text(friend.displayName)
                                            .font(OCFont.regular(14))
                                            .foregroundColor(OCTheme.text)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        Image(
                                            systemName: selected.contains(friend.user.id)
                                                ? "checkmark.circle.fill"
                                                : "circle"
                                        )
                                        .font(OCFont.regular(20))
                                        .foregroundColor(
                                            selected.contains(friend.user.id)
                                                ? OCTheme.orange
                                                : OCTheme.secondaryText
                                        )
                                    }
                                    .padding(.vertical, 8)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 280)
                    .padding(.top, 8)
                }

                HStack(spacing: 9) {
                    Button {
                        UIPasteboard.general.string = shareText
                        app.showToast("分享文案已复制")
                    } label: {
                        Text("复制文案")
                            .font(OCFont.semibold(14))
                            .foregroundColor(OCTheme.orangeDeep)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(OCTheme.orangeSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        share()
                    } label: {
                        Text(sending ? "分享中…" : "分享给 \(selected.count) 位好友")
                            .font(OCFont.semibold(14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(OCTheme.gradient)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(selected.isEmpty || sending)
                    .opacity(selected.isEmpty ? 0.5 : 1)
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 32)
        }
        .task {
            guard !loaded else { return }
            loaded = true
            if let config: PublicConfigResponse = try? await APIClient.shared.get(Endpoints.Path.config) {
                maxCount = min(max(config.groupShareMaxCount ?? 10, 1), 10)
            }
        }
    }

    private func toggle(_ userId: Int) {
        if selected.contains(userId) {
            selected.remove(userId)
        } else if selected.count >= maxCount {
            app.showToast("最多选择 \(maxCount) 位好友")
        } else {
            selected.insert(userId)
        }
    }

    private func share() {
        guard !selected.isEmpty, !sending else { return }
        sending = true
        Task {
            do {
                var body: APIClient.JSONBody = [:]
                body["userIds"] = Array(selected)
                let response: GroupShareResponse = try await APIClient.shared.post(
                    Endpoints.Path.groupShare(groupId),
                    body: body
                )
                let failedCount = response.failed.count
                if failedCount > 0 {
                    app.showToast("已分享给 \(response.sent) 位好友，\(failedCount) 位分享失败")
                } else {
                    app.showToast("已分享给 \(response.sent) 位好友")
                }
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            sending = false
        }
    }
}

// MARK: - 举报群聊

/// Android `ReportDialog`：提交 POST /groups/{id}/report，ALREADY_REPORTED 提示「你已经举报过了」。
struct ReportGroupSheet: View {
    @EnvironmentObject private var app: AppState
    let groupId: Int

    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var note = ""
    @State private var submitting = false
    @State private var errorText: String?

    private let reasons = ["色情低俗", "诈骗欺诈", "骚扰辱骂", "违法违规", "其他"]

    var body: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .onTapGesture { if !submitting { dismiss() } }
            OCDialogCard {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("举报群聊")
                            .font(OCFont.bold(18))
                            .foregroundColor(OCTheme.text)
                        Text("请选择举报原因，可补充说明")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.creamMuted)
                            .padding(.top, 6)

                        ForEach(reasons, id: \.self) { item in
                            Button {
                                reason = item
                            } label: {
                                HStack(spacing: 10) {
                                    ZStack {
                                        Circle()
                                            .fill(reason == item ? OCTheme.orange : Color.clear)
                                            .frame(width: 18, height: 18)
                                            .overlay(
                                                Circle().stroke(
                                                    reason == item ? Color.clear : OCTheme.separator,
                                                    lineWidth: 1.5
                                                )
                                            )
                                        if reason == item {
                                            Image(systemName: "checkmark")
                                                .font(OCFont.bold(11))
                                                .foregroundColor(.white)
                                        }
                                    }
                                    Text(item)
                                        .font(reason == item ? OCFont.semibold(15) : OCFont.regular(15))
                                        .foregroundColor(OCTheme.text)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 4)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(submitting)
                        }

                        TextField("补充说明（选填，最多 200 字）", text: $note, axis: .vertical)
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(3...5)
                            .padding(10)
                            .background(OCTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(OCTheme.separator, lineWidth: 1)
                            )
                            .onChange(of: note) { value in
                                if value.count > 200 { note = String(value.prefix(200)) }
                            }
                            .padding(.top, 8)

                        if let errorText {
                            Text(errorText)
                                .font(OCFont.regular(12))
                                .foregroundColor(OCTheme.danger)
                                .padding(.top, 8)
                        }

                        HStack(spacing: 10) {
                            Spacer(minLength: 0)
                            OCDialogActionButton(title: "取消", action: { if !submitting { dismiss() } })
                            OCDialogActionButton(
                                title: "提交举报",
                                primary: true,
                                danger: true,
                                enabled: !reason.isEmpty && !submitting,
                                action: submit
                            )
                        }
                        .padding(.top, 18)
                    }
                }
                .frame(maxHeight: 520)
            }
        }
    }

    private func submit() {
        guard !reason.isEmpty, !submitting else { return }
        submitting = true
        errorText = nil
        Task {
            do {
                var body: APIClient.JSONBody = [:]
                body["reason"] = reason
                body["detail"] = note.trimmingCharacters(in: .whitespacesAndNewlines)
                let _: EmptyResponse = try await APIClient.shared.post(
                    Endpoints.Path.groupReport(groupId),
                    body: body
                )
                app.showToast("已提交，我们会尽快处理")
                dismiss()
            } catch {
                let apiError = error as? APIClientError
                if apiError?.code == "ALREADY_REPORTED" {
                    app.showToast("你已经举报过了")
                    dismiss()
                } else {
                    errorText = OCPageError.text(of: error)
                }
            }
            submitting = false
        }
    }
}

// MARK: - 接口模型

struct GroupShareResponse: Decodable {
    var sent: Int = 0
    var failed: [Int] = []

    private enum CodingKeys: String, CodingKey { case sent, failed }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        sent = (try? c.decodeIfPresent(Int.self, forKey: .sent)) ?? 0
        failed = (try? c.decodeIfPresent([Int].self, forKey: .failed)) ?? []
    }
}

/// /config/public：顶层直接带 groupShareMaxCount（服务端 buildPublicConfig 把它放在第一层）。
struct PublicConfigResponse: Decodable {
    var groupShareMaxCount: Int?

    private enum CodingKeys: String, CodingKey { case groupShareMaxCount }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        groupShareMaxCount = (try? c.decodeIfPresent(Int.self, forKey: .groupShareMaxCount)) ?? nil
    }
}
