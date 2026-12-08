import SwiftUI
import PhotosUI
import UIKit

/// 编辑资料：与 Android `EditProfileScreen` 的滚动 Column 逐段对齐。
///
/// 顺序：12 顶部留白 → ProfileHeroCard（渐变卡：76 圆头像 + 相机角标 + 昵称/徽章 + 橘子号胶囊）
/// → SectionLabel("个人资料") → 白卡（昵称 / 签名 / 地区 / 性别胶囊组）
/// → SectionLabel("账号与安全") → 白卡（邮箱 / 登录密码 / 支付密码 三行）
/// → 保存失败提示 → 22 → 「保存资料」→ 30。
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
    @State private var nicknameError: String?
    @State private var saveError: String?

    @State private var showEmailSheet = false
    @State private var showLoginPasswordSheet = false
    @State private var showPaymentPasswordSheet = false

    private let genders: [GenderOption] = [
        GenderOption(value: 0, label: "保密"),
        GenderOption(value: 1, label: "男"),
        GenderOption(value: 2, label: "女")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 12)

                heroCard

                SectionLabel("个人资料")
                profileCard

                SectionLabel("账号与安全")
                securityCard

                if let saveError {
                    Color.clear.frame(height: 12)
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 16))
                            .foregroundColor(OCTheme.danger)
                        Text(saveError)
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.danger)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity)
                    .background(OCTheme.danger.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 14)
                }

                Color.clear.frame(height: 22)
                OCPrimaryButton(title: "保存资料", loading: saving, enabled: !saving && !uploadingAvatar) {
                    save()
                }
                .padding(.horizontal, 14)
                Color.clear.frame(height: 30)
            }
        }
        .background(OCTheme.background)
        .navigationTitle("编辑资料")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: fillFromMe)
        .onChange(of: pickedItem) { _ in
            loadAvatar()
        }
        .sheet(isPresented: $showEmailSheet) {
            EmailSecuritySheet(
                currentEmail: app.me?.email ?? "",
                verified: app.me?.emailVerified == true,
                verificationEnabled: app.publicConfig?.emailVerificationEnabled == true,
                serviceAvailable: app.publicConfig?.emailVerificationAvailable ?? false
            ) { message in
                showEmailSheet = false
                app.showToast(message)
            } onCancel: {
                showEmailSheet = false
            }
        }
        .sheet(isPresented: $showLoginPasswordSheet) {
            LoginPasswordSheet {
                showLoginPasswordSheet = false
                app.showToast("密码已修改，请重新登录")
            } onCancel: {
                showLoginPasswordSheet = false
            }
        }
        .sheet(isPresented: $showPaymentPasswordSheet) {
            PaymentPasswordSheet(hasPassword: app.me?.hasPaymentPasswordSet ?? false) {
                showPaymentPasswordSheet = false
                app.showToast("支付密码已更新")
            } onCancel: {
                showPaymentPasswordSheet = false
            }
        }
    }

    // MARK: - ProfileHeroCard

    private var heroCard: some View {
        HStack(spacing: 0) {
            PhotosPicker(selection: $pickedItem, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        Circle().fill(OCTheme.meAvatarBase)
                        OCAvatar(
                            url: avatarURL,
                            size: 76,
                            corner: 38,
                            name: displayName
                        )
                    }
                    .frame(width: 76, height: 76)
                    .overlay(Circle().stroke(OCTheme.card, lineWidth: 2))

                    ZStack {
                        Circle().fill(OCTheme.gradient)
                        if uploadingAvatar {
                            ProgressView().scaleEffect(0.55).tint(.white)
                        } else {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 13))
                                .foregroundColor(.white)
                        }
                    }
                    .frame(width: 25, height: 25)
                    .overlay(Circle().stroke(OCTheme.card, lineWidth: 2))
                    .offset(x: 2, y: 2)
                }
            }
            .buttonStyle(.plain)

            Color.clear.frame(width: 14, height: 1)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text(displayName)
                        .font(OCFont.bold(19))
                        .foregroundColor(
                            OCTheme.nicknameColor(
                                vipLevel: app.me?.effectiveVipLevel ?? 0,
                                pretty: app.me?.isPretty ?? false,
                                fallback: OCTheme.text
                            )
                        )
                        .lineLimit(1)
                    if (app.me?.effectiveVipLevel ?? 0) > 0 {
                        OCVipBadge(level: app.me?.effectiveVipLevel ?? 0)
                    }
                    if app.me?.isPretty == true {
                        OCCompactPrettyBadge(number: app.me?.orangeNumber ?? "")
                    }
                    Spacer(minLength: 0)
                }

                Color.clear.frame(height: 6)
                if app.me?.isPretty != true {
                    orangeCapsule
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(
            LinearGradient(
                colors: [Color(hex: 0xFFF3E2), OCTheme.card],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color(hex: 0xFFE8CB), lineWidth: 1)
        )
        .padding(.horizontal, 14)
    }

    /// 普通橘子号用橙奶油底，会员用金底；靓号已在昵称旁展示，这里不重复。
    private var orangeCapsule: some View {
        let number = (app.me?.orangeNumber ?? "").isEmpty ? "—" : (app.me?.orangeNumber ?? "")
        let vip = (app.me?.effectiveVipLevel ?? 0) > 0
        return Text("橘子号 \(number)")
            .font(OCFont.medium(9))
            .foregroundColor(vip ? OCTheme.goldInk : OCTheme.orangeDeep)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(vip ? Color(hex: 0xFFF6DC) : OCTheme.orangeSoft)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(vip ? OCTheme.gold.opacity(0.38) : OCTheme.orange.opacity(0.28), lineWidth: 0.8)
            )
    }

    private var displayName: String {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return app.me?.displayName ?? "橘子用户"
    }

    // MARK: - 个人资料卡

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            OCInputField(placeholder: "昵称", text: $nickname, contentType: .nickname)
                .onChange(of: nickname) { value in
                    if value.count > 20 { nickname = String(value.prefix(20)) }
                    nicknameError = nil
                }
            if let nicknameError {
                Text(nicknameError)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 4)
            }

            Color.clear.frame(height: 12)
            TextField("个性签名", text: $signature, axis: .vertical)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
                .lineLimit(2...3)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 72, alignment: .topLeading)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous)
                        .stroke(OCTheme.separator, lineWidth: 1)
                )
                .onChange(of: signature) { value in
                    if value.count > 60 { signature = String(value.prefix(60)) }
                }

            Color.clear.frame(height: 12)
            OCInputField(placeholder: "地区，如：杭州", text: $region)
                .onChange(of: region) { value in
                    if value.count > 20 { region = String(value.prefix(20)) }
                }

            Color.clear.frame(height: 16)
            Text("性别")
                .font(OCFont.medium(13))
                .foregroundColor(OCTheme.text)
            Color.clear.frame(height: 9)
            HStack(spacing: 9) {
                ForEach(genders, id: \.value) { item in
                    genderChip(value: item.value, label: item.label)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
    }

    private func genderChip(value: Int, label: String) -> some View {
        let selected = gender == value
        return Button {
            gender = value
        } label: {
            Text(label)
                .font(selected ? OCFont.medium(13) : OCFont.regular(13))
                .foregroundColor(selected ? OCTheme.orange : OCTheme.secondaryText)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(selected ? OCTheme.orangeSoft : OCTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .stroke(selected ? OCTheme.orange.opacity(0.35) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 账号与安全卡

    private var securityCard: some View {
        VStack(spacing: 0) {
            SecurityRow(
                icon: "envelope.fill",
                title: (app.me?.email ?? "").isEmpty ? "绑定邮箱" : "更换邮箱",
                subtitle: (app.me?.email ?? "").isEmpty ? "绑定后可用于找回账号" : (app.me?.email ?? ""),
                statusText: emailStatusText,
                statusColor: emailStatusColor
            ) {
                showEmailSheet = true
            }
            SecurityDivider()
            SecurityRow(
                icon: "lock.fill",
                title: "修改登录密码",
                subtitle: "建议定期更换，保护账号安全",
                statusText: "已设置",
                statusColor: OCTheme.secondaryText
            ) {
                showLoginPasswordSheet = true
            }
            SecurityDivider()
            SecurityRow(
                icon: "creditcard.fill",
                title: (app.me?.hasPaymentPasswordSet ?? false) ? "修改支付密码" : "设置支付密码",
                subtitle: "6 位数字，用于购买靓号等确认",
                statusText: (app.me?.hasPaymentPasswordSet ?? false) ? "已设置" : "未设置",
                statusColor: (app.me?.hasPaymentPasswordSet ?? false) ? OCTheme.green : OCTheme.orange
            ) {
                showPaymentPasswordSheet = true
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
    }

    private var emailStatusText: String? {
        let email = (app.me?.email ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if email.isEmpty { return nil }
        return app.me?.emailVerified == true ? "已验证" : "未验证"
    }

    private var emailStatusColor: Color {
        app.me?.emailVerified == true ? OCTheme.green : OCTheme.orange
    }

    // MARK: - 数据

    private func fillFromMe() {
        guard !loaded else { return }
        loaded = true
        guard let me = app.me else { return }
        nickname = me.nickname
        signature = me.signature ?? ""
        region = me.region ?? ""
        gender = [0, 1, 2].contains(me.gender ?? 0) ? (me.gender ?? 0) : 0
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
                    avatarURL = try await APIClient.shared.uploadImage(normalized)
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
        if name.isEmpty {
            nicknameError = "请输入昵称"
            return
        }
        if name.count > 20 {
            nicknameError = "昵称最多 20 个字符"
            return
        }
        guard !saving, !uploadingAvatar else { return }
        saving = true
        nicknameError = nil
        saveError = nil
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
                app.showToast("资料已保存")
                saving = false
                dismiss()
            } catch {
                saveError = OCPageError.text(of: error)
                saving = false
            }
        }
    }
}

// MARK: - SectionLabel / SecurityRow / 分割线

/// 性别选项（避免元组数组在 ForEach 里的 id 推导问题）。
private struct GenderOption: Identifiable {
    let value: Int
    let label: String

    var id: Int { value }
}

/// SectionLabel：12sp 副文字色，left 4 / top 16 / bottom 8（对齐 Android components `SectionLabel`）。
struct SectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(OCFont.regular(12))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 18)
            .padding(.top, 16)
            .padding(.bottom, 8)
    }
}

/// SecurityRow：34（圆角 10）橙底图标 + 10 + 14 Medium 标题 / 11 副标题 + 状态 11 + 4 + 17 箭头。
private struct SecurityRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let statusText: String?
    let statusColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: icon)
                        .font(.system(size: 18))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 34, height: 34)

                Color.clear.frame(width: 10, height: 1)

                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(OCFont.medium(14))
                        .foregroundColor(OCTheme.text)
                    if !subtitle.isEmpty {
                        Color.clear.frame(height: 2)
                        Text(subtitle)
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let statusText {
                    Text(statusText)
                        .font(OCFont.medium(11))
                        .foregroundColor(statusColor)
                    Color.clear.frame(width: 4, height: 1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                    .frame(width: 17)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// SecurityDivider：左边距 59、0.5 高。
private struct SecurityDivider: View {
    var body: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.leading, 59)
    }
}

// MARK: - 邮箱 / 登录密码 / 支付密码 弹层

/// 绑定或更换邮箱：对齐 Android `EmailSecurityDialog`。
private struct EmailSecuritySheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let currentEmail: String
    let verified: Bool
    let verificationEnabled: Bool
    let serviceAvailable: Bool
    let onSaved: (String) -> Void
    let onCancel: () -> Void

    @State private var email = ""
    @State private var code = ""
    @State private var emailError: String?
    @State private var codeError: String?
    @State private var apiError: String?
    @State private var saving = false
    @State private var sending = false
    @State private var countdown = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(currentEmail.isEmpty ? "绑定邮箱" : "更换邮箱")
                        .font(OCFont.semibold(17))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    Button("取消", action: onCancel)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.secondaryText)
                        .disabled(saving)
                }

                if !currentEmail.isEmpty {
                    Color.clear.frame(height: 10)
                    Text("当前邮箱：\(currentEmail)\(verified ? "（已验证）" : "（未验证）")")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                }

                Color.clear.frame(height: 12)
                OCInputField(placeholder: "邮箱地址", text: $email, keyboard: .emailAddress, contentType: .emailAddress)
                    .onChange(of: email) { value in
                        if value.count > 120 { email = String(value.prefix(120)) }
                        emailError = nil
                        apiError = nil
                    }
                if let emailError {
                    Text(emailError)
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.danger)
                        .padding(.top, 4)
                }

                if verificationEnabled {
                    Color.clear.frame(height: 10)
                    HStack(spacing: 8) {
                        OCInputField(placeholder: "6 位邮箱验证码", text: $code, keyboard: .numberPad)
                            .onChange(of: code) { value in
                                let digits = String(value.filter { $0.isNumber }.prefix(6))
                                if digits != value { code = digits }
                                codeError = nil
                                apiError = nil
                            }
                        Button {
                            sendCode()
                        } label: {
                            Text(sending ? "发送中…" : (countdown > 0 ? "\(countdown)s" : "获取验证码"))
                                .font(OCFont.regular(12))
                                .foregroundColor(canSend ? OCTheme.orange : OCTheme.secondaryText)
                                .frame(width: 96)
                                .frame(height: 48)
                                .background(OCTheme.orangeSoft)
                                .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                    }
                    if let codeError {
                        Text(codeError)
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.danger)
                            .padding(.top, 4)
                    }
                    Color.clear.frame(height: 4)
                    Text(serviceAvailable ? "验证码 10 分钟内有效" : "邮件服务暂不可用，请稍后再试")
                        .font(OCFont.regular(10))
                        .foregroundColor(serviceAvailable ? OCTheme.secondaryText : OCTheme.danger)
                } else {
                    Color.clear.frame(height: 6)
                    Text("当前未开启邮箱验证，保存后立即生效")
                        .font(OCFont.regular(10))
                        .foregroundColor(OCTheme.secondaryText)
                }

                if let apiError {
                    Text(apiError)
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.danger)
                        .padding(.top, 6)
                }

                Color.clear.frame(height: 14)
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    Button("取消", action: onCancel)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.secondaryText)
                        .disabled(saving)
                    Button {
                        submit()
                    } label: {
                        Text(saving ? "保存中…" : "保存")
                            .font(OCFont.semibold(14))
                            .foregroundColor(saving ? OCTheme.secondaryText : OCTheme.orange)
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                }
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.large])
        .onAppear { email = currentEmail }
        .task(id: countdown) {
            guard countdown > 0 else { return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if countdown > 0 { countdown -= 1 }
        }
    }

    private var canSend: Bool {
        verificationEnabled && serviceAvailable && !sending && countdown == 0
    }

    private func sendCode() {
        let target = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if Validators.email(target) != nil {
            emailError = "请输入正确的邮箱地址"
            return
        }
        emailError = nil
        sending = true
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post("/auth/email-code", body: ["email": target])
                countdown = 60
                app.showToast("验证码已发送，请查收邮箱")
            } catch {
                apiError = OCPageError.text(of: error)
            }
            sending = false
        }
    }

    private func submit() {
        guard !saving else { return }
        let target = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if Validators.email(target) != nil {
            emailError = "请输入正确的邮箱地址"
            return
        }
        if verificationEnabled, Validators.emailCode(code) != nil {
            codeError = "验证码为 6 位数字"
            return
        }
        saving = true
        apiError = nil
        Task {
            do {
                var body: APIClient.JSONBody = ["email": target]
                if verificationEnabled { body["code"] = code }
                let payload: UserPayload = try await APIClient.shared.post("/me/email", body: body)
                app.applyUser(payload.user)
                saving = false
                onSaved(currentEmail.isEmpty ? "邮箱绑定成功" : "邮箱更换成功")
            } catch {
                apiError = OCPageError.text(of: error)
                saving = false
            }
        }
    }
}

