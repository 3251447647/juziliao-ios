import SwiftUI
import UIKit
import Photos
import CoreImage

/// 我的二维码：展示橘子号名片二维码，可保存到相册。
/// 对齐 Android `MyQrScreen`：白色大卡（圆角 22、内边距 24）、头像 78、昵称 19 Bold、
/// 二维码 238、「保存名片」橙色按钮、底部橘子 ID。
struct MyQRCodeView: View {
    @EnvironmentObject private var app: AppState

    @State private var saving = false
    @State private var saveNotice: String?

    private var me: User? { app.me }

    private var payload: String {
        let id = me?.id ?? 0
        if id <= 0 { return "" }
        return "juziliao://user/\(id)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if let user = me {
                    card(user)
                        .padding(.top, 22)

                    saveButton
                    Text("橘子 ID：\(user.orangeNumber)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.orange)
                        .padding(.top, 10)
                } else {
                    OCLoadingView(text: "正在加载名片…")
                        .padding(.top, 80)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(OCTheme.background)
        .navigationTitle("我的二维码")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .bottom) {
            if let saveNotice {
                Text(saveNotice)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.card)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(OCTheme.scrimBar)
                    .clipShape(Capsule())
                    .padding(.bottom, 28)
            }
        }
    }

    /// Android：整宽橙色按钮、高 46、圆角 15、15 SemiBold 白字。
    private var saveButton: some View {
        Button(action: save) {
            Text(saving ? "保存中…" : "保存名片")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(OCTheme.orange)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(saving)
        .padding(.top, 16)
    }

    private func card(_ user: User) -> some View {
        VStack(spacing: 0) {
            OCAvatar(
                url: user.avatar,
                size: 78,
                corner: 39,
                name: user.displayName,
                vipLevel: user.effectiveVipLevel,
                pretty: user.isPretty
            )

            Text(user.displayName)
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(OCTheme.text)
                .padding(.top, 10)

            if user.effectiveVipLevel > 0 || user.isPretty {
                HStack(spacing: 4) {
                    if user.effectiveVipLevel > 0 {
                        OCVipBadge(level: user.effectiveVipLevel)
                    }
                    if user.isPretty {
                        OCCompactPrettyBadge(number: user.orangeNumber)
                    }
                }
                .padding(.top, 5)
            }

            Text("橘子号 \(user.orangeNumber)")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 3)

            qrImage(size: 238)
                .padding(.top, 18)

            Text("扫一扫上面的二维码，加我为好友")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.top, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private func qrImage(size: CGFloat) -> some View {
        if let image = Self.makeQRImage(payload) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            OCHintText(text: "二维码生成失败，请稍后重试")
                .frame(width: size, height: size)
        }
    }

    private func save() {
        guard !payload.isEmpty else {
            saveNotice = "保存失败，请稍后重试"
            return
        }
        guard let image = Self.makeQRImage(payload, scale: 24) else {
            saveNotice = "保存失败，请稍后重试"
            return
        }
        saving = true
        // 必须走 PHPhotoLibrary 拿真实结果：之前无回调，用户拒相册权限也提示「已保存」。
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async {
                    saving = false
                    saveNotice = "未获得相册权限，请在系统设置中允许"
                }
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { success, _ in
                DispatchQueue.main.async {
                    saving = false
                    saveNotice = success ? "名片已保存到相册" : "保存失败，请稍后重试"
                    if success {
                        Task {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            if !Task.isCancelled { saveNotice = nil }
                        }
                    }
                }
            }
        }
    }

    /// 用 CIFilter 生成二维码；失败返回 nil，界面走占位提示。
    static func makeQRImage(_ text: String, scale: CGFloat = 12) -> UIImage? {
        guard !text.isEmpty,
              let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
