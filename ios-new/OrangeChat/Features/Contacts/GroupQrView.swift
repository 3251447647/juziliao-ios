import SwiftUI
import UIKit
import CoreImage

/// 群二维码：展示群名片二维码，可保存到相册或复制群号。
struct GroupQrView: View {
    @EnvironmentObject private var app: AppState

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?

    private var group: Group { detail?.group ?? Group() }

    private var qrContent: String {
        "juziliao://group/\(groupId)"
    }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("群二维码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView(text: "正在生成群二维码…")
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群二维码加载失败") {
                Task { await load(force: true) }
            }
        } else {
            qrScroll
        }
    }

    private var qrScroll: some View {
        ScrollView {
            VStack(spacing: 16) {
                qrCard
                OCPrimaryButton(title: "保存二维码到相册", action: saveToAlbum)
                Button(action: copyGroupNo) {
                    Text("复制群号")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(OCTheme.primary.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
    }

    private var qrCard: some View {
        VStack(spacing: 14) {
            OCAvatar(
                url: group.avatar,
                size: 64,
                corner: 19,
                name: group.displayName,
                isGroup: true
            )
            VStack(spacing: 4) {
                Text(group.displayName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text("群号 \(group.groupNo ?? "") · \(GroupText.memberCount(group.memberCount ?? 0))")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if let qr = Self.makeQRImage(qrContent) {
                Image(uiImage: qr)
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
            Text("扫一扫上面的二维码，申请加入群聊")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .ocCardStyle()
    }

    private func copyGroupNo() {
        let value = (group.groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            app.showToast("暂无群号")
            return
        }
        UIPasteboard.general.string = value
        app.showToast("群号 \(value) 已复制")
    }

    private func saveToAlbum() {
        guard let image = Self.makeQRImage(qrContent) else {
            app.showToast("二维码生成失败")
            return
        }
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        app.showToast("已保存二维码到相册")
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
