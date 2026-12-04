import Foundation
import Localization
import Metrics
import Observation
import os

/// CPU 压力测试：在每个逻辑核心上跑一条纯计算线程，期间记录 CPU 温度、性能核频率与整机功耗。
/// 可随时停止；到时自动停止；应用退出时停止。线程只做浮点运算，不分配内存、不碰磁盘
@MainActor
@Observable
public final class StressTestController {
    public enum Length: Int, CaseIterable, Identifiable {
        case seconds30 = 30, minute1 = 60, minutes3 = 180

        public var id: Int { rawValue }

        var title: String {
            switch self {
            case .seconds30: tr("30 秒")
            case .minute1: tr("1 分钟")
            case .minutes3: tr("3 分钟")
            }
        }
    }

    public var length: Length = .minute1
    public private(set) var isRunning = false
    public private(set) var startDate: Date?
    public private(set) var samples: [StressSample] = []
    /// 上一次（或正在进行的）测试的结果
    public private(set) var summary: StressSummary?

    @ObservationIgnored private var flag: StopFlag?
    @ObservationIgnored private var timer: Task<Void, Never>?

    public init() {}

    public func start() {
        guard !isRunning else { return }
        let flag = StopFlag()
        self.flag = flag
        samples = []
        summary = nil
        startDate = Date()
        isRunning = true
        let workers = max(1, ProcessInfo.processInfo.activeProcessorCount)
        for index in 0..<workers {
            let thread = Thread { Self.burn(until: flag) }
            thread.name = "OpenStats stress \(index)"
            thread.qualityOfService = .userInitiated
            thread.start()
        }
        let seconds = length.rawValue
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    public func stop() {
        flag?.stop()
        flag = nil
        timer?.cancel()
        timer = nil
        guard isRunning else { return }
        isRunning = false
        summary = StressSummary.summarize(samples)
    }

    /// 每次采样后调用：测试进行中时记录一个点
    func record(_ store: MetricsStore) {
        guard isRunning, let startDate else { return }
        let sample = StressSample(elapsed: Date().timeIntervalSince(startDate),
                                  temperature: store.sensors?.temperature(.cpu)?.maximum,
                                  frequency: store.power?.clusterFrequency[0],
                                  power: store.power?.system,
                                  throttling: store.throttle?.isThrottling ?? false)
        samples.append(sample)
        summary = StressSummary.summarize(samples)
    }

    var progress: Double {
        guard isRunning, let startDate else { return summary == nil ? 0 : 1 }
        return min(1, Date().timeIntervalSince(startDate) / Double(length.rawValue))
    }

    /// 纯浮点运算；每算一批检查一次停止标记
    nonisolated private static func burn(until flag: StopFlag) {
        var x = 1.000_1
        while !flag.isStopped {
            for _ in 0..<200_000 {
                x = x * 1.000_000_1 + 0.000_000_1
                if x > 2 { x = 1.000_1 }
            }
        }
        // 防止编译器把循环当成无用代码删掉
        if x == 0 { print(x) }
    }
}

/// 计算线程共享的停止标记
final class StopFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isStopped: Bool { state.withLock { $0 } }

    func stop() { state.withLock { $0 = true } }
}
