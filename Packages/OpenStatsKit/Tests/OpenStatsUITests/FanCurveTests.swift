import Foundation
@testable import Metrics
import SMC
import Testing
@testable import OpenStatsUI

private func curve(_ pairs: [(Double, Double)]) -> FanCurve {
    FanCurve(points: pairs.map { FanCurvePoint(temperature: $0.0, level: $0.1) })!
}

@Suite struct FanCurveTests {
    @Test func interpolatesLinearlyAndClampsAtEnds() {
        let c = curve([(40, 0), (60, 0.5), (80, 1)])
        #expect(c.level(at: 20) == 0)
        #expect(c.level(at: 40) == 0)
        #expect(c.level(at: 50) == 0.25)
        #expect(c.level(at: 60) == 0.5)
        #expect(abs(c.level(at: 75) - 0.875) < 1e-9)
        #expect(c.level(at: 100) == 1)
        #expect(c.level(at: .nan) == 1)
    }

    @Test func normalizesPoints() {
        // 乱序、越界、过近的点被整理
        let c = curve([(90, 1.4), (40, -0.2), (40.4, 0.3), (200, 0.5)])
        #expect(c.points.map(\.temperature) == [40, 90, 105])
        #expect(c.points.map(\.level) == [0, 1, 0.5])
        #expect(FanCurve(points: [FanCurvePoint(temperature: 50, level: 0.5)]) == nil)
        #expect(FanCurve(points: [FanCurvePoint(temperature: 50, level: 0.5), FanCurvePoint(temperature: 50.2, level: 1)]) == nil)
        let many = (0..<12).map { FanCurvePoint(temperature: Double(40 + $0 * 5), level: 0.5) }
        #expect(FanCurve(points: many)?.points.count == FanCurve.maximumPoints)
    }

    @Test func movingKeepsOrder() {
        let c = curve([(40, 0), (60, 0.5), (80, 1)])
        let moved = c.moving(1, to: FanCurvePoint(temperature: 95, level: 1.3))
        #expect(moved.points[1] == FanCurvePoint(temperature: 79, level: 1))
        let left = c.moving(1, to: FanCurvePoint(temperature: 10, level: -1))
        #expect(left.points[1] == FanCurvePoint(temperature: 41, level: 0))
        let first = c.moving(0, to: FanCurvePoint(temperature: 0, level: 0.2))
        #expect(first.points[0].temperature == FanCurve.temperatureRange.lowerBound)
    }

    @Test func insertsAndRemoves() throws {
        let c = curve([(40, 0), (60, 0.5)])
        let inserted = try #require(c.inserting(after: 0))
        #expect(inserted.index == 1)
        #expect(inserted.curve.points[1] == FanCurvePoint(temperature: 50, level: 0.25))
        let appended = try #require(c.inserting(after: 1))
        #expect(appended.curve.points.last == FanCurvePoint(temperature: 65, level: 0.5))
        // 最高温度处无法再往后加：改为插到前面
        let top = curve([(90, 0.5), (105, 1)])
        #expect(top.inserting(after: 1)?.curve.points.map(\.temperature) == [90, 97, 105])
        // 相邻点没有空隙
        #expect(curve([(40, 0), (41, 1)]).inserting(after: 0) == nil)
        #expect(c.removing(0) == nil)
        #expect(inserted.curve.removing(1)?.points == c.points)
    }

    @Test func codableRoundTrip() throws {
        let c = curve([(45, 0.1), (70, 0.6), (90, 1)])
        let data = try JSONEncoder().encode(c)
        #expect(try JSONDecoder().decode(FanCurve.self, from: data) == c)
        let bad = Data(#"{"points":[{"temperature":50,"level":0.5}]}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(FanCurve.self, from: bad) }
    }

    @Test func presetsAreValidAndOrdered() throws {
        for preset in FanCurvePreset.allCases where preset != .custom {
            let c = try #require(preset.curve)
            #expect(c.points.count >= 2)
            #expect(c.points.last?.level == 1)
        }
        // 同一温度下：安静 ≤ 均衡 ≤ 性能
        for t in stride(from: 30.0, through: 105, by: 5) {
            let quiet = FanCurvePreset.quiet.curve!.level(at: t)
            let balanced = FanCurvePreset.balanced.curve!.level(at: t)
            let performance = FanCurvePreset.performance.curve!.level(at: t)
            #expect(quiet <= balanced && balanced <= performance)
        }
    }

    @Test func sourcePicksTemperature() {
        let summaries = [
            TemperatureSummary(group: .cpu, average: 55, maximum: 70, sensorCount: 8),
            TemperatureSummary(group: .gpu, average: 50, maximum: 62, sensorCount: 4),
            TemperatureSummary(group: .battery, average: 33, maximum: 75, sensorCount: 2),
        ]
        #expect(FanCurveSource.cpuMaximum.temperature(in: summaries) == 70)
        #expect(FanCurveSource.cpuAverage.temperature(in: summaries) == 55)
        #expect(FanCurveSource.gpu.temperature(in: summaries) == 62)
        #expect(FanCurveSource.hottest.temperature(in: summaries) == 75)
        // 没有 GPU 读数时退回整机最高
        #expect(FanCurveSource.gpu.temperature(in: Array(summaries.prefix(1))) == 70)
        #expect(FanCurveSource.cpuMaximum.temperature(in: []) == nil)
    }
}

@Suite struct FanCurveRegulatorTests {
    @Test func hysteresisDelaysFalling() {
        let h = { FanCurveRegulator.hysteresisTemperature(previous: $0, current: $1, band: 3) }
        #expect(h(nil, 60) == 60)
        #expect(h(60, 65) == 65)       // 升温立即跟随
        #expect(h(65, 63) == 65)       // 降 2°C 不动
        #expect(h(65, 62) == 65)       // 降 3°C 刚好不动
        #expect(h(65, 60) == 63)       // 降超过 3°C 后保持 3°C 差距跟随
    }

