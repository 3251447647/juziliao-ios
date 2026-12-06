import SwiftUI
import Foundation
import PhotosUI
import UIKit

/// 群公告（全屏）：文本 + 最多 9 张图片，群主/管理员可 PATCH notice / noticeImages。
/// 公告文本支持链接、号码识别；聊天里的 group_notice 卡片点击进入本页。
@MainActor
struct GroupNoticeView: View {
    let groupId: Int
    var groupName: String = ""
    var canManage: Bool = false

    @EnvironmentObject private var app: AppState

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?

    @State private var editing = false
    @State private var noticeText = ""
    @State private var images: [String] = []
    @State private var saving = false
    @State private var uploading = false

    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var viewerItem: ImageViewerItem?

    @State private var phoneNumber: String?
    @State private var lookupUserId: Int?
    @State private var showLookupUser = false
    @State private var lookupGroup: GroupSummary?
    @State private var showLookupGroup = false
    @State private var lookupChoice: LookupResponse?
    @State private var unknownNumber: String?
    @State private var lookingUp = false

    private var group: Group? { detail?.group }

    private var isOwner: Bool {
        if detail?.myRole == "owner" { return true }
        if let ownerId = group?.ownerId, ownerId == app.me?.id { return true }
        return detail?.members.first(where: { $0.user.id == app.me?.id })?.isOwnerMember == true
    }

    private var isManager: Bool {
        if canManage || isOwner { return true }
        if detail?.myRole == "admin" { return true }
        return detail?.members.first(where: { $0.user.id == app.me?.id })?.isAdminMember == true
    }

