import SwiftUI
import PhotosUI
import UIKit

/// 群公告：所有成员查看，群主 / 管理员编辑文字与图片。
/// 版式对齐 `GroupNoticeScreen.kt`：卡片圆角 18、34 图标块、图片宫格间距 6。
struct GroupNoticeView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?

    @State private var editing = false
    @State private var draftText = ""
    @State private var draftImages: [String] = []
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var uploading = false
    @State private var saving = false
    @State private var previewImage: String?

    private let maxImages = 9

    private var meId: Int { app.me?.id ?? 0 }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var group: Group { detail?.group ?? Group() }
    private var noticeImages: [String] { group.noticeImages ?? [] }
    private var noticeText: String {
        (group.notice ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var banned: Bool { group.isBanned }

    var body: some View {
        VStack(spacing: 0) {
            // Android `PageScaffold(actions = ...)`：编辑中右侧「保存」文字按钮；非编辑态为 24 铅笔图标。
            OCAppTopBar(
                title: editing ? "编辑群公告" : "群公告",
                onBack: { if editing { editing = false } else { dismiss() } }
            ) {
                if editing {
                    Button {
                        save()
                    } label: {
                        Text(saving ? "保存中…" : "保存")
                            .font(OCFont.regular(15))
                            .foregroundColor(OCTheme.orange)
                            .padding(.horizontal, 8)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving || uploading)
                } else if isManager && !banned && detail != nil {
                    Button {
                        startEdit()
                    } label: {
                        Image(systemName: "pencil")
                            .font(OCFont.regular(20))
                            .foregroundColor(OCTheme.text)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("编辑群公告")
                }
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
            .overlay {
                if let previewImage {
                    ZStack {
                        Color.black.opacity(0.9)
                            .ignoresSafeArea()
                            .onTapGesture { self.previewImage = nil }
                        AsyncImage(url: Endpoints.mediaURL(previewImage)) { phase in
                            if let image = phase.image {
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .padding(.horizontal, 12)
                            } else {
                                OCLoadingView()
                            }
                        }
                    }
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群公告加载失败") {
                Task { await load(force: true) }
            }
        } else if editing {
            editor
        } else {
            noticeScroll
        }
    }

    private var noticeScroll: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 12)
                noticeCard
                Color.clear.frame(height: 18)
            }
            .padding(.horizontal, 14)
        }
        .refreshable { await load(force: true) }
    }

    private var noticeCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: "megaphone.fill")
                        .font(OCFont.regular(18))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 0) {
                    Text("群公告")
                        .font(OCFont.semibold(15))
                        .foregroundColor(OCTheme.text)
                    if let updated = group.noticeUpdatedAt, updated > 0 {
                        Text("更新于 \(TimeText.full(updated))")
                            .font(OCFont.regular(10.5))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                Spacer(minLength: 8)
                if isManager {
                    Button {
                        startEdit()
                    } label: {
                        Text("编辑")
                            .font(OCFont.medium(12))
                            .foregroundColor(OCTheme.orange)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if noticeText.isEmpty && noticeImages.isEmpty {
                Text("还没有群公告")
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 12)
            } else {
                if !noticeText.isEmpty {
                    Text(noticeText)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.text)
                        .lineSpacing(7)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                }
                if !noticeImages.isEmpty {
                    imageGrid(urls: noticeImages, editable: false)
                        .padding(.top, 12)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: 编辑

    private var editor: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 12)
                textEditorCard
                imageEditorCard
                    .padding(.top, 12)
                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 14)
        }
    }

    private var textEditorCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("公告内容")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                Text("\(draftText.count)/500")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            ZStack(alignment: .topLeading) {
                if draftText.isEmpty {
                    Text("输入群公告，支持链接与号码识别")
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 14)
                        .padding(.leading, 14)
                }
                TextEditor(text: $draftText)
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.text)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120, maxHeight: 280)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .onChange(of: draftText) { value in
                        if value.count > 500 { draftText = String(value.prefix(500)) }
                    }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(OCTheme.separator, lineWidth: 1)
            )
            .padding(.top, 8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var imageEditorCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("公告图片")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                Text("\(draftImages.count)/\(maxImages)")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            if !draftImages.isEmpty {
                imageGrid(urls: draftImages, editable: true)
                    .padding(.top, 10)
            }
            if draftImages.count < maxImages {
                HStack(spacing: 6) {
                    PhotosPicker(
                        selection: $pickedItems,
                        maxSelectionCount: max(1, maxImages - draftImages.count),
                        matching: .images
                    ) {
                        VStack(spacing: 4) {
                            if uploading {
                                ProgressView()
                                    .scaleEffect(0.7)
                            } else {
                                Image(systemName: "photo.badge.plus")
                                    .font(OCFont.regular(24))
                                    .foregroundColor(OCTheme.orange)
                                Text("添加图片")
                                    .font(OCFont.regular(10))
                                    .foregroundColor(OCTheme.orange)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 92)
                        .background(OCTheme.orangeSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(uploading || saving)
                    .onChange(of: pickedItems) { _ in
                        uploadPicked()
                    }
                    Color.clear.frame(maxWidth: .infinity).frame(height: 92)
                    Color.clear.frame(maxWidth: .infinity).frame(height: 92)
                }
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// 图片宫格：3 列、间距 6；查看模式下点击预览，编辑模式下右上角可删除。
    private func imageGrid(urls: [String], editable: Bool) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 6),
            GridItem(.flexible(), spacing: 6),
            GridItem(.flexible(), spacing: 6)
        ]
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(urls, id: \.self) { url in
                ZStack(alignment: .topTrailing) {
                    AsyncImage(url: Endpoints.mediaURL(url)) { phase in
                        if let image = phase.image {
                            image
                                .resizable()
                                .scaledToFill()
                        } else {
                            ZStack {
                                OCTheme.separator
                                Image(systemName: "photo")
                                    .font(OCFont.regular(20))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                        }
                    }
                    .frame(height: 92)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !editable { previewImage = url }
                    }

                    if editable {
                        Button {
                            draftImages.removeAll { $0 == url }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color.black.opacity(0.6))
                                    .frame(width: 20, height: 20)
                                Image(systemName: "xmark")
                                    .font(OCFont.regular(12))
                                    .foregroundColor(.white)
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(4)
                    }
                }
            }
        }
    }

    // MARK: 业务

    private func startEdit() {
        draftText = group.notice ?? ""
        draftImages = noticeImages
        pickedItems = []
        editing = true
    }

    private func uploadPicked() {
        guard !pickedItems.isEmpty else { return }
        let items = pickedItems
        pickedItems = []
        uploading = true
        Task {
            for item in items {
                if draftImages.count >= maxImages { break }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data),
                   let normalized = ImageTool.normalized(image, maxDimension: 1600) {
                    do {
                        let url = try await APIClient.shared.uploadImage(normalized)
                        draftImages.append(url)
                    } catch {
                        app.showToast(OCPageError.text(of: error))
                        break
                    }
                }
            }
            uploading = false
        }
    }

    private func save() {
        guard !saving, !uploading else { return }
        saving = true
        let body: APIClient.JSONBody = [
            "notice": draftText.trimmingCharacters(in: .whitespacesAndNewlines),
            "noticeImages": draftImages.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        ]
        Task {
            do {
                _ = try await GroupService.update(groupId, body: body)
                await load(force: true)
                GroupEvents.changed(groupId)
                app.showToast("群公告已更新")
                editing = false
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            saving = false
        }
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            let value = try await GroupService.detail(groupId)
            detail = value
            errorText = nil
            if !editing {
                draftText = value.group.notice ?? ""
                draftImages = value.group.noticeImages ?? []
            }
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }
}
