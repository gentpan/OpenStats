import AppKit
import CoreLocation
import Observation

/// Wi-Fi 网络名（SSID）在 macOS 14 起需要定位权限：只申请授权，不读取位置
@MainActor
@Observable
public final class LocationAccess: NSObject, CLLocationManagerDelegate {
    public enum State: Equatable, Sendable {
        case notDetermined
        case authorized
        /// 用户拒绝，或被家长控制等限制
        case denied
    }

    public private(set) var state: State
    /// 授权从无到有时调用：重新读取网络详情，让网络名立刻出现
    @ObservationIgnored var onAuthorized: () -> Void = {}
    @ObservationIgnored private let manager: CLLocationManager

    public override init() {
        let manager = CLLocationManager()
        self.manager = manager
        state = Self.state(for: manager.authorizationStatus)
        super.init()
        manager.delegate = self
    }

    static func state(for status: CLAuthorizationStatus) -> State {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorizedAlways: return .authorized
        default: return .denied
        }
    }

    /// 还没问过时弹出系统授权框；已拒绝时打开系统设置的定位服务页
    public func request() {
        switch state {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied: openSettings()
        case .authorized: break
        }
    }

    /// 需要网络名的功能打开时调用：只在从没问过时弹框，不反复打扰
    func requestIfUndetermined() {
        if state == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.update(status) }
    }

    private func update(_ status: CLAuthorizationStatus) {
        let new = Self.state(for: status)
        guard new != state else { return }
        state = new
        if new == .authorized { onAuthorized() }
    }
}
