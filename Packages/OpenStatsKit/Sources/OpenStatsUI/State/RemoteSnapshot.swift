import Foundation
import Metrics
import SMC

/// /api/v1/snapshot 的内容：本机当前的主要指标。监控大屏服务提供它，远程监控读它，两边用同一个类型编解码。
/// 数值都用原始单位（占比 0…1、字节、字节 / 秒、摄氏度、瓦、转 / 分），不带界面文字，与界面语言和单位设置无关。
/// 新增字段只能是可选的，旧版本读新数据、新版本读旧数据都不出错
struct RemoteSnapshot: Codable, Sendable, Equatable {
    static let currentVersion = 1

    struct CPU: Codable, Sendable, Equatable {
        var usage: Double
        var user: Double
        var system: Double
        var logicalCores: Int
        /// 1、5、15 分钟平均负载
        var loadAverage: [Double]
    }

    struct GPU: Codable, Sendable, Equatable {
        var name: String
        var usage: Double
    }

    struct Memory: Codable, Sendable, Equatable {
        var used: UInt64
        var total: UInt64
        var usage: Double
        /// normal / warning / critical
        var pressure: String
        var swapUsed: UInt64
    }

    struct Disk: Codable, Sendable, Equatable {
        var volume: String
        var used: UInt64
        var total: UInt64
        var available: UInt64
        var usage: Double
    }

    struct Network: Codable, Sendable, Equatable {
        var interface: String?
        var ipv4: String?
        var downloadBytesPerSecond: Double
        var uploadBytesPerSecond: Double
        var totalDownloaded: UInt64
        var totalUploaded: UInt64
    }

    struct Temperature: Codable, Sendable, Equatable {
        /// cpu / gpu / memory / battery / palmRest
        var group: String
        var average: Double
        var maximum: Double
    }

    struct Fan: Codable, Sendable, Equatable {
        var id: Int
        var rpm: Double
        var minRpm: Double
        var maxRpm: Double
    }

    struct Battery: Codable, Sendable, Equatable {
        var level: Double
        var isCharging: Bool
        var isPluggedIn: Bool
        var minutesRemaining: Int?
        var cycleCount: Int?
        var health: Double?
    }

    struct Power: Codable, Sendable, Equatable {
        var system: Double?
        var adapter: Double?
        var battery: Double?
    }

    var version = RemoteSnapshot.currentVersion
    /// 采样时间，Unix 秒
    var time: Double
    var hostname: String
    var model: String
    var modelIdentifier: String?
    var osVersion: String
    var uptimeSeconds: Double?
    var cpu: CPU?
    var gpu: GPU?
    var memory: Memory?
    var disk: Disk?
    var network: Network?
    var temperatures: [Temperature] = []
    var fans: [Fan] = []
    var battery: Battery?
    var power: Power?

    func temperature(_ group: TemperatureGroup) -> Temperature? {
        temperatures.first { $0.group == group.rawValue }
    }

    // MARK: 编解码

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data("{}".utf8)
    }

    static func decode(_ data: Data) -> RemoteSnapshot? {
        try? JSONDecoder().decode(RemoteSnapshot.self, from: data)
    }
}

