import AVFoundation
import CoreTransferable
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// PhotosPicker 的视频转存：系统把视频写成临时文件，读取方负责用完删除。
struct MovieFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("oc-video-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mp4" : received.file.pathExtension
            let target = directory.appendingPathComponent("video.\(ext)")
            try FileManager.default.copyItem(at: received.file, to: target)
            return MovieFile(url: target)
        }
    }
}

/// 发送视频所需的元数据：时长（秒）+ 视频像素宽高。
/// 对齐 Android `VideoUtil.durationSeconds` / `MediaMeta.videoSize`。
enum ChatVideoMeta {
    struct VideoInfo {
        let duration: Int
        let width: Int
        let height: Int
        let milliseconds: Int64
    }

    static func read(fileURL: URL) async -> VideoInfo? {
        let asset = AVURLAsset(url: fileURL)
        let stored: Int
        do {
            let duration = try await asset.load(.duration)
            stored = Int(CMTimeGetSeconds(duration).rounded())
        } catch {
            return nil
        }
        // 时长向下取整后再保底 1 秒；毫秒值单独给消息体 duration 字段。
        let seconds: Int = max(1, stored)
        var width = 0
        var height = 0
        if let tracks = try? await asset.loadTracks(withMediaType: .video), let track = tracks.first {
            if let size = try? await track.load(.naturalSize) {
                width = Int(abs(size.width).rounded())
                height = Int(abs(size.height).rounded())
            }
            if let transform = try? await track.load(.preferredTransform) {
                let rotated = transform.a == 0 && transform.b == 1 && transform.c == -1 && transform.d == 0
                let flipped = transform.a == 0 && transform.b == -1 && transform.c == 1 && transform.d == 0
                if (rotated || flipped), width > 0, height > 0 {
                    swap(&width, &height)
                }
            }
        }
        return VideoInfo(duration: seconds, width: width, height: height, milliseconds: max(1, stored) * 1000)
    }
}

/// 「拍摄」：系统相机拍照，返回 JPEG（UIImagePickerController 不支持拍摄视频，视频走相册）。
struct ChatCameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = ["public.image"]
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImage: onImage, dismiss: dismiss)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onImage: (UIImage) -> Void
        private let dismiss: DismissAction

        init(onImage: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onImage = onImage
            self.dismiss = dismiss
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                onImage(image)
            }
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}