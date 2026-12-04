import Foundation
import Testing
@testable import Metrics

@Suite struct WidgetShareTests {
    @Test func commandURLsRoundTrip() {
        for command in WidgetCommand.allCases {
            #expect(command.url.absoluteString == "openstats://command/\(command.rawValue)")
            #expect(WidgetCommand(url: command.url) == command)
            #expect(WidgetCommand(notificationName: command.notificationName) == command)
        }
    }

    @Test func loginCallbackAndUnknownLinksAreNotCommands() {
        #expect(WidgetCommand(url: URL(string: "openstats://auth/callback?code=abc")!) == nil)
        #expect(WidgetCommand(url: URL(string: "openstats://command/rm-rf")!) == nil)
        #expect(WidgetCommand(url: URL(string: "https://command/open")!) == nil)
        #expect(WidgetCommand(url: URL(string: "OPENSTATS://Command/open")!) == .open)
        #expect(WidgetCommand(notificationName: "com.openstats.command.unknown") == nil)
    }

    @Test func snapshotSurvivesWriteAndRead() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetShareTests-\(UUID().uuidString)")
            .appendingPathComponent(WidgetShare.fileName)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) } // SAFE: 测试自己建的临时目录
        let snapshot = WidgetSnapshot(date: Date(timeIntervalSince1970: 1_800_000_000), english: true, keepAwake: true,
                                      keepAwakeEnd: Date(timeIntervalSince1970: 1_800_003_600),
                                      metricsDate: Date(timeIntervalSince1970: 1_800_000_000), cpu: 0.25,
                                      downloadHistory: [1, 2, 3], cpuTemperature: 61.5,
                                      fans: [.init(current: 2000, minimum: 1200, maximum: 6000)], fanMode: "cooling",
                                      bluetooth: [.init(name: "AirPods", kind: "headphones",
                                                        levels: [.init(label: "L", percent: 40), .init(label: "R", percent: 35)])])
        try WidgetShare.write(snapshot, to: url)
        #expect(WidgetShare.read(from: url) == snapshot)
        #expect(snapshot.bluetooth?.first?.lowest == 35)
    }

    @Test func missingOrBrokenSnapshotReadsAsNil() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WidgetShareTests-\(UUID().uuidString).json")
        #expect(WidgetShare.read(from: url) == nil)
        try Data("{".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) } // SAFE: 测试自己建的临时文件
        #expect(WidgetShare.read(from: url) == nil)
    }

    @Test func snapshotLivesInTheExceptedFolder() {
        #expect(WidgetShare.snapshotURL.path.hasSuffix("/Library/Application Support/OpenStats/Widget/snapshot.json"))
        #expect(!WidgetShare.snapshotURL.path.contains("/Containers/"))
    }

    @Test func freshness() {
        let now = Date()
        var snapshot = WidgetSnapshot(date: now)
        #expect(!snapshot.hasFreshMetrics(now: now))
        snapshot.metricsDate = now.addingTimeInterval(-60)
        #expect(snapshot.hasFreshMetrics(now: now))
        snapshot.metricsDate = now.addingTimeInterval(-WidgetSnapshot.freshness - 1)
        #expect(!snapshot.hasFreshMetrics(now: now))
        // 时钟回拨后写入时间在未来很远处，也不算新
        snapshot.metricsDate = now.addingTimeInterval(3600)
        #expect(!snapshot.hasFreshMetrics(now: now))
    }

    @Test func keepAwakeEndsAtItsEndDate() {
        let now = Date()
        var snapshot = WidgetSnapshot(date: now, keepAwake: true)
        #expect(snapshot.isKeepAwakeActive(now: now))
        snapshot.keepAwakeEnd = now.addingTimeInterval(60)
        #expect(snapshot.isKeepAwakeActive(now: now))
        #expect(!snapshot.isKeepAwakeActive(now: now.addingTimeInterval(61)))
        snapshot.keepAwake = false
        #expect(!snapshot.isKeepAwakeActive(now: now))
    }

    @Test func overviewMetricsFollowOrderLimitAndBattery() {
        let all = Set(OverviewMetric.allCases)
        #expect(OverviewMetric.visible(all, hasBattery: true, limit: 3) == [.cpu, .memory, .disk])
        #expect(OverviewMetric.visible(all, hasBattery: false, limit: 4) == [.cpu, .memory, .disk, .temperature])
        #expect(OverviewMetric.visible([.temperature, .battery], hasBattery: true, limit: 4) == [.battery, .temperature])
        #expect(OverviewMetric.visible([], hasBattery: true, limit: 4) == [.cpu, .memory])
        #expect(OverviewMetric.visible([.battery], hasBattery: false, limit: 4) == [.cpu, .memory])
        #expect(OverviewMetric.visible(all, hasBattery: true, limit: 0) == [.cpu])
    }

    @Test func temperatureGaugeIsClamped() {
        #expect(OverviewMetric.temperatureFraction(55) == 0.55)
        #expect(OverviewMetric.temperatureFraction(130) == 1)
        #expect(OverviewMetric.temperatureFraction(-5) == 0)
    }
}
