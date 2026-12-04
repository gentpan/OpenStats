import Foundation
import Localization
import Metrics
import Observation
import SMC

@MainActor
@Observable
public final class FanController {
    public enum Mode: String, CaseIterable, Identifiable, Sendable {
        case automatic, cooling, maximum, custom, curve

        public var id: String { rawValue }

        var title: String {
            switch self {
            case .automatic: tr("自动")
            case .cooling: tr("降温")
            case .maximum: tr("强冷")
            case .custom: tr("自定义")
            case .curve: tr("曲线")
            }
        }

        /// 弹窗与菜单里可快捷切换的档位（自定义转速要拖滑杆，只在温度与风扇页里选）
        static let quickModes: [Mode] = [.automatic, .cooling, .maximum, .curve]

        /// “降温”档位于最低与最高转速之间的 60%
        static let coolingLevel = 0.6
    }

    public private(set) var mode: Mode = .automatic
    /// 上次手动选的档位：快捷开关打开调速时沿用它，没选过时是“降温”
    public private(set) var lastManualMode: Mode = .cooling
    /// 自定义档位：0 为最低转速，1 为最高转速
    public var customLevel: Double = 0.5
    public private(set) var isApplying = false
    public private(set) var notice: String?
    public private(set) var noticeIsError = false
    /// 曲线模式的设置（预设、自定义曲线、温度来源）
    public let curve: FanCurveSettings
    /// 曲线模式当前读到的温度（来源见 `curve.source`）与当前目标档位
    public private(set) var curveTemperature: Double?
    public private(set) var curveLevel: Double?

    @ObservationIgnored private let helper: HelperClient
    @ObservationIgnored private let store: MetricsStore
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let hub: MetricsHub
    @ObservationIgnored private var spinUpWatch: Task<Void, Never>?
    @ObservationIgnored private var regulator = FanCurveRegulator()
    @ObservationIgnored private var lastCurveUpdate: ContinuousClock.Instant?
    /// 曲线模式正在下发的转速；切换档位前先等它结束，避免旧的转速覆盖新的设置
    @ObservationIgnored private var curveCommit: Task<Void, Never>?

    /// 切换档位后跟踪风扇起步的采样间隔与最长时间
    static let spinUpPollInterval: Duration = .milliseconds(250)
    static let spinUpWatchLimit: Duration = .seconds(10)

    init(helper: HelperClient, store: MetricsStore, settings: AppSettings, hub: MetricsHub) {
        self.helper = helper
        self.store = store
        self.settings = settings
        self.hub = hub
        curve = FanCurveSettings(defaults: settings.defaults)
    }

    func select(_ newMode: Mode) async {
        guard newMode != mode || newMode == .custom else { return }
        let previous = mode
        mode = newMode
        if let error = await apply() {
            mode = previous
            show(error, isError: true)
        } else {
            if newMode != .automatic { lastManualMode = newMode }
            clearNotice()
        }
    }

    /// 当前页面不采集风扇时 store 里可能还没有风扇读数：单独读一次，供侧边栏判断这台 Mac 有没有风扇、下发档位时使用
    func loadFansIfNeeded() async {
        guard store.sensors?.fans.isEmpty ?? true else { return }
        store.updateFans(await hub.sampleFans())
    }

    func commitCustomLevel() async {
        guard mode == .custom else { return }
        if let error = await apply() { show(error, isError: true) }
    }

    /// 连接恢复或唤醒后重新下发
    func reapply() async {
        guard mode != .automatic else { return }
        if let error = await apply() { show(error, isError: true) }
    }

    /// 每次收到新指标时检查温度，自定义档位或曲线目标低于最高转速且 CPU 过热时交还系统控制
    func evaluateSafety() {
        let belowMaximum = switch mode {
        case .custom: customLevel < 1
        case .curve: (curveLevel ?? 0) < 1
        case .automatic, .cooling, .maximum: false
        }
        guard belowMaximum,
              let hottest = store.sensors?.temperature(.cpu)?.maximum,
              hottest >= Double(settings.fanSafetyTemperature) else { return }
        // 立即切回自动：下一次采样不会再按曲线下发，也不会重复触发
        mode = .automatic
        Task {
            _ = await apply()
            show(tr("CPU 温度达到 \(Format.temperature(hottest, fahrenheit: settings.useFahrenheit))，已恢复系统自动控制"), isError: false)
        }
    }

