import SwiftUI
import UIKit

// MARK: - 主页

/// 权限与隐私：与 Android `PermissionsPrivacyScreen` 对齐。
///
/// 顺序：12 → SectionLabel("社交设置") → 加好友方式卡 → 10 → 黑名单卡
/// → 18 → SectionLabel("权限管理") → 权限管理卡
/// → 18 → SectionLabel("隐私说明") → 说明卡（4 条圆点）→ 14 → 底部说明 → 28。
struct PermissionsPrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 12)
                PrivacySectionLabel("社交设置")

                bigEntryCard(
                    icon: "person.badge.plus",
                    tint: OCTheme.orange,
                    background: OCTheme.orangeSoft,
                    title: "加我为好友的方式"
                ) {
                    Text("验证方式、加我途径、在线状态与朋友圈可见范围")
                    FriendAddSettingsView()
                }

                Color.clear.frame(height: 10)
                bigEntryCard(
                    icon: "hand.raised.fill",
                    tint: OCTheme.danger,
                    background: OCTheme.danger.opacity(0.10),
                    title: "黑名单管理"
                ) {
                    Text("查看已拉黑的用户，随时解除")
                    BlacklistView()
                }

                Color.clear.frame(height: 18)
                PrivacySectionLabel("权限管理")
                bigEntryCard(
                    icon: "lock.fill",
                    tint: OCTheme.orange,
                    background: OCTheme.orangeSoft,
                    title: "权限管理",
                    iconSize: 19
                ) {
                    Text("相机、相册、麦克风、通知")
                    PermissionsManagementView()
                }

                Color.clear.frame(height: 18)
                PrivacySectionLabel("隐私说明")
                privacyCard
                Color.clear.frame(height: 14)

                Text("权限由系统统一管理，橘子聊不会读取你未授权的内容。")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5)
                Color.clear.frame(height: 28)
            }
            .padding(.horizontal, 14)
        }
        .background(OCTheme.background)
        .navigationTitle("权限与隐私")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    /// 大入口卡：38 图标（圆角 11）+ 11 + 14.5 Medium 标题 / 2 / 11.5 副标题 + 8 + 18 箭头。
    /// 白卡入口行：38 图标块 + 11 → 14.5 Medium 标题 / 2 / 11.5 副文案（行高 16）→ 8 → 18 箭头，
    /// 外边距 14/14，圆角 16（对齐 Android `PermissionsPrivacyScreen` 的入口 Row）。
    /// `subtitle` 使用 ViewBuilder，便于按卡片高度需要追加内容（如第三张卡的图标尺寸参数）。
    private func bigEntryCard<Trailing: View, Extra: View>(
        icon: String,
        tint: Color,
        background: Color,
        title: String,
        @ViewBuilder subtitle: () -> some View,
        @ViewBuilder extra: () -> Extra = { EmptyView() },
        iconSize: CGFloat = 20,
        @ViewBuilder destination: () -> Trailing
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(background)
                    Image(systemName: icon)
                        .font(.system(size: iconSize))
                        .foregroundColor(tint)
                }
                .frame(width: 38, height: 38)

                Color.clear.frame(width: 11, height: 1)

                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(OCFont.medium(14.5))
                        .foregroundColor(OCTheme.text)
                    Color.clear.frame(height: 2)
                    subtitle()
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineSpacing(4.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear.frame(width: 8, height: 1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 18)
                extra()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 隐私说明卡：15/15 内边距，每条之间 11 间距，圆点 4 置于首行右上。
    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(privacyPoints, id: \.self) { point in
                HStack(alignment: .top, spacing: 9) {
                    Circle()
                        .fill(OCTheme.orange.opacity(0.7))
                        .frame(width: 4, height: 4)
                        .padding(.top, 7)
                    Text(point)
                        .font(OCFont.regular(12.5))
                        .foregroundColor(OCTheme.text.opacity(0.82))
                        .lineSpacing(6.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var privacyPoints: [String] {
        [
            "聊天内容仅用于消息传递与同步，不会用于广告推送，也不会提供给第三方。",
            "相机、相册、麦克风只在你主动使用对应功能时调用，不会在后台采集。",
            "不收集通讯录、位置、通话记录等与聊天无关的个人信息。",
            "你可以随时在系统设置中关闭权限，已收发的消息仍可正常查看。"
        ]
    }
}

// MARK: - 加我为好友的方式

/// 12 Medium 副文字色，left 5 / bottom 8（对齐 Android `PermissionsPrivacyScreen` 私有 SectionLabel）。
private struct PrivacySectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(OCFont.medium(12))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 5)
            .padding(.bottom, 8)
    }
}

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

