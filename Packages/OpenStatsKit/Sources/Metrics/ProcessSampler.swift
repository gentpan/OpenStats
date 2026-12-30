import Darwin
import Foundation

public struct ProcessSampler {
    private struct Identity: Hashable {
        let pid: Int32
        let startTime: UInt64
    }

    struct Meta {
        let name: String
        let path: String?
        let bundle: String?
    }

    private struct Counters {
        var cpuTime: UInt64
        var idleWakeups: UInt64
        var diskRead: UInt64
        var diskWrite: UInt64
        /// 系统估算的累计能耗（纳焦），只有 rusage_info_v6 起才有
        var energy: UInt64?
    }

    private var previous: [Identity: Counters] = [:]
    private var previousTime: UInt64 = 0
    private var metaCache: [Identity: Meta] = [:]
    /// 其他用户进程的累计 CPU 时间（秒），来自 ps
    private var previousSystem: [Int32: Double] = [:]
    private var previousSystemDate: Date?
    /// 其他用户进程的 Footprint，来自 top。读一次约占 0.3 秒 CPU，所以隔 `footprintInterval` 才重读
    private var systemFootprints: [Int32: UInt64] = [:]
    private var footprintDate = Date.distantPast
    private static let footprintInterval: TimeInterval = 10
    private var userNames: [UInt32: String] = [:]

    private static let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()

    public init() {}

