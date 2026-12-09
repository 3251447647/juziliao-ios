import SwiftUI

/// 全屏来电页：显示是谁打来、语音还是视频，可接听 / 拒接。
///
/// 覆盖在根视图最上层，任何页面收到来电都能弹出；
/// 接听后由 `CallCenter.active` 驱动进入 WebCallView。
struct IncomingCallView: View {
    let call: IncomingCall
    let onAccept: () -> Void
    let onReject: () -> Void

    @State private var dotPhase = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x2A1B0C), Color(hex: 0x120C06)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 40)

                Text(call.isVideo ? "视频通话邀请" : "语音通话邀请")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.62))

                OCAvatar(
                    url: call.peerAvatar,
                    size: 104,
                    corner: 32,
                    name: call.peerName
                )
                .padding(.top, 26)

                Text(call.peerName)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .padding(.top, 20)
                    .padding(.horizontal, 32)

                Text("正在呼叫…")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.75))
                    .padding(.top, 8)
                    .opacity(dotPhase ? 0.45 : 1)

                Spacer(minLength: 24)

                HStack(spacing: 64) {
                    actionButton(
                        title: "拒接",
                        systemImage: "phone.down.fill",
                        color: Color(hex: 0xFF3B30),
                        action: onReject
                    )
                    actionButton(
                        title: "接听",
                        systemImage: call.isVideo ? "video.fill" : "phone.fill",
                        color: Color(hex: 0x34C759),
                        action: onAccept
                    )
                }
                .padding(.bottom, 56)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                dotPhase = true
            }
        }
        .statusBarHidden(false)
    }

    private func actionButton(
        title: String,
        systemImage: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                ZStack {
                    Circle().fill(color)
                    Image(systemName: systemImage)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 68, height: 68)
                Text(title)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.68))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}