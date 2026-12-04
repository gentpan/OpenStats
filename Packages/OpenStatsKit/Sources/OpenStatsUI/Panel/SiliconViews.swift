import Localization
import Metrics
import SwiftUI

// MARK: - 功率轨道

enum SiliconFormat {
    /// 进程估算功耗：1 W 以下用毫瓦，几乎为 0 时写 0
    static func processPower(_ watts: Double?) -> String {
        guard let watts else { return "—" }
        if watts < 0.0005 { return "0" }
        if watts < 1 { return "\(Int((watts * 1000).rounded())) mW" }
        return Format.watts(watts)
    }

    /// 模块功耗：0.1 W 以下用毫瓦
    static func railPower(_ watts: Double) -> String {
        watts < 0.1 ? "\(Int((watts * 1000).rounded())) mW" : Format.watts(watts)
    }

    /// 功率轨道的平均窗口：比采样间隔长（新款芯片的计数器隔几分钟才刷新）时标出来
    static func window(_ seconds: TimeInterval?) -> String? {
        guard let seconds, seconds > 10 else { return nil }
        if seconds < 90 { return tr("近 \(Int(seconds.rounded())) 秒平均") }
        return tr("近 \(Int((seconds / 60).rounded())) 分钟平均")
    }
}

/// ANE、内存、媒体引擎三行；读不到的行不显示
struct RailRows: View {
    let power: PowerReading?
    /// 为真时读不到的行显示 “—”，GPU 详情里用来保持行数不变
    var showsMissing = false

    var body: some View {
        ForEach(Self.rows(power), id: \.label) { row in
            if let value = row.value {
                InfoRow(label: row.label, text: SiliconFormat.railPower(value))
            } else if showsMissing {
                InfoRow(label: row.label, text: "—")
            }
        }
    }

    static func rows(_ power: PowerReading?) -> [(label: String, value: Double?)] {
        [(tr("神经网络引擎"), power?.ane), (tr("内存"), power?.dram), (tr("媒体引擎"), power?.media)]
    }
}

/// GPU 详情里的“芯片功耗”：GPU 实时功耗与 ANE、内存、媒体引擎
struct ChipPowerSection: View {
    let power: PowerReading?

    var body: some View {
        SectionCard(title: PopoverSection.gpuPower.title,
                    trailing: { Text(verbatim: SiliconFormat.window(power?.railWindow) ?? "") }) {
            InfoRow(label: "GPU", text: power?.gpu.map(SiliconFormat.railPower) ?? "—")
            RailRows(power: power, showsMissing: true)
        }
    }
}

// MARK: - 按应用的 GPU 占用

struct GPUAppShare: Identifiable {
    let id: String
    let name: String
    let bundlePath: String?
    var utilization: Double
    var processCount: Int

    /// 同一应用的主进程与辅助进程合并
    @MainActor
    static func group(_ usage: [GPUProcessUsage]) -> [GPUAppShare] {
        var groups: [String: GPUAppShare] = [:]
        for process in usage {
            let key = process.appBundlePath ?? "pid-\(process.pid)"
            if var group = groups[key] {
                group.utilization += process.utilization
                group.processCount += 1
                groups[key] = group
            } else {
                let name = process.appBundlePath.map { AppNameCache.shared.name(forBundle: $0) } ?? process.name
                groups[key] = GPUAppShare(id: key, name: name, bundlePath: process.appBundlePath,
                                          utilization: process.utilization, processCount: 1)
            }
        }
        return groups.values.sorted { $0.utilization > $1.utilization }
    }
}

struct GPUAppsSection: View {
    let usage: [GPUProcessUsage]
    let rowCount: Int

    var body: some View {
        let apps = Array(GPUAppShare.group(usage).filter { $0.utilization >= 0.001 }.prefix(rowCount))
        SectionCard(title: PopoverSection.gpuApps.title) {
            if apps.isEmpty {
                Text(tr("暂无应用在使用 GPU")).dsFont(.xs).foregroundStyle(DS.Palette.textTertiary)
            }
            ForEach(apps) { app in
                VStack(spacing: DS.Space.s1) {
                    HStack(spacing: DS.Space.s2) {
                        AppIconCache.shared.image(bundlePath: app.bundlePath)
                            .resizable()
                            .frame(width: DS.Size.iconInline, height: DS.Size.iconInline)
                        Text(verbatim: app.name)
                            .dsFont(.xs, weight: .medium)
                            .foregroundStyle(DS.Palette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: DS.Space.s2)
                        Text(verbatim: Format.percent(min(1, app.utilization)))
                            .dsFont(.xs, weight: .medium)
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
                    ProgressTrack(fraction: min(1, app.utilization), color: DS.Palette.secondary, height: DS.Space.s1, showsTrack: false)
                        .padding(.leading, DS.Size.iconInline + DS.Space.s2)
                }
            }
        }
    }
}

// MARK: - 能量流向

struct EnergyFlowCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let power = model.store.power, let flow = EnergyFlow.compute(power) {
            Card {
                CardHeader(icon: "arrow.right.circle", title: tr("能量流向")) {
                    if let window = SiliconFormat.window(power.railWindow) { CardHeaderDetail(text: window) }
                }
                HStack(spacing: DS.Space.s2) {
                    if let adapter = flow.adapter {
                        FlowNode(icon: "powerplug", title: tr("电源输入"), value: Format.watts(adapter))
                        FlowArrow()
                    }
                    if let discharge = flow.batteryDischarge {
                        FlowNode(icon: "battery.75percent", title: tr("电池放电"), value: Format.watts(discharge))
                        FlowArrow()
                    }
                    FlowNode(icon: "laptopcomputer", title: tr("整机"), value: Format.watts(flow.system), emphasized: true)
                    if let charge = flow.batteryCharge {
                        FlowArrow()
                        FlowNode(icon: "battery.100percent.bolt", title: tr("电池充电"), value: Format.watts(charge))
                    }
                }
                WaterlineBar(segments: flow.consumers.map { ($0.watts, Self.color($0.kind)) }, total: flow.system, height: DS.Space.s3)
                FlowLayout(spacing: DS.Space.s3) {
                    ForEach(flow.consumers, id: \.kind) { part in
                        LegendItem(color: Self.color(part.kind), label: Self.title(part.kind), value: SiliconFormat.railPower(part.watts))
                    }
                }
            }
        }
    }

    static func title(_ kind: EnergyFlow.Consumer) -> String {
        switch kind {
        case .cpuAndOther: tr("CPU 及其他")
        case .gpu: "GPU"
        case .ane: tr("神经网络引擎")
        case .dram: tr("内存")
        case .media: tr("媒体引擎")
        }
    }

    static func color(_ kind: EnergyFlow.Consumer) -> Color {
        switch kind {
        case .cpuAndOther: DS.Palette.data
        case .gpu: DS.Palette.secondary
        case .ane: DS.Palette.warning
        case .dram: DS.Palette.success
        case .media: DS.Palette.dataSoft
        }
    }
}

