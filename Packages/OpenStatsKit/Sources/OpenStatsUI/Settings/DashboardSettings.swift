import AppKit
import Localization
import SwiftUI

/// 设置 · 监控大屏：开关、端口与当前地址；指标接口的令牌；远程设备
struct DashboardSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings

        SettingsGroup {
            GroupRow(showsDivider: false) {
                SettingRow(title: tr("启用监控大屏"), subtitle: tr("同一局域网里的设备（平板、旧电脑、电视的浏览器）打开下面的地址，即可实时查看本机监控，适合挂一块监控屏。只接受本机和局域网的访问，开关和端口不随云端设置同步")) {
                    DSToggle(isOn: Binding(get: { settings.dashboardEnabled },
                                           set: {
                                               settings.dashboardEnabled = $0
                                               model.dashboard.applySettings()
                                           }),
                             label: tr("启用监控大屏"))
                }
            }
            GroupRow {
                SettingRow(title: tr("端口")) {
                    SegmentedControl(selection: Binding(get: { settings.dashboardPort },
                                                        set: {
                                                            settings.dashboardPort = $0
                                                            model.dashboard.applySettings()
                                                        }),
                                     options: AppSettings.dashboardPortOptions.map { ($0, "\($0)") })
                        .frame(width: DS.Size.sidebarWidth)
                }
            }
            GroupRow {
                status
            }
        }

        DashboardTokenGroup()
        RemoteDevicesGroup()
    }

    @ViewBuilder private var status: some View {
        switch model.dashboard.availability {
        case .off:
            SettingRow(title: tr("状态")) {
                Text(tr("未开启"))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        case .starting:
            SettingRow(title: tr("状态")) {
                Text(tr("启动中…"))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        case .running(let port):
            SettingRow(title: tr("状态")) {
                VStack(alignment: .trailing, spacing: DS.Space.s1) {
                    Text(tr("服务运行中 · 端口 \(port)"))
                        .foregroundStyle(DS.Palette.success)
                    if let address = model.dashboard.address {
                        Text(address).font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
        case .failed(let port, let reason):
            SettingRow(title: tr("状态"), subtitle: reason) {
                Text(tr("端口 \(port) 启动失败"))
                    .foregroundStyle(DS.Palette.error)
            }
        }
    }
}

// MARK: - 指标接口

/// 指标接口：两个地址与访问令牌
private struct DashboardTokenGroup: View {
    @Environment(AppModel.self) private var model
    @State private var revealed = false
    @State private var confirmingReset = false

    var body: some View {
        let token = model.settings.dashboardToken
        let base = model.dashboard.address ?? "http://127.0.0.1:\(model.settings.dashboardPort)/"

        SettingsGroup(caption: tr("指标接口")) {
            GroupRow(showsDivider: false) {
                SettingRow(title: "JSON") {
                    Text(verbatim: base + "api/v1/snapshot").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }
            }
            GroupRow {
                SettingRow(title: "Prometheus") {
                    Text(verbatim: base + "metrics").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }
            }
            GroupRow {
                SettingRow(title: tr("访问令牌")) {
                    HStack(spacing: DS.Space.s2) {
                        if token.isEmpty {
                            Button(tr("生成")) { model.dashboard.resetToken() }
                                .buttonStyle(DSButtonStyle(kind: .primary))
                        } else {
                            Text(verbatim: revealed ? token : String(repeating: "•", count: 12))
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                            MiniIconButton(systemName: revealed ? "eye.slash" : "eye", help: revealed ? tr("隐藏") : tr("显示")) {
                                revealed.toggle()
                            }
                            Button(tr("拷贝")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(token, forType: .string)
                            }
                            .buttonStyle(DSButtonStyle(kind: .secondary))
                            Button(tr("重置…")) { confirmingReset = true }
                                .buttonStyle(DSButtonStyle(kind: .secondary))
                        }
                    }
                }
            }
        }
        .confirmationDialog(tr("重置访问令牌？"), isPresented: $confirmingReset, titleVisibility: .visible) {
            Button(tr("重置"), role: .destructive) { model.dashboard.resetToken() }
            Button(tr("取消"), role: .cancel) {}
        } message: {
            Text(tr("使用旧令牌的设备会立即无法读取。"))
        }
    }
}

// MARK: - 远程设备

/// 远程设备：添加、编辑、删除、测试连接；Bonjour 发现局域网里的 OpenStats
private struct RemoteDevicesGroup: View {
    @Environment(AppModel.self) private var model
    @State private var discovery = RemoteDiscovery()
    /// 正在编辑的设备：新添加时 id 是新的
    @State private var draft: RemoteDraft?
    @State private var resolving: String?

    var body: some View {
        let remote = model.remote
        let devices = remote.devices

        SettingsGroup(caption: tr("远程设备")) {
            ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                GroupRow(showsDivider: index > 0) {
                    deviceRow(device, remote: remote)
                }
            }
            if let draft {
                GroupRow(showsDivider: !devices.isEmpty) {
                    RemoteDeviceForm(draft: Binding(get: { draft }, set: { self.draft = $0 }), onCancel: { self.draft = nil }) { device in
                        if devices.contains(where: { $0.id == device.id }) {
                            remote.update(device)
                        } else {
                            remote.add(device)
                        }
                        self.draft = nil
                    }
                }
            } else {
                GroupRow(showsDivider: !devices.isEmpty) {
                    HStack {
                        if devices.isEmpty {
                            Text(tr("还没有远程设备")).dsFont(.sm).foregroundStyle(DS.Palette.textSecondary)
                        }
                        Spacer()
                        Button(tr("添加设备")) { draft = RemoteDraft() }
                            .buttonStyle(DSButtonStyle(kind: .primary))
                    }
                }
            }
        }
        .task { await remote.watch() }
        .onAppear { discovery.start() }
        .onDisappear { discovery.stop() }

        let known = Set(devices.map(\.name))
        let found = discovery.services.filter { !known.contains($0.name) }
        if !found.isEmpty {
            SettingsGroup(caption: tr("局域网中发现")) {
                ForEach(Array(found.enumerated()), id: \.element.id) { index, service in
                    GroupRow(showsDivider: index > 0) {
                        SettingRow(title: service.name, icon: "desktopcomputer") {
                            if resolving == service.name {
                                ProgressView().controlSize(.small)
                            } else {
                                Button(tr("添加")) { add(service) }
                                    .buttonStyle(DSButtonStyle(kind: .secondary))
                                    .disabled(draft != nil)
                            }
                        }
                    }
                }
            }
        }
    }

    private func deviceRow(_ device: RemoteDevice, remote: RemoteMonitor) -> some View {
        let state = remote.state(for: device)
        let status = remote.testResults[device.id] ?? state.status
        return SettingRow(title: device.name, subtitle: device.address, icon: "desktopcomputer") {
            HStack(spacing: DS.Space.s2) {
                if remote.testing.contains(device.id) {
                    ProgressView().controlSize(.small)
                } else {
                    StatusBadge(text: status.title, tone: status.tone)
                        .help(offlineReason(status) ?? "")
                }
                Button(tr("测试")) { remote.test(device) }
                    .buttonStyle(DSButtonStyle(kind: .secondary))
                    .disabled(remote.testing.contains(device.id))
                Button(tr("编辑")) { draft = RemoteDraft(device) }
                    .buttonStyle(DSButtonStyle(kind: .secondary))
                    .disabled(draft != nil)
                MiniIconButton(systemName: "trash", help: tr("删除")) { remote.remove(device) }
            }
        }
    }

    private func offlineReason(_ status: RemoteStatus) -> String? {
        if case .offline(let reason) = status { return reason }
        return nil
    }

    /// 发现的服务先解析成 IPv4 地址，再填进添加表单，令牌由用户填
    private func add(_ service: RemoteDiscovery.Service) {
        resolving = service.name
        Task {
            let resolved = await RemoteDiscovery.resolve(service.endpoint)
            resolving = nil
            var draft = RemoteDraft()
            draft.name = service.name
            if let resolved {
                draft.address = RemoteDevice(name: "", host: resolved.host, port: resolved.port, token: "").address
            }
            self.draft = draft
        }
    }
}

/// 添加 / 编辑表单的内容
struct RemoteDraft: Equatable {
    var id = UUID()
    var name = ""
    var address = ""
    var token = ""

    init() {}

    init(_ device: RemoteDevice) {
        id = device.id
        name = device.name
        address = device.address
        token = device.token
    }

    /// 纯函数：表单内容转成设备；地址不合法返回 nil。名称留空时用地址
    func device() -> RemoteDevice? {
        guard let parsed = RemoteDevice.parseAddress(address) else { return nil }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return RemoteDevice(id: id, name: trimmedName.isEmpty ? parsed.host : trimmedName, host: parsed.host, port: parsed.port,
                            token: token.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

private struct RemoteDeviceForm: View {
    @Binding var draft: RemoteDraft
    let onCancel: () -> Void
    let onSave: (RemoteDevice) -> Void
    @State private var probing = false
    @State private var probeResult: RemoteStatus?

    var body: some View {
        let device = draft.device()

        VStack(alignment: .leading, spacing: DS.Space.s2) {
            field(tr("名称"), text: $draft.name, placeholder: "Mac mini")
            field(tr("地址"), text: $draft.address, placeholder: "192.168.1.5:8790")
            field(tr("令牌"), text: $draft.token, placeholder: "")
            if !draft.address.isEmpty, device == nil {
                Text(tr("地址格式不对")).dsFont(.xs).foregroundStyle(DS.Palette.error)
            }
            HStack(spacing: DS.Space.s2) {
                if probing {
                    ProgressView().controlSize(.small)
                } else if let probeResult {
                    StatusBadge(text: probeResult.title, tone: probeResult.tone)
                        .help({ if case .offline(let reason) = probeResult { reason } else { "" } }())
                }
                Spacer()
                Button(tr("测试连接")) { probe(device) }
                    .buttonStyle(DSButtonStyle(kind: .secondary))
                    .disabled(device == nil || probing)
                Button(tr("取消"), action: onCancel)
                    .buttonStyle(DSButtonStyle(kind: .secondary))
                Button(tr("保存")) { if let device { onSave(device) } }
                    .buttonStyle(DSButtonStyle(kind: .primary))
                    .disabled(device == nil)
            }
        }
        .onChange(of: draft) { probeResult = nil }
    }

    private func probe(_ device: RemoteDevice?) {
        guard let device else { return }
        probing = true
        Task {
            probeResult = await RemoteMonitor.probe(host: device.host, port: device.port, token: device.token)
            probing = false
        }
    }

    private func field(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: DS.Space.s3) {
            Text(title).dsFont(.sm, weight: .medium).foregroundStyle(DS.Palette.textPrimary)
                .frame(width: DS.Size.valueColumn, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .dsFont(.sm)
                .padding(.horizontal, DS.Space.s2)
                .frame(height: DS.Size.controlHeight)
                .background(DS.Palette.elevated, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous).strokeBorder(DS.Palette.neutral300, lineWidth: DS.Size.stroke))
        }
    }
}
