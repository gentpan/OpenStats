import Foundation
@testable import Metrics
import Testing

@Suite struct DiskActivityTests {
    private func counter(_ id: UInt64, _ bsd: String, external: Bool = false, read: UInt64, write: UInt64) -> DiskCounter {
        DiskCounter(id: id, name: "Disk \(id)", bsdName: bsd, isInternal: !external, read: read, write: write)
    }

    @Test func computesPerDiskRates() throws {
        let previous: [UInt64: DiskCounter] = [1: counter(1, "disk0", read: 1000, write: 2000),
                        2: counter(2, "disk4", external: true, read: 0, write: 0)]
        let current = [counter(2, "disk4", external: true, read: 400, write: 800),
                       counter(1, "disk0", read: 3000, write: 2000)]
        let activity = try #require(DiskActivitySampler.activity(previous: previous, current: current, seconds: 2))
        #expect(activity.readRate == 1200)
        #expect(activity.writeRate == 400)
        // 内置盘排在前面
        #expect(activity.disks.map(\.bsdName) == ["disk0", "disk4"])
        #expect(activity.disks[0].readRate == 1000 && activity.disks[0].writeRate == 0)
        #expect(activity.disks[1].readRate == 200 && activity.disks[1].writeRate == 400)
    }

    @Test func newDiskWaitsForNextSample() throws {
        let previous: [UInt64: DiskCounter] = [1: counter(1, "disk0", read: 0, write: 0)]
        let current = [counter(1, "disk0", read: 100, write: 100), counter(7, "disk6", external: true, read: 50, write: 50)]
        let activity = try #require(DiskActivitySampler.activity(previous: previous, current: current, seconds: 1))
        #expect(activity.disks.map(\.id) == [1])
    }

    @Test func ejectedDiskSkipsTotals() {
        let previous: [UInt64: DiskCounter] = [1: counter(1, "disk0", read: 100, write: 100), 2: counter(2, "disk4", read: 900, write: 900)]
        let current = [counter(1, "disk0", read: 200, write: 200)]
        #expect(DiskActivitySampler.activity(previous: previous, current: current, seconds: 1) == nil)
    }

    @Test func emptyReaderSlotIsNotListed() throws {
        let previous: [UInt64: DiskCounter] = [1: counter(1, "disk0", read: 0, write: 0), 3: counter(3, "", read: 5, write: 5)]
        let current = [counter(1, "disk0", read: 10, write: 10), counter(3, "", read: 5, write: 5)]
        let activity = try #require(DiskActivitySampler.activity(previous: previous, current: current, seconds: 1))
        #expect(activity.disks.count == 1)
    }

    @Test func rejectsStaleInterval() {
        let previous: [UInt64: DiskCounter] = [1: counter(1, "disk0", read: 0, write: 0)]
        #expect(DiskActivitySampler.activity(previous: previous, current: [counter(1, "disk0", read: 1, write: 1)], seconds: 61) == nil)
    }

    @Test func readsRealCounters() {
        // 真机上至少能列出启动盘；CI 虚拟机里可能为空，只检查不崩溃
        let counters = DiskActivitySampler.counters() ?? []
        #expect(counters.allSatisfy { !$0.bsdName.isEmpty || $0.name.isEmpty })
    }
}
