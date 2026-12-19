import Foundation
import Localization
import Metrics
import Observation

public enum MenuBarItem: String, CaseIterable, Identifiable, Sendable {
    case cpu, memory, network, gpu, disk, temperature, fan, battery
    /// 任选的温度传感器（可以多个），见 AppSettings.menuBarSensors
    case sensors
    /// 当前 Wi-Fi 网络名
    case wifi

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: tr("内存")
        case .network: tr("网络")
        case .gpu: "GPU"
        case .disk: tr("磁盘")
        case .temperature: tr("CPU 温度")
        case .fan: tr("风扇转速")
        case .battery: tr("电池")
        case .sensors: tr("传感器温度")
        case .wifi: "Wi-Fi"
        }
    }

    var subtitle: String {
        switch self {
        case .cpu: tr("总占用")
        case .memory: tr("已用内存占比")
        case .network: tr("上传与下载速度、IP 地址、DNS")
        case .gpu: tr("GPU 占用")
        case .disk: tr("启动磁盘已用占比")
        case .temperature: tr("CPU 核心最高温度")
        case .fan: tr("转速最高的风扇")
        case .battery: tr("电量与充电状态；没有电池的 Mac 显示蓝牙设备电量")
        case .sensors: tr("选定传感器的温度")
        case .wifi: tr("当前 Wi-Fi 网络名")
        }
    }

    /// 菜单栏上方的小标签，统一三个大写字母
    var menuBarLabel: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "RAM"
        case .network: "NET"
        case .gpu: "GPU"
        case .disk: "SSD"
        case .temperature: "TMP"
        case .fan: "FAN"
        case .battery: "BAT"
        case .sensors: "TMP"
        case .wifi: "WIFI"
        }
    }

    /// 详情弹窗标题
    var popoverTitle: String {
        switch self {
        case .cpu: "CPU"
        case .memory: tr("内存")
        case .network: tr("网络")
        case .gpu: "GPU"
        case .disk: tr("磁盘")
        case .temperature: tr("温度")
        case .fan: tr("风扇")
        case .battery: tr("电池")
        case .sensors: tr("温度")
        case .wifi: tr("网络")
        }
    }

    /// 点击该项弹出的详情里可以显示的内容，按显示顺序排列
    var popoverSections: [PopoverSection] {
        switch self {
        case .cpu: [.cpuCores, .cpuHeatmap, .cpuClusters, .cpuLoadAverage, .cpuApps]
        case .memory: [.memoryWaterline, .memoryCompression, .memoryApps]
        case .network: [.networkHistory, .networkProbe, .networkInterface, .networkAddresses, .networkPurity, .networkDNS, .networkProcesses]
        case .gpu: Silicon.isAppleSilicon ? [.gpuHistory, .gpuDetails, .gpuPower, .gpuApps] : [.gpuHistory, .gpuDetails]
        case .disk: [.diskActivity, .diskHealth, .diskProcesses]
        case .temperature: [.thermalSensors, .thermalFans, .thermalPower]
        case .fan: [.thermalFans, .thermalSensors, .thermalPower]
        case .battery: [.batteryHistory, .batteryHealth, .batteryBluetooth]
        case .sensors: Self.temperature.popoverSections
        case .wifi: Self.network.popoverSections
        }
    }

    /// 与另一项共用同一个详情弹窗（区块开关也共用）：风扇、传感器用温度的，Wi-Fi 用网络的
    var popoverOwner: MenuBarItem? {
        switch self {
        case .fan, .sensors: .temperature
        case .wifi: .network
        default: nil
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "arrow.up.arrow.down"
        case .gpu: "square.3.layers.3d"
        case .disk: "internaldrive"
        case .temperature: "thermometer.medium"
        case .fan: "fan"
        case .battery: "battery.75"
        case .sensors: "sensor"
        case .wifi: "wifi"
        }
    }
}

/// 详情弹窗里可以单独隐藏的区块
public enum PopoverSection: String, CaseIterable, Identifiable, Sendable {
    case cpuHeatmap, cpuCores, cpuClusters, cpuLoadAverage, cpuApps
    case memoryWaterline, memoryCompression, memoryApps
    case networkHistory, networkProbe, networkInterface, networkAddresses, networkPurity, networkDNS, networkProcesses
    case gpuHistory, gpuDetails, gpuPower, gpuApps
    case diskActivity, diskHealth, diskProcesses
    case thermalSensors, thermalFans, thermalPower
    case batteryHistory, batteryHealth, batteryBluetooth

    public var id: String { rawValue }

    /// 弹窗默认不显示的区块（主窗口详情页始终显示），弹窗默认只留最常看的内容，不至于撑满一屏：
    /// CPU 留热力图与按应用汇总（本机不像服务器那样需要看 1/5/15 分钟负载）；内存留水位与按应用；
    /// 磁盘留读写速度与应用（SSD 健康已在顶部）；温度留温度与风扇。其余在设置里逐个打开。
    /// 网络弹窗的流量历史（含累计流量）、探测、接口、IP 纯净度、DNS 是常看的统计，全部默认显示
    static let hiddenByDefault: Set<PopoverSection> = [
        .cpuCores, .cpuClusters, .cpuLoadAverage,
        .memoryCompression,
        .diskHealth,
        .thermalPower,
    ]

