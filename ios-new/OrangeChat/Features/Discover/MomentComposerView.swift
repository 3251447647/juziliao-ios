import SwiftUI
import PhotosUI
import UIKit

/// 发朋友圈：文字 + 最多 9 张图。
/// 对齐 Android `PublishMomentScreen`：白卡圆角 16、九宫格 3 列间距 6 圆角 10、
/// 「最多 9 张图片（n/9）」说明、右上角「发表」按钮。
struct MomentComposerView: View {
    @EnvironmentObject private var app: AppState
    let onFinish: (Moment?) -> Void

    @State private var text = ""
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var images: [UIImage] = []
    @State private var loadingImages = false
    @State private var submitting = false
    @State private var progress = ""

    private let maxImages = 9
    /// 与服务端 moments.js 的 optionalString max: 2000 一致（JS 按 UTF-16 长度计数）。
    private let maxLength = 2000

    private var textLength: Int { text.utf16.count }

    private var canSubmit: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty || !images.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    editorCard
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Text("分享给好友，记录生活的甜。")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.leading, 4)
                        .padding(.top, 14)

                    Color.clear.frame(height: 24)
                }
                .padding(14)
            }
            .background(OCTheme.background)
            .navigationTitle("发表动态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { onFinish(nil) }
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .disabled(submitting)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: submit) {
                        Text(submitting ? "发表中…" : "发表")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(canSubmit && !submitting ? OCTheme.orange : OCTheme.secondaryText)
                    }
                    .disabled(!canSubmit || submitting || loadingImages)
                }
            }
            .overlay {
                if submitting {
                    ZStack {
                        OCTheme.scrim
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(OCTheme.card)
                            Text(progress.isEmpty ? "发表中…" : progress)
                                .font(.system(size: 13))
                                .foregroundColor(OCTheme.card)
                        }
                        .padding(24)
                        .background(OCTheme.scrimBar)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .ignoresSafeArea()
                }
            }
        }
        .onChange(of: pickerItems) { _ in
            loadPickedImages()
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 0) {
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
                    .lineSpacing(22 - 15 - 2)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 110)
                    .onChange(of: text) { value in
                        text = clampedText(value)
                    }
            }

            grid
                .padding(.top, 16)

            Text("最多 9 张图片（\(images.count)/\(maxImages)）")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 8)
        }
        .padding(14)
    }

    private var grid: some View {
        GeometryReader { proxy in
            let side = (proxy.size.width - 12) / 3
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<rowCount, id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { column in
                            let index = row * 3 + column
                            if index < images.count {
                                imageCell(images[index], index: index)
                                    .frame(width: side, height: side)
                            } else if index == images.count && images.count < maxImages {
                                addCell
                                    .frame(width: side, height: side)
                            } else {
                                Color.clear.frame(width: side, height: side)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .aspectRatio(3.0 * 3 / (3.0 * CGFloat(rowCount) + 0.5 * CGFloat(rowCount - 1)), contentMode: .fit)
    }

    private var rowCount: Int {
        let cells = images.count + (images.count < maxImages ? 1 : 0)
        return max(1, (cells + 2) / 3)
    }

    private func imageCell(_ image: UIImage, index: Int) -> some View {
        ZStack(alignment: .topTrailing) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            Button {
                guard index < images.count else { return }
                images.remove(at: index)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.card)
                    .frame(width: 20, height: 20)
                    .background(OCTheme.scrimStrong)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var addCell: some View {
        PhotosPicker(
            selection: $pickerItems,
            maxSelectionCount: maxImages - images.count,
            matching: .images
        ) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(OCTheme.separator, lineWidth: 1)
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .regular))
                    .foregroundColor(OCTheme.secondaryText)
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
        loadingImages = true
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
            loadingImages = false
        }
    }

    private func submit() {
        guard canSubmit, !submitting, !loadingImages else { return }
        submitting = true
        Task {
            do {
                var urls: [String] = []
                for (index, image) in images.enumerated() {
                    progress = "上传中 \(index + 1)/\(images.count)"
                    let url = try await APIClient.shared.uploadImage(image)
                    urls.append(url)
                }
                progress = "发表中…"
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
