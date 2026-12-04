import Foundation
import Localization
import SQLite3

/// 每分钟一条的历史记录；没有采集到的指标为 nil
public struct HistoryRecord: Sendable, Equatable {
    /// Unix 时间戳按分钟取整
    public var minute: Int
    public var cpu: Double?
    public var cpuMax: Double?
    public var memory: Double?
    /// 内存压力最高档：1 正常、2 偏高、4 严重
    public var pressure: Int?
    public var download: Double?
    public var upload: Double?
    public var gpu: Double?
    public var temperature: Double?
    public var power: Double?
    /// 电池电量 0...1；没有电池或没在看电池时为空
    public var battery: Double?

    public init(minute: Int, cpu: Double? = nil, cpuMax: Double? = nil, memory: Double? = nil, pressure: Int? = nil,
                download: Double? = nil, upload: Double? = nil, gpu: Double? = nil, temperature: Double? = nil, power: Double? = nil,
                battery: Double? = nil) {
        self.minute = minute
        self.cpu = cpu
        self.cpuMax = cpuMax
        self.memory = memory
        self.pressure = pressure
        self.download = download
        self.upload = upload
        self.gpu = gpu
        self.temperature = temperature
        self.power = power
        self.battery = battery
    }
}

/// 查询结果：一个时间桶内的平均值与峰值
public struct HistoryPoint: Sendable, Equatable {
    public var date: Date
    public var cpu: Double?
    public var cpuMax: Double?
    public var memory: Double?
    public var pressure: Int?
    public var download: Double?
    public var upload: Double?
    public var gpu: Double?
    public var temperature: Double?
    public var power: Double?
    public var battery: Double?
    /// 以下是桶内各分钟平均值里的最大值（温度是各分钟峰值的平均），导出时与平均值一起给出
    public var memoryMax: Double?
    public var downloadMax: Double?
    public var uploadMax: Double?
    public var gpuMax: Double?
    public var temperatureAverage: Double?
    public var powerMax: Double?
}

