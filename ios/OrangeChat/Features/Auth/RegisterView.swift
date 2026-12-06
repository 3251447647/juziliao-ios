import SwiftUI
import Foundation
import UIKit

@MainActor
struct RegisterView: View {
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
    @State private var emailCodeError: String?
    @State private var serverError: String?
    @State private var codeInfo: String?
    @State private var loading = false
    @State private var sendingCode = false
    @State private var countdown = 0
    @State private var countdownTask: Task<Void, Never>?
    @State private var acceptedAgreement = false
    @State private var agreementError = false
    @State private var showAgreementAlert = false
    @State private var showAgreement = false
    @State private var showPrivacy = false

    private var emailEnabled: Bool {
        app.publicConfig?.emailVerificationEnabled ?? false
    }

    private var emailAvailable: Bool {
        app.publicConfig?.emailVerificationAvailable ?? false
    }

    /// 与 Android 一致：只要求必填项非空，具体格式在提交时由 InputCheck 校验。
    private var canSubmit: Bool {
        guard !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty,
              !confirmPassword.isEmpty else {
            return false
        }
        if emailEnabled {
            guard !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !emailCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return false
            }
        }
        return true
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                OCLogo(size: 68)
                    .padding(.top, 28)
                    .padding(.bottom, 18)

                Text("创建你的橘子号")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundColor(OCTheme.text)

