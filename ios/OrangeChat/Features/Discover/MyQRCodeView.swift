import SwiftUI
import Foundation
import UIKit
import Photos

/// 我的二维码页：页面展示与保存/分享使用同一张名片，保存前先合成头像 + 昵称 + 橘子号 + 二维码。
@MainActor
struct MyQRCodeView: View {
    @EnvironmentObject private var app: AppState
    @State private var saveHint: String?
    @State private var saveSucceeded = true
    @State private var photoPermissionDenied = false
    @State private var saving = false
    @State private var avatarImage: UIImage?
    /// 720px 二维码生成开销较大，缓存到 state，避免每次 body 重算。
    @State private var qrImage: UIImage?

    private var displayName: String {
        app.me?.displayName ?? "橘子用户"
    }

    private var orangeNumber: String {
        app.me?.orangeNumber ?? ""
    }

    private var vipLevel: Int {
        app.me?.effectiveVipLevel ?? 0
    }

    private var isPretty: Bool {
        app.me?.isPretty ?? false
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if app.me != nil {
                    MyQrCardView(
                        name: displayName,
                        avatar: avatarImage,
                        qrImage: qrImage,
                        orangeNumber: orangeNumber,
                        vipLevel: vipLevel,
                        isPretty: isPretty
                    )
                    .shadow(color: Color.black.opacity(0.08), radius: 16, x: 0, y: 8)
                    .padding(.top, 8)

                    Button {
                        saveToAlbum()
                    } label: {
                        Text(saving ? "保存中…" : "保存名片")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(OCTheme.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(qrImage == nil || saving)
                    .opacity(qrImage == nil ? 0.6 : 1)
                } else {
                    OCEmptyState(icon: "qrcode", title: "无法获取个人信息")
                        .padding(.top, 80)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 30)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("我的二维码")
        .ocHidesTabBar()
        .task(id: app.me?.id) {
            guard let id = app.me?.id else {
                qrImage = nil
                return
            }
            qrImage = QRCodeGenerator.image(text: "juziliao://user/\(id)", size: 720)
        }
        .task(id: app.me?.avatar) {
            if let url = Endpoints.mediaURL(app.me?.avatar) {
                avatarImage = await ImageCache.shared.image(for: url, maxPixelSize: 192)
            } else {
                avatarImage = nil
            }
        }
        .alert(saveSucceeded ? "保存成功" : "无法保存", isPresented: Binding(
            get: { saveHint != nil },
            set: { if !$0 { saveHint = nil } }
        )) {
            if photoPermissionDenied {
                Button("去设置") {
                    saveHint = nil
                    OCPermission.openSettings()
                }
            }
            Button("知道了", role: .cancel) { saveHint = nil }
        } message: {
            Text(saveHint ?? "")
        }
    }

    /// 与群二维码一致：先渲染完整名片，再写入相册；权限被拒时引导去系统设置开启。
    private func renderedCard() -> UIImage? {
        guard let qrImage, let user = app.me else { return nil }
        let content = MyQrCardView(
            name: user.displayName,
            avatar: avatarImage,
            qrImage: qrImage,
            orangeNumber: user.orangeNumber,
            vipLevel: user.effectiveVipLevel,
            isPretty: user.isPretty
        )
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 3
        return renderer.uiImage
    }

    private func saveToAlbum() {
        guard !saving else { return }
        photoPermissionDenied = false
        guard let image = renderedCard() else {
            saveSucceeded = false
            saveHint = "名片生成失败，请稍后重试"
            return
        }
        saving = true
        Task {
            defer { saving = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                saveSucceeded = false
                photoPermissionDenied = true
                saveHint = "请到系统设置中开启相册权限后重试"
                return
            }
            photoPermissionDenied = false
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
                saveSucceeded = true
                saveHint = "名片已保存到相册"
            } catch {
                saveSucceeded = false
                saveHint = "保存失败，请稍后重试"
            }
        }
    }
}

/// 个人名片卡片：头像 + 昵称 + 会员/靓号徽章 + 橘子号 + 二维码 + 橘子聊标识，导出时保持浅色。
struct MyQrCardView: View {
    let name: String
    let avatar: UIImage?
    let qrImage: UIImage?
    let orangeNumber: String
    var vipLevel: Int = 0
    var isPretty: Bool = false

    private var numberText: String {
        let value = orangeNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "橘子号 —" : "橘子号 \(value)"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                avatarView
                    .frame(width: 64, height: 64)
                    .clipShape(Circle())

                Text(name.isEmpty ? "橘子用户" : name)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Color(hex: 0x1C1C1E))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                if vipLevel > 0 || isPretty {
                    HStack(spacing: 4) {
                        if vipLevel > 0 {
                            OCVipBadge(level: vipLevel, height: 15, animated: false, shimmer: false)
                        }
                        if isPretty {
                            OCPersonalPrettyBadge(number: orangeNumber, height: 15, animated: false)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                Text(numberText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(Color(hex: 0xB26A00))
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: 18)
                    .background(Color(hex: 0xFFF6E0))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color(hex: 0xF0D49A).opacity(0.9), lineWidth: 0.8))
            }

            if let qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 224, height: 224)
                    .padding(8)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 18)
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(hex: 0xF2F2F4))
                    .frame(width: 240, height: 240)
                    .overlay(
                        Text("二维码生成失败")
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: 0x8E8E93))
                    )
                    .padding(.top, 18)
            }

            Text("扫一扫上面的二维码，加我为好友")
                .font(.system(size: 12))
                .foregroundColor(Color(hex: 0x8E8E93))
                .padding(.top, 14)

            HStack(spacing: 4) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                Text("橘子聊")
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: 0xB4B8C1))
            }
            .padding(.top, 10)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
        .frame(width: 320)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private var avatarView: some View {
        if let avatar {
            Image(uiImage: avatar)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0xFFB13D), Color(hex: 0xFF7A00)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "person.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
    }
}
