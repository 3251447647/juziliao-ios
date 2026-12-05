import SwiftUI
import Foundation
import PhotosUI
import UIKit

/// 群资料编辑：群头像、群名称、群简介、群公告、可被搜索开关。
/// 仅群主可修改头像 / 名称 / 简介 / 搜索开关；管理员只能编辑群公告，其余字段只读。
@MainActor
struct GroupProfileEditView: View {
    let groupId: Int

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var loaded = false
    @State private var saving = false
    @State private var errorText: String?

    @State private var name = ""
    @State private var groupDescription = ""
    @State private var notice = ""
    @State private var searchable = true
    @State private var avatarURL = ""
    @State private var localAvatar: UIImage?

    @State private var uploadingAvatar = false
    @State private var showAvatarOptions = false
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var avatarItem: PhotosPickerItem?

    private var group: Group? { detail?.group }

    private var myRole: String? {
        if let role = detail?.myRole, !role.isEmpty { return role }
        return detail?.members.first(where: { $0.user.id == app.me?.id })?.role
    }

    private var isOwner: Bool {
        myRole == "owner" || group?.ownerId == app.me?.id
    }

    private var isAdmin: Bool {
        if isOwner { return true }
        if myRole == "admin" { return true }
        return detail?.members.first(where: { $0.user.id == app.me?.id })?.isAdminMember == true
    }

    private var canSave: Bool {
        (isOwner || isAdmin) && !loading && !saving && !uploadingAvatar
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, detail == nil {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else if detail != nil {
                    avatarCard
                    nameCard
                    descriptionCard
                    noticeCard
                    searchableCard
                    if !isOwner {
                        permissionHint
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("编辑群资料")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isOwner || isAdmin {
                    Button(saving ? "保存中…" : "保存") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                }
            }
        }
        .confirmationDialog("更换群头像", isPresented: $showAvatarOptions, titleVisibility: .visible) {
            Button("拍照") {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showCamera = true
                } else {
                    app.showToast("当前设备不支持拍照")
                }
            }
            Button("从相册选择") {
                showPhotoPicker = true
            }
            Button("取消", role: .cancel) {}
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $avatarItem, matching: .images)
        .onChange(of: avatarItem) { item in
            guard let item else { return }
            Task { @MainActor in
                defer { avatarItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    uploadAvatar(image)
                } else {
                    app.showToast("图片读取失败")
                }
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker(allowsEditing: true) { image in
                uploadAvatar(image)
            }
            .ignoresSafeArea()
        }
        .task {
            await load()
        }
    }

    // MARK: - 头像

    private var avatarCard: some View {
        VStack(spacing: 10) {
            ZStack {
                if let localAvatar {
                    Image(uiImage: localAvatar)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 88, height: 88)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                } else {
                    OCAvatar(
                        url: avatarURL,
                        size: 88,
                        corner: 22,
                        name: name,
                        isGroup: true,
                        pretty: group?.hasPrettyId ?? false
                    )
                }
                if uploadingAvatar {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                        .frame(width: 88, height: 88)
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                }
            }

            Button {
                showAvatarOptions = true
            } label: {
                Text(uploadingAvatar ? "上传中…" : "更换群头像")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(isOwner ? OCTheme.primary : OCTheme.secondaryText)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(
                        Capsule().fill(
                            (isOwner ? OCTheme.primary : OCTheme.secondaryText).opacity(0.1)
                        )
                    )
            }
            .buttonStyle(.plain)
            .disabled(!isOwner || uploadingAvatar)

            if !isOwner {
                Text("仅群主可更换群头像")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    // MARK: - 文本字段

    private var nameCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 8) {
                fieldTitle("群名称", limit: 30, count: name.count)
                TextField("群名称", text: $name)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                    .disabled(!isOwner)
                    .onChange(of: name) { value in
                        if value.count > 30 {
                            name = String(value.prefix(30))
                        }
                    }
            }
            .padding(16)
        }
    }