extension RemoteSnapshot {
    /// 除了身份几项，其余字段缺了都按空处理（对方版本更旧或还没采到）
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        time = try container.decode(Double.self, forKey: .time)
        hostname = try container.decode(String.self, forKey: .hostname)
        model = try container.decode(String.self, forKey: .model)
        modelIdentifier = try container.decodeIfPresent(String.self, forKey: .modelIdentifier)
        osVersion = try container.decode(String.self, forKey: .osVersion)
        uptimeSeconds = try container.decodeIfPresent(Double.self, forKey: .uptimeSeconds)
        cpu = try container.decodeIfPresent(CPU.self, forKey: .cpu)
        gpu = try container.decodeIfPresent(GPU.self, forKey: .gpu)
        memory = try container.decodeIfPresent(Memory.self, forKey: .memory)
        disk = try container.decodeIfPresent(Disk.self, forKey: .disk)
        network = try container.decodeIfPresent(Network.self, forKey: .network)
        temperatures = try container.decodeIfPresent([Temperature].self, forKey: .temperatures) ?? []
        fans = try container.decodeIfPresent([Fan].self, forKey: .fans) ?? []
        battery = try container.decodeIfPresent(Battery.self, forKey: .battery)
        power = try container.decodeIfPresent(Power.self, forKey: .power)
    }

    /// 从界面上的最新读数整理一份；没采到的指标留空
    @MainActor
    static func make(store: MetricsStore, hostname: String, now: Date = Date()) -> RemoteSnapshot {
        var snapshot = RemoteSnapshot(time: now.timeIntervalSince1970, hostname: hostname, model: store.system.modelName,
                                      modelIdentifier: store.system.modelIdentifier.isEmpty ? nil : store.system.modelIdentifier,
                                      osVersion: store.system.osVersion,
                                      uptimeSeconds: store.system.bootDate.map { max(0, now.timeIntervalSince($0).rounded()) })
        if let cpu = store.cpu {
            snapshot.cpu = CPU(usage: cpu.total, user: cpu.user, system: cpu.system, logicalCores: store.topology.logicalCores,
                               loadAverage: cpu.loadAverage)
        }
        if let gpu = store.gpu {
            snapshot.gpu = GPU(name: gpu.name, usage: gpu.utilization)
        }
        if let memory = store.memory {
            snapshot.memory = Memory(used: memory.used, total: memory.total, usage: memory.usedFraction,
                                     pressure: pressureName(memory.pressure), swapUsed: memory.swapUsed)
        }
        if let disk = store.disk {
            snapshot.disk = Disk(volume: disk.volumeName, used: disk.used, total: disk.total, available: disk.available, usage: disk.usedFraction)
        }
        if let network = store.network {
            snapshot.network = Network(interface: store.networkInterface?.displayName, ipv4: store.networkInterface?.ipv4,
                                       downloadBytesPerSecond: network.downloadBytesPerSecond, uploadBytesPerSecond: network.uploadBytesPerSecond,
                                       totalDownloaded: network.totalDownloaded, totalUploaded: network.totalUploaded)
        }
        snapshot.temperatures = (store.sensors?.temperatures ?? []).map {
            Temperature(group: $0.group.rawValue, average: $0.average, maximum: $0.maximum)
        }
        snapshot.fans = (store.sensors?.fans ?? []).map { Fan(id: $0.id, rpm: $0.current, minRpm: $0.minimum, maxRpm: $0.maximum) }
        if let battery = store.battery {
            snapshot.battery = Battery(level: battery.level, isCharging: battery.isCharging, isPluggedIn: battery.isPluggedIn,
                                       minutesRemaining: battery.minutesRemaining, cycleCount: battery.cycleCount, health: battery.health)
        }
        if let power = store.power, power.system != nil || power.adapter != nil || power.battery != nil {
            snapshot.power = Power(system: power.system, adapter: power.adapter, battery: power.battery)
        }
        return snapshot
    }

    static func pressureName(_ pressure: MemoryPressure) -> String {
        switch pressure {
        case .normal: "normal"
        case .warning: "warning"
        case .critical: "critical"
        }
    }
}

// MARK: - Prometheus 文本格式

/// /metrics：Prometheus 文本格式 0.0.4。纯函数，每个指标带 HELP 与 TYPE，标签值按规范转义
enum PrometheusFormat {
    static let contentType = "text/plain; version=0.0.4; charset=utf-8"

    private struct Family {
        let name: String
        let help: String
        let type: String
        var samples: [(labels: [(String, String)], value: Double)] = []
    }

