import SwiftUI
import Foundation
import Photos
import UIKit
import AVKit
import AVFoundation

struct ImageViewerSource: Identifiable {
    let id = UUID()
    let url: URL?
    let localPath: String?
    let image: UIImage?
    /// 视频项：远程地址或本地临时文件，二者取非空（本地优先）。
    let videoUrl: URL?
    let videoLocalPath: String?

    init(
        url: URL?,
        localPath: String? = nil,
        image: UIImage? = nil,
        videoUrl: URL? = nil,
        videoLocalPath: String? = nil
    ) {
        self.url = url
        self.localPath = localPath
        self.image = image
        self.videoUrl = videoUrl
        self.videoLocalPath = videoLocalPath
    }

    var isVideo: Bool { videoUrl != nil || videoLocalPath != nil }

    var resolvedVideoURL: URL? {
        if let videoLocalPath, !videoLocalPath.isEmpty {
            return URL(fileURLWithPath: videoLocalPath)
        }
        return videoUrl
    }
}

struct VideoPlaybackItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// 全屏视频播放（AVPlayerViewController 包装），关闭时暂停并释放播放器。
/// 播放方向跟随素材比例：横屏视频横屏播放，竖屏视频保持竖屏。
struct FullScreenVideoPlayer: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let player = AVPlayer(url: url)
        controller.player = player
        controller.videoGravity = .resizeAspect
        context.coordinator.player = player
        context.coordinator.observeOrientation(of: player.currentItem)
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        guard let player = controller.player else { return }
        if (player.currentItem?.asset as? AVURLAsset)?.url != url {
            let item = AVPlayerItem(url: url)
            player.replaceCurrentItem(with: item)
            context.coordinator.observeOrientation(of: item)
            player.play()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.player?.pause()
        controller.player = nil
        coordinator.stopObserving()
        // 退出视频回到竖屏应用，避免列表页停留在横屏。
        OrientationLock.reset()
    }

    final class Coordinator {
        var player: AVPlayer?

        private var sizeObservation: NSKeyValueObservation?
        private var lastIsLandscape: Bool?

        /// 只按素材比例切一次方向：KVO 后续回调方向不变时不再强制旋转，用户手动旋转不会被改回。
        func observeOrientation(of item: AVPlayerItem?) {
            stopObserving()
            guard let item else { return }
            sizeObservation = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] item, _ in
                let size = item.presentationSize
                Task { @MainActor in
                    self?.applyOrientation(forPixelSize: size)
                }
            }
            // presentationSize 在部分容器上为 .zero，读轨道 naturalSize 兜底。
            Task { @MainActor [weak self] in
                guard let asset = item.asset as? AVURLAsset else { return }
                let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
                guard let track = tracks.first else { return }
                let natural = (try? await track.load(.naturalSize)) ?? .zero
                let transform = (try? await track.load(.preferredTransform)) ?? .identity
                let transformed = natural.applying(transform)
                self?.applyOrientation(
                    forPixelSize: CGSize(width: abs(transformed.width), height: abs(transformed.height))
                )
            }
        }

        func stopObserving() {
            sizeObservation?.invalidate()
            sizeObservation = nil
        }

        @MainActor
        private func applyOrientation(forPixelSize size: CGSize) {
            guard size.width > 1, size.height > 1 else { return }
            let isLandscape = size.width > size.height
            guard lastIsLandscape != isLandscape else { return }
            lastIsLandscape = isLandscape
            OrientationLock.set(isLandscape ? .landscape : .portrait)
        }
    }
}

struct ImageViewerItem: Identifiable {
    let id = UUID()
    let sources: [ImageViewerSource]
    let initialIndex: Int

    init(sources: [ImageViewerSource], initialIndex: Int = 0) {
        self.sources = sources
        self.initialIndex = initialIndex
    }

    init(urls: [URL?], initialIndex: Int = 0) {
        self.init(
            sources: urls.map { ImageViewerSource(url: $0) },
            initialIndex: initialIndex
        )
    }

    init(url: URL?, localImage: UIImage?) {
        self.init(
            sources: [ImageViewerSource(url: url, image: localImage)],
            initialIndex: 0
        )
    }
}

struct ImageViewer: View {
    let item: ImageViewerItem

    @Environment(\.dismiss) private var dismiss

    @State private var index: Int
    @State private var toast: String?
    @State private var saving = false
    @State private var showPhotoPermissionAlert = false

    init(item: ImageViewerItem) {
        self.item = item
        let count = max(item.sources.count, 1)
        _index = State(initialValue: min(max(item.initialIndex, 0), count - 1))
    }

    private var count: Int { max(item.sources.count, 1) }