/// 加我为好友的方式：与 Android `FriendAddSettingsPage` 对齐。
///
/// 顺序：12 → SettingsCard("好友申请") → 14 → SettingsCard("验证方式")
/// → 14 → SettingsCard("加我的途径") → 14 → SettingsCard("在线与动态")
/// → 14 → 保存状态行（文字 + 6 圆点）→ 28。
struct FriendAddSettingsView: View {
    @EnvironmentObject private var app: AppState

    @State private var loading = true
    @State private var errorText: String?
    @State private var saving = false
    @State private var settings = PrivacySettings()

    @State private var showQuestionSheet = false
    @State private var pendingMode: String?
    @State private var question = ""
    @State private var answer = ""
    @State private var questionError: String?

    private let modeOptions: [FriendModeOption] = [
        FriendModeOption(key: "anyone", title: "允许任何人", detail: "任何人都可以直接添加你为好友"),
        FriendModeOption(key: "verify", title: "需要验证信息", detail: "对方填写验证信息，由你确认"),
        FriendModeOption(key: "question", title: "需要正确回答问题", detail: "答对验证问题即可添加"),
        FriendModeOption(key: "confirm", title: "需要回答问题并由我确认", detail: "答对问题后仍需你同意")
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
            VStack(spacing: 0) {
                if loading {
                    OCLoadingView().padding(.top, 70)
                } else if let errorText, settingsLoaded == false {
                    OCErrorView(message: errorText) {
                        Task { await load(showError: true) }
                    }
                    .padding(.top, 50)
                } else {
                    Color.clear.frame(height: 12)

                    SettingsCard(title: "好友申请", subtitle: "控制谁能添加你为好友") {
                        SettingSwitchRow(
                            icon: "person.badge.plus",
                            title: "禁止加我为好友",
                            subtitle: blockRequests ? "已关闭全部好友申请入口" : "好友申请会按下方规则处理",
                            checked: blockRequests,
                            enabled: !saving
                        ) { value in
                            apply(blockRequests: value)
                        }
                    }

                    Color.clear.frame(height: 14)
                    SettingsCard(
                        title: "验证方式",
                        subtitle: blockRequests ? "已禁止加好友，以下规则暂不生效" : "选择别人添加你时需要完成的验证"
                    ) {
                        ForEach(Array(modeOptions.enumerated()), id: \.offset) { index, option in
                            ModeRow(
                                title: option.title,
                                subtitle: option.detail,
                                selected: addMode == option.key,
                                enabled: !saving
                            ) {
                                selectMode(option.key)
                            }
                            if index != modeOptions.count - 1 { SettingDivider() }
                        }
                        if isQuestionMode {
                            SettingDivider()
                            Button {
                                openQuestionSheet()
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "questionmark.circle")
                                        .font(.system(size: 17))
                                        .foregroundColor(OCTheme.orange)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("验证问题与答案")
                                            .font(OCFont.regular(13))
                                            .foregroundColor(OCTheme.text)
                                        Text(questionSummary)
                                            .font(OCFont.regular(11))
                                            .foregroundColor(OCTheme.secondaryText)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    Text("去设置")
                                        .font(OCFont.medium(11.5))
                                        .foregroundColor(OCTheme.orangeDeep)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(saving)
                        }
                    }

                    Color.clear.frame(height: 14)
                    SettingsCard(title: "加我的途径", subtitle: "关闭后，对应入口将无法找到你") {
                        ForEach(Array(channelOptions.enumerated()), id: \.offset) { index, option in
                            SettingSwitchRow(
                                icon: option.icon,
                                title: option.title,
                                subtitle: option.detail,
                                checked: channelChecked(option.key),
                                enabled: !saving
                            ) { value in
                                toggleChannel(option.key, value: value)
                            }
                            if index != channelOptions.count - 1 { SettingDivider() }
                        }
                    }

                    Color.clear.frame(height: 14)
                    SettingsCard(title: "在线与动态", subtitle: "仅影响他人看到的状态，不影响聊天") {
                        SettingSwitchRow(
                            icon: "eye.fill",
                            title: "展示在线状态",
                            subtitle: "关闭后好友看不到你的在线状态",
                            checked: showOnline,
                            enabled: !saving
                        ) { value in
                            apply(online: value)
                        }
                        SettingDivider()
                        HStack(spacing: 0) {
                            Text("朋友圈可见范围")
                                .font(OCFont.medium(14))
                                .foregroundColor(OCTheme.text)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 2)
                        ForEach(Array(visibilityOptions.enumerated()), id: \.offset) { index, option in
                            ModeRow(
                                title: option.title,
                                subtitle: option.detail,
                                selected: momentVisibility == option.key,
                                enabled: !saving
                            ) {
                                apply(visibility: option.key)
                            }
                            if index != visibilityOptions.count - 1 { SettingDivider() }
                        }
                    }

                    Color.clear.frame(height: 14)
                    HStack(spacing: 0) {
                        Text(saving ? "正在保存…" : "以上设置实时保存，仅你自己可见")
                            .font(OCFont.regular(11.5))
                            .foregroundColor(saving ? OCTheme.orangeDeep : OCTheme.secondaryText)
                        Spacer(minLength: 0)
                        Circle()
                            .fill(saving ? OCTheme.orange : OCTheme.green)
                            .frame(width: 6, height: 6)
                    }
                    .padding(.horizontal, 4)
                    Color.clear.frame(height: 28)
                }
            }
            .padding(.horizontal, 14)
        }
        .background(OCTheme.background)
        .navigationTitle("加我为好友的方式")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .scrollDismissesKeyboard(.interactively)
        .task { await load(showError: true) }
        .sheet(isPresented: $showQuestionSheet) {
            questionSheet
        }
    }

    @State private var settingsLoaded = false

    private var questionSummary: String {
        var text = settings.friendQuestion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if text.isEmpty { text = "还没有设置问题" }
        text += " · "
        text += hasFriendAnswer ? "答案已设置" : "答案未设置"
        return text
    }

    // MARK: 卡片

    /// SettingsCard：18 圆角白卡，标题区 16/16/14/6。
    private func SettingsCard<Content: View>(
        title: String,
        subtitle: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(OCFont.semibold(15))
                    .foregroundColor(OCTheme.text)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .leading)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// SettingSwitchRow：30（圆角 9）橙底图标 + 10 + 14 标题 / 10.5 副标题 + 8 + 开关。
    private func SettingSwitchRow(
        icon: String,
        title: String,
        subtitle: String,
        checked: Bool,
        enabled: Bool,
        onChange: @escaping (Bool) -> Void
    ) -> some View {
        HStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(OCTheme.orangeSoft)
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundColor(enabled ? OCTheme.orange : OCTheme.secondaryText)
            }
            .frame(width: 30, height: 30)

            Color.clear.frame(width: 10, height: 1)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(OCFont.regular(14))
                    .foregroundColor(enabled ? OCTheme.text : OCTheme.secondaryText)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(OCFont.regular(10.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: 8, height: 1)

            // 自绘开关：整行可点，避免 Toggle 嵌套在可点区域内重复触发。
            ZStack(alignment: checked ? .trailing : .leading) {
                Capsule()
                    .fill(checked ? OCTheme.orange : OCTheme.separator)
                    .frame(width: 44, height: 26)
                Circle()
                    .fill(Color.white)
                    .frame(width: 22, height: 22)
                    .padding(2)
            }
            .opacity(enabled ? 1 : 0.5)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            if enabled { onChange(!checked) }
        }
    }

    /// ModeRow：单选圆点 + 标题 14（选中橙深）/ 10.5 副标题，左 8 右 16、上下 5。
    private func ModeRow(
        title: String,
        subtitle: String,
        selected: Bool,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 0) {
                ZStack {
                    Circle()
                        .stroke(selected ? OCTheme.orange : Color(hex: 0xC9C2B8), lineWidth: 2)
                        .frame(width: 20, height: 20)
                    if selected {
                        Circle()
                            .fill(OCTheme.orange)
                            .frame(width: 10, height: 10)
                    }
                }
                .padding(.leading, 8)
                Color.clear.frame(width: 2, height: 1)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(selected ? OCFont.medium(14) : OCFont.regular(14))
                        .foregroundColor(selected ? OCTheme.orangeDeep : OCTheme.text)
                    Text(subtitle)
                        .font(OCFont.regular(10.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.trailing, 16)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func SettingDivider() -> some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.horizontal, 16)
    }

    private var questionSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("设置验证问题")
                    .font(OCFont.semibold(17))
                    .foregroundColor(OCTheme.text)
                Color.clear.frame(height: 8)
                Text("好友申请时需要回答正确才能添加你，答案仅用于校验，不会展示给对方。")
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                Color.clear.frame(height: 12)
                OCInputField(placeholder: "输入验证问题，如：我的生日是？", text: $question)
                    .onChange(of: question) { value in
                        if value.count > 80 { question = String(value.prefix(80)) }
                        questionError = nil
                    }
                Color.clear.frame(height: 10)
                OCInputField(
                    placeholder: hasFriendAnswer ? "验证答案已设置，留空表示不修改" : "设置验证答案",
                    text: $answer
                )
                .onChange(of: answer) { value in
                    if value.count > 100 { answer = String(value.prefix(100)) }
                    questionError = nil
                }
                if let questionError {
                    Text(questionError)
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.danger)
                        .padding(.top, 6)
                }
                Color.clear.frame(height: 16)
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    Button("取消") { showQuestionSheet = false }
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.secondaryText)
                    Button("保存") { saveQuestion() }
                        .font(OCFont.semibold(14))
                        .foregroundColor(OCTheme.orange)
                }
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.medium, .large])
    }

    // MARK: 逻辑

    private func load(showError: Bool) async {
        do {
            let value: PrivacySettings = try await APIClient.shared.get("/me/privacy")
            settings = value
            settingsLoaded = true
            question = (value.friendQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            errorText = nil
        } catch {
            if showError { errorText = OCPageError.text(of: error) }
        }
        loading = false
    }

    private func apply(blockRequests value: Bool) {
        settings.blockFriendRequests = value
        save()
    }

    private func apply(online value: Bool) {
        settings.showOnlineStatus = value
        save()
    }

    private func apply(visibility value: String) {
        settings.momentVisibility = value
        save()
    }

    private func selectMode(_ value: String) {
        if value == "question" || value == "confirm" {
            openQuestionSheet(mode: value)
            return
        }
        settings.friendAddMode = value
        save()
    }

    private func channelChecked(_ key: String) -> Bool {
        let channels = settings.friendChannels ?? FriendChannels()
        switch key {
        case "group": return channels.group ?? true
        case "qr": return channels.qr ?? true
        default: return channels.card ?? true
        }
    }

    private func toggleChannel(_ key: String, value: Bool) {
        var channels = settings.friendChannels ?? FriendChannels()
        switch key {
        case "group": channels.group = value
        case "qr": channels.qr = value
        default: channels.card = value
        }
        settings.friendChannels = channels
        save()
    }

    private func openQuestionSheet(mode: String? = nil) {
        pendingMode = mode
        question = (settings.friendQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        answer = ""
        questionError = nil
        showQuestionSheet = true
    }

    private func saveQuestion() {
        let value = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            questionError = "请输入验证问题"
            return
        }
        let secret = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hasFriendAnswer && secret.isEmpty {
            questionError = "请设置验证答案"
            return
        }
        showQuestionSheet = false
        if let pendingMode { settings.friendAddMode = pendingMode }
        pendingMode = nil
        settings.friendQuestion = value
        if !secret.isEmpty { settings.hasFriendAnswer = true }
        save()
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            do {
                let updated: PrivacySettings = try await APIClient.shared.patch(
                    "/me/privacy",
                    body: privacyBody()
                )
                settings = updated
                question = (updated.friendQuestion ?? question).trimmingCharacters(in: .whitespacesAndNewlines)
                settingsLoaded = true
            } catch {
                app.showToast(OCPageError.text(of: error))
                await load(showError: false)
            }
            saving = false
        }
    }

    private func privacyBody() -> APIClient.JSONBody {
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
        let answerValue = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !answerValue.isEmpty { body["friendAnswer"] = answerValue }
        return body
    }

    private func normalizedMode(_ value: String?) -> String {
        let key = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return modeOptions.contains { $0.key == key } ? key : "anyone"
    }

    private func normalizedVisibility(_ value: String?) -> String {
        let key = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return visibilityOptions.contains { $0.key == key } ? key : "all"
    }
}

