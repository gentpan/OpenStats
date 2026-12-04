import AppKit
import Foundation
import HelperShared
import Localization
import Metrics

// 快捷指令（App Intents）在主应用进程里执行。意图本身定义在 App 目标里（元数据要在应用目标里生成），
// 这里提供它们调用的入口与结果文字，文字部分是纯函数，便于测试。

/// 快捷指令执行失败时显示给用户的说明
public struct IntentFailure: Error, LocalizedError, CustomLocalizedStringResourceConvertible, Equatable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
    public var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// 读取类快捷指令的结果：数值给快捷指令后续步骤用，文字用于对话框
public struct IntentReading: Sendable, Equatable {
    public let value: Double
    public let text: String
}

/// 快捷指令结果的文字与参数换算
public enum IntentFormat {
    /// 0…1 换成百分数，保留一位小数
    public static func percentValue(_ fraction: Double) -> Double {
        (min(1, max(0, fraction)) * 1000).rounded() / 10
    }

    public static func cpu(_ fraction: Double) -> String {
        tr("CPU 占用 \(Format.percent(fraction))")
    }

    public static func temperatureValue(_ celsius: Double, fahrenheit: Bool) -> Double {
        let value = fahrenheit ? celsius * 9 / 5 + 32 : celsius
        return (value * 10).rounded() / 10
    }

    public static func cpuTemperature(_ celsius: Double, fahrenheit: Bool) -> String {
        tr("CPU 温度 \(Format.temperature(celsius, fahrenheit: fahrenheit))")
    }

    public static func memory(_ usage: MemoryUsage) -> String {
        tr("内存占用 \(Format.percent(usage.usedFraction))（\(Format.bytes(usage.used)) / \(Format.bytes(usage.total))），压力\(usage.pressure.title)")
    }

    /// 磁盘可用空间，按访达的十进制 GB
    public static func diskGigabytes(_ bytes: UInt64) -> Double {
        (Double(bytes) / 100_000_000).rounded() / 10
    }

    public static func disk(available: UInt64, total: UInt64) -> String {
        tr("磁盘可用 \(Format.capacity(available, base: .decimal))，共 \(Format.capacity(total, base: .decimal))")
    }

    public static func battery(_ status: BatteryStatus) -> String {
        var parts = [tr("电量 \(Format.percent(status.level))")]
        if status.isCharging { parts.append(tr("充电中")) } else if status.isPluggedIn { parts.append(tr("已接电源")) }
        if let health = status.health { parts.append(tr("健康度 \(Format.percent(health))")) }
        return parts.joined(separator: tr("，"))
    }

    public static func network(download: Double, upload: Double) -> String {
        tr("下载 \(Format.menuBarRate(download))，上传 \(Format.menuBarRate(upload))")
    }

    public static func keepAwake(active: Bool, endDate: Date?) -> String {
        guard active else { return tr("防休眠已关闭") }
        guard let endDate else { return tr("防休眠已开启") }
        let time = endDate.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale))
        return tr("防休眠已开启，\(time) 结束")
    }

    /// 时长参数（分钟）换成防休眠的时长档位：nil 沿用当前设置，0 为不限
    static func keepAwakeDuration(minutes: Int?) -> KeepAwakeController.Duration? {
        minutes.flatMap(KeepAwakeController.Duration.init(rawValue:))
    }

    /// 快捷指令只提供三个固定档位，自定义档位要在应用里调
    static func fanMode(_ raw: String) -> FanController.Mode? {
        guard let mode = FanController.Mode(rawValue: raw), mode != .custom else { return nil }
        return mode
    }

    static func page(_ raw: String?) -> PanelTab? {
        raw.flatMap(PanelTab.init(rawValue:))
    }
}

/// 快捷指令调用的入口。应用由快捷指令拉起时意图可能先于界面就绪，先等模型创建好
@MainActor
public enum IntentBridge {
    private static weak var model: AppModel?

    static func attach(_ model: AppModel) {
        self.model = model
    }