/// 本机 SQLite 历史库（~/Library/Application Support/OpenStats/history.sqlite）。
/// 最近 8 天逐分钟存在 samples 表（约 1.1 万行）；保留时长选 30 / 90 天时，更早的数据每小时合成一行
/// 存进 samples_hourly，90 天也只多约 2000 行
public actor HistoryDatabase {
    public enum Error: Swift.Error {
        case open(String)
    }

    /// 逐分钟记录保留的时长：比 7 天的查看范围多一天，7 天视图始终是满的
    public static let retention: TimeInterval = 8 * 24 * 60 * 60
    /// 可选的保留天数
    public static let retentionOptions = [7, 30, 90]

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenStats/history.sqlite")
    }

    nonisolated(unsafe) private var db: OpaquePointer?

    public init(url: URL = HistoryDatabase.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? tr("无法打开")
            sqlite3_close(handle)
            throw Error.open(message)
        }
        db = handle
        let schema = """
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS samples (
            minute INTEGER PRIMARY KEY,
            cpu REAL, cpu_max REAL, memory REAL, pressure INTEGER,
            download REAL, upload REAL, gpu REAL, temperature REAL, power REAL, battery REAL
        );
        CREATE TABLE IF NOT EXISTS samples_hourly (
            hour INTEGER PRIMARY KEY,
            cpu REAL, cpu_max REAL, memory REAL, pressure INTEGER,
            download REAL, upload REAL, gpu REAL, temperature REAL, power REAL, battery REAL,
            memory_max REAL, download_max REAL, upload_max REAL, gpu_max REAL, temperature_avg REAL, power_max REAL
        );
        """
        guard sqlite3_exec(handle, schema, nil, nil, nil) == SQLITE_OK else {
            let message = String(cString: sqlite3_errmsg(handle))
            sqlite3_close(handle)
            db = nil
            throw Error.open(message)
        }
        // 旧库没有 battery 列：加上；新库已经有，这句报“列已存在”，忽略
        sqlite3_exec(handle, "ALTER TABLE samples ADD COLUMN battery REAL", nil, nil, nil)
    }

    deinit {
        sqlite3_close(db)
    }

    public func insert(_ record: HistoryRecord) {
        let sql = """
        INSERT OR REPLACE INTO samples (minute, cpu, cpu_max, memory, pressure, download, upload, gpu, temperature, power, battery)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(record.minute))
        let values: [Double?] = [record.cpu, record.cpuMax, record.memory, record.pressure.map(Double.init),
                                 record.download, record.upload, record.gpu, record.temperature, record.power, record.battery]
        for (index, value) in values.enumerated() {
            let position = Int32(index + 2)
            if let value, value.isFinite {
                sqlite3_bind_double(statement, position, value)
            } else {
                sqlite3_bind_null(statement, position)
            }
        }
        sqlite3_step(statement)
    }

    /// 按 bucket 秒汇总：平均值取平均，CPU 峰值、内存压力、温度取最大。
    /// 逐分钟与按小时的两张表合在一起查；小时行的峰值列直接用它自己存的峰值
    public func query(from start: Date, to end: Date, bucket: Int) -> [HistoryPoint] {
        let size = max(60, bucket)
        let sql = """
        SELECT (minute / ?) * ? AS slot, AVG(cpu), MAX(cpu_max), AVG(memory), MAX(pressure),
               AVG(download), AVG(upload), AVG(gpu), MAX(temperature), AVG(power), AVG(battery),
               MAX(memory_max), MAX(download_max), MAX(upload_max), MAX(gpu_max), AVG(temperature_avg), MAX(power_max)
        FROM (
            SELECT minute, cpu, cpu_max, memory, pressure, download, upload, gpu, temperature, power, battery,
                   memory AS memory_max, download AS download_max, upload AS upload_max, gpu AS gpu_max,
                   temperature AS temperature_avg, power AS power_max
            FROM samples WHERE minute >= ?3 AND minute < ?4
            UNION ALL
            SELECT hour, cpu, cpu_max, memory, pressure, download, upload, gpu, temperature, power, battery,
                   memory_max, download_max, upload_max, gpu_max, temperature_avg, power_max
            FROM samples_hourly WHERE hour >= ?3 AND hour < ?4
        )
        GROUP BY slot ORDER BY slot
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(size))
        sqlite3_bind_int64(statement, 2, Int64(size))
        sqlite3_bind_int64(statement, 3, Int64(start.timeIntervalSince1970))
        sqlite3_bind_int64(statement, 4, Int64(end.timeIntervalSince1970))

        func double(_ column: Int32) -> Double? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : sqlite3_column_double(statement, column)
        }
        var points: [HistoryPoint] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            points.append(HistoryPoint(date: Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(statement, 0))),
                                       cpu: double(1), cpuMax: double(2), memory: double(3), pressure: double(4).map { Int($0) },
                                       download: double(5), upload: double(6), gpu: double(7), temperature: double(8), power: double(9),
                                       battery: double(10), memoryMax: double(11), downloadMax: double(12), uploadMax: double(13),
                                       gpuMax: double(14), temperatureAverage: double(15), powerMax: double(16)))
        }
        return points
    }

    /// 早于 date 的逐分钟记录按小时合成一行写进 samples_hourly，再从 samples 删掉。
    /// date 向下取整到整点，同一小时的分钟记录总是一次合完；同一小时已有小时行时（比如之后补写了迟到的分钟）
    /// 与它合并：平均值按分钟数加权，峰值取较大者
    public func compact(before date: Date) {
        let cutoff = Int64(date.timeIntervalSince1970) / 3600 * 3600
        let sql = """
        BEGIN;
        CREATE TEMP TABLE IF NOT EXISTS pending_hours (
            hour INTEGER PRIMARY KEY, minutes INTEGER,
            cpu REAL, cpu_n INTEGER, cpu_max REAL, memory REAL, memory_n INTEGER, pressure INTEGER,
            download REAL, download_n INTEGER, upload REAL, upload_n INTEGER, gpu REAL, gpu_n INTEGER,
            temperature REAL, power REAL, power_n INTEGER, battery REAL, battery_n INTEGER,
            memory_max REAL, download_max REAL, upload_max REAL, gpu_max REAL, temperature_avg REAL, temperature_n INTEGER, power_max REAL
        );
        DELETE FROM pending_hours;
        INSERT INTO pending_hours
        SELECT (minute / 3600) * 3600, COUNT(*),
               AVG(cpu), COUNT(cpu), MAX(cpu_max), AVG(memory), COUNT(memory), MAX(pressure),
               AVG(download), COUNT(download), AVG(upload), COUNT(upload), AVG(gpu), COUNT(gpu),
               MAX(temperature), AVG(power), COUNT(power), AVG(battery), COUNT(battery),
               MAX(memory), MAX(download), MAX(upload), MAX(gpu), AVG(temperature), COUNT(temperature), MAX(power)
        FROM samples WHERE minute < \(cutoff) GROUP BY (minute / 3600);
        INSERT OR REPLACE INTO samples_hourly
            (hour, cpu, cpu_max, memory, pressure, download, upload, gpu, temperature, power, battery,
             memory_max, download_max, upload_max, gpu_max, temperature_avg, power_max)
        SELECT p.hour,
               \(Self.weighted("cpu")), \(Self.larger("cpu_max")), \(Self.weighted("memory")), \(Self.larger("pressure")),
               \(Self.weighted("download")), \(Self.weighted("upload")), \(Self.weighted("gpu")), \(Self.larger("temperature")),
               \(Self.weighted("power")), \(Self.weighted("battery")),
               \(Self.larger("memory_max")), \(Self.larger("download_max")), \(Self.larger("upload_max")), \(Self.larger("gpu_max")),
               \(Self.weighted("temperature_avg", count: "temperature_n")), \(Self.larger("power_max"))
        FROM pending_hours p LEFT JOIN samples_hourly h ON h.hour = p.hour;
        DELETE FROM samples WHERE minute < \(cutoff);
        DELETE FROM pending_hours;
        COMMIT;
        """
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK {
            sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
        }
    }

    /// 与已有小时行合并时的加权平均：已有行按一小时 60 分钟计
    private static func weighted(_ column: String, count: String? = nil) -> String {
        let n = "p.\(count ?? column + "_n")"
        return """
        CASE WHEN h.hour IS NULL OR h.\(column) IS NULL THEN p.\(column) \
        WHEN p.\(column) IS NULL THEN h.\(column) \
        ELSE (h.\(column) * 60 + p.\(column) * \(n)) / (60 + \(n)) END
        """
    }

    private static func larger(_ column: String) -> String {
        "CASE WHEN h.\(column) IS NULL THEN p.\(column) WHEN p.\(column) IS NULL THEN h.\(column) ELSE MAX(h.\(column), p.\(column)) END"
    }

    /// 每小时一次的整理：保留 7 天时，超过 8 天的逐分钟记录直接删除（与以前一样）；
    /// 保留 30 / 90 天时先把它们合成小时行，小时行再按保留天数（多留一天）删除
    public func maintain(now: Date = Date(), retentionDays: Int) {
        let minuteCutoff = now.addingTimeInterval(-Self.retention)
        if TimeInterval(retentionDays) * 24 * 60 * 60 < Self.retention {
            prune(before: minuteCutoff)
        } else {
            compact(before: minuteCutoff)
        }
        let hourlyCutoff = now.addingTimeInterval(-TimeInterval(retentionDays + 1) * 24 * 60 * 60)
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM samples_hourly WHERE hour < ?", -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(hourlyCutoff.timeIntervalSince1970))
        sqlite3_step(statement)
    }

    public func prune(before date: Date) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM samples WHERE minute < ?", -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int64(statement, 1, Int64(date.timeIntervalSince1970))
        sqlite3_step(statement)
    }

    public func clear() {
        sqlite3_exec(db, "DELETE FROM samples; DELETE FROM samples_hourly; VACUUM;", nil, nil, nil)
    }

    public func count() -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT (SELECT COUNT(*) FROM samples) + (SELECT COUNT(*) FROM samples_hourly)", -1, &statement, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }
}

