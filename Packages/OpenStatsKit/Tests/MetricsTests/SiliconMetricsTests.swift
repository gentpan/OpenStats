import Foundation
import Testing
@testable import Metrics

@Suite struct PowerRailTests {
    @Test func classifiesEnergyModelChannels() {
        #expect(PowerRail.classify("ANE0") == .ane)
        #expect(PowerRail.classify("DRAM0") == .dram)
        #expect(PowerRail.classify("AVE0") == .media)
        #expect(PowerRail.classify("MSR0") == .media)
        #expect(PowerRail.classify("ISP0") == .media)
        #expect(PowerRail.classify("AVD") == .media)
        #expect(PowerRail.classify("GPU Energy") == nil)
        #expect(PowerRail.classify("CPU Energy") == nil)
        #expect(PowerRail.classify("AMCC0") == nil)
        #expect(PowerRail.classify("DCS0") == nil)
    }

    @Test func sumsChannelsPerRail() {
        let rails = PowerRail.sum(["AVE0": 0.1, "MSR0": 0.2, "ANE0": 1, "DRAM0": 2, "FAB0": 9])
        #expect(rails[.media]! > 0.299 && rails[.media]! < 0.301)
        #expect(rails[.ane] == 1)
        #expect(rails[.dram] == 2)
        #expect(rails.count == 3)
    }
}

@Suite struct EnergyBatchTrackerTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func countersUpdatingEverySample() {
        var tracker = EnergyBatchTracker()
        tracker.update(["DRAM0": 100], at: start)
        tracker.update(["DRAM0": 102], at: start + 2)   // 第一次看到变化：只起算
        #expect(tracker.watts.isEmpty)
        tracker.update(["DRAM0": 106], at: start + 4)
        #expect(tracker.watts["DRAM0"] == 2)
        #expect(tracker.window == 2)
    }

    @Test func countersUpdatingInBatches() {
        // M5：计数器约 6 分钟整批刷新一次，中间的采样都没有变化
        var tracker = EnergyBatchTracker()
        var time = start
        tracker.update(["DRAM0": 1000, "ANE0": 5], at: time)
        time += 30; tracker.update(["DRAM0": 1300, "ANE0": 5], at: time)    // 第一批：起算
        for _ in 0..<179 {
            time += 2
            tracker.update(["DRAM0": 1300, "ANE0": 5], at: time)
            #expect(tracker.watts.isEmpty)
        }
        time += 2; tracker.update(["DRAM0": 1660, "ANE0": 5.36], at: time)  // 360 秒后第二批
        #expect(tracker.window == 360)
        #expect(tracker.watts["DRAM0"] == 1)
        #expect(abs(tracker.watts["ANE0"]! - 0.001) < 1e-9)
        // 下一批之前保持这个结果
        time += 2; tracker.update(["DRAM0": 1660, "ANE0": 5.36], at: time)
        #expect(tracker.watts["DRAM0"] == 1)
    }

    @Test func interruptionRestartsTheWindow() {
        var tracker = EnergyBatchTracker()
        tracker.update(["DRAM0": 0], at: start)
        tracker.update(["DRAM0": 10], at: start + 2)
        tracker.update(["DRAM0": 20], at: start + 4)
        #expect(tracker.watts["DRAM0"] == 5)
        // 界面关了 10 分钟：期间可能刷新过几批，第一次看到的变化不能拿来算
        tracker.update(["DRAM0": 3000], at: start + 604)
        #expect(tracker.watts.isEmpty)
        tracker.update(["DRAM0": 3010], at: start + 606)
        #expect(tracker.watts["DRAM0"] == 5)
    }

    @Test func dropsResultsAfterLongSilenceAndSkipsResets() {
        var tracker = EnergyBatchTracker()
        tracker.staleAfter = 60
        tracker.update(["A": 0, "DRAM0": 0], at: start)
        tracker.update(["A": 1, "DRAM0": 1], at: start + 2)
        tracker.update(["A": 0, "DRAM0": 3], at: start + 4)   // A 被重置：跳过
        #expect(tracker.watts["A"] == nil)
        #expect(tracker.watts["DRAM0"] == 1)
        var time = start + 4
        while time < start + 70 {
            time += 2
            tracker.update(["A": 0, "DRAM0": 3], at: time)
        }
        #expect(tracker.watts.isEmpty)
    }
}

@Suite struct ThrottleDetectorTests {
    private let start = Date(timeIntervalSince1970: 2_000_000)

