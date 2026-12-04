import CoreFoundation
import Foundation

// 主应用与桌面小组件、控制中心控件之间共享的东西。
//
// 小组件扩展是沙盒进程：读不了 SMC（温度、风扇，IOServiceOpen 返回 kIOReturnNotPermitted），
// 也起不了 system_profiler（蓝牙电量），更控制不了主应用。所以：
// - 主应用把最新读数写成一份 JSON 快照，扩展靠 entitlements 里的只读临时例外读取同一个文件；
//   不用 App Group，因为 ad-hoc 签名没有 Team ID，macOS 15 起 group 容器会弹“访问其他应用数据”的授权。
// - 控件要执行的操作用 Darwin 通知交给主应用；主应用没在运行时改为打开 openstats://command/… 启动它。

public enum WidgetShare {
    public static let appBundleIdentifier = "com.openstats.app"
    /// 相对于用户主目录；与 Widget 的 entitlements 里的 home-relative-path 例外一致
    public static let relativeDirectory = "Library/Application Support/OpenStats/Widget"
    public static let fileName = "snapshot.json"

    /// 真实的用户主目录。沙盒里 NSHomeDirectory() 是容器目录，要从密码数据库取
    public static var homeDirectory: String {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return String(cString: directory)
        }
        return NSHomeDirectory()
    }

    public static var snapshotURL: URL {
        URL(fileURLWithPath: homeDirectory).appendingPathComponent(relativeDirectory).appendingPathComponent(fileName)
    }

    public static func read(from url: URL = snapshotURL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    public static func write(_ snapshot: WidgetSnapshot, to url: URL = snapshotURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
}

/// 小组件与控件的 kind，主应用刷新时也用它们
public enum WidgetKind {
    public static let system = "com.openstats.widget.system"
    public static let network = "com.openstats.widget.network"
    public static let thermal = "com.openstats.widget.thermal"
    public static let battery = "com.openstats.widget.battery"
    public static let keepAwakeControl = "com.openstats.control.keepAwake"
    public static let purgeMemoryControl = "com.openstats.control.purgeMemory"
    public static let openAppControl = "com.openstats.control.open"

    /// 需要主应用写入快照才有数据的小组件
    public static let snapshotWidgets = [system, network, thermal, battery]
}

/// 控件交给主应用执行的操作
public enum WidgetCommand: String, CaseIterable, Sendable {
    case keepAwakeOn = "keep-awake-on"
    case keepAwakeOff = "keep-awake-off"
    case purgeMemory = "purge-memory"
    case open

    public static let urlScheme = "openstats"
    static let urlHost = "command"

    public var notificationName: String { "com.openstats.command.\(rawValue)" }

    /// openstats://command/<操作>；登录回调用的是 openstats://auth/…，互不影响
    public var url: URL {
        URL(string: "\(Self.urlScheme)://\(Self.urlHost)/\(rawValue)")!
    }

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.urlScheme, url.host?.lowercased() == Self.urlHost else { return nil }
        let name = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.init(rawValue: name)
    }

    public init?(notificationName: String) {
        guard let command = Self.allCases.first(where: { $0.notificationName == notificationName }) else { return nil }
        self = command
    }

    /// 发 Darwin 通知（沙盒里也能发，不带内容）
    public func post() {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(notificationName as CFString), nil, nil, true)
    }
}

/// 主应用写给小组件的快照
public struct WidgetSnapshot: Codable, Sendable, Equatable {
    public struct Fan: Codable, Sendable, Equatable {
        public var current: Double
        public var minimum: Double
        public var maximum: Double

        public init(current: Double, minimum: Double, maximum: Double) {
            self.current = current
            self.minimum = minimum
            self.maximum = maximum
        }
    }

    public struct Device: Codable, Sendable, Equatable {
        public struct Level: Codable, Sendable, Equatable {
            public var label: String
            public var percent: Int

            public init(label: String, percent: Int) {
                self.label = label
                self.percent = percent
            }
        }

        public var name: String
        /// BluetoothDevice.Kind 的原始值
        public var kind: String
        public var levels: [Level]

        public init(name: String, kind: String, levels: [Level]) {
            self.name = name
            self.kind = kind
            self.levels = levels
        }

