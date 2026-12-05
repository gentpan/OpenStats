import Foundation
import IOKit
import IOKit.pwr_mgt
import Localization
import Metrics
import Observation

@MainActor
@Observable
public final class KeepAwakeController {
    public enum Mode: String, CaseIterable, Identifiable {
        case display, system

        public var id: String { rawValue }

        var title: String {
            switch self {
            case .display: tr("屏幕保持常亮")
            case .system: tr("仅系统不休眠")
            }
        }

        /// 菜单栏面板里的短写
        var shortTitle: String {
            switch self {
            case .display: tr("屏幕常亮")
            case .system: tr("允许关屏")
            }
        }

        var subtitle: String {
            switch self {
            case .display: tr("屏幕和系统都不会因闲置而关闭或休眠")
            case .system: tr("屏幕可按设置关闭，下载、编译等后台任务继续运行")
            }
        }

        /// IOPMLib 中的 CFSTR 宏无法直接导入 Swift，这里使用其字符串值
        var assertionType: String {
            switch self {
            case .display: "PreventUserIdleDisplaySleep"
            case .system: "PreventUserIdleSystemSleep"
            }
        }
    }

    public enum Duration: Int, CaseIterable, Identifiable {
        case hour1 = 60, hours2 = 120, hours4 = 240, hours8 = 480, hours12 = 720, unlimited = 0

        public var id: Int { rawValue }

        var title: String {
            switch self {
            case .hour1: tr("1 小时")
            case .hours2: tr("2 小时")
            case .hours4: tr("4 小时")
            case .hours8: tr("8 小时")
            case .hours12: tr("12 小时")
            case .unlimited: tr("不限")
            }
        }

        /// 菜单栏面板里的时长格子用的短写
        var shortTitle: String {
            self == .unlimited ? "∞" : "\(rawValue / 60)h"
        }
    }

    public private(set) var isActive = false
    public private(set) var mode: Mode = .display
    public private(set) var duration: Duration = .unlimited
    public private(set) var endDate: Date?
    /// 用户是否希望合盖后继续运行
    public private(set) var lidClosedRequested = false
    /// 已关闭系统睡眠，或尚未确认恢复成功；重连失败不能清掉这份恢复责任
    public private(set) var lidClosedActive = false
    public private(set) var notice: String?
    public private(set) var noticeIsError = false

    @ObservationIgnored private var assertionID: IOPMAssertionID = 0
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private let settings: AppSettings
    /// 让辅助工具开关“合盖不睡眠”，返回错误说明；测试里换成桩，不碰真实的系统设置
    @ObservationIgnored var setSleepDisabled: (Bool) async -> String?
    /// 合盖运行期间自己定时看电量。指标采样在屏幕睡眠（合盖时必然发生）时会暂停，
    /// 电量保护只挂在采样回调上的话，合上盖子之后它根本不会执行
    @ObservationIgnored var batteryWatchInterval: Swift.Duration = .seconds(60)
    /// 读电量与是否接着电源；测试里换成桩
    @ObservationIgnored var readPower: @Sendable () async -> (level: Double, isPluggedIn: Bool)? = {
        await Task.detached { BatterySampler.powerState() }.value
    }
    @ObservationIgnored private var batteryWatch: Task<Void, Never>?
    /// 关闭合盖运行时没能恢复系统睡眠，之后每隔多久再试一次；用完后按最后一个间隔一直试到成功
    @ObservationIgnored var restoreRetryDelays: [Swift.Duration] = [.seconds(2), .seconds(5), .seconds(15), .seconds(30), .seconds(60)]
    @ObservationIgnored private var restoreRetry: Task<Void, Never>?
    @ObservationIgnored private var isLoweringLidMode = false
    /// 同一时间只向辅助工具下发一个睡眠开关；等待期间的新意图由这次任务继续收敛
    @ObservationIgnored private var lidModeUpdate: Task<String?, Never>?
    @ObservationIgnored private var lidModeNeedsReapply = false
    /// 辅助工具多久不回复就不再等。它卡住时不能让电量保护一直等下去，之后的电量检查都被跳过
    @ObservationIgnored var sleepCallTimeout: Swift.Duration = .seconds(15)
    /// 盖子是否合着；测试里换成桩
    @ObservationIgnored var isLidClosed: () -> Bool = { SystemPower.isLidClosed() }
    /// 让系统立即睡眠，失败时返回错误码；测试里换成桩
    @ObservationIgnored var sleepNow: () -> String? = { SystemPower.sleepNow() }

    init(helper: HelperClient, settings: AppSettings) {
        self.settings = settings
        setSleepDisabled = { await helper.setSleepDisabled($0) }
    }

