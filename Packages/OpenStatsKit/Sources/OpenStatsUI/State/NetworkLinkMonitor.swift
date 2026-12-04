import Foundation
import Metrics
import Observation

/// 菜单栏的 Wi-Fi 项与网速“接口图标”样式要知道当前出口：有人需要时每 10 秒读一次接口信息，
/// 读法与网络详情相同（SystemConfiguration + CoreWLAN，网络名在 macOS 14 起需要定位权限），没人需要时停止
@MainActor
@Observable
public final class NetworkLinkMonitor {
    static let intervalSeconds = 10

    public private(set) var status: NetworkLinkStatus?
    /// 读数变化时通知菜单栏重绘，不必等下一次采样
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var paused = false

    public init() {}

    func setWanted(_ value: Bool) {
        wanted = value
        apply()
    }

    func setPaused(_ value: Bool) {
        paused = value
        apply()
    }

    /// 定位授权刚拿到时立即读一次，不等下一个 10 秒
    func refreshNow() {
        guard wanted, !paused else { return }
        Task { [weak self] in
            let details = await Task.detached { NetworkDetailsReader.read() }.value
            self?.store(NetworkLinkStatus(details: details))
        }
    }

    private func apply() {
        let shouldRun = wanted && !paused
        guard shouldRun != (task != nil) else { return }
        task?.cancel()
        task = nil
        guard shouldRun else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                let details = await Task.detached { NetworkDetailsReader.read() }.value
                guard !Task.isCancelled, let self else { return }
                self.store(NetworkLinkStatus(details: details))
                try? await Task.sleep(for: .seconds(Self.intervalSeconds), tolerance: .seconds(2))
            }
        }
    }

    private func store(_ new: NetworkLinkStatus) {
        guard new != status else { return }
        status = new
        onChange()
    }
}