    static func render(_ snapshot: RemoteSnapshot) -> String {
        var families: [Family] = []
        func add(_ name: String, _ help: String, type: String = "gauge", _ value: Double?, labels: [(String, String)] = []) {
            guard let value, value.isFinite else { return }
            let full = "openstats_" + name
            if let index = families.firstIndex(where: { $0.name == full }) {
                families[index].samples.append((labels, value))
            } else {
                families.append(Family(name: full, help: help, type: type, samples: [(labels, value)]))
            }
        }

        add("info", "Host information; the value is always 1", 1,
            labels: [("hostname", snapshot.hostname), ("model", snapshot.model), ("os_version", snapshot.osVersion)])
        add("uptime_seconds", "Seconds since boot", snapshot.uptimeSeconds)
        if let cpu = snapshot.cpu {
            add("cpu_usage_ratio", "Total CPU usage (0-1)", cpu.usage)
            add("cpu_user_ratio", "User CPU usage (0-1)", cpu.user)
            add("cpu_system_ratio", "System CPU usage (0-1)", cpu.system)
            add("cpu_logical_cores", "Logical CPU cores", Double(cpu.logicalCores))
            for (period, value) in zip(["1m", "5m", "15m"], cpu.loadAverage) {
                add("load_average", "Load average", value, labels: [("period", period)])
            }
        }
        if let gpu = snapshot.gpu {
            add("gpu_usage_ratio", "GPU usage (0-1)", gpu.usage, labels: [("gpu", gpu.name)])
        }
        if let memory = snapshot.memory {
            add("memory_used_bytes", "Memory in use (app + wired + compressed)", Double(memory.used))
            add("memory_total_bytes", "Physical memory", Double(memory.total))
            add("memory_usage_ratio", "Memory usage (0-1)", memory.usage)
            add("memory_pressure_level", "Memory pressure: 0 normal, 1 warning, 2 critical",
                Double(["normal": 0, "warning": 1, "critical": 2][memory.pressure] ?? 0))
            add("swap_used_bytes", "Swap in use", Double(memory.swapUsed))
        }
        if let disk = snapshot.disk {
            let labels = [("volume", disk.volume)]
            add("disk_used_bytes", "Disk space used", Double(disk.used), labels: labels)
            add("disk_total_bytes", "Disk capacity", Double(disk.total), labels: labels)
            add("disk_available_bytes", "Disk space available", Double(disk.available), labels: labels)
            add("disk_usage_ratio", "Disk usage (0-1)", disk.usage, labels: labels)
        }
        if let network = snapshot.network {
            add("network_receive_bytes_per_second", "Download rate", network.downloadBytesPerSecond)
            add("network_transmit_bytes_per_second", "Upload rate", network.uploadBytesPerSecond)
            add("network_receive_bytes_total", "Bytes received since boot", type: "counter", Double(network.totalDownloaded))
            add("network_transmit_bytes_total", "Bytes sent since boot", type: "counter", Double(network.totalUploaded))
        }
        for temperature in snapshot.temperatures {
            add("temperature_celsius", "Sensor group temperature", temperature.maximum,
                labels: [("sensor", temperature.group), ("stat", "max")])
            add("temperature_celsius", "Sensor group temperature", temperature.average,
                labels: [("sensor", temperature.group), ("stat", "avg")])
        }
        for fan in snapshot.fans {
            add("fan_speed_rpm", "Fan speed", fan.rpm, labels: [("fan", String(fan.id))])
            add("fan_max_rpm", "Fan maximum speed", fan.maxRpm, labels: [("fan", String(fan.id))])
        }
        if let battery = snapshot.battery {
            add("battery_level_ratio", "Battery charge (0-1)", battery.level)
            add("battery_charging", "1 when charging", battery.isCharging ? 1 : 0)
            add("battery_plugged_in", "1 when on AC power", battery.isPluggedIn ? 1 : 0)
            add("battery_health_ratio", "Battery health (0-1)", battery.health)
            add("battery_cycle_count", "Battery cycle count", battery.cycleCount.map(Double.init))
        }
        if let power = snapshot.power {
            add("power_watts", "Power", power.system, labels: [("source", "system")])
            add("power_watts", "Power", power.adapter, labels: [("source", "adapter")])
            add("power_watts", "Power", power.battery, labels: [("source", "battery")])
        }

        var lines: [String] = []
        for family in families {
            lines.append("# HELP \(family.name) \(family.help)")
            lines.append("# TYPE \(family.name) \(family.type)")
            for sample in family.samples {
                let labels = sample.labels.isEmpty ? ""
                    : "{" + sample.labels.map { "\($0.0)=\"\(escape($0.1))\"" }.joined(separator: ",") + "}"
                lines.append("\(family.name)\(labels) \(number(sample.value))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 标签值里的反斜杠、双引号与换行要转义
    static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    static func number(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        return String(value)
    }
}
