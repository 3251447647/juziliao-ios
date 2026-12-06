import SwiftUI
import Foundation

private struct FriendAddModeOption: Identifiable {
    let key: String
    let title: String
    let detail: String

    var id: String { key }
}

private struct FriendChannelOption: Identifiable {
    let key: String
    let title: String
    let detail: String
    let defaultValue: Bool

    var id: String { key }
}

private struct MomentVisibilityOption: Identifiable {
    let key: String
    let title: String
    let detail: String

    var id: String { key }
}

@MainActor
struct FriendAddSettingsView: View {
    @EnvironmentObject private var app: AppState

    @State private var loading = true
    @State private var errorText: String?
    @State private var saving = false
    @State private var needsSave = false
    @State private var savingQuestion = false

    @State private var blockRequests = false
    @State private var addMode = "anyone"
    @State private var savedAddMode = "anyone"
    @State private var question = ""
    @State private var answer = ""
    @State private var hasAnswer = false

    @State private var channels = FriendChannels(
        group: nil,
        qr: nil,
        card: nil
    )
    @State private var showOnlineStatus = true
    @State private var momentVisibility = "all"

    private let modeOptions: [FriendAddModeOption] = [
        FriendAddModeOption(
            key: "anyone",
            title: "允许任何人加我",
            detail: "无需验证，好友申请直接送达"
        ),
        FriendAddModeOption(
            key: "verify",
            title: "需要验证消息",
            detail: "对方填写验证消息后可提交申请"
        ),
        FriendAddModeOption(
            key: "question",
            title: "回答问题",
            detail: "答对预设问题才能添加我为好友"
        ),
        FriendAddModeOption(
            key: "confirm",
            title: "需要我确认",
            detail: "申请进入新朋友，由我同意后成为好友"
        )
    ]

    private let channelOptions: [FriendChannelOption] = [
        FriendChannelOption(
            key: "group",
            title: "群聊",
            detail: "群成员可以通过群聊添加我",
            defaultValue: true
        ),
        FriendChannelOption(
            key: "qr",
            title: "我的二维码",
            detail: "对方可通过扫一扫我的二维码添加",
            defaultValue: true
        ),
        FriendChannelOption(
            key: "card",
            title: "好友名片",
            detail: "对方可通过好友分享的名片添加",
            defaultValue: true
        )
    ]

    private let visibilityOptions: [MomentVisibilityOption] = [
        MomentVisibilityOption(key: "all", title: "所有人", detail: "所有橘子聊用户可见"),
        MomentVisibilityOption(key: "friends", title: "仅好友", detail: "只有好友可见"),
        MomentVisibilityOption(key: "self", title: "仅自己", detail: "仅自己可见，好友不可查看")
    ]

    private var questionMode: Bool { addMode == "question" }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else {
                    blockCard
                    modeCard
                    if questionMode {
                        questionCard
                    }
                    channelsCard
                    onlineCard
                    momentsCard
                    privacyNote
                }

