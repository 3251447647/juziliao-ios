import SwiftUI

@MainActor
struct ForgotPasswordView: View {
    var onBack: () -> Void

    @EnvironmentObject private var app: AppState

    @State private var email = ""
    @State private var emailCode = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""

    @State private var emailError: String?
    @State private var codeError: String?
    @State private var passwordError: String?
    @State private var confirmError: String?

    @State private var sending = false
    @State private var countdown = 0
    @State private var loading = false
    @State private var resetDone = false

    private let emailRegex = try? NSRegularExpression(pattern: "^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")

    private var emailEnabled: Bool {
        app.publicConfig?.emailVerificationEnabled != false
    }

    private var canSendCode: Bool {
        emailEnabled && !sending && countdown == 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if resetDone {
                    successCard
                } else {
                    emailField
                    codeRow
                    passwordField
                    confirmField
                    ZStack {
                        OCPrimaryButton(title: "重置密码", enabled: !loading, action: submit)
                        if loading {
                            ProgressView().tint(.white)
                        }
                    }
                    .padding(.top, 12)
                }
                backToLogin
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(OCTheme.background.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    onBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .foregroundColor(OCTheme.primary)
                }
            }
        }
        .navigationTitle("忘记密码")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: countdown) {
            guard countdown > 0 else { return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if countdown > 0 {
                countdown -= 1
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("重置登录密码")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(OCTheme.text)
            Text(emailEnabled
                 ? "输入绑定邮箱并获取验证码，验证通过后可设置新密码"
                 : "当前未开启邮箱验证，请联系客服找回密码")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 10)
    }

    private var emailField: some View {
        VStack(alignment: .leading, spacing: 5) {
            OCInputField(
                placeholder: "绑定邮箱",
                text: $email,
                keyboard: .emailAddress,
                contentType: .emailAddress,
                submitLabel: .next
            )
            .onChange(of: email) { value in
                emailError = nil
                codeError = nil
                if value.count > 120 {
                    email = String(value.prefix(120))
                }
            }
            InlineError(text: emailError)
        }
    }

    private var codeRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                OCInputField(
                    placeholder: "邮箱验证码",
                    text: $emailCode,
                    keyboard: .numberPad,
                    contentType: .oneTimeCode,
                    submitLabel: .next
                )
                .onChange(of: emailCode) { value in
                    codeError = nil
                    let digits = String(value.filter { $0.isNumber }.prefix(6))
                    if digits != value {
                        emailCode = digits
                    }
                }

                Button(action: sendCode) {
                    Text(buttonTitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(canSendCode ? OCTheme.primary : OCTheme.secondaryText)
                        .frame(minWidth: 76, minHeight: 44)
                }
                .buttonStyle(.plain)
                .disabled(!canSendCode)
            }
            InlineError(text: codeError)
        }
    }

    private var buttonTitle: String {
        if sending { return "发送中…" }
        return countdown > 0 ? "\(countdown)s" : "获取验证码"
    }

    private var passwordField: some View {
        VStack(alignment: .leading, spacing: 5) {
            OCInputField(
                placeholder: "新密码（6-32 位）",
                text: $newPassword,
                secure: true,
                contentType: .newPassword,
                submitLabel: .next
            )
            .onChange(of: newPassword) { value in
                passwordError = nil
                if value.count > 32 {
                    newPassword = String(value.prefix(32))
                }
            }
            InlineError(text: passwordError)
        }
    }

    private var confirmField: some View {
        VStack(alignment: .leading, spacing: 5) {
            OCInputField(
                placeholder: "确认新密码",
                text: $confirmPassword,
                secure: true,
                contentType: .newPassword,
                submitLabel: .done
            )
            .onChange(of: confirmPassword) { value in
                confirmError = nil
                if value.count > 32 {
                    confirmPassword = String(value.prefix(32))
                }
            }
            InlineError(text: confirmError)
        }
    }

    private var successCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 26))
                .foregroundColor(OCTheme.primary)
            VStack(alignment: .leading, spacing: 4) {
                Text("密码已重置")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text("所有设备上的旧登录状态已失效，请使用新密码重新登录。")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(OCTheme.card)
        )
    }

    private var backToLogin: some View {
        Button {
            onBack()
        } label: {
            Text("返回登录")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }

    private func isEmailValid(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let regex = emailRegex else { return false }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        return regex.firstMatch(in: trimmed, range: range) != nil
    }

    private func sendCode() {
        guard canSendCode else { return }
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isEmailValid(trimmed) else {
            emailError = "请输入正确的邮箱地址"
            return
        }
        emailError = nil
        codeError = nil
        sending = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post("/auth/email-code", body: ["email": trimmed])
                countdown = 60
                app.showToast("验证码已发送，请查收邮箱")
            } catch {
                codeError = AuthErrorText.message(of: error)
            }
            sending = false
        }
    }

    private func validate() -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            emailError = "请输入邮箱地址"
        } else if !isEmailValid(trimmed) {
            emailError = "请输入正确的邮箱地址"
        } else {
            emailError = nil
        }

        if emailCode.isEmpty {
            codeError = "请输入邮箱验证码"
        } else if emailCode.count != 6 || !emailCode.allSatisfy({ $0.isNumber }) {
            codeError = "验证码为 6 位数字"
        } else {
            codeError = nil
        }

        if newPassword.count < 6 {
            passwordError = "密码至少 6 位"
        } else if newPassword.count > 32 {
            passwordError = "密码最多 32 位"
        } else {
            passwordError = nil
        }

        confirmError = confirmPassword == newPassword ? nil : "两次输入的密码不一致"

        return emailError == nil && codeError == nil && passwordError == nil && confirmError == nil
    }

    private func submit() {
        guard !loading else { return }
        guard validate() else { return }
        loading = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post(
                    "/auth/reset-password",
                    body: [
                        "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
                        "emailCode": emailCode,
                        "newPassword": newPassword
                    ]
                )
                resetDone = true
                app.showToast("密码已重置，请用新密码登录")
            } catch {
                app.showToast(AuthErrorText.message(of: error))
            }
            loading = false
        }
    }
}
