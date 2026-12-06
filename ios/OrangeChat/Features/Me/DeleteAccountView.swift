import SwiftUI
import Foundation
import UIKit

@MainActor
struct DeleteAccountView: View {
    @EnvironmentObject private var app: AppState

    @State private var password = ""
    @State private var showConfirm = false
    @State private var deleting = false
    @State private var errorText: String?
    @FocusState private var focused: Bool

    private var canSubmit: Bool {
        !password.isEmpty && !deleting
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OCSectionCard {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text("账号注销后不可恢复")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundColor(OCTheme.danger)

                        Text("注销后，你的好友关系、群成员身份、虚拟权益和橘子币余额将按产品规则处理，聊天记录与朋友圈内容将无法恢复。请先确认没有需要保留的数据。")
                            .font(.system(size: 13))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)

                OCSectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("验证登录密码")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(OCTheme.text)

                        SecureField("请输入当前登录密码", text: $password)
                            .font(.system(size: 15))
                            .textContentType(.password)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit {
                                if canSubmit { showConfirm = true }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 44)
                            .background(OCTheme.dynamic(light: 0xF7F7F8, dark: 0x26262C))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                        if let errorText {
                            Text(errorText)
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text("密码仅用于本次注销校验，不会保存。")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)

                Button {
                    showConfirm = true
                } label: {
                    HStack(spacing: 8) {
                        if deleting {
                            ProgressView()
                                .scaleEffect(0.7)
                                .tint(.white)
                        }
                        Text(deleting ? "注销中…" : "注销账号")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(canSubmit ? OCTheme.danger : OCTheme.danger.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(OCPressButtonStyle())
                .disabled(!canSubmit)
                .padding(.horizontal, 16)
                .padding(.top, 6)

                Spacer(minLength: 24)
            }
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("注销账号")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            focused = true
        }
        .alert("确认注销账号？", isPresented: $showConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认注销", role: .destructive) {
                submit()
            }
        } message: {
            Text("注销后账号无法恢复，好友关系、群成员身份、虚拟权益和橘子币余额将按产品规则处理。")
        }
    }

    private func submit() {
        let value = password
        guard !value.isEmpty, !deleting else { return }
        deleting = true
        errorText = nil
        Task {
            defer { deleting = false }
            do {
                try await app.deleteAccount(password: value)
            } catch let error as ApiError {
                errorText = error.message
            } catch {
                errorText = "注销失败，请稍后重试"
            }
        }
    }
}
