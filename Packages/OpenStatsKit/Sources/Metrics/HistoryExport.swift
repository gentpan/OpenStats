import Foundation

/// 把历史页当前范围的数据导出成 CSV 或 JSON。纯函数，列名固定为英文，便于表格软件与脚本读取。
/// 占比类数值是 0…1，网络是字节 / 秒，温度是摄氏度，功耗是瓦
public enum HistoryExport {
    public enum Format: String, CaseIterable, Sendable {
        case csv, json

        public var fileExtension: String { rawValue }
    }

    /// 列：名称与取值。平均与峰值成对出现
    static let columns: [(name: String, value: @Sendable (HistoryPoint) -> Double?)] = [
        ("cpu_avg", { $0.cpu }),
        ("cpu_max", { $0.cpuMax }),
        ("memory_avg", { $0.memory }),
        ("memory_max", { $0.memoryMax }),
        ("memory_pressure_max", { $0.pressure.map(Double.init) }),
        ("download_bps_avg", { $0.download }),
        ("download_bps_max", { $0.downloadMax }),
        ("upload_bps_avg", { $0.upload }),
        ("upload_bps_max", { $0.uploadMax }),
        ("gpu_avg", { $0.gpu }),
        ("gpu_max", { $0.gpuMax }),
        ("cpu_temperature_avg", { $0.temperatureAverage }),
        ("cpu_temperature_max", { $0.temperature }),
        ("power_watts_avg", { $0.power }),
        ("power_watts_max", { $0.powerMax }),
        ("battery_avg", { $0.battery }),
    ]

    public static func data(_ points: [HistoryPoint], format: Format) -> Data {
        switch format {
        case .csv: Data(csv(points).utf8)
        case .json: json(points)
        }
    }

    /// 第一列 ISO 8601（UTC），第二列 Unix 秒；没有读数的格子留空
    public static func csv(_ points: [HistoryPoint]) -> String {
        var lines = [(["timestamp", "unix"] + columns.map(\.name)).joined(separator: ",")]
        for point in points {
            let cells = [timestamp(point.date), String(Int(point.date.timeIntervalSince1970))]
                + columns.map { column in column.value(point).map(number) ?? "" }
            lines.append(cells.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 对象数组，没有读数的字段为 null
    public static func json(_ points: [HistoryPoint]) -> Data {
        let rows: [[String: Any]] = points.map { point in
            var row: [String: Any] = ["timestamp": timestamp(point.date), "unix": Int(point.date.timeIntervalSince1970)]
            for column in columns {
                row[column.name] = column.value(point).map { $0 as Any } ?? NSNull()
            }
            return row
        }
        return (try? JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])) ?? Data("[]".utf8)
    }

    static func timestamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "UTC") ?? .current))
    }

    /// 最多 6 位小数，去掉末尾的 0，不用科学计数法
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        var text = String(format: "%.6f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
