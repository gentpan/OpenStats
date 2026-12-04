import Foundation
import IOKit

/// 启动磁盘的 NVMe SMART 健康信息
public struct DiskHealth: Sendable, Equatable {
    public var model: String
    /// 已消耗的寿命（厂商估算，可以超过 100）
    public var percentageUsed: Int
    public var availableSpare: Int
    public var availableSpareThreshold: Int
    public var temperature: Double?
    public var bytesRead: UInt64
    public var bytesWritten: UInt64
    public var powerOnHours: UInt64
    public var powerCycles: UInt64
    public var unsafeShutdowns: UInt64
    public var mediaErrors: UInt64
    public var criticalWarning: UInt8

    public var remainingLife: Int { max(0, 100 - percentageUsed) }
}

/// 通过系统自带的 NVMeSMARTLib 插件读取 SMART，不需要 root
public enum DiskHealthReader {
    public static func read() -> DiskHealth? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDevice"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let capable = IORegistryEntryCreateCFProperty(service, "NVMe SMART Capable" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? Bool, capable,
                  let bytes = smartData(for: service) else { continue }
            // 型号在上层的 NVMe 控制器上
            let model = (IORegistryEntrySearchCFProperty(service, kIOServicePlane, "Model Number" as CFString, kCFAllocatorDefault,
                                                         IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? String)?
                .trimmingCharacters(in: .whitespaces) ?? "SSD"
            return parse(bytes, model: model)
        }
        return nil
    }

    /// NVMe 1.0c 5.10.1.2：512 字节 SMART / Health 日志，小端，无对齐填充
    static func parse(_ data: [UInt8], model: String) -> DiskHealth? {
        guard data.count >= 192 else { return nil }
        func u64(_ offset: Int) -> UInt64 {
            (0..<8).reduce(UInt64(0)) { $0 | UInt64(data[offset + $1]) << (8 * UInt64($1)) }
        }
        let kelvin = Double(UInt16(data[1]) | UInt16(data[2]) << 8)
        // 数据单位为 1000 个 512 字节扇区
        let unit: UInt64 = 512 * 1000
        return DiskHealth(model: model,
                          percentageUsed: Int(data[5]),
                          availableSpare: Int(data[3]),
                          availableSpareThreshold: Int(data[4]),
                          temperature: kelvin > 200 ? kelvin - 273.15 : nil,
                          bytesRead: u64(32).multipliedReportingOverflow(by: unit).partialValue,
                          bytesWritten: u64(48).multipliedReportingOverflow(by: unit).partialValue,
                          powerOnHours: u64(128),
                          powerCycles: u64(112),
                          unsafeShutdowns: u64(144),
                          mediaErrors: u64(160),
                          criticalWarning: data[0])
    }

    private static func smartData(for service: io_service_t) -> [UInt8]? {
        // kIOCFPlugInInterfaceID、kIONVMeSMARTUserClientTypeID、kIONVMeSMARTInterfaceID 是 C 宏，Swift 里按字节重建
        let pluginInterfaceID = CFUUIDGetConstantUUIDWithBytes(nil, 0xC2, 0x44, 0xE8, 0x58, 0x10, 0x9C, 0x11, 0xD4,
                                                               0x91, 0xD4, 0x00, 0x50, 0xE4, 0xC6, 0x42, 0x6F)
        let userClientTypeID = CFUUIDGetConstantUUIDWithBytes(nil, 0xAA, 0x0F, 0xA6, 0xF9, 0xC2, 0xD6, 0x45, 0x7F,
                                                              0xB1, 0x0B, 0x59, 0xA1, 0x32, 0x53, 0x29, 0x2F)
        let smartInterfaceID = CFUUIDGetConstantUUIDWithBytes(nil, 0xCC, 0xD1, 0xDB, 0x19, 0xFD, 0x9A, 0x4D, 0xAF,
                                                              0xBF, 0x95, 0x12, 0x45, 0x4B, 0x23, 0x0A, 0xB6)
        var plugin: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var score: Int32 = 0
        guard IOCreatePlugInInterfaceForService(service, userClientTypeID, pluginInterfaceID, &plugin, &score) == KERN_SUCCESS,
              let plugin, let vtable = plugin.pointee?.pointee else { return nil }
        defer { _ = vtable.Release(plugin) }

        var smart: LPVOID?
        guard vtable.QueryInterface(plugin, CFUUIDGetUUIDBytes(smartInterfaceID), &smart) == S_OK, let smart else { return nil }
        // IONVMeSMARTInterface：IUNKNOWN_C_GUTS（4 个指针）、version、revision，之后第一个函数是 SMARTReadData
        let interface = smart.assumingMemoryBound(to: UnsafeMutableRawPointer.self)
        let table = interface.pointee
        typealias Release = @convention(c) (UnsafeMutableRawPointer?) -> UInt32
        typealias ReadData = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> IOReturn
        defer { _ = table.load(fromByteOffset: 24, as: Release.self)(smart) }
        let readData = table.load(fromByteOffset: 40, as: ReadData.self)
        var buffer = [UInt8](repeating: 0, count: 512)
        let result = buffer.withUnsafeMutableBytes { readData(smart, $0.baseAddress) }
        return result == kIOReturnSuccess ? buffer : nil
    }
}

/// 所有块设备的读写速率（字节 / 秒）
public struct DiskActivity: Sendable, Equatable {
    public var readRate: Double
    public var writeRate: Double
    /// 每块物理盘（含外置盘与已挂载的磁盘镜像）各自的速率；第一次见到的盘要等下一次采样才有
    public var disks: [DiskDeviceActivity] = []
}

