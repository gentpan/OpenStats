import AppIntents
import OpenStatsUI

// 快捷指令：在主应用进程里执行，具体读数与操作由 OpenStatsUI 的 IntentBridge 完成。
// 标题等静态文字由系统按 Localizable.strings 翻译（en.lproj），结果文字已经按应用语言翻译过。

// MARK: - 读取

struct GetCPUUsageIntent: AppIntent {
    static let title: LocalizedStringResource = "获取 CPU 占用"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let reading = try await IntentBridge.cpuUsage()
        return .result(value: reading.value, dialog: "\(reading.text)")
    }
}

struct GetCPUTemperatureIntent: AppIntent {
    static let title: LocalizedStringResource = "获取 CPU 温度"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let reading = try await IntentBridge.cpuTemperature()
        return .result(value: reading.value, dialog: "\(reading.text)")
    }
}

struct GetMemoryUsageIntent: AppIntent {
    static let title: LocalizedStringResource = "获取内存占用"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let reading = try await IntentBridge.memory()
        return .result(value: reading.value, dialog: "\(reading.text)")
    }
}

struct GetDiskFreeIntent: AppIntent {
    static let title: LocalizedStringResource = "获取磁盘可用空间（GB）"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let reading = try await IntentBridge.diskFree()
        return .result(value: reading.value, dialog: "\(reading.text)")
    }
}

enum BatteryReadingOption: String, AppEnum {
    case level, health

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "电池数据"
    static let caseDisplayRepresentations: [BatteryReadingOption: DisplayRepresentation] = [
        .level: "电量",
        .health: "健康度",
    ]
}

struct GetBatteryIntent: AppIntent {
    static let title: LocalizedStringResource = "获取电池状态"

    @Parameter(title: "读取", default: .level)
    var reading: BatteryReadingOption

    static var parameterSummary: some ParameterSummary {
        Summary("获取电池\(\.$reading)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let result = try await IntentBridge.battery(health: reading == .health)
        return .result(value: result.value, dialog: "\(result.text)")
    }
}

struct GetNetworkSpeedIntent: AppIntent {
    static let title: LocalizedStringResource = "获取当前网速"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let reading = try await IntentBridge.networkSpeed()
        return .result(value: reading.text, dialog: "\(reading.text)")
    }
}

struct GetPublicIPIntent: AppIntent {
    static let title: LocalizedStringResource = "获取公网 IP"

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let address = try await IntentBridge.publicIP()
        return .result(value: address, dialog: "\(address)")
    }
}

// MARK: - 操作

enum KeepAwakeDurationOption: Int, AppEnum {
    case hour1 = 60, hours2 = 120, hours4 = 240, hours8 = 480, hours12 = 720, unlimited = 0

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "防休眠时长"
    static let caseDisplayRepresentations: [KeepAwakeDurationOption: DisplayRepresentation] = [
        .hour1: "1 小时",
        .hours2: "2 小时",
        .hours4: "4 小时",
        .hours8: "8 小时",
        .hours12: "12 小时",
        .unlimited: "不限",
    ]
}

struct TurnOnKeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "开启防休眠"

    /// 不填时沿用应用里上次选的时长
    @Parameter(title: "时长")
    var duration: KeepAwakeDurationOption?

    static var parameterSummary: some ParameterSummary {
        Summary("开启防休眠，时长\(\.$duration)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await IntentBridge.setKeepAwake(true, minutes: duration?.rawValue)
        return .result(dialog: "\(text)")
    }
}

struct TurnOffKeepAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "关闭防休眠"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await IntentBridge.setKeepAwake(false, minutes: nil)
        return .result(dialog: "\(text)")
    }
}

struct PurgeMemoryIntent: AppIntent {
    static let title: LocalizedStringResource = "释放内存"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await IntentBridge.purgeMemory()
        return .result(dialog: "\(text)")
    }
}

struct FlushDNSIntent: AppIntent {
    static let title: LocalizedStringResource = "刷新 DNS 缓存"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await IntentBridge.flushDNS()
        return .result(dialog: "\(text)")
    }
}