    /// 返回按 CPU 排序的进程。当前用户自己的进程读 proc_pid_rusage，数据最全；
    /// `includeSystem` 为真时再用 /bin/ps（系统自带、有 root 权限）补上其他用户与系统的进程，只有 CPU、内存与 CPU 时间；
    /// 内存另从 /usr/bin/top 读，两类进程都是 Footprint，可以放在一起排序。
    public mutating func sample(includeSystem: Bool = false) -> [ProcessUsage] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        guard capacity > 64 else { return [] }
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride)))
        guard count > 0 else { return [] }

        // CPU 时间与墙钟时间都用 mach 绝对时间单位，比值无需换算时基
        let now = mach_absolute_time()
        let elapsed = previousTime > 0 ? now - previousTime : 0
        let seconds = Double(elapsed) * Self.timebase / 1_000_000_000

        var counters: [Identity: Counters] = [:]
        var liveMeta: [Identity: Meta] = [:]
        var results: [ProcessUsage] = []
        var owned = Set<Int32>()
        results.reserveCapacity(count)

        for pid in pids.prefix(count) where pid > 0 {
            guard let info = Self.rusage(pid) else { continue }
            owned.insert(pid)

            let identity = Identity(pid: pid, startTime: info.startTime)
            let current = Counters(cpuTime: info.cpuTime, idleWakeups: info.idleWakeups,
                                   diskRead: info.diskRead, diskWrite: info.diskWrite, energy: info.energy)
            counters[identity] = current

            let meta = metaCache[identity] ?? Self.meta(for: pid)
            liveMeta[identity] = meta

            var usage = ProcessUsage(pid: pid, name: meta.name, executablePath: meta.path,
                                     appBundlePath: meta.bundle, cpu: 0, memory: info.footprint)
            usage.cpuTime = Double(current.cpuTime) * Self.timebase / 1_000_000_000
            if elapsed > 0, let before = previous[identity] {
                if current.cpuTime >= before.cpuTime { usage.cpu = Double(current.cpuTime - before.cpuTime) / Double(elapsed) }
                if seconds > 0 {
                    usage.idleWakeups = Double(current.idleWakeups &- before.idleWakeups) / seconds
                    usage.diskRead = Double(current.diskRead >= before.diskRead ? current.diskRead - before.diskRead : 0) / seconds
                    usage.diskWrite = Double(current.diskWrite >= before.diskWrite ? current.diskWrite - before.diskWrite : 0) / seconds
                    usage.energy = Self.watts(before: before.energy, after: current.energy, seconds: seconds)
                }
            }
            var task = proc_taskinfo()
            if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, Int32(MemoryLayout<proc_taskinfo>.size)) == Int32(MemoryLayout<proc_taskinfo>.size) {
                usage.threads = Int(task.pti_threadnum)
            }
            var bsd = proc_bsdinfo()
            if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, Int32(MemoryLayout<proc_bsdinfo>.size)) == Int32(MemoryLayout<proc_bsdinfo>.size) {
                usage.uid = bsd.pbi_uid
            } else {
                usage.uid = getuid()
            }
            usage.userName = userName(usage.uid)
            results.append(usage)
        }

        previous = counters
        previousTime = now
        metaCache = liveMeta

        if includeSystem {
            results += systemProcesses(excluding: owned)
        } else {
            previousSystem = [:]
            previousSystemDate = nil
            systemFootprints = [:]
            footprintDate = .distantPast
        }

        results.sort { $0.cpu == $1.cpu ? $0.memory > $1.memory : $0.cpu > $1.cpu }
        return results
    }

    struct Rusage {
        var startTime: UInt64
        var cpuTime: UInt64
        var idleWakeups: UInt64
        var diskRead: UInt64
        var diskWrite: UInt64
        var footprint: UInt64
        var energy: UInt64?
    }

    /// 先读 v6（带 ri_energy_nj），系统不支持时退回 v4。Intel 机型上能耗计数恒为 0，视为没有
    private static func rusage(_ pid: pid_t) -> Rusage? {
        var v6 = rusage_info_v6()
        let status6 = withUnsafeMutablePointer(to: &v6) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        if status6 == 0 {
            return Rusage(startTime: v6.ri_proc_start_abstime, cpuTime: v6.ri_user_time + v6.ri_system_time,
                          idleWakeups: v6.ri_interrupt_wkups, diskRead: v6.ri_diskio_bytesread,
                          diskWrite: v6.ri_diskio_byteswritten, footprint: v6.ri_phys_footprint,
                          energy: supportsEnergy ? v6.ri_energy_nj : nil)
        }
        var v4 = rusage_info_v4()
        let status4 = withUnsafeMutablePointer(to: &v4) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard status4 == 0 else { return nil }
        return Rusage(startTime: v4.ri_proc_start_abstime, cpuTime: v4.ri_user_time + v4.ri_system_time,
                      idleWakeups: v4.ri_interrupt_wkups, diskRead: v4.ri_diskio_bytesread,
                      diskWrite: v4.ri_diskio_byteswritten, footprint: v4.ri_phys_footprint, energy: nil)
    }

    /// 只有 Apple 芯片上内核会按核心类型估算进程能耗
    public static var supportsEnergy: Bool { Silicon.isAppleSilicon }

    /// 两次累计能耗（纳焦）之差换算成平均功率（瓦）；计数变小（不该发生）或缺失时为 nil
    static func watts(before: UInt64?, after: UInt64?, seconds: Double) -> Double? {
        guard let before, let after, seconds > 0, after >= before else { return nil }
        return Double(after - before) / 1_000_000_000 / seconds
    }

    // MARK: 系统进程

    private mutating func systemProcesses(excluding owned: Set<Int32>) -> [ProcessUsage] {
        guard let output = Self.run("/bin/ps", ["-axo", "pid=,uid=,time=,comm="]) else { return [] }
        let now = Date()
        if now.timeIntervalSince(footprintDate) >= Self.footprintInterval {
            systemFootprints = Self.run("/usr/bin/top", ["-l", "1", "-stats", "pid,mem"]).map(Self.parseTop) ?? [:]
            footprintDate = now
        }
        let interval = previousSystemDate.map { now.timeIntervalSince($0) } ?? 0
        var times: [Int32: Double] = [:]
        var results: [ProcessUsage] = []

        for entry in Self.parsePS(output) where !owned.contains(entry.pid) {
            times[entry.pid] = entry.cpuTime
            let name = URL(fileURLWithPath: entry.command).lastPathComponent
            var usage = ProcessUsage(pid: entry.pid, name: name.isEmpty ? entry.command : name,
                                     executablePath: entry.command.hasPrefix("/") ? entry.command : nil,
                                     appBundlePath: nil, cpu: 0, memory: systemFootprints[entry.pid] ?? 0)
            usage.hasMemory = systemFootprints[entry.pid] != nil
            if interval > 0, let before = previousSystem[entry.pid], entry.cpuTime >= before {
                usage.cpu = (entry.cpuTime - before) / interval
            }
            usage.cpuTime = entry.cpuTime
            usage.uid = entry.uid
            usage.userName = userName(entry.uid)
            usage.isOwned = false
            results.append(usage)
        }
        previousSystem = times
        previousSystemDate = now
        return results
    }

    struct PSEntry: Equatable {
        let pid: Int32
        let uid: UInt32
        let cpuTime: Double
        let command: String
    }

    /// 解析 `ps -axo pid=,uid=,time=,comm=`；命令路径里可能有空格，取前三列之后的全部内容
    static func parsePS(_ output: String) -> [PSEntry] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard fields.count == 4, let pid = Int32(fields[0]), let uid = UInt32(fields[1]),
                  let time = parseCPUTime(String(fields[2])) else { return nil }
            return PSEntry(pid: pid, uid: uid, cpuTime: time,
                           command: fields[3].trimmingCharacters(in: .whitespaces))
        }
    }

    /// 解析 `top -l 1 -stats pid,mem`：前面是整机概况，“PID MEM” 表头之后每行一个进程，内存带 B / K / M / G 单位
    static func parseTop(_ output: String) -> [Int32: UInt64] {
        let units: [Character: Double] = ["B": 1, "K": 1024, "M": 1_048_576, "G": 1_073_741_824, "T": 1_099_511_627_776]
        var result: [Int32: UInt64] = [:]
        var inTable = false
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            guard inTable else {
                inTable = fields == ["PID", "MEM"]
                continue
            }
            // 数值后面可能带表示增减的 + / -
            guard fields.count == 2, let pid = Int32(fields[0]) else { continue }
            let text = fields[1].trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
            guard let unit = text.last.flatMap({ units[$0] }), let number = Double(text.dropLast()), number >= 0 else { continue }
            result[pid] = UInt64(number * unit)
        }
        return result
    }

    /// ps 的 CPU 时间格式为 “分:秒.百分秒”，时间长时可能带小时 “时:分:秒.百分秒”
    static func parseCPUTime(_ text: String) -> Double? {
        let parts = text.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    private static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    private mutating func userName(_ uid: UInt32) -> String {
        if let cached = userNames[uid] { return cached }
        let name = getpwuid(uid).flatMap { String(cString: $0.pointee.pw_name) } ?? "\(uid)"
        userNames[uid] = name
        return name
    }

    static func meta(for pid: pid_t) -> Meta {
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        let path = pathLength > 0 ? String(nullTerminated: pathBuffer) : nil

        var name = path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        if name.isEmpty {
            var nameBuffer = [CChar](repeating: 0, count: 256)
            proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
            name = String(nullTerminated: nameBuffer)
        }

        // 取最外层 .app，辅助进程也能显示主应用图标
        let bundle = path.flatMap { path -> String? in
            guard let range = path.range(of: ".app/") else { return nil }
            return String(path[..<range.lowerBound]) + ".app"
        }
        return Meta(name: name.isEmpty ? "PID \(pid)" : name, path: path, bundle: bundle)
    }
}
