import SwiftUI
import Foundation

struct LegalSection: Identifiable {
    let title: String
    let paragraphs: [String]

    var id: String { title }
}

struct LegalDocumentPage: View {
    let navigationTitle: String
    let updatedAt: String
    let intro: String
    let sections: [LegalSection]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(navigationTitle)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(OCTheme.text)
                    Text("更新日期：\(updatedAt)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .padding(.horizontal, 4)

                Text(intro)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                        ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                            Text(paragraph)
                                .font(.system(size: 13))
                                .foregroundColor(OCTheme.secondaryText)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                Text("如对本文件有任何疑问，可通过 3251447647@qq.com 与我们联系。")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 4)
                    .padding(.top, 4)

                Spacer(minLength: 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle(navigationTitle)
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
    }
}

@MainActor
struct UserAgreementView: View {
    private let sections: [LegalSection] = [
        LegalSection(
            title: "一、服务说明",
            paragraphs: [
                "橘子聊由橘子聊运营团队（以下简称“我们”）提供，包含即时通讯、群聊、朋友圈、语音视频通话、二维码、动态与虚拟道具展示等功能。",
                "你可以免费使用基础通讯功能，部分会员、靓号、礼物等增值功能可能需要付费或满足特定条件。具体以产品页面展示为准。",
                "橘子币为站内虚拟资产，仅用于购买会员、靓号、礼物等站内服务，不具有法定货币属性。红包、转账、礼物等互动会实时扣减或入账橘子币，不涉及法币支付；语音、视频通话使用真实信令，群通话当前以系统消息形式呈现，实际媒体连接取决于网络状况与服务配置。线上充值、提现暂未开放，具体开放时间以产品页面公告为准。"
            ]
        ),
        LegalSection(
            title: "二、账号注册与安全",
            paragraphs: [
                "你应使用真实、合法、有效的信息注册账号，并保证提交的资料不侵犯任何第三方的合法权益。",
                "账号仅限注册人本人使用，不得出借、出租、转让、售卖或以其他方式提供给他人使用。因你保管不善导致的账号风险由你自行承担。",
                "你应妥善保管账号、密码、验证码及支付密码。发现账号被盗用、异常登录或其他安全问题时，应立即修改密码并通过本协议载明的联系方式通知我们。",
                "为保障账号与平台安全，我们可能对异常登录、异常设备、异常操作进行风险提示、临时限制或要求补充验证。"
            ]
        ),
        LegalSection(
            title: "三、用户行为规范",
            paragraphs: [
                "你不得利用橘子聊从事任何违反法律法规、公序良俗或损害他人合法权益的行为，包括但不限于：发布违法违规信息、实施诈骗、骚扰、威胁、侮辱、诽谤、传播恶意软件、侵犯隐私或知识产权。",
                "你不得通过自动化程序、爬虫、批量注册、撞库、漏洞利用等方式干扰平台正常运行，不得反向工程、反编译、破解或尝试获取平台源代码、接口密钥及用户数据。",
                "你不得冒充他人、冒充官方人员，不得伪造身份、资质、聊天记录或交易凭证，不得利用平台从事洗钱、赌博、传销、非法集资等活动。",
                "你不得恶意添加好友、批量发送广告、诱导分享、恶意举报或组织网络暴力。"
            ]
        ),
        LegalSection(
            title: "四、内容规范与知识产权",
            paragraphs: [
                "你对自己发布、上传、发送的文字、图片、语音、视频、名片、群公告、朋友圈内容等承担全部责任，并保证拥有相应权利或已取得合法授权。",
                "你不得发布涉及色情低俗、暴力恐怖、赌博诈骗、政治敏感、仇恨歧视、侵犯未成年人权益、侵犯他人隐私或知识产权的内容。",
                "为提供展示、同步、备份与传输服务，你授予我们在必要范围内对你发布的内容进行存储、复制、传输和展示的非独占许可；该许可不改变内容权属。",
                "橘子聊的软件、界面设计、商标、图标、文档及技术方案等相关知识产权归我们或相应权利人所有，未经书面许可不得使用。"
            ]
        ),
        LegalSection(
            title: "五、群聊与社交功能",
            paragraphs: [
                "群主与管理员应依法依规管理群聊，及时处理违规内容与成员申请。群主转让、成员退出、群聊解散等操作将按产品规则生效。",
                "群号、靓号及可搜索状态用于帮助用户查找群聊。你不得利用群搜索功能进行骚扰、营销轰炸或收集他人信息。",
                "你通过群聊、名片、二维码等方式添加好友时，应尊重对方意愿；对方关闭对应添加途径后，你不得通过其他方式规避限制。",
                "群成员在群内发布的内容不代表我们的观点。我们有权对违规群聊或内容采取限制、移除、解散等措施。"
            ]
        ),
        LegalSection(
            title: "六、虚拟道具与付费服务",
            paragraphs: [
                "会员、靓号、礼物、红包等虚拟权益的展示、有效期、价格与使用范围以购买页面和产品规则为准。橘子币为站内虚拟资产，仅限在橘子聊内使用，不具有法定货币属性，不涉及法币支付。",
                "除法律另有规定或我们另有明确承诺外，已消耗或已生效的虚拟权益不支持退款、兑换现金或转移至其他账号。",
                "红包、转账、礼物等互动会按产品规则实时扣减或入账橘子币，不构成真实债权债务或支付承诺；线上充值、提现暂未开放。任何以橘子聊名义要求你向陌生账户转账的行为均存在诈骗风险，请谨慎核实。",
                "如发现支付异常、重复扣款或权益未到账，请保留凭证并及时联系我们。"
            ]
        ),
        LegalSection(
            title: "七、未成年人保护",
            paragraphs: [
                "未成年人应在监护人陪同和同意下阅读本协议并使用橘子聊。监护人应合理引导未成年人使用网络服务，关注其社交与消费行为。",
                "我们重视未成年人个人信息保护，不会主动收集与功能无关的未成年人信息。发现未成年人未经监护人同意注册或消费的，监护人可联系我们处理。",
                "未成年人不得发布不适宜其年龄的内容，不得实施网络欺凌、诱导打赏或未经监护人同意的付费行为。"
            ]
        ),
        LegalSection(
            title: "八、免责声明",
            paragraphs: [
                "我们将尽合理努力保障服务稳定与数据安全，但因网络故障、设备故障、系统维护、不可抗力、第三方服务异常等原因导致的服务中断、延迟或数据丢失，我们在法律允许范围内不承担超出法定范围的责任。",
                "用户之间因聊天、群聊、交易、赠礼等产生的纠纷，应由相关用户自行协商或通过法律途径解决；我们可在合法合规前提下提供必要协助。",
                "平台可能包含第三方链接或服务，第三方内容由其自行负责。你访问第三方服务前应阅读其协议与隐私政策。",
                "本条款不排除或限制依法应由我们承担的责任。"
            ]
        ),
        LegalSection(
            title: "九、违约处理",
            paragraphs: [
                "如你违反法律法规、本协议或平台规则，我们有权视情节采取警告、删除内容、限制功能、暂停或终止账号、移交司法机关等措施。",
                "因你违反本协议导致我们或第三方遭受损失的，你应依法承担相应责任。",
                "如你认为处理结果有误，可通过本协议载明的联系方式提出申诉，并提供必要的证明材料。"
            ]
        ),
        LegalSection(
            title: "十、协议更新",
            paragraphs: [
                "我们可能根据法律法规、产品功能或运营需要更新本协议。更新后的协议将在橘子聊内公布，并标注更新日期。",
                "协议更新后，如你继续使用橘子聊，即视为你已阅读并同意更新后的内容；如你不同意，应停止使用并可申请注销账号。"
            ]
        ),
        LegalSection(
            title: "十一、账号注销与数据删除",
            paragraphs: [
                "你可以在产品内通过设置或联系我们申请注销账号。注销前请自行备份需要保留的聊天记录、图片、视频等数据。",
                "账号注销后，我们将停止为你提供服务，并在法律允许的期限内删除或匿名化处理你的个人信息；法律法规要求保留的信息除外。",
                "注销不可恢复，相关好友关系、群成员身份、虚拟权益及未使用余额将按产品规则处理，请谨慎操作。"
            ]
        ),
        LegalSection(
            title: "十二、联系方式",
            paragraphs: [
                "如你对本协议、账号安全、内容处理或产品服务有疑问、意见或投诉，可通过以下方式联系我们：",
                "电子邮箱：3251447647@qq.com",
                "我们会在收到有效请求后尽快核实并回复。"
            ]
        )
    ]

    var body: some View {
        LegalDocumentPage(
            navigationTitle: "用户协议",
            updatedAt: "2026年12月1日",
            intro: "欢迎使用橘子聊。本协议是你与橘子聊之间关于注册、登录、使用即时通讯及相关服务的约定。请在使用前仔细阅读，特别是涉及责任限制、账号注销、虚拟权益与争议解决的条款。你完成注册或继续使用，即表示你已阅读并同意本协议。",
            sections: sections
        )
    }
}