enum FanModeOption: String, AppEnum {
    case automatic, cooling, maximum

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "风扇模式"
    static let caseDisplayRepresentations: [FanModeOption: DisplayRepresentation] = [
        .automatic: "自动",
        .cooling: "降温",
        .maximum: "强冷",
    ]
}

struct SetFanModeIntent: AppIntent {
    static let title: LocalizedStringResource = "切换风扇模式"

    @Parameter(title: "模式", default: .automatic)
    var mode: FanModeOption

    static var parameterSummary: some ParameterSummary {
        Summary("把风扇切换到\(\.$mode)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = try await IntentBridge.setFanMode(mode.rawValue)
        return .result(dialog: "\(text)")
    }
}

/// 原始值与 PanelTab 一致
enum PageOption: String, AppEnum {
    case overview, system, history, cpu, gpu, memory, disk, network, thermal, battery, processes, keepAwake, cleaner, uninstaller, startupItems
    case settingsGeneral

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "页面"
    static let caseDisplayRepresentations: [PageOption: DisplayRepresentation] = [
        .overview: "仪表盘",
        .system: "本机信息",
        .history: "历史",
        .cpu: "CPU",
        .gpu: "GPU",
        .memory: "内存",
        .disk: "磁盘",
        .network: "网络",
        .thermal: "温度与风扇",
        .battery: "电池",
        .processes: "进程",
        .keepAwake: "防休眠",
        .cleaner: "清理",
        .uninstaller: "卸载应用",
        .startupItems: "启动项",
        .settingsGeneral: "设置",
    ]
}

struct OpenPageIntent: AppIntent {
    static let title: LocalizedStringResource = "打开 OpenStats 页面"
    static let openAppWhenRun = true

    @Parameter(title: "页面")
    var page: PageOption?

    static var parameterSummary: some ParameterSummary {
        Summary("打开\(\.$page)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentBridge.openPage(page?.rawValue)
        return .result()
    }
}

// MARK: - 快捷指令应用与聚焦搜索里直接出现的项目（系统上限 10 个）

struct OpenStatsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GetCPUUsageIntent(), phrases: ["用 \(.applicationName) 查看 CPU 占用"],
                    shortTitle: "CPU 占用", systemImageName: "cpu")
        AppShortcut(intent: GetCPUTemperatureIntent(), phrases: ["用 \(.applicationName) 查看 CPU 温度"],
                    shortTitle: "CPU 温度", systemImageName: "thermometer.medium")
        AppShortcut(intent: GetMemoryUsageIntent(), phrases: ["用 \(.applicationName) 查看内存占用"],
                    shortTitle: "内存占用", systemImageName: "memorychip")
        AppShortcut(intent: GetDiskFreeIntent(), phrases: ["用 \(.applicationName) 查看磁盘空间"],
                    shortTitle: "磁盘可用空间", systemImageName: "internaldrive")
        AppShortcut(intent: GetBatteryIntent(), phrases: ["用 \(.applicationName) 查看电池"],
                    shortTitle: "电池状态", systemImageName: "battery.75")
        AppShortcut(intent: GetNetworkSpeedIntent(), phrases: ["用 \(.applicationName) 查看网速"],
                    shortTitle: "当前网速", systemImageName: "arrow.up.arrow.down")
        AppShortcut(intent: GetPublicIPIntent(), phrases: ["用 \(.applicationName) 查看公网 IP"],
                    shortTitle: "公网 IP", systemImageName: "globe")
        AppShortcut(intent: TurnOnKeepAwakeIntent(), phrases: ["用 \(.applicationName) 开启防休眠"],
                    shortTitle: "开启防休眠", systemImageName: "cup.and.saucer.fill")
        AppShortcut(intent: TurnOffKeepAwakeIntent(), phrases: ["用 \(.applicationName) 关闭防休眠"],
                    shortTitle: "关闭防休眠", systemImageName: "cup.and.saucer")
        AppShortcut(intent: PurgeMemoryIntent(), phrases: ["用 \(.applicationName) 释放内存"],
                    shortTitle: "释放内存", systemImageName: "memorychip.fill")
    }
}
