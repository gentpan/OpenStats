import AppKit
import Localization
import Metrics
import SwiftUI

/// 菜单栏上要画的读数，与数据来源解耦，设置页预览可以用示例数据绘制
struct MenuBarReading {
    var cpu: Double?
    var cpuHistory: [Double] = []
    var gpu: Double?
    var gpuHistory: [Double] = []
    var memory: Double?
    var memoryHistory: [Double] = []
    /// 启动磁盘已用占比；用量几乎不变，柱状 / 折线风格画成一条平线
    var disk: Double?
    var diskHistory: [Double] = []
    var upload: Double?
    var download: Double?
    var temperature: Double?
    var fanRPM: Double?
    var battery: Double?
    var batteryHistory: [Double] = []
    var batteryCharging = false
    /// 附在电池项旁的蓝牙设备：电量低的那一个，或没有电池的 Mac 上电量最低的那一个
    var bluetoothDevice: (symbol: String, percent: Int)?
    var keepAwake = false
    /// “传感器温度”项：每个选定传感器的标签与读数，按设置里的顺序
    var sensorReadings: [(label: String, value: Double?)] = []
    /// 当前出口：Wi-Fi 项与网速的“接口图标”样式用
    var link: NetworkLinkStatus?
    var wifiShowsSignal = true

    /// 蓝牙设备电量低于这个百分比才在菜单栏提示
    static let lowBluetoothPercent = 20

    @MainActor
    init(model: AppModel) {
        let store = model.store
        cpu = store.cpu?.total
        cpuHistory = store.cpuTotal.elements
        gpu = store.gpu?.utilization
        gpuHistory = store.gpuHistory.elements
        memory = store.memory?.usedFraction
        memoryHistory = store.memoryHistory.elements
        disk = store.disk?.usedFraction
        diskHistory = disk.map { Array(repeating: $0, count: 30) } ?? []
        upload = store.network?.uploadBytesPerSecond
        download = store.network?.downloadBytesPerSecond
        let cpuTemperature = store.sensors?.temperature(.cpu)
        temperature = model.settings.menuBarTemperatureAverage ? cpuTemperature?.average : cpuTemperature?.maximum
        fanRPM = store.fastestFan?.current
        battery = store.battery?.level
        batteryHistory = battery.map { Array(repeating: $0, count: 30) } ?? []
        batteryCharging = store.battery?.isCharging ?? false
        if let lowest = model.bluetooth.lowest,
           battery == nil || (model.settings.bluetoothLowBatteryInMenuBar && lowest.percent <= Self.lowBluetoothPercent) {
            bluetoothDevice = (lowest.device.kind.symbol, lowest.percent)
        }
        keepAwake = model.keepAwake.isActive
        let average = model.settings.menuBarTemperatureAverage
        sensorReadings = model.settings.menuBarSensors.map { source in
            (source.menuBarLabel, source.value(sensors: store.sensors, ssd: store.diskHealth?.temperature, average: average))
        }
        link = model.networkLink.status
        wifiShowsSignal = model.settings.wifiShowsSignal
    }

    init() {}

    /// 设置页预览用的示例读数：历史给 30 个点，柱状风格取最后 10 个，折线风格用全部
    static let sample: MenuBarReading = {
        var reading = MenuBarReading()
        reading.cpu = 0.34
        reading.cpuHistory = [0.12, 0.15, 0.11, 0.20, 0.33, 0.27, 0.19, 0.24, 0.45, 0.38,
                              0.30, 0.26, 0.22, 0.35, 0.58, 0.49, 0.41, 0.37, 0.30, 0.25,
                              0.18, 0.22, 0.41, 0.36, 0.28, 0.52, 0.47, 0.31, 0.29, 0.34]
        reading.gpu = 0.22
        reading.gpuHistory = [0.02, 0.04, 0.03, 0.08, 0.15, 0.12, 0.09, 0.11, 0.24, 0.20,
                              0.14, 0.10, 0.08, 0.17, 0.35, 0.28, 0.22, 0.19, 0.14, 0.10,
                              0.05, 0.12, 0.30, 0.18, 0.10, 0.26, 0.40, 0.21, 0.15, 0.22]
        reading.memory = 0.68
        reading.memoryHistory = Array(repeating: 0.68, count: 30)
        reading.disk = 0.58
        reading.diskHistory = Array(repeating: 0.58, count: 30)
        reading.upload = 12 * 1024
        reading.download = 1.4 * 1024 * 1024
        reading.temperature = 52
        reading.fanRPM = 1840
        reading.battery = 0.82
        reading.batteryHistory = Array(repeating: 0.82, count: 30)
        reading.sensorReadings = [("GPU", 47), ("SSD", 39)]
        reading.link = NetworkLinkStatus(egress: .wifi, physical: .wifi, ssid: "Home", signalBars: 3)
        return reading
    }()

