import SwiftUI
import PhotosUI
import UIKit

/// 群公告：所有成员查看，群主 / 管理员编辑文字与图片。
struct GroupNoticeView: View {
    @EnvironmentObject private var app: AppState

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

    private var meId: Int { app.me?.id ?? 0 }
    private var isManager: Bool { GroupAccess.isManager(detail, meId: meId) }
    private var group: Group { detail?.group ?? Group() }
    private var noticeImages: [String] { group.noticeImages ?? [] }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("群公告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isManager {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(editing ? "取消" : "编辑") {
                            toggleEditing()
                        }
                        .font(.system(size: 15, weight: .medium))
                        .disabled(uploading || saving)
                    }
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView(text: "正在加载群公告…")
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群公告加载失败") {
                Task { await load(force: true) }
            }
        } else if editing {
            editorScroll
        } else {
            noticeScroll
        }
    }

    private var noticeScroll: some View {
        ScrollView {
            VStack(spacing: 14) {
                if noticeText.isEmpty && noticeImages.isEmpty {
                    OCEmptyState(
                        icon: "megaphone",
                        title: "暂无群公告",
                        subtitle: isManager ? "点击右上角「编辑」发布群公告" : "群主还没有发布公告"
                    )
                    .ocCardStyle()
                } else {
                    noticeCard
                }
                if isManager {
                    Button {
                        toggleEditing()
                    } label: {
                        Text("编辑群公告")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(OCTheme.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(OCTheme.primary.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }

    private var noticeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "megaphone.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.groupPretty)
                Text("群公告")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                if let updated = group.noticeUpdatedAt, updated > 0 {
                    Text("更新于 \(GroupDateText.day(updated))")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
            if !noticeText.isEmpty {
                Text(noticeText)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !noticeImages.isEmpty {
                noticeImageGrid(urls: noticeImages, editable: false)
            }
        }
        .padding(16)
        .ocCardStyle()
    }

    private var editorScroll: some View {
        ScrollView {
            VStack(spacing: 14) {
                textEditorCard
                imageEditorCard
                OCPrimaryButton(
                    title: saving ? "保存中…" : "保存公告",
                    loading: saving,
                    enabled: !saving && !uploading,
                    action: save
                )
            }
            .padding(16)
        }
    }

    private var textEditorCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("公告内容")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 8)
                Text("\(draftText.count)/500")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            ZStack(alignment: .topLeading) {
                if draftText.isEmpty {
                    Text("发布群公告，通知所有成员…")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.tertiaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                }
                TextEditor(text: $draftText)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(minHeight: 180)
                    .onChange(of: draftText) { value in
                        if value.count > 500 {
                            draftText = String(value.prefix(500))
                        }
                    }
            }
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous)
                    .stroke(OCTheme.separator, lineWidth: 1)
            )
        }
        .padding(16)
        .ocCardStyle()
    }

    private var imageEditorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("公告图片")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 8)
                Text("\(draftImages.count)/9")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            if !draftImages.isEmpty {
                noticeImageGrid(urls: draftImages, editable: true)
            }
            if draftImages.count < 9 {
                PhotosPicker(
                    selection: $pickedItems,
                    maxSelectionCount: max(1, 9 - draftImages.count),
                    matching: .images
                ) {
                    HStack(spacing: 6) {
                        if uploading {
                            ProgressView().scaleEffect(0.7)
                        } else {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(uploading ? "正在上传…" : "添加图片")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundColor(OCTheme.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(uploading || saving)
                .onChange(of: pickedItems) { _ in
                    uploadPicked()
                }
            }
        }
        .padding(16)
        .ocCardStyle()
    }

    /// 图片网格：查看模式下仅展示，编辑模式下右上角可删除。
    private func noticeImageGrid(urls: [String], editable: Bool) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
            spacing: 8
        ) {
            ForEach(urls, id: \.self) { url in
                ZStack(alignment: .topTrailing) {
                    AsyncImage(url: Endpoints.mediaURL(url)) { phase in
                        if let image = phase.image {
                            image
                                .resizable()
                                .scaledToFill()
                        } else {
                            ZStack {
                                OCTheme.fieldBackground
                                Image(systemName: "photo")
                                    .font(.system(size: 20))
                                    .foregroundColor(OCTheme.tertiaryText)
                            }
                        }
                    }
                    .frame(height: 92)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    if editable {
                        Button {
                            removeImage(url)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundColor(.white)
                                .background(Circle().fill(Color.black.opacity(0.45)))
                        }
                        .buttonStyle(.plain)
                        .padding(4)
                    }
                }
            }
        }
    }

    private var noticeText: String {
        (group.notice ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func toggleEditing() {
        guard isManager else { return }
        if editing {
            editing = false
            pickedItems = []
        } else {
            draftText = group.notice ?? ""
            draftImages = noticeImages
            pickedItems = []
            editing = true
        }
    }

    private func removeImage(_ url: String) {
        draftImages.removeAll { $0 == url }
    }

    private func uploadPicked() {
        guard !pickedItems.isEmpty else { return }
        let items = pickedItems
        pickedItems = []
        uploading = true
        Task {
            for item in items {
                if draftImages.count >= 9 { break }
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
            "noticeImages": draftImages
        ]
        Task {
            do {
                _ = try await GroupService.update(groupId, body: body)
                await load(force: true)
                GroupEvents.changed(groupId)
                app.showToast("群公告已保存")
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
