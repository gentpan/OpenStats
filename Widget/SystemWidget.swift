import AppIntents
import Localization
import Metrics
import SwiftUI
import WidgetKit

// “系统概览”：可在编辑小组件时选择显示哪些指标

struct SystemOverviewConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "系统概览"

    @Parameter(title: "CPU", default: true)
    var cpu: Bool

    @Parameter(title: "内存", default: true)
    var memory: Bool

    @Parameter(title: "磁盘", default: true)
    var disk: Bool

    @Parameter(title: "电池", default: true)
    var battery: Bool

    @Parameter(title: "CPU 温度", default: false)
    var temperature: Bool

    init() {}

    var selected: Set<OverviewMetric> {
        var set = Set<OverviewMetric>()
        if cpu { set.insert(.cpu) }
        if memory { set.insert(.memory) }
        if disk { set.insert(.disk) }
        if battery { set.insert(.battery) }
        if temperature { set.insert(.temperature) }
        return set
    }
}

struct SystemEntry: TimelineEntry {
    let date: Date
    var selected = Set(OverviewMetric.defaults)
    let cpu: Double?
    let memory: Double?
    let memoryPressure: MemoryPressure?
    let disk: Double?
    let diskFree: UInt64?
    let battery: Double?
    let charging: Bool
    var temperature: Double?
    var fahrenheit = false

    static let placeholder = SystemEntry(date: .now, cpu: 0.18, memory: 0.62, memoryPressure: .normal,
                                         disk: 0.41, diskFree: 1_200_000_000_000, battery: 0.86, charging: false, temperature: 52)
}

struct SystemProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SystemEntry { .placeholder }

    func snapshot(for configuration: SystemOverviewConfiguration, in context: Context) async -> SystemEntry {
        var entry = context.isPreview ? .placeholder : Self.read()
        entry.selected = configuration.selected
        return entry
    }

    func timeline(for configuration: SystemOverviewConfiguration, in context: Context) async -> Timeline<SystemEntry> {
        var entry = Self.read()
        entry.selected = configuration.selected
        return Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(15 * 60)))
    }

    static func read() -> SystemEntry {
        let shared = WidgetShare.read()
        WidgetLanguage.configure(shared)
        let memory = MemorySampler().sample()
        let disk = DiskSampler.sample()
        let battery = BatterySampler.sample()
        let fresh = shared?.hasFreshMetrics() == true
        return SystemEntry(date: .now, cpu: cpuUsage(), memory: memory?.usedFraction, memoryPressure: memory?.pressure,
                           disk: disk?.usedFraction, diskFree: disk?.available,
                           battery: battery?.level, charging: battery?.isCharging ?? false,
                           temperature: fresh ? shared?.cpuTemperature : nil, fahrenheit: shared?.useFahrenheit ?? false)
    }

    private static let ticksKey = "cpuTicks"

    /// 与上次刷新之间的平均 CPU 占用：每次刷新记下整机累计的 CPU 时钟，相减即可，不用停下来等。
    /// 第一次刷新、重启之后或离上次太近时没法相减，退回间隔半秒的两次采样
    private static func cpuUsage() -> Double? {
        let defaults = UserDefaults.standard
        let current = CPUTicks.read()
        defer {
            if let current, let data = try? JSONEncoder().encode(current) { defaults.set(data, forKey: ticksKey) }
        }
        if let current, let data = defaults.data(forKey: ticksKey),
           let previous = try? JSONDecoder().decode(CPUTicks.self, from: data),
           let usage = current.usage(since: previous) {
            return usage
        }
        var sampler = CPUSampler()
        _ = sampler.sample()
        Thread.sleep(forTimeInterval: 0.5)
        return sampler.sample()?.total
    }
}

struct SystemWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SystemEntry

    var body: some View {
        Group {
            switch family {
            case .systemMedium: medium
            default: small
            }
        }
        .widgetBackground()
    }

    private func metrics(limit: Int) -> [OverviewMetric] {
        OverviewMetric.visible(entry.selected, hasBattery: entry.battery != nil, limit: limit)
    }

    private var small: some View {
        let items = metrics(limit: OverviewMetric.smallLimit)
        return VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(symbol: "waveform.path.ecg", title: "OpenStats", date: entry.date)
            HStack {
                ForEach(Array(items.prefix(2).enumerated()), id: \.offset) { index, metric in
                    if index > 0 { Spacer() }
                    gauge(metric, size: 48)
                }
            }
            if items.count > 2 { bar(items[2]) }
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(symbol: "waveform.path.ecg", title: "OpenStats", date: entry.date)
            HStack {
                ForEach(Array(metrics(limit: OverviewMetric.mediumLimit).enumerated()), id: \.offset) { index, metric in
                    if index > 0 { Spacer() }
                    gauge(metric, size: 56)
                }
            }
            if entry.selected.contains(.disk), let free = entry.diskFree {
                Text(tr("磁盘可用 \(ByteCountFormatter.string(fromByteCount: Int64(free), countStyle: .file))"))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.textSecondary)
            }
        }
    }

    private func title(_ metric: OverviewMetric) -> String {
        switch metric {
        case .cpu: "CPU"
        case .memory: tr("内存")
        case .disk: tr("磁盘")
        case .battery: entry.charging ? tr("充电中") : tr("电池")
        case .temperature: tr("温度")
        }
    }

    private func gauge(_ metric: OverviewMetric, size: CGFloat) -> Gauge {
        switch metric {
        case .cpu: Gauge(title: title(metric), value: entry.cpu, size: size)
        case .memory: Gauge(title: title(metric), value: entry.memory, color: pressureColor, size: size)
        case .disk: Gauge(title: title(metric), value: entry.disk, size: size)
        case .battery:
            Gauge(title: title(metric), value: entry.battery, color: Palette.battery(entry.battery ?? 1), size: size)
        case .temperature:
            Gauge(title: title(metric), value: entry.temperature.map(OverviewMetric.temperatureFraction),
                  text: temperatureText, color: Palette.temperature(entry.temperature ?? 0), size: size)
        }
    }

    @ViewBuilder
    private func bar(_ metric: OverviewMetric) -> some View {
        switch metric {
        case .cpu: BarRow(title: title(metric), value: entry.cpu, detail: percent(entry.cpu))
        case .memory: BarRow(title: title(metric), value: entry.memory, detail: percent(entry.memory), color: pressureColor)
        case .disk: BarRow(title: title(metric), value: entry.disk, detail: percent(entry.disk))
        case .battery:
            BarRow(title: title(metric), value: entry.battery, detail: percent(entry.battery), color: Palette.battery(entry.battery ?? 1))
        case .temperature:
            BarRow(title: title(metric), value: entry.temperature.map(OverviewMetric.temperatureFraction),
                   detail: temperatureText, color: Palette.temperature(entry.temperature ?? 0))
        }
    }

    private var temperatureText: String {
        entry.temperature.map { Format.temperature($0, fahrenheit: entry.fahrenheit) } ?? "—"
    }

    private var pressureColor: Color {
        switch entry.memoryPressure {
        case .critical: Palette.error
        case .warning: Palette.warning
        default: Palette.primary
        }
    }
}

struct SystemWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKind.system, intent: SystemOverviewConfiguration.self, provider: SystemProvider()) { entry in
            SystemWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("系统概览"))
        .description(tr("CPU、内存、磁盘与电池。每隔几分钟刷新一次。"))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
