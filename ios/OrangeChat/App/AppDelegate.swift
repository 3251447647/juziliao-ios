import UIKit

/// 屏幕方向闸门：默认整机竖屏，仅全屏视频按素材比例临时放开横屏。
/// UIKit 通过 AppDelegate 的 supportedInterfaceOrientationsFor 读取这里的值。
enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = .portrait

    static func set(_ newMask: UIInterfaceOrientationMask) {
        guard mask != newMask else { return }
        mask = newMask
        guard let scene = activeWindowScene else { return }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        // requestGeometryUpdate 需要目标方向被 mask 允许，先更新 mask 再请求旋转。
        let allowsLandscape = !newMask.intersection(.landscape).isEmpty
        let target: UIInterfaceOrientationMask = allowsLandscape ? .landscapeRight : .portrait
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in
            // 系统拒绝时保持当前方向，不强行 KVC 改设备方向。
        }
    }

    static func reset() {
        set(.portrait)
    }

    private static var activeWindowScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func applicationDidEnterBackground(_ application: UIApplication) {
        CrashReporter.markCleanExit()
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}
