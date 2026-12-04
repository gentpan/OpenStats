import Foundation

/// Apple 芯片专有的指标（功率轨道、按进程 GPU、进程能耗、核心频率）在 Intel 机型上不显示
public enum Silicon {
    public static let isAppleSilicon: Bool = {
        #if arch(arm64)
        true
        #else
        false
        #endif
    }()
}

// MARK: - 功率轨道

/// IOReport Energy Model 里 CPU、GPU 以外可单独读出的功率轨道
public enum PowerRail: String, CaseIterable, Sendable {
    /// 神经网络引擎
    case ane
    /// 内存颗粒
    case dram
    /// 视频编解码、缩放、ProRes、图像信号处理等媒体模块
    case media

    /// 按通道名归类：ANE0、DRAM0、AVE0 / AVD / MSR0 / ISP0 / PRORES / JPEG 等；其他通道不计入
    static func classify(_ channel: String) -> PowerRail? {
        let name = channel.uppercased()
        if name.hasPrefix("ANE") { return .ane }
        if name.hasPrefix("DRAM") { return .dram }
        for prefix in ["AVE", "AVD", "MSR", "ISP", "PRORES", "JPEG", "SCODEC"] where name.hasPrefix(prefix) {
            return .media
        }
        return nil
    }

    /// 同一类的通道（如 AVE0、AVE1、MSR0）合并后的功率
    static func sum(_ watts: [String: Double]) -> [PowerRail: Double] {
        var result: [PowerRail: Double] = [:]
        for (channel, value) in watts {
            guard let rail = classify(channel) else { continue }
            result[rail, default: 0] += value
        }
        return result
    }
}

/// 把累计能耗计数器换算成平均功率。
///
/// M1–M4 上这些计数器每次采样都在变；M5 起整组计数器隔几分钟才整批刷新一次，
/// 两次采样之间多数时候没有变化。统一按“整批刷新”处理：发现任何一个通道变了，
/// 就用这次与上一次刷新之间的增量除以两次刷新的间隔。第一次看到刷新时不知道上一批是何时刷新的，
/// 只记下时间不出结果；采样中断过（界面关闭、睡眠）也一样重新起算。
struct EnergyBatchTracker {
    /// 两次采样相隔超过这个时间视为中断
    var maxGap: TimeInterval = 15
    /// 超过这个时间没有新的一批，旧结果作废
    var staleAfter: TimeInterval = 15 * 60

    private var lastValues: [String: Double]?
    private var lastSample: Date?
    private var lastBatch: Date?
    /// 最近一次算出的各通道功率（瓦）
    private(set) var watts: [String: Double] = [:]
    /// 这些功率是多长时间里的平均值
    private(set) var window: TimeInterval?

    /// `joules` 是各通道的累计能耗（焦耳）
    mutating func update(_ joules: [String: Double], at now: Date) {
        defer {
            lastValues = joules
            lastSample = now
        }
        let interrupted = lastSample.map { now.timeIntervalSince($0) > maxGap || now < $0 } ?? true
        guard let last = lastValues else { return }
        let changed = joules.contains { key, value in last[key].map { $0 != value } ?? false }

        if interrupted {
            // 中断期间可能刷新过若干批，不知道最后一批的时间：这次变了就从现在起算，没变就等下一批；
            // 中断前的结果不再显示
            lastBatch = changed ? now : nil
            watts = [:]
            window = nil
        } else if changed {
            if let lastBatch, now > lastBatch {
                let seconds = now.timeIntervalSince(lastBatch)
                var result: [String: Double] = [:]
                for (key, value) in joules {
                    // 计数器回绕或重置时跳过这个通道
                    guard let before = last[key], value >= before else { continue }
                    result[key] = (value - before) / seconds
                }
                watts = result
                window = seconds
            }
            lastBatch = now
        }
        if let lastBatch, now.timeIntervalSince(lastBatch) > staleAfter {
            watts = [:]
            window = nil
        }
    }
}

// MARK: - 降频检测

