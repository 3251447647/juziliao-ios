import SwiftUI
import PhotosUI
import UIKit

/// 编辑群资料：群头像、群名称、群简介、可被搜索开关（仅群主可保存）。
/// 版式对齐 `GroupEditScreen.kt`：卡片圆角 18、84 头像（圆角 24）、14 Medium 字段标题。
struct GroupEditView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var loaded = false

    @State private var name = ""
    @State private var nameError: String?
    @State private var descriptionText = ""
    @State private var avatarURL: String?
    @State private var searchable = true
    @State private var uploadingAvatar = false
    @State private var saving = false
    @State private var pickedItem: PhotosPickerItem?

    private var meId: Int { app.me?.id ?? 0 }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "编辑群资料", onBack: { dismiss() })
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
            .onChange(of: pickedItem) { _ in
                uploadAvatar()
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群资料加载失败") {
                Task { await load(force: true) }
            }
        } else {
            form
        }
    }

    private var form: some View {
        ScrollView {
            VStack(spacing: 0) {
                if !isOwner {
                    Text("仅群主可以修改群头像、名称、简介与可被搜索状态，当前为只读查看。")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.bottom, 12)
                }

                avatarCard
                    .padding(.bottom, 12)
                fieldsCard
                    .padding(.bottom, 12)
                searchCard

                if isOwner {
                    OCPrimaryButton(
                        title: "保存",
                        loading: saving,
                        enabled: !saving && !uploadingAvatar,
                        action: save
                    )
                    .padding(.top, 20)
                }
                Color.clear.frame(height: 28)
            }
            .padding(.top, 14)
            .padding(.horizontal, 14)
        }
    }

    private var avatarCard: some View {
        VStack(spacing: 10) {
            PhotosPicker(selection: $pickedItem, matching: .images) {
                ZStack {
                    OCAvatar(
                        url: avatarURL,
                        size: 84,
                        corner: 24,
                        name: name,
                        isGroup: true
                    )
                    if uploadingAvatar {
                        ZStack {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(Color.black.opacity(0.4))
                            ProgressView()
                                .scaleEffect(0.5)
                                .tint(.white)
                        }
                        .frame(width: 84, height: 84)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(!isOwner || uploadingAvatar)

            HStack(spacing: 5) {
                Image(systemName: "photo.on.rectangle")
                    .font(OCFont.regular(14))
                    .foregroundColor(isOwner ? OCTheme.orange : OCTheme.secondaryText)
                Text(uploadingAvatar ? "头像上传中…" : (isOwner ? "点击更换群头像" : "群头像"))
                    .font(OCFont.regular(12))
                    .foregroundColor(isOwner ? OCTheme.orange : OCTheme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var fieldsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("群名称")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                Text("\(name.count)/30")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            field(
                text: $name,
                placeholder: "输入群名称",
                isError: nameError != nil
            )
            .padding(.top, 8)
            .onChange(of: name) { value in
                if value.count > 30 { name = String(value.prefix(30)) }
                nameError = nil
            }
            if let nameError {
                Text(nameError)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 4)
                    .padding(.leading, 4)
            }

            HStack(spacing: 0) {
                Text("群简介")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                Text("\(descriptionText.count)/200")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.top, 16)

            ZStack(alignment: .topLeading) {
                if descriptionText.isEmpty {
                    Text("介绍一下这个群吧")
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 14)
                        .padding(.leading, 14)
                }
                TextEditor(text: $descriptionText)
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 74, maxHeight: 140)
                    .disabled(!isOwner)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .onChange(of: descriptionText) { value in
                        if value.count > 200 {
                            descriptionText = String(value.prefix(200))
                        }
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
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func field(text: Binding<String>, placeholder: String, isError: Bool) -> some View {
        TextField(placeholder, text: text)
            .font(OCFont.regular(15))
            .foregroundColor(isOwner ? OCTheme.text : OCTheme.secondaryText)
            .disabled(!isOwner)
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isError ? OCTheme.danger : OCTheme.separator, lineWidth: 1)
            )
    }

    private var searchCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("可被搜索")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.text)
                Text(
                    searchable
                        ? "其他用户可通过群号或群名称搜索到该群"
                        : "该群不会出现在群搜索和号码查找结果中"
                )
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle("", isOn: $searchable)
                .labelsHidden()
                .tint(OCTheme.orange)
                .disabled(!isOwner)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: 业务

    private func uploadAvatar() {
        guard isOwner, let item = pickedItem else {
            pickedItem = nil
            return
        }
        uploadingAvatar = true
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let normalized = ImageTool.normalized(image, maxDimension: 800) {
                do {
                    avatarURL = try await APIClient.shared.uploadImage(normalized)
                } catch {
                    app.showToast(OCPageError.text(of: error))
                }
            } else {
                app.showToast("读取头像失败")
            }
            pickedItem = nil
            uploadingAvatar = false
        }
    }

    private func load(force: Bool = false) async {
        if !force, detail != nil { return }
        if detail == nil { loading = true }
        do {
            let value = try await GroupService.detail(groupId)
            detail = value
            errorText = nil
            if !loaded {
                apply(value.group)
                loaded = true
            }
        } catch {
            if detail == nil {
                errorText = OCPageError.text(of: error)
            }
        }
        loading = false
    }

    private func apply(_ group: Group) {
        name = group.name
        descriptionText = group.description ?? ""
        avatarURL = group.avatar
        searchable = group.isSearchable
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            nameError = "群名称不能为空"
            return
        }
        guard trimmed.count <= 30 else {
            nameError = "群名称最多 30 个字"
            return
        }
        guard descriptionText.count <= 200 else {
            app.showToast("群简介最多 200 个字")
            return
        }
        guard isOwner, !saving else { return }
        nameError = nil
        saving = true
        var body: APIClient.JSONBody = [
            "name": trimmed,
            "description": descriptionText.trimmingCharacters(in: .whitespacesAndNewlines),
            "searchable": searchable
        ]
        if let avatarURL, !avatarURL.isEmpty {
            body["avatar"] = avatarURL
        }
        Task {
            do {
                _ = try await GroupService.update(groupId, body: body)
                await app.refreshConversations()
                GroupEvents.changed(groupId)
                app.showToast("群资料已更新")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            saving = false
        }
    }
}