    var title: String {
        switch self {
        case .cpuHeatmap: tr("核心热力图")
        case .cpuCores: tr("各核心占用")
        case .cpuClusters: tr("核心分工")
        case .cpuLoadAverage: tr("排队程度")
        case .cpuApps, .memoryApps: tr("按应用汇总")
        case .networkProcesses: tr("高占用进程")
        case .memoryWaterline: tr("内存水位")
        case .memoryCompression: tr("压缩与交换")
        case .networkHistory: tr("流量历史")
        case .networkProbe: tr("连接探测")
        case .networkInterface: tr("接口")
        case .networkAddresses: tr("IP 地址")
        case .networkPurity: tr("IP 纯净度")
        case .networkDNS: "DNS"
        case .gpuHistory: tr("使用历史")
        case .gpuDetails: tr("显卡信息")
        case .gpuPower: tr("芯片功耗")
        case .gpuApps: tr("GPU 占用最多的应用")
        case .diskActivity: tr("读写速度")
        case .diskHealth: tr("SSD 健康")
        case .diskProcesses: tr("读写最多的应用")
        case .thermalSensors: tr("温度")
        case .thermalFans: tr("风扇")
        case .thermalPower: tr("功耗")
        case .batteryHistory: tr("电量历史")
        case .batteryHealth: tr("电池健康")
        case .batteryBluetooth: tr("蓝牙设备")
        }
    }
}

/// 菜单栏布局
public enum MenuBarLayout: String, CaseIterable, Identifiable, Sendable {
    /// 每个指标一个图标，点击弹出该项详情
    case separate
    /// 所有指标合成一个图标，点击弹出完整面板
    case combined
    /// 只显示 OpenStats 标志，不画任何数值，点击弹出完整面板
    case iconOnly

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .separate: tr("每项独立")
        case .combined: tr("合并显示")
        case .iconOnly: tr("仅图标")
        }
    }
}

/// 连接探测的目标
public enum ProbeTarget: String, CaseIterable, Identifiable, Sendable {
    case cloudflare, google, aliyun, tencent, gateway

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .cloudflare: tr("Cloudflare（1.1.1.1）")
        case .google: tr("Google（8.8.8.8）")
        case .aliyun: tr("阿里云（223.5.5.5）")
        case .tencent: tr("腾讯（119.29.29.29）")
        case .gateway: tr("路由器（网关）")
        }
    }

    /// 网关地址随网络变化，由调用方传入
    func address(router: String?) -> String? {
        switch self {
        case .cloudflare: "1.1.1.1"
        case .google: "8.8.8.8"
        case .aliyun: "223.5.5.5"
        case .tencent: "119.29.29.29"
        case .gateway: router
        }
    }
}

/// 菜单栏风格：整体选一种套用到所有指标，个别指标可以单独指定（AppSettings.styleOverrides）；风格内部的排版保持一致
public enum MenuBarStyle: String, CaseIterable, Identifiable, Sendable {
    case stacked, stackedCenter, inline, icon, ring, pie, history, line, meter, dot

    public var id: String { rawValue }

    /// 温度、风扇没有百分比，图形类风格画不出来，只给文字类的三种
    static func options(for item: MenuBarItem) -> [MenuBarStyle] {
        switch item {
        case .temperature, .fan, .sensors, .wifi: [.stacked, .stackedCenter, .inline, .icon]
        default: allCases
        }
    }

    var title: String {
        switch self {
        case .stacked: tr("双行文字")
        case .stackedCenter: tr("双行居中")
        case .inline: tr("单行文字")
        case .icon: tr("图标")
        case .ring: tr("圆环")
        case .pie: tr("饼图")
        case .history: tr("柱状历史")
        case .line: tr("折线历史")
        case .meter: tr("电量条")
        case .dot: tr("状态圆点")
        }
    }

    var detail: String {
        switch self {
        case .stacked: tr("小标签在上、数值在下，两行靠右对齐，数值的右边不会跳")
        case .stackedCenter: tr("同双行文字，但两行各自居中；标签比数值宽时（风扇、温度）不会偏到一边")
        case .inline: tr("标签与数值同一行，最易读")
        case .icon: tr("用系统图标代替文字标签")
        case .ring: tr("圆环表示当前占用比例")
        case .pie: tr("饼图表示当前占用比例")
        case .history: tr("10 根柱子是最近 10 次采样（约 20 秒）的变化")
        case .line: tr("折线是最近 30 次采样（约 1 分钟）的走势")
        case .meter: tr("竖向电量条表示当前占用比例")
        case .dot: tr("绿色正常、橙色偏高（60% 以上）、红色很高（85% 以上）")
        }
    }
}