        /// 最低的一块电量（耳机的左右耳、充电盒分开算）
        public var lowest: Int? { levels.map(\.percent).min() }
    }

    /// 写入时间（任何一部分变化都会重写）
    public var date: Date
    public var english: Bool
    /// 界面语言（AppLanguage 的原始值，已解析，不会是 system）；旧版主应用写的快照没有，退回 english
    public var language: String?
    public var useFahrenheit: Bool
    public var keepAwake: Bool
    public var keepAwakeEnd: Date?
    /// 读数部分的时间；没有小组件需要读数时为空
    public var metricsDate: Date?
    public var cpu: Double?
    public var memory: Double?
    public var download: Double?
    public var upload: Double?
    public var downloadHistory: [Double]
    public var uploadHistory: [Double]
    public var interfaceName: String?
    public var cpuTemperature: Double?
    public var gpuTemperature: Double?
    public var fans: [Fan]
    /// FanController.Mode 的原始值
    public var fanMode: String?
    /// nil：没读过
    public var bluetooth: [Device]?

    public init(date: Date, english: Bool = false, language: String? = nil, useFahrenheit: Bool = false, keepAwake: Bool = false, keepAwakeEnd: Date? = nil,
                metricsDate: Date? = nil, cpu: Double? = nil, memory: Double? = nil, download: Double? = nil, upload: Double? = nil,
                downloadHistory: [Double] = [], uploadHistory: [Double] = [], interfaceName: String? = nil,
                cpuTemperature: Double? = nil, gpuTemperature: Double? = nil, fans: [Fan] = [], fanMode: String? = nil,
                bluetooth: [Device]? = nil) {
        self.date = date
        self.english = english
        self.language = language
        self.useFahrenheit = useFahrenheit
        self.keepAwake = keepAwake
        self.keepAwakeEnd = keepAwakeEnd
        self.metricsDate = metricsDate
        self.cpu = cpu
        self.memory = memory
        self.download = download
        self.upload = upload
        self.downloadHistory = downloadHistory
        self.uploadHistory = uploadHistory
        self.interfaceName = interfaceName
        self.cpuTemperature = cpuTemperature
        self.gpuTemperature = gpuTemperature
        self.fans = fans
        self.fanMode = fanMode
        self.bluetooth = bluetooth
    }

    /// 读数部分足够新：主应用每分钟写一次，超过这个时间说明主应用没在运行或已睡眠
    public static let freshness: TimeInterval = 5 * 60

    public func hasFreshMetrics(now: Date = Date()) -> Bool {
        guard let metricsDate else { return false }
        return now.timeIntervalSince(metricsDate) <= Self.freshness && metricsDate.timeIntervalSince(now) < 60
    }

    /// 防休眠是否仍在生效：到点后主应用会关闭并重写，这里再按结束时间兜底，免得主应用退出后控件一直亮着
    public func isKeepAwakeActive(now: Date = Date()) -> Bool {
        guard keepAwake else { return false }
        if let keepAwakeEnd { return keepAwakeEnd > now }
        return true
    }
}

/// “系统概览”小组件可选的指标
public enum OverviewMetric: String, CaseIterable, Sendable {
    case cpu, memory, disk, battery, temperature

    public static let defaults: [OverviewMetric] = [.cpu, .memory, .disk, .battery]

    /// 小尺寸、中尺寸最多显示几项
    public static let smallLimit = 3
    public static let mediumLimit = 4

    /// 实际显示的指标：按固定顺序，去掉没有数据来源的电池，超出上限的截掉；一项都没选时回退到 CPU 与内存
    public static func visible(_ selected: Set<OverviewMetric>, hasBattery: Bool, limit: Int) -> [OverviewMetric] {
        let available = allCases.filter { selected.contains($0) && ($0 != .battery || hasBattery) }
        let chosen = available.isEmpty ? [.cpu, .memory] : available
        return Array(chosen.prefix(max(1, limit)))
    }

    /// 温度换成仪表盘的比例：0～100 °C
    public static func temperatureFraction(_ celsius: Double) -> Double {
        min(1, max(0, celsius / 100))
    }
}
