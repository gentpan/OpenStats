import Foundation
import SMC

/// 菜单栏可以单独显示的温度来源：一整组传感器（取最高或平均）、某一个 SMC 传感器，或 SSD（NVMe SMART）
public enum SensorSource: Hashable, Sendable, Identifiable {
    case group(TemperatureGroup)
    case smc(String)
    case ssd

    /// 保存到设置里的字符串：group.cpu、smc.Tp09、ssd
    public var id: String {
        switch self {
        case let .group(group): "group.\(group.rawValue)"
        case let .smc(key): "smc.\(key)"
        case .ssd: "ssd"
        }
    }

    public init?(id: String) {
        if id == "ssd" {
            self = .ssd
        } else if id.hasPrefix("group."), let group = TemperatureGroup(rawValue: String(id.dropFirst(6))) {
            self = .group(group)
        } else if id.hasPrefix("smc."), Self.isValidKey(String(id.dropFirst(4))) {
            self = .smc(String(id.dropFirst(4)))
        } else {
            return nil
        }
    }

    /// SMC 温度键都是 T 开头的 4 个 ASCII 字符
    public static func isValidKey(_ key: String) -> Bool {
        key.utf8.count == 4 && key.hasPrefix("T") && key.allSatisfy(\.isASCII)
    }

    /// 传感器所属的分组；SSD 自成一组
    public var group: TemperatureGroup? {
        switch self {
        case let .group(group): group
        case let .smc(key): TemperatureCatalog.group(for: key)
        case .ssd: nil
        }
    }

    /// 菜单栏上的小标签：分组用三四个大写字母，单个传感器直接用键名
    public var menuBarLabel: String {
        switch self {
        case let .group(group): Self.label(group)
        case let .smc(key): key
        case .ssd: "SSD"
        }
    }

    public static func label(_ group: TemperatureGroup) -> String {
        switch group {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "RAM"
        case .battery: "BAT"
        case .palmRest: "PALM"
        }
    }

    /// 当前读数：分组按“最高 / 平均”取值，单个传感器取它自己的读数，SSD 取 SMART 温度
    public func value(sensors: SensorReadings?, ssd: Double?, average: Bool) -> Double? {
        switch self {
        case let .group(group):
            sensors?.temperature(group).map { average ? $0.average : $0.maximum }
        case let .smc(key):
            sensors?.individual[key]
        case .ssd:
            ssd
        }
    }

    /// 一组来源需要采集什么：哪些分组、哪些单独的键、要不要读 SSD
    public static func demand(for sources: [SensorSource]) -> (groups: Set<TemperatureGroup>, keys: Set<String>, ssd: Bool) {
        var groups = Set<TemperatureGroup>(), keys = Set<String>(), ssd = false
        for source in sources {
            switch source {
            case let .group(group): groups.insert(group)
            case let .smc(key): keys.insert(key)
            case .ssd: ssd = true
            }
        }
        return (groups, keys, ssd)
    }

    /// 从设置里读回的列表：去掉认不出的和重复的，保持原顺序
    public static func parse(_ ids: [String]) -> [SensorSource] {
        var seen = Set<SensorSource>()
        return ids.compactMap(SensorSource.init(id:)).filter { seen.insert($0).inserted }
    }
}
