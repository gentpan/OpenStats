import Localization
import Metrics
import SwiftUI
import WidgetKit

// 温度与风扇：沙盒里打不开 SMC，全部来自主应用写的快照；主应用没在运行时显示为空

struct ThermalEntry: TimelineEntry {
    let date: Date
    let cpu: Double?
    let gpu: Double?
    let fans: [WidgetSnapshot.Fan]
    let fanMode: String?
    let fahrenheit: Bool

    static let placeholder = ThermalEntry(date: .now, cpu: 58, gpu: 49,
                                          fans: [.init(current: 2_300, minimum: 1_200, maximum: 5_800)],
                                          fanMode: "automatic", fahrenheit: false)
}

struct ThermalProvider: TimelineProvider {
    func placeholder(in context: Context) -> ThermalEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (ThermalEntry) -> Void) {
        completion(context.isPreview ? .placeholder : Self.read())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ThermalEntry>) -> Void) {
        let entry = Self.read()
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(5 * 60))))
    }

    static func read() -> ThermalEntry {
        let shared = WidgetShare.read()
        WidgetLanguage.configure(shared)
        guard let shared, shared.hasFreshMetrics() else {
            return ThermalEntry(date: .now, cpu: nil, gpu: nil, fans: [], fanMode: nil, fahrenheit: shared?.useFahrenheit ?? false)
        }
        return ThermalEntry(date: .now, cpu: shared.cpuTemperature, gpu: shared.gpuTemperature, fans: shared.fans,
                            fanMode: shared.fanMode, fahrenheit: shared.useFahrenheit)
    }
}

struct ThermalWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ThermalEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(symbol: "fan", title: tr("温度与风扇"), date: entry.date)
            if family == .systemMedium {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        temperature("CPU", entry.cpu)
                        temperature("GPU", entry.gpu)
                    }
                    .fixedSize()
                    VStack(alignment: .leading, spacing: 8) {
                        if let mode = modeTitle {
                            Text(tr("风扇 · \(mode)")).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        }
                        ForEach(Array(entry.fans.prefix(2).enumerated()), id: \.offset) { index, fan in
                            BarRow(title: entry.fans.count > 1 ? tr("风扇 \(index + 1)") : tr("风扇"),
                                   value: fraction(fan), detail: Format.rpm(fan.current), color: Palette.primary)
                        }
                    }
                }
            } else {
                HStack {
                    temperature("CPU", entry.cpu)
                    Spacer(minLength: 4)
                    temperature("GPU", entry.gpu)
                }
                if let fan = entry.fans.first {
                    BarRow(title: tr("风扇"), value: fraction(fan), detail: Format.rpm(fan.current), color: Palette.primary)
                }
            }
            Spacer(minLength: 0)
        }
        .widgetBackground()
    }

    private func temperature(_ title: String, _ celsius: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
            Text(celsius.map { Format.temperature($0, fahrenheit: entry.fahrenheit) } ?? "—")
                .font(.system(size: 22, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(celsius.map(Palette.temperature) ?? Palette.textPrimary)
        }
    }

    private func fraction(_ fan: WidgetSnapshot.Fan) -> Double {
        guard fan.maximum > 0 else { return 0 }
        return fan.current / fan.maximum
    }

    private var modeTitle: String? {
        switch entry.fanMode {
        case "automatic": tr("自动")
        case "cooling": tr("降温")
        case "maximum": tr("强冷")
        case "custom": tr("自定义")
        default: nil
        }
    }
}

struct ThermalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.thermal, provider: ThermalProvider()) { entry in
            ThermalWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("温度与风扇"))
        .description(tr("CPU、GPU 温度与风扇转速"))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
