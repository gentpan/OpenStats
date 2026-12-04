import Foundation
import SQLite3
import Testing
@testable import Metrics

@Suite struct HistoryRetentionTests {
    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString).sqlite")
    }

    private func remove(_ url: URL) {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix)) // SAFE: 测试自己的临时库
        }
    }

    /// 旧版本建的库：只有 samples 表，还没有 battery 列
    private func makeLegacyDatabase(at url: URL, rows: [(minute: Int, cpu: Double)]) {
        var handle: OpaquePointer?
        sqlite3_open(url.path, &handle)
        sqlite3_exec(handle, """
        CREATE TABLE samples (minute INTEGER PRIMARY KEY, cpu REAL, cpu_max REAL, memory REAL, pressure INTEGER,
                              download REAL, upload REAL, gpu REAL, temperature REAL, power REAL);
        """, nil, nil, nil)
        for row in rows {
            sqlite3_exec(handle, "INSERT INTO samples (minute, cpu, cpu_max) VALUES (\(row.minute), \(row.cpu), \(row.cpu))", nil, nil, nil)
        }
        sqlite3_close(handle)
    }

    @Test func opensALegacyDatabaseAndKeepsItsRows() async throws {
        let url = temporaryURL()
        defer { remove(url) }
        let hour = 1_800_000_000 / 3600 * 3600
        makeLegacyDatabase(at: url, rows: [(hour, 0.2), (hour + 60, 0.4)])

        let database = try HistoryDatabase(url: url)
        #expect(await database.count() == 2)
        await database.insert(HistoryRecord(minute: hour + 120, cpu: 0.6, battery: 0.5))
        let points = await database.query(from: Date(timeIntervalSince1970: TimeInterval(hour)),
                                          to: Date(timeIntervalSince1970: TimeInterval(hour + 3600)), bucket: 3600)
        #expect(points.count == 1)
        #expect(abs((points.first?.cpu ?? 0) - 0.4) < 1e-9)
        #expect(points.first?.battery == 0.5)

        // 合成小时行也能在旧库上进行
        await database.compact(before: Date(timeIntervalSince1970: TimeInterval(hour + 3600)))
        #expect(await database.count() == 1)
    }

    @Test func compactsOldMinutesIntoHourlyRows() async throws {
        let url = temporaryURL()
        defer { remove(url) }
        let database = try HistoryDatabase(url: url)
        let hour = 1_800_000_000 / 3600 * 3600
        // 两个整小时，每小时 60 条；第三个小时只有 10 条，不在截止时间之前
        for index in 0..<130 {
            await database.insert(HistoryRecord(minute: hour + index * 60, cpu: Double(index % 2), cpuMax: Double(index) / 200,
                                                memory: index == 10 ? 0.9 : 0.5, pressure: index == 70 ? 4 : 1,
                                                download: Double(index), upload: nil, temperature: index == 3 ? 80 : 50))
        }
        #expect(await database.count() == 130)

        // 截止时间落在第三个小时中间：向下取整，只合并前两个小时
        await database.compact(before: Date(timeIntervalSince1970: TimeInterval(hour + 2 * 3600 + 300)))
        #expect(await database.count() == 2 + 10)

        let points = await database.query(from: Date(timeIntervalSince1970: TimeInterval(hour)),
                                          to: Date(timeIntervalSince1970: TimeInterval(hour + 2 * 3600)), bucket: 3600)
        #expect(points.count == 2)
        let first = try #require(points.first)
        #expect(abs((first.cpu ?? 0) - 0.5) < 1e-9)
        #expect(abs((first.cpuMax ?? 0) - 59.0 / 200) < 1e-9)
        #expect(first.memoryMax == 0.9)
        #expect(first.temperature == 80)
        #expect(first.pressure == 1)
        #expect(first.upload == nil)
        #expect(abs((first.download ?? 0) - 29.5) < 1e-9)
        #expect(first.downloadMax == 59)
        #expect(points.last?.pressure == 4)

        // 再合一次不会重复，也不会把已合好的小时弄乱
        await database.compact(before: Date(timeIntervalSince1970: TimeInterval(hour + 2 * 3600)))
        #expect(await database.count() == 12)
        let again = await database.query(from: Date(timeIntervalSince1970: TimeInterval(hour)),
                                         to: Date(timeIntervalSince1970: TimeInterval(hour + 3600)), bucket: 3600)
        #expect(again.first == first)
    }

    @Test func lateMinutesMergeIntoAnExistingHour() async throws {
        let url = temporaryURL()
        defer { remove(url) }
        let database = try HistoryDatabase(url: url)
        let hour = 1_800_000_000 / 3600 * 3600
        for index in 0..<60 {
            await database.insert(HistoryRecord(minute: hour + index * 60, cpu: 0.2, cpuMax: 0.3))
        }
        await database.compact(before: Date(timeIntervalSince1970: TimeInterval(hour + 3600)))
        // 合完之后又补写了同一小时的一分钟
        await database.insert(HistoryRecord(minute: hour + 30, cpu: 0.8, cpuMax: 0.9))
        await database.compact(before: Date(timeIntervalSince1970: TimeInterval(hour + 3600)))
        #expect(await database.count() == 1)
        let point = await database.query(from: Date(timeIntervalSince1970: TimeInterval(hour)),
                                         to: Date(timeIntervalSince1970: TimeInterval(hour + 3600)), bucket: 3600).first
        #expect(abs((point?.cpu ?? 0) - (0.2 * 60 + 0.8) / 61) < 1e-9)
        #expect(point?.cpuMax == 0.9)
    }

    @Test func maintainFollowsTheRetention() async throws {
        let url = temporaryURL()
        defer { remove(url) }
        let database = try HistoryDatabase(url: url)
        let now = Date(timeIntervalSince1970: TimeInterval(1_800_000_000 / 3600 * 3600))
        let day = 24 * 60 * 60
        let nowMinute = Int(now.timeIntervalSince1970)
        // 1 天前、10 天前、40 天前各一小时的数据
        for daysAgo in [1, 10, 40] {
            for index in 0..<60 {
                await database.insert(HistoryRecord(minute: nowMinute - daysAgo * day + index * 60, cpu: 0.5))
            }
        }
        #expect(await database.count() == 180)

        // 保留 30 天：10 天前的合成 1 行，40 天前的删掉，1 天前的保持逐分钟
        await database.maintain(now: now, retentionDays: 30)
        #expect(await database.count() == 61)

        // 改回 7 天：小时行也删掉
        await database.maintain(now: now, retentionDays: 7)
        #expect(await database.count() == 60)

        await database.clear()
        #expect(await database.count() == 0)
    }

    @Test func sevenDayRetentionDeletesLikeBefore() async throws {
        let url = temporaryURL()
        defer { remove(url) }
        let database = try HistoryDatabase(url: url)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let nowMinute = Int(now.timeIntervalSince1970) / 60 * 60
        await database.insert(HistoryRecord(minute: nowMinute - 9 * 24 * 3600, cpu: 0.1))
        await database.insert(HistoryRecord(minute: nowMinute - 7 * 24 * 3600, cpu: 0.1))
        await database.maintain(now: now, retentionDays: 7)
        #expect(await database.count() == 1)
    }
}

