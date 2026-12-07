import SwiftUI
import AVFoundation

/// 扫一扫：AVFoundation 实时取景识别二维码；不可用时给出提示，不崩。
struct ScannerView: View {
    let onResult: (String) -> Void
    let onCancel: () -> Void

    @State private var errorText: String?
    @State private var handled = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if let errorText {
                    VStack(spacing: 14) {
                        Image(systemName: "camera.badge.ellipsis")
                            .font(.system(size: 42, weight: .light))
                            .foregroundColor(.white.opacity(0.8))
                        Text(errorText)
                            .font(.system(size: 14))
                            .foregroundColor(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                        Button {
                            openSettings()
                        } label: {
                            Text("去设置")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 24)
                                .frame(height: 40)
                                .background(OCTheme.primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    QRScannerLayer(
                        onCode: { code in
                            guard !handled else { return }
                            handled = true
                            onResult(code)
                        },
                        onError: { message in
                            errorText = message
                        }
                    )
                    .ignoresSafeArea(edges: .bottom)

                    overlayFrame
                }

                VStack {
                    HStack {
                        button("取消") {
                            onCancel()
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    Spacer()
                }
            }
            .navigationTitle("扫一扫")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .onAppear { AudioSession.prepareForScan() }
        }
    }

    private var overlayFrame: some View {
        VStack {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.9), lineWidth: 2)
                    .frame(width: 230, height: 230)
                Text("将二维码放入框内，即可自动识别")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.85))
                    .offset(y: 140)
            }
            Spacer()
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString),
              UIApplication.shared.canOpenURL(url) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

private enum AudioSession {
    static func prepareForScan() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
    }
}

/// AVCaptureSession 包装：首帧就绪后回调解码结果。
private struct QRScannerLayer: UIViewRepresentable {
    let onCode: (String) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode, onError: onError)
    }

    func makeUIView(context: Context) -> ScannerContainerView {
        let view = ScannerContainerView()
        view.backgroundColor = .black
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: ScannerContainerView, context: Context) {}

    static func dismantleUIView(_ uiView: ScannerContainerView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        private let onCode: (String) -> Void
        private let onError: (String) -> Void
        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "oc.scanner.session")
        private weak var previewLayer: AVCaptureVideoPreviewLayer?
        private var configured = false

        init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
            self.onCode = onCode
            self.onError = onError
        }

        func attach(to view: UIView) {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                start()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async {
                        if granted {
                            self.start()
                        } else {
                            self.fail("没有相机权限，请在系统设置中开启后重试")
                        }
                    }
                }
            default:
                fail("没有相机权限，请在系统设置中开启后重试")
            }

            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.addSublayer(layer)
            previewLayer = layer
        }

        private func start() {
            guard !configured else {
                resume()
                return
            }
            guard let device = AVCaptureDevice.default(for: .video) else {
                fail("未找到可用的摄像头")
                return
            }
            guard let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                fail("无法启动摄像头")
                return
            }
            session.beginConfiguration()
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            if session.canAddOutput(output) {
                session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
                if output.availableMetadataObjectTypes.contains(.qr) {
                    output.metadataObjectTypes = [.qr]
                } else {
                    session.commitConfiguration()
                    fail("当前设备不支持二维码识别")
                    return
                }
            } else {
                session.commitConfiguration()
                fail("无法启动二维码识别")
                return
            }
            session.commitConfiguration()
            session.sessionPreset = .high
            configured = true
            resume()
        }

        private func resume() {
            queue.async {
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }

        func stop() {
            queue.async {
                if self.session.isRunning {
                    self.session.stopRunning()
                }
            }
        }

        private func fail(_ message: String) {
            DispatchQueue.main.async {
                self.onError(message)
            }
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            for object in metadataObjects {
                guard let readable = object as? AVMetadataMachineReadableCodeObject,
                      let value = readable.stringValue,
                      !value.isEmpty else { continue }
                stop()
                onCode(value)
                return
            }
        }
    }
}

private final class ScannerContainerView: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        for layer in layer.sublayers ?? [] where layer is AVCaptureVideoPreviewLayer {
            layer.frame = bounds
        }
    }
}