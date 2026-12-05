import Foundation
import AVFoundation
import UIKit

/// 权限状态与跳转系统设置的统一入口。
enum OCPermission {
    static var cameraStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    static var isCameraDenied: Bool {
        cameraStatus == .denied || cameraStatus == .restricted
    }

    static var isMicrophoneDenied: Bool {
        AVAudioSession.sharedInstance().recordPermission == .denied
    }

    static func openSettings() {
        Task { @MainActor in
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }
    }
}
