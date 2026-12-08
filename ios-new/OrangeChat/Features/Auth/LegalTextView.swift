import SwiftUI

enum LegalDocument: String, Identifiable {
    case userAgreement = "用户协议"
    case privacyPolicy = "隐私政策"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .userAgreement: return "橘子聊用户协议"
        case .privacyPolicy: return "橘子聊隐私政策"
        }
    }

    var updatedAt: String { "2026年12月1日" }

    var intro: String {
        switch self {
        case .userAgreement:
            return "欢迎使用橘子聊。本协议是你与橘子聊之间关于注册、登录和使用本服务所订立的约定。请你在使用前认真阅读并充分理解本协议全部内容，特别是与责任限制、免责声明相关的条款。你完成注册或继续使用本服务，即表示你已阅读、理解并同意受本协议约束。"
        case .privacyPolicy:
            return "我们深知个人信息对你的重要性。本政策说明橘子聊如何收集、使用、存储和保护你的个人信息，以及你享有的权利。请你仔细阅读本政策，其中与你权益密切相关的内容已以加粗方式提示。"
        }
    }

    var sections: [(String, [String])] {
        switch self {
        case .userAgreement:
            return [
                ("一、服务说明", [
                    "1.1 橘子聊是一款提供即时通讯、群聊、好友互动、动态分享、语音视频通话等功能的社交应用。具体功能以你当前所使用的客户端版本实际提供的内容为准。",
                    "1.2 我们可能根据业务发展对服务内容进行调整、升级或优化，并通过客户端更新、页面提示或公告等方式告知你。若你不同意调整后的内容，可以停止使用并申请注销账号。"
                ]),
                ("二、账号注册与安全", [
                    "2.1 你应当使用真实、合法、有效的信息注册账号，并妥善保管账号、密码及验证码。你不得将账号出借、转让、出租或出售给他人使用。",
                    "2.2 你应自行对账号下的全部行为负责。发现账号被盗用、密码泄露或存在其他安全风险时，应立即修改密码并通过本协议载明的联系方式通知我们。"
                ]),
                ("三、用户行为规范", [
                    "3.1 你应遵守《中华人民共和国网络安全法》《中华人民共和国个人信息保护法》等法律法规，不得利用本服务从事任何违法违规活动。",
                    "3.2 你不得利用本服务实施骚扰、诈骗、传销、恶意营销、刷量控评、非法收集他人信息、传播恶意软件、攻击服务器或其他干扰平台正常运营的行为。",
                    "3.3 对于违反上述规范的内容与账号，我们有权视情节采取删除内容、警告、限制功能、暂停服务、永久封禁等处理措施，并依法保存记录、配合有关部门调查。"
                ]),
                ("四、隐私与个人信息保护", [
                    "4.1 我们重视你的隐私与个人信息保护。我们仅在实现具体功能所必需的范围内收集和使用你的信息，具体收集范围、使用目的与共享情形详见《橘子聊隐私政策》。",
                    "4.2 我们不会将你的聊天内容用于广告推送，也不会向无关第三方出售你的个人信息。法律法规另有规定或经你单独同意的情形除外。"
                ]),
                ("五、未成年人保护", [
                    "5.1 若你是未满十八周岁的未成年人，应在父母或其他监护人的陪同下阅读本协议，并在取得监护人同意后使用本服务。"
                ]),
                ("六、免责声明", [
                    "6.1 你理解并同意，网络环境存在不确定性，我们不对因网络故障、设备故障、黑客攻击、不可抗力等非我方原因造成的服务中断或数据丢失承担超出法律规定的责任。"
                ])
            ]
        case .privacyPolicy:
            return [
                ("一、我们收集的信息", [
                    "1.1 账号信息：你在注册时填写的昵称、密码，以及可选的邮箱地址与绑定的橘子号。",
                    "1.2 资料信息：你主动设置的头像、性别、地区、个性签名等。",
                    "1.3 内容信息：你发送的文字、图片、语音、视频及文件，以及你发布的动态。",
                    "1.4 设备与日志信息：设备型号、系统版本、网络类型、崩溃日志，用于保障服务安全与稳定。"
                ]),
                ("二、我们如何使用信息", [
                    "2.1 用于向你提供聊天、通讯录、动态、音视频通话等核心功能。",
                    "2.2 用于账号安全校验、异常登录识别、反垃圾与内容安全管理。",
                    "2.3 我们不会将你的聊天内容用于广告推送，也不会向无关第三方出售你的个人信息。"
                ]),
                ("三、权限使用说明", [
                    "3.1 相机与麦克风：仅在你发起语音/视频通话、拍摄头像或扫码时使用。",
                    "3.2 相册：仅在你主动选择图片用于发送或设置头像时读取。",
                    "3.3 通知：用于提醒新消息与来电，可在系统设置中随时关闭。"
                ]),
                ("四、信息的存储与保护", [
                    "4.1 你的个人信息存储于中华人民共和国境内，传输过程使用加密通道。",
                    "4.2 我们采取访问控制、加密存储等措施保护你的信息，并仅在实现目的所需的最短期限内保留。"
                ]),
                ("五、你的权利", [
                    "5.1 你可以随时在「我的—设置」中查看、修改个人资料，管理好友添加方式与隐私设置。",
                    "5.2 你可以申请注销账号。注销后，除法律法规要求保留的信息外，我们将删除或匿名化处理你的个人信息。"
                ]),
                ("六、联系我们", [
                    "6.1 如你对本政策有任何疑问，可通过邮箱 3251447647@qq.com 与我们联系。"
                ])
            ]
        }
    }
}

@MainActor
struct LegalTextView: View {
    let document: LegalDocument
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    ForEach(Array(document.sections.enumerated()), id: \.offset) { index, section in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(section.0)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(OCTheme.text)
                            ForEach(Array(section.1.enumerated()), id: \.offset) { lineIndex, paragraph in
                                Text(paragraph)
                                    .id("\(index)-\(lineIndex)")
                                    .font(.system(size: 13))
                                    .lineSpacing(5)
                                    .foregroundColor(OCTheme.text.opacity(0.86))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭", action: onClose)
                        .foregroundColor(OCTheme.primary)
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(document.title)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(OCTheme.text)
            Text("更新日期：\(document.updatedAt)")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
            Text(document.intro)
                .font(.system(size: 13))
                .lineSpacing(5)
                .foregroundColor(OCTheme.text.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(OCTheme.card)
        )
    }
}
