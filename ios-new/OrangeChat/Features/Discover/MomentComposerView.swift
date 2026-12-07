import SwiftUI
import PhotosUI
import UIKit

/// 发朋友圈：文字 + 最多 9 张图。
struct MomentComposerView: View {
    @EnvironmentObject private var app: AppState
    let onFinish: (Moment?) -> Void

    @State private var text = ""
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var images: [UIImage] = []
    @State private var uploading = false
    @State private var submitting = false

    private let maxImages = 9
    /// 与服务端 moments.js 的 optionalString max: 2000 一致（JS 按 UTF-16 长度计数）。
    private let maxLength = 2000

    private var textLength: Int { text.utf16.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        editor
                        imageGrid
                        Text("最多 9 张图片（\(images.count)/\(maxImages)）")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.tertiaryText)
                        if uploading {
                            OCLoadingView(text: "正在上传图片…")
                        }
                    }
                    .padding(16)
                }

                HStack {
                    Text("\(textLength)/\(maxLength)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.tertiaryText)
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 20)

                OCPrimaryButton(
                    title: "发布",
                    loading: submitting,
                    enabled: !submitting && !uploading && canSubmit,
                    action: submit
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .background(OCTheme.background)
            .navigationTitle("发表动态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { onFinish(nil) }
                        .disabled(submitting)
                }
            }
        }
        .onChange(of: pickerItems) { _ in
            loadPickedImages()
        }
    }

    private var canSubmit: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("这一刻的想法…")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.tertiaryText)
                    .padding(.top, 8)
                    .padding(.leading, 5)
            }
            TextEditor(text: $text)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 130)
                .onChange(of: text) { value in
                    text = clampedText(value)
                }
        }
        .padding(10)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var imageGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(images.enumerated()), id: \.offset) { item in
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: item.element)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 100)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Button {
                        if item.offset < images.count {
                            images.remove(at: item.offset)
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(.white)
                            .shadow(radius: 2)
                    }
                    .buttonStyle(.plain)
                    .padding(4)
                }
            }

            if images.count < maxImages {
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: maxImages - images.count,
                    matching: .images
                ) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(OCTheme.fieldBackground)
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .light))
                            .foregroundColor(OCTheme.tertiaryText)
                    }
                    .frame(height: 100)
                }
            }
        }
    }

    private func clampedText(_ value: String) -> String {
        guard value.utf16.count > maxLength else { return value }
        let units = value.utf16.prefix(maxLength)
        return String(decoding: Array(units), as: UTF16.self)
    }

    private func loadPickedImages() {
        guard !pickerItems.isEmpty else { return }
        uploading = true
        let items = pickerItems
        pickerItems = []
        Task {
            for item in items {
                guard images.count < maxImages else { break }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data),
                   let normalized = ImageTool.normalized(image, maxDimension: 1600) {
                    images.append(normalized)
                }
            }
            uploading = false
        }
    }

    private func submit() {
        guard canSubmit, !submitting, !uploading else { return }
        submitting = true
        Task {
            do {
                var urls: [String] = []
                for image in images {
                    let url = try await APIClient.shared.uploadImage(image)
                    urls.append(url)
                }
                var body: APIClient.JSONBody = [
                    "text": text.trimmingCharacters(in: .whitespacesAndNewlines),
                    "images": urls
                ]
                if urls.isEmpty { body["images"] = [String]() }
                let response: MomentResponse = try await APIClient.shared.post(Endpoints.Path.moments, body: body)
                app.showToast("已发布")
                submitting = false
                onFinish(response.moment)
            } catch {
                app.showToast(OCPageError.text(of: error))
                submitting = false
            }
        }
    }
}