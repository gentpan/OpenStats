import Foundation
import SMC

/// 描述当前界面需要哪些指标。面板关闭时只采菜单栏用到的项目。
public struct MetricsDemand: Sendable, Equatable {
    public var interval: Duration = .seconds(2)
    public var memory = false
    public var network = false
    public var gpu = false
    public var disk = false
    public var battery = false
    public var processes = false
    /// 进程管理器打开时：连同其他用户与系统的进程一起采集
    public var systemProcesses = false
    public var temperatures: Set<TemperatureGroup> = []
    public var fans = false
    /// 风扇的目标转速、模式与起步状态；为假时只读转速（菜单栏只显示转速）
    public var fanDetail = false
    /// 整机、电源与电池功率（SMC，几乎没有开销）
    public var power = false
    /// GPU 功耗（IOReport 能耗计数）
    public var gpuPower = false
    /// GPU 工作频率（IOReport 性能状态）
    public var gpuFrequency = false
    /// 各类核心的频率
    public var cpuFrequency = false
    /// 磁盘读写速率与 SMART 健康信息
    public var diskDetail = false
    /// 只要磁盘读写速率（自定义提醒用），不读 SMART
    public var diskActivity = false
    /// 菜单栏单独显示的 SMC 温度传感器（键名）
    public var sensorKeys: Set<String> = []
    /// 菜单栏显示 SSD 温度：每分钟读一次 SMART
    public var ssdTemperature = false
    /// 各进程的 GPU 占用（Apple 芯片）
    public var gpuProcesses = false

    public init() {}
}

