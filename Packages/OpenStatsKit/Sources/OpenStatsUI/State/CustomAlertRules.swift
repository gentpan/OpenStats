import Foundation
import Localization
import Metrics
import SMC

/// 自定义提醒可以监视的指标
public enum AlertMetric: String, Codable, CaseIterable, Identifiable, Sendable {
    case cpuLoad
    case cpuTemperature, gpuTemperature, memoryTemperature, batteryTemperature, palmRestTemperature
    case gpuLoad
    case memoryUsage, memoryPressure, swapUsed
    case diskFree, diskRead, diskWrite
    case networkUpload, networkDownload
    case batteryLevel
    case systemPower
    case fanSpeed

    public var id: String { rawValue }

    /// 阈值与读数用的单位
    enum Unit: Equatable {
        case percent, celsius, pressure, gigabytes, megabytesPerSecond, watts, rpm
    }

    var unit: Unit {
        switch self {
        case .cpuLoad, .gpuLoad, .memoryUsage, .batteryLevel: .percent
        case .cpuTemperature, .gpuTemperature, .memoryTemperature, .batteryTemperature, .palmRestTemperature: .celsius
        case .memoryPressure: .pressure
        case .swapUsed, .diskFree: .gigabytes
        case .diskRead, .diskWrite, .networkUpload, .networkDownload: .megabytesPerSecond
        case .systemPower: .watts
        case .fanSpeed: .rpm
        }
    }

    var title: String {
        switch self {
        case .cpuLoad: tr("CPU 总占用")
        case .cpuTemperature: tr("CPU 最高温度")
        case .gpuTemperature: tr("GPU 最高温度")
        case .memoryTemperature: tr("内存最高温度")
        case .batteryTemperature: tr("电池最高温度")
        case .palmRestTemperature: tr("掌托最高温度")
        case .gpuLoad: tr("GPU 占用")
        case .memoryUsage: tr("内存占用率")
        case .memoryPressure: tr("内存压力")
        case .swapUsed: tr("交换区用量")
        case .diskFree: tr("启动磁盘可用空间")
        case .diskRead: tr("磁盘读取速度")
        case .diskWrite: tr("磁盘写入速度")
        case .networkUpload: tr("网络上传速度")
        case .networkDownload: tr("网络下载速度")
        case .batteryLevel: tr("电池电量")
        case .systemPower: tr("整机功耗")
        case .fanSpeed: tr("风扇转速")
        }
    }

    var symbol: String {
        switch self {
        case .cpuLoad: "cpu"
        case .cpuTemperature, .gpuTemperature, .memoryTemperature, .batteryTemperature, .palmRestTemperature: "thermometer.medium"
        case .gpuLoad: "cpu.fill"
        case .memoryUsage, .memoryPressure: "memorychip"
        case .swapUsed: "arrow.left.arrow.right"
        case .diskFree, .diskRead, .diskWrite: "internaldrive"
        case .networkUpload: "arrow.up"
        case .networkDownload: "arrow.down"
        case .batteryLevel: "battery.50percent"
        case .systemPower: "bolt"
        case .fanSpeed: "fan"
        }
    }

    /// 点通知打开的页面
    var tab: PanelTab {
        switch self {
        case .cpuLoad: .cpu
        case .cpuTemperature, .gpuTemperature, .memoryTemperature, .batteryTemperature, .palmRestTemperature,
             .systemPower, .fanSpeed: .thermal
        case .gpuLoad: .gpu
        case .memoryUsage, .memoryPressure, .swapUsed: .memory
        case .diskFree, .diskRead, .diskWrite: .disk
        case .networkUpload, .networkDownload: .network
        case .batteryLevel: .battery
        }
    }

    var temperatureGroup: TemperatureGroup? {
        switch self {
        case .cpuTemperature: .cpu
        case .gpuTemperature: .gpu
        case .memoryTemperature: .memory
        case .batteryTemperature: .battery
        case .palmRestTemperature: .palmRest
        default: nil
        }
    }

    /// 新建规则或换指标时的默认比较与阈值
    var defaultComparison: AlertComparison {
        switch self {
        case .diskFree, .batteryLevel: .below
        default: .above
        }
    }

    var defaultThreshold: Double {
        switch self {
        case .cpuLoad, .gpuLoad, .memoryUsage: 90
        case .cpuTemperature, .gpuTemperature: 90
        case .memoryTemperature: 80
        case .batteryTemperature: 45
        case .palmRestTemperature: 40
        case .memoryPressure: 2
        case .swapUsed: 4
        case .diskFree: 20
        case .diskRead, .diskWrite: 200
        case .networkUpload, .networkDownload: 10
        case .batteryLevel: 20
        case .systemPower: 60
        case .fanSpeed: 4000
        }
    }

    /// 阈值的单位文字；温度跟随温度单位设置
    func unitLabel(fahrenheit: Bool) -> String {
        switch unit {
        case .percent: "%"
        case .celsius: fahrenheit ? "°F" : "°C"
        case .pressure: ""
        case .gigabytes: "GB"
        case .megabytesPerSecond: "MB/s"
        case .watts: "W"
        case .rpm: "RPM"
        }
    }

