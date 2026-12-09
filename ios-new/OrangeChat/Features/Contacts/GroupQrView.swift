import SwiftUI
import UIKit
import CoreImage
import ImageIO

/// 群二维码：展示群名片二维码，可保存到相册（对齐 `GroupQrScreen.kt`）。
/// 主卡圆角 22、64 圆形群头像、260 二维码、群号胶囊、保存 / 分享两个按钮。
struct GroupQrView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int
    /// overlay/非导航场景下由外部关闭（@Environment(\.dismiss) 在 overlay 里无效）。
    var onClose: (() -> Void)? = nil

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var cardImage: UIImage?

    private var group: Group { detail?.group ?? Group() }

    private var qrContent: String {
        // 带上群号：私密群（不可搜索）非成员扫码时，服务端靠群号放行预览。
        let no = hasPretty ? group.prettyNumber : (group.groupNo ?? "")
        let trimmed = no.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            ? "juziliao://group/\(groupId)"
            : "juziliao://group/\(groupId)?no=\(trimmed)"
    }

    private var hasPretty: Bool { group.hasPretty }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "群二维码", onBack: {
                if let onClose { onClose() } else { dismiss() }
            }) {
                if let cardImage {
                    ShareLink(
                        item: Image(uiImage: cardImage),
                        preview: SharePreview("\(group.displayName) 群二维码", image: Image(uiImage: cardImage))
                    ) {
                        Image(systemName: "square.and.arrow.up")
                            .font(OCFont.regular(20))
                            .foregroundColor(OCTheme.text)
                            .frame(width: 44, height: 44)
                    }
                }
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView()
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群二维码加载失败") {
                Task { await load(force: true) }
            }
        } else {
            qrScroll
        }
    }

    private var qrScroll: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 8)
                    qrCard
                    OCPrimaryButton(title: "保存到相册", action: saveToAlbum)
                        .padding(.top, 20)
                    OCPlainSecondaryButton(title: "分享", action: shareCard)
                        .padding(.top, 10)
                    Color.clear.frame(height: 24)
                }
                .padding(24)
            }
            .refreshable { await load(force: true) }
        }
    }

    private var qrCard: some View {
        VStack(spacing: 0) {
            OCAvatar(
                url: group.avatar,
                size: 64,
                corner: 32,
                name: group.displayName,
                isGroup: true,
                pretty: hasPretty
            )
            Text(group.displayName)
                .font(OCFont.bold(19))
                .foregroundColor(hasPretty ? OCTheme.groupPretty : OCTheme.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, 10)
            OCGroupNumberBadge(
                prettyId: hasPretty ? group.prettyNumber : nil,
                groupNo: group.groupNo ?? ""
            )
            .padding(.top, 6)

            if let qr = Self.makeQRImage(qrContent) {
                Image(uiImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 260, height: 260)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 18)
            } else {
                OCHintText(text: "二维码生成失败，请稍后重试")
            }

            Text("扫一扫，加入群聊")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 16)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: 业务

    private func saveToAlbum() {
        guard let image = buildCard() else {
            app.showToast("保存失败，请稍后重试")
            return
        }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        app.showToast("群名片已保存到相册")
        cardImage = image
    }

    private func shareCard() {
        guard let image = buildCard() else {
            app.showToast("分享失败，请稍后重试")
            return
        }
        cardImage = image
        app.showToast("已生成群名片，点右上角分享")
    }

    /// 生成完整群名片：浅色圆角卡片 + 群头像 + 群名 + 群号胶囊 + 二维码。
    private func buildCard() -> UIImage? {
        guard let qr = Self.makeQRImage(qrContent, scale: 12) else { return nil }
        let width: CGFloat = 720
        let height: CGFloat = 1080
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))

            let card = CGRect(x: 40, y: 40, width: width - 80, height: height - 80)
            let path = UIBezierPath(roundedRect: card, cornerRadius: 36)
            UIColor(hex: 0xFFFFFF).setFill()
            path.fill()

            let name = group.displayName as NSString
            let nameAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 34, weight: .bold),
                .foregroundColor: UIColor(hex: hasPretty ? 0x7C4DFF : 0x17171A)
            ]
            let nameSize = name.size(withAttributes: nameAttributes)
            name.draw(
                at: CGPoint(x: (width - nameSize.width) / 2, y: 120),
                withAttributes: nameAttributes
            )

            let noText = hasPretty ? "群靓 \(group.prettyNumber)" : "群号 \(group.groupNo ?? "")"
            let noAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .medium),
                .foregroundColor: UIColor(hex: hasPretty ? 0x7C4DFF : 0x8C8C92)
            ]
            let noSize = (noText as NSString).size(withAttributes: noAttributes)
            (noText as NSString).draw(
                at: CGPoint(x: (width - noSize.width) / 2, y: 174),
                withAttributes: noAttributes
            )

            let qrSide: CGFloat = 520
            let qrRect = CGRect(x: (width - qrSide) / 2, y: 240, width: qrSide, height: qrSide)
            qr.draw(in: qrRect)

            let tip = "扫一扫，加入群聊" as NSString
            let tipAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22),
                .foregroundColor: UIColor(hex: 0x8A8F99)
            ]
            let tipSize = tip.size(withAttributes: tipAttributes)
            tip.draw(
                at: CGPoint(x: (width - tipSize.width) / 2, y: qrRect.maxY + 40),
                withAttributes: tipAttributes
            )
        }
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            detail = try await GroupService.detail(groupId)
            errorText = nil
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }

    /// 只用系统 CoreImage 生成二维码，不引入任何第三方框架。
    static func makeQRImage(_ text: String, scale: CGFloat = 8) -> UIImage? {
        guard let data = text.data(using: .utf8),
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
