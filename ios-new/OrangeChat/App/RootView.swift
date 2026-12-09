import SwiftUI

@MainActor
struct RootView: View {
    @EnvironmentObject private var app: AppState
    @AppStorage("privacyAgreedV1") private var privacyAgreed = false
    @StateObject private var updateCenter = AppUpdateCenter.shared
    @StateObject private var callCenter = CallCenter.shared
    @State private var privacyDeclined = false

    var body: some View {
        ZStack {
            if app.bootstrapping {
                SplashView()
                    .transition(.opacity)
            } else if app.isBanned {
                BanView()
                    .transition(.opacity)
            } else if app.me != nil {
                MainTabView()
                    .id(app.me?.id)
                    .transition(.opacity)
            } else {
                LoginView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: app.bootstrapping)
        .animation(.easeInOut(duration: 0.2), value: app.me?.id)
        .overlay {
            if showPrivacyConsent {
                PrivacyConsentView(
                    declined: privacyDeclined,
                    onAgree: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            privacyAgreed = true
                            privacyDeclined = false
                        }
                    },
                    onDecline: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            privacyDeclined = true
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(100)
            }
        }
        .overlay(alignment: .top) {
            if let toast = app.toast {
                ToastBanner(text: toast)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .zIndex(110)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: app.toast)
        .overlay {
            updateLayer
        }
        .overlay {
            callLayer
        }
        .animation(.easeInOut(duration: 0.2), value: updateCenter.candidate?.versionCode)
        .animation(.easeInOut(duration: 0.2), value: updateCenter.dismissed)
        .task(id: app.me?.id) {
            guard app.me != nil else { return }
            // 登录后首启检查一次；回首页的复查在 HomeView 里按节流触发。
            await updateCenter.checkIfNeeded()
        }
        .task(id: app.me?.id) {
            guard app.me != nil else { return }
            // 冷启动补拉未接来电：来电事件可能是在 App 未运行时到达的。
            await callCenter.refreshPending()
        }
    }

    /// 通话层：来电全屏提示 + 接听后进入通话页。覆盖在所有页面之上，不依赖聊天页存在。
    @ViewBuilder
    private var callLayer: some View {
        if let incoming = callCenter.incoming {
            IncomingCallView(
                call: incoming,
                onAccept: { Task { await callCenter.accept() } },
                onReject: { Task { await callCenter.reject() } }
            )
            .transition(.opacity)
            .zIndex(130)
        }
        if let active = callCenter.active {
            WebCallView(
                sfu: active.sfu ?? SfuJoin(),
                title: active.isVideo ? "视频通话" : "语音通话",
                mode: active.isVideo ? "video" : "audio",
                onEnded: { Task { await callCenter.hangUp() } }
            )
            .transition(.opacity)
            .zIndex(131)
        }
    }

    /// 非强制更新弹窗 + 强制更新遮罩：都盖在最上层（含 Tab 栏），与 Android AppRoot 一致。
    @ViewBuilder
    private var updateLayer: some View {
        if app.me != nil, let info = updateCenter.candidate {
            if info.force {
                ForcedUpdateOverlay(info: info, onUpdate: { updateCenter.openInstallPage() })
                    .zIndex(120)
            } else if !updateCenter.dismissed {
                AppUpdateDialog(
                    info: info,
                    onLater: { updateCenter.dismiss() },
                    onUpdate: { updateCenter.openInstallPage() }
                )
                .zIndex(120)
            }
        }
    }

    /// 未同意且未点「不同意」时展示；点不同意后保留二次确认与阅读入口，不退出进程。
    private var showPrivacyConsent: Bool {
        !app.bootstrapping && app.me == nil && (!privacyAgreed || privacyDeclined)
    }
}

/// 首启合规弹窗：简单纵向卡片，未同意前不可关闭。
private struct PrivacyConsentView: View {
    let declined: Bool
    let onAgree: () -> Void
    let onDecline: () -> Void

    @State private var legalDocument: LegalDocument?

    var body: some View {
        ZStack {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
            if let legalDocument {
                LegalTextView(document: legalDocument) {
                    self.legalDocument = nil
                }
            } else {
                card
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
                Text("橘子聊隐私保护指引")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(OCTheme.text)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("为了向你提供聊天服务，我们会收集你的昵称、头像，以及你主动从手机相册中选择发送的图片。")
                Text("这些信息仅用于聊天与资料展示，不会用于其他用途，也不会提供给第三方。你可以随时在《隐私政策》中查看完整说明。")
                if declined {
                    Text("需同意上述内容后才能使用橘子聊。你可以先阅读下方的用户协议与隐私政策。")
                        .fontWeight(.medium)
                }
            }
            .font(.system(size: 13))
            .lineSpacing(4)
            .foregroundColor(declined ? OCTheme.danger : OCTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button {
                    legalDocument = .userAgreement
                } label: {
                    Text("《用户协议》")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)

                Button {
                    legalDocument = .privacyPolicy
                } label: {
                    Text("《隐私政策》")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                }
                .buttonStyle(.plain)
            }

            OCPrimaryButton(title: "同意并继续", action: onAgree)

            Button(action: onDecline) {
                Text(declined ? "不同意（需同意后才能继续使用）" : "不同意")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(declined ? OCTheme.secondaryText : OCTheme.danger)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.plain)
            .disabled(declined)
        }
        .padding(22)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(OCTheme.card)
        )
        .padding(.horizontal, 28)
        .frame(maxWidth: 460)
    }
}

private struct ToastBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.78))
            )
    }
}
