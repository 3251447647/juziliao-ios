import SwiftUI

/// 编辑群资料：群头像、群名称、群简介与搜索开关（仅群主可保存）。
struct GroupEditView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var detail: GroupDetailResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var loaded = false

    @State private var name = ""
    @State private var descriptionText = ""
    @State private var avatarURL: String?
    @State private var searchable = true
    @State private var uploadingAvatar = false
    @State private var saving = false

    private var meId: Int { app.me?.id ?? 0 }
    private var isOwner: Bool { GroupAccess.isOwner(detail, meId: meId) }

    var body: some View {
        content
            .background(OCTheme.background)
            .navigationTitle("编辑群资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if loading && detail == nil {
            OCLoadingView(text: "正在加载群资料…")
        } else if detail == nil {
            OCErrorView(message: errorText ?? "群资料加载失败") {
                Task { await load(force: true) }
            }
        } else {
            formScroll
        }
    }

    private var formScroll: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !isOwner {
                    readOnlyBanner
                }
                avatarCard
                nameCard
                descriptionCard
                searchCard
                if isOwner {
                    OCPrimaryButton(
                        title: "保存",
                        loading: saving,
                        enabled: !saving && !uploadingAvatar,
                        action: save
                    )
                }
            }
            .padding(16)
        }
    }

    private var readOnlyBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 13, weight: .semibold))
            Text("仅群主可以修改群头像、名称、简介与搜索设置，当前为只读查看。")
                .font(.system(size: 12))
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundColor(OCTheme.secondaryText)
        .padding(12)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var avatarCard: some View {
        GroupAvatarField(
            avatarURL: $avatarURL,
            uploading: $uploadingAvatar,
            name: name,
            size: 88,
            enabled: isOwner
        )
        .padding(.vertical, 20)
        .ocCardStyle()
    }

    private var nameCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("群名称")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 8)
                Text("\(name.count)/30")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            OCInputField(placeholder: "1-30 个字符", text: $name, submitLabel: .done)
                .disabled(!isOwner)
                .onChange(of: name) { value in
                    if value.count > 30 { name = String(value.prefix(30)) }
                }
        }
        .padding(16)
        .ocCardStyle()
    }

    private var descriptionCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("群简介")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 8)
                Text("\(descriptionText.count)/200")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            ZStack(alignment: .topLeading) {
                if descriptionText.isEmpty {
                    Text("介绍一下这个群（选填）")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.tertiaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                }
                TextEditor(text: $descriptionText)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(minHeight: 120)
                    .disabled(!isOwner)
                    .onChange(of: descriptionText) { value in
                        if value.count > 200 {
                            descriptionText = String(value.prefix(200))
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

    private var searchCard: some View {
        OCSectionCard {
            OCSettingRow(
                icon: "magnifyingglass",
                title: "允许被搜索",
                subtitle: "关闭后该群不会出现在群搜索中",
                showsChevron: false
            ) {
                Toggle("", isOn: $searchable)
                    .labelsHidden()
                    .tint(OCTheme.primary)
                    .disabled(!isOwner)
            }
            .padding(.vertical, 4)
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
            app.showToast("请输入群名称")
            return
        }
        guard trimmed.count <= 30 else {
            app.showToast("群名称最多 30 个字符")
            return
        }
        guard !saving, !uploadingAvatar else { return }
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
                app.showToast("群资料已保存")
                GroupEvents.changed(groupId)
                await app.refreshConversations()
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            saving = false
        }
    }
}
