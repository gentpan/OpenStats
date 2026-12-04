import Localization
import Metrics
import SMC
import SwiftUI

/// 菜单栏设置里个别项目自己的选项：传感器温度选哪些传感器，Wi-Fi 是否显示信号强度
struct MenuBarItemOptions: View {
    let item: MenuBarItem

    var body: some View {
        switch item {
        case .sensors: MenuBarSensorPicker()
        case .wifi: WiFiSignalOption()
        default: EmptyView()
        }
    }
}

private struct WiFiSignalOption: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        HStack(spacing: DS.Space.s3) {
            Text(tr("信号强度"))
                .dsFont(.xs)
                .foregroundStyle(DS.Palette.textSecondary)
                .fixedSize()
            DSToggle(isOn: $settings.wifiShowsSignal, label: tr("信号强度"))
            Spacer(minLength: 0)
            if model.location.state != .authorized {
                Text(tr("网络名称"))
                    .dsFont(.xs)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize()
                WiFiNameAccessButton()
            }
        }
        .padding(.leading, DS.Size.iconStandalone + DS.Space.s3)
    }
}

/// 按分组列出这台 Mac 上的温度传感器：每组可以整组显示（最高或平均），也可以展开挑单个传感器；
/// 已选的按顺序排在最上面，右键可以前后移动
private struct MenuBarSensorPicker: View {
    @Environment(AppModel.self) private var model
    @State private var available: [TemperatureGroup: [String]] = [:]
    @State private var expanded: Set<TemperatureGroup> = []

    var body: some View {
        let settings = model.settings
        VStack(alignment: .leading, spacing: DS.Space.s2) {
            row(title: tr("已选")) {
                if settings.menuBarSensors.isEmpty {
                    Text(verbatim: "—").dsFont(.xs).foregroundStyle(DS.Palette.textTertiary)
                }
                ForEach(Array(settings.menuBarSensors.enumerated()), id: \.element) { index, source in
                    SensorChip(title: chipTitle(source), isOn: true, symbol: "xmark") { settings.setMenuBarSensor(source, false) }
                        .contextMenu {
                            Button(tr("前移")) { settings.moveMenuBarSensor(source, by: -1) }
                                .disabled(index == 0)
                            Button(tr("后移")) { settings.moveMenuBarSensor(source, by: 1) }
                                .disabled(index == settings.menuBarSensors.count - 1)
                        }
                }
            }
            ForEach(groups, id: \.self) { group in
                row(title: group.title) {
                    toggleChip(.group(group), title: tr("整组"))
                    let keys = available[group] ?? []
                    if !keys.isEmpty {
                        let open = expanded.contains(group)
                        SensorChip(title: tr("单个传感器（\(keys.count)）"), isOn: false, symbol: open ? "chevron.up" : "chevron.down") {
                            if open { expanded.remove(group) } else { expanded.insert(group) }
                        }
                        if open {
                            ForEach(keys, id: \.self) { key in toggleChip(.smc(key), title: key) }
                        }
                    }
                }
            }
            row(title: "SSD") {
                toggleChip(.ssd, title: tr("整组"))
            }
        }
        .padding(.leading, DS.Size.iconStandalone + DS.Space.s3)
        .task { available = await model.hub.availableSensorKeys() }
    }

    /// 有传感器的分组；还没读到列表时先列出全部分组，整组选项照样能选
    private var groups: [TemperatureGroup] {
        available.isEmpty ? TemperatureGroup.allCases : TemperatureGroup.allCases.filter { available[$0]?.isEmpty == false }
    }

    private func chipTitle(_ source: SensorSource) -> String {
        switch source {
        case let .group(group): group.title
        case let .smc(key): TemperatureCatalog.group(for: key).map { "\($0.title) · \(key)" } ?? key
        case .ssd: "SSD"
        }
    }

    private func toggleChip(_ source: SensorSource, title: String) -> some View {
        let settings = model.settings
        let isOn = settings.isMenuBarSensor(source)
        return SensorChip(title: title, isOn: isOn) { settings.setMenuBarSensor(source, !isOn) }
    }

    private func row<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s3) {
            Text(title)
                .dsFont(.xs)
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: DS.Space.s16 + DS.Space.s4, alignment: .leading)
            FlowLayout(spacing: DS.Space.s1) { content() }
        }
    }
}

private struct SensorChip: View {
    let title: String
    let isOn: Bool
    var symbol: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Space.s1) {
                Image(systemName: symbol ?? (isOn ? "checkmark" : "plus"))
                    .font(.system(size: DS.TextSize.xs.rawValue - DS.Space.s1 / 2, weight: .bold))
                Text(title).dsFont(.xs, weight: .medium)
            }
            .foregroundStyle(isOn ? DS.Palette.primary : DS.Palette.textSecondary)
            .padding(.horizontal, DS.Space.s2)
            .frame(height: DS.Size.segmentHeight)
            .background(isOn ? DS.Palette.primary.opacity(0.12) : hovering ? DS.Palette.surfaceHover : .clear,
                        in: BadgeShape())
            .overlay(BadgeShape()
                .strokeBorder(isOn ? DS.Palette.primary.opacity(0.4) : DS.Palette.border, lineWidth: DS.Size.stroke))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
