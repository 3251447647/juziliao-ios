import SwiftUI
import WebKit
import AVFoundation
import UIKit

/// 通话/会议页面：用 WKWebView 加载服务端的 LiveKit 网页版。
///
/// 为什么不用原生 SDK：LiveKit 的 iOS SDK 依赖两个内嵌二进制 framework，
/// 未签名包经第三方重签后会失效，导致 App 启动即闪退。
/// 走 WKWebView + LiveKit JS 可以完全避开内嵌 framework，功能等价。
@MainActor
struct WebCallView: View {
    let sfu: SfuJoin
    var title: String = "通话"
    var mode: String = "video"          // video | audio
    var onEnded: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var ended = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if sfu.enabled, let url = callURL {
                WebCallContainer(
                    url: url,
                    onHangup: { finish(hangupByUser: true) },
                    onDisconnected: { finish(hangupByUser: false) },
                    onError: { message in
                        _ = message
                        finish(hangupByUser: false)
                    }
                )
                .ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "phone.down.circle")
                        .font(.system(size: 40))
                        .foregroundColor(.white.opacity(0.6))
                    Text("通话服务暂不可用")
                        .font(.system(size: 15))
                        .foregroundColor(.white)
                    Text("请稍后重试或联系客服")
                        .font(.system(size: 12.5))
                        .foregroundColor(.white.opacity(0.55))
                }
            }
        }
        .statusBarHidden(false)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            // 先申请系统媒体权限，否则 WebView 可能拿到未授权状态，表现为没声音/黑屏。
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            if mode == "video" {
                AVCaptureDevice.requestAccess(for: .video) { _ in }
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var callURL: URL? {
        var components = URLComponents(string: "https://juziliao.cn/call/")
        components?.queryItems = [
            URLQueryItem(name: "room", value: sfu.room),
            URLQueryItem(name: "token", value: sfu.token),
            URLQueryItem(name: "url", value: sfu.url),
            URLQueryItem(name: "mode", value: mode),
            URLQueryItem(name: "title", value: title)
        ]
        return components?.url
    }

    private func finish(hangupByUser: Bool) {
        guard !ended else { return }
        ended = true
        // 网络断连不算「主动挂断」：群通话/群会议只有主持人主动结束才解散，
        // 否则任何一个成员网络抖动都会把整场会议误结束。
        if hangupByUser { onEnded?() }
        dismiss()
    }
}

// MARK: - WKWebView 容器

private struct WebCallContainer: UIViewRepresentable {
    let url: URL
    let onHangup: () -> Void
    let onDisconnected: () -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onHangup: onHangup, onDisconnected: onDisconnected, onError: onError)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = false
        // 未开此开关时页面音频会被 WebKit 静音，表现为「连上了但没声音」。
        config.allowsPictureInPictureMediaPlayback = true

        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "ocCall")
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.webView = webView

        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
        let onHangup: () -> Void
        let onDisconnected: () -> Void
        let onError: (String) -> Void
        weak var webView: WKWebView?

        init(onHangup: @escaping () -> Void,
             onDisconnected: @escaping () -> Void,
             onError: @escaping (String) -> Void) {
            self.onHangup = onHangup
            self.onDisconnected = onDisconnected
            self.onError = onError
        }

        // 网页请求麦克风/摄像头：先确认系统权限，再交给页面
        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            switch type {
            case .microphone:
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async { decisionHandler(granted ? .grant : .deny) }
                }
            case .camera:
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async { decisionHandler(granted ? .grant : .deny) }
                }
            case .cameraAndMicrophone:
                AVCaptureDevice.requestAccess(for: .audio) { audioGranted in
                    AVCaptureDevice.requestAccess(for: .video) { videoGranted in
                        DispatchQueue.main.async {
                            decisionHandler(audioGranted && videoGranted ? .grant : .deny)
                        }
                    }
                }
            @unknown default:
                decisionHandler(.prompt)
            }
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            onError(error.localizedDescription)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            onError(error.localizedDescription)
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "ocCall",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            switch type {
            case "hangup":
                onHangup()
            case "disconnected":
                onDisconnected()
            case "error":
                let payload = body["payload"] as? [String: Any]
                onError((payload?["message"] as? String) ?? "通话异常")
            default:
                break
            }
        }
    }
}