/// CPU 降频判断：性能核在高负载下的平均频率持续明显低于这类核心的最高频率，
/// 同时温度很高或系统热状态不正常
public enum ThrottleState: String, Sendable, Equatable {
    /// 没有降频迹象
    case normal
    /// 正在降频
    case throttling
}

public struct ThrottleStatus: Sendable, Equatable {
    public var state: ThrottleState
    /// 性能核平均频率占最高频率的比例
    public var frequencyRatio: Double?

    public init(state: ThrottleState, frequencyRatio: Double? = nil) {
        self.state = state
        self.frequencyRatio = frequencyRatio
    }

    public var isThrottling: Bool { state == .throttling }
}

public struct ThrottleSample: Sendable, Equatable {
    /// 性能核（perflevel 0）工作时的平均频率与这类核心的最高频率（MHz）
    public var frequency: Double
    public var maxFrequency: Double
    /// 性能核的平均占用 0...1
    public var load: Double
    /// CPU 最高温度（°C）
    public var temperature: Double?
    /// ProcessInfo.ThermalState 的原始值：0 正常、1 偏高、2 严重、3 危急
    public var thermalState: Int

    public init(frequency: Double, maxFrequency: Double, load: Double, temperature: Double?, thermalState: Int) {
        self.frequency = frequency
        self.maxFrequency = maxFrequency
        self.load = load
        self.temperature = temperature
        self.thermalState = thermalState
    }
}

public struct ThrottleDetector: Sendable {
    /// 性能核平均占用达到这个比例才算高负载；空闲时频率低是正常的
    public static let busyLoad = 0.5
    /// 平均频率低于最高频率的这个比例算明显偏低（全核满载时正常也比单核最高频率低一些）
    public static let lowRatio = 0.8
    /// 温度达到这个值算“很热”
    public static let hotTemperature = 90.0
    /// 连续满足条件这么久才判为降频，恢复时也要连续这么久不满足
    public static let holdSeconds: TimeInterval = 4

    private var suspectSince: Date?
    private var clearSince: Date?
    public private(set) var status = ThrottleStatus(state: .normal)

    public init() {}

    /// 单次采样是否像在降频
    public static func looksThrottled(_ sample: ThrottleSample) -> Bool {
        guard sample.maxFrequency > 0, sample.frequency > 0 else { return false }
        let hot = sample.thermalState >= 1 || (sample.temperature ?? 0) >= hotTemperature
        return sample.load >= busyLoad && sample.frequency / sample.maxFrequency < lowRatio && hot
    }

    /// 加入一次采样，返回去抖后的状态。系统热状态达到“严重”时直接判为降频（系统已在限制性能）
    public mutating func update(_ sample: ThrottleSample?, at now: Date) -> ThrottleStatus {
        guard let sample else {
            suspectSince = nil
            clearSince = nil
            status = ThrottleStatus(state: .normal)
            return status
        }
        let ratio = sample.maxFrequency > 0 && sample.frequency > 0 ? sample.frequency / sample.maxFrequency : nil
        let suspect = Self.looksThrottled(sample) || sample.thermalState >= 2
        if suspect {
            clearSince = nil
            if suspectSince == nil { suspectSince = now }
            if let since = suspectSince, now.timeIntervalSince(since) >= Self.holdSeconds || sample.thermalState >= 2 {
                status.state = .throttling
            }
        } else {
            suspectSince = nil
            if status.state == .throttling {
                if clearSince == nil { clearSince = now }
                if let since = clearSince, now.timeIntervalSince(since) >= Self.holdSeconds {
                    status.state = .normal
                    clearSince = nil
                }
            }
        }
        status.frequencyRatio = ratio
        return status
    }
}

// MARK: - 能量流向

/// 电源输入 → 整机消耗（按模块拆开）→ 电池充放电
public struct EnergyFlow: Sendable, Equatable {
    public enum Consumer: String, CaseIterable, Sendable {
        /// 整机减去能单独读出的模块后剩下的部分，主要是 CPU
        case cpuAndOther
        case gpu, ane, dram, media
    }

