import SwiftUI
import Foundation

struct SplashView: View {
    var body: some View {
        ZStack {
            OCTheme.dynamic(light: 0xFFFFFF, dark: 0x0F0F12)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                OCLogo(size: 160)
                VStack(spacing: 8) {
                    Text("橘子聊")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(OCTheme.text)
                    Text("让每一次聊天都甜甜的")
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Spacer()
                ProgressView()
                    .tint(OCTheme.primary)
                    .padding(.bottom, 40)
            }
        }
    }
}
