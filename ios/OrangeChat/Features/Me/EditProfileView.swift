import SwiftUI
import Foundation
import PhotosUI
import UIKit

enum EditAccountSheet: String, Identifiable {
    case email
    case loginPassword
    case paymentPassword

    var id: String { rawValue }
}

@MainActor
struct EditProfileView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    private let initialSheet: EditAccountSheet?

    @State private var nickname = ""
    @State private var signature = ""
    @State private var gender = 0
    @State private var region = ""
    @State private var avatarURL = ""
    @State private var localAvatar: UIImage?
    @State private var uploadingAvatar = false
    @State private var saving = false
    @State private var loaded = false

    @State private var showAvatarOptions = false
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var avatarItem: PhotosPickerItem?

    @State private var activeSheet: EditAccountSheet?
    @State private var openedInitialSheet = false

    @State private var emailInput = ""
    @State private var emailCode = ""
    @State private var emailError: String?
    @State private var emailCodeError: String?
    @State private var emailInfo: String?
    @State private var sendingEmailCode = false
    @State private var emailCountdown = 0
    @State private var emailCountdownTask: Task<Void, Never>?
    @State private var savingEmail = false

    @State private var oldLoginPassword = ""
    @State private var newLoginPassword = ""
    @State private var confirmLoginPassword = ""
    @State private var oldLoginError: String?
    @State private var newLoginError: String?
    @State private var confirmLoginError: String?
    @State private var savingLoginPassword = false

    @State private var oldPaymentPassword = ""
    @State private var newPaymentPassword = ""
    @State private var confirmPaymentPassword = ""
    @State private var oldPaymentError: String?
    @State private var newPaymentError: String?
    @State private var confirmPaymentError: String?
    @State private var savingPaymentPassword = false

    private var emailEnabled: Bool {
        app.publicConfig?.emailEnabled ?? false
    }

    private var emailAvailable: Bool {
        app.publicConfig?.emailAvailable ?? false
    }

    private var currentEmail: String {
        (app.me?.email ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var emailVerified: Bool {
        app.me?.emailVerified ?? false
    }

    private var hasPaymentPassword: Bool {
        app.me?.hasPaymentPasswordSet ?? false
    }

    private var emailSummary: String {
        if currentEmail.isEmpty { return "未绑定" }
        return emailVerified ? "\(currentEmail) · 已验证" : "\(currentEmail) · 未验证"
    }

    private var emailVerifiedText: String {
        emailVerified ? "（已验证）" : "（未验证）"
    }

    private var avatarName: String {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? (app.me?.displayName ?? "橘子用户") : value
    }

    private var orangeNumberText: String {
        let value = (app.me?.orangeNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "—" : value
    }

    private var headerVipLevel: Int {
        app.me?.effectiveVipLevel ?? 0
    }

    private var headerIsPretty: Bool {
        app.me?.isPretty ?? false
    }

    init(initialAccountSheet: EditAccountSheet? = nil) {
        initialSheet = initialAccountSheet
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                profileHeaderCard

                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader("个人资料", subtitle: "展示在个人主页与聊天中")
                    basicInfoCard
                }

                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader("账号与安全", subtitle: "邮箱、登录密码与支付密码")
                    securityCard
                }
            }
            .padding(16)
            .padding(.bottom, 100)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("编辑资料")
        .ocHidesTabBar()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)
                OCPrimaryButton(
                    title: "保存",
                    loading: saving,
                    enabled: !saving && !uploadingAvatar
                ) {
                    save()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(OCTheme.card)
        }
        .onAppear {
            guard !loaded, let user = app.me else { return }
            nickname = user.nickname
            signature = user.signature ?? ""
            gender = user.gender ?? 0
            region = user.region ?? ""
            avatarURL = user.avatar ?? ""
            loaded = true
        }
        .task {
            await app.loadPublicConfig()
            await openInitialSheetIfNeeded()
        }
        .confirmationDialog("更换头像", isPresented: $showAvatarOptions, titleVisibility: .visible) {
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
        .sheet(item: $activeSheet) { sheet in
            accountSheet(sheet)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: - 头部

    private var profileHeaderCard: some View {
        VStack(spacing: 10) {
            Button {
                showAvatarOptions = true
            } label: {
                ZStack {
                    if let localAvatar {
                        Image(uiImage: localAvatar)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 92, height: 92)
                            .clipShape(Circle())
                    } else {
                        OCAvatar(
                            url: avatarURL,
                            size: 92,
                            name: avatarName,
                            vipLevel: app.me?.effectiveVipLevel ?? 0,
                            pretty: app.me?.isPretty ?? false
                        )
                    }
                    if uploadingAvatar {
                        Circle()
                            .fill(Color.black.opacity(0.32))
                            .frame(width: 92, height: 92)
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                        .background(OCTheme.primary)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.white, lineWidth: 2))
                        .offset(x: 2, y: 2)
                }
            }
            .buttonStyle(.plain)

            HStack(spacing: 5) {
                Text(avatarName)
                    .font(.system(size: 18, weight: .semibold))
                    .ocNameStyle(vipLevel: headerVipLevel, pretty: headerIsPretty)
                    .lineLimit(1)
                if headerVipLevel > 0 {
                    OCVipBadge(level: headerVipLevel, height: 15)
                }
                if headerIsPretty {
                    OCPrettyBadge(text: orangeNumberText == "—" ? "" : orangeNumberText, height: 15)
                }
            }

            Button {
                copyOrangeNumber()
            } label: {
                HStack(spacing: 4) {
                    Text("橘子号 \(orangeNumberText)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(Capsule().fill(OCTheme.fieldBackground))
                .overlay(Capsule().stroke(OCTheme.separator, lineWidth: 0.8))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(orangeNumberText == "—")
            .accessibilityLabel("复制橘子号")

            Text("点击头像更换")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(
            LinearGradient(
                colors: [OCTheme.dynamic(light: 0xFFFFFF, dark: 0x1C1C21), OCTheme.cream],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OCTheme.dynamic(light: 0xFFFFFF, dark: 0x2C2C33).opacity(0.9), lineWidth: 1)
        )
    }

    private func sectionHeader(_ title: String, subtitle: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(OCTheme.text)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    // MARK: - 个人资料

    private var basicInfoCard: some View {
        OCSectionCard {
            fieldRow(title: "昵称") {
                TextField("请输入昵称", text: $nickname)
                    .font(.system(size: 15))
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .onChange(of: nickname) { value in
                        if value.count > 20 {
                            nickname = String(value.prefix(20))
                        }
                    }
            }
            OCRowDivider(leading: 16)

            fieldRow(title: "签名") {
                TextField("个性签名", text: $signature, axis: .vertical)
                    .font(.system(size: 15))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1...3)
                    .onChange(of: signature) { value in
                        if value.count > 60 {
                            signature = String(value.prefix(60))
                        }
                    }
            }
            OCRowDivider(leading: 16)

            fieldRow(title: "性别") {
                Picker("", selection: $gender) {
                    Text("保密").tag(0)
                    Text("男").tag(1)
                    Text("女").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 190)
            }
            OCRowDivider(leading: 16)

            fieldRow(title: "地区") {
                TextField("地区，如：杭州", text: $region)
                    .font(.system(size: 15))
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .onChange(of: region) { value in
                        if value.count > 20 {
                            region = String(value.prefix(20))
                        }
                    }
            }
        }
    }

    private func fieldRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
                .frame(width: 52, alignment: .leading)
            content()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    // MARK: - 账号与安全

    private var securityCard: some View {
        OCSectionCard {
            Button {
                prepareEmailSheet()
            } label: {
                securityRow(
                    icon: "envelope.fill",
                    color: Color(hex: 0x4C9AFF),
                    title: currentEmail.isEmpty ? "绑定邮箱" : "更换邮箱",
                    subtitle: emailSummary,
                    trailing: currentEmail.isEmpty ? "绑定" : "更换"
                )
            }
            .buttonStyle(.plain)

            OCRowDivider(leading: 60)

            Button {
                prepareLoginPasswordSheet()
            } label: {
                securityRow(
                    icon: "lock.shield.fill",
                    color: Color(hex: 0x6E5BFF),
                    title: "修改登录密码",
                    subtitle: "建议定期更换，保护账号安全",
                    trailing: "修改"
                )
            }
            .buttonStyle(.plain)

            OCRowDivider(leading: 60)

            Button {
                preparePaymentPasswordSheet()
            } label: {
                securityRow(
                    icon: "creditcard.fill",
                    color: OCTheme.goldDeep,
                    title: hasPaymentPassword ? "修改支付密码" : "设置支付密码",
                    subtitle: "6 位数字，用于购买靓号等支付确认",
                    trailing: hasPaymentPassword ? "修改" : "设置"
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func securityRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String,
        trailing: String
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color.opacity(0.13))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(color)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.text)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Text(trailing)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.primaryDark)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(OCTheme.primary.opacity(0.1))
                .clipShape(Capsule())

            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 14)
        .frame(height: 66)
        .contentShape(Rectangle())
    }

    // MARK: - 账号弹层

    @ViewBuilder
    private func accountSheet(_ sheet: EditAccountSheet) -> some View {
        switch sheet {
        case .email:
            emailSheet
        case .loginPassword:
            loginPasswordSheet
        case .paymentPassword:
            paymentPasswordSheet
        }
    }

    private var emailSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    infoBanner(
                        icon: emailEnabled ? "checkmark.shield.fill" : "info.circle.fill",
                        text: emailEnabled
                            ? (emailAvailable ? "邮箱验证已开启，保存前需要输入 6 位验证码。" : "邮箱服务暂不可用，请稍后再试。")
                            : "邮箱验证已关闭，填写邮箱后可直接保存。"
                    )

                    if !currentEmail.isEmpty {
                        Text("当前邮箱：\(currentEmail)\(emailVerifiedText)")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }

                    fieldBlock(title: "邮箱地址", error: emailError) {
                        OCInputField(
                            placeholder: "请输入邮箱",
                            text: $emailInput,
                            keyboard: .emailAddress,
                            contentType: .emailAddress,
                            submitLabel: emailEnabled ? .next : .done
                        )
                    }

                    if emailEnabled {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 8) {
                                OCInputField(
                                    placeholder: "6 位验证码",
                                    text: $emailCode,
                                    keyboard: .numberPad,
                                    contentType: .oneTimeCode,
                                    submitLabel: .done
                                )
                                .onChange(of: emailCode) { value in
                                    emailCode = digits(value, limit: 6)
                                }

                                Button {
                                    sendEmailCode()
                                } label: {
                                    Text(sendCodeTitle)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(sendingEmailCode || emailCountdown > 0 ? OCTheme.secondaryText : .white)
                                        .frame(width: 102, height: 48)
                                        .background(
                                            sendingEmailCode || emailCountdown > 0
                                                ? AnyShapeStyle(OCTheme.fieldBackground)
                                                : AnyShapeStyle(OCTheme.gradient)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(sendingEmailCode || emailCountdown > 0 || !emailAvailable)
                            }
                            if let emailCodeError {
                                OCFieldError(text: emailCodeError)
                            }
                            if let emailInfo {
                                Text(emailInfo)
                                    .font(.system(size: 12))
                                    .foregroundColor(OCTheme.online)
                            }
                        }
                    }

                    Text("绑定后可使用邮箱登录，并在忘记密码时找回账号。")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .padding(16)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle(currentEmail.isEmpty ? "绑定邮箱" : "更换邮箱")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        closeAccountSheet()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(savingEmail ? "保存中…" : "保存") {
                        saveEmail()
                    }
                    .fontWeight(.semibold)
                    .disabled(savingEmail)
                }
            }
            .onDisappear {
                emailCountdownTask?.cancel()
                emailCountdownTask = nil
                emailCountdown = 0
            }
        }
    }

    private var loginPasswordSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    infoBanner(icon: "lock.shield.fill", text: "新密码需为 6-32 位，修改后请使用新密码登录。")

                    fieldBlock(title: "原密码", error: oldLoginError) {
                        OCInputField(
                            placeholder: "请输入当前登录密码",
                            text: $oldLoginPassword,
                            secure: true,
                            contentType: .password,
                            submitLabel: .next
                        )
                    }

                    fieldBlock(title: "新密码", error: newLoginError) {
                        OCInputField(
                            placeholder: "请输入 6-32 位新密码",
                            text: $newLoginPassword,
                            secure: true,
                            contentType: .newPassword,
                            submitLabel: .next
                        )
                    }

                    fieldBlock(title: "确认新密码", error: confirmLoginError) {
                        OCInputField(
                            placeholder: "请再次输入新密码",
                            text: $confirmLoginPassword,
                            secure: true,
                            contentType: .newPassword,
                            submitLabel: .done
                        )
                    }
                }
                .padding(16)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("修改登录密码")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        closeAccountSheet()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(savingLoginPassword ? "保存中…" : "保存") {
                        saveLoginPassword()
                    }
                    .fontWeight(.semibold)
                    .disabled(savingLoginPassword)
                }
            }
        }
    }

    private var paymentPasswordSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    infoBanner(
                        icon: "creditcard.fill",
                        text: hasPaymentPassword
                            ? "支付密码为 6 位数字，修改时需要验证当前支付密码。"
                            : "设置 6 位数字支付密码，用于购买靓号等支付确认。"
                    )

                    if hasPaymentPassword {
                        fieldBlock(title: "原支付密码", error: oldPaymentError) {
                            OCInputField(
                                placeholder: "请输入当前支付密码",
                                text: $oldPaymentPassword,
                                secure: true,
                                keyboard: .numberPad,
                                contentType: .password,
                                submitLabel: .next
                            )
                            .onChange(of: oldPaymentPassword) { value in
                                oldPaymentPassword = digits(value, limit: 6)
                            }
                        }
                    }

                    fieldBlock(title: "新支付密码", error: newPaymentError) {
                        OCInputField(
                            placeholder: "请输入 6 位数字",
                            text: $newPaymentPassword,
                            secure: true,
                            keyboard: .numberPad,
                            contentType: .newPassword,
                            submitLabel: .next
                        )
                        .onChange(of: newPaymentPassword) { value in
                            newPaymentPassword = digits(value, limit: 6)
                        }
                    }

                    fieldBlock(title: "确认支付密码", error: confirmPaymentError) {
                        OCInputField(
                            placeholder: "请再次输入 6 位数字",
                            text: $confirmPaymentPassword,
                            secure: true,
                            keyboard: .numberPad,
                            contentType: .newPassword,
                            submitLabel: .done
                        )
                        .onChange(of: confirmPaymentPassword) { value in
                            confirmPaymentPassword = digits(value, limit: 6)
                        }
                    }
                }
                .padding(16)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle(hasPaymentPassword ? "修改支付密码" : "设置支付密码")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        closeAccountSheet()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(savingPaymentPassword ? "保存中…" : "保存") {
                        savePaymentPassword()
                    }
                    .fontWeight(.semibold)
                    .disabled(savingPaymentPassword)
                }
            }
        }
    }

    private func infoBanner(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(OCTheme.primaryDark)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.toastText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(OCTheme.toastFill)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OCTheme.toastBorder, lineWidth: 1)
        )
    }

    private func fieldBlock<Content: View>(title: String, error: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            content()
            if let error {
                OCFieldError(text: error)
            }
        }
    }

    private var sendCodeTitle: String {
        if sendingEmailCode { return "发送中…" }
        if emailCountdown > 0 { return "\(emailCountdown)s 后重发" }
        return "获取验证码"
    }

    // MARK: - 弹层准备

    private func prepareEmailSheet() {
        emailInput = currentEmail
        emailCode = ""
        emailError = nil
        emailCodeError = nil
        emailInfo = nil
        sendingEmailCode = false
        emailCountdown = 0
        emailCountdownTask?.cancel()
        emailCountdownTask = nil
        savingEmail = false
        activeSheet = .email
    }

    private func prepareLoginPasswordSheet() {
        oldLoginPassword = ""
        newLoginPassword = ""
        confirmLoginPassword = ""
        oldLoginError = nil
        newLoginError = nil
        confirmLoginError = nil
        savingLoginPassword = false
        activeSheet = .loginPassword
    }

    private func preparePaymentPasswordSheet() {
        oldPaymentPassword = ""
        newPaymentPassword = ""
        confirmPaymentPassword = ""
        oldPaymentError = nil
        newPaymentError = nil
        confirmPaymentError = nil
        savingPaymentPassword = false
        activeSheet = .paymentPassword
    }

    /// 从钱包/商城直达时，等页面入场动画结束后再拉起对应弹层。
    private func openInitialSheetIfNeeded() async {
        guard let initialSheet, !openedInitialSheet else { return }
        openedInitialSheet = true
        try? await Task.sleep(nanoseconds: 350_000_000)
        switch initialSheet {
        case .email:
            prepareEmailSheet()
        case .loginPassword:
            prepareLoginPasswordSheet()
        case .paymentPassword:
            preparePaymentPasswordSheet()
        }
    }

    private func closeAccountSheet() {
        emailCountdownTask?.cancel()
        emailCountdownTask = nil
        emailCountdown = 0
        activeSheet = nil
    }

    // MARK: - 保存

    private func copyOrangeNumber() {
        let value = (app.me?.orangeNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        UIPasteboard.general.string = value
        app.showToast("橘子号已复制")
    }

    private func save() {
        guard !saving, !uploadingAvatar else { return }
        if let error = InputCheck.nickname(nickname) {
            app.showToast(error)
            return
        }
        saving = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        var body: [String: Any] = [
            "nickname": nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            "signature": signature.trimmingCharacters(in: .whitespacesAndNewlines),
            "gender": gender,
            "region": region.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if !avatarURL.isEmpty {
            body["avatar"] = avatarURL
        }
        Task {
            do {
                let payload: UserPayload = try await APIClient.shared.patch("/me", body: body)
                app.applyUser(payload.user)
                app.showToast("资料已保存")
                dismiss()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "保存失败")
            }
            saving = false
        }
    }

    private func saveEmail() {
        guard !savingEmail else { return }
        let previousEmail = currentEmail
        let email = emailInput.trimmingCharacters(in: .whitespacesAndNewlines)
        emailError = InputCheck.email(email)
        emailCodeError = emailEnabled ? InputCheck.emailCode(emailCode) : nil
        guard emailError == nil, emailCodeError == nil else { return }

        savingEmail = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            do {
                _ = try await app.changeEmail(
                    email: email,
                    code: emailEnabled ? emailCode.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                )
                if previousEmail.isEmpty {
                    app.showToast("邮箱绑定成功")
                } else if previousEmail == email {
                    app.showToast("邮箱信息已更新")
                } else {
                    app.showToast("邮箱更换成功")
                }
                closeAccountSheet()
            } catch let error as ApiError {
                switch error.code {
                case "EMAIL_TAKEN":
                    emailError = "该邮箱已被其他账号绑定"
                case "INVALID_EMAIL_CODE", "EMAIL_CODE_INVALID":
                    emailCodeError = "验证码错误或已过期"
                case "EMAIL_VERIFICATION_DISABLED":
                    emailInfo = "邮箱验证已关闭，可直接保存"
                case "EMAIL_SERVICE_UNAVAILABLE":
                    emailError = "邮箱服务暂不可用，请稍后再试"
                case "INVALID_INPUT":
                    emailError = error.message
                default:
                    app.showToast(error.message)
                }
            } catch {
                app.showToast("网络异常，请稍后重试")
            }
            savingEmail = false
        }
    }

    private func saveLoginPassword() {
        guard !savingLoginPassword else { return }
        oldLoginError = oldLoginPassword.isEmpty ? "请输入原密码" : nil
        newLoginError = InputCheck.password(newLoginPassword)
        if newLoginError == nil, newLoginPassword == oldLoginPassword {
            newLoginError = "新密码不能与当前密码相同"
        }
        if confirmLoginPassword != newLoginPassword {
            confirmLoginError = "两次输入的新密码不一致"
        } else if confirmLoginPassword.isEmpty {
            confirmLoginError = "请再次输入新密码"
        } else {
            confirmLoginError = nil
        }
        guard oldLoginError == nil, newLoginError == nil, confirmLoginError == nil else { return }

        savingLoginPassword = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            do {
                try await app.changeLoginPassword(
                    oldPassword: oldLoginPassword,
                    newPassword: newLoginPassword
                )
                app.showToast("登录密码已修改")
                closeAccountSheet()
            } catch let error as ApiError {
                if error.code == "INVALID_CREDENTIALS" {
                    oldLoginError = "原密码错误"
                } else {
                    app.showToast(error.message)
                }
            } catch {
                app.showToast("网络异常，请稍后重试")
            }
            savingLoginPassword = false
        }
    }

    private func savePaymentPassword() {
        guard !savingPaymentPassword else { return }
        let isChanging = hasPaymentPassword
        oldPaymentError = nil
        if isChanging {
            oldPaymentError = InputCheck.paymentPassword(oldPaymentPassword)
        }
        newPaymentError = InputCheck.paymentPassword(newPaymentPassword)
        if isChanging, newPaymentError == nil, newPaymentPassword == oldPaymentPassword {
            newPaymentError = "新支付密码不能与旧密码相同"
        }
        if confirmPaymentPassword != newPaymentPassword {
            confirmPaymentError = "两次输入的支付密码不一致"
        } else if confirmPaymentPassword.isEmpty {
            confirmPaymentError = "请再次输入支付密码"
        } else {
            confirmPaymentError = nil
        }
        guard oldPaymentError == nil, newPaymentError == nil, confirmPaymentError == nil else { return }

        savingPaymentPassword = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            do {
                _ = try await app.changePaymentPassword(
                    oldPassword: isChanging ? oldPaymentPassword : nil,
                    newPassword: newPaymentPassword
                )
                app.showToast(isChanging ? "支付密码已修改" : "支付密码已设置")
                closeAccountSheet()
            } catch let error as ApiError {
                if error.code == "INVALID_CREDENTIALS" || error.code == "INVALID_PAYMENT_PASSWORD" {
                    oldPaymentError = "原支付密码错误"
                } else {
                    app.showToast(error.message)
                }
            } catch {
                app.showToast("网络异常，请稍后重试")
            }
            savingPaymentPassword = false
        }
    }

    // MARK: - 头像 / 验证码

    private func uploadAvatar(_ image: UIImage) {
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
                    filename: "avatar-\(UUID().uuidString).jpg",
                    mimeType: "image/jpeg"
                )
                avatarURL = url
                app.showToast("头像已上传")
            } catch {
                localAvatar = nil
                app.showToast((error as? ApiError)?.message ?? "头像上传失败")
            }
            uploadingAvatar = false
        }
    }

    private func sendEmailCode() {
        guard !sendingEmailCode, emailCountdown == 0 else { return }
        let email = emailInput.trimmingCharacters(in: .whitespacesAndNewlines)
        emailError = InputCheck.email(email)
        guard emailError == nil else { return }
        guard emailAvailable else {
            emailInfo = "邮箱服务暂不可用，请稍后再试"
            return
        }
        emailCodeError = nil
        emailInfo = nil
        sendingEmailCode = true
        Task {
            do {
                let response: EmailCodeResponse = try await APIClient.shared.requestEmailCode(email: email)
                let ttl = max(1, (response.ttlSeconds ?? 600) / 60)
                emailInfo = "验证码已发送，\(ttl) 分钟内有效"
                emailCountdown = 60
                sendingEmailCode = false
                startEmailCountdown()
            } catch let error as ApiError {
                sendingEmailCode = false
                switch error.code {
                case "EMAIL_VERIFICATION_DISABLED":
                    emailCodeError = "邮箱验证未开启"
                case "EMAIL_SERVICE_UNAVAILABLE":
                    emailCodeError = "邮箱服务暂不可用，请稍后再试"
                case "TOO_MANY_ATTEMPTS":
                    emailCodeError = "发送过于频繁，请稍后再试"
                case "INVALID_INPUT":
                    emailError = "请输入正确的邮箱地址"
                default:
                    emailCodeError = error.message
                }
            } catch {
                sendingEmailCode = false
                emailCodeError = "网络异常，请稍后重试"
            }
        }
    }

    private func startEmailCountdown() {
        emailCountdownTask?.cancel()
        emailCountdownTask = Task {
            while emailCountdown > 0 {
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    return
                }
                if emailCountdown > 0 {
                    emailCountdown -= 1
                }
            }
        }
    }

    private func digits(_ value: String, limit: Int) -> String {
        let filtered = value.filter { $0.isNumber }
        return String(filtered.prefix(limit))
    }
}