    /// 电源适配器输入（瓦）
    public var adapter: Double?
    /// 电池放电供电（瓦）
    public var batteryDischarge: Double?
    /// 整机消耗
    public var system: Double
    /// 各部分，按 Consumer.allCases 的顺序，只含大于 0 的项
    public var consumers: [(kind: Consumer, watts: Double)]
    /// 给电池充电（瓦）
    public var batteryCharge: Double?

    public static func == (lhs: EnergyFlow, rhs: EnergyFlow) -> Bool {
        lhs.adapter == rhs.adapter && lhs.batteryDischarge == rhs.batteryDischarge && lhs.system == rhs.system
            && lhs.batteryCharge == rhs.batteryCharge
            && lhs.consumers.map(\.kind) == rhs.consumers.map(\.kind) && lhs.consumers.map(\.watts) == rhs.consumers.map(\.watts)
    }

    /// 没有整机功耗读数时为 nil。
    /// PPBR 的符号：不接电源时为电池放电；接着电源时为充电功率（取绝对值，与“功耗”区块一致）。
    /// 各模块之和超过整机时（读数时间窗口不同）按比例缩到整机以内，剩余部分记为 CPU 及其他
    public static func compute(_ power: PowerReading) -> EnergyFlow? {
        guard let system = power.system, system > 0 else { return nil }
        var discharge: Double?
        var charge: Double?
        if let battery = power.battery, abs(battery) >= 0.05 {
            if power.adapter == nil { discharge = abs(battery) } else { charge = abs(battery) }
        }
        let known: [(Consumer, Double?)] = [(.gpu, power.gpu), (.ane, power.ane), (.dram, power.dram), (.media, power.media)]
        var parts = known.compactMap { kind, value in value.flatMap { $0 > 0 && $0.isFinite ? (kind, $0) : nil } }
        let sum = parts.reduce(0) { $0 + $1.1 }
        if sum > system {
            parts = parts.map { ($0.0, $0.1 * system / sum) }
        }
        let remainder = max(0, system - parts.reduce(0) { $0 + $1.1 })
        var consumers: [(kind: Consumer, watts: Double)] = []
        if remainder > 0 { consumers.append((.cpuAndOther, remainder)) }
        consumers += parts.map { (kind: $0.0, watts: $0.1) }
        return EnergyFlow(adapter: power.adapter, batteryDischarge: discharge, system: system,
                          consumers: consumers, batteryCharge: charge)
    }
}

// MARK: - 压力测试结果

public struct StressSample: Sendable, Equatable {
    public var elapsed: TimeInterval
    /// CPU 最高温度
    public var temperature: Double?
    /// 性能核平均频率（MHz）
    public var frequency: Double?
    /// 整机功耗（瓦）
    public var power: Double?
    public var throttling: Bool

    public init(elapsed: TimeInterval, temperature: Double?, frequency: Double?, power: Double?, throttling: Bool) {
        self.elapsed = elapsed
        self.temperature = temperature
        self.frequency = frequency
        self.power = power
        self.throttling = throttling
    }
}

public struct StressSummary: Sendable, Equatable {
    public var maxTemperature: Double?
    public var averageFrequency: Double?
    public var averagePower: Double?
    public var maxPower: Double?
    public var throttled: Bool
    public var duration: TimeInterval

    /// 前几秒负载还在爬升，平均频率与功耗从第 `warmup` 秒之后算；样本不够时用全部样本
    public static func summarize(_ samples: [StressSample], warmup: TimeInterval = 3) -> StressSummary {
        let settled = samples.filter { $0.elapsed >= warmup }
        let basis = settled.isEmpty ? samples : settled
        func average(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0, +) / Double(values.count) }
        return StressSummary(maxTemperature: samples.compactMap(\.temperature).max(),
                             averageFrequency: average(basis.compactMap(\.frequency).filter { $0 > 0 }),
                             averagePower: average(basis.compactMap(\.power)),
                             maxPower: samples.compactMap(\.power).max(),
                             throttled: samples.contains(where: \.throttling),
                             duration: samples.last?.elapsed ?? 0)
    }
}