    private var descriptionCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 8) {
                fieldTitle("群简介", limit: 200, count: groupDescription.count)
                TextField("介绍一下这个群", text: $groupDescription, axis: .vertical)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(3...6)
                    .disabled(!isOwner)
                    .onChange(of: groupDescription) { value in
                        if value.count > 200 {
                            groupDescription = String(value.prefix(200))
                        }
                    }
            }
            .padding(16)
        }
    }

    private var noticeCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 8) {
                fieldTitle("群公告", limit: 500, count: notice.count)
                TextField("暂无群公告", text: $notice, axis: .vertical)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(3...8)
                    .disabled(!(isOwner || isAdmin))
                    .onChange(of: notice) { value in
                        if value.count > 500 {
                            notice = String(value.prefix(500))
                        }
                    }
            }
            .padding(16)
        }
    }

    private var searchableCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("可被搜索")
                            .font(.system(size: 15))
                            .foregroundColor(OCTheme.text)
                        Text("开启后可通过群号或群名称搜索到本群")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    Spacer()
                    Toggle("", isOn: $searchable)
                        .labelsHidden()
                        .tint(OCTheme.primary)
                        .disabled(!isOwner)
                }
                .padding(.horizontal, 16)
                .frame(height: 62)
            }
        }
    }

    private var permissionHint: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .semibold))
            Text(isAdmin ? "仅群主可修改群头像、群名称、群简介和搜索设置，你可以编辑群公告。" : "仅群主或管理员可编辑群资料。")
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundColor(OCTheme.secondaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func fieldTitle(_ title: String, limit: Int, count: Int) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            Spacer()
            Text("\(count)/\(limit)")
                .font(.system(size: 11))
                .foregroundColor(count >= limit ? OCTheme.danger : OCTheme.secondaryText.opacity(0.8))
        }
    }

    // MARK: - 保存

    private func save() {
        guard !saving, canSave else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = groupDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotice = notice.trimmingCharacters(in: .whitespacesAndNewlines)

        if isOwner && trimmedName.isEmpty {
            app.showToast("群名称不能为空")
            return
        }
        if isOwner && trimmedDescription.count > 200 {
            app.showToast("群简介不能超过 200 字")
            return
        }
        if trimmedNotice.count > 500 {
            app.showToast("群公告不能超过 500 字")
            return
        }

        saving = true
        errorText = nil
        Task {
            do {
                let response = try await APIClient.shared.updateGroup(
                    groupId: groupId,
                    name: isOwner ? trimmedName : nil,
                    avatar: isOwner ? avatarURL : nil,
                    description: isOwner ? trimmedDescription : nil,
                    notice: (isOwner || isAdmin) ? trimmedNotice : nil,
                    searchable: isOwner ? searchable : nil
                )
                apply(response.group)
                app.showToast("群资料已更新")
                dismiss()
            } catch {
                errorText = (error as? ApiError)?.message ?? "保存失败，请稍后重试"
                app.showToast((error as? ApiError)?.message ?? "保存失败，请稍后重试")
            }
            saving = false
        }
    }

    private func apply(_ updated: Group) {
        if var currentDetail = detail {
            currentDetail.group = updated
            detail = currentDetail
        }
        name = updated.name
        groupDescription = updated.descriptionText
        notice = (updated.notice ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        searchable = updated.isSearchable
        avatarURL = updated.avatar ?? ""
        localAvatar = nil

        if var conversation = app.conversations.first(where: { $0.isGroup && $0.groupId == groupId }) {
            conversation.title = updated.name
            conversation.avatar = updated.avatar
            conversation.memberCount = updated.memberCount
            conversation.groupVipLevel = updated.vipLevel
            conversation.groupVipExpireAt = updated.vipExpireAt
            conversation.groupPretty = updated.hasPrettyId
            conversation.groupHasPretty = updated.hasPrettyId
            conversation.groupPrettyId = updated.prettyNumber
            conversation.allMuted = updated.allMuted
            conversation.groupNo = updated.groupNo
            app.upsertConversation(conversation)
        }
        NotificationCenter.default.post(
            name: .ocGroupChanged,
            object: nil,
            userInfo: ["group": updated]
        )
    }

    // MARK: - 头像上传

    private func uploadAvatar(_ image: UIImage) {
        guard isOwner else { return }
        guard let data = ImageUtil.jpegData(image, maxDimension: 600) else {
            app.showToast("图片处理失败")
            return
        }
        localAvatar = image
        uploadingAvatar = true
        Task {
            do {
                let url = try await APIClient.shared.upload(
                    data: data,
                    filename: "group-avatar-\(UUID().uuidString).jpg",
                    mimeType: "image/jpeg"
                )
                avatarURL = url
                app.showToast("群头像已上传，保存后生效")
            } catch {
                localAvatar = nil
                app.showToast((error as? ApiError)?.message ?? "头像上传失败")
            }
            uploadingAvatar = false
        }
    }

    // MARK: - 数据

    private func load() async {
        if detail == nil {
            loading = true
        }
        errorText = nil
        do {
            let response = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
            detail = response
            if !loaded {
                name = response.group.name
                groupDescription = response.group.descriptionText
                notice = (response.group.notice ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                searchable = response.group.isSearchable
                avatarURL = response.group.avatar ?? ""
                loaded = true
            }
        } catch let error as ApiError {
            if detail == nil { errorText = error.message }
        } catch {
            if detail == nil { errorText = "网络异常，请稍后重试" }
        }
        loading = false
    }
}