    func setActive(_ active: Bool) async {
        active ? await start() : await stop(reason: nil)
    }

    func setMode(_ newMode: Mode) {
        mode = newMode
        if isActive { takeAssertion() }
    }

    func setDuration(_ newDuration: Duration) {
        duration = newDuration
        if isActive { scheduleExpiry() }
    }

    func setLidClosed(_ requested: Bool) async {
        lidClosedRequested = requested
        guard isActive else { return }
        await applyLidMode()
    }

    func start() async {
        isActive = true
        notice = nil
        takeAssertion()
        scheduleExpiry()
        if lidClosedRequested { await applyLidMode() }
    }

    func stop(reason: String?) async {
        isActive = false
        endDate = nil
        expiryTask?.cancel()
        releaseAssertion()
        if let error = await restoreSleepIfStale() {
            // 界面已经显示关闭，系统却还禁止睡眠：合上盖子会一直运行，必须接着试到恢复为止
            show(tr("恢复系统睡眠失败：\(error)"), isError: true)
            scheduleRestoreRetry()
            return
        }
        if let reason { show(reason, isError: false) }
    }

    /// 已经不需要合盖运行、系统睡眠却还关着时把它恢复，返回错误说明
    private func restoreSleepIfStale() async -> String? {
        guard !(isActive && lidClosedRequested) else { return nil }
        // 即使本地还没记为生效，也可能有一次开启正在等待回复，不能绕过它。
        return await applyLidMode()
    }

