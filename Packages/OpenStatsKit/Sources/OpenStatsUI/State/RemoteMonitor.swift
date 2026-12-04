import Foundation
import Localization
import Network
import Observation

/// 远程监控：轮询设置里添加的各台设备的 /api/v1/snapshot。
/// 只在有界面看着时轮询（远程设备页、合并面板的总览、监控大屏设置页），每 2 秒一次；没人看时完全暂停，
/// 再打开时立即补一次
@MainActor
@Observable
public final class RemoteMonitor {
    struct DeviceState: Equatable {
        var status: RemoteStatus = .connecting
        /// 最近一次成功读到的数据；掉线后保留，界面上标出是多久以前的
        var snapshot: RemoteSnapshot?
        var lastUpdate: Date?
    }

    static let pollInterval: Duration = .seconds(2)

    private(set) var states: [UUID: DeviceState] = [:]
    /// 设置页“测试连接”的结果
    private(set) var testResults: [UUID: RemoteStatus] = [:]
    private(set) var testing: Set<UUID> = []

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var watchers = 0
    @ObservationIgnored private var poller: Task<Void, Never>?

    init(settings: AppSettings) {
        self.settings = settings
    }

    var devices: [RemoteDevice] { settings.remoteDevices }

    func state(for device: RemoteDevice) -> DeviceState {
        states[device.id] ?? DeviceState()
    }

    // MARK: 设备

    func add(_ device: RemoteDevice) {
        settings.remoteDevices.append(device)
        if watchers > 0 { Task { await poll(device) } }
    }

    func update(_ device: RemoteDevice) {
        guard let index = settings.remoteDevices.firstIndex(where: { $0.id == device.id }) else { return }
        settings.remoteDevices[index] = device
        states[device.id] = nil
        testResults[device.id] = nil
        if watchers > 0 { Task { await poll(device) } }
    }

    func remove(_ device: RemoteDevice) {
        settings.remoteDevices.removeAll { $0.id == device.id }
        states[device.id] = nil
        testResults[device.id] = nil
    }

    /// 测试连接：只读一次，结果也记进状态
    func test(_ device: RemoteDevice) {
        guard !testing.contains(device.id) else { return }
        testing.insert(device.id)
        testResults[device.id] = nil
        Task {
            let status = await poll(device)
            testing.remove(device.id)
            testResults[device.id] = status
        }
    }

    /// 测试还没保存的设备（添加表单里）
    static func probe(host: String, port: Int, token: String) async -> RemoteStatus {
        let result = await RemoteHTTP.get(host: host, port: port, path: "/api/v1/snapshot", token: token)
        return RemoteStatus.evaluate(result).0
    }

    // MARK: 轮询

    /// 界面出现时调用（放在 .task 里），视图消失、任务取消时自动退出；有任何一个界面在看就轮询
    func watch() async {
        watchers += 1
        startPolling()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3600))
        }
        watchers -= 1
        if watchers == 0 {
            poller?.cancel()
            poller = nil
        }
    }

    private func startPolling() {
        guard poller == nil else { return }
        poller = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollAll()
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
    }

    private func pollAll() async {
        let devices = settings.remoteDevices
        await withTaskGroup(of: Void.self) { group in
            for device in devices {
                group.addTask { await self.poll(device) }
            }
        }
    }

    @discardableResult
    private func poll(_ device: RemoteDevice) async -> RemoteStatus {
        let result = await RemoteHTTP.get(host: device.host, port: device.port, path: "/api/v1/snapshot", token: device.token)
        let (status, snapshot) = RemoteStatus.evaluate(result)
        // 请求期间设备被删除或改了地址：丢掉这次结果
        guard let current = settings.remoteDevices.first(where: { $0.id == device.id }), current == device else { return status }
        var state = states[device.id] ?? DeviceState()
        state.status = status
        if let snapshot {
            state.snapshot = snapshot
            state.lastUpdate = Date()
        }
        if state != states[device.id] { states[device.id] = state }
        return status
    }

    /// 合并面板总览的一行摘要：在线台数 / 总台数
    var onlineCount: Int {
        devices.filter { states[$0.id]?.status == .online }.count
    }
}

/// 用 Bonjour 找局域网里开着监控大屏服务的 OpenStats（DashboardServer 发布 `_openstats._tcp`）。
/// 只在设置页打开时浏览
@MainActor
@Observable
final class RemoteDiscovery {
    struct Service: Identifiable, Equatable {
        var id: String { name }
        let name: String
        let endpoint: NWEndpoint
    }

    static let serviceType = "_openstats._tcp"

    private(set) var services: [Service] = []
    private(set) var isBrowsing = false
    @ObservationIgnored private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { result -> Service? in
                guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                return Service(name: name, endpoint: result.endpoint)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            Task { @MainActor in self?.services = found }
        }
        browser.stateUpdateHandler = { [weak self] state in
            let browsing: Bool
            switch state {
            case .ready: browsing = true
            case .failed, .cancelled: browsing = false
            default: return
            }
            Task { @MainActor in self?.isBrowsing = browsing }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
        isBrowsing = false
        services = []
    }

    /// 把服务解析成 IPv4 地址与端口：连一下，读连接实际用的远端地址
    static func resolve(_ endpoint: NWEndpoint, timeout: TimeInterval = 4) async -> (host: String, port: Int)? {
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: parameters)
        let once = ResolveOnce()
        return await withCheckedContinuation { continuation in
            once.set { continuation.resume(returning: $0) }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    var resolved: (String, Int)?
                    if case .hostPort(let host, let port)? = connection.currentPath?.remoteEndpoint {
                        resolved = (Self.hostText(host), Int(port.rawValue))
                    }
                    connection.cancel()
                    once.finish(resolved)
                case .failed, .waiting:
                    connection.cancel()
                    once.finish(nil)
                default:
                    break
                }
            }
            connection.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                connection.cancel()
                once.finish(nil)
            }
        }
    }

    nonisolated static func hostText(_ host: NWEndpoint.Host) -> String {
        switch host {
        case .ipv4(let address): "\(address)"
        case .ipv6(let address): "\(address)"
        case .name(let name, _): name
        @unknown default: "\(host)"
        }
    }

    private final class ResolveOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var completion: (@Sendable ((host: String, port: Int)?) -> Void)?

        func set(_ completion: @escaping @Sendable ((host: String, port: Int)?) -> Void) {
            lock.lock()
            self.completion = completion
            lock.unlock()
        }

        func finish(_ value: (String, Int)?) {
            lock.lock()
            let completion = self.completion
            self.completion = nil
            lock.unlock()
            completion?(value.map { (host: $0.0, port: $0.1) })
        }
    }
}
