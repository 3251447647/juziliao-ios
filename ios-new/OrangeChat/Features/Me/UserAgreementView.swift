import SwiftUI

/// 用户协议：长文滚动阅读。
struct UserAgreementView: View {
    var body: some View {
        LegalPageContent(document: .userAgreement)
        .toolbar(.hidden, for: .tabBar)
    }
}
