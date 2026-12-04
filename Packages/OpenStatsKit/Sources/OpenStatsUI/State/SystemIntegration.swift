import CoreFoundation
import Foundation
import Localization
import Metrics
import SMC
import WidgetKit

/// 系统集成：快捷指令入口、控制中心控件发来的操作、写给小组件的快照
@MainActor
public enum SystemIntegration {
    private static var publisher: WidgetPublisher?
    /// 启动完成前收到的操作（应用由 openstats://command/… 拉起时）
    private static var pending: [WidgetCommand] = []

    static func start(model: AppModel) {
        IntentBridge.attach(model)
        let publisher = WidgetPublisher(model: model)
        self.publisher = publisher
        publisher.start()
        registerDarwinObservers()
        let queued = pending
        pending = []
        queued.forEach(perform)
    }

    /// 处理 openstats://command/…；其他链接（如登录回调 openstats://auth/…）不归这里管
    static func handle(_ urls: [URL]) {
        for url in urls {
            guard let command = WidgetCommand(url: url) else { continue }
            Log.app.info("控件操作（链接）：\(command.rawValue, privacy: .public)")
            perform(command)
        }
    }

    static func perform(_ command: WidgetCommand) {
        guard let model = publisher?.model else {
            pending.append(command)
            return
        }
        switch command {
        case .keepAwakeOn:
            Task { if !model.keepAwake.isActive { await model.keepAwake.start() } }
        case .keepAwakeOff:
            Task { if model.keepAwake.isActive { await model.keepAwake.stop(reason: nil) } }
        case .purgeMemory:
            Task { await model.maintenance.run(.purgeMemory) }
        case .open:
            model.openMainWindow(nil)
        }
    }

    /// 控件在沙盒扩展里发 Darwin 通知（不带内容，每个操作一个名字）
    private static func registerDarwinObservers() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for command in WidgetCommand.allCases {
            CFNotificationCenterAddObserver(center, nil, { _, _, name, _, _ in
                guard let name = name?.rawValue as String?, let command = WidgetCommand(notificationName: name) else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        Log.app.info("控件操作：\(command.rawValue, privacy: .public)")
                        SystemIntegration.perform(command)
                    }
                }
            }, command.notificationName as CFString, nil, .deliverImmediately)
        }
    }
}

/// 把小组件需要、扩展自己读不到的数据写进共享快照。
/// 防休眠状态变化时立刻写（控制中心的开关靠它显示状态）；读数每分钟写一次，且只在桌面上放了用得到它的小组件时才采
@MainActor
final class WidgetPublisher {
    private(set) weak var model: AppModel?
    private var snapshot: WidgetSnapshot
    private var installedKinds: Set<String> = []
    private var lastKindsCheck = Date.distantPast
    private var lastTimelineReload = Date.distantPast
    private var loop: Task<Void, Never>?

    static let metricsInterval: Duration = .seconds(60)
    static let kindsCheckInterval: TimeInterval = 10 * 60
    static let timelineReloadInterval: TimeInterval = 10 * 60
    static let historyLength = 30

    init(model: AppModel) {
        self.model = model
        snapshot = WidgetSnapshot(date: Date())
    }

    func start() {
        observeState()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: Self.metricsInterval, tolerance: .seconds(10))
            }
        }
    }

    // MARK: 状态

    private func observeState() {
        guard let model else { return }
        withObservationTracking {
            _ = model.keepAwake.isActive
            _ = model.keepAwake.endDate
            _ = model.fans.mode
            _ = model.settings.useFahrenheit
            _ = model.settings.language
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.writeState()
                self?.observeState()
            }
        }
        writeState()
    }

    private func writeState() {
        guard let model else { return }
        let keepAwakeChanged = snapshot.keepAwake != model.keepAwake.isActive || snapshot.keepAwakeEnd != model.keepAwake.endDate
        let fanChanged = snapshot.fanMode != model.fans.mode.rawValue
        snapshot.keepAwake = model.keepAwake.isActive
        snapshot.keepAwakeEnd = model.keepAwake.endDate
        snapshot.fanMode = model.fans.mode.rawValue
        snapshot.useFahrenheit = model.settings.useFahrenheit
        snapshot.english = L10n.isEnglish
        snapshot.language = L10n.language.rawValue
        save()
        if keepAwakeChanged, #available(macOS 26.0, *) {
            ControlCenter.shared.reloadControls(ofKind: WidgetKind.keepAwakeControl)
        }
        if fanChanged, installedKinds.contains(WidgetKind.thermal) {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.thermal)
        }
    }

    private func save() {
        snapshot.date = Date()
        do {
            try WidgetShare.write(snapshot)
        } catch {
            Log.app.error("写入小组件快照失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: 读数

    /// 桌面上放着的小组件 kind；读不到时为 nil（沿用上次的结果）
    private static func installedWidgetKinds() async -> Set<String>? {
        await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                continuation.resume(returning: (try? result.get()).map { Set($0.map(\.kind)) })
            }
        }
    }

    private func tick() async {
        guard let model else { return }
        let now = Date()
        if now.timeIntervalSince(lastKindsCheck) >= Self.kindsCheckInterval {
            lastKindsCheck = now
            if let kinds = await Self.installedWidgetKinds() { installedKinds = kinds }
            model.widgetsNeedBluetooth = installedKinds.contains(WidgetKind.battery)
        }
        let kinds = installedKinds.intersection(WidgetKind.snapshotWidgets)
        // 采样暂停（屏幕或系统睡眠）时不写：小组件看到读数过期，会改用自己的采样或显示空值
        guard !kinds.isEmpty, let updated = model.store.lastUpdate, now.timeIntervalSince(updated) < 120 else { return }

        let store = model.store
        snapshot.metricsDate = updated
        snapshot.cpu = store.cpu?.total
        snapshot.memory = store.memory?.usedFraction
        snapshot.download = store.network?.downloadBytesPerSecond
        snapshot.upload = store.network?.uploadBytesPerSecond
        snapshot.downloadHistory = Array(store.downloadHistory.elements.suffix(Self.historyLength))
        snapshot.uploadHistory = Array(store.uploadHistory.elements.suffix(Self.historyLength))
        snapshot.interfaceName = store.networkInterface?.displayName

        if kinds.contains(WidgetKind.thermal) || kinds.contains(WidgetKind.system) {
            let includeFans = kinds.contains(WidgetKind.thermal)
            let readings = await model.hub.sampleSensors(groups: [.cpu, .gpu], includeFans: includeFans)
            snapshot.cpuTemperature = readings?.temperature(.cpu)?.maximum
            snapshot.gpuTemperature = readings?.temperature(.gpu)?.maximum
            snapshot.fans = (readings?.fans ?? []).map { .init(current: $0.current, minimum: $0.minimum, maximum: $0.maximum) }
        }
        if kinds.contains(WidgetKind.battery) {
            snapshot.bluetooth = model.bluetooth.devices.map { devices in
                devices.map { device in
                    .init(name: device.name, kind: device.kind.rawValue,
                          levels: device.batteries.map { .init(label: $0.label, percent: $0.percent) })
                }
            }
        }
        save()

        if now.timeIntervalSince(lastTimelineReload) >= Self.timelineReloadInterval {
            lastTimelineReload = now
            for kind in kinds { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        }
    }
}