    func percent(_ item: MenuBarItem) -> (value: Double?, history: [Double]) {
        switch item {
        case .cpu: (cpu, cpuHistory)
        case .gpu: (gpu, gpuHistory)
        case .memory: (memory, memoryHistory)
        case .disk: (disk, diskHistory)
        case .battery: (battery, batteryHistory)
        default: (nil, [])
        }
    }

    /// 鼠标悬停时的完整读数
    func tooltip(items: [MenuBarItem], fahrenheit: Bool) -> String {
        items.compactMap { item -> String? in
            switch item {
            case .cpu: cpu.map { "CPU \(Format.percent($0))" }
            case .gpu: gpu.map { "GPU \(Format.percent($0))" }
            case .memory: memory.map { tr("内存 \(Format.percent($0))") }
            case .disk: disk.map { tr("磁盘已用 \(Format.percent($0))") }
            case .network:
                upload.flatMap { up in download.map { tr("上传 \(Format.menuBarRate(up)) · 下载 \(Format.menuBarRate($0))") } }
            case .temperature: temperature.map { tr("CPU 温度 \(Format.temperature($0, fahrenheit: fahrenheit))") }
            case .fan: fanRPM.map { tr("风扇 \(Format.rpm($0))") }
            case .battery:
                battery.map { tr("电池 \(Format.percent($0))") + (batteryCharging ? tr("，充电中") : "") }
                    ?? bluetoothDevice.map { tr("蓝牙设备电量 \($0.percent)%") }
            case .sensors:
                sensorReadings.isEmpty ? nil : sensorReadings.map { entry in
                    "\(entry.label) \(entry.value.map { Format.temperature($0, fahrenheit: fahrenheit) } ?? "—")"
                }.joined(separator: "\n")
            case .wifi:
                link.map { link in
                    switch link.physical {
                    case .wifi: link.ssid.map { "Wi-Fi \($0)" } ?? "Wi-Fi"
                    case .ethernet: tr("有线网络")
                    case .tunnel, .offline: tr("未联网")
                    }
                }
            }
        }
        .joined(separator: "\n")
    }
}