    /// 读数或阈值的显示文字。温度以摄氏度保存，内存压力 0 / 1 / 2 对应正常 / 偏高 / 严重
    func format(_ value: Double, fahrenheit: Bool) -> String {
        switch unit {
        case .percent: return "\(Self.number(value))%"
        case .celsius: return Format.temperature(value, fahrenheit: fahrenheit)
        case .pressure: return Self.pressureLevels.first { $0.value == value.rounded() }?.title ?? Self.number(value)
        case .gigabytes: return "\(Self.number(value)) GB"
        case .megabytesPerSecond: return "\(Self.number(value)) MB/s"
        case .watts: return Format.watts(value)
        case .rpm: return Format.rpm(value)
        }
    }

    /// 编辑框里显示的阈值：只有温度需要按单位换算
    func displayThreshold(_ stored: Double, fahrenheit: Bool) -> Double {
        unit == .celsius && fahrenheit ? stored * 9 / 5 + 32 : stored
    }

    func storedThreshold(_ display: Double, fahrenheit: Bool) -> Double {
        unit == .celsius && fahrenheit ? (display - 32) * 5 / 9 : display
    }

    static let pressureLevels: [(value: Double, title: String)] = [
        (0, MemoryPressure.normal.title), (1, MemoryPressure.warning.title), (2, MemoryPressure.critical.title),
    ]

    private static func number(_ value: Double) -> String {
        value.rounded() == value || abs(value) >= 100
            ? "\(Int(value.rounded()))"
            : value.formatted(.number.precision(.fractionLength(0...1)))
    }
}

public enum AlertComparison: String, Codable, CaseIterable, Sendable {
    case above, below

    var title: String {
        switch self {
        case .above: tr("高于")
        case .below: tr("低于")
        }
    }
}

/// 一条自定义提醒：某项指标高于 / 低于阈值并持续一段时间时发通知
public struct CustomAlertRule: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var metric: AlertMetric
    public var comparison: AlertComparison
    /// 以指标自己的单位保存（见 AlertMetric.Unit），温度为摄氏度
    public var threshold: Double
    /// 状况持续多少秒才提醒，0 表示立即
    public var duration: TimeInterval
    /// 两次提醒之间至少间隔多少秒
    public var cooldown: TimeInterval
    /// 状况消失后再发一次通知
    public var notifyOnRecovery: Bool
    public var isEnabled: Bool

    public init(id: UUID = UUID(), metric: AlertMetric, comparison: AlertComparison? = nil, threshold: Double? = nil,
                duration: TimeInterval = 60, cooldown: TimeInterval = 30 * 60, notifyOnRecovery: Bool = false, isEnabled: Bool = true) {
        self.id = id
        self.metric = metric
        self.comparison = comparison ?? metric.defaultComparison
        self.threshold = threshold ?? metric.defaultThreshold
        self.duration = duration
        self.cooldown = cooldown
        self.notifyOnRecovery = notifyOnRecovery
        self.isEnabled = isEnabled
    }

    /// 缺字段时用默认值，以后加字段也能读旧数据
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let metric = try container.decode(AlertMetric.self, forKey: .metric)
        self.init(id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
                  metric: metric,
                  comparison: try container.decodeIfPresent(AlertComparison.self, forKey: .comparison),
                  threshold: try container.decodeIfPresent(Double.self, forKey: .threshold),
                  duration: try container.decodeIfPresent(TimeInterval.self, forKey: .duration) ?? 60,
                  cooldown: try container.decodeIfPresent(TimeInterval.self, forKey: .cooldown) ?? 30 * 60,
                  notifyOnRecovery: try container.decodeIfPresent(Bool.self, forKey: .notifyOnRecovery) ?? false,
                  isEnabled: try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true)
    }

    static let durationOptions: [TimeInterval] = [0, 10, 30, 60, 5 * 60, 10 * 60]
    static let cooldownOptions: [TimeInterval] = [5 * 60, 15 * 60, 30 * 60, 60 * 60, 6 * 60 * 60, 24 * 60 * 60]

    /// 换指标时比较方式与阈值回到该指标的默认值
    mutating func setMetric(_ metric: AlertMetric) {
        guard metric != self.metric else { return }
        self.metric = metric
        comparison = metric.defaultComparison
        threshold = metric.defaultThreshold
    }

    func isMet(_ value: Double) -> Bool {
        switch comparison {
        case .above: value >= threshold
        case .below: value <= threshold
        }
    }

    /// 例：“CPU 总占用高于 90%”
    func summary(fahrenheit: Bool) -> String {
        let limit = metric.format(threshold, fahrenheit: fahrenheit)
        switch comparison {
        case .above: return tr("\(metric.title)高于 \(limit)")
        case .below: return tr("\(metric.title)低于 \(limit)")
        }
    }

    /// 例：“持续 1 分钟 · 冷却 30 分钟 · 恢复时通知”
    var detail: String {
        var parts = [duration == 0 ? tr("立即") : tr("持续 \(Self.durationText(duration))"),
                     tr("冷却 \(Self.durationText(cooldown))")]
        if notifyOnRecovery { parts.append(tr("恢复时通知")) }
        return parts.joined(separator: " · ")
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let seconds = Int(seconds)
        if seconds < 60 { return tr("\(seconds) 秒") }
        return Format.duration(minutes: seconds / 60)
    }

    // MARK: 存储

    static let defaultsKey = "customAlertRules"

    static func encode(_ rules: [CustomAlertRule]) -> Data? {
        try? JSONEncoder().encode(rules)
    }

    /// 单条规则读不出来（例如新版本加的指标回到旧版本）时跳过那一条，不丢掉其余规则
    static func decode(_ data: Data?) -> [CustomAlertRule] {
        guard let data, let list = try? JSONDecoder().decode([Lossy].self, from: data) else { return [] }
        return list.compactMap(\.rule)
    }

    private struct Lossy: Decodable {
        let rule: CustomAlertRule?
        init(from decoder: Decoder) throws {
            rule = try? CustomAlertRule(from: decoder)
        }
    }
}

