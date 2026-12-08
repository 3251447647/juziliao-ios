import SwiftUI

@MainActor
struct LoginView: View {
    @EnvironmentObject private var app: AppState
    @State private var account = ""
    @State private var password = ""
    @State private var errorText: String?
    @State private var loading = false
    @State private var legalDocument: LegalDocument?

    private enum Route { case register, forgotPassword }
    @State private var route: Route?

    var body: some View {
        ZStack {
            if route == .register {
                NavigationStack { RegisterView(onBack: { route = nil }) }
            } else if route == .forgotPassword {
                NavigationStack { ForgotPasswordView(onBack: { route = nil }) }
            } else {
                loginPage
            }
        }
        .animation(.easeInOut(duration: 0.2), value: route)
        .sheet(item: $legalDocument) { document in
            LegalTextView(document: document) {
                legalDocument = nil
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var loginPage: some View {
        ScrollView {
            VStack(spacing: 0) {
                logo
                heading
                fields
                footer
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(OCTheme.background.ignoresSafeArea())
    }

    private var logo: some View {
        Image("Logo")
            .resizable()
            .scaledToFit()
            .frame(width: 96, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.top, 64)
            .padding(.bottom, 26)
    }

    private var heading: some View {
        VStack(spacing: 8) {
            Text("欢迎回来")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(OCTheme.text)
            Text("登录后继续和好友聊天")
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.bottom, 30)
    }

    private var fields: some View {
        VStack(spacing: 14) {
            OCInputField(
                placeholder: "橘子号或邮箱",
                text: $account,
                keyboard: .emailAddress,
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
            .onChange(of: password) { value in
                errorText = nil
                if value.count > 32 {
                    password = String(value.prefix(32))
                }
            }

            HStack {
                Spacer(minLength: 0)
                Button {
                    route = .forgotPassword
                } label: {
                    Text("忘记密码？")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            if let errorText {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                    Text(errorText)
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundColor(OCTheme.danger)
                .padding(.horizontal, 4)
                .transition(.opacity)
            }

            ZStack {
                OCPrimaryButton(title: "登录", enabled: !loading, action: submit)
                if loading {
                    ProgressView().tint(.white)
                }
            }
            .padding(.top, 6)
        }
    }

    private var footer: some View {
        VStack(spacing: 14) {
            HStack(spacing: 4) {
                Text("还没有账号？")
                    .foregroundColor(OCTheme.secondaryText)
                Button {
                    route = .register
                } label: {
                    Text("立即注册")
                        .fontWeight(.medium)
                        .foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 13))

            HStack(spacing: 2) {
                Text("登录即代表同意")
                    .foregroundColor(OCTheme.secondaryText)
                Button {
                    legalDocument = .userAgreement
                } label: {
                    Text("《用户协议》").foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)
                Text("和")
                    .foregroundColor(OCTheme.secondaryText)
                Button {
                    legalDocument = .privacyPolicy
                } label: {
                    Text("《隐私政策》").foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 11))
        }
        .padding(.top, 20)
        .padding(.bottom, 36)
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
        Task {
            do {
                try await app.login(account: accountValue, password: password)
            } catch {
                errorText = AuthErrorText.message(of: error)
            }
            loading = false
        }
    }
}

/// 把接口错误转换为可直接展示的文案（凭据错误内联显示，其余走全局 toast）。
enum AuthErrorText {
    /// 只读取错误文案，不依赖具体错误类型：ApiError 与网络错误都实现了 LocalizedError。
    static func message(of error: Error) -> String {
        let text = error.localizedDescription
        return text.isEmpty ? "操作失败，请稍后重试" : text
    }
}