                Spacer(minLength: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("加我为好友的方式")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .task {
            await load()
        }
        .overlay(alignment: .bottom) {
            if saving || savingQuestion {
                HStack(spacing: 7) {
                    ProgressView()
                        .scaleEffect(0.7)
                    Text("正在保存…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.toastText)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(OCTheme.toastFill)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(OCTheme.toastBorder, lineWidth: 1))
                .padding(.bottom, 16)
            }
        }
    }

    // MARK: - 禁止加我

    private var blockCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                Toggle(isOn: Binding(
                    get: { blockRequests },
                    set: { value in
                        blockRequests = value
                        scheduleSave()
                    }
                )) {
                    HStack(spacing: 12) {
                        iconTile("hand.raised.fill", color: OCTheme.danger)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("禁止加我")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(OCTheme.text)
                            Text(blockRequests ? "已关闭所有好友申请入口" : "关闭后任何人无法向你发送好友申请")
                                .font(.system(size: 11.5))
                                .foregroundColor(OCTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .tint(OCTheme.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                if blockRequests {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("开启后二维码、群聊、名片等途径均无法添加你")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(OCTheme.danger)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                }
            }
        }
    }

    // MARK: - 验证方式

    private var modeCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                sectionTitle("验证方式", subtitle: "对方添加你时的验证规则")
                ForEach(Array(modeOptions.enumerated()), id: \.element.id) { index, option in
                    Button {
                        guard addMode != option.key else { return }
                        addMode = option.key
                        scheduleSave()
                    } label: {
                        HStack(spacing: 12) {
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
                                .font(.system(size: 20, weight: .regular))
                                .foregroundColor(addMode == option.key ? OCTheme.primary : OCTheme.separator)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < modeOptions.count - 1 {
                        OCRowDivider(leading: 14)
                    }
                }
            }
            .padding(.bottom, 2)
        }
    }

    // MARK: - 验证问题

    private var questionCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("验证问题", subtitle: "答案不会回显，仅保存加密结果")

                TextField("例如：我的生日是哪一天？", text: $question)
                    .font(.system(size: 15))
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(OCTheme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .onChange(of: question) { value in
                        if value.count > 80 {
                            question = String(value.prefix(80))
                        }
                    }

                SecureField("输入答案（不回显）", text: $answer)
                    .font(.system(size: 15))
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(OCTheme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .onChange(of: answer) { value in
                        if value.count > 100 {
                            answer = String(value.prefix(100))
                        }
                    }

                if hasAnswer {
                    Label("已设置过答案，留空保存不会修改原答案。", systemImage: "lock.fill")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.goldDeep)
                }

                Button {
                    saveQuestion()
                } label: {
                    HStack(spacing: 6) {
                        if savingQuestion {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.75)
                        }
                        Text(savingQuestion ? "保存中…" : "保存问题与答案")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(savingQuestion)

                Text("对方回答正确后才能发送好友申请；保存问题与答案后「回答问题」验证才会生效。")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
    }

    // MARK: - 加我途径

    private var channelsCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                sectionTitle("加我途径", subtitle: "关闭后对应入口无法添加你")
                ForEach(Array(channelOptions.enumerated()), id: \.element.id) { index, option in
                    Toggle(isOn: Binding(
                        get: { channelValue(option.key, fallback: option.defaultValue) },
                        set: { value in
                            setChannel(option.key, value: value)
                            scheduleSave()
                        }
                    )) {
                        HStack(spacing: 12) {
                            iconTile(channelIcon(option.key), color: channelColor(option.key))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(option.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                Text(option.detail)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .tint(OCTheme.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    if index < channelOptions.count - 1 {
                        OCRowDivider(leading: 54)
                    }
                }
            }
            .padding(.bottom, 2)
        }
    }

    // MARK: - 在线状态

    private var onlineCard: some View {
        OCSectionCard {
            Toggle(isOn: Binding(
                get: { showOnlineStatus },
                set: { value in
                    showOnlineStatus = value
                    scheduleSave()
                }
            )) {
                HStack(spacing: 12) {
                    iconTile("dot.radiowaves.left.and.right", color: OCTheme.online)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("在线状态")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(OCTheme.text)
                        Text(showOnlineStatus ? "好友可以看到你的在线圆点" : "已隐藏在线状态，好友看不到在线圆点")
                            .font(.system(size: 11.5))
                            .foregroundColor(OCTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .tint(OCTheme.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    // MARK: - 朋友圈可见范围

    private var momentsCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 0) {
                sectionTitle("朋友圈可见范围", subtitle: "控制谁可以查看你的朋友圈")
                ForEach(Array(visibilityOptions.enumerated()), id: \.element.id) { index, option in
                    Button {
                        guard momentVisibility != option.key else { return }
                        momentVisibility = option.key
                        scheduleSave()
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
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

                    if index < visibilityOptions.count - 1 {
                        OCRowDivider(leading: 14)
                    }
                }
            }
            .padding(.bottom, 2)
        }
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.primaryDark)
                .padding(.top, 1)
            Text("以上设置仅影响他人添加你与查看你的方式，不会改变已有的好友关系。验证答案仅保存加密结果，我们无法查看明文。")
                .font(.system(size: 11.5))
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    // MARK: - 组件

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

    private func iconTile(_ icon: String, color: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(color.opacity(0.13))
                .frame(width: 30, height: 30)
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(color)
        }
    }

    private func channelIcon(_ key: String) -> String {
        switch key {
        case "group": return "person.3.fill"
        case "qr": return "qrcode"
        case "card": return "person.crop.rectangle"
        default: return "link"
        }
    }

    private func channelColor(_ key: String) -> Color {
        switch key {
        case "group": return Color(hex: 0x4C9AFF)
        case "qr": return Color(hex: 0x6E5BFF)
        case "card": return Color(hex: 0x34C759)
        default: return OCTheme.secondaryText
        }
    }

    // MARK: - 数据

    private func load() async {
        loading = true
        errorText = nil
        do {
            let settings = try await APIClient.shared.fetchPrivacy()
            apply(settings)
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            errorText = error.message
        } catch {
            errorText = "网络异常，请稍后重试"
        }
        loading = false
    }

    private func apply(_ settings: PrivacySettings, includeQuestion: Bool = true) {
        blockRequests = settings.blockFriendRequests ?? false
        addMode = normalizedMode(settings.friendAddMode)
        savedAddMode = addMode
        if includeQuestion {
            question = settings.friendQuestion ?? ""
        }
        hasAnswer = settings.hasFriendAnswer ?? false
        channels = settings.friendChannels ?? FriendChannels(
            group: nil,
            qr: nil,
            card: nil
        )
        showOnlineStatus = settings.showOnlineStatus ?? true
        momentVisibility = normalizedVisibility(settings.momentVisibility)
    }

    private func normalizedMode(_ value: String?) -> String {
        let key = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return modeOptions.contains(where: { $0.key == key }) ? key : "anyone"
    }

    private func normalizedVisibility(_ value: String?) -> String {
        let key = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return visibilityOptions.contains(where: { $0.key == key }) ? key : "all"
    }

    private func channelValue(_ key: String, fallback: Bool) -> Bool {
        switch key {
        case "group": return channels.group ?? fallback
        case "qr": return channels.qr ?? fallback
        case "card": return channels.card ?? fallback
        default: return fallback
        }
    }

    private func setChannel(_ key: String, value: Bool) {
        switch key {
        case "group": channels.group = value
        case "qr": channels.qr = value
        case "card": channels.card = value
        default: break
        }
    }

    private func snapshotBody(includeAnswer: Bool = false) -> [String: Any] {
        let questionText = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let answerText = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let readyForQuestion = !questionText.isEmpty && (!answerText.isEmpty || hasAnswer)
        let effectiveMode = (addMode == "question" && !readyForQuestion) ? savedAddMode : addMode
        var body: [String: Any] = [
            "blockFriendRequests": blockRequests,
            "friendAddMode": effectiveMode,
            "friendQuestion": questionText,
            "friendChannels": [
                "group": channelValue("group", fallback: true),
                "qr": channelValue("qr", fallback: true),
                "card": channelValue("card", fallback: true)
            ],
            "showOnlineStatus": showOnlineStatus,
            "momentVisibility": momentVisibility
        ]
        if includeAnswer {
            let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                body["friendAnswer"] = trimmed
            }
        }
        return body
    }

    private func scheduleSave() {
        guard !loading else { return }
        needsSave = true
        guard !savingQuestion, !saving else { return }
        saving = true
        Task { @MainActor in
            defer { saving = false }
            while needsSave {
                needsSave = false
                let body = snapshotBody(includeAnswer: true)
                do {
                    let settings = try await APIClient.shared.updatePrivacy(body)
                    savedAddMode = normalizedMode(settings.friendAddMode)
                    hasAnswer = settings.hasFriendAnswer ?? hasAnswer
                } catch let error as ApiError {
                    needsSave = false
                    if case .unauthorized = error { return }
                    app.showToast(error.message)
                    await reloadAfterFailure()
                    return
                } catch {
                    needsSave = false
                    app.showToast("网络异常，请稍后重试")
                    await reloadAfterFailure()
                    return
                }
            }
        }
    }

    private func reloadAfterFailure() async {
        do {
            let settings = try await APIClient.shared.fetchPrivacy()
            apply(settings)
        } catch {}
    }

    private func saveQuestion() {
        guard questionMode, !savingQuestion else { return }
        let trimmedQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuestion.isEmpty else {
            app.showToast("请填写验证问题")
            return
        }
        let trimmedAnswer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAnswer.isEmpty || hasAnswer else {
            app.showToast("请设置验证答案")
            return
        }

        savingQuestion = true
        Task {
            while saving {
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            var body = snapshotBody(includeAnswer: true)
            body["friendQuestion"] = trimmedQuestion
            do {
                let settings = try await APIClient.shared.updatePrivacy(body)
                question = (settings.friendQuestion ?? trimmedQuestion)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                savedAddMode = normalizedMode(settings.friendAddMode)
                hasAnswer = settings.hasFriendAnswer ?? hasAnswer
                answer = ""
                app.showToast("验证问题已保存")
            } catch let error as ApiError {
                if case .unauthorized = error {
                    savingQuestion = false
                    return
                }
                app.showToast(error.message)
            } catch {
                app.showToast("网络异常，请稍后重试")
            }
            savingQuestion = false
            if needsSave {
                scheduleSave()
            }
        }
    }
}
