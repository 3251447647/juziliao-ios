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
            VStack(alignment: .leading, spacing: 16) {
                header
                ForEach(Array(document.sections.enumerated()), id: \.offset) { _, section in
                    sectionCard(title: section.0, paragraphs: section.1)
                }
                Text("如对本文件有任何疑问，可通过 3251447647@qq.com 与我们联系。")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(document.title)
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(OCTheme.text)
            Text("更新日期：\(document.updatedAt)")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
            Text(document.intro)
                .font(.system(size: 13))
                .lineSpacing(4)
                .foregroundColor(OCTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ocCardStyle()
    }

    private func sectionCard(title: String, paragraphs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(OCTheme.text)
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .font(.system(size: 13))
                    .lineSpacing(4)
                    .foregroundColor(OCTheme.text.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ocCardStyle()
    }
}
