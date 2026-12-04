import Localization
import Metrics
import SwiftUI
import WidgetKit

// 网速：主应用在运行时用它写的快照（带最近一段的曲线）；否则自己隔一秒读两次网卡计数相减

struct NetworkEntry: TimelineEntry {
    let date: Date
    let download: Double?
    let upload: Double?
    var downloadHistory: [Double] = []
    var uploadHistory: [Double] = []
    var interfaceName: String?

    static let placeholder = NetworkEntry(date: .now, download: 2_400_000, upload: 180_000,
                                          downloadHistory: (0..<30).map { 1_000_000 + Double($0 % 7) * 300_000 },
                                          uploadHistory: (0..<30).map { 100_000 + Double($0 % 5) * 40_000 },
                                          interfaceName: "Wi-Fi")
}

struct NetworkProvider: TimelineProvider {
    func placeholder(in context: Context) -> NetworkEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping (NetworkEntry) -> Void) {
        completion(context.isPreview ? .placeholder : Self.read())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NetworkEntry>) -> Void) {
        let entry = Self.read()
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(5 * 60))))
    }

    static func read() -> NetworkEntry {
        let shared = WidgetShare.read()
        WidgetLanguage.configure(shared)
        if let shared, shared.hasFreshMetrics(), let download = shared.download, let upload = shared.upload {
            return NetworkEntry(date: .now, download: download, upload: upload,
                                downloadHistory: shared.downloadHistory, uploadHistory: shared.uploadHistory,
                                interfaceName: shared.interfaceName)
        }
        var sampler = NetworkSampler()
        _ = sampler.sample()
        Thread.sleep(forTimeInterval: 1)
        let rate = sampler.sample()
        return NetworkEntry(date: .now, download: rate?.downloadBytesPerSecond, upload: rate?.uploadBytesPerSecond,
                            interfaceName: NetworkSampler.primaryInterface()?.displayName)
    }
}

/// 下载、上传两条折线，按两者共同的最大值缩放
struct RateChart: View {
    let download: [Double]
    let upload: [Double]

    var body: some View {
        GeometryReader { proxy in
            let peak = max(1, (download + upload).max() ?? 1)
            ZStack {
                line(download, peak: peak, size: proxy.size).stroke(Palette.primary, lineWidth: 1.5)
                line(upload, peak: peak, size: proxy.size).stroke(Palette.upload, lineWidth: 1.5)
            }
        }
    }

    private func line(_ values: [Double], peak: Double, size: CGSize) -> Path {
        Path { path in
            guard values.count > 1 else { return }
            let step = size.width / CGFloat(values.count - 1)
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: CGFloat(index) * step, y: size.height * (1 - CGFloat(min(1, value / peak))))
                index == 0 ? path.move(to: point) : path.addLine(to: point)
            }
        }
    }
}

struct NetworkWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NetworkEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(symbol: "arrow.up.arrow.down", title: entry.interfaceName ?? tr("网络"), date: entry.date)
            if family == .systemMedium {
                HStack(alignment: .center, spacing: 12) {
                    rates
                    if entry.downloadHistory.count > 1 {
                        RateChart(download: entry.downloadHistory, upload: entry.uploadHistory)
                    }
                }
            } else {
                Spacer(minLength: 0)
                rates
                Spacer(minLength: 0)
            }
        }
        .widgetBackground()
    }

    private var rates: some View {
        VStack(alignment: .leading, spacing: 8) {
            rate(symbol: "arrow.down", title: tr("下载"), value: entry.download, color: Palette.primary)
            rate(symbol: "arrow.up", title: tr("上传"), value: entry.upload, color: Palette.upload)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func rate(symbol: String, title: String, value: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11))
                .foregroundStyle(color)
            Text(value.map(Format.menuBarRate) ?? "—")
                .font(.system(size: 20, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(Palette.textPrimary)
        }
    }
}

struct NetworkWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.network, provider: NetworkProvider()) { entry in
            NetworkWidgetView(entry: entry)
        }
        .configurationDisplayName(tr("网络速度"))
        .description(tr("下载与上传速度"))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
