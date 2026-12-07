import SwiftUI

/// 隐私政策：长文滚动阅读。
struct PrivacyPolicyView: View {
    var body: some View {
        LegalPageContent(document: .privacyPolicy)
    }
}

/// 协议 / 政策页共用正文。内容沿用登录与注册页展示的 LegalDocument，
/// 避免同一份条款出现两个版本。
struct LegalPageContent: View {
    let document: LegalDocument

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.top, 12)

                Color.clear.frame(height: 10)

                VStack(spacing: 0) {
                    ForEach(Array(document.sections.enumerated()), id: \.offset) { pair in
                        if pair.offset > 0 {
                            Rectangle()
                                .fill(OCTheme.separator)
                                .frame(height: 0.5)
                        }
                        sectionBlock(title: pair.element.0, paragraphs: pair.element.1)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Text("如对本文件有任何疑问，可通过邮箱 \(LegalContact.email) 与我们联系。")
                    .font(.system(size: 11.5))
                    .lineSpacing(18 - 11.5 - 2)
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 14)
        }
        .background(OCTheme.background)
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(document.title)
                .font(.system(size: 19, weight: .bold))
                .lineSpacing(26 - 19 - 2)
                .foregroundColor(OCTheme.text)
            Text("更新日期：\(document.updatedAt)")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 6)
            Text(document.intro)
                .font(.system(size: 13))
                .lineSpacing(21 - 13 - 2)
                .foregroundColor(OCTheme.text.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func sectionBlock(title: String, paragraphs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .lineSpacing(22 - 15 - 2)
                .foregroundColor(OCTheme.text)
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { pair in
                Text(pair.element)
                    .font(.system(size: 13))
                    .lineSpacing(21 - 13 - 2)
                    .foregroundColor(OCTheme.text.opacity(0.84))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
    }
}

/// 协议页联系邮箱（对齐 Android `LEGAL_CONTACT_EMAIL`）。
enum LegalContact {
    static let email = "3251447647@qq.com"
}
