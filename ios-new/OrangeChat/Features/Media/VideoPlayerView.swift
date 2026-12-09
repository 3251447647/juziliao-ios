import SwiftUI
import AVKit

/// 全屏视频播放：AVPlayer + 系统播放控件，进入自动播放、退出暂停释放。
struct VideoPlayerView: View {
    let url: String
    var title: String = ""

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            OCTheme.viewerCanvas
                .ignoresSafeArea()

            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea(edges: .bottom)
            } else if failed {
                VStack(spacing: 10) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 32, weight: .light))
                    Text("视频不可用")
                        .font(.system(size: 14))
                }
                .foregroundColor(.white.opacity(0.75))
            } else {
                ProgressView()
                    .tint(.white)
            }

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
            }
        }
        .statusBarHidden(true)
        .onAppear {
            // 全屏看视频允许横屏（工程其它页面都是竖屏）。
            OrientationLock.set(.allButUpsideDown)
            prepare()
        }
        .onDisappear {
            OrientationLock.reset()
            teardown()
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(OCTheme.mediaChromeFill)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")

            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private func prepare() {
        guard player == nil else { return }
        guard let target = Endpoints.mediaURL(url) else {
            failed = true
            return
        }
        let item = AVPlayer(url: target)
        player = item
        item.play()
    }

    private func teardown() {
        player?.pause()
        player = nil
    }
}
