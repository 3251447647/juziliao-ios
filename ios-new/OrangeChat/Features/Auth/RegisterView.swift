import SwiftUI

@MainActor
struct RegisterView: View {
    var onBack: () -> Void

    @EnvironmentObject private var app: AppState

    @State private var nickname = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var inviteCode = ""
    @State private var email = ""
    @State private var emailCode = ""

    @State private var nicknameError: String?
    @State private var passwordError: String?
    @State private var confirmError: String?
    @State private var emailError: String?
    @State private var codeError: String?

    @State private var agreed = false
    @State private var agreementError = false
    @State private var loading = false
    @State private var sendingCode = false
    @State private var countdown = 0
    @State private var legalDocument: LegalDocument?

    private let emailRegex = try? NSRegularExpression(pattern: "^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")

    /// 未登录直接进注册页时 publicConfig 可能仍是 nil（bootstrap 末尾才拉取，且失败会被吞掉）。
    private var configMissingOrStale: Bool {
        app.publicConfig == nil
    }

    /// 始终读取最新的 publicConfig：@Published 变化会触发本视图重新求值。
    private var emailEnabled: Bool {
        app.publicConfig?.emailVerificationEnabled == true
    }

    private var emailServiceAvailable: Bool {
        app.publicConfig?.emailVerificationAvailable != false
    }

    private var canSendCode: Bool {
        emailEnabled && !sendingCode && countdown == 0
    }