// MARK: - 权限管理

private struct PermissionItem: Identifiable {
    let icon: String
    let title: String
    let detail: String

    var id: String { title }
}

/// 权限管理：与 Android `PermissionManagePage` 对齐。
///
/// 顺序：12 → 白卡（4 行：30 橙底图标 + 10 + 14.5 Medium 标题 / 2 / 11.5 说明 + 右「去系统设置」药丸，
/// 行间 0.5 分割线 54/15）→ 14 → 说明 11.5 → 28。
struct PermissionsManagementView: View {
    @Environment(\.openURL) private var openURL

    private let items: [PermissionItem] = [
        PermissionItem(icon: "camera.fill", title: "相机", detail: "用于扫一扫、拍摄头像与聊天照片，仅在你主动使用时开启。"),
        PermissionItem(icon: "photo.fill", title: "相册", detail: "用于选择并发送图片、设置头像，只读取你主动选择的照片。"),
        PermissionItem(icon: "mic.fill", title: "麦克风", detail: "用于录制和发送语音消息，不会在后台录音。"),
        PermissionItem(icon: "bell.badge.fill", title: "通知", detail: "用于接收新消息提醒，可随时在系统设置中关闭。")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 12)
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        row(item)
                        if index != items.count - 1 {
                            Rectangle()
                                .fill(OCTheme.separator)
                                .frame(height: 0.5)
                                .padding(.leading, 54)
                                .padding(.trailing, 15)
                        }
                    }
                }
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Color.clear.frame(height: 14)
                Text("权限由系统统一管理，你可以随时在系统设置中开启或关闭；关闭后仅影响对应功能，不影响已收发的消息。")
                    .font(OCFont.regular(11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(5.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 5)
                Color.clear.frame(height: 28)
            }
            .padding(.horizontal, 14)
        }
        .background(OCTheme.background)
        .navigationTitle("权限管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func row(_ item: PermissionItem) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(OCTheme.orangeSoft)
                Image(systemName: item.icon)
                    .font(.system(size: 17))
                    .foregroundColor(OCTheme.orange)
            }
            .frame(width: 30, height: 30)

            Color.clear.frame(width: 10, height: 1)

            VStack(alignment: .leading, spacing: 0) {
                Text(item.title)
                    .font(OCFont.medium(14.5))
                    .foregroundColor(OCTheme.text)
                Color.clear.frame(height: 2)
                Text(item.detail)
                    .font(OCFont.regular(11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(4.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: 8, height: 1)

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Text("去系统设置")
                    .font(OCFont.regular(10.5))
                    .foregroundColor(OCTheme.orangeDeep)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(OCTheme.card)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(OCTheme.orange.opacity(0.45), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
    }
}