/// 菜单栏图标自绘：每次刷新只生成一张小图，避免在菜单栏里重建 SwiftUI 视图
@MainActor
enum MenuBarRenderer {
    /// 菜单栏只有 22pt 高，字号刻意小于面板的字号体系，与 Stats 等菜单栏工具同一量级。
    /// 每种风格内部只用这一套排版：两行布局是 7pt 标签 + 10pt 数值，单行布局 11pt，网速两行 9pt。
    private enum Metrics {
        @MainActor static let labelFont = NSFont.systemFont(ofSize: 7, weight: .medium)
        @MainActor static let stackedValueFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        @MainActor static let inlineLabelFont = NSFont.systemFont(ofSize: 10, weight: .regular)
        @MainActor static let inlineValueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        @MainActor static let networkFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .regular)
        static let barHeight: CGFloat = 22
        static let upperBaseline: CGFloat = 13
        static let lowerBaseline: CGFloat = 3
        static let symbolSize: CGFloat = 11
        /// OpenStats 标志的外框与线宽
        static let logoSize = NSSize(width: 22, height: 14)
        static let logoLine: CGFloat = 1.75
        /// 合并显示时各项之间的默认间距，可在设置里调整
        static let itemGap = DS.Space.s2
        static let innerGap = DS.Space.s1
        static let historyCount = 10
        static let historyBarWidth: CGFloat = 2
        static let historyBarGap: CGFloat = 1
        static let lineCount = 30
        static let lineWidth: CGFloat = 30
        static let chartHeight: CGFloat = 13
        static let gaugeDiameter: CGFloat = 13
        static let ringWidth: CGFloat = 2
        static let meterSize = NSSize(width: 5, height: 13)
        static let dotSize: CGFloat = 5
        static let trackAlpha: CGFloat = 0.25
        static let warningLevel = 0.6
        static let highLevel = 0.85
        /// 电量低于这个比例按警示着色
        static let lowBatteryLevel = 0.2
    }

    private struct Segment {
        let width: CGFloat
        /// 是否含有彩色元素（需要非模板图）
        var colored = false
        let draw: (NSRect) -> Void
    }

    static func image(for model: AppModel) -> NSImage {
        let settings = model.settings
        return image(reading: MenuBarReading(model: model),
                     items: settings.drawnMenuBarItems,
                     style: { settings.style(for: $0) },
                     networkStyle: settings.networkStyle,
                     colorizeHighLoad: settings.colorizeHighLoad,
                     fahrenheit: settings.useFahrenheit,
                     itemGap: CGFloat(settings.menuBarItemSpacing),
                     mergeThermal: settings.mergesThermalItems)
    }

    static func image(reading: MenuBarReading,
                      items: [MenuBarItem],
                      style: (MenuBarItem) -> MenuBarStyle,
                      networkStyle: NetworkMenuStyle,
                      colorizeHighLoad: Bool,
                      fahrenheit: Bool,
                      itemGap: CGFloat = Metrics.itemGap,
                      mergeThermal: Bool = false) -> NSImage {
        var segments: [Segment] = []
        if reading.keepAwake { segments.append(symbolSegment("cup.and.saucer.fill")) }
        // 温度与风扇合并：两项都在时，在靠前那一项的位置画成一个双行项目，靠后那一项不再单独画
        let mergesThermal = mergeThermal && items.contains(.temperature) && items.contains(.fan)
        var thermalDrawn = false
        for item in items {
            if mergesThermal, item == .temperature || item == .fan {
                if !thermalDrawn {
                    segments.append(thermalSegment(reading: reading, centered: style(.temperature) == .stackedCenter,
                                                   fahrenheit: fahrenheit))
                    thermalDrawn = true
                }
                continue
            }
            segments.append(segment(for: item, reading: reading, style: style(item), networkStyle: networkStyle,
                                    colorizeHighLoad: colorizeHighLoad, fahrenheit: fahrenheit))
        }
        // 仅图标或没有开启任何项目：画 OpenStats 标志；防休眠时杯子标记仍在左边
        if items.isEmpty { segments.append(logoSegment()) }

        let width = segments.reduce(0) { $0 + $1.width } + CGFloat(segments.count - 1) * itemGap
        let image = NSImage(size: NSSize(width: ceil(width), height: Metrics.barHeight), flipped: false) { rect in
            var x: CGFloat = 0
            for segment in segments {
                segment.draw(NSRect(x: x, y: rect.minY, width: segment.width, height: rect.height))
                x += segment.width + itemGap
            }
            return true
        }
        // 模板图自动适配浅色 / 深色菜单栏；含彩色元素时保留真实颜色，文字仍用动态的 labelColor
        image.isTemplate = !segments.contains(where: \.colored)
        return image
    }

    /// 把图按 2 倍像素画成位图，用来判断两次画出来是否一样。固定用浅色外观画：
    /// 模板图与动态颜色会随菜单栏外观自动变化，比较时不必关心外观
    static func fingerprint(of image: NSImage) -> Data? {
        let scale: CGFloat = 2
        let width = Int(ceil(image.size.width * scale)), height = Int(ceil(image.size.height * scale))
        guard width > 0, height > 0,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        bitmap.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let draw = { image.draw(in: NSRect(origin: .zero, size: image.size)) }
        if let appearance = NSAppearance(named: .aqua) { appearance.performAsCurrentDrawingAppearance(draw) } else { draw() }
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        guard let bytes = bitmap.bitmapData else { return nil }
        var data = Data(bytes: bytes, count: bitmap.bytesPerRow * height)
        // 尺寸与是否模板图也算在内：同样的像素换了尺寸或着色方式，也要重新赋图
        withUnsafeBytes(of: (width, height, image.isTemplate)) { data.append(contentsOf: $0) }
        return data
    }

    /// 设置页预览：按指定外观绘制到不透明底色上
    static func preview(_ image: NSImage, dark: Bool) -> NSImage {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        return NSImage(size: image.size, flipped: false) { rect in
            let draw = {
                image.draw(in: rect)
                if image.isTemplate {
                    (dark ? NSColor.white : NSColor.black).set()
                    rect.fill(using: .sourceAtop)
                }
            }
            if let appearance { appearance.performAsCurrentDrawingAppearance(draw) } else { draw() }
            return true
        }
    }

    // MARK: 各指标

    private static func segment(for item: MenuBarItem, reading: MenuBarReading, style: MenuBarStyle,
                                networkStyle: NetworkMenuStyle, colorizeHighLoad: Bool, fahrenheit: Bool) -> Segment {
        switch item {
        case .cpu, .gpu, .memory, .disk:
            let (value, history) = reading.percent(item)
            return percentSegment(item: item, value: value, history: history, style: style, colorizeHighLoad: colorizeHighLoad)
        case .network:
            return networkSegment(upload: reading.upload, download: reading.download, style: networkStyle, link: reading.link)
        case .temperature:
            return textSegment(item: item, value: temperatureText(reading, fahrenheit: fahrenheit), sample: "100°", style: style)
        case .fan:
            return textSegment(item: item, value: fanText(reading), sample: "8888", style: style)
        case .battery:
            return batterySegment(reading: reading, style: style, colorizeHighLoad: colorizeHighLoad)
        case .sensors:
            return sensorsSegment(reading: reading, style: style, fahrenheit: fahrenheit)
        case .wifi:
            return wifiSegment(reading: reading, style: style)
        }
    }

    private static func temperatureText(_ reading: MenuBarReading, fahrenheit: Bool) -> String {
        temperatureText(reading.temperature, fahrenheit: fahrenheit)
    }

    private static func temperatureText(_ value: Double?, fahrenheit: Bool) -> String {
        value.map { celsius -> String in
            let degrees = fahrenheit ? celsius * 9 / 5 + 32 : celsius
            return "\(Int(degrees.rounded()))°"
        } ?? "—"
    }

    private static func fanText(_ reading: MenuBarReading) -> String {
        reading.fanRPM.map { "\(Int($0))" } ?? "—"
    }

    /// 温度与风扇合成的双行项目：上面温度、下面转速，字号与网速的两行一致，不带标签以省宽度。
    /// 宽度按两行里最宽的样本算，数值变化不会挤动旁边的项目
    private static func thermalSegment(reading: MenuBarReading, centered: Bool, fahrenheit: Bool) -> Segment {
        let attributes: [NSAttributedString.Key: Any] = [.font: Metrics.networkFont, .foregroundColor: NSColor.labelColor]
        let temperature = temperatureText(reading, fahrenheit: fahrenheit), fan = fanText(reading)
        let width = ceil([temperature, fan, "100°", "8888"].map { textWidth($0, attributes) }.max() ?? 0)
        return Segment(width: width) { rect in
            let base = baselineOrigin(in: rect)
            for (text, baseline) in [(temperature, base + Metrics.upperBaseline - 1), (fan, base + Metrics.lowerBaseline)] {
                if centered {
                    drawText(text, attributes, centerX: rect.midX, baseline: baseline)
                } else {
                    drawText(text, attributes, rightEdge: rect.maxX, baseline: baseline)
                }
            }
        }
    }

    /// 传感器温度：每个选定的传感器一组标签 + 数值，并排画在同一项里；图标风格在最前面放一个温度计。
    /// 一个都没选时画一个占位，这一项不会从菜单栏消失
    private static func sensorsSegment(reading: MenuBarReading, style: MenuBarStyle, fahrenheit: Bool) -> Segment {
        let entries = reading.sensorReadings.isEmpty ? [(label: MenuBarItem.sensors.menuBarLabel, value: Double?.none)]
            : reading.sensorReadings
        let parts = entries.map { entry -> Segment in
            let text = temperatureText(entry.value, fahrenheit: fahrenheit)
            return switch style {
            case .inline, .icon: inlineText(label: entry.label, value: text, sample: "100°", alert: false)
            default: stackedText(label: entry.label, value: text, sample: "100°", alert: false, centered: style == .stackedCenter)
            }
        }
        let values = combine(parts, gap: Metrics.innerGap * 2)
        return style == .icon ? combine([symbolSegment("thermometer.medium"), values]) : values
    }

    /// Wi-Fi：网络名（读不到时写 Wi-Fi），开了信号强度时前面加一个按格数填充的 Wi-Fi 图标；
    /// 不在 Wi-Fi 上时写“有线”或“离线”。图标风格总是带图标
    private static func wifiSegment(reading: MenuBarReading, style: MenuBarStyle) -> Segment {
        let link = reading.link
        let text: String
        let symbol: String
        var variable: Double?
        switch link?.physical {
        case .wifi?:
            text = link?.ssid.map { NetworkLinkStatus.truncated($0) } ?? "Wi-Fi"
            symbol = "wifi"
            if reading.wifiShowsSignal, let bars = link?.signalBars { variable = Double(max(0, bars - 1)) / 3 }
        case .ethernet?:
            text = tr("有线")
            symbol = NetworkLinkKind.ethernet.symbol
        case .tunnel?, .offline?:
            text = tr("离线")
            symbol = "wifi.slash"
        case nil:
            text = "—"
            symbol = "wifi"
        }
        let showsSymbol = style == .icon || (reading.wifiShowsSignal && link?.physical == .wifi)
        let label = MenuBarItem.wifi.menuBarLabel
        let body: Segment = switch style {
        case .icon: inlineValue(text, sample: "", alert: false)
        case .inline: inlineText(label: label, value: text, sample: "", alert: false)
        default: stackedText(label: label, value: text, sample: "", alert: false, centered: style == .stackedCenter)
        }
        guard showsSymbol else { return body }
        return combine([symbolSegment(symbol, variableValue: variable), body])
    }

    /// 电池：按电量画图形，电量低时着色为警示；充电中在前面加一道闪电。
    /// 没有电池的 Mac 显示电量最低的蓝牙设备；开了提示且某个设备电量低时，附在电池后面
    private static func batterySegment(reading: MenuBarReading, style: MenuBarStyle, colorizeHighLoad: Bool) -> Segment {
        let bluetooth = reading.bluetoothDevice.map { device in
            combine([symbolSegment(device.symbol),
                     inlineValue("\(device.percent)%", sample: "100%",
                                 alert: colorizeHighLoad && device.percent <= MenuBarReading.lowBluetoothPercent)])
        }
        guard let level = reading.battery else {
            return bluetooth ?? textSegment(item: .battery, value: "—", sample: "100%", style: style)
        }
        let fraction = min(1, max(0, level))
        let text = Format.percent(fraction)
        let alert = colorizeHighLoad && fraction <= Metrics.lowBatteryLevel
        let label = MenuBarItem.battery.menuBarLabel
        let stacked = stackedText(label: label, value: text, sample: "100%", alert: alert,
                                  centered: style == .stackedCenter)
        var segment: Segment
        switch style {
        case .stacked, .stackedCenter: segment = stacked
        case .inline: segment = inlineText(label: label, value: text, sample: "100%", alert: alert)
        case .icon:
            let symbol = reading.batteryCharging ? "battery.100.bolt" : batterySymbol(fraction)
            segment = combine([symbolSegment(symbol), inlineValue(text, sample: "100%", alert: alert)])
        case .ring: segment = combine([ring(fraction: fraction, alert: alert), stacked])
        case .pie: segment = combine([pie(fraction: fraction, alert: alert), stacked])
        case .history: segment = combine([historyBars(reading.batteryHistory, alert: alert), stacked])
        case .line: segment = combine([historyLine(reading.batteryHistory, alert: alert), stacked])
        case .meter: segment = combine([meter(fraction: fraction, alert: alert), stacked])
        // 圆点的颜色档按“越满越危险”定义，电量正好相反
        case .dot: segment = combine([levelDot(fraction: 1 - fraction), stacked])
        }
        if reading.batteryCharging && style != .icon {
            segment = combine([symbolSegment("bolt.fill"), segment])
        }
        if let bluetooth {
            segment = combine([segment, bluetooth], gap: DS.Space.s2)
        }
        return segment
    }

    private static func batterySymbol(_ fraction: Double) -> String {
        switch fraction {
        case ..<0.125: "battery.0"
        case ..<0.375: "battery.25"
        case ..<0.625: "battery.50"
        case ..<0.875: "battery.75"
        default: "battery.100"
        }
    }

    private static func percentSegment(item: MenuBarItem, value: Double?, history: [Double],
                                       style: MenuBarStyle, colorizeHighLoad: Bool) -> Segment {
        let fraction = min(1, max(0, value ?? 0))
        let text = value.map { Format.percent($0) } ?? "—"
        let alert = colorizeHighLoad && fraction >= Metrics.highLevel
        let stacked = stackedText(label: item.menuBarLabel, value: text, sample: "100%", alert: alert,
                                  centered: style == .stackedCenter)

        switch style {
        case .stacked, .stackedCenter:
            return stacked
        case .inline:
            return inlineText(label: item.menuBarLabel, value: text, sample: "100%", alert: alert)
        case .icon:
            return combine([symbolSegment(item.symbol), inlineValue(text, sample: "100%", alert: alert)])
        case .ring:
            return combine([ring(fraction: fraction, alert: alert), stacked])
        case .pie:
            return combine([pie(fraction: fraction, alert: alert), stacked])
        case .history:
            return combine([historyBars(history, alert: alert), stacked])
        case .line:
            return combine([historyLine(history, alert: alert), stacked])
        case .meter:
            return combine([meter(fraction: fraction, alert: alert), stacked])
        case .dot:
            return combine([levelDot(fraction: fraction), stacked])
        }
    }

    /// 温度、风扇没有百分比图形：两行风格用标签 + 数值，单行风格与图标风格保持单行
    private static func textSegment(item: MenuBarItem, value: String, sample: String, style: MenuBarStyle) -> Segment {
        switch style {
        case .inline: inlineText(label: item.menuBarLabel, value: value, sample: sample, alert: false)
        case .icon: combine([symbolSegment(item.symbol), inlineValue(value, sample: sample, alert: false)])
        default: stackedText(label: item.menuBarLabel, value: value, sample: sample, alert: false,
                             centered: style == .stackedCenter)
        }
    }

    // MARK: 文字

    private static func foreground(_ alert: Bool) -> NSColor {
        alert ? .systemRed : .labelColor
    }

    /// 标签与普通读数同用动态 labelColor；彩色合并图不用模板着色，
    /// secondaryLabelColor 在菜单栏的 vibrancy 外观下会成为低对比度灰色。
    /// 两行文字：宽度按标签、数值与样本里最宽的算，所以数值变长也不会挤动旁边的项目。
    /// `centered` 时两行各自居中，标签比数值宽时（风扇、温度）数值不会贴在右边
    private static func stackedText(label: String, value: String, sample: String, alert: Bool,
                                    centered: Bool = false) -> Segment {
        let labelAttributes: [NSAttributedString.Key: Any] = [.font: Metrics.labelFont, .foregroundColor: NSColor.labelColor]
        let valueAttributes: [NSAttributedString.Key: Any] = [.font: Metrics.stackedValueFont, .foregroundColor: foreground(alert)]
        let width = ceil(max(textWidth(label, labelAttributes), textWidth(value, valueAttributes), textWidth(sample, valueAttributes)))
        return Segment(width: width) { rect in
            let base = baselineOrigin(in: rect)
            let rows = [(label, labelAttributes, base + Metrics.upperBaseline),
                        (value, valueAttributes, base + Metrics.lowerBaseline)]
            for (text, attributes, baseline) in rows {
                if centered {
                    drawText(text, attributes, centerX: rect.midX, baseline: baseline)
                } else {
                    drawText(text, attributes, rightEdge: rect.maxX, baseline: baseline)
                }
            }
        }
    }

    private static func inlineText(label: String, value: String, sample: String, alert: Bool) -> Segment {
        let labelAttributes: [NSAttributedString.Key: Any] = [.font: Metrics.inlineLabelFont, .foregroundColor: NSColor.labelColor]
        let labelWidth = ceil(textWidth(label, labelAttributes))
        let valueSegment = inlineValue(value, sample: sample, alert: alert)
        return Segment(width: labelWidth + Metrics.innerGap + valueSegment.width) { rect in
            drawText(label, labelAttributes, rightEdge: rect.minX + labelWidth,
                     baseline: rect.midY - Metrics.inlineLabelFont.capHeight / 2)
            valueSegment.draw(NSRect(x: rect.maxX - valueSegment.width, y: rect.minY, width: valueSegment.width, height: rect.height))
        }
    }

    private static func inlineValue(_ value: String, sample: String, alert: Bool) -> Segment {
        let attributes: [NSAttributedString.Key: Any] = [.font: Metrics.inlineValueFont, .foregroundColor: foreground(alert)]
        let width = ceil(max(textWidth(value, attributes), textWidth(sample, attributes)))
        return Segment(width: width) { rect in
            drawText(value, attributes, rightEdge: rect.maxX, baseline: rect.midY - Metrics.inlineValueFont.capHeight / 2)
        }
    }

    private static func textWidth(_ text: String, _ attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        (text as NSString).size(withAttributes: attributes).width
    }

    private static func drawText(_ text: String, _ attributes: [NSAttributedString.Key: Any], rightEdge: CGFloat, baseline: CGFloat) {
        let string = NSAttributedString(string: text, attributes: attributes)
        let width = string.size().width
        string.draw(with: NSRect(x: rightEdge - width, y: baseline, width: width, height: 0))
    }

    /// 居中绘制：起点取整像素，文字才不会发虚
    private static func drawText(_ text: String, _ attributes: [NSAttributedString.Key: Any], centerX: CGFloat, baseline: CGFloat) {
        let string = NSAttributedString(string: text, attributes: attributes)
        let width = string.size().width
        string.draw(with: NSRect(x: (centerX - width / 2).rounded(), y: baseline, width: width, height: 0))
    }

    /// 刘海屏的菜单栏更高，两行内容整体在按钮内垂直居中
    private static func baselineOrigin(in rect: NSRect) -> CGFloat {
        rect.midY - Metrics.barHeight / 2
    }

    // MARK: 图形

    private static func ring(fraction: Double, alert: Bool) -> Segment {
        Segment(width: Metrics.gaugeDiameter) { rect in
            let inset = Metrics.ringWidth / 2
            let circle = NSRect(x: rect.minX + inset, y: rect.midY - Metrics.gaugeDiameter / 2 + inset,
                                width: Metrics.gaugeDiameter - Metrics.ringWidth, height: Metrics.gaugeDiameter - Metrics.ringWidth)
            let track = NSBezierPath(ovalIn: circle)
            track.lineWidth = Metrics.ringWidth
            NSColor.labelColor.withAlphaComponent(Metrics.trackAlpha).setStroke()
            track.stroke()
            guard fraction > 0 else { return }
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: circle.midX, y: circle.midY), radius: circle.width / 2,
                          startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
            arc.lineWidth = Metrics.ringWidth
            arc.lineCapStyle = .round
            foreground(alert).setStroke()
            arc.stroke()
        }
    }

    private static func pie(fraction: Double, alert: Bool) -> Segment {
        Segment(width: Metrics.gaugeDiameter) { rect in
            let circle = NSRect(x: rect.minX, y: rect.midY - Metrics.gaugeDiameter / 2,
                                width: Metrics.gaugeDiameter, height: Metrics.gaugeDiameter)
            NSColor.labelColor.withAlphaComponent(Metrics.trackAlpha).setFill()
            NSBezierPath(ovalIn: circle).fill()
            guard fraction > 0 else { return }
            let center = NSPoint(x: circle.midX, y: circle.midY)
            let wedge = NSBezierPath()
            wedge.move(to: center)
            wedge.appendArc(withCenter: center, radius: circle.width / 2,
                            startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
            wedge.close()
            foreground(alert).setFill()
            wedge.fill()
        }
    }

    /// 最近 10 次采样的负载，每根柱子一次采样
    private static func historyBars(_ history: [Double], alert: Bool) -> Segment {
        let recent = Array(history.suffix(Metrics.historyCount))
        let padded = Array(repeating: 0, count: Metrics.historyCount - recent.count) + recent
        let width = CGFloat(Metrics.historyCount) * Metrics.historyBarWidth + CGFloat(Metrics.historyCount - 1) * Metrics.historyBarGap
        return Segment(width: width) { rect in
            let bottom = rect.midY - Metrics.chartHeight / 2
            // 不画满高的底槽，只留一条淡基线，柱子的起伏才看得清
            NSColor.labelColor.withAlphaComponent(Metrics.trackAlpha).setFill()
            NSRect(x: rect.minX, y: bottom, width: width, height: 1).fill()
            for (index, value) in padded.enumerated() where value > 0 {
                let x = rect.minX + CGFloat(index) * (Metrics.historyBarWidth + Metrics.historyBarGap)
                foreground(alert && value >= Metrics.highLevel).setFill()
                NSRect(x: x, y: bottom, width: Metrics.historyBarWidth,
                       height: max(1, Metrics.chartHeight * min(1, value))).fill()
            }
        }
    }

    /// 最近 30 次采样的折线，最新的点在右边，线下填淡色；数据不足时从右往左只画已有的部分
    private static func historyLine(_ history: [Double], alert: Bool) -> Segment {
        let recent = Array(history.suffix(Metrics.lineCount))
        return Segment(width: Metrics.lineWidth) { rect in
            let bottom = rect.midY - Metrics.chartHeight / 2
            NSColor.labelColor.withAlphaComponent(Metrics.trackAlpha).setFill()
            NSRect(x: rect.minX, y: bottom, width: Metrics.lineWidth, height: 1).fill()
            guard recent.count > 1 else { return }

            let step = Metrics.lineWidth / CGFloat(Metrics.lineCount - 1)
            let startX = rect.maxX - CGFloat(recent.count - 1) * step
            let line = NSBezierPath()
            for (index, value) in recent.enumerated() {
                let point = NSPoint(x: startX + CGFloat(index) * step,
                                    y: bottom + 1 + (Metrics.chartHeight - 2) * CGFloat(min(1, max(0, value))))
                index == 0 ? line.move(to: point) : line.line(to: point)
            }
            let area = line.copy() as! NSBezierPath
            area.line(to: NSPoint(x: rect.maxX, y: bottom))
            area.line(to: NSPoint(x: startX, y: bottom))
            area.close()
            foreground(alert).withAlphaComponent(Metrics.trackAlpha).setFill()
            area.fill()

            line.lineWidth = 1
            line.lineJoinStyle = .round
            foreground(alert).setStroke()
            line.stroke()
        }
    }

    /// 超椭圆圆角的矩形（连续曲率），与界面里的 SwiftUI 圆角一致
    private static func continuousRect(_ rect: NSRect, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(cgPath: Path(roundedRect: rect, cornerRadius: radius, style: .continuous).cgPath)
    }

    /// 竖向电量条
    private static func meter(fraction: Double, alert: Bool) -> Segment {
        Segment(width: Metrics.meterSize.width) { rect in
            let frame = NSRect(x: rect.minX, y: rect.midY - Metrics.meterSize.height / 2,
                               width: Metrics.meterSize.width, height: Metrics.meterSize.height)
            let radius = Metrics.meterSize.width / 3
            NSColor.labelColor.withAlphaComponent(Metrics.trackAlpha).setFill()
            continuousRect(frame, radius: radius).fill()
            guard fraction > 0 else { return }
            let filled = NSRect(x: frame.minX, y: frame.minY, width: frame.width,
                                height: max(radius * 2, frame.height * fraction))
            foreground(alert).setFill()
            continuousRect(filled, radius: radius).fill()
        }
    }

    /// 按负载着色的状态点：绿色正常、橙色偏高、红色很高
    private static func levelDot(fraction: Double) -> Segment {
        var segment = Segment(width: Metrics.dotSize) { rect in
            let color: NSColor = fraction >= Metrics.highLevel ? .systemRed
                : fraction >= Metrics.warningLevel ? .systemOrange : .systemGreen
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.minX, y: rect.midY - Metrics.dotSize / 2,
                                        width: Metrics.dotSize, height: Metrics.dotSize)).fill()
        }
        segment.colored = true
        return segment
    }

    /// OpenStats 标志：与 App 图标同一条脉搏折线，单色绘制，随菜单栏浅色 / 深色变化
    private static func logoSegment() -> Segment {
        let size = Metrics.logoSize
        return Segment(width: size.width) { rect in
            let box = NSRect(x: rect.minX, y: rect.midY - size.height / 2, width: size.width, height: size.height)
                .insetBy(dx: Metrics.logoLine / 2, dy: Metrics.logoLine / 2)
            let path = NSBezierPath()
            for (index, vertex) in DS.Brand.pulse.enumerated() {
                let point = NSPoint(x: box.minX + vertex.x * box.width, y: box.maxY - vertex.y * box.height)
                if index == 0 { path.move(to: point) } else { path.line(to: point) }
            }
            path.lineWidth = Metrics.logoLine
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.labelColor.setStroke()
            path.stroke()
        }
    }

    /// `variableValue` 给支持可变值的符号（Wi-Fi 信号格数）用
    private static func symbolSegment(_ name: String, variableValue: Double? = nil) -> Segment {
        let configuration = NSImage.SymbolConfiguration(pointSize: Metrics.symbolSize, weight: .medium)
            .applying(.init(paletteColors: [.labelColor]))
        let base = variableValue.map { NSImage(systemSymbolName: name, variableValue: $0, accessibilityDescription: nil) }
            ?? NSImage(systemSymbolName: name, accessibilityDescription: nil)
        let symbol = base?.withSymbolConfiguration(configuration)
        let size = symbol?.size ?? NSSize(width: Metrics.symbolSize, height: Metrics.symbolSize)
        return Segment(width: ceil(size.width)) { rect in
            symbol?.draw(in: NSRect(x: rect.minX, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }
    }

    // MARK: 网速

    private static func networkSegment(upload: Double?, download: Double?, style: NetworkMenuStyle,
                                       link: NetworkLinkStatus? = nil) -> Segment {
        let up = upload.map { Format.menuBarRate($0) } ?? "— KB/s"
        let down = download.map { Format.menuBarRate($0) } ?? "— KB/s"

        switch style {
        case .dots, .arrows, .plain:
            let attributes: [NSAttributedString.Key: Any] = [.font: Metrics.networkFont, .foregroundColor: NSColor.labelColor]
            let textWidth = ceil([up, down, "999 KB/s"].map { self.textWidth($0, attributes) }.max() ?? 0)
            let markerWidth: CGFloat = switch style {
            case .dots: Metrics.dotSize + Metrics.innerGap
            case .arrows: ceil(self.textWidth("↑", attributes)) + Metrics.innerGap
            default: 0
            }
            var segment = Segment(width: markerWidth + textWidth) { rect in
                let base = baselineOrigin(in: rect)
                let rows: [(String, String, NSColor, CGFloat)] = [
                    (up, "↑", DS.NetworkPalette.upload, base + Metrics.upperBaseline - 1),
                    (down, "↓", DS.NetworkPalette.download, base + Metrics.lowerBaseline),
                ]
                for (text, arrow, color, baseline) in rows {
                    if style == .dots {
                        color.setFill()
                        let center = baseline + Metrics.networkFont.capHeight / 2
                        NSBezierPath(ovalIn: NSRect(x: rect.minX, y: center - Metrics.dotSize / 2,
                                                    width: Metrics.dotSize, height: Metrics.dotSize)).fill()
                    } else if style == .arrows {
                        drawText(arrow, [.font: Metrics.networkFont, .foregroundColor: NSColor.labelColor],
                                 rightEdge: rect.minX + markerWidth - Metrics.innerGap, baseline: baseline)
                    }
                    drawText(text, attributes, rightEdge: rect.maxX, baseline: baseline)
                }
            }
            segment.colored = style == .dots
            return segment
        case .inline:
            let upSegment = inlineText(label: "↑", value: up, sample: "999 KB/s", alert: false)
            let downSegment = inlineText(label: "↓", value: down, sample: "999 KB/s", alert: false)
            return combine([upSegment, downSegment], gap: Metrics.innerGap * 2)
        case .interfaceIcon:
            // 当前出口的图标 + 双行箭头网速；还没读到出口时用通用的网络图标
            let rates = networkSegment(upload: upload, download: download, style: .arrows)
            return combine([symbolSegment(link?.egress.symbol ?? "network"), rates])
        }
    }

    private static func combine(_ parts: [Segment], gap: CGFloat = Metrics.innerGap) -> Segment {
        let width = parts.reduce(0) { $0 + $1.width } + CGFloat(max(0, parts.count - 1)) * gap
        var segment = Segment(width: width) { rect in
            var x = rect.minX
            for part in parts {
                part.draw(NSRect(x: x, y: rect.minY, width: part.width, height: rect.height))
                x += part.width + gap
            }
        }
        segment.colored = parts.contains(where: \.colored)
        return segment
    }
}