public enum NetworkMenuStyle: String, CaseIterable, Identifiable, Sendable {
    case dots, arrows, inline
    /// 双行，只有上传、下载速率，没有圆点和箭头
    case plain
    /// 网速旁显示当前出口的图标：Wi-Fi、有线、VPN / 隧道、离线
    case interfaceIcon

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .dots: tr("双行圆点")
        case .arrows: tr("双行箭头")
        case .inline: tr("单行")
        case .plain: tr("双行文字")
        case .interfaceIcon: tr("接口图标")
        }
    }
}

extension AppLanguage: Identifiable {
    public var id: String { rawValue }

    /// 语言名称用各自的文字写，不随界面语言翻译
    var title: String {
        switch self {
        case .system: tr("跟随系统")
        case .chinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .english: "English"
        case .japanese: "日本語"
        }
    }
}

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    /// `frosted`：深色磨砂，深色配色加上透出桌面的毛玻璃底板
    case system, light, dark, frosted

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .system: tr("跟随系统")
        case .light: tr("浅色")
        case .dark: tr("深色")
        case .frosted: tr("深色磨砂")
        }
    }
}

/// 主窗口侧边栏的页面
public enum PanelTab: String, CaseIterable, Identifiable, Sendable {
    case overview, system, history, cpu, gpu, memory, disk, network, thermal, battery, remote, processes, keepAwake, cleaner, uninstaller, startupItems
    case settingsGeneral, settingsMenuBar, settingsDashboard, settingsNotifications, settingsAccount, settingsAbout

    public var id: String { rawValue }

    static let monitors: [PanelTab] = [.overview, .system, .history, .cpu, .gpu, .memory, .disk, .network, .thermal, .battery, .remote]
    static let tools: [PanelTab] = [.processes, .startupItems, .keepAwake, .cleaner, .uninstaller]
    static let settings: [PanelTab] = [.settingsGeneral, .settingsMenuBar, .settingsDashboard, .settingsNotifications, .settingsAccount, .settingsAbout]

    var isSettings: Bool { Self.settings.contains(self) }

    /// 页面顶栏的标题：设置页带上分组名
    var headerTitle: String { isSettings ? tr("设置 · \(title)") : title }

    var title: String {
        switch self {
        case .overview: tr("仪表盘")
        case .system: tr("本机信息")
        case .history: tr("历史")
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: tr("内存")
        case .disk: tr("磁盘")
        case .network: tr("网络")
        case .thermal: tr("温度与风扇")
        case .battery: tr("电池")
        case .remote: tr("远程设备")
        case .processes: tr("进程")
        case .keepAwake: tr("防休眠")
        case .cleaner: tr("清理")
        case .uninstaller: tr("卸载应用")
        case .startupItems: tr("启动项")
        case .settingsGeneral: tr("通用")
        case .settingsMenuBar: tr("菜单栏")
        case .settingsDashboard: tr("监控大屏")
        case .settingsNotifications: tr("通知")
        case .settingsAccount: tr("账号与同步")
        case .settingsAbout: tr("关于")
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .system: "laptopcomputer"
        case .history: "clock.arrow.circlepath"
        case .cpu: "cpu"
        case .gpu: "square.3.layers.3d"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .thermal: "fan"
        case .battery: "battery.75"
        case .remote: "desktopcomputer"
        case .processes: "list.bullet.rectangle"
        case .keepAwake: "cup.and.saucer"
        case .cleaner: "sparkles"
        case .uninstaller: "trash"
        case .startupItems: "power"
        case .settingsGeneral: "gearshape"
        case .settingsMenuBar: "menubar.rectangle"
        case .settingsDashboard: "tv"
        case .settingsNotifications: "bell.badge"
        case .settingsAccount: "person.crop.circle"
        case .settingsAbout: "info.circle"
        }
    }

    /// 页面对应的菜单栏项目，页面右上角可直接开关
    var menuBarItem: MenuBarItem? {
        switch self {
        case .cpu: .cpu
        case .gpu: .gpu
        case .memory: .memory
        case .network: .network
        case .disk: .disk
        case .thermal: .temperature
        case .battery: .battery
        default: nil
        }
    }

    /// 页面右上角可以直接开关的菜单栏项目：温度与风扇页有温度、风扇两项
    var menuBarItems: [MenuBarItem] {
        switch self {
        case .thermal: [.temperature, .fan]
        default: menuBarItem.map { [$0] } ?? []
        }
    }

    init(item: MenuBarItem) {
        switch item {
        case .cpu: self = .cpu
        case .gpu: self = .gpu
        case .memory: self = .memory
        case .network: self = .network
        case .disk: self = .disk
        case .temperature, .fan, .sensors: self = .thermal
        case .battery: self = .battery
        case .wifi: self = .network
        }
    }
}

/// UserDefaults 持久化的偏好设置
@MainActor
@Observable
public final class AppSettings {
    @ObservationIgnored let defaults: UserDefaults