    private func sample(frequency: Double, load: Double = 0.9, temperature: Double? = 95, thermal: Int = 0) -> ThrottleSample {
        ThrottleSample(frequency: frequency, maxFrequency: 4500, load: load, temperature: temperature, thermalState: thermal)
    }

    @Test func singleSampleRules() {
        #expect(ThrottleDetector.looksThrottled(sample(frequency: 3000)))
        // 频率接近最高：正常
        #expect(!ThrottleDetector.looksThrottled(sample(frequency: 4200)))
        // 空闲时频率低是正常的
        #expect(!ThrottleDetector.looksThrottled(sample(frequency: 1000, load: 0.1)))
        // 不热也不算
        #expect(!ThrottleDetector.looksThrottled(sample(frequency: 3000, temperature: 70)))
        // 热状态偏高时即使温度读不到也算
        #expect(ThrottleDetector.looksThrottled(sample(frequency: 3000, temperature: nil, thermal: 1)))
        #expect(!ThrottleDetector.looksThrottled(ThrottleSample(frequency: 3000, maxFrequency: 0, load: 1, temperature: 99, thermalState: 1)))
    }

    @Test func requiresSustainedCondition() {
        var detector = ThrottleDetector()
        #expect(detector.update(sample(frequency: 3000), at: start).state == .normal)
        #expect(detector.update(sample(frequency: 3000), at: start + 2).state == .normal)
        #expect(detector.update(sample(frequency: 3000), at: start + 4).state == .throttling)
        // 恢复也要持续一段时间
        #expect(detector.update(sample(frequency: 4400), at: start + 6).state == .throttling)
        #expect(detector.update(sample(frequency: 4400), at: start + 8).state == .throttling)
        #expect(detector.update(sample(frequency: 4400), at: start + 10).state == .normal)
        // 中途打断的怀疑不累计
        _ = detector.update(sample(frequency: 3000), at: start + 12)
        _ = detector.update(sample(frequency: 4400), at: start + 14)
        #expect(detector.update(sample(frequency: 3000), at: start + 16).state == .normal)
    }

    @Test func seriousThermalStateIsImmediateAndMissingDataResets() {
        var detector = ThrottleDetector()
        let status = detector.update(sample(frequency: 4400, load: 0.2, thermal: 2), at: start)
        #expect(status.isThrottling)
        #expect(status.frequencyRatio! > 0.97)
        #expect(detector.update(nil, at: start + 2).state == .normal)
    }
}

@Suite struct EnergyFlowTests {
    @Test func splitsSystemPowerOnAdapter() throws {
        var power = PowerReading(system: 40, adapter: 60, battery: 15, gpu: 10)
        power.ane = 1
        power.dram = 2
        power.media = 0.5
        let flow = try #require(EnergyFlow.compute(power))
        #expect(flow.adapter == 60)
        #expect(flow.batteryCharge == 15)
        #expect(flow.batteryDischarge == nil)
        #expect(flow.consumers.map(\.kind) == [.cpuAndOther, .gpu, .ane, .dram, .media])
        #expect(flow.consumers.first?.watts == 26.5)
        #expect(abs(flow.consumers.map(\.watts).reduce(0, +) - 40) < 1e-9)
    }

    @Test func onBatteryAndScalesOversizedParts() throws {
        // 各模块读数时间窗口不同，加起来可能超过整机：按比例缩小，CPU 及其他为 0 时不列出
        var power = PowerReading(system: 10, battery: 10, gpu: 15)
        power.dram = 5
        let flow = try #require(EnergyFlow.compute(power))
        #expect(flow.batteryDischarge == 10)
        #expect(flow.batteryCharge == nil)
        #expect(flow.consumers.map(\.kind) == [.gpu, .dram])
        #expect(abs(flow.consumers.map(\.watts).reduce(0, +) - 10) < 1e-9)
        #expect(EnergyFlow.compute(PowerReading(adapter: 30)) == nil)
    }
}

@Suite struct StressSummaryTests {
    @Test func summarizesAfterWarmup() {
        let samples = [
            StressSample(elapsed: 1, temperature: 60, frequency: 1000, power: 20, throttling: false),
            StressSample(elapsed: 4, temperature: 85, frequency: 4000, power: 80, throttling: false),
            StressSample(elapsed: 6, temperature: 99, frequency: 3000, power: 70, throttling: true),
        ]
        let summary = StressSummary.summarize(samples)
        #expect(summary.maxTemperature == 99)
        #expect(summary.averageFrequency == 3500)
        #expect(summary.averagePower == 75)
        #expect(summary.maxPower == 80)
        #expect(summary.throttled)
        #expect(summary.duration == 6)
    }