@Suite struct HistoryExportTests {
    private let points = [
        HistoryPoint(date: Date(timeIntervalSince1970: 1_800_000_000), cpu: 0.25, cpuMax: 0.5, memory: 0.5, pressure: 2,
                     download: 1024, upload: 12.5, gpu: nil, temperature: 61.25, power: 7, battery: nil,
                     memoryMax: 0.625, downloadMax: 4096, uploadMax: 20, gpuMax: nil, temperatureAverage: 55, powerMax: 9.5),
        HistoryPoint(date: Date(timeIntervalSince1970: 1_800_000_300), cpu: 1.0 / 3),
    ]

    @Test func csvHasHeaderTimestampsAndEmptyCells() {
        let lines = HistoryExport.csv(points).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines.count == 4)   // 表头 + 2 行 + 末尾换行
        let header = lines[0].split(separator: ",").map(String.init)
        #expect(header.prefix(4) == ["timestamp", "unix", "cpu_avg", "cpu_max"])
        #expect(header.contains("memory_pressure_max"))
        #expect(header.count == HistoryExport.columns.count + 2)

        let first = lines[1].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        #expect(first.count == header.count)
        #expect(first[0] == "2027-01-15T08:00:00Z")
        #expect(first[1] == "1800000000")
        #expect(first[2] == "0.25")
        #expect(first[header.firstIndex(of: "download_bps_max")!] == "4096")
        #expect(first[header.firstIndex(of: "gpu_avg")!] == "")
        #expect(first[header.firstIndex(of: "memory_pressure_max")!] == "2")
        #expect(first[header.firstIndex(of: "cpu_temperature_max")!] == "61.25")

        let second = lines[2].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        #expect(second[2] == "0.333333")
        #expect(second.dropFirst(3).allSatisfy { $0.isEmpty })
        #expect(lines[3].isEmpty)
    }

    @Test func jsonHasOneObjectPerPointWithNulls() throws {
        let data = HistoryExport.data(points, format: .json)
        let rows = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(rows.count == 2)
        #expect(rows[0]["unix"] as? Int == 1_800_000_000)
        #expect(rows[0]["timestamp"] as? String == "2027-01-15T08:00:00Z")
        #expect(rows[0]["power_watts_max"] as? Double == 9.5)
        #expect(rows[0]["gpu_avg"] is NSNull)
        #expect(rows[1]["cpu_max"] is NSNull)
        #expect(Set(rows[0].keys).count == HistoryExport.columns.count + 2)
        #expect(String(decoding: HistoryExport.json([]), as: UTF8.self).filter { !$0.isWhitespace } == "[]")
    }

    @Test func numbersAvoidExponentsAndTrailingZeros() {
        #expect(HistoryExport.number(3) == "3")
        #expect(HistoryExport.number(0.1) == "0.1")
        #expect(HistoryExport.number(1e-9) == "0")
        #expect(HistoryExport.number(123456.789) == "123456.789")
        #expect(HistoryExport.number(.nan) == "")
    }
}
