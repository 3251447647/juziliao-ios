import SwiftUI
import Foundation
import LiveKit

/// 全屏通话界面：语音保留头像/昵称/计时，视频显示远端全屏 + 本地小窗。
/// 只有 LiveKit 媒体真正连上后才进入 `.connected`；连接中显示「正在接通…」。
struct CallOverlayView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject private var media: CallMediaController

    let session: CallSession

    @State private var pulse = false

    init(session: CallSession, media: CallMediaController) {
        self.session = session
        _media = ObservedObject(wrappedValue: media)
    }

    /// 仅呼出/来电已接通、媒体层也确实在连/已连后才切视频画面；
    /// 振铃、仅信令模式、权限失败与结束态继续用头像页，避免黑屏。
    private var showsVideoStage: Bool {
        guard session.media == .video,
              session.phase == .connecting || session.phase == .connected else { return false }
        switch media.state {
        case .connecting, .connected:
            return true
        case .idle, .failed:
            return false
        }
    }

    var body: some View {
        ZStack {
            if showsVideoStage {
                videoBackground
                videoStage
            } else {
                voiceBackground
                voiceStage
            }
        }
        .statusBarHidden(false)
        .onAppear {
            guard !showsVideoStage else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }

    // MARK: - 语音 / 头像页

    private var voiceBackground: some View {
        ZStack {
            OCTheme.memberCardGradient
                .ignoresSafeArea()
            Color.black.opacity(0.18)
                .ignoresSafeArea()
        }
    }

    private var voiceStage: some View {
        VStack(spacing: 0) {
            header

            Spacer(minLength: 12)

            avatar

            Text(session.peerName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .padding(.top, 20)
                .padding(.horizontal, 24)

            statusLine
                .padding(.top, 8)

            if session.phase == .connected {
                timerText
                    .padding(.top, 10)
            }

            Spacer(minLength: 16)

            controls

            Spacer(minLength: 28)
        }
        .padding(.vertical, 24)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: session.media.icon)
                .font(.system(size: 11, weight: .semibold))
            Text(session.media.title)
                .font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
            if session.phase == .ended {
                Button {
                    app.dismissCallUI()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundColor(.white.opacity(0.7))
        .padding(.horizontal, 22)
    }

    private var avatar: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                .frame(width: 138, height: 138)
                .scaleEffect(pulse ? 1.22 : 1)
                .opacity(pulse ? 0 : 0.85)
            Circle()
                .fill(Color.white.opacity(0.10))
                .frame(width: 128, height: 128)
            OCAvatar(
                url: session.peerAvatar,
                size: 104,
                corner: 30,
                name: session.peerName
            )
        }
        .frame(height: 150)
    }

    @ViewBuilder
    private var statusLine: some View {
        switch session.phase {
        case .outgoing:
            Text("正在呼叫…")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.72))
        case .incoming:
            Text("邀请你\(session.media.title)")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.78))
        case .connecting:
            Text("正在接通…")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.78))
        case .connected:
            Text("通话中")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.62))
        case .ended:
            Text(session.endText ?? "通话结束")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.white.opacity(0.86))
        }
    }

    private var timerText: some View {
        TimelineView(.periodic(from: session.connectedAt ?? Date(), by: 1)) { context in
            let start = session.connectedAt ?? context.date
            let seconds = session.durationSeconds ?? max(0, Int(context.date.timeIntervalSince(start)))
            Text(Self.timeText(seconds))
                .font(.system(size: 26, weight: .light, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(.white)
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch session.phase {
        case .outgoing:
            VStack(spacing: 10) {
                hangupButton(title: "取消")
            }
        case .incoming:
            HStack(spacing: 64) {
                incomingButton(
                    icon: "phone.down.fill",
                    title: "拒接",
                    tint: OCTheme.danger
                ) {
                    app.rejectIncomingCall()
                }
                incomingButton(
                    icon: "phone.fill",
                    title: "接听",
                    tint: OCTheme.online,
                    busy: session.busy
                ) {
                    app.acceptIncomingCall()
                }
            }
        case .connecting:
            VStack(spacing: 10) {
                hangupButton(title: "取消")
            }
        case .connected:
            VStack(spacing: 26) {
                HStack(spacing: 46) {
                    controlButton(
                        icon: session.muted ? "mic.slash.fill" : "mic.fill",
                        title: session.muted ? "取消静音" : "静音",
                        active: session.muted
                    ) {
                        app.toggleCallMute()
                    }
                    controlButton(
                        icon: session.speakerOn ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        title: session.speakerOn ? "扬声器" : "听筒",
                        active: session.speakerOn
                    ) {
                        app.toggleCallSpeaker()
                    }
                }
                hangupButton(title: "挂断")
            }
        case .ended:
            EmptyView()
        }
    }

    // MARK: - 视频页

    private var videoBackground: some View {
        Color.black.ignoresSafeArea()
    }

    private var videoStage: some View {
        ZStack {
            if let remoteTrack = media.remoteVideoTrack {
                LiveKitVideoTile(track: remoteTrack)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
            } else {
                remoteVideoPlaceholder
            }

            LinearGradient(
                colors: [
                    Color.black.opacity(0.5),
                    Color.black.opacity(0.05),
                    Color.black.opacity(0.62),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                videoHeader

                HStack {
                    Spacer()
                    localVideoPreview
                }
                .padding(.top, 12)
                .padding(.horizontal, 18)

                Spacer(minLength: 16)

                videoControls

                Spacer(minLength: 20)
            }
            .padding(.vertical, 24)
        }
    }

    private var remoteVideoPlaceholder: some View {
        VStack(spacing: 14) {
            OCAvatar(
                url: session.peerAvatar,
                size: 88,
                corner: 26,
                name: session.peerName
            )
            Text(session.phase == .connecting ? "正在接通…" : "等待对方视频")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.72))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private var videoHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: session.media.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white.opacity(0.8))

            VStack(alignment: .leading, spacing: 2) {
                Text(session.peerName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if session.phase == .connecting {
                    Text("正在接通…")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.7))
                } else {
                    videoTimer
                }
            }

            Spacer(minLength: 0)

            if session.phase == .ended {
                Button {
                    app.dismissCallUI()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.16))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 22)
    }

    private var videoTimer: some View {
        TimelineView(.periodic(from: session.connectedAt ?? Date(), by: 1)) { context in
            let start = session.connectedAt ?? context.date
            let seconds = session.durationSeconds ?? max(0, Int(context.date.timeIntervalSince(start)))
            Text(Self.timeText(seconds))
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(.white.opacity(0.75))
        }
    }

    private var localVideoPreview: some View {
        ZStack {
            if let localTrack = media.localVideoTrack {
                LiveKitVideoTile(track: localTrack)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.white.opacity(0.08)
                Image(systemName: "video.slash.fill")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(.white.opacity(0.55))
            }
        }
        .frame(width: 104, height: 148)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.2), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.3), radius: 10, y: 4)
    }

    private var videoControls: some View {
        VStack(spacing: 18) {
            if session.phase == .connected {
                HStack(spacing: 46) {
                    controlButton(
                        icon: session.muted ? "mic.slash.fill" : "mic.fill",
                        title: session.muted ? "取消静音" : "静音",
                        active: session.muted
                    ) {
                        app.toggleCallMute()
                    }
                    controlButton(
                        icon: "arrow.triangle.2.circlepath.camera",
                        title: "翻转",
                        active: false
                    ) {
                        app.switchCallCamera()
                    }
                    controlButton(
                        icon: session.speakerOn ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        title: session.speakerOn ? "扬声器" : "听筒",
                        active: session.speakerOn
                    ) {
                        app.toggleCallSpeaker()
                    }
                }
            }
            hangupButton(title: session.phase == .connecting ? "取消" : "挂断")
        }
    }

    // MARK: - 按钮

    private func hangupButton(title: String) -> some View {
        VStack(spacing: 8) {
            Button {
                if session.phase == .ended {
                    app.dismissCallUI()
                } else {
                    app.endCall()
                }
            } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 66, height: 66)
                    .background(OCTheme.danger)
                    .clipShape(Circle())
                    .shadow(color: OCTheme.danger.opacity(0.4), radius: 14, y: 6)
            }
            .buttonStyle(.plain)
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.65))
        }
    }

    private func incomingButton(
        icon: String,
        title: String,
        tint: Color,
        busy: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 8) {
            Button(action: action) {
                ZStack {
                    Circle()
                        .fill(tint)
                        .frame(width: 66, height: 66)
                    if busy {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
                .shadow(color: tint.opacity(0.4), radius: 14, y: 6)
            }
            .buttonStyle(.plain)
            .disabled(busy)
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.65))
        }
    }

    private func controlButton(
        icon: String,
        title: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 8) {
            Button(action: action) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white.opacity(active ? 1 : 0.78))
                    .frame(width: 58, height: 58)
                    .background(Color.white.opacity(active ? 0.24 : 0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.65))
        }
    }

    static func timeText(_ seconds: Int) -> String {
        let total = max(0, seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}