// MARK: - 判断

/// 一条规则的运行状态
struct CustomAlertState: Equatable {
    /// 本段状况从何时开始
    var activeSince: Date?
    /// 本段状况已经提醒过
    var fired = false
    var lastFired: Date?
}

enum CustomAlertEvent: Equatable {
    case triggered, recovered
}

extension CustomAlertRule {
    /// 每次采样调用一次。状况持续满 duration 才提醒，同一段状况只提醒一次，两次提醒至少间隔 cooldown；
    /// 提醒过的状况消失时，按设置返回恢复。读不到数值时保持原状：已提醒的不算恢复，没提醒的重新计时
    func step(value: Double?, state: inout CustomAlertState, now: Date) -> CustomAlertEvent? {
        guard let value else {
            if !state.fired { state.activeSince = nil }
            return nil
        }
        guard isMet(value) else {
            state.activeSince = nil
            guard state.fired else { return nil }
            state.fired = false
            return notifyOnRecovery ? .recovered : nil
        }
        let since = state.activeSince ?? now
        state.activeSince = since
        guard !state.fired, now.timeIntervalSince(since) >= duration else { return nil }
        if let last = state.lastFired, now.timeIntervalSince(last) < cooldown { return nil }
        state.fired = true
        state.lastFired = now
        return .triggered
    }
}

/// 从最新指标里取出各项读数，单位与 AlertMetric.Unit 一致；读不到的指标不在字典里
struct AlertReadings {
    var values: [AlertMetric: Double] = [:]

    subscript(metric: AlertMetric) -> Double? { values[metric] }

    init(values: [AlertMetric: Double]) {
        self.values = values
    }

    @MainActor
    init(store: MetricsStore) {
        var values: [AlertMetric: Double] = [:]
        if let cpu = store.cpu { values[.cpuLoad] = cpu.total * 100 }
        if let gpu = store.gpu { values[.gpuLoad] = gpu.utilization * 100 }
        for metric in AlertMetric.allCases {
            if let group = metric.temperatureGroup, let summary = store.sensors?.temperature(group) {
                values[metric] = summary.maximum
            }
        }
        if let memory = store.memory {
            values[.memoryUsage] = memory.usedFraction * 100
            values[.memoryPressure] = switch memory.pressure {
            case .normal: 0
            case .warning: 1
            case .critical: 2
            }
            values[.swapUsed] = Double(memory.swapUsed) / 1_073_741_824
        }
        // 与访达一致按 1000 进位
        if let disk = store.disk { values[.diskFree] = Double(disk.available) / 1_000_000_000 }
        // 速率与菜单栏一致按 1024 进位
        if let activity = store.diskActivity {
            values[.diskRead] = activity.readRate / 1_048_576
            values[.diskWrite] = activity.writeRate / 1_048_576
        }
        if let network = store.network {
            values[.networkUpload] = network.uploadBytesPerSecond / 1_048_576
            values[.networkDownload] = network.downloadBytesPerSecond / 1_048_576
        }
        if let battery = store.battery { values[.batteryLevel] = battery.level * 100 }
        if let watts = store.power?.system { values[.systemPower] = watts }
        if let fan = store.fastestFan { values[.fanSpeed] = fan.current }
        self.values = values
    }
}

extension MetricsDemand {
    /// 打开的自定义提醒要用到的指标即使界面上没显示也要采
    mutating func include(_ rules: [CustomAlertRule]) {
        for rule in rules where rule.isEnabled {
            switch rule.metric {
            case .gpuLoad: gpu = true
            case .diskFree: disk = true
            case .diskRead, .diskWrite: diskActivity = true
            case .batteryLevel: battery = true
            case .systemPower: power = true
            case .fanSpeed: fans = true
            default:
                if let group = rule.metric.temperatureGroup { temperatures.insert(group) }
            }
        }
    }
}
