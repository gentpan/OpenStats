import Foundation
@testable import Metrics
@testable import OpenStatsUI
import SMC
import Testing

@Suite struct CustomAlertRuleTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func rule(duration: TimeInterval = 60, cooldown: TimeInterval = 600, recovery: Bool = false) -> CustomAlertRule {
        CustomAlertRule(metric: .cpuLoad, comparison: .above, threshold: 90,
                        duration: duration, cooldown: cooldown, notifyOnRecovery: recovery)
    }

    @Test func firesOnlyAfterDuration() {
        let rule = rule(duration: 60)
        var state = CustomAlertState()
        #expect(rule.step(value: 95, state: &state, now: start) == nil)
        #expect(rule.step(value: 95, state: &state, now: start + 30) == nil)
        #expect(rule.step(value: 95, state: &state, now: start + 60) == .triggered)
        // 同一段状况只提醒一次
        #expect(rule.step(value: 95, state: &state, now: start + 600) == nil)
    }

    @Test func dipBelowThresholdRestartsTimer() {
        let rule = rule(duration: 60)
        var state = CustomAlertState()
        _ = rule.step(value: 95, state: &state, now: start)
        #expect(rule.step(value: 50, state: &state, now: start + 40) == nil)
        #expect(rule.step(value: 95, state: &state, now: start + 70) == nil)
        #expect(rule.step(value: 95, state: &state, now: start + 129) == nil)
        #expect(rule.step(value: 95, state: &state, now: start + 130) == .triggered)
    }

    @Test func zeroDurationFiresImmediately() {
        let rule = rule(duration: 0)
        var state = CustomAlertState()
        #expect(rule.step(value: 90, state: &state, now: start) == .triggered)
    }

    @Test func cooldownSuppressesNextEpisode() {
        let rule = rule(duration: 0, cooldown: 600)
        var state = CustomAlertState()
        #expect(rule.step(value: 95, state: &state, now: start) == .triggered)
        #expect(rule.step(value: 10, state: &state, now: start + 10) == nil)
        // 冷却期内再次超过阈值不提醒
        #expect(rule.step(value: 95, state: &state, now: start + 20) == nil)
        #expect(rule.step(value: 95, state: &state, now: start + 599) == nil)
        // 状况一直持续到冷却结束，补发一次
        #expect(rule.step(value: 95, state: &state, now: start + 600) == .triggered)
    }

    @Test func recoveryNotifiesOnlyWhenEnabledAndFired() {
        var state = CustomAlertState()
        let quiet = rule(duration: 0, recovery: false)
        _ = quiet.step(value: 95, state: &state, now: start)
        #expect(quiet.step(value: 10, state: &state, now: start + 5) == nil)

        state = CustomAlertState()
        let loud = rule(duration: 60, recovery: true)
        // 没提醒过的状况消失时不算恢复
        _ = loud.step(value: 95, state: &state, now: start)
        #expect(loud.step(value: 10, state: &state, now: start + 30) == nil)
        _ = loud.step(value: 95, state: &state, now: start + 40)
        #expect(loud.step(value: 95, state: &state, now: start + 100) == .triggered)
        #expect(loud.step(value: 10, state: &state, now: start + 110) == .recovered)
        #expect(loud.step(value: 10, state: &state, now: start + 120) == nil)
    }

    @Test func missingReadingKeepsFiredState() {
        let rule = rule(duration: 0, recovery: true)
        var state = CustomAlertState()
        #expect(rule.step(value: 95, state: &state, now: start) == .triggered)
        #expect(rule.step(value: nil, state: &state, now: start + 5) == nil)
        #expect(rule.step(value: 95, state: &state, now: start + 10) == nil)
        #expect(rule.step(value: 10, state: &state, now: start + 15) == .recovered)
    }

    @Test func belowComparison() {
        let rule = CustomAlertRule(metric: .batteryLevel, duration: 0)
        #expect(rule.comparison == .below)
        #expect(rule.threshold == 20)
        var state = CustomAlertState()
        #expect(rule.step(value: 50, state: &state, now: start) == nil)
        #expect(rule.step(value: 20, state: &state, now: start + 1) == .triggered)
    }

    @Test func changingMetricResetsDefaults() {
        var rule = CustomAlertRule(metric: .cpuLoad, threshold: 50)
        rule.setMetric(.diskFree)
        #expect(rule.comparison == .below)
        #expect(rule.threshold == AlertMetric.diskFree.defaultThreshold)
    }

    @Test func temperatureThresholdConvertsForFahrenheit() {
        let metric = AlertMetric.cpuTemperature
        #expect(metric.displayThreshold(100, fahrenheit: true) == 212)
        #expect(abs(metric.storedThreshold(212, fahrenheit: true) - 100) < 0.0001)
        #expect(AlertMetric.cpuLoad.displayThreshold(90, fahrenheit: true) == 90)
    }

    @Test func decodingSkipsUnknownRulesAndFillsDefaults() throws {
        let json = """
        [{"metric":"cpuLoad","threshold":80},
         {"metric":"somethingNew","threshold":1},
         {"id":"8C6E1B9A-4F7B-4C35-9C0E-2B1F2D7C4A11","metric":"fanSpeed","comparison":"below","threshold":1000,
          "duration":10,"cooldown":300,"notifyOnRecovery":true,"isEnabled":false}]
        """
        let rules = CustomAlertRule.decode(Data(json.utf8))
        #expect(rules.count == 2)
        #expect(rules[0].metric == .cpuLoad && rules[0].comparison == .above && rules[0].duration == 60 && rules[0].isEnabled)
        #expect(rules[1].metric == .fanSpeed && rules[1].comparison == .below && rules[1].notifyOnRecovery && !rules[1].isEnabled)
        #expect(CustomAlertRule.decode(CustomAlertRule.encode(rules)) == rules)
        #expect(CustomAlertRule.decode(nil).isEmpty)
    }

    @Test @MainActor func rulesPersistInSettings() {
        let name = "CustomAlertRuleTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        #expect(settings.customAlertRules.isEmpty)
        settings.customAlertRules = [CustomAlertRule(metric: .swapUsed, threshold: 8)]
        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.customAlertRules == settings.customAlertRules)
    }

    @Test @MainActor func readingsUseRuleUnits() {
        let store = MetricsStore()
        var snapshot = MetricsSnapshot()
        snapshot.cpu = CPULoad(total: 0.5, user: 0.3, system: 0.2, perCore: [], loadAverage: [])
        snapshot.network = NetworkRate(downloadBytesPerSecond: 2 * 1_048_576, uploadBytesPerSecond: 0,
                                       totalDownloaded: 0, totalUploaded: 0)
        snapshot.disk = DiskUsage(volumeName: "Macintosh HD", total: 500_000_000_000, available: 25_000_000_000)
        snapshot.sensors = SensorReadings(temperatures: [TemperatureSummary(group: .gpu, average: 50, maximum: 61, sensorCount: 2)], fans: [])
        store.apply(snapshot)
        let readings = AlertReadings(store: store)
        #expect(readings[.cpuLoad] == 50)
        #expect(readings[.networkDownload] == 2)
        #expect(readings[.diskFree] == 25)
        #expect(readings[.gpuTemperature] == 61)
        #expect(readings[.cpuTemperature] == nil)
    }

    @Test func demandIncludesEnabledRulesOnly() {
        var demand = MetricsDemand()
        demand.include([CustomAlertRule(metric: .diskWrite), CustomAlertRule(metric: .gpuTemperature),
                        CustomAlertRule(metric: .fanSpeed, isEnabled: false)])
        #expect(demand.diskActivity)
        #expect(!demand.diskDetail)
        #expect(demand.temperatures == [.gpu])
        #expect(!demand.fans)
    }
}
