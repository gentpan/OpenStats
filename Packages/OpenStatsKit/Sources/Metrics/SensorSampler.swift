import Foundation
import SMC

/// 温度与风扇（只读，普通权限即可）。
public final class SensorSampler {
    private let smc: SMCConnection?
    private let fans: FanControl?
    /// 每组全部可用的键；菜单栏的传感器列表用它，常规采样用抽样后的 catalog
    private lazy var allKeys: [TemperatureGroup: [SMCKey]] = smc.map(TemperatureCatalog.discoverAll) ?? [:]
    private lazy var catalog: [TemperatureGroup: [SMCKey]] = allKeys.mapValues(TemperatureCatalog.sample)

    public init() {
        smc = try? SMCConnection()
        fans = smc.map(FanControl.init)
    }

    /// `fanDetail` 为假时风扇只读当前转速（见 `FanControl.read(detail:)`）；
    /// `keys` 是菜单栏单独显示的传感器，逐个读出放进 `individual`
    public func sample(groups: Set<TemperatureGroup> = Set(TemperatureGroup.allCases), keys: Set<String> = [],
                       includeFans: Bool = true, fanDetail: Bool = true) -> SensorReadings? {
        guard let smc else { return nil }
        var summaries: [TemperatureSummary] = []
        for group in TemperatureGroup.allCases where groups.contains(group) {
            let values = (catalog[group] ?? []).compactMap(smc.double).filter(TemperatureCatalog.plausibleRange.contains)
            guard !values.isEmpty else { continue }
            summaries.append(TemperatureSummary(group: group,
                                                average: values.reduce(0, +) / Double(values.count),
                                                maximum: values.max() ?? 0,
                                                sensorCount: values.count))
        }
        var individual: [String: Double] = [:]
        for key in keys where SensorSource.isValidKey(key) {
            if let value = smc.double(SMCKey(key)), TemperatureCatalog.plausibleRange.contains(value) {
                individual[key] = value
            }
        }
        return SensorReadings(temperatures: summaries, fans: includeFans ? (fans?.read(detail: fanDetail) ?? []) : [],
                              individual: individual)
    }

    /// 这台 Mac 上每组可单独显示的传感器键名，按键名排序
    public func availableKeys() -> [TemperatureGroup: [String]] {
        allKeys.mapValues { $0.map(\.description).sorted() }
    }
}
