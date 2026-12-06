import SwiftUI
import Foundation

/// 封禁账号的唯一入口页：展示原因/时间，提交并查看申诉，保留退出登录。
@MainActor
struct BanView: View {
    @EnvironmentObject private var app: AppState

    @State private var appeal: BanAppeal?
    @State private var reason = ""
    @State private var loadingAppeal = true
    @State private var loadFailed = false
    @State private var submitting = false
    @State private var submitError: String?
    @State private var showLogoutConfirm = false
    @State private var loggingOut = false

    private var trimmedReason: String {
        reason.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var reasonValid: Bool {
        (5...500).contains(trimmedReason.count)
    }

    private var appealPending: Bool {
        (appeal?.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "pending"
    }

    /// 仅有「审核中」的申诉时禁止重复提交；已拒绝后可再次申诉（服务端有冷却限制）。
    private var canSubmit: Bool {
        !appealPending && reasonValid && !submitting && !loadingAppeal
    }

    private var banReasonText: String {
        let text = (app.me?.banReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "你的账号因违反社区规范已被限制使用。" : text
    }

    private var bannedAtText: String? {
        guard let bannedAt = app.me?.bannedAt, bannedAt > 0 else { return nil }
        return TimeText.messageSeparator(bannedAt)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                headerCard

                if loadingAppeal {
                    OCSectionCard {
                        HStack(spacing: 10) {
                            ProgressView()
                                .scaleEffect(0.8)
                            Text("正在查询申诉状态…")
                                .font(.system(size: 13))
                                .foregroundColor(OCTheme.secondaryText)
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                    }
                    .padding(.horizontal, 16)
                } else {
                    if let appeal {
                        appealCard(appeal)
                            .padding(.horizontal, 16)
                        if !appealPending {
                            formCard
                                .padding(.horizontal, 16)
                                .padding(.top, 14)
                        }
                    } else {
                        formCard
                            .padding(.horizontal, 16)
                    }
                    if loadFailed {
                        Button {
                            Task { await loadAppeal() }
                        } label: {
                            Text("重新查询申诉状态")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(OCTheme.primary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(OCTheme.card)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                    }
                }

                Text(appealPending
                    ? "如对处理结果有异议，可提交申诉；审核结果会展示在本页面，请勿重复提交。"
                    : "如对处理结果有异议，可在本页面提交申诉，审核结果会展示在这里。")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 26)

                Button {
                    showLogoutConfirm = true
                } label: {
                    Text(loggingOut ? "退出中…" : "退出登录")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.danger)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(loggingOut)
                .padding(.horizontal, 16)

                Spacer(minLength: 24)
            }
            .padding(.top, 24)
            .padding(.bottom, 36)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .task {
            await app.refreshMeFromServer()
            await loadAppeal()
        }
        .alert("退出登录", isPresented: $showLogoutConfirm) {
            Button("退出", role: .destructive) {
                performLogout()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后需要重新登录才能查看申诉结果，本机账号列表不会清空。")
        }
    }

    private var headerCard: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(OCTheme.dangerSoftFill)
                    .frame(width: 68, height: 68)
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundColor(OCTheme.danger)
            }

            Text("账号已被禁用")
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(OCTheme.text)

            VStack(alignment: .leading, spacing: 6) {
                Text("封禁原因")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Text(banReasonText)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let bannedAtText {
                    Text("封禁时间：\(bannedAtText)")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(OCTheme.dangerSoftFill)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .padding(.horizontal, 16)
    }

    private func appealCard(_ appeal: BanAppeal) -> some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("申诉状态")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    Text(appeal.statusText)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(statusColor(appeal.status))
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(statusColor(appeal.status).opacity(0.12))
                        .clipShape(Capsule())
                }

                if let submittedAt = appeal.submittedAt {
                    Text("提交时间：\(TimeText.messageSeparator(submittedAt))")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                }

                if let text = appeal.reason?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("申诉内容")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        Text(text)
                            .font(.system(size: 13.5))
                            .foregroundColor(OCTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(OCTheme.quoteFill)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                if !appeal.replyText.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("处理回复")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.goldDeep)
                        Text(appeal.replyText)
                            .font(.system(size: 13.5))
                            .foregroundColor(OCTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(OCTheme.memberRowFill)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                Text(appealPending
                    ? "审核完成后可重新登录查看账号状态。"
                    : "如仍被限制，可在下方重新提交申诉。")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
    }

    private var formCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("提交申诉")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text("请说明账号使用情况与申诉理由，5～500 字，提交后不可修改。")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                ZStack(alignment: .topLeading) {
                    if reason.isEmpty {
                        Text("请输入申诉理由…")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.75))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 12)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $reason)
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.text)
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                        .frame(height: 132)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .onChange(of: reason) { value in
                            submitError = nil
                            if value.count > 500 {
                                reason = String(value.prefix(500))
                            }
                        }
                }
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack {
                    Text(reasonValid || reason.isEmpty ? "5～500 字" : "申诉理由需 5～500 字")
                        .font(.system(size: 11))
                        .foregroundColor(reasonValid || reason.isEmpty ? OCTheme.secondaryText : OCTheme.danger)
                    Spacer(minLength: 0)
                    Text("\(trimmedReason.count)/500")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }

                if let submitError {
                    OCFieldError(text: submitError)
                }

                OCPrimaryButton(
                    title: submitting ? "提交中…" : "提交申诉",
                    loading: submitting,
                    enabled: canSubmit
                ) {
                    submitAppeal()
                }
            }
            .padding(16)
        }
    }

    private func statusColor(_ status: String?) -> Color {
        let value = (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "approved", "passed", "accepted", "resolved", "success":
            return OCTheme.online
        case "rejected", "denied", "refused", "failed":
            return OCTheme.danger
        default:
            return OCTheme.goldDeep
        }
    }

    private func loadAppeal() async {
        loadingAppeal = true
        loadFailed = false
        do {
            appeal = try await APIClient.shared.fetchBanAppeal()
        } catch let error as ApiError {
            if case .unauthorized = error {
                loadFailed = false
            } else {
                loadFailed = true
            }
        } catch {
            loadFailed = true
        }
        loadingAppeal = false
    }

    private func submitAppeal() {
        guard canSubmit else { return }
        let text = trimmedReason
        submitError = nil
        submitting = true
        Task {
            defer { submitting = false }
            do {
                let saved = try await APIClient.shared.submitBanAppeal(reason: text)
                appeal = saved ?? BanAppeal(
                    id: nil,
                    userId: app.me?.id,
                    reason: text,
                    status: "pending",
                    reply: nil,
                    adminReply: nil,
                    result: nil,
                    bannedReason: nil,
                    createdAt: Int64(Date().timeIntervalSince1970 * 1000),
                    updatedAt: nil,
                    handledAt: nil
                )
                reason = ""
                app.showToast("申诉已提交")
            } catch let error as ApiError {
                if error.code == "APPEAL_COOLDOWN" {
                    // 冷却期直接展示服务端文案（含剩余等待时间）。
                    submitError = error.message
                } else {
                    app.showToast(error.message)
                }
            } catch {
                app.showToast("申诉提交失败，请稍后重试")
            }
        }
    }

    private func performLogout() {
        guard !loggingOut else { return }
        loggingOut = true
        Task {
            await app.logout()
            loggingOut = false
        }
    }
}
