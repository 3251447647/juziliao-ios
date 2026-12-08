import SwiftUI

/// 封禁页：展示封禁原因/时间、申诉提交与申诉状态，只保留退出登录。
/// 由 RootView 在 `app.isBanned` 时全屏接管（需要主工程接线）。
struct BanView: View {
    @EnvironmentObject private var app: AppState

    @State private var appeal: AppealInfo?
    @State private var banReason: String = ""
    @State private var bannedAt: Int64 = 0
    @State private var draft: String = ""
    @State private var loading = true
    @State private var submitting = false
    @State private var loggingOut = false

    private let minLength = 5
    private let maxLength = 500

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                hero
                reasonCard
                appealCard
                logoutButton
            }
            .padding(.horizontal, 20)
            .padding(.top, 42)
            .padding(.bottom, 28)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .task { await load() }
        .toolbar(.hidden, for: .tabBar)
    }

    private var hero: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(OCTheme.dangerSoftFill)
                    .frame(width: 76, height: 76)
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundColor(OCTheme.danger)
            }
            Text("账号已被封禁")
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(OCTheme.text)
            Text("该账号暂时无法使用聊天等功能，可提交申诉等待人工复核。")
                .font(.system(size: 12.5))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 6)
    }

    private var reasonCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("封禁原因")
                .font(.system(size: 11.5))
                .foregroundColor(OCTheme.secondaryText)
            Text(reasonText)
                .font(.system(size: 14.5))
                .foregroundColor(OCTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            if bannedAt > 0 {
                OCDivider(inset: 0)
                HStack(spacing: 8) {
                    Text("封禁时间")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer(minLength: 8)
                    Text(TimeText.feed(bannedAt))
                        .font(.system(size: 12.5))
                        .foregroundColor(OCTheme.text)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ocCardStyle()
    }

    private var appealCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("账号申诉")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                if let appeal {
                    Text(statusBadge(appeal))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(statusColor(appeal))
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(statusColor(appeal).opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            if loading {
                OCLoadingView(text: "正在加载申诉进度…")
            } else {
                if let appeal, let response = trimmed(appeal.adminResponse), !response.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("处理回复")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                        Text(response)
                            .font(.system(size: 12.5))
                            .foregroundColor(OCTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let appeal, appeal.status == "pending" {
                    Text("申诉内容：\(appeal.reason)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("请耐心等待人工复核，处理结果不会自动解封，届时重新登录即可确认状态。")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let appeal, appeal.status == "approved" {
                    Text("申诉已通过，请退出登录后重新登录。")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.success)
                } else {
                    if appeal?.status == "rejected" {
                        Text("申诉未通过，可修改理由后再次提交（被拒后 10 分钟内不能重复提交）。")
                            .font(.system(size: 11.5))
                            .foregroundColor(OCTheme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("请说明情况（\(minLength)–\(maxLength) 字），我们会尽快复核。")
                            .font(.system(size: 11.5))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    appealEditor
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ocCardStyle()
    }

    private var appealEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("请输入申诉理由")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.tertiaryText)
                        .padding(.top, 10)
                        .padding(.leading, 6)
                }
                TextEditor(text: $draft)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 110)
                    .onChange(of: draft) { value in
                        draft = clampedText(value)
                    }
            }
            .padding(8)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text("\(draft.utf16.count)/\(maxLength)")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .trailing)

            OCPrimaryButton(
                title: "提交申诉",
                loading: submitting,
                enabled: canSubmit,
                action: submit
            )
        }
    }

    private var logoutButton: some View {
        Button {
            guard !loggingOut else { return }
            loggingOut = true
            Task {
                await app.logout()
                loggingOut = false
            }
        } label: {
            Text(loggingOut ? "退出中…" : "退出登录")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
        }
        .buttonStyle(.plain)
        .disabled(loggingOut)
    }

    private var reasonText: String {
        let value = trimmed(banReason)
        if let value, !value.isEmpty { return value }
        let local = trimmed(app.me?.banReason)
        if let local, !local.isEmpty { return local }
        return "违反社区规范"
    }

    private var canSubmit: Bool {
        let text = trimmed(draft) ?? ""
        let units = text.utf16.count
        return !submitting && units >= minLength && units <= maxLength
    }

    private func statusBadge(_ appeal: AppealInfo) -> String {
        switch appeal.status {
        case "pending": return "处理中"
        case "approved": return "已通过"
        case "rejected": return "未通过"
        default: return "已提交"
        }
    }

    private func statusColor(_ appeal: AppealInfo) -> Color {
        switch appeal.status {
        case "pending": return OCTheme.warning
        case "approved": return OCTheme.success
        case "rejected": return OCTheme.danger
        default: return OCTheme.secondaryText
        }
    }

    private func load() async {
        await app.refreshMe()
        do {
            let payload: AppealPayload = try await APIClient.shared.get("/me/appeal")
            appeal = payload.appeal
            if let reason = trimmed(payload.banReason), !reason.isEmpty {
                banReason = reason
            }
            if payload.bannedAt > 0 {
                bannedAt = payload.bannedAt
            }
            if bannedAt == 0, let local = app.me?.bannedAt, local > 0 {
                bannedAt = local
            }
            if banReason.isEmpty, let local = app.me?.banReason {
                banReason = local
            }
        } catch {
            if let local = app.me?.banReason, !local.isEmpty {
                banReason = local
            }
            if let local = app.me?.bannedAt, local > 0 {
                bannedAt = local
            }
        }
        loading = false
    }

    private func submit() {
        let reason = trimmed(draft) ?? ""
        guard canSubmit else { return }
        submitting = true
        Task {
            do {
                let response: AppealSubmitResponse = try await APIClient.shared.post(
                    "/me/appeal",
                    body: ["reason": reason]
                )
                appeal = response.appeal
                draft = ""
                app.showToast("申诉已提交，请等待处理")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }

    private func clampedText(_ value: String) -> String {
        guard value.utf16.count > maxLength else { return value }
        let units = value.utf16.prefix(maxLength)
        return String(decoding: Array(units), as: UTF16.self)
    }

    private func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 申诉接口模型

struct AppealInfo: Decodable {
    var id: Int = 0
    var reason: String = ""
    var status: String = ""
    var adminResponse: String = ""
    var createdAt: Int64 = 0
    var handledAt: Int64?

    var isPending: Bool { status == "pending" }

    private enum CodingKeys: String, CodingKey {
        case id, reason, status, adminResponse, createdAt, handledAt
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? ""
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        adminResponse = (try? c.decodeIfPresent(String.self, forKey: .adminResponse)) ?? ""
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt)) ?? 0
        handledAt = try? c.decodeIfPresent(Int64.self, forKey: .handledAt)
    }
}

struct AppealPayload: Decodable {
    var appeal: AppealInfo?
    var status: String = ""
    var banReason: String = ""
    var bannedAt: Int64 = 0

    private enum CodingKeys: String, CodingKey { case appeal, status, banReason, bannedAt }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        appeal = try? c.decodeIfPresent(AppealInfo.self, forKey: .appeal)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        banReason = (try? c.decodeIfPresent(String.self, forKey: .banReason)) ?? ""
        bannedAt = (try? c.decodeIfPresent(Int64.self, forKey: .bannedAt)) ?? 0
    }
}

struct AppealSubmitResponse: Decodable {
    var appeal: AppealInfo?

    private enum CodingKeys: String, CodingKey { case appeal }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        appeal = try? c.decodeIfPresent(AppealInfo.self, forKey: .appeal)
    }
}