    @Test func smoothingLimitsStep() {
        let s = { FanCurveRegulator.smoothedLevel(previous: $0, target: $1, elapsed: $2, risePerSecond: 0.1, fallPerSecond: 0.02) }
        #expect(s(nil, 0.7, 1) == 0.7)                    // 第一次直接取目标
        #expect(abs(s(0.2, 0.7, 1) - 0.3) < 1e-9)          // 升速每秒最多 10%
        #expect(abs(s(0.2, 0.7, 2) - 0.4) < 1e-9)
        #expect(abs(s(0.5, 0.1, 1) - 0.48) < 1e-9)         // 降速每秒最多 2%
        #expect(s(0.5, 0.52, 1) == 0.52)                   // 不越过目标
        #expect(abs(s(0.2, 1, 100) - 0.7) < 1e-9)          // 间隔最多按 5 秒算
        #expect(s(0.5, 1.5, 0) == 0.5)
    }

    @Test func commitsOnlyMeaningfulChanges() {
        #expect(FanCurveRegulator.shouldCommit(0.4, committed: nil))
        #expect(!FanCurveRegulator.shouldCommit(0.42, committed: 0.4))
        #expect(FanCurveRegulator.shouldCommit(0.45, committed: 0.4))
        #expect(FanCurveRegulator.shouldCommit(1, committed: 0.99))   // 到达最高转速
        #expect(FanCurveRegulator.shouldCommit(0, committed: 0.01))   // 到达最低转速
        #expect(!FanCurveRegulator.shouldCommit(1, committed: 1))
    }

    @Test func regulatorDampsOscillation() throws {
        let c = curve([(40, 0), (60, 0.5), (80, 1)])
        var regulator = FanCurveRegulator()
        #expect(regulator.update(temperature: 60, curve: c, elapsed: 0) == 0.5)
        regulator.confirm(0.5)
        // 温度在 58～60°C 之间来回：迟滞内，不下发
        for t in [58.0, 60, 59, 58, 60] {
            #expect(regulator.update(temperature: t, curve: c, elapsed: 1) == nil)
            #expect(regulator.level == 0.5)
        }
        // 升温到 70°C：每秒最多升 15%
        let riseCommit = regulator.update(temperature: 70, curve: c, elapsed: 1)
        let rise = try #require(riseCommit)
        #expect(abs(rise - 0.65) < 1e-9)
        regulator.confirm(rise)
        // 降到 50°C：迟滞后按 53°C 计算，目标 0.325，每秒最多降 4%
        let fallCommit = regulator.update(temperature: 50, curve: c, elapsed: 1)
        let fall = try #require(fallCommit)
        #expect(abs(fall - 0.61) < 1e-9)
        #expect(regulator.temperature == 53)
    }

    @Test func unconfirmedCommitIsRetried() {
        let c = curve([(40, 0), (80, 1)])
        var regulator = FanCurveRegulator()
        #expect(regulator.update(temperature: 60, curve: c, elapsed: 0) == 0.5)
        // 上次下发失败（没有 confirm）：下一次仍会下发
        #expect(regulator.update(temperature: 60, curve: c, elapsed: 1) == 0.5)
        regulator.confirm(0.5)
        #expect(regulator.update(temperature: 60, curve: c, elapsed: 1) == nil)
        regulator.reset()
        #expect(regulator.level == nil && regulator.committed == nil)
    }
}

@MainActor
@Suite struct FanCurveSettingsTests {
    @Test func persistsPresetSourceAndCustomCurve() {
        let name = "FanCurveSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }

        let settings = FanCurveSettings(defaults: defaults)
        #expect(settings.preset == .balanced)
        #expect(settings.source == .cpuMaximum)
        #expect(settings.curve == FanCurvePreset.balanced.curve)

        settings.preset = .quiet
        let edited = settings.curve.moving(0, to: FanCurvePoint(temperature: 48, level: 0.1))
        settings.edit(edited)
        settings.source = .hottest
        #expect(settings.preset == .custom)

        let reloaded = FanCurveSettings(defaults: defaults)
        #expect(reloaded.preset == .custom)
        #expect(reloaded.source == .hottest)
        #expect(reloaded.curve == edited)
        reloaded.preset = .performance
        #expect(reloaded.curve == FanCurvePreset.performance.curve)
        #expect(reloaded.customCurve == edited)
    }

    @Test func rpmMapsLevelToFanRange() {
        let fan = FanState(id: 0, current: 0, minimum: 1000, maximum: 5000, target: 0, isManual: false)
        #expect(FanController.rpm(for: fan, level: 0) == 1000)
        #expect(FanController.rpm(for: fan, level: 0.5) == 3000)
        #expect(FanController.rpm(for: fan, level: 2) == 5000)
    }
}