public actor MetricsHub {
    private var cpu = CPUSampler()
    private let memory = MemorySampler()
    private var network = NetworkSampler()
    private var processes = ProcessSampler()
    private let sensors = SensorSampler()
    private let power = PowerSampler()
    private var diskActivity = DiskActivitySampler()
    private var gpuProcesses = GPUProcessSampler()
    private var throttle = ThrottleDetector()
    private lazy var performanceCores: [Int] = CPUSampler.topology().clusters.first { $0.id == 0 }?.coreIndices ?? []

    private var demand = MetricsDemand()
    private var handler: (@MainActor @Sendable (MetricsSnapshot) -> Void)?
    private var loop: Task<Void, Never>?
    private var paused = false
    /// 启动后第一次采集全部指标，面板首次打开时各页面已有数据，高度一次测准
    private var primed = false

    private var lastDisk = Date.distantPast
    private var lastBattery = Date.distantPast
    private var lastInterface = Date.distantPast
    private var lastPower = Date.distantPast
    private var lastDiskHealth = Date.distantPast

    public init() {}

    public func start(handler: @escaping @MainActor @Sendable (MetricsSnapshot) -> Void) {
        self.handler = handler
        restart()
    }

    public func update(_ newDemand: MetricsDemand) {
        guard newDemand != demand else { return }
        let needsImmediateRefresh = newDemand.interval < demand.interval
            || (newDemand.processes && !demand.processes)
            || (newDemand.disk && !demand.disk)
            || (newDemand.diskDetail && !demand.diskDetail)
            || (newDemand.ssdTemperature && !demand.ssdTemperature)
        if (newDemand.power && !demand.power) || (newDemand.gpuPower && !demand.gpuPower)
            || (newDemand.gpuFrequency && !demand.gpuFrequency) || (newDemand.cpuFrequency && !demand.cpuFrequency) {
            lastPower = .distantPast
        }
        demand = newDemand
        if needsImmediateRefresh {
            lastDisk = .distantPast
            lastBattery = .distantPast
            lastInterface = .distantPast
            lastDiskHealth = .distantPast
        }

        restart()
    }

    /// 锁屏、屏幕休眠或系统睡眠时暂停采样
    public func setPaused(_ value: Bool) {
        guard value != paused else { return }
        paused = value
        restart()
    }

    /// 只读一次风扇状态：切换档位后跟踪风扇起步，不打断常规采样
    public func sampleFans() -> [FanState] {
        sensors.sample(groups: [], includeFans: true)?.fans ?? []
    }

    /// 菜单栏传感器列表：这台 Mac 上每组可单独显示的传感器
    public func availableSensorKeys() -> [TemperatureGroup: [String]] {
        sensors.availableKeys()
    }

    /// 单独读一次温度与风扇（含最低、最高转速）：快捷指令与小组件快照用，不改变常规采样范围
    public func sampleSensors(groups: Set<TemperatureGroup>, includeFans: Bool) -> SensorReadings? {
        sensors.sample(groups: groups, includeFans: includeFans, fanDetail: includeFans)
    }

    public func stop() {
        loop?.cancel()
        loop = nil
        handler = nil
    }

    private static func everything(interval: Duration) -> MetricsDemand {
        var demand = MetricsDemand()
        demand.interval = interval
        demand.memory = true
        demand.network = true
        demand.gpu = true
        demand.disk = true
        demand.battery = true
        demand.processes = true
        demand.temperatures = Set(TemperatureGroup.allCases)
        demand.fans = true
        demand.fanDetail = true
        demand.power = true
        demand.cpuFrequency = true
        demand.diskDetail = true
        return demand
    }

    /// 降频判断要的读数：性能核（perflevel 0）的频率与占用、CPU 最高温度、系统热状态
    private func throttleSample(_ snapshot: MetricsSnapshot) -> ThrottleSample? {
        guard let power = snapshot.power, let frequency = power.clusterFrequency[0],
              let maximum = power.clusterMaxFrequency[0], let perCore = snapshot.cpu?.perCore else { return nil }
        let loads = performanceCores.compactMap { $0 < perCore.count ? perCore[$0] : nil }
        guard !loads.isEmpty else { return nil }
        return ThrottleSample(frequency: frequency, maxFrequency: maximum, load: loads.reduce(0, +) / Double(loads.count),
                              temperature: snapshot.sensors?.temperature(.cpu)?.maximum,
                              thermalState: ProcessInfo.processInfo.thermalState.rawValue)
    }

    private func restart() {
        loop?.cancel()
        guard !paused, handler != nil else {
            loop = nil
            return
        }
        loop = Task { await self.run() }
    }

    private func run() async {
        while !Task.isCancelled {
            let snapshot = collect()
            if let handler { await handler(snapshot) }
            // 容差让系统合并定时器唤醒，降低功耗
            try? await Task.sleep(for: demand.interval, tolerance: demand.interval / 4)
        }
    }

    private func collect() -> MetricsSnapshot {
        let now = Date()
        var snapshot = MetricsSnapshot()
        let demand = primed ? self.demand : Self.everything(interval: self.demand.interval)
        primed = true
        snapshot.cpu = cpu.sample()

        if demand.memory { snapshot.memory = memory.sample() }
        if demand.network {
            snapshot.network = network.sample()
            if now.timeIntervalSince(lastInterface) > 15 {
                snapshot.networkInterface = NetworkSampler.primaryInterface()
                snapshot.didReadNetworkInterface = true
                lastInterface = now
            }
        }
        if demand.gpu { snapshot.gpu = GPUSampler.sample() }
        if demand.disk, now.timeIntervalSince(lastDisk) > 30 {
            // 磁盘页开着时每次都重新统计可清除空间，其余时候沿用 5 分钟内的结果
            snapshot.disk = DiskSampler.sample(fresh: demand.diskDetail, now: now)
            lastDisk = now
        }
        if demand.battery, now.timeIntervalSince(lastBattery) > 10 {
            snapshot.battery = BatterySampler.sample(waitForSystemHealth: true)
            lastBattery = now
        }
        if demand.processes || demand.systemProcesses {
            snapshot.processes = processes.sample(includeSystem: demand.systemProcesses)
            snapshot.systemCounts = SystemCounts.read()
        }
        if !demand.temperatures.isEmpty || demand.fans || !demand.sensorKeys.isEmpty {
            snapshot.sensors = sensors.sample(groups: demand.temperatures, keys: demand.sensorKeys,
                                              includeFans: demand.fans, fanDetail: demand.fanDetail)
        }
        if demand.diskDetail || demand.diskActivity {
            snapshot.diskActivity = diskActivity.sample(now: now)
        }
        if demand.diskDetail || demand.ssdTemperature, now.timeIntervalSince(lastDiskHealth) > 60 {
            snapshot.diskHealth = DiskHealthReader.read()
            lastDiskHealth = now
        }
        // IOReport 采样有一定开销，至少间隔 2 秒
        if demand.power || demand.gpuPower || demand.gpuFrequency || demand.cpuFrequency,
           now.timeIntervalSince(lastPower) >= 1.9 {
            snapshot.power = power.sample(gpu: demand.gpuPower, gpuFrequency: demand.gpuFrequency,
                                          frequency: demand.cpuFrequency, now: now)
            lastPower = now
            if demand.cpuFrequency {
                snapshot.throttle = throttle.update(throttleSample(snapshot), at: now)
            }
        }
        if demand.gpuProcesses {
            let usage = gpuProcesses.sample()
            snapshot.gpuProcesses = usage
            if var processes = snapshot.processes {
                let byPID = Dictionary(usage.map { ($0.pid, $0.utilization) }, uniquingKeysWith: +)
                for index in processes.indices { processes[index].gpu = byPID[processes[index].pid] ?? 0 }
                snapshot.processes = processes
            }
        }
        return snapshot
    }
}