/// 修改登录密码：对齐 Android `LoginPasswordDialog`（改密后服务端作废全部 token）。
private struct LoginPasswordSheet: View {
    @EnvironmentObject private var app: AppState

    let onSaved: () -> Void
    let onCancel: () -> Void

    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var oldError: String?
    @State private var newError: String?
    @State private var confirmError: String?
    @State private var apiError: String?
    @State private var saving = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("修改登录密码")
                        .font(OCFont.semibold(17))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    Button("取消") {
                        if !saving { onCancel() }
                    }
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .disabled(saving)
                }

                Color.clear.frame(height: 6)
                Text("修改后其它设备将退出登录，请使用新密码重新登录。")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                Color.clear.frame(height: 12)

                OCInputField(placeholder: "当前登录密码", text: $oldPassword, secure: true)
                    .onChange(of: oldPassword) { value in
                        if value.count > 32 { oldPassword = String(value.prefix(32)) }
                        oldError = nil
                        apiError = nil
                    }
                if let oldError {
                    Text(oldError).font(OCFont.regular(11)).foregroundColor(OCTheme.danger).padding(.top, 4)
                }

                Color.clear.frame(height: 10)
                OCInputField(placeholder: "新密码（至少 6 位）", text: $newPassword, secure: true)
                    .onChange(of: newPassword) { value in
                        if value.count > 32 { newPassword = String(value.prefix(32)) }
                        newError = nil
                        apiError = nil
                    }
                if let newError {
                    Text(newError).font(OCFont.regular(11)).foregroundColor(OCTheme.danger).padding(.top, 4)
                }

                Color.clear.frame(height: 10)
                OCInputField(placeholder: "确认新密码", text: $confirm, secure: true)
                    .onChange(of: confirm) { value in
                        if value.count > 32 { confirm = String(value.prefix(32)) }
                        confirmError = nil
                        apiError = nil
                    }
                if let confirmError {
                    Text(confirmError).font(OCFont.regular(11)).foregroundColor(OCTheme.danger).padding(.top, 4)
                }

                if let apiError {
                    Text(apiError).font(OCFont.regular(11)).foregroundColor(OCTheme.danger).padding(.top, 6)
                }

                Color.clear.frame(height: 14)
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    Button("取消") {
                        if !saving { onCancel() }
                    }
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .disabled(saving)
                    Button {
                        submit()
                    } label: {
                        Text(saving ? "保存中…" : "确认修改")
                            .font(OCFont.semibold(14))
                            .foregroundColor(saving ? OCTheme.secondaryText : OCTheme.orange)
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                }
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.large])
    }

    private func submit() {
        guard !saving else { return }
        oldError = oldPassword.isEmpty ? "请输入当前登录密码" : nil
        if newPassword.count < 6 {
            newError = "新密码至少 6 位"
        } else if newPassword.count > 32 {
            newError = "新密码最多 32 位"
        } else if newPassword == oldPassword {
            newError = "新密码不能与当前密码相同"
        } else {
            newError = nil
        }
        confirmError = confirm == newPassword ? nil : "两次输入的新密码不一致"
        guard oldError == nil, newError == nil, confirmError == nil else { return }
        saving = true
        apiError = nil
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post(
                    "/me/password",
                    body: ["oldPassword": oldPassword, "newPassword": newPassword]
                )
                saving = false
                onSaved()
            } catch {
                apiError = OCPageError.text(of: error)
                saving = false
            }
        }
    }
}