    private static func requireModel() async throws -> AppModel {
        for _ in 0..<50 {
            if let model { return model }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw IntentFailure(tr("OpenStats 尚未启动完成"))
    }

    public static func cpuUsage() async throws -> IntentReading {
        let model = try await requireModel()
        if model.store.cpu == nil { try await Task.sleep(for: .seconds(2)) }
        guard let total = model.store.cpu?.total else { throw IntentFailure(tr("暂时读不到 CPU 占用")) }
        return IntentReading(value: IntentFormat.percentValue(total), text: IntentFormat.cpu(total))
    }

    public static func cpuTemperature() async throws -> IntentReading {
        let model = try await requireModel()
        let readings = await model.hub.sampleSensors(groups: [.cpu], includeFans: false)
        guard let celsius = readings?.temperature(.cpu)?.maximum else { throw IntentFailure(tr("读不到 CPU 温度")) }
        let fahrenheit = model.settings.useFahrenheit
        return IntentReading(value: IntentFormat.temperatureValue(celsius, fahrenheit: fahrenheit),
                             text: IntentFormat.cpuTemperature(celsius, fahrenheit: fahrenheit))
    }

    public static func memory() async throws -> IntentReading {
        let model = try await requireModel()
        guard let usage = model.store.memory ?? MemorySampler().sample() else { throw IntentFailure(tr("读不到内存占用")) }
        return IntentReading(value: IntentFormat.percentValue(usage.usedFraction), text: IntentFormat.memory(usage))
    }

    public static func diskFree() async throws -> IntentReading {
        _ = try await requireModel()
        let usage = await Task.detached(priority: .userInitiated) { DiskSampler.sample() }.value
        guard let usage else { throw IntentFailure(tr("读不到磁盘空间")) }
        return IntentReading(value: IntentFormat.diskGigabytes(usage.available),
                             text: IntentFormat.disk(available: usage.available, total: usage.total))
    }

    /// health 为真时数值是健康度，否则是电量
    public static func battery(health: Bool) async throws -> IntentReading {
        _ = try await requireModel()
        let status = await Task.detached(priority: .userInitiated) { BatterySampler.sample(waitForSystemHealth: true) }.value
        guard let status else { throw IntentFailure(tr("这台 Mac 没有电池")) }
        let fraction: Double
        if health {
            guard let value = status.health else { throw IntentFailure(tr("读不到电池健康度")) }
            fraction = value
        } else {
            fraction = status.level
        }
        return IntentReading(value: IntentFormat.percentValue(fraction), text: IntentFormat.battery(status))
    }

    /// 数值是下载速度（字节 / 秒）
    public static func networkSpeed() async throws -> IntentReading {
        let model = try await requireModel()
        if model.store.network == nil { try await Task.sleep(for: .seconds(2)) }
        guard let rate = model.store.network else { throw IntentFailure(tr("暂时读不到网速")) }
        return IntentReading(value: rate.downloadBytesPerSecond.rounded(),
                             text: IntentFormat.network(download: rate.downloadBytesPerSecond, upload: rate.uploadBytesPerSecond))
    }

    public static func publicIP() async throws -> String {
        let model = try await requireModel()
        if let known = model.network.publicAddresses, let address = known.ipv4 ?? known.ipv6 { return address }
        let fetched = await PublicAddressLookup.fetch(includeGeo: false)
        guard let address = fetched.ipv4 ?? fetched.ipv6 else { throw IntentFailure(tr("查询公网 IP 失败")) }
        return address
    }

    public static func setKeepAwake(_ enabled: Bool, minutes: Int?) async throws -> String {
        let keepAwake = try await requireModel().keepAwake
        if enabled {
            if let duration = IntentFormat.keepAwakeDuration(minutes: minutes) { keepAwake.setDuration(duration) }
            if !keepAwake.isActive { await keepAwake.start() }
        } else if keepAwake.isActive {
            await keepAwake.stop(reason: nil)
        }
        if keepAwake.noticeIsError, let notice = keepAwake.notice { throw IntentFailure(notice) }
        return IntentFormat.keepAwake(active: keepAwake.isActive, endDate: keepAwake.endDate)
    }

    public static func purgeMemory() async throws -> String {
        try await run(.purgeMemory)
    }

    public static func flushDNS() async throws -> String {
        try await run(.flushDNS)
    }

    private static func run(_ command: MaintenanceCommand) async throws -> String {
        let maintenance = try await requireModel().maintenance
        guard maintenance.running == nil else { throw IntentFailure(tr("上一次操作还没完成")) }
        await maintenance.run(command)
        guard let outcome = maintenance.outcomes[command] else { throw IntentFailure(tr("操作没有完成")) }
        if outcome.isError || outcome.text == MaintenanceController.cancelled { throw IntentFailure(outcome.text) }
        return outcome.text
    }

    public static func setFanMode(_ raw: String) async throws -> String {
        let model = try await requireModel()
        guard let mode = IntentFormat.fanMode(raw) else { throw IntentFailure(tr("不支持的风扇模式")) }
        model.helper.refreshStatus()
        guard model.helper.isReady else {
            model.openMainWindow(.thermal)
            throw IntentFailure(tr("调节风扇需要先安装辅助工具"))
        }
        await model.fans.select(mode)
        guard model.fans.mode == mode else { throw IntentFailure(model.fans.notice ?? tr("切换风扇模式失败")) }
        return tr("风扇已切换到“\(mode.title)”")
    }

    public static func openPage(_ raw: String?) async throws {
        let model = try await requireModel()
        model.openMainWindow(IntentFormat.page(raw))
        NSApp.activate()
    }
}
