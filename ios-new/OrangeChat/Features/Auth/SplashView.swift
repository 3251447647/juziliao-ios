import SwiftUI

struct SplashView: View {
    var body: some View {
        ZStack {
            OCTheme.background
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 120, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))

                Text("橘子聊")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(OCTheme.text)

                Text("让每一次聊天都甜甜的")
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.secondaryText)

                ProgressView()
                    .tint(OCTheme.primary)
                    .padding(.top, 18)
            }
        }
    }
}
