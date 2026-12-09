import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }

    /// 进入后台说明本次运行是正常收尾：清掉运行标记，
    /// 避免用户从多任务里划掉 App 被误报成「卡死」崩溃。
    func applicationDidEnterBackground(_ application: UIApplication) {
        CrashReporter.markBackgroundSafely()
    }
}

/// 屏幕方向闸门：默认整机竖屏，仅全屏视频等场景临时放开横屏。
enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = .portrait

    static func set(_ newMask: UIInterfaceOrientationMask) {
        mask = newMask
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        scene?.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    static func reset() {
        set(.portrait)
    }
}
