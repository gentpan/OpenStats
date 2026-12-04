import Darwin
import Foundation
import IOKit

/// 一个进程在两次采样之间占用 GPU 的比例
public struct GPUProcessUsage: Sendable, Equatable, Identifiable {
    public var id: Int32 { pid }
    public let pid: Int32
    public let name: String
    public let executablePath: String?
    public let appBundlePath: String?
    /// 0...1：这段时间里 GPU 为它工作的时间占比
    public var utilization: Double

    public init(pid: Int32, name: String, executablePath: String?, appBundlePath: String?, utilization: Double) {
        self.pid = pid
        self.name = name
        self.executablePath = executablePath
        self.appBundlePath = appBundlePath
        self.utilization = utilization
    }
}

/// 按进程统计 GPU 占用。Apple 芯片的 GPU 驱动为每个使用 GPU 的进程建一个用户客户端
/// （IORegistry 里 IOAccelerator 下的 AGXDeviceUserClient），属性 `AppUsage` 里记着
/// 该进程累计占用 GPU 的时间（`accumulatedGPUTime`，纳秒），`IOUserClientCreator` 写着 “pid 424, WindowServer”。
/// 相邻两次采样的差除以经过的时间就是占用比例。不需要 root；Intel 与 AMD 显卡没有这些属性，结果为空。
public struct GPUProcessSampler {
    private var previous: [Int32: UInt64] = [:]
    private var previousTime: UInt64 = 0
    private var metaCache: [Int32: (name: String, meta: ProcessSampler.Meta)] = [:]

    public init() {}

    /// 返回占用大于 0 的进程，按占用从高到低
    public mutating func sample() -> [GPUProcessUsage] {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let clients = Self.readClients()
        var current: [Int32: UInt64] = [:]
        var names: [Int32: String] = [:]
        for client in clients {
            current[client.pid, default: 0] += client.gpuTime
            names[client.pid] = client.name
        }
        defer {
            previous = current
            previousTime = now
        }
        guard previousTime > 0, now > previousTime else { return [] }
        let shares = Self.utilization(previous: previous, current: current, elapsedNanoseconds: now - previousTime)

        var cache: [Int32: (name: String, meta: ProcessSampler.Meta)] = [:]
        var result: [GPUProcessUsage] = []
        for (pid, share) in shares where share > 0 {
            let name = names[pid] ?? ""
            // 进程号可能被新进程复用：名字变了就重新读路径
            let meta = metaCache[pid].flatMap { $0.name == name ? $0.meta : nil } ?? ProcessSampler.meta(for: pid)
            cache[pid] = (name, meta)
            result.append(GPUProcessUsage(pid: pid, name: meta.name.hasPrefix("PID ") && !name.isEmpty ? name : meta.name,
                                          executablePath: meta.path, appBundlePath: meta.bundle, utilization: share))
        }
        metaCache = cache
        return result.sorted { $0.utilization > $1.utilization }
    }

    struct Client: Equatable {
        let pid: Int32
        let name: String
        let gpuTime: UInt64
    }

    /// “pid 424, WindowServer” → (424, "WindowServer")
    static func parseCreator(_ text: String) -> (pid: Int32, name: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("pid ") else { return nil }
        let rest = trimmed.dropFirst(4)
        let parts = rest.split(separator: ",", maxSplits: 1)
        guard let first = parts.first, let pid = Int32(first.trimmingCharacters(in: .whitespaces)), pid > 0 else { return nil }
        let name = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        return (pid, name)
    }

    /// AppUsage 数组里各项（每种 API 一项）的 accumulatedGPUTime 之和
    static func accumulatedTime(_ appUsage: Any?) -> UInt64 {
        guard let entries = appUsage as? [[String: Any]] else { return 0 }
        return entries.reduce(0) { total, entry in
            let value = (entry["accumulatedGPUTime"] as? NSNumber)?.int64Value ?? 0
            return total + UInt64(max(0, value))
        }
    }

    /// 两次累计时间之差除以经过的时间；新出现的进程这次不算（没有起点），计数变小（进程号被复用）记为 0。
    /// 多条命令队列可以并行，结果封顶为 1
    static func utilization(previous: [Int32: UInt64], current: [Int32: UInt64], elapsedNanoseconds: UInt64) -> [Int32: Double] {
        guard elapsedNanoseconds > 0 else { return [:] }
        var result: [Int32: Double] = [:]
        for (pid, time) in current {
            guard let before = previous[pid] else { continue }
            let delta = time >= before ? time - before : 0
            result[pid] = min(1, Double(delta) / Double(elapsedNanoseconds))
        }
        return result
    }

    private static func readClients() -> [Client] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var clients: [Client] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var children: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &children) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(children) }
            while case let child = IOIteratorNext(children), child != 0 {
                defer { IOObjectRelease(child) }
                // 只读这两个属性，不复制整张属性表
                guard let creator = IORegistry.property(child, "IOUserClientCreator") as? String,
                      let parsed = parseCreator(creator) else { continue }
                let time = accumulatedTime(IORegistry.property(child, "AppUsage"))
                clients.append(Client(pid: parsed.pid, name: parsed.name, gpuTime: time))
            }
        }
        return clients
    }
}
