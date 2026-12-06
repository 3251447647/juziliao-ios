import SwiftUI
import Foundation
import UIKit
import Photos

/// 群二维码页：展示群名片卡片，保存/分享的图片均为完整卡片而非单独二维码。
@MainActor
struct GroupQrView: View {
    let groupId: Int

    @EnvironmentObject private var app: AppState

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var avatarImage: UIImage?
    @State private var qrImage: UIImage?
    @State private var saving = false
    @State private var shareItems: [Any] = []
    @State private var showShare = false

    private var group: Group? { detail?.group }

    private var prettyNumber: String? {
        guard let group, group.hasPrettyId else { return nil }
        return group.prettyNumber
    }

    private var groupNumber: String {
        guard let group else { return String(groupId) }
        let raw = (group.groupNo ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? String(group.id) : raw
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if loading {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, detail == nil {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else if let group {
                    GroupQrCardView(
                        groupName: group.name.isEmpty ? "群聊" : group.name,
                        avatar: avatarImage,
                        qrImage: qrImage,
                        prettyNumber: prettyNumber,
                        groupNumber: groupNumber
                    )
                    .shadow(color: Color.black.opacity(0.08), radius: 16, x: 0, y: 8)
                    .padding(.top, 8)

                    Button {
                        saveToAlbum()
                    } label: {
                        Text(saving ? "保存中…" : "保存到相册")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(OCTheme.gradient)
                            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(saving || qrImage == nil)
                    .opacity(qrImage == nil ? 0.6 : 1)

                    Button {
                        shareCard()
                    } label: {
                        Text("分享")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(OCTheme.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(OCTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous)
                                    .stroke(OCTheme.separator, lineWidth: 0.6)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(qrImage == nil)
                    .opacity(qrImage == nil ? 0.6 : 1)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 30)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("群二维码")
        .ocHidesTabBar()
        .task(id: groupId) {
            await load()
        }
        .sheet(isPresented: $showShare) {
            ActivityView(activityItems: shareItems)
        }
    }

    private func load() async {
        loading = true
        do {
            let response = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
            detail = response
            errorText = nil
            qrImage = QRCodeGenerator.image(text: "juziliao://group/\(groupId)", size: 720)
            if let url = Endpoints.mediaURL(response.group.avatar) {
                avatarImage = await ImageCache.shared.image(for: url, maxPixelSize: 192)
            }
        } catch {
            errorText = (error as? ApiError)?.message ?? "加载失败，请稍后重试"
        }
        loading = false
    }

    /// 群名片卡片整图：头像 + 群名 + 群号/群靓号 + 二维码 + 扫码加入群聊。
    private func renderedCard() -> UIImage? {
        guard let group, let qrImage else { return nil }
        let content = GroupQrCardView(
            groupName: group.name.isEmpty ? "群聊" : group.name,
            avatar: avatarImage,
            qrImage: qrImage,
            prettyNumber: prettyNumber,
            groupNumber: groupNumber
        )
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 3
        return renderer.uiImage
    }

    private func saveToAlbum() {
        guard !saving else { return }
        guard let image = renderedCard() else {
            app.showToast("保存失败，请稍后重试")
            return
        }
        saving = true
        Task {
            defer { saving = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                app.permissionAlertText = "保存群名片需要使用相册权限，请在系统设置中允许橘子聊添加照片。"
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
                app.showToast("群名片已保存到相册")
            } catch {
                app.showToast("保存失败，请稍后重试")
            }
        }
    }

    private func shareCard() {
        guard let image = renderedCard() else {
            app.showToast("分享失败，请稍后重试")
            return
        }
        shareItems = [image]
        showShare = true
    }
}

/// 群名片卡片：页面展示与保存/分享共用同一视图，保证导出图包含完整信息。
struct GroupQrCardView: View {
    let groupName: String
    let avatar: UIImage?
    let qrImage: UIImage?
    let prettyNumber: String?
    let groupNumber: String

    private var numberText: String {
        if let prettyNumber, !prettyNumber.isEmpty {
            return "群靓 \(prettyNumber)"
        }
        return "群号 \(groupNumber)"
    }

    private var numberTint: Color {
        if let prettyNumber, !prettyNumber.isEmpty { return Color(hex: 0xE5484D) }
        return Color(hex: 0x8E8E93)
    }

    private var numberFill: Color {
        if let prettyNumber, !prettyNumber.isEmpty { return Color(hex: 0xFFEEEE) }
        return .clear
    }

    private var numberBorder: Color {
        if let prettyNumber, !prettyNumber.isEmpty { return Color(hex: 0xF2B8B8).opacity(0.9) }
        return Color(hex: 0xE3E3E8)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                avatarView
                    .frame(width: 64, height: 64)
                    .clipShape(Circle())

                Text(groupName)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(
                        (prettyNumber?.isEmpty == false)
                            ? Color(hex: 0xE5484D)
                            : Color(hex: 0x1C1C1E)
                    )
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                Text(numberText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(numberTint)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .frame(height: 18)
                    .background(numberFill)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(numberBorder, lineWidth: 0.8))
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

            Text("扫码加入群聊")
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
                Image(systemName: "person.3.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
    }
}

private struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
