import Localization
import Metrics
import SwiftUI
import WidgetKit

// 电池与蓝牙设备：本机电池自己读；蓝牙设备电量要起 system_profiler，沙盒里不行，来自主应用写的快照

struct BatteryEntry: TimelineEntry {
    let date: Date
    let level: Double?
    let charging: Bool
    let health: Double?
    let devices: [WidgetSnapshot.Device]

    static let placeholder = BatteryEntry(date: .now, level: 0.82, charging: false, health: 0.94, devices: [
        .init(name: "AirPods Pro", kind: "headphones", levels: [.init(label: "L", percent: 70), .init(label: "R", percent: 75)]),
        .init(name: "Magic Mouse", kind: "mouse", levels: [.init(label: "", percent: 46)]),
    ])
}

struct BatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteryEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
        completion(context.isPreview ? .placeholder : Self.read())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        let entry = Self.read()
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(15 * 60))))
    }

    static func read() -> BatteryEntry {
        let shared = WidgetShare.read()
        WidgetLanguage.configure(shared)
        let battery = BatterySampler.sample()
        // 蓝牙电量变化慢，主应用每 5 分钟读一次；快照读数过期说明主应用没在运行，不再显示旧数据
        let devices = shared?.hasFreshMetrics() == true ? (shared?.bluetooth ?? []) : []
        return BatteryEntry(date: .now, level: battery?.level, charging: battery?.isCharging ?? false,
                            health: battery?.health, devices: devices.filter { $0.lowest != nil })
    }
}

struct BatteryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BatteryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(symbol: entry.charging ? "battery.100.bolt" : "battery.75", title: tr("电池"), date: entry.date)
            if family == .systemMedium {
                HStack(alignment: .top, spacing: 16) {
                    if entry.level != nil { macGauge(size: 64) }
                    devices(limit: entry.level == nil ? 4 : 3)
                }
            } else if entry.level != nil {
                HStack(alignment: .top, spacing: 10) {
                    macGauge(size: 48)
                    Spacer(minLength: 0)
                }
                devices(limit: 1)
            } else {
                devices(limit: 2)
            }
            Spacer(minLength: 0)
        }
        .widgetBackground()
    }

    private func macGauge(size: CGFloat) -> some View {
        Gauge(title: entry.charging ? tr("充电中") : (entry.health.map { tr("健康度 \(percent($0))") } ?? tr("本机")),
              value: entry.level, color: Palette.battery(entry.level ?? 1), size: size)
    }

    private func devices(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(entry.devices.prefix(limit).enumerated()), id: \.offset) { _, device in
                let lowest = Double(device.lowest ?? 0) / 100
                BarRow(title: device.name, value: lowest, detail: levelText(device), color: Palette.battery(lowest))
            }
        }
    }

    /// 耳机分左右耳、充电盒：“L 70% R 75%”；单块电池只显示百分比
    private func levelText(_ device: WidgetSnapshot.Device) -> String {
        if device.levels.count == 1 { return "\(device.levels[0].percent)%" }
        return device.levels.map { "\($0.label) \($0.percent)%" }.joined(separator: " ")
    }
}

struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.battery, provider: BatteryProvider()) { entry in
            BatteryWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("电池与蓝牙设备"))
        .description(tr("本机电池与蓝牙设备电量"))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
