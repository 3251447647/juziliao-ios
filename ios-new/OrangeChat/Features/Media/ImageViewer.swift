import SwiftUI
import UIKit
import Photos

/// fullScreenCover 的入参：一组图片地址 + 初始下标。
struct ImageViewerRequest: Identifiable {
    let urls: [String]
    let initialIndex: Int

    var id: String {
        "\(initialIndex)-\(urls.joined(separator: "|"))"
    }

    init(urls: [String], initialIndex: Int = 0) {
        self.urls = urls
        self.initialIndex = initialIndex
    }
}

/// 全屏图片查看：左右翻页、双指缩放、双击放大、保存到相册。
struct ImageViewer: View {
    let urls: [String]
    let initialIndex: Int

    @Environment(\.dismiss) private var dismiss
    @State private var selection: Int
    @State private var saving = false
    @State private var notice: String?

    init(urls: [String], initialIndex: Int = 0) {
        let cleaned = urls.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let safeIndex = cleaned.isEmpty ? 0 : min(max(0, initialIndex), cleaned.count - 1)
        self.urls = cleaned
        self.initialIndex = safeIndex
        _selection = State(initialValue: safeIndex)
    }

    var body: some View {
        ZStack {
            OCTheme.viewerCanvas
                .ignoresSafeArea()

            if urls.isEmpty {
                Text("图片不可用")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.75))
            } else {
                TabView(selection: $selection) {
                    ForEach(Array(urls.enumerated()), id: \.offset) { item in
                        ZoomableImage(url: item.element)
                            .tag(item.offset)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
            }
        }
        .statusBarHidden(true)
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(OCTheme.scrimBar)
                    .clipShape(Capsule())
                    .padding(.bottom, 32)
                    .transition(.opacity)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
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

            Spacer(minLength: 0)

            if urls.count > 1 {
                Text("\(selection + 1) / \(urls.count)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(OCTheme.card)
                    .frame(maxWidth: .infinity)
            }

            Spacer(minLength: 0)

            Button(action: saveCurrent) {
                ZStack {
                    Circle()
                        .fill(OCTheme.mediaChromeFill)
                        .frame(width: 38, height: 38)
                    if saving {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.75)
                    } else {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(saving || urls.isEmpty)
            .accessibilityLabel("保存到相册")
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    private func saveCurrent() {
        guard !saving, selection >= 0, selection < urls.count,
              let remote = Endpoints.mediaURL(urls[selection]) else {
            showNotice("图片不可用")
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                let (data, response) = try await URLSession.shared.data(from: remote)
                if let http = response as? HTTPURLResponse,
                   !(200..<300).contains(http.statusCode) {
                    throw ImageSaveError.download
                }
                guard let image = UIImage(data: data) else {
                    throw ImageSaveError.decode
                }
                let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                guard status == .authorized || status == .limited else {
                    throw ImageSaveError.denied
                }
                try await saveToLibrary(image)
                showNotice("已保存到相册")
            } catch ImageSaveError.denied {
                showNotice("没有相册权限，请到系统设置中开启")
            } catch {
                showNotice("保存失败，请稍后重试")
            }
        }
    }

    private func saveToLibrary(_ image: UIImage) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { success, error in
                if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: error ?? ImageSaveError.download)
                }
            }
        }
    }

    private func showNotice(_ text: String) {
        withAnimation(.easeInOut(duration: 0.16)) {
            notice = text
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard notice == text else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                notice = nil
            }
        }
    }
}

private enum ImageSaveError: Error {
    case download
    case decode
    case denied
}

/// 单张可缩放图片：加载走 Core 的 ImagePipeline（内存缓存 + 下采样）。
private struct ZoomableImage: View {
    let url: String

    @State private var image: UIImage?
    @State private var failed = false
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width, height: geo.size.height)
                } else if failed {
                    VStack(spacing: 8) {
                        Image(systemName: "photo")
                            .font(.system(size: 30, weight: .light))
                        Text("图片加载失败")
                            .font(.system(size: 13))
                    }
                    .foregroundColor(.white.opacity(0.72))
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .scaleEffect(scale)
            .offset(offset)
            .contentShape(Rectangle())
            .gesture(magnification)
            .gesture(dragGesture(limit: geo.size))
            .onTapGesture(count: 2) {
                toggleZoom(in: geo.size)
            }
            .task(id: url) {
                await load()
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var magnification: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(max(baseScale * value, 1), 4)
            }
            .onEnded { _ in
                baseScale = scale
                if scale <= 1.01 {
                    resetZoom()
                }
            }
    }

    /// 拖动仅在放大时生效，并把位移钳制在「图片比屏幕多出来的部分」内，
    /// 否则可以把图拖出屏幕，只剩黑底。
    private func dragGesture(limit size: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1.01 else { return }
                let maxX = max(0, (size.width * scale - size.width) / 2)
                let maxY = max(0, (size.height * scale - size.height) / 2)
                offset = CGSize(
                    width: min(max(baseOffset.width + value.translation.width, -maxX), maxX),
                    height: min(max(baseOffset.height + value.translation.height, -maxY), maxY)
                )
            }
            .onEnded { _ in
                baseOffset = offset
            }
    }

    private func toggleZoom(in size: CGSize) {
        withAnimation(.easeOut(duration: 0.2)) {
            if scale > 1.01 {
                scale = 1
                baseScale = 1
                offset = .zero
                baseOffset = .zero
            } else {
                scale = 2.4
                baseScale = 2.4
                offset = .zero
                baseOffset = .zero
            }
        }
    }

    private func resetZoom() {
        withAnimation(.easeOut(duration: 0.18)) {
            scale = 1
            baseScale = 1
            offset = .zero
            baseOffset = .zero
        }
    }

    private func load() async {
        image = nil
        failed = false
        guard let target = Endpoints.mediaURL(url) else {
            failed = true
            return
        }
        let cached = ImagePipeline.shared.cached(for: target, maxPixelSize: 2400)
        if let cached {
            image = cached
            return
        }
        let loaded = await ImagePipeline.shared.image(for: target, maxPixelSize: 2400)
        guard !Task.isCancelled else { return }
        image = loaded
        failed = loaded == nil
    }
}
