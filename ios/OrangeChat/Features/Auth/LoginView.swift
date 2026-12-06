import SwiftUI
import Foundation
import UIKit

@MainActor
struct LoginView: View {
    @EnvironmentObject private var app: AppState

    @State private var account = ""
    @State private var password = ""
    @State private var errorText: String?
    @State private var loading = false
    @State private var showRegister = false
    @State private var showForgotPassword = false
    @State private var showAgreement = false
    @State private var showPrivacy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    OCLogo(size: 96)
                        .padding(.top, 64)
                        .padding(.bottom, 28)

                    VStack(spacing: 8) {
                        Text("欢迎回来")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundColor(OCTheme.text)
                        Text("登录后继续和好友聊天")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(.bottom, 32)

                    VStack(spacing: 14) {
                        OCInputField(
                            placeholder: "橘子号或邮箱",
                            text: $account,
                            keyboard: .asciiCapable,
                            contentType: .username,
                            submitLabel: .next
                        )
                        .onChange(of: account) { value in
                            errorText = nil
                            if value.count > 120 {
                                account = String(value.prefix(120))
                            }
                        }

                        OCInputField(
                            placeholder: "请输入密码",
                            text: $password,
                            secure: true,
                            contentType: .password,
                            submitLabel: .go,
                            onSubmit: { submit() }
                        )
                        .onChange(of: password) { _ in
                            errorText = nil
                        }

                        HStack {
                            Spacer(minLength: 0)
                            Button {
                                showForgotPassword = true
                            } label: {
                                Text("忘记密码？")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(OCTheme.primary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 4)

                        if let errorText {
                            OCFieldError(text: errorText)
                                .padding(.horizontal, 4)
                        }

                        OCPrimaryButton(title: "登录", loading: loading, enabled: !loading) {
                            submit()
                        }
                        .padding(.top, 8)
                    }

                    Spacer(minLength: 36)

                    HStack(spacing: 4) {
                        Text("还没有账号？")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.secondaryText)
                        Button {
                            showRegister = true
                        } label: {
                            Text("立即注册")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(OCTheme.primary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 16)

                    legalFooter
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(OCTheme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showRegister) {
                RegisterView()
            }
            .navigationDestination(isPresented: $showForgotPassword) {
                ForgotPasswordView()
            }
            .navigationDestination(isPresented: $showAgreement) {
                UserAgreementView()
            }
            .navigationDestination(isPresented: $showPrivacy) {
                PrivacyPolicyView()
            }
        }
    }

    /// 登录即视为同意的提示，书名号内可点击查看全文。
    private var legalFooter: some View {
        Text("登录即代表同意[《用户协议》](orangechat://agreement)和[《隐私政策》](orangechat://privacy)")
            .font(.system(size: 11.5))
            .foregroundColor(OCTheme.secondaryText)
            .multilineTextAlignment(.center)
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
            .padding(.horizontal, 8)
    }

    private func submit() {
        guard !loading else { return }
        let accountValue = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !accountValue.isEmpty else {
            errorText = "请输入橘子号或邮箱"
            return
        }
        guard !password.isEmpty else {
            errorText = "请输入密码"
            return
        }
        errorText = nil
        loading = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            do {
                try await app.login(account: accountValue, password: password)
            } catch let error as ApiError {
                errorText = error.message
            } catch {
                errorText = "网络异常，请稍后重试"
            }
            loading = false
        }
    }
}
