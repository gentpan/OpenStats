import Foundation
import Localization
import Metrics
import SMC

// 风扇曲线：温度 → 转速档位。这里只放纯逻辑（插值、迟滞、平滑、编辑），下发由 FanController 负责。

/// 曲线上的一个点：温度（°C）→ 转速档位（0 为最低转速，1 为最高转速，与自定义档位含义相同）
public struct FanCurvePoint: Codable, Hashable, Sendable {
    public var temperature: Double
    public var level: Double

    public init(temperature: Double, level: Double) {
        self.temperature = temperature
        self.level = level
    }
}

public struct FanCurve: Codable, Equatable, Sendable {
    /// 按温度升序，相邻两点至少相差 `minimumSpacing`
    public private(set) var points: [FanCurvePoint]

    static let temperatureRange: ClosedRange<Double> = 30...105
    static let minimumPoints = 2
    static let maximumPoints = 8
    static let minimumSpacing: Double = 1

    /// 整理后少于 2 个点时返回 nil
    public init?(points: [FanCurvePoint]) {
        let normalized = Self.normalized(points)
        guard normalized.count >= Self.minimumPoints else { return nil }
        self.points = normalized
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode([FanCurvePoint].self, forKey: .points)
        guard let curve = FanCurve(points: raw) else {
            throw DecodingError.dataCorruptedError(forKey: .points, in: container, debugDescription: "too few points")
        }
        self = curve
    }

    /// 限制取值范围、按温度排序，去掉过近或越界的点，最多保留 `maximumPoints` 个
    static func normalized(_ points: [FanCurvePoint]) -> [FanCurvePoint] {
        let cleaned = points
            .filter { $0.temperature.isFinite && $0.level.isFinite }
            .map { FanCurvePoint(temperature: clampTemperature($0.temperature), level: min(1, max(0, $0.level))) }
            .sorted { $0.temperature < $1.temperature }
        var result: [FanCurvePoint] = []
        for point in cleaned where result.count < maximumPoints {
            if let last = result.last, point.temperature - last.temperature < minimumSpacing { continue }
            result.append(point)
        }
        return result
    }

    static func clampTemperature(_ value: Double) -> Double {
        min(temperatureRange.upperBound, max(temperatureRange.lowerBound, value.rounded()))
    }

    /// 按曲线求档位：两点之间线性插值，低于第一个点取第一个点，高于最后一个点取最后一个点
    public func level(at temperature: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 1 }
        guard temperature.isFinite else { return last.level }
        if temperature <= first.temperature { return first.level }
        if temperature >= last.temperature { return last.level }
        for (lower, upper) in zip(points, points.dropFirst()) where temperature <= upper.temperature {
            let span = upper.temperature - lower.temperature
            guard span > 0 else { return upper.level }
            let t = (temperature - lower.temperature) / span
            return lower.level + (upper.level - lower.level) * t
        }
        return last.level
    }

    // MARK: 编辑

    /// 移动一个点：温度限制在左右相邻点之间（保持顺序不变），档位限制在 0...1
    public func moving(_ index: Int, to point: FanCurvePoint) -> FanCurve {
        guard points.indices.contains(index) else { return self }
        let lower = index > 0 ? points[index - 1].temperature + Self.minimumSpacing : Self.temperatureRange.lowerBound
        let upper = index < points.count - 1 ? points[index + 1].temperature - Self.minimumSpacing : Self.temperatureRange.upperBound
        var copy = self
        copy.points[index] = FanCurvePoint(temperature: min(upper, max(lower, point.temperature.rounded())),
                                           level: min(1, max(0, point.level)))
        return copy
    }

    /// 在某个点之后插入一个点：有下一个点时取两点中间，否则往高温方向延伸；点数已满或没有空间时返回 nil
    public func inserting(after index: Int) -> (curve: FanCurve, index: Int)? {
        guard points.count < Self.maximumPoints, points.indices.contains(index) else { return nil }
        let current = points[index]
        let candidate: FanCurvePoint
        if index < points.count - 1 {
            let next = points[index + 1]
            let temperature = ((current.temperature + next.temperature) / 2).rounded(.down)
            guard temperature - current.temperature >= Self.minimumSpacing,
                  next.temperature - temperature >= Self.minimumSpacing else { return nil }
            candidate = FanCurvePoint(temperature: temperature, level: level(at: temperature))
        } else {
            let temperature = min(Self.temperatureRange.upperBound, current.temperature + 5)
            guard temperature - current.temperature >= Self.minimumSpacing else {
                // 已到最高温度：改为在前一个点与它之间插入
                return index > 0 ? inserting(after: index - 1) : nil
            }
            candidate = FanCurvePoint(temperature: temperature, level: current.level)
        }
        var copy = self
        copy.points.insert(candidate, at: index + 1)
        return (copy, index + 1)
    }

    /// 删除一个点；只剩 2 个点时返回 nil
    public func removing(_ index: Int) -> FanCurve? {
        guard points.count > Self.minimumPoints, points.indices.contains(index) else { return nil }
        var copy = self
        copy.points.remove(at: index)
        return copy
    }
}

