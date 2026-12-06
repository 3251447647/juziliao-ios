import SwiftUI
import Foundation
import PhotosUI
import UIKit

private struct ComposerImage: Identifiable {
    let id = UUID()
    let image: UIImage
    let data: Data
}

@MainActor
struct MomentComposerView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let onPublished: (Moment) -> Void

    @State private var text = ""
    @State private var images: [ComposerImage] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var loadingImages = false
    @State private var publishing = false
    @State private var progressText = ""
    @State private var errorMessage: String?

    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    private var canPublish: Bool {
        !publishing && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    textCard
                    photoGrid
                }
                .padding(16)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("发布动态")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(publishing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(publishing ? "发表中…" : "发表") {
                        publish()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canPublish)
                }
            }
            .interactiveDismissDisabled(publishing)
            .overlay(alignment: .bottom) {
                if publishing {
                    Text(progressText.isEmpty ? "正在发表…" : progressText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.toastText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(OCTheme.toastFill)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(OCTheme.toastBorder, lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
                        .padding(.bottom, 30)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(OCTheme.danger)
                        .clipShape(Capsule())
                        .padding(.bottom, 30)
                }
            }
            .onChange(of: pickerItems) { items in
                guard !items.isEmpty else { return }
                loadImages(items)
            }
        }
    }

    private var textCard: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("这一刻的想法…")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 18)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: 150)
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private var photoGrid: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(images) { item in
                ZStack {
                    OCTheme.fieldBackground
                    Image(uiImage: item.image)
                        .resizable()
                        .scaledToFill()
                }
                .aspectRatio(1, contentMode: .fit)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button {
                        images.removeAll(where: { $0.id == item.id })
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.white)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                    }
                    .buttonStyle(.plain)
                    .padding(5)
                }
            }

            if images.count < 9 {
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: max(1, 9 - images.count),
                    matching: .images
                ) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(OCTheme.fieldBackground)
                        if loadingImages {
                            ProgressView()
                        } else {
                            VStack(spacing: 6) {
                                Image(systemName: "plus")
                                    .font(.system(size: 22))
                                    .foregroundColor(OCTheme.secondaryText)
                                Text("\(images.count)/9")
                                    .font(.system(size: 11))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                        }
                    }
                    .aspectRatio(1, contentMode: .fit)
                }
                .buttonStyle(.plain)
                .disabled(loadingImages)
            }
        }
        .padding(12)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func loadImages(_ items: [PhotosPickerItem]) {
        guard !loadingImages else { return }
        loadingImages = true
        Task {
            var failed = 0
            for item in items {
                // 三重 if-let 会把「iCloud 未下载完成」「选到非图像数据」「转 JPEG 失败」
                // 全部吞掉，界面从 ProgressView 直接回到 n/9，用户以为点了加号没反应。
                // 这里显式区分失败并给出反馈。
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let jpeg = ImageUtil.jpegData(image, maxDimension: 1600) else {
                    failed += 1
                    continue
                }
                images.append(ComposerImage(image: image, data: jpeg))
                if images.count >= 9 { break }
            }
            pickerItems = []
            loadingImages = false
            if failed > 0 {
                app.showToast(failed == 1
                    ? "有 1 张照片读取失败，请重试或换一张"
                    : "有 \(failed) 张照片读取失败，请重试或换一批")
            }
        }
    }

    private func publish() {
        guard canPublish else { return }
        publishing = true
        progressText = "正在发表…"
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            do {
                var urls: [String] = []
                for (index, item) in images.enumerated() {
                    progressText = "上传图片 \(index + 1)/\(images.count)"
                    let url = try await APIClient.shared.upload(
                        data: item.data,
                        filename: "moment-\(UUID().uuidString).jpg",
                        mimeType: "image/jpeg"
                    )
                    urls.append(url)
                }
                progressText = "正在发表…"
                var body: [String: Any] = [:]
                let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !content.isEmpty {
                    body["text"] = content
                }
                if !urls.isEmpty {
                    body["images"] = urls
                }
                let response: MomentResponse = try await APIClient.shared.post("/moments", body: body)
                onPublished(response.moment)
                dismiss()
            } catch {
                let message = (error as? ApiError)?.message ?? "发表失败"
                app.showToast(message)
                showLocalError(message)
                publishing = false
                progressText = ""
            }
        }
    }

    private func showLocalError(_ message: String) {
        errorMessage = message
        let current = message
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if errorMessage == current {
                errorMessage = nil
            }
        }
    }
}
