import SwiftUI
import PhotosUI
import UIKit

/// 编辑资料：头像 / 昵称 / 签名 / 地区 / 性别。
struct EditProfileView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var nickname = ""
    @State private var signature = ""
    @State private var region = ""
    @State private var gender = 0

    @State private var avatarURL: String?
    @State private var pickedItem: PhotosPickerItem?
    @State private var uploadingAvatar = false
    @State private var saving = false
    @State private var loaded = false

    private let genderOptions = [0, 1, 2]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                avatarCard
                formCard
                regionCard
                OCPrimaryButton(title: "保存", loading: saving, enabled: !saving && !uploadingAvatar, action: save)
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("编辑个人信息")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: fillFromMe)
        .onChange(of: pickedItem) { _ in
            loadAvatar()
        }
    }

    private var avatarCard: some View {
        VStack(spacing: 10) {
            PhotosPicker(selection: $pickedItem, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    OCAvatar(
                        url: avatarURL,
                        size: 84,
                        corner: 24,
                        name: nickname,
                        vipLevel: app.me?.effectiveVipLevel ?? 0,
                        pretty: app.me?.isPretty ?? false
                    )
                    ZStack {
                        Circle().fill(OCTheme.primary).frame(width: 26, height: 26)
                        if uploadingAvatar {
                            ProgressView().scaleEffect(0.6).tint(.white)
                        } else {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                        }
                    }
                    .overlay(Circle().stroke(OCTheme.card, lineWidth: 2))
                }
            }
            .buttonStyle(.plain)

            Text(uploadingAvatar ? "头像上传中…" : "点击更换头像")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .ocCardStyle()
    }

    private var formCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                fieldRow(title: "昵称") {
                    OCInputField(placeholder: "2-20 个字符", text: $nickname, contentType: .nickname)
                        .onChange(of: nickname) { value in
                            if value.count > 20 { nickname = String(value.prefix(20)) }
                        }
                }
                OCDivider()
                fieldRow(title: "个性签名") {
                    OCInputField(placeholder: "介绍一下自己", text: $signature, submitLabel: .done)
                        .onChange(of: signature) { value in
                            if value.count > 60 { signature = String(value.prefix(60)) }
                        }
                }
                OCDivider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("性别")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                    Picker("性别", selection: $gender) {
                        Text("保密").tag(0)
                        Text("男").tag(1)
                        Text("女").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(16)
                OCDivider()
                NavigationLink {
                    RegionPickerView(selection: region) { value in
                        region = value
                    }
                } label: {
                    OCSettingRow(icon: "mappin.and.ellipse", title: "地区", showsChevron: true) {
                        Text(regionLine)
                            .font(.system(size: 13))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var regionCard: some View {
        Text("昵称、签名会展示在聊天与个人主页；地区用于个人资料展示，可选填。")
            .font(.system(size: 11))
            .foregroundColor(OCTheme.tertiaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    private func fieldRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
            content()
        }
        .padding(16)
    }

    private var regionLine: String {
        let value = region.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未设置" : value
    }

    private func fillFromMe() {
        guard !loaded else { return }
        loaded = true
        guard let me = app.me else { return }
        nickname = me.displayName == "橘子用户" ? "" : me.nickname
        signature = me.signature ?? ""
        region = me.region ?? ""
        gender = genderOptions.contains(me.gender ?? 0) ? (me.gender ?? 0) : 0
        avatarURL = me.avatar
    }

    private func loadAvatar() {
        guard let item = pickedItem else { return }
        uploadingAvatar = true
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let normalized = ImageTool.normalized(image, maxDimension: 800) {
                do {
                    let url = try await APIClient.shared.uploadImage(normalized)
                    avatarURL = url
                } catch {
                    app.showToast(OCPageError.text(of: error))
                }
            } else {
                app.showToast("读取图片失败")
            }
            pickedItem = nil
            uploadingAvatar = false
        }
    }

    private func save() {
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if let message = Validators.nickname(name) {
            app.showToast(message)
            return
        }
        guard !saving, !uploadingAvatar else { return }
        saving = true
        var body: APIClient.JSONBody = [
            "nickname": name,
            "signature": signature.trimmingCharacters(in: .whitespacesAndNewlines),
            "region": region.trimmingCharacters(in: .whitespacesAndNewlines),
            "gender": gender
        ]
        if let avatarURL { body["avatar"] = avatarURL }
        Task {
            do {
                let payload: UserPayload = try await APIClient.shared.patch(Endpoints.Path.me, body: body)
                app.applyUser(payload.user)
                app.showToast("资料已更新")
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            saving = false
        }
    }
}

/// 地区选择：常用城市列表 + 自定义输入。
struct RegionPickerView: View {
    let selection: String
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var custom = ""

    private let presets = [
        "北京", "上海", "广州", "深圳", "杭州", "成都",
        "武汉", "南京", "西安", "重庆", "苏州", "天津"
    ]

    var body: some View {
        List {
            Section("自定义") {
                HStack(spacing: 10) {
                    OCInputField(placeholder: "输入地区，如 浙江 杭州", text: $custom, submitLabel: .done)
                    Button("确定") {
                        let value = custom.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !value.isEmpty else { return }
                        onPick(value)
                        dismiss()
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
                }
            }
            Section("常用") {
                ForEach(presets, id: \.self) { city in
                    Button {
                        onPick(city)
                        dismiss()
                    } label: {
                        HStack {
                            Text(city)
                                .foregroundColor(OCTheme.text)
                            Spacer()
                            if city == selection {
                                Image(systemName: "checkmark")
                                    .foregroundColor(OCTheme.primary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            if !selection.isEmpty {
                Section {
                    Button(role: .destructive) {
                        onPick("")
                        dismiss()
                    } label: {
                        Text("清除地区")
                    }
                }
            }
        }
        .navigationTitle("选择地区")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { custom = selection }
    }
}