    private var displaySubtitle: String {
        let name = group?.name ?? groupName
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading && detail == nil {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, detail == nil {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else {
                    if editing {
                        editorCard
                        editImageGrid
                    } else {
                        noticeCard
                        if !images.isEmpty {
                            imageGrid
                        }
                    }
                    if let updated = group?.noticeUpdatedAt, updated > 0, !editing {
                        Text("更新于 \(TimeText.feed(updated))")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("群公告", subtitle: displaySubtitle.isEmpty ? nil : displaySubtitle)
        .ocHidesTabBar()
        .toolbar {
            if isManager && !editing && detail != nil {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("编辑") {
                        beginEditing()
                    }
                    .font(.system(size: 15, weight: .medium))
                }
            }
            if editing {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(saving || uploading ? "保存中…" : "保存") {
                        save()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .disabled(saving || uploading)
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        editing = false
                        resetFromGroup()
                    }
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .onChange(of: pickedItems) { items in
            guard !items.isEmpty else { return }
            Task { @MainActor in
                let current = items
                pickedItems = []
                await uploadImages(current)
            }
        }
        .fullScreenCover(item: $viewerItem) { item in
            ImageViewer(item: item)
        }
        .navigationDestination(isPresented: $showLookupUser) {
            if let lookupUserId {
                UserProfileView(userId: lookupUserId, groupId: groupId)
            }
        }
        .navigationDestination(isPresented: $showLookupGroup) {
            if let lookupGroup {
                GroupPreviewView(group: lookupGroup)
            }
        }
        .confirmationDialog(
            lookupChoice != nil || unknownNumber != nil
                ? (lookupChoice != nil ? "找到多个结果" : "未找到 \(unknownNumber ?? "")")
                : "号码 \(phoneNumber ?? "")",
            isPresented: Binding(
                get: { lookupChoice != nil || unknownNumber != nil || phoneNumber != nil },
                set: { value in
                    if !value {
                        lookupChoice = nil
                        unknownNumber = nil
                        phoneNumber = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            if let user = lookupChoice?.user {
                Button("查看用户 \(user.displayName)") {
                    lookupUserId = user.id
                    showLookupUser = true
                    lookupChoice = nil
                }
            }
            if let group = lookupChoice?.group {
                Button("查看群聊 \(group.name)") {
                    lookupGroup = group
                    showLookupGroup = true
                    lookupChoice = nil
                }
            }
            if unknownNumber != nil {
                Button("复制号码") {
                    if let value = unknownNumber {
                        UIPasteboard.general.string = value
                        app.showToast("号码已复制")
                    }
                    unknownNumber = nil
                }
                Button("拨号") {
                    if let value = unknownNumber,
                       let url = URL(string: "tel://\(value.filter { "0123456789+".contains($0) })") {
                        UIApplication.shared.open(url)
                    }
                    unknownNumber = nil
                }
            }
            if phoneNumber != nil {
                Button("复制号码") {
                    UIPasteboard.general.string = phoneNumber
                    app.showToast("号码已复制")
                    phoneNumber = nil
                }
                Button("拨号") {
                    if let value = phoneNumber,
                       let url = URL(string: "tel://\(value.filter { "0123456789+".contains($0) })") {
                        UIApplication.shared.open(url)
                    }
                    phoneNumber = nil
                }
            }
            Button("取消", role: .cancel) {
                lookupChoice = nil
                unknownNumber = nil
                phoneNumber = nil
            }
        }
    }

    // MARK: - 阅读

    private var noticeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "megaphone.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
                Text("群公告")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 0)
                if isManager {
                    Button("编辑") { beginEditing() }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                }
            }

            let text = (detail?.group.noticeText ?? "")
            if text.isEmpty {
                Text("暂无群公告")
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(TextLinkifier.attributed(text, isMine: false))
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
                    .tint(OCTheme.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.openURL, OpenURLAction { url in
                        handleLink(url)
                        return .handled
                    })
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private var imageGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("公告图片")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.leading, 4)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(Array(images.enumerated()), id: \.offset) { index, url in
                    Button {
                        openViewer(index)
                    } label: {
                        OCSquareRemoteImage(url: Endpoints.mediaURL(url), displaySize: 108)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 编辑

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Text("公告内容")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer()
                Text("\(noticeText.count)/500")
                    .font(.system(size: 11))
                    .foregroundColor(noticeText.count >= 500 ? OCTheme.danger : OCTheme.secondaryText.opacity(0.8))
            }

            TextEditor(text: $noticeText)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
                .frame(minHeight: 180)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: noticeText) { value in
                    if value.count > 500 {
                        noticeText = String(value.prefix(500))
                    }
                }
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private var editImageGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text("公告图片")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Text("\(images.count)/9")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                Spacer(minLength: 0)
            }
            .padding(.leading, 4)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(Array(images.enumerated()), id: \.offset) { index, url in
                    ZStack(alignment: .topTrailing) {
                        OCSquareRemoteImage(url: Endpoints.mediaURL(url), displaySize: 104)
                        Button {
                            guard index < images.count else { return }
                            images.remove(at: index)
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

                if images.count < 9 {
                    PhotosPicker(
                        selection: $pickedItems,
                        maxSelectionCount: max(1, 9 - images.count),
                        matching: .images
                    ) {
                        VStack(spacing: 5) {
                            if uploading {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .medium))
                            }
                            Text(uploading ? "上传中…" : "添加图片")
                                .font(.system(size: 10.5))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 104)
                        .background(OCTheme.fieldBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(uploading)
                }
            }
        }
    }

    // MARK: - 数据

    private func beginEditing() {
        guard isManager else {
            app.showToast("仅群主或管理员可编辑群公告")
            return
        }
        resetFromGroup()
        editing = true
    }

    private func resetFromGroup() {
        noticeText = group?.noticeText ?? ""
        images = group?.noticeImageList ?? []
    }

    private func save() {
        guard isManager, !saving, !uploading else { return }
        let text = noticeText.trimmingCharacters(in: .whitespacesAndNewlines)
        saving = true
        Task {
            defer { saving = false }
            do {
                let response = try await APIClient.shared.updateGroup(
                    groupId: groupId,
                    notice: text,
                    noticeImages: images
                )
                if var current = detail {
                    current.group = response.group
                    detail = current
                }
                editing = false
                app.showToast("群公告已更新")
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["group": response.group]
                )
                NotificationCenter.default.post(
                    name: .ocGroupChanged,
                    object: nil,
                    userInfo: ["groupId": groupId]
                )
            } catch {
                app.showToast((error as? ApiError)?.message ?? "群公告保存失败")
            }
        }
    }

    private func uploadImages(_ items: [PhotosPickerItem]) async {
        guard isManager else { return }
        let room = max(0, 9 - images.count)
        let selected = Array(items.prefix(room))
        guard !selected.isEmpty else { return }
        uploading = true
        defer { uploading = false }
        for item in selected {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let jpeg = ImageUtil.jpegData(image, maxDimension: 1600) else {
                    app.showToast("图片读取失败")
                    continue
                }
                let url = try await APIClient.shared.upload(
                    data: jpeg,
                    filename: "group-notice-\(UUID().uuidString).jpg",
                    mimeType: "image/jpeg"
                )
                images.append(url)
            } catch {
                app.showToast((error as? ApiError)?.message ?? "图片上传失败")
            }
        }
    }

    private func load() async {
        if detail == nil { loading = true }
        errorText = nil
        do {
            let response = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
            detail = response
            if !editing {
                resetFromGroup()
            }
        } catch let error as ApiError {
            if detail == nil { errorText = error.message }
        } catch {
            if detail == nil { errorText = "网络异常，请稍后重试" }
        }
        loading = false
    }

    private func openViewer(_ index: Int) {
        let sources = images.compactMap { url -> ImageViewerSource? in
            guard let resolved = Endpoints.mediaURL(url) else { return nil }
            return ImageViewerSource(url: resolved, localPath: nil)
        }
        guard !sources.isEmpty else { return }
        viewerItem = ImageViewerItem(
            sources: sources,
            initialIndex: min(max(0, index), sources.count - 1)
        )
    }

    private func handleLink(_ url: URL) {
        if let mentionUserId = ChatMentionLinkifier.userId(from: url) {
            lookupUserId = mentionUserId
            showLookupUser = true
            return
        }
        if let lookup = TextLinkifier.lookupNumber(from: url) {
            performLookup(lookup)
            return
        }
        if let phone = TextLinkifier.phoneNumber(from: url) {
            phoneNumber = phone
            return
        }
        UIApplication.shared.open(url)
    }

    private func performLookup(_ value: String) {
        let keyword = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, !lookingUp else { return }
        lookingUp = true
        Task {
            defer { lookingUp = false }
            do {
                let response: LookupResponse = try await APIClient.shared.lookup(keyword)
                if response.user != nil, response.group != nil {
                    lookupChoice = response
                } else if let user = response.user {
                    lookupUserId = user.id
                    showLookupUser = true
                } else if let group = response.group {
                    lookupGroup = group
                    showLookupGroup = true
                } else {
                    unknownNumber = keyword
                }
            } catch {
                app.showToast((error as? ApiError)?.message ?? "查询失败")
            }
        }
    }
}
