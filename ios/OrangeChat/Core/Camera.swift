import SwiftUI
import Foundation
import UIKit
import AVFoundation

/// 相机入口：先确认授权状态，被拒时给出用途说明与「去设置」，避免直接弹黑屏取景。
@MainActor
struct CameraPicker: View {
    var allowsEditing: Bool = false
    var onImage: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var requesting = false

    var body: some View {
        SwiftUI.Group {
            if status == .authorized {
                CameraImagePicker(allowsEditing: allowsEditing, onImage: onImage)
                    .ignoresSafeArea()
            } else if status == .denied || status == .restricted {
                permissionView
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(OCTheme.primary)
                    Text("正在请求相机权限…")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { await requestAccess() }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .onChange(of: scenePhase) { phase in
            guard phase == .active else { return }
            status = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }

    private var permissionView: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.fill")
                .font(.system(size: 34, weight: .medium))
                .foregroundColor(OCTheme.primary)
            Text("需要相机权限")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(OCTheme.text)
            Text("拍摄照片需要使用相机，仅在你主动拍照时开启。请到系统设置中允许橘子聊访问相机。")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 32)

            Button {
                OCPermission.openSettings()
            } label: {
                Text("去设置")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 30)
                    .frame(height: 42)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(OCPressButtonStyle())

            Button {
                dismiss()
            } label: {
                Text("取消")
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func requestAccess() async {
        guard !requesting else { return }
        requesting = true
        let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVCaptureDevice.requestAccess(for: .video) { allowed in
                continuation.resume(returning: allowed)
            }
        }
        requesting = false
        status = granted ? .authorized : AVCaptureDevice.authorizationStatus(for: .video)
    }
}

private struct CameraImagePicker: UIViewControllerRepresentable {
    var allowsEditing: Bool = false
    var onImage: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = allowsEditing
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraImagePicker

        init(parent: CameraImagePicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage) {
                parent.onImage(image)
            }
            picker.dismiss(animated: true)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}

final class ScannerController: NSObject, AVCaptureMetadataOutputObjectsDelegate {
    let session = AVCaptureSession()

    var onCode: ((String) -> Void)?

    private var configured = false
    private var lastValue = ""
    private var lastScanTime = Date.distantPast

    func configure() {
        guard !configured else { return }
        configured = true
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            output.metadataObjectTypes = [.qr, .ean13, .ean8, .code128]
        }
        session.commitConfiguration()
    }

    func start() {
        configure()
        guard !session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.startRunning()
        }
    }

    func stop() {
        guard session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.stopRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue, !value.isEmpty else {
            return
        }
        let now = Date()
        if value == lastValue, now.timeIntervalSince(lastScanTime) < 2 {
            return
        }
        lastValue = value
        lastScanTime = now
        onCode?(value)
    }
}

final class ScannerPreviewView: UIView {
    private var previewLayer: AVCaptureVideoPreviewLayer?

    func attach(session: AVCaptureSession) {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        self.layer.addSublayer(layer)
        previewLayer = layer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}

struct CameraScannerView: UIViewRepresentable {
    var onCode: (String) -> Void

    func makeUIView(context: Context) -> ScannerPreviewView {
        let view = ScannerPreviewView()
        view.backgroundColor = .black
        context.coordinator.onCode = onCode
        context.coordinator.configure()
        view.attach(session: context.coordinator.session)
        context.coordinator.start()
        return view
    }

    func updateUIView(_ uiView: ScannerPreviewView, context: Context) {}

    func makeCoordinator() -> ScannerController {
        ScannerController()
    }

    static func dismantleUIView(_ uiView: ScannerPreviewView, coordinator: ScannerController) {
        coordinator.stop()
    }
}
