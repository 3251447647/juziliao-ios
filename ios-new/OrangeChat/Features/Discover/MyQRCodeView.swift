import SwiftUI

/// 个人二维码：展示橘子号名片二维码，可保存或分享文本。
struct MyQRCodeView: View {
    @EnvironmentObject private var app: AppState

    private var me: User? { app.me }

    private var payload: String {
        let orange = me?.orangeNumber ?? ""
        let name = me?.displayName ?? ""
        if orange.isEmpty { return "juziliao://user/\(me?.id ?? 0)" }
        return "juziliao://user/\(orange)?name=\(name)"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 14) {
                    OCAvatar(
                        url: me?.avatar,
                        size: 64,
                        corner: 18,
                        name: me?.displayName ?? "",
                        vipLevel: me?.effectiveVipLevel ?? 0,
                        pretty: me?.isPretty ?? false
                    )
                    VStack(spacing: 4) {
                        Text(me?.displayName ?? "橘子用户")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                        Text(me?.orangeNumber.isEmpty == false
                             ? "橘子号 \(me?.orangeNumber ?? "")"
                             : "暂未获取橘子号")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    if let image = Self.makeQRImage(payload) {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 220, height: 220)
                            .padding(12)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        OCHintText(text: "二维码生成失败，请稍后重试")
                    }
                    Text("扫一扫上面的二维码，加我为好友")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .ocCardStyle()

                OCPrimaryButton(title: "保存海报", enabled: me != nil) {
                    savePoster()
                }
                OCPrimaryButton(title: "复制名片信息", enabled: me != nil) {
                    UIPasteboard.general.string = "\(me?.displayName ?? "") 橘子号 \(me?.orangeNumber ?? "")"
                    app.showToast("已复制")
                }
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("我的二维码")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func savePoster() {
        guard let image = Self.makeQRImage(payload) else {
            app.showToast("二维码生成失败")
            return
        }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        app.showToast("已保存二维码图片")
    }

    /// 用 CIFilter 生成二维码；失败返回 nil，界面走占位提示。
    static func makeQRImage(_ text: String) -> UIImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}