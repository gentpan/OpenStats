import Localization
import Metrics
import SwiftUI

/// 每块物理盘一行：盘名、读、写；只有一块盘时不显示
struct DiskDeviceRates: View {
    let disks: [DiskDeviceActivity]

    var body: some View {
        if disks.count > 1 {
            VStack(spacing: DS.Space.s1) {
                HairlineDivider()
                ForEach(disks) { disk in
                    InfoRow(label: disk.name) {
                        Text(verbatim: tr("读 \(Format.menuBarRate(disk.readRate)) · 写 \(Format.menuBarRate(disk.writeRate))"))
                    }
                    .help(disk.bsdName)
                }
            }
        }
    }
}