    private var canSubmit: Bool {
        !nickname.trimmingCharacters(in: .whitespaces).isEmpty &&
        !password.isEmpty &&
        !confirmPassword.isEmpty &&
        (!emailEnabled || (!email.isEmpty && !emailCode.isEmpty))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                formCard
                agreementRow
                ZStack {
                    OCPrimaryButton(title: "注册并登录", enabled: canSubmit && !loading, action: submit)
                    if loading {
                        ProgressView().tint(.white)
                    }
                }
                toLoginRow
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 36)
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
        .navigationTitle("注册")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $legalDocument) { document in
            LegalTextView(document: document) {
                legalDocument = nil
            }
        }
        .task {
            // 兜底：配置缺失时进入注册页立即强拉一次，拉到后 emailEnabled 随 @Published 刷新；
            // 已有配置时只走缓存判断（超过 5 分钟会自动重拉）。
            await app.loadPublicConfig(force: configMissingOrStale)
        }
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
        VStack(alignment: .leading, spacing: 8) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text("创建你的橘子号")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(OCTheme.text)
            Text("取个昵称，剩下的交给我们")
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.bottom, 4)
    }

    private var formCard: some View {
        VStack(spacing: 12) {
            nicknameField
            passwordField
            confirmField
            inviteField
            if emailEnabled {
                emailRow
                codeField
                emailHint
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(OCTheme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OCTheme.separator, lineWidth: 0.5)
        )
    }

    private var nicknameField: some View {
        VStack(alignment: .leading, spacing: 5) {
            OCInputField(
                placeholder: "昵称",
                text: $nickname,
                contentType: .nickname,
                submitLabel: .next,
            )
            .onChange(of: nickname) { value in
                nicknameError = nil
                if value.count > 20 {
                    nickname = String(value.prefix(20))
                }
            }
            InlineError(text: nicknameError)
        }
    }

    private var passwordField: some View {
        VStack(alignment: .leading, spacing: 5) {
            OCInputField(
                placeholder: "密码（至少 6 位）",
                text: $password,
                secure: true,
                contentType: .newPassword,
                submitLabel: .next,
            )
            .onChange(of: password) { value in
                passwordError = nil
                if value.count > 32 {
                    password = String(value.prefix(32))
                }
            }
            InlineError(text: passwordError)
        }
    }

    private var confirmField: some View {
        VStack(alignment: .leading, spacing: 5) {
            OCInputField(
                placeholder: "确认密码",
                text: $confirmPassword,
                secure: true,
                contentType: .newPassword,
                submitLabel: .next,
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

    private var inviteField: some View {
        VStack(alignment: .leading, spacing: 6) {
            OCInputField(
                placeholder: "邀请码（选填）",
                text: $inviteCode,
                keyboard: .numberPad,
                submitLabel: .next,
            )
            .onChange(of: inviteCode) { value in
                let digits = value.filter { $0.isNumber }
                if digits != value {
                    inviteCode = String(digits.prefix(8))
                } else if digits.count > 8 {
                    inviteCode = String(digits.prefix(8))
                }
            }
            Text("填写好友的橘子号，注册后自动成为好友")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.leading, 4)
        }
    }

    private var emailRow: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                OCInputField(
                    placeholder: "邮箱地址",
                    text: $email,
                    keyboard: .emailAddress,
                    contentType: .emailAddress,
                    submitLabel: .next,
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

            Button(action: sendCode) {
                ZStack {
                    Capsule()
                        .fill(canSendCode ? OCTheme.primary.opacity(0.12) : OCTheme.separator)
                    if sendingCode {
                        ProgressView()
                            .tint(OCTheme.primary)
                    } else {
                        Text(countdown > 0 ? "\(countdown)s 后重发" : "获取验证码")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(canSendCode ? OCTheme.primary : OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(minWidth: 108)
                .frame(height: 48)
            }
            .buttonStyle(.plain)
            .disabled(!canSendCode)
        }
    }

    private var codeField: some View {
        VStack(alignment: .leading, spacing: 5) {
            OCInputField(
                placeholder: "6 位邮箱验证码",
                text: $emailCode,
                keyboard: .numberPad,
                contentType: .oneTimeCode,
                submitLabel: .done,
            )
            .onChange(of: emailCode) { value in
                codeError = nil
                let digits = String(value.filter { $0.isNumber }.prefix(6))
                if digits != value {
                    emailCode = digits
                }
            }
            InlineError(text: codeError)
        }
    }

    private var emailHint: some View {
        Text(emailServiceAvailable ? "验证码 10 分钟内有效" : "邮件服务暂不可用，请稍后再试")
            .font(.system(size: 11))
            .foregroundColor(emailServiceAvailable ? OCTheme.secondaryText : OCTheme.danger)
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var agreementRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Button {
                    agreed.toggle()
                    agreementError = false
                } label: {
                    Image(systemName: agreed ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundColor(agreed ? OCTheme.primary : OCTheme.secondaryText)
                }
                .buttonStyle(.plain)

                Text("我已阅读并同意")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)

                Button {
                    legalDocument = .userAgreement
                } label: {
                    Text("《用户协议》").font(.system(size: 11.5)).foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)

                Button {
                    legalDocument = .privacyPolicy
                } label: {
                    Text("《隐私政策》").font(.system(size: 11.5)).foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)
            }
            if agreementError {
                Text("请先阅读并同意用户协议和隐私政策")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.danger)
                    .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 2)
    }

    private var toLoginRow: some View {
        HStack(spacing: 4) {
            Text("已有账号？")
                .foregroundColor(OCTheme.secondaryText)
            Button {
                onBack()
            } label: {
                Text("去登录")
                    .fontWeight(.medium)
                    .foregroundColor(OCTheme.primary)
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 13))
        .frame(maxWidth: .infinity)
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
        sendingCode = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post("/auth/email-code", body: ["email": trimmed])
                countdown = 60
                app.showToast("验证码已发送，请查收邮箱")
            } catch {
                codeError = AuthErrorText.message(of: error)
            }
            sendingCode = false
        }
    }

    private func validate() -> Bool {
        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        nicknameError = trimmedNickname.isEmpty
            ? "请输入昵称"
            : (trimmedNickname.count > 20 ? "昵称最多 20 个字符" : nil)

        if password.count < 6 {
            passwordError = "密码至少 6 位"
        } else if password.count > 32 {
            passwordError = "密码最多 32 位"
        } else {
            passwordError = nil
        }

        confirmError = confirmPassword == password ? nil : "两次输入的密码不一致"

        if emailEnabled {
            let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedEmail.isEmpty {
                emailError = "请输入邮箱地址"
            } else if !isEmailValid(trimmedEmail) {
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
        }

        return nicknameError == nil &&
            passwordError == nil &&
            confirmError == nil &&
            (!emailEnabled || (emailError == nil && codeError == nil))
    }

    private func submit() {
        guard !loading else { return }
        guard agreed else {
            agreementError = true
            app.showToast("请先阅读并同意用户协议和隐私政策")
            return
        }
        guard validate() else { return }
        loading = true
        Task {
            do {
                let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
                try await app.register(
                    password: password,
                    nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
                    email: emailEnabled ? trimmedEmail : nil,
                    emailCode: emailEnabled ? emailCode : nil,
                    inviteCode: inviteCode
                )
            } catch {
                let message = AuthErrorText.message(of: error)
                if message.contains("邮箱已绑定") {
                    emailError = message
                } else {
                    app.showToast(message)
                }
            }
            loading = false
        }
    }
}

/// 字段下方的小字错误提示，无错误时不占位。
struct InlineError: View {
    let text: String?

    var body: some View {
        if let text {
            Text(text)
                .font(.system(size: 11.5))
                .foregroundColor(OCTheme.danger)
                .padding(.leading, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