    private func scheduleRestoreRetry() {
        guard restoreRetry == nil else { return }
        restoreRetry = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                guard let self, self.lidClosedActive, !(self.isActive && self.lidClosedRequested),
                      let delay = self.restoreRetryDelays.isEmpty ? nil
                        : self.restoreRetryDelays[min(attempt, self.restoreRetryDelays.count - 1)] else { break }
                attempt += 1
                try? await Task.sleep(for: delay, tolerance: delay / 6)
                guard !Task.isCancelled else { return }
                if await self.restoreSleepIfStale() == nil, !self.lidClosedActive {
                    self.show(tr("系统睡眠已恢复"), isError: false)
                    break
                }
            }
            self?.restoreRetry = nil
        }
    }

    /// 辅助工具重启或重连后强制重新下发，不把旧的“已生效”当作无需重发。
    /// 但重发失败也不证明系统已恢复睡眠：确认之前保留恢复责任与电量看护。
    func reapply() async {
        guard isActive, lidClosedRequested else {
            // 防休眠已经关了、上次却没能恢复系统睡眠：辅助工具回来了，立刻补发，不等下一次重试
            _ = await restoreSleepIfStale()
            return
        }
        lidModeNeedsReapply = true
        await applyLidMode()
    }

    /// 电池电量保护：使用电池供电且电量低于下限时关闭合盖运行（屏幕亮着时由指标采样调用）
    func evaluateBattery(_ battery: BatteryStatus?) {
        guard let battery else { return }
        evaluateBattery(level: battery.level, isPluggedIn: battery.isPluggedIn)
    }

    func evaluateBattery(level: Double, isPluggedIn: Bool) {
        guard lidClosedActive, !isPluggedIn, !isLoweringLidMode,
              level * 100 < Double(settings.lidModeBatteryFloor) else { return }
        isLoweringLidMode = true
        let floor = settings.lidModeBatteryFloor
        Log.power.notice("电量 \(Int(level * 100), privacy: .public)% 低于合盖运行下限 \(floor, privacy: .public)%，关闭合盖运行")
        Task {
            defer { isLoweringLidMode = false }
            lidClosedRequested = false
            await applyLidMode()
            // 没关成功时 applyLidMode 已经给出错误并安排恢复重试。
            guard !lidClosedActive else { return }
            show(tr("电量低于 \(floor)%，已关闭合盖运行"), isError: false)
            // 盖子早就合上了：恢复系统睡眠不会再补一次合盖睡眠，防休眠断言又挡着闲置睡眠，
            // 电脑会一直醒到电量耗尽。主动让它睡
            guard isLidClosed() else { return }
            Log.power.notice("盖子合着，让系统睡眠")
            if let code = sleepNow() { show(tr("无法让系统睡眠（\(code)）"), isError: true) }
        }
    }

    /// 合盖运行生效期间定时看电量，其余时候不跑
    private func syncBatteryWatch() {
        guard lidClosedActive else {
            batteryWatch?.cancel()
            batteryWatch = nil
            return
        }
        guard batteryWatch == nil else { return }
        batteryWatch = Task { [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.batteryWatchInterval else { return }
                try? await Task.sleep(for: interval, tolerance: interval / 6)
                guard !Task.isCancelled, let self else { return }
                if let power = await self.readPower() {
                    self.evaluateBattery(level: power.level, isPluggedIn: power.isPluggedIn)
                }
            }
        }
    }

    /// 退出应用时释放电源断言（合盖设置由 HelperClient 同步恢复）
    func releaseForTermination() {
        releaseAssertion()
    }

    @discardableResult
    private func applyLidMode() async -> String? {
        if let lidModeUpdate { return await lidModeUpdate.value }
        let update = Task {
            let error = await reconcileLidMode()
            // 在任务完成之前清掉，新的调用不能误等一个已经结束、不会再收敛的任务。
            lidModeUpdate = nil
            return error
        }
        lidModeUpdate = update
        return await update.value
    }

    private func reconcileLidMode() async -> String? {
        defer { syncBatteryWatch() }
        while true {
            let wanted = isActive && lidClosedRequested
            guard wanted != lidClosedActive || lidModeNeedsReapply else { return nil }
            lidModeNeedsReapply = false
            Log.power.notice("下发合盖运行：\(wanted ? "关闭系统睡眠" : "恢复系统睡眠", privacy: .public)")
            let reply = await sendSleepDisabled(wanted)
            if reply == nil, wanted {
                // 开启没有回复，可能已经生效：当作已关闭系统睡眠，放弃这次开启，接着恢复
                show(tr("辅助工具没有回复"), isError: true)
                lidClosedActive = true
                lidClosedRequested = false
                continue
            }
            // 恢复没有回复同样按失败处理：保留恢复责任，后面接着重试
            let error: String? = reply ?? tr("辅助工具没有回复")
            if let error {
                show(error, isError: true)
                if wanted != (isActive && lidClosedRequested) {
                    // 等待期间已改为关闭：失败也不能保证开启没有到达远端，补发恢复。
                    if wanted { lidClosedActive = true }
                    continue
                }
                if wanted {
                    lidClosedRequested = lidClosedActive
                } else {
                    // 不把失败的关闭改回“用户想开启”；保留关闭意图，持续补恢复。
                    scheduleRestoreRetry()
                }
                return error
            }
            lidClosedActive = wanted
            // await 期间可能停止、切换开关或重连；按最新意图再看一次。
        }
    }

    /// 带超时地调用辅助工具：外层 nil 表示没等到回复，内层是辅助工具给的错误说明
    private func sendSleepDisabled(_ disabled: Bool) async -> String?? {
        let call = setSleepDisabled
        let timeout = sleepCallTimeout
        let race = SleepCallRace()
        return await withCheckedContinuation { continuation in
            race.continuation = continuation
            race.timer = Task {
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                Log.power.error("辅助工具 \(timeout, privacy: .public) 内没有回复")
                race.finish(nil)
            }
            Task { race.finish(.some(await call(disabled))) }
        }
    }

    private func takeAssertion() {
        releaseAssertion()
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(mode.assertionType as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 tr("OpenStats 防休眠") as CFString,
                                                 &id)
        if result == kIOReturnSuccess {
            assertionID = id
        } else {
            show(tr("无法创建电源断言（\(result)）"), isError: true)
        }
    }

    private func releaseAssertion() {
        guard assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
    }

    private func scheduleExpiry() {
        expiryTask?.cancel()
        guard duration != .unlimited else {
            endDate = nil
            return
        }
        let end = Date().addingTimeInterval(TimeInterval(duration.rawValue * 60))
        endDate = end
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            await self?.stop(reason: tr("已到设定时间，防休眠已关闭"))
        }
    }

    private func show(_ message: String, isError: Bool) {
        // notice 以上的日志系统才会存到磁盘，事后导出诊断信息时查得到
        if isError { Log.power.error("\(message, privacy: .public)") } else { Log.power.notice("\(message, privacy: .public)") }
        notice = message
        noticeIsError = isError
    }
}

/// 超时与回复谁先到用谁，另一个忽略
@MainActor
private final class SleepCallRace {
    var continuation: CheckedContinuation<String??, Never>?
    var timer: Task<Void, Never>?

    func finish(_ value: String??) {
        timer?.cancel()
        continuation?.resume(returning: value)
        continuation = nil
    }
}

/// 读盖子状态、让系统睡眠
enum SystemPower {
    static func isLidClosed() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
        return (value as? Bool) ?? false
    }

    /// 与“苹果菜单 · 睡眠”相同，不受电源断言阻挡；失败时返回错误码
    static func sleepNow() -> String? {
        let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard port != 0 else { return "\(kIOReturnNotFound)" }
        defer { IOServiceClose(port) }
        let result = IOPMSleepSystem(port)
        return result == kIOReturnSuccess ? nil : "\(result)"
    }
}
