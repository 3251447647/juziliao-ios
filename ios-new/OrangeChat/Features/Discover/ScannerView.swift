import SwiftUI
import AVFoundation
import PhotosUI
import CoreImage
import UIKit

/// 扫一扫：整屏相机取景 + 中央 236 取景框 + 顶栏（返回 / 扫一扫 / 我的二维码）+ 底部说明与相册入口。
/// 结构对齐 Android `ScanScreen`；相机不可用、权限被拒时给出说明，不崩。
struct ScannerView: View {
    let onResult: (String) -> Void
    let onCancel: () -> Void

    @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var errorText: String?
    @State private var handled = false
    @State private var resolving = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false
    @State private var showMine = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if permission == .authorized {
                    ScannerPreviewLayer(
                        onCode: { code in
                            handle(code)
                        },
                        onError: { message in
                            errorText = message
                        }
                    )
                    .ignoresSafeArea()

                    Color.black.opacity(0.18)
                        .ignoresSafeArea()

                    scanFrame
                        .allowsHitTesting(false)

                    VStack(spacing: 0) {
                        Spacer()
                        bottomHints
                    }
                } else {
                    permissionBody
                }

                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.card)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.4))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .padding(.bottom, 20)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .onAppear {
                permission = AVCaptureDevice.authorizationStatus(for: .video)
                requestPermissionIfNeeded()
            }
            .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
            .onChange(of: pickerItem) { item in
                guard let item else { return }
                decodePicked(item)
            }
            .navigationDestination(isPresented: $showMine) {
                MyQRCodeView()
            }
        }
    }

    // MARK: - 顶栏

    /// Android：44 高返回按钮 + 居中 17 Medium「扫一扫」+ 右侧 13「我的二维码」，黑 28% 底。
    private var topBar: some View {
        ZStack {
            HStack {
                Button {
                    onCancel()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(OCTheme.card)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")

                Spacer(minLength: 0)

                Button {
                    showMine = true
                } label: {
                    Text("我的二维码")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.card)
                        .padding(.horizontal, 8)
                        .frame(height: 44)
                }
                .buttonStyle(.plain)
            }

            Text("扫一扫")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(OCTheme.card)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.28))
    }

    // MARK: - 取景框

    /// Android：中央 236 方块，四角 30 长、3.5 粗白色圆头线段。
    private var scanFrame: some View {
        ZStack {
            ScanCornerFrame()
                .stroke(OCTheme.card, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            if resolving {
                ZStack {
                    Color.black.opacity(0.45)
                    VStack(spacing: 8) {
                        ProgressView()
                            .tint(OCTheme.card)
                        Text("正在识别…")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.card)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .frame(width: 236, height: 236)
    }

    // MARK: - 底部提示

    private var bottomHints: some View {
        VStack(spacing: 0) {
            Text("将二维码放入框内，即可自动扫描")
                .font(.system(size: 13))
                .foregroundColor(OCTheme.card)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.4))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text("支持橘子聊二维码与橘子号")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.card.opacity(0.72))
                .padding(.top, 10)

            Button {
                showPicker = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 16))
                    Text("从相册选择二维码")
                        .font(.system(size: 12))
                }
                .foregroundColor(OCTheme.card)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Color.black.opacity(0.32))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
        .padding(.bottom, 56)
    }

    // MARK: - 权限

    private var permissionBody: some View {
        VStack(spacing: 0) {
            Text(permission == .denied || permission == .restricted ? "相机权限已关闭" : "需要相机权限才能扫一扫")
                .font(.system(size: 15))
                .foregroundColor(OCTheme.card)

            Text(
                permission == .denied || permission == .restricted
                    ? "扫一扫需要使用相机识别二维码，请前往系统设置开启"
                    : "我们只使用相机识别二维码，不会保存画面"
            )
            .font(.system(size: 11))
            .foregroundColor(OCTheme.card.opacity(0.7))
            .multilineTextAlignment(.center)
            .padding(.top, 6)

            Button {
                if permission == .denied || permission == .restricted {
                    openSettings()
                } else {
                    requestCamera()
                }
            } label: {
                Text(permission == .denied || permission == .restricted ? "去设置" : "允许相机权限")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.white)
                    .frame(width: 220, height: 50)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 18)

            Button {
                showPicker = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 16))
                    Text("从相册选择二维码")
                        .font(.system(size: 12))
                }
                .foregroundColor(OCTheme.card)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Color.black.opacity(0.32))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 10)
        }
        .padding(.horizontal, 40)
    }

    private func requestPermissionIfNeeded() {
        guard permission == .notDetermined else { return }
        requestCamera()
    }

    private func requestCamera() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                permission = granted ? .authorized : AVCaptureDevice.authorizationStatus(for: .video)
            }
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString),
              UIApplication.shared.canOpenURL(url) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    // MARK: - 识别

    private func handle(_ code: String) {
        guard !handled else { return }
        handled = true
        resolving = true
        onResult(code)
    }

    private func decodePicked(_ item: PhotosPickerItem) {
        guard !resolving, !handled else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let cgImage = image.cgImage else {
                pickerItem = nil
                errorText = "不是有效的橘子聊二维码"
                return
            }
            pickerItem = nil
            guard let detector = CIDetector(
                ofType: CIDetectorTypeQRCode,
                context: nil,
                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
            ) else {
                errorText = "不是有效的橘子聊二维码"
                return
            }
            let features = detector.features(in: CIImage(cgImage: cgImage))
            guard let payload = features.compactMap({
                ($0 as? CIQRCodeFeature)?.messageString
            }).first(where: { !$0.isEmpty }) else {
                errorText = "不是有效的橘子聊二维码"
                return
            }
            handle(payload)
        }
    }
}