/// 曲线预设；编辑任何一个点后变为“自定义”
public enum FanCurvePreset: String, CaseIterable, Identifiable, Sendable {
    case quiet, balanced, performance, custom

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .quiet: tr("安静")
        case .balanced: tr("均衡")
        case .performance: tr("性能")
        case .custom: tr("自定义")
        }
    }

    /// 预设的曲线；自定义没有固定曲线
    var curve: FanCurve? {
        let pairs: [(Double, Double)]
        switch self {
        case .quiet: pairs = [(50, 0), (70, 0.2), (85, 0.6), (95, 1)]
        case .balanced: pairs = [(45, 0), (60, 0.25), (75, 0.6), (88, 1)]
        case .performance: pairs = [(40, 0.2), (55, 0.5), (70, 0.8), (80, 1)]
        case .custom: return nil
        }
        return FanCurve(points: pairs.map { FanCurvePoint(temperature: $0.0, level: $0.1) })
    }

    static var fallback: FanCurve { FanCurvePreset.balanced.curve! }
}

/// 曲线读取哪一路温度，沿用传感器分组
public enum FanCurveSource: String, CaseIterable, Identifiable, Sendable {
    case cpuMaximum, cpuAverage, gpu, hottest

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .cpuMaximum: tr("CPU 最高")
        case .cpuAverage: tr("CPU 平均")
        case .gpu: "GPU"
        case .hottest: tr("整机最高")
        }
    }

    /// 需要采集的温度分组
    var groups: Set<TemperatureGroup> {
        switch self {
        case .cpuMaximum, .cpuAverage: [.cpu]
        case .gpu: [.cpu, .gpu]
        case .hottest: Set(TemperatureGroup.allCases)
        }
    }

    /// 从温度汇总里取这一路的读数；GPU 读不到时退回整机最高，不让曲线停在旧值上
    func temperature(in summaries: [TemperatureSummary]) -> Double? {
        let hottest = summaries.map(\.maximum).max()
        switch self {
        case .cpuMaximum: return summaries.first { $0.group == .cpu }?.maximum ?? hottest
        case .cpuAverage: return summaries.first { $0.group == .cpu }?.average ?? hottest
        case .gpu: return summaries.first { $0.group == .gpu }?.maximum ?? hottest
        case .hottest: return hottest
        }
    }
}

/// 曲线调速的状态：温度迟滞 → 按曲线求目标 → 限制变化速度 → 变化够大才下发
struct FanCurveRegulator: Equatable, Sendable {
    /// 降温时温度要比升温时低这么多才跟着降速
    static let hysteresis: Double = 3
    /// 每秒最多升高 / 降低的档位：升速快、降速慢，风扇不会忽快忽慢
    static let maxRisePerSecond = 0.15
    static let maxFallPerSecond = 0.04
    /// 与上次下发相差不到 3% 时不调用辅助工具
    static let commitThreshold = 0.03
    /// 采样间隔的上限：睡眠唤醒后的长间隔不应一次放开全部变化
    static let maxElapsed: Double = 5

    /// 经过迟滞后的温度
    private(set) var temperature: Double?
    /// 平滑后的目标档位
    private(set) var level: Double?
    /// 上次成功下发的档位
    private(set) var committed: Double?

    mutating func reset() {
        self = FanCurveRegulator()
    }

    /// 输入一次温度读数，返回需要下发的档位；不需要调用辅助工具时返回 nil
    mutating func update(temperature raw: Double, curve: FanCurve, elapsed: Double) -> Double? {
        let filtered = Self.hysteresisTemperature(previous: temperature, current: raw, band: Self.hysteresis)
        temperature = filtered
        let next = Self.smoothedLevel(previous: level, target: curve.level(at: filtered), elapsed: elapsed)
        level = next
        return Self.shouldCommit(next, committed: committed) ? next : nil
    }

    /// 下发成功后记下
    mutating func confirm(_ level: Double) {
        committed = level
    }

    /// 迟滞（间隙）：升温立即跟随；降温时只有比当前值低出 `band` 才跟着下降，之后保持 `band` 的差距跟随
    static func hysteresisTemperature(previous: Double?, current: Double, band: Double) -> Double {
        guard let previous else { return current }
        return min(max(previous, current), current + band)
    }

    /// 限制档位每次的变化幅度；第一次直接取目标
    static func smoothedLevel(previous: Double?, target: Double, elapsed: Double,
                              risePerSecond: Double = maxRisePerSecond, fallPerSecond: Double = maxFallPerSecond) -> Double {
        let target = min(1, max(0, target))
        guard let previous else { return target }
        let seconds = min(maxElapsed, max(0, elapsed))
        if target > previous { return min(target, previous + risePerSecond * seconds) }
        return max(target, previous - fallPerSecond * seconds)
    }

    /// 第一次、变化超过阈值、或到达最低 / 最高转速时下发
    static func shouldCommit(_ level: Double, committed: Double?, threshold: Double = commitThreshold) -> Bool {
        guard let committed else { return true }
        if abs(level - committed) >= threshold { return true }
        return (level == 0 || level == 1) && level != committed
    }
}