private struct FlowNode: View {
    let icon: String
    let title: String
    let value: String
    var emphasized = false

    var body: some View {
        VStack(spacing: DS.Space.s1) {
            Label(title, systemImage: icon)
                .dsFont(.xs)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(1)
            UnitText(text: value, size: emphasized ? .lg : .base)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Space.s2)
        .background(DS.Palette.elevated, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
    }
}

private struct FlowArrow: View {
    var body: some View {
        Image(systemName: "arrow.right")
            .dsFont(.sm, weight: .semibold)
            .foregroundStyle(DS.Palette.textTertiary)
            .accessibilityHidden(true)
    }
}

// MARK: - 压力测试

struct StressTestCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var test = model.stressTest
        let samples = test.samples
        let fahrenheit = model.settings.useFahrenheit
        let capacity = test.length.rawValue + 1
        let maxFrequency = model.store.power?.clusterMaxFrequency[0]

        Card {
            CardHeader(icon: "flame", title: tr("压力测试")) {
                if test.isRunning, let last = samples.last {
                    CardHeaderDetail(text: tr("\(Int(last.elapsed.rounded())) / \(test.length.rawValue) 秒"))
                }
            }
            HStack(spacing: DS.Space.s3) {
                SegmentedControl(selection: $test.length, options: StressTestController.Length.allCases.map { ($0, $0.title) })
                    .disabled(test.isRunning)
                if test.isRunning {
                    Button(tr("停止")) { test.stop() }
                        .buttonStyle(DSButtonStyle(kind: .secondary))
                } else {
                    Button(tr("开始")) { test.start() }
                        .buttonStyle(DSButtonStyle(kind: .primary))
                }
            }
            if test.isRunning {
                ProgressTrack(fraction: min(1, (samples.last?.elapsed ?? 0) / Double(test.length.rawValue)), height: DS.Space.s1)
            }
            if !samples.isEmpty {
                HStack(alignment: .top, spacing: DS.Space.s3) {
                    StressChart(title: tr("CPU 温度"),
                                value: samples.last?.temperature.map { Format.temperature($0, fahrenheit: fahrenheit) },
                                values: samples.compactMap(\.temperature), capacity: capacity,
                                maxValue: max(DS.Thermal.scaleMax, samples.compactMap(\.temperature).max() ?? 0),
                                color: DS.Palette.error)
                    if Silicon.isAppleSilicon {
                        StressChart(title: tr("性能核频率"),
                                    value: samples.last?.frequency.map { Format.frequency(megahertz: $0) },
                                    values: samples.compactMap(\.frequency), capacity: capacity,
                                    maxValue: max(maxFrequency ?? 0, samples.compactMap(\.frequency).max() ?? 1),
                                    color: DS.Palette.data)
                    }
                    StressChart(title: tr("整机功耗"),
                                value: samples.last?.power.map(Format.watts),
                                values: samples.compactMap(\.power), capacity: capacity,
                                maxValue: max(10, (samples.compactMap(\.power).max() ?? 0) * 1.2),
                                color: DS.Palette.warning)
                }
            }
            if !test.isRunning, let summary = test.summary {
                HairlineDivider()
                HStack(alignment: .top, spacing: DS.Space.s3) {
                    InfoRow(label: tr("最高温度"),
                            text: summary.maxTemperature.map { Format.temperature($0, fahrenheit: fahrenheit) } ?? "—")
                    if Silicon.isAppleSilicon {
                        InfoRow(label: tr("平均频率"), text: summary.averageFrequency.map { Format.frequency(megahertz: $0) } ?? "—")
                    }
                    InfoRow(label: tr("平均功耗"), text: summary.averagePower.map(Format.watts) ?? "—")
                    InfoRow(label: tr("降频")) {
                        Text(summary.throttled ? tr("出现") : tr("未出现"))
                            .foregroundStyle(summary.throttled ? Tone.warning.color : DS.Palette.textPrimary)
                    }
                }
            }
        }
    }
}

private struct StressChart: View {
    let title: String
    let value: String?
    let values: [Double]
    let capacity: Int
    let maxValue: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s1) {
            InfoRow(label: title, text: value ?? "—")
            LineHistoryChart(values: values, capacity: capacity, maxValue: maxValue, color: color, height: DS.Size.tileChart)
        }
        .frame(maxWidth: .infinity)
    }
}