// MARK: - 取景框四角

/// 只画四个角的圆头折线（对齐 Android `ScanFrame` 的 8 条线段）。
private struct ScanCornerFrame: Shape {
    func path(in rect: CGRect) -> Path {
        let length: CGFloat = 30
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))

        path.move(to: CGPoint(x: rect.maxX - length, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + length))

        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - length))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - length, y: rect.maxY))

        path.move(to: CGPoint(x: rect.minX + length, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - length))
        return path
    }
}

// MARK: - 相机取景

private struct ScannerPreviewLayer: UIViewRepresentable {
    var onCode: (String) -> Void
    var onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCode: onCode, onError: onError)
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        context.coordinator.onCode = onCode
        context.coordinator.onError = onError
    }

    static func dismantleUIView(_ uiView: PreviewView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: (String) -> Void
        var onError: (String) -> Void

        private let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "oc.scanner.session")
        private var configured = false
        private var lastValue = ""
        private var lastScanAt = Date.distantPast

        init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
            self.onCode = onCode
            self.onError = onError
        }

        func attach(to view: PreviewView) {
            view.previewLayer?.videoGravity = .resizeAspectFill
            view.previewLayer?.session = session
            configureIfNeeded()
            start()
        }

        func stop() {
            let session = self.session
            queue.async {
                if session.isRunning { session.stopRunning() }
            }
        }

        private func configureIfNeeded() {
            guard !configured else { return }
            configured = true
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                reportError("相机启动失败，请稍后重试")
                return
            }
            session.beginConfiguration()
            if session.canSetSessionPreset(.high) {
                session.sessionPreset = .high
            }
            if session.canAddInput(input) {
                session.addInput(input)
            } else {
                session.commitConfiguration()
                reportError("相机启动失败，请稍后重试")
                return
            }
            let output = AVCaptureMetadataOutput()
            var addedOutput = false
            if session.canAddOutput(output) {
                session.addOutput(output)
                addedOutput = true
            }
            session.commitConfiguration()
            if addedOutput {
                output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
                let available = output.availableMetadataObjectTypes
                guard available.contains(.qr) else {
                    reportError("相机启动失败，请稍后重试")
                    return
                }
                output.metadataObjectTypes = [.qr]
            }
        }

        private func start() {
            let session = self.session
            queue.async {
                if !session.isRunning { session.startRunning() }
            }
        }

        private func reportError(_ message: String) {
            let handler = onError
            DispatchQueue.main.async {
                handler(message)
            }
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = object.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { return }
            let now = Date()
            if value == lastValue, now.timeIntervalSince(lastScanAt) < 2 { return }
            lastValue = value
            lastScanAt = now
            onCode(value)
        }
    }
}