    public var menuBarItems: Set<MenuBarItem> {
        didSet { defaults.set(menuBarItems.map(\.rawValue).sorted(), forKey: Keys.menuBarItems) }
    }
    /// 合并显示时的指标顺序，保留未开启项目的位置，重新开启后仍在原处。
    public private(set) var menuBarOrder: [MenuBarItem] {
        didSet { defaults.set(menuBarOrder.map(\.rawValue), forKey: Keys.menuBarOrder) }
    }
    public var menuBarStyle: MenuBarStyle {
        didSet { defaults.set(menuBarStyle.rawValue, forKey: Keys.menuBarStyle) }
    }
    public var networkStyle: NetworkMenuStyle {
        didSet { defaults.set(networkStyle.rawValue, forKey: Keys.networkStyle) }
    }
    /// 个别指标单独指定的风格；未指定的跟随 menuBarStyle
    public var styleOverrides: [MenuBarItem: MenuBarStyle] {
        didSet {
            defaults.set(Dictionary(uniqueKeysWithValues: styleOverrides.map { ($0.key.rawValue, $0.value.rawValue) }),
                         forKey: Keys.styleOverrides)
        }
    }
    public var refreshSeconds: Int {
        didSet { defaults.set(refreshSeconds, forKey: Keys.refreshSeconds) }
    }
    public var colorizeHighLoad: Bool {
        didSet { defaults.set(colorizeHighLoad, forKey: Keys.colorizeHighLoad) }
    }
    /// 应用的 CPU 占用按单核满载为 100% 显示（活动监视器的算法）；默认按整机
    public var cpuSharePerCore: Bool {
        didSet { defaults.set(cpuSharePerCore, forKey: Keys.cpuSharePerCore) }
    }
    /// 合并显示时菜单栏里各项之间的间距（pt）
    public var menuBarItemSpacing: Int {
        didSet { defaults.set(menuBarItemSpacing, forKey: Keys.menuBarItemSpacing) }
    }
    /// 键盘、鼠标、耳机等蓝牙设备电量低时，在菜单栏电池项旁提示
    public var bluetoothLowBatteryInMenuBar: Bool {
        didSet { defaults.set(bluetoothLowBatteryInMenuBar, forKey: Keys.bluetoothLowBatteryInMenuBar) }
    }
    public var useFahrenheit: Bool {
        didSet { defaults.set(useFahrenheit, forKey: Keys.useFahrenheit) }
    }
    /// 菜单栏的 CPU 温度取各核心的平均值；默认取最高值，瞬时波动时跳得更明显
    public var menuBarTemperatureAverage: Bool {
        didSet { defaults.set(menuBarTemperatureAverage, forKey: Keys.menuBarTemperatureAverage) }
    }
    /// 温度与风扇两项都开着时合成一个双行项目：上面温度、下面转速
    public var mergeTemperatureFan: Bool {
        didSet { defaults.set(mergeTemperatureFan, forKey: Keys.mergeTemperatureFan) }
    }
    /// 菜单栏“传感器温度”项显示的传感器，按显示顺序（SensorSource.id）
    public var menuBarSensors: [SensorSource] {
        didSet { defaults.set(menuBarSensors.map(\.id), forKey: Keys.menuBarSensors) }
    }
    /// 菜单栏 Wi-Fi 项在网络名旁显示信号强度
    public var wifiShowsSignal: Bool {
        didSet { defaults.set(wifiShowsSignal, forKey: Keys.wifiShowsSignal) }
    }
    /// 弹窗“按应用汇总”与仪表盘“高占用进程”显示多少条；0 表示各自的默认条数
    public var rankingRows: Int {
        didSet { defaults.set(rankingRows, forKey: Keys.rankingRows) }
    }
    /// 电量低于该值时自动关闭“合盖运行”
    public var lidModeBatteryFloor: Int {
        didSet { defaults.set(lidModeBatteryFloor, forKey: Keys.lidModeBatteryFloor) }
    }
    /// 自定义风扇模式下 CPU 达到该温度时恢复系统控制
    public var fanSafetyTemperature: Int {
        didSet { defaults.set(fanSafetyTemperature, forKey: Keys.fanSafetyTemperature) }
    }
    public var panelTab: PanelTab {
        didSet { defaults.set(panelTab.rawValue, forKey: Keys.panelTab) }
    }
    public var appearance: AppearanceMode {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            DS.isFrosted = appearance == .frosted
        }
    }
    /// 深色磨砂主窗口的背景模糊程度，0…1 对应半径 0…50pt
    public var frostedBlur: Double {
        didSet { defaults.set(frostedBlur, forKey: Keys.frostedBlur) }
    }
    /// 深色磨砂的透明度，0 最暗、1 最透
    public var frostedClarity: Double {
        didSet {
            defaults.set(frostedClarity, forKey: Keys.frostedClarity)
            DS.Frosted.clarity = frostedClarity
        }
    }
    static let defaultFrostedBlur = 0.4
    static let defaultFrostedClarity = 0.55
    /// 主窗口底层的装饰背景：系统材质或几套渐变光晕
    public var windowBackdrop: WindowBackdropStyle {
        didSet { defaults.set(windowBackdrop.rawValue, forKey: Keys.windowBackdrop) }
    }
    /// 网络测速里单个节点的时间与流量上限
    public var speedTestBudget: SpeedTestBudget {
        didSet { defaults.set(speedTestBudget.rawValue, forKey: Keys.speedTestBudget) }
    }
    /// 开着 VPN / 代理时网络测速走哪条线路：直连绕开它测本机宽带，或经它测代理线路
    public var speedTestRoute: SpeedRoute {
        didSet { defaults.set(speedTestRoute.rawValue, forKey: Keys.speedTestRoute) }
    }
    /// 主窗口开着时在程序坞与 ⌘Tab 中显示图标；默认关闭，和其他菜单栏工具一样只在菜单栏运行
    public var showDockIcon: Bool {
        didSet { defaults.set(showDockIcon, forKey: Keys.showDockIcon) }
    }
    public var menuBarLayout: MenuBarLayout {
        didSet { defaults.set(menuBarLayout.rawValue, forKey: Keys.menuBarLayout) }
    }
    /// 用户在详情弹窗里隐藏的区块
    public var hiddenPopoverSections: Set<PopoverSection> {
        didSet { defaults.set(hiddenPopoverSections.map(\.rawValue).sorted(), forKey: Keys.hiddenPopoverSections) }
    }
    /// 弹窗里默认收起、被用户展开的区块（IP 纯净度、DNS）；只影响菜单栏弹窗，主窗口始终完整显示
    public var expandedPopoverSections: Set<PopoverSection> {
        didSet { defaults.set(expandedPopoverSections.map(\.rawValue).sorted(), forKey: Keys.expandedPopoverSections) }
    }
    public var probeEnabled: Bool {
        didSet { defaults.set(probeEnabled, forKey: Keys.probeEnabled) }
    }
    /// 网络详情关闭时，菜单栏显示网络项期间继续低频探测
    public var probeInBackground: Bool {
        didSet { defaults.set(probeInBackground, forKey: Keys.probeInBackground) }
    }
    public var probeTarget: ProbeTarget {
        didSet { defaults.set(probeTarget.rawValue, forKey: Keys.probeTarget) }
    }
    /// 打开网络详情时查询公网 IP（会访问 Cloudflare / ipify），归属地与纯净度由 cleanip.io 提供
    public var publicIPLookup: Bool {
        didSet { defaults.set(publicIPLookup, forKey: Keys.publicIPLookup) }
    }
    /// 打开了系统通知的状况
    public var enabledAlerts: Set<AlertKind> {
        didSet { defaults.set(enabledAlerts.map(\.rawValue).sorted(), forKey: Keys.enabledAlerts) }
    }
    /// CPU 过热提醒的温度（摄氏度）
    public var alertCPUTemperature: Int {
        didSet { defaults.set(alertCPUTemperature, forKey: Keys.alertCPUTemperature) }
    }
    /// CPU 持续高负载提醒的总占用阈值（百分比）
    public var alertCPULoad: Int {
        didSet { defaults.set(alertCPULoad, forKey: Keys.alertCPULoad) }
    }
    /// 自定义提醒规则
    public var customAlertRules: [CustomAlertRule] {
        didSet { defaults.set(CustomAlertRule.encode(customAlertRules), forKey: CustomAlertRule.defaultsKey) }
    }
    /// CPU 详情顶部走势图显示最近多少秒
    public var cpuChartSeconds: Int {
        didSet { defaults.set(cpuChartSeconds, forKey: Keys.cpuChartSeconds) }
    }
    /// 界面语言：界面文字立即切换；系统提供的名称（显示器、应用名）在下次启动时跟着切换
    public var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: Keys.language)
            language.applyToProcessLocale(defaults: defaults)
            L10n.configure(language)
        }
    }
    nonisolated public static let languageKey = "language"
    /// 全局快捷键
    public var hotKeys: [HotKeyAction: HotKey] {
        didSet {
            let stored = Dictionary(uniqueKeysWithValues: hotKeys.map { ($0.key.rawValue, $0.value) })
            defaults.set(try? JSONEncoder().encode(stored), forKey: Keys.hotKeys)
        }
    }
    /// 每分钟把主要指标写入本机历史库
    public var historyEnabled: Bool {
        didSet { defaults.set(historyEnabled, forKey: Keys.historyEnabled) }
    }
    /// 启动时与每天检查一次新版本
    public var autoCheckUpdates: Bool {
        didSet { defaults.set(autoCheckUpdates, forKey: Keys.autoCheckUpdates) }
    }
    /// 可再生的缓存也先移到废纸篓（可恢复，但不会立即释放空间）
    public var cleanPrefersTrash: Bool {
        didSet { defaults.set(cleanPrefersTrash, forKey: Keys.cleanPrefersTrash) }
    }
    /// 局域网监控大屏：向同网段设备提供只读网页仪表盘
    public var dashboardEnabled: Bool {
        didSet { defaults.set(dashboardEnabled, forKey: Keys.dashboardEnabled) }
    }
    /// 监控大屏的 HTTP 端口
    public var dashboardPort: Int {
        didSet { defaults.set(dashboardPort, forKey: Keys.dashboardPort) }
    }
    /// 历史记录保留天数：7 / 30 / 90，超过 8 天的部分按小时合并
    public var historyRetentionDays: Int {
        didSet { defaults.set(historyRetentionDays, forKey: Keys.historyRetentionDays) }
    }
    /// 指标接口（/api/v1/snapshot、/metrics）的访问令牌；空表示还没生成，非本机访问一律拒绝。只存在这台 Mac
    public var dashboardToken: String {
        didSet { defaults.set(dashboardToken, forKey: Keys.dashboardToken) }
    }
    /// 远程监控的设备列表（地址、端口、令牌），只存在这台 Mac
    public var remoteDevices: [RemoteDevice] {
        didSet { defaults.set(try? JSONEncoder().encode(remoteDevices), forKey: Keys.remoteDevices) }
    }

    public static let refreshOptions = [1, 2, 3, 5]
    public static let batteryFloorOptions = [10, 20, 30, 40]
    public static let fanSafetyOptions = [85, 90, 95, 100]
    public static let menuBarSpacingOptions = [0, 1, 2, 3, 4, 6, 8, 12]
    public static let rankingRowOptions = [0, 10, 15]
    public static let alertTemperatureOptions = [85, 90, 95, 100]
    public static let alertLoadOptions = [70, 80, 90]
    public static let cpuChartOptions = [60, 180, 300]
    public static let dashboardPortOptions = [8790, 8791, 8888]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let items = defaults.stringArray(forKey: Keys.menuBarItems)?.compactMap(MenuBarItem.init(rawValue:))
        menuBarItems = Set(items ?? [.cpu, .memory, .network])
        let order = defaults.stringArray(forKey: Keys.menuBarOrder)?.compactMap(MenuBarItem.init(rawValue:)) ?? []
        menuBarOrder = Self.normalizedMenuBarOrder(order)
        menuBarStyle = defaults.string(forKey: Keys.menuBarStyle).flatMap(MenuBarStyle.init(rawValue:)) ?? .stacked
        networkStyle = defaults.string(forKey: Keys.networkStyle).flatMap(NetworkMenuStyle.init(rawValue:)) ?? .dots
        let storedOverrides = defaults.dictionary(forKey: Keys.styleOverrides) as? [String: String] ?? [:]
        styleOverrides = Dictionary(uniqueKeysWithValues: storedOverrides.compactMap { key, value in
            guard let item = MenuBarItem(rawValue: key), let style = MenuBarStyle(rawValue: value) else { return nil }
            return (item, style)
        })
        refreshSeconds = Self.refreshOptions.contains(defaults.integer(forKey: Keys.refreshSeconds))
            ? defaults.integer(forKey: Keys.refreshSeconds) : 2
        colorizeHighLoad = defaults.bool(forKey: Keys.colorizeHighLoad)
        cpuSharePerCore = defaults.bool(forKey: Keys.cpuSharePerCore)
        // 选项里有 0，没存过的 key 读出来也是 0，所以先确认存过
        let storedSpacing = defaults.object(forKey: Keys.menuBarItemSpacing) as? Int
        menuBarItemSpacing = storedSpacing.flatMap { Self.menuBarSpacingOptions.contains($0) ? $0 : nil } ?? 8
        bluetoothLowBatteryInMenuBar = defaults.object(forKey: Keys.bluetoothLowBatteryInMenuBar) as? Bool ?? true
        useFahrenheit = defaults.bool(forKey: Keys.useFahrenheit)
        menuBarTemperatureAverage = defaults.bool(forKey: Keys.menuBarTemperatureAverage)
        mergeTemperatureFan = defaults.bool(forKey: Keys.mergeTemperatureFan)
        menuBarSensors = defaults.stringArray(forKey: Keys.menuBarSensors).map(SensorSource.parse) ?? [.group(.gpu)]
        wifiShowsSignal = defaults.object(forKey: Keys.wifiShowsSignal) as? Bool ?? true
        rankingRows = Self.rankingRowOptions.contains(defaults.integer(forKey: Keys.rankingRows))
            ? defaults.integer(forKey: Keys.rankingRows) : 0
        lidModeBatteryFloor = Self.batteryFloorOptions.contains(defaults.integer(forKey: Keys.lidModeBatteryFloor))
            ? defaults.integer(forKey: Keys.lidModeBatteryFloor) : 20
        fanSafetyTemperature = Self.fanSafetyOptions.contains(defaults.integer(forKey: Keys.fanSafetyTemperature))
            ? defaults.integer(forKey: Keys.fanSafetyTemperature) : 95
        panelTab = defaults.string(forKey: Keys.panelTab).flatMap(PanelTab.init(rawValue:)) ?? .overview
        let appearance = defaults.string(forKey: Keys.appearance).flatMap(AppearanceMode.init(rawValue:)) ?? .system
        self.appearance = appearance
        DS.isFrosted = appearance == .frosted
        frostedBlur = (defaults.object(forKey: Keys.frostedBlur) as? Double).map { min(1, max(0, $0)) } ?? Self.defaultFrostedBlur
        let clarity = (defaults.object(forKey: Keys.frostedClarity) as? Double).map { min(1, max(0, $0)) } ?? Self.defaultFrostedClarity
        frostedClarity = clarity
        DS.Frosted.clarity = clarity
        windowBackdrop = defaults.string(forKey: Keys.windowBackdrop).flatMap(WindowBackdropStyle.init(rawValue:)) ?? .system
        showDockIcon = defaults.bool(forKey: Keys.showDockIcon)
        speedTestBudget = defaults.string(forKey: Keys.speedTestBudget).flatMap(SpeedTestBudget.init(rawValue:)) ?? .full
        speedTestRoute = defaults.string(forKey: Keys.speedTestRoute).flatMap(SpeedRoute.init(rawValue:)) ?? .direct
        cleanPrefersTrash = defaults.bool(forKey: Keys.cleanPrefersTrash)
        menuBarLayout = defaults.string(forKey: Keys.menuBarLayout).flatMap(MenuBarLayout.init(rawValue:)) ?? .separate
        expandedPopoverSections = Set((defaults.stringArray(forKey: Keys.expandedPopoverSections) ?? []).compactMap(PopoverSection.init(rawValue:)))
        hiddenPopoverSections = defaults.stringArray(forKey: Keys.hiddenPopoverSections)
            .map { Set($0.compactMap(PopoverSection.init(rawValue:))) } ?? PopoverSection.hiddenByDefault
        probeEnabled = defaults.object(forKey: Keys.probeEnabled) as? Bool ?? true
        probeInBackground = defaults.object(forKey: Keys.probeInBackground) as? Bool ?? true
        probeTarget = defaults.string(forKey: Keys.probeTarget).flatMap(ProbeTarget.init(rawValue:)) ?? .cloudflare
        publicIPLookup = defaults.object(forKey: Keys.publicIPLookup) as? Bool ?? true
        autoCheckUpdates = defaults.object(forKey: Keys.autoCheckUpdates) as? Bool ?? true
        historyEnabled = defaults.object(forKey: Keys.historyEnabled) as? Bool ?? true
        language = defaults.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
        let storedHotKeys = defaults.data(forKey: Keys.hotKeys).flatMap { try? JSONDecoder().decode([String: HotKey].self, from: $0) } ?? [:]
        hotKeys = Dictionary(uniqueKeysWithValues: storedHotKeys.compactMap { key, value in
            HotKeyAction(rawValue: key).map { ($0, value) }
        })
        enabledAlerts = Set(defaults.stringArray(forKey: Keys.enabledAlerts)?.compactMap(AlertKind.init(rawValue:)) ?? [])
        alertCPUTemperature = Self.alertTemperatureOptions.contains(defaults.integer(forKey: Keys.alertCPUTemperature))
            ? defaults.integer(forKey: Keys.alertCPUTemperature) : 95
        alertCPULoad = Self.alertLoadOptions.contains(defaults.integer(forKey: Keys.alertCPULoad))
            ? defaults.integer(forKey: Keys.alertCPULoad) : 80
        customAlertRules = CustomAlertRule.decode(defaults.data(forKey: CustomAlertRule.defaultsKey))
        cpuChartSeconds = Self.cpuChartOptions.contains(defaults.integer(forKey: Keys.cpuChartSeconds))
            ? defaults.integer(forKey: Keys.cpuChartSeconds) : 60
        dashboardEnabled = defaults.object(forKey: Keys.dashboardEnabled) as? Bool ?? false
        dashboardPort = Self.dashboardPortOptions.contains(defaults.integer(forKey: Keys.dashboardPort))
            ? defaults.integer(forKey: Keys.dashboardPort) : 8790
        historyRetentionDays = HistoryDatabase.retentionOptions.contains(defaults.integer(forKey: Keys.historyRetentionDays))
            ? defaults.integer(forKey: Keys.historyRetentionDays) : 7
        dashboardToken = defaults.string(forKey: Keys.dashboardToken) ?? ""
        remoteDevices = defaults.data(forKey: Keys.remoteDevices).flatMap { try? JSONDecoder().decode([RemoteDevice].self, from: $0) } ?? []
    }

    /// 合并显示用自定义顺序；每项独立的位置由 macOS 的 ⌘ 拖动与 autosaveName 记住。
    var orderedMenuBarItems: [MenuBarItem] {
        let order = menuBarLayout == .combined ? menuBarOrder : MenuBarItem.allCases
        return order.filter(menuBarItems.contains)
    }

    /// 旧设置或云端只带部分项目时补齐，重复项只保留第一次出现的位置。
    private static func normalizedMenuBarOrder(_ order: [MenuBarItem]) -> [MenuBarItem] {
        var seen: Set<MenuBarItem> = []
        return (order + MenuBarItem.allCases).filter { seen.insert($0).inserted }
    }

    func setMenuBarOrder(_ order: [MenuBarItem]) {
        let normalized = Self.normalizedMenuBarOrder(order)
        if menuBarOrder != normalized { menuBarOrder = normalized }
    }

    func moveMenuBarItem(_ item: MenuBarItem, by offset: Int) {
        guard offset == -1 || offset == 1, let index = menuBarOrder.firstIndex(of: item) else { return }
        let destination = index + offset
        guard menuBarOrder.indices.contains(destination) else { return }
        var order = menuBarOrder
        order.swapAt(index, destination)
        setMenuBarOrder(order)
    }

    /// 菜单栏上实际画出来的项目：“仅图标”时一项都不画，开着的项目保留，切回其他布局时恢复
    var drawnMenuBarItems: [MenuBarItem] {
        menuBarLayout == .iconOnly ? [] : orderedMenuBarItems
    }

    /// 温度与风扇实际合成一项：开了合并，且两项都在菜单栏上
    var mergesThermalItems: Bool {
        mergeTemperatureFan && Set(drawnMenuBarItems).isSuperset(of: [.temperature, .fan])
    }

    /// 每项独立时各占一个图标的项目：合并后风扇并进温度的图标，不再单独占位
    var separateMenuBarItems: [MenuBarItem] {
        mergesThermalItems ? drawnMenuBarItems.filter { $0 != .fan } : drawnMenuBarItems
    }

    /// 排行列表的条数：没有另外设置时用各处自己的默认值
    func rankingRows(default rows: Int) -> Int {
        rankingRows == 0 ? rows : rankingRows
    }

    func isEnabled(_ item: MenuBarItem) -> Bool { menuBarItems.contains(item) }

    func style(for item: MenuBarItem) -> MenuBarStyle {
        styleOverrides[item] ?? menuBarStyle
    }

    /// nil 表示跟随整体风格
    func setStyleOverride(_ style: MenuBarStyle?, for item: MenuBarItem) {
        styleOverrides[item] = style
    }

    func isVisible(_ section: PopoverSection) -> Bool { !hiddenPopoverSections.contains(section) }

    func isExpanded(_ section: PopoverSection) -> Bool { expandedPopoverSections.contains(section) }

    func setExpanded(_ section: PopoverSection, _ expanded: Bool) {
        if expanded { expandedPopoverSections.insert(section) } else { expandedPopoverSections.remove(section) }
    }

    func setVisible(_ section: PopoverSection, _ visible: Bool) {
        if visible { hiddenPopoverSections.remove(section) } else { hiddenPopoverSections.insert(section) }
    }

    func setEnabled(_ item: MenuBarItem, _ enabled: Bool) {
        if enabled { menuBarItems.insert(item) } else { menuBarItems.remove(item) }
    }

    private enum Keys {
        static let menuBarItems = "menuBarItems"
        static let menuBarOrder = "menuBarOrder"
        static let menuBarStyle = "menuBarStyle"
        static let networkStyle = "networkStyle"
        static let styleOverrides = "styleOverrides"
        static let refreshSeconds = "refreshSeconds"
        static let colorizeHighLoad = "colorizeHighLoad"
        static let menuBarItemSpacing = "menuBarItemSpacing"
        static let cpuSharePerCore = "cpuSharePerCore"
        static let bluetoothLowBatteryInMenuBar = "bluetoothLowBatteryInMenuBar"
        static let useFahrenheit = "useFahrenheit"
        static let menuBarTemperatureAverage = "menuBarTemperatureAverage"
        static let mergeTemperatureFan = "mergeTemperatureFan"
        static let menuBarSensors = "menuBarSensors"
        static let wifiShowsSignal = "wifiShowsSignal"
        static let rankingRows = "rankingRows"
        static let lidModeBatteryFloor = "lidModeBatteryFloor"
        static let fanSafetyTemperature = "fanSafetyTemperature"
        static let panelTab = "panelTab"
        static let appearance = "appearance"
        static let windowBackdrop = "windowBackdrop"
        static let frostedBlur = "frostedBlur"
        static let frostedClarity = "frostedClarity"
        static let showDockIcon = "showDockIcon"
        static let speedTestBudget = "speedTestBudget"
        static let speedTestRoute = "speedTestRoute"
        static let cleanPrefersTrash = "cleanPrefersTrash"
        static let menuBarLayout = "menuBarLayout"
        static let hiddenPopoverSections = "hiddenPopoverSections"
        static let expandedPopoverSections = "expandedPopoverSections"
        static let probeEnabled = "probeEnabled"
        static let probeInBackground = "probeInBackground"
        static let probeTarget = "probeTarget"
        static let publicIPLookup = "publicIPLookup"
        static let autoCheckUpdates = "autoCheckUpdates"
        static let historyEnabled = "historyEnabled"
        static let hotKeys = "hotKeys"
        static let language = "language"
        static let enabledAlerts = "enabledAlerts"
        static let alertCPUTemperature = "alertCPUTemperature"
        static let alertCPULoad = "alertCPULoad"
        static let cpuChartSeconds = "cpuChartSeconds"
        static let dashboardEnabled = "dashboardEnabled"
        static let dashboardPort = "dashboardPort"
        static let historyRetentionDays = "historyRetentionDays"
        static let dashboardToken = "dashboardToken"
        static let remoteDevices = "remoteDevices"
    }
}