    @Test func emptyAndShortRuns() {
        let empty = StressSummary.summarize([])
        #expect(empty.maxTemperature == nil && empty.averageFrequency == nil && !empty.throttled)
        let short = StressSummary.summarize([StressSample(elapsed: 1, temperature: nil, frequency: 2000, power: nil, throttling: false)])
        #expect(short.averageFrequency == 2000)
    }
}

@Suite struct GPUProcessSamplerTests {
    @Test func parsesUserClientCreator() {
        let parsed = GPUProcessSampler.parseCreator("pid 424, WindowServer")
        #expect(parsed?.pid == 424)
        #expect(parsed?.name == "WindowServer")
        #expect(GPUProcessSampler.parseCreator("pid 17")?.pid == 17)
        #expect(GPUProcessSampler.parseCreator("kernel") == nil)
        #expect(GPUProcessSampler.parseCreator("pid x, y") == nil)
    }

    @Test func sumsAccumulatedTimeAcrossAPIs() {
        let usage: [[String: Any]] = [
            ["API": "Metal", "accumulatedGPUTime": NSNumber(value: 255_240_401_541 as Int64), "lastSubmittedTime": NSNumber(value: 1)],
            ["API": "Metal", "accumulatedGPUTime": NSNumber(value: 8_526_708 as Int64)],
        ]
        #expect(GPUProcessSampler.accumulatedTime(usage) == 255_248_928_249)
        #expect(GPUProcessSampler.accumulatedTime([] as [[String: Any]]) == 0)
        #expect(GPUProcessSampler.accumulatedTime(nil) == 0)
    }

    @Test func utilizationFromDeltas() {
        let shares = GPUProcessSampler.utilization(previous: [1: 1_000, 2: 5_000, 3: 9_000],
                                                   current: [1: 501_000, 2: 5_000, 3: 100, 4: 7_000],
                                                   elapsedNanoseconds: 1_000_000)
        #expect(shares[1] == 0.5)
        #expect(shares[2] == 0)
        #expect(shares[3] == 0)        // 计数变小：进程号被复用
        #expect(shares[4] == nil)      // 新进程没有起点
        // 多条队列并行时封顶 100%
        #expect(GPUProcessSampler.utilization(previous: [1: 0], current: [1: 3_000], elapsedNanoseconds: 1_000)[1] == 1)
        #expect(GPUProcessSampler.utilization(previous: [1: 0], current: [1: 3_000], elapsedNanoseconds: 0).isEmpty)
    }
}

@Suite struct ProcessEnergyTests {
    @Test func convertsNanojoulesToWatts() {
        #expect(ProcessSampler.watts(before: 1_000_000_000, after: 6_000_000_000, seconds: 2) == 2.5)
        #expect(ProcessSampler.watts(before: nil, after: 5, seconds: 1) == nil)
        #expect(ProcessSampler.watts(before: 10, after: 5, seconds: 1) == nil)
        #expect(ProcessSampler.watts(before: 0, after: 5, seconds: 0) == nil)
    }
}

@Suite struct ClusterSummaryTests {
    @Test func reportsMaximumPerLevelEvenWhenIdle() {
        let tables: [[Double]] = [[600, 1000, 2000], [1000, 2000, 3000, 4000]]
        let efficiency = PowerSampler.ComplexResidency(letter: "E", states: [("IDLE", 900), ("V0P2", 0), ("V1P1", 0), ("V2P0", 0)])
        let performance = PowerSampler.ComplexResidency(letter: "P", states: [("IDLE", 10), ("V0P3", 50), ("V1P2", 0), ("V2P1", 0), ("V3P0", 50)])
        let summary = PowerSampler.clusterSummary([efficiency, performance], tables: tables, perfLevels: 2)
        #expect(summary[0]?.maximum == 4000)
        #expect(summary[0]?.average == 2500)
        #expect(summary[1]?.maximum == 2000)
        #expect(summary[1]?.average == 0)
        // 旧接口不列出一直空闲的核心组
        #expect(PowerSampler.clusterFrequencies([efficiency, performance], tables: tables, perfLevels: 2)[1] == nil)
    }
}