    /// 曲线模式：每次收到新指标时按曲线求目标档位，经迟滞与平滑后变化够大才下发
    func evaluateCurve() {
        guard mode == .curve, !isApplying, curveCommit == nil,
              let temperature = curve.source.temperature(in: store.sensors?.temperatures ?? []) else { return }
        let now = ContinuousClock.now
        let elapsed = lastCurveUpdate.map { Self.seconds(now - $0) } ?? 0
        lastCurveUpdate = now
        curveTemperature = temperature
        let commit = regulator.update(temperature: temperature, curve: curve.curve, elapsed: elapsed)
        curveLevel = regulator.level
        guard let commit else { return }
        let fans = store.sensors?.fans ?? []
        guard !fans.isEmpty else { return }
        curveCommit = Task { [weak self] in
            guard let self else { return }
            defer { curveCommit = nil }
            for fan in fans {
                let rpm = Self.rpm(for: fan, level: commit)
                if let error = await helper.setFanTarget(fan: fan.id, rpm: rpm) {
                    // 期间用户已切换档位时由新的档位负责下发，这里不再动
                    guard mode == .curve else { return }
                    mode = .automatic
                    _ = await helper.resetAllFans()
                    show(error, isError: true)
                    return
                }
            }
            if mode == .curve { regulator.confirm(commit) }
        }
    }

    func targetRPM(for fan: FanState) -> Double {
        switch mode {
        case .automatic: fan.target
        case .cooling: Self.rpm(for: fan, level: Mode.coolingLevel)
        case .maximum: fan.maximum
        case .custom: Self.rpm(for: fan, level: customLevel)
        case .curve: Self.rpm(for: fan, level: curveLevel ?? 1)
        }
    }

    /// 档位 0 为最低转速，1 为最高转速
    nonisolated static func rpm(for fan: FanState, level: Double) -> Double {
        fan.minimum + (fan.maximum - fan.minimum) * min(1, max(0, level))
    }

    nonisolated private static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    /// 进入曲线模式或重新下发时：清掉迟滞与平滑的历史，按当前温度直接取曲线上的档位
    private func primeCurve() {
        regulator.reset()
        lastCurveUpdate = ContinuousClock.now
        let temperature = curve.source.temperature(in: store.sensors?.temperatures ?? [])
        curveTemperature = temperature
        if let temperature {
            _ = regulator.update(temperature: temperature, curve: curve.curve, elapsed: 0)
            curveLevel = regulator.level
        } else {
            // 还没有温度读数：先按曲线上的最高档位，宁可吵一点也不让机器过热
            curveLevel = curve.curve.points.map(\.level).max() ?? 1
        }
    }

    private func apply() async -> String? {
        // 曲线模式可能正在下发：等它结束，后面的设置才不会被它覆盖
        await curveCommit?.value
        await loadFansIfNeeded()
        let fans = store.sensors?.fans ?? []
        guard !fans.isEmpty else { return tr("未检测到可调节的风扇") }
        isApplying = true
        defer { isApplying = false }

        if mode == .automatic {
            let error = await helper.resetAllFans()
            if error == nil { watchSpinUp() }
            return error
        }
        if mode == .curve { primeCurve() }
        for fan in fans {
            if let error = await helper.setFanTarget(fan: fan.id, rpm: targetRPM(for: fan)) {
                _ = await helper.resetAllFans()
                return error
            }
        }
        if mode == .curve, let curveLevel { regulator.confirm(curveLevel) }
        watchSpinUp()
        return nil
    }

    /// 指令是立刻生效的，但风扇从停转起步要几秒，常规采样又是 1～2 秒一次，界面看起来像没反应。
    /// 下发后每 250 毫秒单独读一次风扇，直到转速接近目标或超时，让“启动中…”和转速变化马上显示出来
    private func watchSpinUp() {
        spinUpWatch?.cancel()
        spinUpWatch = Task { [weak self] in
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: Self.spinUpWatchLimit)
            while !Task.isCancelled, clock.now < deadline {
                guard let self else { return }
                let fans = await hub.sampleFans()
                guard !Task.isCancelled else { return }
                store.updateFans(fans)
                if !fans.isEmpty, fans.allSatisfy(isSettled) { return }
                try? await Task.sleep(for: Self.spinUpPollInterval)
            }
        }
    }

    /// 已转起来且与目标相差不到 5%（至少 100 转）
    private func isSettled(_ fan: FanState) -> Bool {
        let target = mode == .automatic ? fan.target : targetRPM(for: fan)
        return !fan.isStarting && abs(fan.current - target) <= max(100, target * 0.05)
    }

    private func show(_ message: String, isError: Bool) {
        if isError { Log.fans.error("\(message, privacy: .public)") } else { Log.fans.info("\(message, privacy: .public)") }
        notice = message
        noticeIsError = isError
    }

    private func clearNotice() {
        notice = nil
        noticeIsError = false
    }
}
