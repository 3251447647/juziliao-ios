import SwiftUI
import UIKit

private struct FriendModeOption: Identifiable {
    let key: String
    let title: String
    let detail: String

    var id: String { key }
}

private struct FriendChannelOption: Identifiable {
    let key: String
    let title: String
    let detail: String
    let icon: String

    var id: String { key }
}

private struct MomentVisibilityOption: Identifiable {
    let key: String
    let title: String
    let detail: String

    var id: String { key }
}

/// 权限与隐私：好友添加方式、黑名单、系统权限与隐私说明。
struct PermissionsPrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OCSectionCard {
                    VStack(spacing: 0) {
                        NavigationLink {
                            FriendAddSettingsView()
                        } label: {
                            OCIconRow(
                                icon: "person.badge.plus",
                                title: "加我为好友的方式",
                                subtitle: "验证方式 · 加我途径 · 在线状态 · 朋友圈范围"
                            )
                        }
                        .buttonStyle(.plain)
                        OCDivider()
                        NavigationLink {
                            BlacklistView()
                        } label: {
                            OCIconRow(
                                icon: "hand.raised.fill",
                                tint: OCTheme.danger,
                                title: "黑名单管理",
                                subtitle: "查看已拉黑的用户，随时解除"
                            )
                        }
                        .buttonStyle(.plain)
                        OCDivider()
                        NavigationLink {
                            PermissionsManagementView()
                        } label: {
                            OCIconRow(
                                icon: "lock.shield.fill",
                                title: "权限管理",
                                subtitle: "相机 · 相册 · 麦克风 · 通知"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                OCSectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("隐私说明")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(OCTheme.text)
                        privacyPoint("聊天内容仅用于消息传递与同步，不会用于广告推送，也不会提供给第三方。")
                        privacyPoint("相机、相册、麦克风只在你主动使用对应功能时调用，不会在后台采集。")
                        privacyPoint("不收集通讯录、位置、通话记录等与聊天无关的个人信息。")
                        privacyPoint("你可以随时在系统设置中关闭权限，已收发的消息仍可正常查看。")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Text("权限由系统统一管理，橘子聊不会读取你未授权的内容。")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.tertiaryText)
                    .padding(.horizontal, 4)
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("权限与隐私")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func privacyPoint(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(OCTheme.primary)
                .frame(width: 4, height: 4)
                .padding(.top, 6)
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 加好友方式

struct FriendAddSettingsView: View {
    @EnvironmentObject private var app: AppState

    @State private var loading = true
    @State private var errorText: String?
    @State private var saving = false
    @State private var settings = PrivacySettings()
    @State private var question = ""
    @State private var answer = ""

    private let modeOptions: [FriendModeOption] = [
        FriendModeOption(key: "anyone", title: "允许任何人", detail: "任何人都可以直接添加你为好友"),
        FriendModeOption(key: "verify", title: "需要验证信息", detail: "对方填写验证信息，由你确认"),
        FriendModeOption(key: "question", title: "需要正确回答问题", detail: "答对验证问题即可添加"),
        FriendModeOption(key: "confirm", title: "回答问题并由我确认", detail: "答对问题后仍需你同意")
    ]

    private let channelOptions: [FriendChannelOption] = [
        FriendChannelOption(key: "group", title: "群聊", detail: "允许在群聊中添加我", icon: "person.3.fill"),
        FriendChannelOption(key: "qr", title: "我的二维码", detail: "允许扫码添加我", icon: "qrcode"),
        FriendChannelOption(key: "card", title: "好友发送的名片", detail: "允许通过名片添加我", icon: "person.crop.rectangle")
    ]

    private let visibilityOptions: [MomentVisibilityOption] = [
        MomentVisibilityOption(key: "all", title: "所有人", detail: "所有橘子聊用户都能查看"),
        MomentVisibilityOption(key: "friends", title: "仅好友", detail: "只有好友可以查看"),
        MomentVisibilityOption(key: "self", title: "仅自己", detail: "朋友圈仅自己可见")
    ]

    private var blockRequests: Bool { settings.blockFriendRequests ?? false }
    private var addMode: String { normalizedMode(settings.friendAddMode) }
    private var showOnline: Bool { settings.showOnlineStatus ?? true }
    private var momentVisibility: String { normalizedVisibility(settings.momentVisibility) }
    private var hasFriendAnswer: Bool { settings.hasFriendAnswer ?? false }
    private var isQuestionMode: Bool { addMode == "question" || addMode == "confirm" }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading {
                    OCLoadingView().padding(.top, 70)
                } else if let errorText {
                    OCErrorView(message: errorText) {
                        Task { await load(showError: true) }
                    }
                    .padding(.top, 50)
                } else {
                    blockCard
                    modeCard
                    if isQuestionMode { questionCard }
                    channelsCard
                    onlineCard
                    momentsCard
                    footer
                }
                Spacer(minLength: 20)
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("加我为好友的方式")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .scrollDismissesKeyboard(.interactively)
        .task { await load(showError: true) }
    }

    private var blockCard: some View {
        OCSectionCard {
            Toggle(isOn: Binding(
                get: { blockRequests },
                set: { value in
                    settings.blockFriendRequests = value
                    Task { await save() }
                }
            )) {
                rowLabel(
                    icon: "hand.raised.fill",
                    tint: OCTheme.danger,
                    title: "禁止加我为好友",
                    subtitle: blockRequests ? "已关闭全部好友申请入口" : "好友申请会按下方规则处理"
                )
            }
            .tint(OCTheme.primary)
            .padding(14)
            .disabled(saving)
        }
    }

    private var modeCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                sectionTitle("验证方式", subtitle: blockRequests ? "已禁止加好友，以下规则暂不生效" : "选择别人添加你时需要完成的验证")
                ForEach(modeOptions) { option in
                    Button {
                        guard addMode != option.key else { return }
                        settings.friendAddMode = option.key
                        Task { await save() }
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                Text(option.detail)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: addMode == option.key ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundColor(addMode == option.key ? OCTheme.primary : OCTheme.separator)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    if option.id != modeOptions.last?.id { OCDivider() }
                }
            }
            .padding(.bottom, 2)
        }
    }

    private var questionCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("验证问题", subtitle: "答案仅保存加密结果，不会展示给对方")
                OCInputField(placeholder: "输入验证问题，如：我的生日是？", text: $question, submitLabel: .next)
                    .onChange(of: question) { value in
                        if value.count > 80 { question = String(value.prefix(80)) }
                    }
                OCInputField(
                    placeholder: hasFriendAnswer ? "答案已设置，留空表示不修改" : "设置验证答案",
                    text: $answer,
                    secure: true,
                    submitLabel: .done
                )
                .onChange(of: answer) { value in
                    if value.count > 100 { answer = String(value.prefix(100)) }
                }
                if hasFriendAnswer {
                    Label("已设置过答案，留空保存不会修改原答案。", systemImage: "lock.fill")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.goldDeep)
                }
                OCPrimaryButton(title: "保存问题与答案", loading: saving, enabled: !saving) {
                    saveQuestion()
                }
            }
            .padding(14)
        }
    }

    private var channelsCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                sectionTitle("加我的途径", subtitle: "关闭后对应入口无法添加你")
                ForEach(channelOptions) { option in
                    Toggle(isOn: Binding(
                        get: { (settings.friendChannels ?? FriendChannels()).value(for: option.key) },
                        set: { value in
                            var channels = settings.friendChannels ?? FriendChannels()
                            switch option.key {
                            case "group": channels.group = value
                            case "qr": channels.qr = value
                            default: channels.card = value
                            }
                            settings.friendChannels = channels
                            Task { await save() }
                        }
                    )) {
                        rowLabel(
                            icon: option.icon,
                            tint: OCTheme.primary,
                            title: option.title,
                            subtitle: option.detail
                        )
                    }
                    .tint(OCTheme.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .disabled(saving)
                    if option.id != channelOptions.last?.id { OCDivider() }
                }
            }
            .padding(.bottom, 2)
        }
    }

    private var onlineCard: some View {
        OCSectionCard {
            Toggle(isOn: Binding(
                get: { showOnline },
                set: { value in
                    settings.showOnlineStatus = value
                    Task { await save() }
                }
            )) {
                rowLabel(
                    icon: "dot.radiowaves.left.and.right",
                    tint: OCTheme.online,
                    title: "展示在线状态",
                    subtitle: showOnline ? "好友可以看到你的在线圆点" : "已隐藏在线状态"
                )
            }
            .tint(OCTheme.primary)
            .padding(14)
            .disabled(saving)
        }
    }

    private var momentsCard: some View {
        OCSectionCard {
            VStack(spacing: 0) {
                sectionTitle("朋友圈可见范围", subtitle: "控制谁可以查看你的朋友圈")
                ForEach(visibilityOptions) { option in
                    Button {
                        guard momentVisibility != option.key else { return }
                        settings.momentVisibility = option.key
                        Task { await save() }
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                Text(option.detail)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: momentVisibility == option.key ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundColor(momentVisibility == option.key ? OCTheme.primary : OCTheme.separator)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    if option.id != visibilityOptions.last?.id { OCDivider() }
                }
            }
            .padding(.bottom, 2)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if saving {
                ProgressView().scaleEffect(0.7)
                Text("正在保存…")
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                Text("以上设置实时保存，仅你自己可见")
            }
            Spacer()
        }
        .font(.system(size: 11.5))
        .foregroundColor(saving ? OCTheme.primaryDark : OCTheme.secondaryText)
        .padding(.horizontal, 4)
    }

    private func rowLabel(icon: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 11) {
            OCIconTile(icon: icon, tint: tint, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.text)
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundColor(OCTheme.secondaryText)
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func normalizedMode(_ value: String?) -> String {
        let key = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return modeOptions.contains { $0.key == key } ? key : "anyone"
    }

    private func normalizedVisibility(_ value: String?) -> String {
        let key = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return visibilityOptions.contains { $0.key == key } ? key : "all"
    }

    private func load(showError: Bool) async {
        loading = true
        errorText = nil
        do {
            let value: PrivacySettings = try await APIClient.shared.get("/me/privacy")
            settings = value
            question = (value.friendQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            errorText = nil
        } catch {
            if showError { errorText = OCPageError.text(of: error) }
        }
        loading = false
    }

    private func save() async {
        guard !saving, !loading else { return }
        saving = true
        do {
            let updated: PrivacySettings = try await APIClient.shared.patch(
                "/me/privacy",
                body: privacyBody()
            )
            settings = updated
            question = (updated.friendQuestion ?? question).trimmingCharacters(in: .whitespacesAndNewlines)
            errorText = nil
        } catch {
            app.showToast(OCPageError.text(of: error))
            await load(showError: false)
        }
        saving = false
    }

    private func saveQuestion() {
        guard !saving else { return }
        let value = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            app.showToast("请填写验证问题")
            return
        }
        guard hasFriendAnswer || !secret.isEmpty else {
            app.showToast("请设置验证答案")
            return
        }
        settings.friendQuestion = value
        saving = true
        Task {
            do {
                let updated: PrivacySettings = try await APIClient.shared.patch(
                    "/me/privacy",
                    body: privacyBody(includeAnswer: true)
                )
                settings = updated
                question = (updated.friendQuestion ?? value).trimmingCharacters(in: .whitespacesAndNewlines)
                answer = ""
                app.showToast("验证问题已保存")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            saving = false
        }
    }

    private func privacyBody(includeAnswer: Bool = false) -> APIClient.JSONBody {
        var channels = settings.friendChannels ?? FriendChannels()
        if channels.group == nil { channels.group = true }
        if channels.qr == nil { channels.qr = true }
        if channels.card == nil { channels.card = true }
        var body: APIClient.JSONBody = [
            "blockFriendRequests": blockRequests,
            "friendAddMode": addMode,
            "friendQuestion": question.trimmingCharacters(in: .whitespacesAndNewlines),
            "friendChannels": [
                "group": channels.group ?? true,
                "qr": channels.qr ?? true,
                "card": channels.card ?? true
            ],
            "showOnlineStatus": showOnline,
            "momentVisibility": momentVisibility
        ]
        if includeAnswer {
            let value = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { body["friendAnswer"] = value }
        }
        return body
    }
}

// MARK: - 权限管理

private struct PermissionItem: Identifiable {
    let icon: String
    let title: String
    let detail: String

    var id: String { title }
}

struct PermissionsManagementView: View {
    @Environment(\.openURL) private var openURL

    private let items: [PermissionItem] = [
        PermissionItem(icon: "camera", title: "相机", detail: "拍摄头像、发送照片与扫描二维码"),
        PermissionItem(icon: "photo", title: "相册", detail: "选择头像、发送图片与保存二维码"),
        PermissionItem(icon: "mic", title: "麦克风", detail: "录制并发送语音消息"),
        PermissionItem(icon: "bell", title: "通知", detail: "接收新消息与好友申请提醒")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OCSectionCard {
                    VStack(spacing: 0) {
                        ForEach(items) { item in
                            HStack(alignment: .top, spacing: 12) {
                                OCIconTile(icon: item.icon, size: 34)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(OCTheme.text)
                                    Text(item.detail)
                                        .font(.system(size: 12))
                                        .foregroundColor(OCTheme.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            if item.id != items.last?.id { OCDivider(inset: 54) }
                        }
                    }
                }

                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                } label: {
                    Text("前往系统设置")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .ocCardStyle()
                }
                .buttonStyle(.plain)

                Text("权限由系统统一管理，关闭后仅影响对应功能，不会删除已发送或已接收的消息。")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("权限管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