    private var currentSource: ImageViewerSource? {
        guard item.sources.indices.contains(index) else { return item.sources.first }
        return item.sources[index]
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if item.sources.isEmpty {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
            } else {
                TabView(selection: $index) {
                    ForEach(item.sources.indices, id: \.self) { page in
                        SwiftUI.Group {
                            if item.sources[page].isVideo {
                                ViewerVideoPage(source: item.sources[page])
                            } else {
                                ViewerPage(source: item.sources[page])
                            }
                        }
                        .tag(page)
                    }
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
                .ignoresSafeArea()
            }

            VStack {
                HStack(spacing: 12) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 38, height: 38)
                            .background(Color.black.opacity(0.35))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if count > 1 {
                        Text("\(index + 1) / \(count)")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Color.black.opacity(0.35))
                            .clipShape(Capsule())
                    }

                    Spacer()

                    Button {
                        saveCurrent()
                    } label: {
                        ZStack {
                            if saving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            } else {
                                Image(systemName: "arrow.down.to.line")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(Color.black.opacity(0.35))
                        .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving || currentSource?.isVideo == true)
                    .opacity(currentSource?.isVideo == true ? 0 : 1)
                    .accessibilityLabel(saving ? "正在保存" : "保存图片")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()
            }

            if let toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.black.opacity(0.7))
                        .clipShape(Capsule())
                        .padding(.bottom, 40)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .onChange(of: index) { _ in
            saving = false
        }
        .alert("需要相册权限", isPresented: $showPhotoPermissionAlert) {
            Button("去设置") {
                OCPermission.openSettings()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("保存图片需要使用相册权限，请在系统设置中允许橘子聊添加照片。")
        }
    }

    private func saveCurrent() {
        guard !saving, let source = currentSource else { return }
        if let image = source.image {
            saving = true
            saveToAlbum(image)
            return
        }
        if let path = source.localPath, let local = ImageUtil.loadLocal(path: path) {
            saving = true
            saveToAlbum(local)
            return
        }
        guard let url = source.url else {
            showToast("保存失败")
            return
        }
        saving = true
        Task {
            let image = await ImageCache.shared.image(for: url)
            await MainActor.run {
                if let image {
                    saveToAlbum(image)
                } else {
                    saving = false
                    showToast("保存失败")
                }
            }
        }
    }

    private func saveToAlbum(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    saving = false
                    showPhotoPermissionAlert = true
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }) { success, _ in
                    DispatchQueue.main.async {
                        saving = false
                        showToast(success ? "已保存到相册" : "保存失败")
                    }
                }
            }
        }
    }

    private func showToast(_ text: String) {
        withAnimation {
            toast = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if toast == text {
                withAnimation {
                    toast = nil
                }
            }
        }
    }
}

// MARK: - 视频页：居中播放按钮，点击全屏播放

private struct ViewerVideoPage: View {
    let source: ImageViewerSource

    @State private var showPlayer = false

    var body: some View {
        ZStack {
            Color.black

            Button {
                showPlayer = true
            } label: {
                ZStack {
                    Image(systemName: "play.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 68, height: 68)
                        .background(Color.black.opacity(0.42))
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1))
                }
            }
            .buttonStyle(.plain)
            .disabled(source.resolvedVideoURL == nil)
            .accessibilityLabel("播放视频")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .fullScreenCover(isPresented: $showPlayer) {
            if let url = source.resolvedVideoURL {
                FullScreenVideoPlayer(url: url)
                    .ignoresSafeArea()
                    .overlay(alignment: .topTrailing) {
                        Button {
                            showPlayer = false
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.black.opacity(0.5))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(14)
                        .accessibilityLabel("关闭视频")
                    }
            }
        }
    }
}

// MARK: - 单页：双击缩放 / 双指缩放 / 放大后拖动

private struct ViewerPage: View {
    let source: ImageViewerSource

    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(offset)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                scale = min(max(lastScale * value, 1), 4)
                            }
                            .onEnded { _ in
                                lastScale = scale
                                if scale <= 1 {
                                    offset = .zero
                                    lastOffset = .zero
                                }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture()
                            .onChanged { value in
                                guard scale > 1 else { return }
                                offset = CGSize(
                                    width: lastOffset.width + value.translation.width,
                                    height: lastOffset.height + value.translation.height
                                )
                            }
                            .onEnded { _ in
                                lastOffset = offset
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scale = scale > 1 ? 1 : 2
                            lastScale = scale
                            if scale <= 1 {
                                offset = .zero
                                lastOffset = .zero
                            }
                        }
                    }
            } else {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: source.id) {
            if let local = source.image {
                image = local
                return
            }
            if let path = source.localPath, let local = ImageUtil.loadLocal(path: path) {
                image = local
                return
            }
            let loaded = await ImageCache.shared.image(
                for: source.url,
                maxPixelSize: 2400
            )
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