/// 设置 / 修改支付密码：对齐 Android `PaymentPasswordDialog`。
private struct PaymentPasswordSheet: View {
    @EnvironmentObject private var app: AppState

    let hasPassword: Bool
    let onSaved: () -> Void
    let onCancel: () -> Void

    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var oldError: String?
    @State private var newError: String?
    @State private var confirmError: String?
    @State private var apiError: String?
    @State private var saving = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(hasPassword ? "修改支付密码" : "设置支付密码")
                        .font(OCFont.semibold(17))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    Button("取消") {
                        if !saving { onCancel() }
                    }
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .disabled(saving)
                }

                Color.clear.frame(height: 6)
                Text(hasPassword ? "支付密码为 6 位数字，修改时需验证旧密码。" : "设置 6 位数字支付密码，购买靓号时用于确认。")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                Color.clear.frame(height: 12)

                if hasPassword {
                    OCInputField(placeholder: "当前支付密码（6 位数字）", text: $oldPassword, secure: true, keyboard: .numberPad)
                        .onChange(of: oldPassword) { value in
                            let digits = String(value.filter { $0.isNumber }.prefix(6))
                            if digits != value { oldPassword = digits }
                            oldError = nil
                            apiError = nil
                        }
                    if let oldError {
                        Text(oldError).font(OCFont.regular(11)).foregroundColor(OCTheme.danger).padding(.top, 4)
                    }
                    Color.clear.frame(height: 10)
                }

                OCInputField(placeholder: "新支付密码（6 位数字）", text: $newPassword, secure: true, keyboard: .numberPad)
                    .onChange(of: newPassword) { value in
                        let digits = String(value.filter { $0.isNumber }.prefix(6))
                        if digits != value { newPassword = digits }
                        newError = nil
                        apiError = nil
                    }
                if let newError {
                    Text(newError).font(OCFont.regular(11)).foregroundColor(OCTheme.danger).padding(.top, 4)
                }

                Color.clear.frame(height: 10)
                OCInputField(placeholder: "确认支付密码", text: $confirm, secure: true, keyboard: .numberPad)
                    .onChange(of: confirm) { value in
                        let digits = String(value.filter { $0.isNumber }.prefix(6))
                        if digits != value { confirm = digits }
                        confirmError = nil
                        apiError = nil
                    }
                if let confirmError {
                    Text(confirmError).font(OCFont.regular(11)).foregroundColor(OCTheme.danger).padding(.top, 4)
                }

                Color.clear.frame(height: 6)
                Text("请妥善保管，不要使用生日等易猜数字。")
                    .font(OCFont.regular(10))
                    .foregroundColor(OCTheme.secondaryText)

                if let apiError {
                    Text(apiError).font(OCFont.regular(11)).foregroundColor(OCTheme.danger).padding(.top, 6)
                }

                Color.clear.frame(height: 14)
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    Button("取消") {
                        if !saving { onCancel() }
                    }
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .disabled(saving)
                    Button {
                        submit()
                    } label: {
                        Text(saving ? "保存中…" : (hasPassword ? "确认修改" : "确认设置"))
                            .font(OCFont.semibold(14))
                            .foregroundColor(saving ? OCTheme.secondaryText : OCTheme.orange)
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                }
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.large])
    }

    private func submit() {
        guard !saving else { return }
        if hasPassword {
            if oldPassword.isEmpty {
                oldError = "请输入当前支付密码"
            } else if Validators.paymentPassword(oldPassword) != nil {
                oldError = "支付密码为 6 位数字"
            } else {
                oldError = nil
            }
        } else {
            oldError = nil
        }
        if Validators.paymentPassword(newPassword) != nil {
            newError = "新支付密码需为 6 位数字"
        } else if hasPassword && newPassword == oldPassword {
            newError = "新支付密码不能与旧密码相同"
        } else {
            newError = nil
        }
        confirmError = confirm == newPassword ? nil : "两次输入的支付密码不一致"
        guard oldError == nil, newError == nil, confirmError == nil else { return }
        saving = true
        apiError = nil
        Task {
            do {
                var body: APIClient.JSONBody = ["newPassword": newPassword]
                if hasPassword { body["oldPassword"] = oldPassword }
                let response: PaymentPasswordResponse = try await APIClient.shared.post(
                    "/me/payment-password",
                    body: body
                )
                if let user = app.me {
                    var updated = user
                    updated.hasPaymentPassword = response.hasPaymentPassword ?? true
                    app.applyUser(updated)
                }
                saving = false
                onSaved()
            } catch {
                apiError = OCPageError.text(of: error)
                saving = false
            }
        }
    }
}