/// 一块物理盘的读写速率
public struct DiskDeviceActivity: Sendable, Equatable, Identifiable {
    /// IORegistry 条目号，盘插着期间不变
    public let id: UInt64
    /// 型号，例如 “APPLE SSD AP2048Z”；读不到时用 BSD 名
    public var name: String
    /// 例如 “disk0”
    public var bsdName: String
    public var isInternal: Bool
    public var readRate: Double
    public var writeRate: Double
}

/// 一块盘的累计读写字节数
struct DiskCounter: Sendable, Equatable {
    var id: UInt64
    var name: String
    var bsdName: String
    var isInternal: Bool
    var read: UInt64
    var write: UInt64
}

/// 读取 IOBlockStorageDriver 的累计读写字节数，两次采样相减得到速率
public struct DiskActivitySampler {
    private var previous: (date: Date, counters: [UInt64: DiskCounter])?

    public init() {}

    public mutating func sample(now: Date = Date()) -> DiskActivity? {
        guard let counters = Self.counters() else { return nil }
        defer { previous = (now, Dictionary(counters.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })) }
        guard let previous, now > previous.date else { return nil }
        return Self.activity(previous: previous.counters, current: counters, seconds: now.timeIntervalSince(previous.date))
    }

    /// 合计速率沿用原来的口径：所有盘的累计值相加后相减；合计变小（盘被推出）时这一次不计。
    /// 每块盘单独相减，新插上的盘或累计值变小的盘这一次不列出
    static func activity(previous: [UInt64: DiskCounter], current: [DiskCounter], seconds: TimeInterval) -> DiskActivity? {
        guard seconds > 0, seconds < 60 else { return nil }
        let oldRead = previous.values.reduce(UInt64(0)) { $0 &+ $1.read }
        let oldWrite = previous.values.reduce(UInt64(0)) { $0 &+ $1.write }
        let newRead = current.reduce(UInt64(0)) { $0 &+ $1.read }
        let newWrite = current.reduce(UInt64(0)) { $0 &+ $1.write }
        guard newRead >= oldRead, newWrite >= oldWrite else { return nil }
        let disks = current.compactMap { counter -> DiskDeviceActivity? in
            guard !counter.bsdName.isEmpty, let old = previous[counter.id], counter.read >= old.read, counter.write >= old.write else { return nil }
            return DiskDeviceActivity(id: counter.id, name: counter.name, bsdName: counter.bsdName, isInternal: counter.isInternal,
                                      readRate: Double(counter.read - old.read) / seconds,
                                      writeRate: Double(counter.write - old.write) / seconds)
        }
        // 内置盘在前，其余按 BSD 编号
        .sorted { ($0.isInternal ? 0 : 1, $0.bsdName.count, $0.bsdName) < ($1.isInternal ? 0 : 1, $1.bsdName.count, $1.bsdName) }
        return DiskActivity(readRate: Double(newRead - oldRead) / seconds,
                            writeRate: Double(newWrite - oldWrite) / seconds,
                            disks: disks)
    }

    /// 每个插着介质的 IOBlockStorageDriver 一项；空着的读卡器不算
    static func counters() -> [DiskCounter]? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        var counters: [DiskCounter] = []
        while case let driver = IOIteratorNext(iterator), driver != 0 {
            defer { IOObjectRelease(driver) }
            guard let statistics = IORegistryEntryCreateCFProperty(driver, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: Any] else { continue }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(driver, &id)
            let read = (statistics["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            let write = (statistics["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            guard let media = mediaName(of: driver) else {
                // 没有介质时累计值通常是 0；不为 0 也照样计入合计，只是不单独列出
                if read > 0 || write > 0 {
                    counters.append(DiskCounter(id: id, name: "", bsdName: "", isInternal: true, read: read, write: write))
                }
                continue
            }
            let device = deviceInfo(of: driver)
            let name = device.product ?? (media.name.hasSuffix(" Media") ? String(media.name.dropLast(6)) : media.name)
            counters.append(DiskCounter(id: id, name: name.isEmpty ? media.bsdName : name, bsdName: media.bsdName,
                                        isInternal: device.isInternal, read: read, write: write))
        }
        return counters
    }

    /// 驱动下面的整盘 IOMedia：名称与 BSD 名
    private static func mediaName(of driver: io_registry_entry_t) -> (name: String, bsdName: String)? {
        var child: io_registry_entry_t = 0
        guard IORegistryEntryGetChildEntry(driver, kIOServicePlane, &child) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(child) }
        guard IOObjectConformsTo(child, "IOMedia") != 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 128)
        IORegistryEntryGetName(child, &buffer)
        let name = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let bsd = IORegistryEntryCreateCFProperty(child, "BSD Name" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String ?? ""
        return (name, bsd)
    }

    /// 驱动上面的块设备：型号与是否内置
    private static func deviceInfo(of driver: io_registry_entry_t) -> (product: String?, isInternal: Bool) {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(driver, kIOServicePlane, &parent) == KERN_SUCCESS else { return (nil, true) }
        defer { IOObjectRelease(parent) }
        let characteristics = IORegistryEntryCreateCFProperty(parent, "Device Characteristics" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
        let product = (characteristics?["Product Name"] as? String)?.trimmingCharacters(in: .whitespaces)
        let vendor = (characteristics?["Vendor Name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let protocolInfo = IORegistryEntryCreateCFProperty(parent, "Protocol Characteristics" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
        let location = protocolInfo?["Physical Interconnect Location"] as? String
        // 外置盘的型号常常不带厂商名，补上更好认
        let full = product.map { vendor.isEmpty || $0.hasPrefix(vendor) ? $0 : "\(vendor) \($0)" }
        return (full?.isEmpty == false ? full : nil, location.map { $0 == "Internal" } ?? true)
    }
}
