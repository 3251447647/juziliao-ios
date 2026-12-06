import SwiftUI
import Foundation
import UIKit

@MainActor
struct ForgotPasswordView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var emailCode = ""
    @State private var password = ""
    @State private var confirmPassword = ""

    @State private var emailError: String?
    @State private var emailCodeError: String?
    @State private var passwordError: String?
    @State private var confirmError: String?
    @State private var codeInfo: String?
    @State private var loading = false
    @State private var sendingCode = false
    @State private var countdown = 0
    @State private var countdownTask: Task<Void, Never>?

    /// 配置三态：加载中不提示「未开启」，避免把未加载当成已关闭。
    private enum EmailVerificationState: Equatable {
        case loading
        case enabled
        case disabled
    }

    private var emailVerificationState: EmailVerificationState {
        guard app.publicConfig != nil else { return .loading }
        return app.publicConfig?.emailVerificationEnabled == true ? .enabled : .disabled
    }

    /// 仅当公共配置明确开启邮箱验证时允许找回。
    private var emailVerificationEnabled: Bool {
        emailVerificationState == .enabled
    }

    private var emailServiceAvailable: Bool {
        app.publicConfig?.emailVerificationAvailable != false
    }

    private var canSendCode: Bool {
        emailVerificationEnabled && emailServiceAvailable && countdown == 0 && !sendingCode
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Text("忘记密码")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(OCTheme.text)
                    Text("输入绑定邮箱并获取验证码，验证通过后可设置新密码")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 24)
                .padding(.bottom, 12)

                if emailVerificationState == .loading {
                    noticeBanner(
                        icon: "clock.fill",
                        text: "正在加载邮箱验证配置…"
                    )
                } else if emailVerificationState == .disabled {
                    noticeBanner(
                        icon: "exclamationmark.circle.fill",
                        text: "当前未开启邮箱验证，请联系客服找回密码"
                    )
                }

                VStack(spacing: 14) {
                    inputBlock(error: emailError) {
                        OCInputField(
                            placeholder: "请输入绑定邮箱",
                            text: $email,
                            keyboard: .emailAddress,
                            contentType: .emailAddress,
                            submitLabel: .next
                        )
                    }
                    .onChange(of: email) { _ in
                        emailError = nil
                    }

                    HStack(alignment: .top, spacing: 10) {
                        inputBlock(error: emailCodeError) {
                            OCInputField(
                                placeholder: "请输入验证码",
                                text: $emailCode,
                                keyboard: .numberPad,
                                contentType: .oneTimeCode,
                                submitLabel: .next
                            )
                            .onChange(of: emailCode) { value in
                                emailCodeError = nil
                                let digits = String(value.filter { $0.isNumber }.prefix(6))
                                if digits != value {
                                    emailCode = digits
                                }
                            }
                        }

                        Button {
                            sendEmailCode()
                        } label: {
                            Text(codeButtonTitle)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(canSendCode ? OCTheme.primary : OCTheme.secondaryText)
                                .frame(width: 104, height: 48)
                                .background(OCTheme.card)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(OCTheme.separator, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSendCode)
                    }

                    if let codeInfo {
                        Text(codeInfo)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.online)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }

                    if emailVerificationEnabled && !emailServiceAvailable {
                        Text("邮箱服务暂不可用，请稍后再试")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }

                    inputBlock(error: passwordError) {
                        OCInputField(
                            placeholder: "请输入新密码（6-32 位）",
                            text: $password,
                            secure: true,
                            contentType: .newPassword,
                            submitLabel: .next
                        )
                    }
                    .onChange(of: password) { value in
                        passwordError = nil
                        if value.count > 32 {
                            password = String(value.prefix(32))
                        }
                    }

                    inputBlock(error: confirmError) {
                        OCInputField(
                            placeholder: "请再次输入新密码",
                            text: $confirmPassword,
                            secure: true,
                            contentType: .newPassword,
                            submitLabel: .done,
                            onSubmit: { submit() }
                        )
                    }
                    .onChange(of: confirmPassword) { value in
                        confirmError = nil
                        if value.count > 32 {
                            confirmPassword = String(value.prefix(32))
                        }
                    }

                    OCPrimaryButton(
                        title: "重置密码",
                        loading: loading,
                        enabled: emailVerificationEnabled && !loading
                    ) {
                        submit()
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("忘记密码")
        .toolbar(.visible, for: .navigationBar)
        .task {
            await app.loadPublicConfig(force: true)
            // 首次拉取失败时保留「加载中」占位并重试一次，避免误显示「未开启」。
            if app.publicConfig == nil {
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    return
                }
                await app.loadPublicConfig(force: true)
            }
        }
        .onDisappear {
            countdownTask?.cancel()
        }
    }

    private var codeButtonTitle: String {
        if countdown > 0 { return "\(countdown)s 后重发" }
        if sendingCode { return "发送中…" }
        return "获取验证码"
    }

    private func noticeBanner(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(OCTheme.primaryDark)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.toastText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(OCTheme.toastFill)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OCTheme.toastBorder, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func inputBlock<Content: View>(error: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 6) {
            content()
            if let error {
                OCFieldError(text: error)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func sendEmailCode() {
        guard canSendCode else { return }
        let value = email.trimmingCharacters(in: .whitespacesAndNewlines)
        emailError = InputCheck.email(value)
        guard emailError == nil else { return }
        emailCodeError = nil
        codeInfo = nil
        sendingCode = true
        Task {
            do {
                let response: EmailCodeResponse = try await APIClient.shared.requestEmailCode(email: value)
                let ttl = max(1, (response.ttlSeconds ?? 600) / 60)
                codeInfo = "验证码已发送，\(ttl) 分钟内有效"
                countdown = 60
                sendingCode = false
                startCountdown()
            } catch let error as ApiError {
                sendingCode = false
                switch error.code {
                case "EMAIL_VERIFICATION_DISABLED":
                    app.showToast("当前未开启邮箱验证，请联系客服找回密码")
                case "EMAIL_SERVICE_UNAVAILABLE":
                    emailCodeError = "邮箱服务暂不可用，请稍后再试"
                case "TOO_MANY_ATTEMPTS":
                    emailCodeError = "发送过于频繁，请稍后再试"
                case "INVALID_INPUT":
                    emailError = "请输入正确的邮箱地址"
                default:
                    emailCodeError = error.message
                }
            } catch {
                sendingCode = false
                emailCodeError = "网络异常，请稍后重试"
            }
        }
    }

    private func startCountdown() {
        countdownTask?.cancel()
        countdownTask = Task {
            while countdown > 0 {
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    return
                }
                if countdown > 0 {
                    countdown -= 1
                }
            }
        }
    }

    private func submit() {
        guard !loading, emailVerificationEnabled else { return }
        emailError = nil
        emailCodeError = nil
        passwordError = nil
        confirmError = nil

        emailError = InputCheck.email(email)
        emailCodeError = InputCheck.emailCode(emailCode)
        passwordError = InputCheck.password(password)
        if confirmPassword != password {
            confirmError = "两次输入的密码不一致"
        } else if confirmPassword.isEmpty {
            confirmError = "请再次输入新密码"
        }

        guard emailError == nil,
              emailCodeError == nil,
              passwordError == nil,
              confirmError == nil else {
            return
        }

        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        loading = true
        Task {
            do {
                _ = try await APIClient.shared.resetPassword(
                    email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                    emailCode: emailCode.trimmingCharacters(in: .whitespacesAndNewlines),
                    newPassword: password
                )
                loading = false
                app.showToast("密码已重置，请用新密码登录")
                dismiss()
            } catch let error as ApiError {
                loading = false
                switch error.code {
                case "ACCOUNT_NOT_FOUND":
                    emailError = "该邮箱未注册"
                case "EMAIL_CODE_INVALID", "INVALID_EMAIL_CODE":
                    emailCodeError = "验证码错误或已失效"
                case "TOO_MANY_ATTEMPTS":
                    app.showToast("操作过于频繁，请稍后再试")
                case "EMAIL_VERIFICATION_DISABLED":
                    app.showToast("当前未开启邮箱验证，请联系客服找回密码")
                case "EMAIL_SERVICE_UNAVAILABLE":
                    app.showToast("邮箱服务暂不可用，请稍后再试")
                default:
                    app.showToast(error.message)
                }
            } catch {
                loading = false
                app.showToast("网络异常，请稍后重试")
            }
        }
    }
}
