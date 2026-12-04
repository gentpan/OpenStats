import Foundation
import Observation

/// 风扇曲线的设置：选中的预设、自定义曲线、温度来源，存在 UserDefaults
@MainActor
@Observable
public final class FanCurveSettings {
    @ObservationIgnored private let defaults: UserDefaults

    public var preset: FanCurvePreset {
        didSet { defaults.set(preset.rawValue, forKey: Keys.preset) }
    }
    /// 自定义曲线：编辑任何预设后保存在这里，切回“自定义”时还在
    public private(set) var customCurve: FanCurve
    public var source: FanCurveSource {
        didSet { defaults.set(source.rawValue, forKey: Keys.source) }
    }

    /// 当前生效的曲线
    public var curve: FanCurve { preset.curve ?? customCurve }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        preset = defaults.string(forKey: Keys.preset).flatMap(FanCurvePreset.init(rawValue:)) ?? .balanced
        source = defaults.string(forKey: Keys.source).flatMap(FanCurveSource.init(rawValue:)) ?? .cpuMaximum
        customCurve = defaults.data(forKey: Keys.customCurve).flatMap { try? JSONDecoder().decode(FanCurve.self, from: $0) }
            ?? FanCurvePreset.fallback
    }

    /// 编辑曲线：结果成为自定义曲线。拖动过程中 `persist` 为假，松手时再写入
    func edit(_ newCurve: FanCurve, persist: Bool = true) {
        customCurve = newCurve
        if preset != .custom { preset = .custom }
        if persist { save() }
    }

    func save() {
        if let data = try? JSONEncoder().encode(customCurve) {
            defaults.set(data, forKey: Keys.customCurve)
        }
    }

    private enum Keys {
        static let preset = "fanCurvePreset"
        static let source = "fanCurveSource"
        static let customCurve = "fanCurveCustomPoints"
    }
}
