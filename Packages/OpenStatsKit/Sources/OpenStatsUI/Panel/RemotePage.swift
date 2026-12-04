import Localization
import Metrics
import SMC
import SwiftUI

/// 远程设备：局域网里其他 OpenStats 的当前状态，每台一张卡片。设备在「设置 · 监控大屏」里添加
struct RemotePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let remote = model.remote
        let devices = remote.devices

        PageScroll {
            if devices.isEmpty {
                Card {
                    HStack {
                        Text(tr("还没有远程设备")).dsFont(.sm).foregroundStyle(DS.Palette.textSecondary)
                        Spacer()
                        Button(tr("添加设备")) { model.settings.panelTab = .settingsDashboard }
                            .buttonStyle(DSButtonStyle(kind: .primary))
                    }
                }
            } else {
                HStack {
                    Spacer()
                    Button(tr("管理设备")) { model.settings.panelTab = .settingsDashboard }
                        .buttonStyle(DSButtonStyle(kind: .secondary))
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: DS.Space.s3), GridItem(.flexible())], spacing: DS.Space.s3) {
                    ForEach(devices) { device in
                        RemoteDeviceCard(device: device, state: remote.state(for: device), fahrenheit: model.settings.useFahrenheit)
                    }
                }
            }
        }
        .task { await remote.watch() }
    }
}

/// 一台远程设备的卡片：名称、在线状态与主要读数；掉线后读数变淡，保留最后一次的数据
struct RemoteDeviceCard: View {
    let device: RemoteDevice
    let state: RemoteMonitor.DeviceState
    let fahrenheit: Bool

    var body: some View {
        let snapshot = state.snapshot
        let isLive = state.status == .online

        Card {
            HStack(spacing: DS.Space.s2) {
                Image(systemName: "desktopcomputer")
                    .dsFont(.sm, weight: .medium)
                    .foregroundStyle(DS.Palette.textSecondary)
                VStack(alignment: .leading, spacing: DS.Space.s1 / 2) {
                    Text(verbatim: device.name).dsFont(.sm, weight: .semibold).foregroundStyle(DS.Palette.textPrimary).lineLimit(1)
                    Text(verbatim: snapshot.map { "\($0.model) · \($0.osVersion)" } ?? device.address)
                        .dsFont(.xs).foregroundStyle(DS.Palette.textTertiary).lineLimit(1)
                }
                Spacer(minLength: DS.Space.s2)
                StatusBadge(text: state.status.title, tone: state.status.tone)
                    .help(statusDetail ?? "")
            }

            if let snapshot {
                VStack(spacing: DS.Space.s2) {
                    row("cpu", "CPU", snapshot.cpu.map { Format.percent($0.usage) },
                        tone: snapshot.cpu.map { Tone.forLoad($0.usage, normal: .neutral) } ?? .neutral)
                    row("memorychip", tr("内存"), snapshot.memory.map { "\(Format.percent($0.usage)) · \(Format.bytes($0.used)) / \(Format.bytes($0.total))" })
                    row("thermometer.medium", tr("温度"), snapshot.temperature(.cpu).map { Format.temperature($0.maximum, fahrenheit: fahrenheit) },
                        tone: snapshot.temperature(.cpu).map { Tone.forTemperatureText($0.maximum) } ?? .neutral)
                    row("network", tr("网络"), snapshot.network.map {
                        "↓ \(Format.menuBarRate($0.downloadBytesPerSecond))  ↑ \(Format.menuBarRate($0.uploadBytesPerSecond))"
                    })
                    if let battery = snapshot.battery {
                        row(battery.isCharging ? "battery.100.bolt" : "battery.75", tr("电池"),
                            Format.percent(battery.level) + (battery.isCharging ? " · " + tr("充电中") : ""))
                    }
                    row("clock", tr("开机时长"), snapshot.uptimeSeconds.map {
                        Format.uptime(since: Date(timeIntervalSince1970: snapshot.time - $0), now: Date(timeIntervalSince1970: snapshot.time))
                    })
                }
                .opacity(isLive ? 1 : 0.5)
            } else if let statusDetail {
                Text(statusDetail).dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
            }

            HStack {
                Text(verbatim: device.address)
                Spacer()
                if let lastUpdate = state.lastUpdate {
                    Text(tr("更新于 \(lastUpdate.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: L10n.locale)))"))
                }
            }
            .dsFont(.xs)
            .foregroundStyle(DS.Palette.textTertiary)
            .monospacedDigit()
        }
    }

    /// 离线的原因或令牌问题的说明，一句话
    private var statusDetail: String? {
        switch state.status {
        case .offline(let reason): reason
        case .unauthorized: tr("令牌不对，请在设置里更新这台设备的令牌")
        case .forbidden: tr("对方拒绝访问")
        case .incompatible: tr("对方的 OpenStats 版本不支持远程监控")
        case .connecting, .online: nil
        }
    }

    private func row(_ icon: String, _ title: String, _ value: String?, tone: Tone = .neutral) -> some View {
        HStack(spacing: DS.Space.s2) {
            Image(systemName: icon)
                .dsFont(.xs, weight: .medium)
                .foregroundStyle(DS.Palette.textTertiary)
                .frame(width: DS.Size.iconInline)
            Text(title).dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
            Spacer(minLength: DS.Space.s2)
            Text(verbatim: value ?? "—")
                .dsFont(.xs, weight: .medium)
                .foregroundStyle(tone == .neutral ? DS.Palette.textPrimary : tone.color)
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

/// 合并面板总览里的一行远程设备摘要：每台设备的名称、状态点与 CPU；点一下打开远程设备页
struct RemoteSummaryCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let remote = model.remote
        let devices = remote.devices
        if !devices.isEmpty {
            Card(padding: DS.Space.s3, spacing: DS.Space.s2) {
                Button {
                    model.openMainWindow(.remote)
                } label: {
                    HStack(spacing: DS.Space.s1) {
                        Image(systemName: "desktopcomputer").dsFont(.xs, weight: .semibold)
                        Text(tr("远程设备")).dsFont(.xs, weight: .semibold)
                        Spacer(minLength: DS.Space.s1)
                        Text(verbatim: "\(remote.onlineCount)/\(devices.count)").dsFont(.xs).monospacedDigit()
                    }
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                ForEach(devices) { device in
                    let state = remote.state(for: device)
                    HStack(spacing: DS.Space.s2) {
                        Circle().fill(state.status.tone.color).frame(width: DS.Space.s2, height: DS.Space.s2)
                        Text(verbatim: device.name).dsFont(.xs, weight: .medium).foregroundStyle(DS.Palette.textPrimary).lineLimit(1)
                        Spacer(minLength: DS.Space.s2)
                        Text(verbatim: summary(state))
                            .dsFont(.xs)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
            }
            .task { await remote.watch() }
        }
    }

    private func summary(_ state: RemoteMonitor.DeviceState) -> String {
        guard state.status == .online, let snapshot = state.snapshot else { return state.status.title }
        var parts: [String] = []
        if let cpu = snapshot.cpu { parts.append("CPU \(Format.percent(cpu.usage))") }
        if let memory = snapshot.memory { parts.append(tr("内存 \(Format.percent(memory.usage))")) }
        return parts.joined(separator: " · ")
    }
}
