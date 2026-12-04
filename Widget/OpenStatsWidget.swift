import Localization
import Metrics
import SwiftUI
import WidgetKit

// 桌面小组件与控制中心控件。扩展是沙盒进程：
// - CPU、内存、磁盘、电池、网速自己读，不依赖主应用；
// - 温度、风扇（SMC 在沙盒里打不开）和蓝牙电量（要起 system_profiler）读主应用写的共享快照，
//   主应用没在运行时这些项显示为空；
// - 控件的操作交给主应用执行（见 Controls.swift）。
// 刷新频率由系统决定，适合“看一眼”，实时数据仍以菜单栏为准。

@main
struct OpenStatsWidgets: WidgetBundle {
    init() {
        WidgetLanguage.configure()
    }

    var body: some Widget {
        SystemWidget()
        NetworkWidget()
        ThermalWidget()
        BatteryWidget()
        if #available(macOS 26.0, *) {
            KeepAwakeControl()
            PurgeMemoryControl()
            OpenAppControl()
        }
    }
}

/// 界面语言跟主应用一致：主应用把当前语言写在快照里；没有快照时跟随系统
enum WidgetLanguage {
    static func configure(_ snapshot: WidgetSnapshot? = WidgetShare.read()) {
        guard let snapshot else {
            L10n.configure(.system)
            return
        }
        L10n.configure(snapshot.language.flatMap(AppLanguage.init(rawValue:)) ?? (snapshot.english ? .english : .chinese))
    }
}

// MARK: - 共用视图

enum Palette {
    static let primary = Color(light: 0x2563EB, dark: 0x3B82F6)
    static let success = Color(light: 0x16A34A, dark: 0x22C55E)
    static let warning = Color(light: 0xD97706, dark: 0xF59E0B)
    static let error = Color(light: 0xDC2626, dark: 0xF87171)
    static let upload = Color(light: 0xDB2777, dark: 0xF472B6)
    static let textPrimary = Color(light: 0x111827, dark: 0xF3F4F6)
    static let textSecondary = Color(light: 0x6B7280, dark: 0x9CA3AF)
    static let track = Color.primary.opacity(0.08)
    static let background = Color(light: 0xFFFFFF, dark: 0x0B0B0D)

    static func load(_ fraction: Double) -> Color {
        fraction >= 0.85 ? error : fraction >= 0.6 ? warning : primary
    }

    static func temperature(_ celsius: Double) -> Color {
        celsius >= 90 ? error : celsius >= 75 ? warning : success
    }

    static func battery(_ fraction: Double) -> Color {
        fraction <= 0.2 ? error : success
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

func percent(_ value: Double?) -> String {
    value.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
}

struct Gauge: View {
    let title: String
    let value: Double?
    var text: String?
    var color: Color?
    var size: CGFloat = 56

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(Palette.track, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(1, max(0, value ?? 0)))
                    .stroke(color ?? Palette.load(value ?? 0), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(text ?? percent(value))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                    .foregroundStyle(Palette.textPrimary)
            }
            .frame(width: size, height: size)
            Text(title)
                .font(.system(size: 12))
                .lineLimit(1)
                .foregroundStyle(Palette.textSecondary)
        }
    }
}

struct BarRow: View {
    let title: String
    let value: Double?
    let detail: String
    var color: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12)).lineLimit(1).foregroundStyle(Palette.textSecondary)
                Spacer(minLength: 4)
                Text(detail).font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1).foregroundStyle(Palette.textPrimary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.track)
                    Capsule().fill(color ?? Palette.load(value ?? 0)).frame(width: proxy.size.width * min(1, max(0, value ?? 0)))
                }
            }
            .frame(height: 6)
        }
    }
}

struct WidgetHeader: View {
    let symbol: String
    let title: String
    let date: Date

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.primary)
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).foregroundStyle(Palette.textPrimary)
            Spacer(minLength: 4)
            Text(date, style: .time).font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
        }
    }
}

extension View {
    func widgetBackground() -> some View {
        containerBackground(Palette.background, for: .widget)
    }
}