                Text("取个昵称，剩下的交给我们")
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 7)

                formCard
                    .padding(.top, 22)

                agreementRow
                    .padding(.top, 18)

                if agreementError {
                    Text("请先阅读并同意用户协议和隐私政策")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.danger)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                }

                OCPrimaryButton(
                    title: "注册并登录",
                    loading: loading,
                    enabled: canSubmit && !loading
                ) {
                    submit()
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 36)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(OCTheme.background.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationDestination(isPresented: $showAgreement) {
            UserAgreementView()
        }
        .navigationDestination(isPresented: $showPrivacy) {
            PrivacyPolicyView()
        }
        .alert("请先阅读并同意用户协议和隐私政策", isPresented: $showAgreementAlert) {
            Button("我知道了", role: .cancel) {}
        }
        .task {
            await app.loadPublicConfig(force: true)
        }
        .onDisappear {
            countdownTask?.cancel()
        }
    }

    private var formCard: some View {
        OCSectionCard(corner: 20) {
            VStack(spacing: 12) {
                inputBlock(error: nicknameError) {
                    OCInputField(
                        placeholder: "昵称",
                        text: $nickname,
                        submitLabel: .next,
                        fieldFill: OCTheme.fieldBackground
                    )
                }
                .onChange(of: nickname) { value in
                    nicknameError = nil
                    if value.count > 20 {
                        nickname = String(value.prefix(20))
                    }
                }

                inputBlock(error: passwordError) {
                    OCInputField(
                        placeholder: "密码（至少 6 位）",
                        text: $password,
                        secure: true,
                        contentType: .newPassword,
                        submitLabel: .next,
                        fieldFill: OCTheme.fieldBackground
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
                        placeholder: "确认密码",
                        text: $confirmPassword,
                        secure: true,
                        contentType: .newPassword,
                        submitLabel: emailEnabled ? .next : .done,
                        onSubmit: { if !emailEnabled { submit() } },
                        fieldFill: OCTheme.fieldBackground
                    )
                }
                .onChange(of: confirmPassword) { value in
                    confirmError = nil
                    if value.count > 32 {
                        confirmPassword = String(value.prefix(32))
                    }
                }

                VStack(spacing: 4) {
                    OCInputField(
                        placeholder: "邀请码（选填）",
                        text: $inviteCode,
                        keyboard: .numberPad,
                        submitLabel: .next,
                        fieldFill: OCTheme.fieldBackground
                    )

                    Text("填写好友的橘子号，注册后自动成为好友")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                .onChange(of: inviteCode) { value in
                    let digits = String(value.filter { $0.isNumber }.prefix(8))
                    if digits != value {
                        inviteCode = digits
                    }
                }

                if emailEnabled {
                    HStack(alignment: .top, spacing: 10) {
                        inputBlock(error: emailError) {
                            OCInputField(
                                placeholder: "邮箱地址",
                                text: $email,
                                keyboard: .emailAddress,
                                contentType: .emailAddress,
                                submitLabel: .next,
                                fieldFill: OCTheme.fieldBackground
                            )
                        }
                        .onChange(of: email) { value in
                            emailError = nil
                            emailCodeError = nil
                            if value.count > 120 {
                                email = String(value.prefix(120))
                            }
                        }

                        Button {
                            sendEmailCode()
                        } label: {
                            Text(codeButtonTitle)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(countdown > 0 || sendingCode ? OCTheme.secondaryText : OCTheme.primary)
                                .frame(width: 104, height: 48)
                                .background(
                                    countdown > 0 || sendingCode
                                        ? OCTheme.quoteFill
                                        : OCTheme.primary.opacity(0.12)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(countdown > 0 || sendingCode)
                    }

                    inputBlock(error: emailCodeError) {
                        OCInputField(
                            placeholder: "6 位邮箱验证码",
                            text: $emailCode,
                            keyboard: .numberPad,
                            contentType: .oneTimeCode,
                            submitLabel: .done,
                            onSubmit: { submit() },
                            fieldFill: OCTheme.fieldBackground
                        )
                    }
                    .onChange(of: emailCode) { value in
                        emailCodeError = nil
                        let digits = String(value.filter { $0.isNumber }.prefix(6))
                        if digits != value {
                            emailCode = digits
                        }
                    }

                    if let codeInfo {
                        Text(codeInfo)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.online)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }

                    if !emailAvailable {
                        Text("邮箱验证暂不可用，请稍后再试")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                }

                if let serverError {
                    OCFieldError(text: serverError)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OCTheme.separator, lineWidth: 0.5)
        )
    }

    private var codeButtonTitle: String {
        if countdown > 0 { return "\(countdown)s 后重发" }
        if sendingCode { return "发送中…" }
        return "获取验证码"
    }

    /// 注册前必须主动勾选协议，未勾选不发请求。
    private var agreementRow: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                acceptedAgreement.toggle()
                if acceptedAgreement { agreementError = false }
            } label: {
                Image(systemName: acceptedAgreement ? "checkmark.square.fill" : "square")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(acceptedAgreement ? OCTheme.primary : OCTheme.secondaryText)
                    .frame(width: 28, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(acceptedAgreement ? "取消同意用户协议和隐私政策" : "同意用户协议和隐私政策")

            Text("我已阅读并同意[《用户协议》](orangechat://agreement)和[《隐私政策》](orangechat://privacy)")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { url in
                    switch url.host ?? "" {
                    case "agreement":
                        showAgreement = true
                        return .handled
                    case "privacy":
                        showPrivacy = true
                        return .handled
                    default:
                        return .systemAction
                    }
                })

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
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
        guard !sendingCode, countdown == 0 else { return }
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
                    emailCodeError = "邮箱验证未开启"
                case "EMAIL_SERVICE_UNAVAILABLE":
                    emailCodeError = "邮箱服务暂不可用，请稍后再试"
                case "TOO_MANY_ATTEMPTS":
                    emailCodeError = "发送过于频繁，请稍后再试"
                case "INVALID_INPUT":
                    emailCodeError = "请输入正确的邮箱地址"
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
        guard !loading else { return }
        guard acceptedAgreement else {
            agreementError = true
            showAgreementAlert = true
            return
        }
        agreementError = false
        nicknameError = nil
        passwordError = nil
        confirmError = nil
        emailError = nil
        emailCodeError = nil
        serverError = nil

        nicknameError = InputCheck.nickname(nickname)
        passwordError = InputCheck.password(password)
        if confirmPassword != password {
            confirmError = "两次输入的密码不一致"
        } else if confirmPassword.isEmpty {
            confirmError = "请再次输入密码"
        }
        if emailEnabled {
            emailError = InputCheck.email(email)
            emailCodeError = InputCheck.emailCode(emailCode)
        }

        guard nicknameError == nil,
              passwordError == nil,
              confirmError == nil,
              emailError == nil,
              emailCodeError == nil else {
            return
        }

        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        loading = true
        Task {
            do {
                try await app.register(
                    password: password,
                    nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
                    email: emailEnabled ? email.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                    emailCode: emailEnabled ? emailCode.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                    inviteCode: inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            } catch let error as ApiError {
                switch error.code {
                case "EMAIL_TAKEN":
                    emailError = "该邮箱已被其他账号绑定"
                case "EMAIL_VERIFICATION_DISABLED":
                    serverError = "邮箱验证未开启"
                case "EMAIL_SERVICE_UNAVAILABLE":
                    serverError = "邮箱服务暂不可用，请稍后再试"
                case "INVALID_EMAIL_CODE", "EMAIL_CODE_INVALID":
                    emailCodeError = "验证码错误或已过期"
                default:
                    serverError = error.message
                }
            } catch {
                serverError = "网络异常，请稍后重试"
            }
            loading = false
        }
    }
}
