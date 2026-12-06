import SwiftUI
import Foundation
import AVFoundation
import UIKit
import PhotosUI
import CoreImage

@MainActor
struct ScannerView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var scanned = false
    @State private var errorText: String?
    @State private var targetUserId: Int?
    @State private var showProfile = false
    @State private var targetGroupId: Int?
    @State private var showGroupProfile = false
    @State private var previewGroup: GroupSummary?
    @State private var showGroupPreview = false
    @State private var showMyQR = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if permission == .authorized {
                    CameraScannerView(onCode: handleCode)
                        .ignoresSafeArea()
                    scanOverlay
                } else if permission == .denied || permission == .restricted {
                    permissionView
                } else {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                }

                topBar
            }
            .toolbar(.hidden, for: .navigationBar)
            .ocHidesTabBar()
            .navigationDestination(isPresented: $showProfile) {
                if let targetUserId {
                    UserProfileView(userId: targetUserId)
                }
            }
            .navigationDestination(isPresented: $showGroupProfile) {
                if let targetGroupId {
                    GroupProfileView(groupId: targetGroupId)
                }
            }
            .navigationDestination(isPresented: $showGroupPreview) {
                if let previewGroup {
                    GroupPreviewView(group: previewGroup)
                }
            }
            .sheet(isPresented: $showMyQR) {
                NavigationStack {
                    MyQRCodeView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") {
                                    showMyQR = false
                                }
                            }
                        }
                }
            }
            .task {
                await requestCameraIfNeeded()
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { newValue in
                guard let newValue else { return }
                Task {
                    await handlePhotoItem(newValue)
                }
            }
            .onChange(of: showProfile) { value in
                if !value {
                    scanned = false
                }
            }
            .onChange(of: showGroupProfile) { value in
                if !value {
                    scanned = false
                }
            }
            .onChange(of: showGroupPreview) { value in
                if !value {
                    scanned = false
                }
            }
        }
    }

    private var topBar: some View {
        VStack {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.35))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        showPhotoPicker = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 13, weight: .medium))
                            Text("从相册选择")
                                .font(.system(size: 13))
                                .lineLimit(1)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Color.black.opacity(0.35))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        showMyQR = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "qrcode")
                                .font(.system(size: 13, weight: .medium))
                            Text("我的二维码")
                                .font(.system(size: 13))
                                .lineLimit(1)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Color.black.opacity(0.35))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            Spacer()

            Text("扫一扫")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.white.opacity(0.9))
                .padding(.bottom, 36)
        }
    }

    private var scanOverlay: some View {
        GeometryReader { proxy in
            let side = min(250, max(180, proxy.size.width - 88))
            let rect = CGRect(
                x: (proxy.size.width - side) / 2,
                y: (proxy.size.height - side) / 2 - 20,
                width: side,
                height: side
            )
            ZStack {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: proxy.size))
                    path.addRoundedRect(in: rect, cornerSize: CGSize(width: 18, height: 18))
                }
                .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(OCTheme.primary, lineWidth: 3)
                    .frame(width: side, height: side)
                    .position(x: rect.midX, y: rect.midY)

                VStack(spacing: 8) {
                    Text("将二维码放入框内，即可自动扫描")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.9))
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 13))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(OCTheme.danger)
                            .clipShape(Capsule())
                    }
                }
                .position(x: proxy.size.width / 2, y: rect.maxY + 52)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    private var permissionView: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.fill")
                .font(.system(size: 34))
                .foregroundColor(.white.opacity(0.85))
            Text("需要相机权限才能扫一扫")
                .font(.system(size: 15))
                .foregroundColor(.white)
            Text("相机仅用于扫描二维码，不会在后台读取画面。请到系统设置中开启相机权限。")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 36)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("去设置")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 26)
                    .frame(height: 40)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func requestCameraIfNeeded() async {
        guard permission == .notDetermined else { return }
        let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVCaptureDevice.requestAccess(for: .video) { allowed in
                continuation.resume(returning: allowed)
            }
        }
        permission = granted ? .authorized : .denied
    }

    private func handleCode(_ code: String) {
        guard !scanned else { return }
        scanned = true
        Task {
            await resolve(code)
        }
    }

    private func handlePhotoItem(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                showError("图片读取失败")
                return
            }
            guard let code = decodeQRCode(from: image) else {
                showError("未识别到二维码")
                return
            }
            await handleCodeAsync(code)
        } catch {
            showError("图片读取失败")
        }
    }

    private func handleCodeAsync(_ code: String) async {
        guard !scanned else { return }
        scanned = true
        await resolve(code)
    }

    private func decodeQRCode(from image: UIImage) -> String? {
        guard let cgImage = image.cgImage else { return nil }
        let ciImage = CIImage(cgImage: cgImage)
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else { return nil }
        let features = detector.features(in: ciImage)
        for feature in features {
            if let qr = feature as? CIQRCodeFeature, let value = qr.messageString, !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private func resolve(_ code: String) async {
        let text = code.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let groupId = parseGroupId(text) {
                await resolveGroup(groupId)
                return
            }
            if let userId = parseUserId(text) {
                let _: UserDetail = try await APIClient.shared.get("/users/\(userId)")
                targetUserId = userId
                showProfile = true
                return
            }
            if let orangeId = parseOrangeId(text) {
                let response: UserListResponse = try await APIClient.shared.get(
                    "/users/search",
                    query: ["q": orangeId]
                )
                if let user = response.users.first(where: { ($0.orangeId ?? "") == orangeId }) {
                    targetUserId = user.id
                    showProfile = true
                    return
                }
                showError("不是有效的橘子聊二维码")
                return
            }
            showError("不是有效的橘子聊二维码")
        } catch let error as ApiError {
            if case .network = error {
                showError("网络异常，请稍后重试")
            } else {
                showError(error.message)
            }
        } catch {
            showError("网络异常，请稍后重试")
        }
    }

    private func parseUserId(_ text: String) -> Int? {
        guard let url = URL(string: text),
              url.scheme?.lowercased() == "juziliao",
              url.host?.lowercased() == "user" else {
            return nil
        }
        let components = url.pathComponents.filter { $0 != "/" }
        guard let value = components.first, let id = Int(value) else { return nil }
        return id
    }

    private func parseGroupId(_ text: String) -> Int? {
        guard let url = URL(string: text),
              url.scheme?.lowercased() == "juziliao",
              url.host?.lowercased() == "group" else {
            return nil
        }
        let components = url.pathComponents.filter { $0 != "/" }
        guard let value = components.first, let id = Int(value) else { return nil }
        return id
    }

    /// 群二维码：已入群进群资料，未入群走预览接口进群资料申请页。
    private func resolveGroup(_ groupId: Int) async {
        if let detail = try? await APIClient.shared.fetchGroupDetail(groupId: groupId),
           detail.group.id == groupId {
            targetGroupId = groupId
            showGroupProfile = true
            return
        }
        do {
            let preview = try await APIClient.shared.fetchGroupPreview(groupId: groupId)
            guard preview.group.id == groupId else {
                showError("群聊不存在或无法加入")
                return
            }
            // 预览接口不返回成员身份，本地会话列表里有该群则按已入群展示。
            let isMember = app.conversations.contains(where: { $0.groupId == groupId })
            previewGroup = preview.asGroupSummary(isMember: isMember)
            showGroupPreview = true
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            showError(error.message)
        } catch {
            showError("网络异常，请稍后重试")
        }
    }

    private func parseOrangeId(_ text: String) -> String? {
        if let url = URL(string: text),
           let host = url.host?.lowercased(),
           host == "juziliao.cn" || host.hasSuffix(".juziliao.cn") {
            let components = url.pathComponents.filter { $0 != "/" }
            if components.count >= 2, components[0].lowercased() == "u" {
                let value = components[1]
                if value.range(of: "^[0-9]{4,20}$", options: .regularExpression) != nil {
                    return value
                }
            }
            return nil
        }
        if text.range(of: "^[0-9]{4,20}$", options: .regularExpression) != nil {
            return text
        }
        return nil
    }

    private func showError(_ text: String) {
        errorText = text
        scanned = false
        let current = text
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if errorText == current {
                errorText = nil
            }
        }
    }
}