/// 把一分钟内的多次采样合成一条记录
public struct HistoryAccumulator: Sendable {
    private var minute: Int?
    private var sums: [String: (total: Double, count: Int)] = [:]
    private var maxima: [String: Double] = [:]

    public init() {}

    /// 加入一次采样；跨到下一分钟时返回上一分钟的记录
    public mutating func add(date: Date, cpu: Double?, memory: Double?, pressure: Int?, download: Double?, upload: Double?,
                             gpu: Double?, temperature: Double?, power: Double?, battery: Double? = nil) -> HistoryRecord? {
        let current = Int(date.timeIntervalSince1970) / 60 * 60
        var finished: HistoryRecord?
        if let minute, minute != current {
            finished = record(for: minute)
            sums = [:]
            maxima = [:]
        }
        minute = current
        func average(_ key: String, _ value: Double?) {
            guard let value, value.isFinite else { return }
            let entry = sums[key] ?? (0, 0)
            sums[key] = (entry.total + value, entry.count + 1)
        }
        func peak(_ key: String, _ value: Double?) {
            guard let value, value.isFinite else { return }
            maxima[key] = max(maxima[key] ?? value, value)
        }
        average("cpu", cpu); peak("cpu", cpu)
        average("memory", memory)
        peak("pressure", pressure.map(Double.init))
        average("download", download)
        average("upload", upload)
        average("gpu", gpu)
        peak("temperature", temperature)
        average("power", power)
        average("battery", battery)
        return finished
    }

    /// 退出或暂停时写入当前这一分钟
    public mutating func flush() -> HistoryRecord? {
        guard let minute, !sums.isEmpty || !maxima.isEmpty else { return nil }
        defer {
            self.minute = nil
            sums = [:]
            maxima = [:]
        }
        return record(for: minute)
    }

    private func record(for minute: Int) -> HistoryRecord {
        func mean(_ key: String) -> Double? { sums[key].map { $0.total / Double($0.count) } }
        return HistoryRecord(minute: minute, cpu: mean("cpu"), cpuMax: maxima["cpu"], memory: mean("memory"),
                             pressure: maxima["pressure"].map { Int($0) }, download: mean("download"), upload: mean("upload"),
                             gpu: mean("gpu"), temperature: maxima["temperature"], power: mean("power"), battery: mean("battery"))
    }
}
