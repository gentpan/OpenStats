import Localization
import Metrics
import SMC
import SwiftUI

/// 温度与风扇页：曲线模式下的曲线编辑卡片
struct FanCurveCard: View {
    @Environment(AppModel.self) private var model
    @State private var selected = 0

    var body: some View {
        let controller = model.fans
        @Bindable var settings = controller.curve
        let curve = settings.curve
        let fahrenheit = model.settings.useFahrenheit
        let index = min(selected, curve.points.count - 1)

        Card {
            CardHeader(icon: "chart.xyaxis.line", title: tr("风扇曲线")) {
                if let temperature = controller.curveTemperature, let level = controller.curveLevel {
                    Text(verbatim: "\(Format.temperature(temperature, fahrenheit: fahrenheit)) → \(Format.percent(level))")
                        .dsFont(.xs, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textPrimary)
                }
            }

            SegmentedControl(selection: $settings.preset, options: FanCurvePreset.allCases.map { ($0, $0.title) })

            HStack(spacing: DS.Space.s3) {
                Text(tr("温度来源"))
                    .dsFont(.xs)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize()
                SegmentedControl(selection: $settings.source, options: FanCurveSource.allCases.map { ($0, $0.title) })
            }

            FanCurveChart(curve: curve,
                          selected: index,
                          temperature: controller.curveTemperature,
                          level: controller.curveLevel,
                          fahrenheit: fahrenheit,
                          select: { selected = $0 },
                          move: { moved, point, persist in
                              settings.edit(settings.curve.moving(moved, to: point), persist: persist)
                          })

            HStack(spacing: DS.Space.s4) {
                let point = curve.points[index]
                CurveStepper(label: tr("温度"),
                             value: Format.temperature(point.temperature, fahrenheit: fahrenheit)) { delta in
                    settings.edit(curve.moving(index, to: FanCurvePoint(temperature: point.temperature + delta,
                                                                        level: point.level)))
                }
                CurveStepper(label: tr("转速"), value: Format.percent(point.level)) { delta in
                    settings.edit(curve.moving(index, to: FanCurvePoint(temperature: point.temperature,
                                                                        level: ((point.level + delta * 0.05) * 20).rounded() / 20)))
                }
                Spacer(minLength: 0)
                Button(tr("添加点")) {
                    if let result = curve.inserting(after: index) {
                        settings.edit(result.curve)
                        selected = result.index
                    }
                }
                .buttonStyle(DSButtonStyle(kind: .secondary))
                .disabled(curve.inserting(after: index) == nil)
                Button(tr("删除")) {
                    if let result = curve.removing(index) {
                        settings.edit(result)
                        selected = max(0, index - 1)
                    }
                }
                .buttonStyle(DSButtonStyle(kind: .secondary))
                .disabled(curve.removing(index) == nil)
            }
        }
    }
}

/// 数值加减：− 值 +
private struct CurveStepper: View {
    let label: String
    let value: String
    let step: (Double) -> Void

    var body: some View {
        HStack(spacing: DS.Space.s2) {
            Text(label).dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
            StepButton(systemName: "minus", help: tr("减少\(label)")) { step(-1) }
            Text(verbatim: value)
                .dsFont(.sm, weight: .semibold)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(minWidth: DS.Space.s12, alignment: .center)
            StepButton(systemName: "plus", help: tr("增加\(label)")) { step(1) }
        }
    }
}

private struct StepButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .dsFont(.xs, weight: .semibold)
                .foregroundStyle(hovering ? DS.Palette.primary : DS.Palette.textSecondary)
                .frame(width: DS.Size.segmentHeight, height: DS.Size.segmentHeight)
                .outlinedCircle(hovering: hovering)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// 曲线图：横轴温度、纵轴转速档位；点可拖动，虚线与圆点标出当前温度与当前目标
private struct FanCurveChart: View {
    let curve: FanCurve
    let selected: Int
    let temperature: Double?
    let level: Double?
    let fahrenheit: Bool
    let select: (Int) -> Void
    /// 拖动中 `persist` 为假，松手时为真
    let move: (Int, FanCurvePoint, Bool) -> Void
    /// 拖动开始时点的位置：按位移移动，点下去时点不会跳到鼠标位置
    @State private var dragOrigin: CGPoint?

    nonisolated private static let height: CGFloat = 200
    nonisolated private static let axisWidth: CGFloat = 36
    nonisolated private static let axisHeight: CGFloat = 18
    nonisolated private static let knob: CGFloat = 12
    nonisolated private static let range = FanCurve.temperatureRange
    nonisolated private static let temperatureTicks: [Double] = [40, 60, 80, 100]
    nonisolated private static let levelTicks: [Double] = [0, 0.5, 1]
    nonisolated private static let space = "fanCurveChart"

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // 纵轴刻度
            GeometryReader { proxy in
                let plot = Self.inset(proxy.size.height)
                ForEach(Self.levelTicks, id: \.self) { tick in
                    Text(verbatim: Format.percent(tick))
                        .dsFont(.xs)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.textTertiary)
                        .fixedSize()
                        .position(x: Self.axisWidth / 2, y: plot.minY + plot.height * (1 - tick))
                }
            }
            .frame(width: Self.axisWidth, height: Self.height)

            VStack(spacing: 0) {
                GeometryReader { proxy in
                    plot(size: proxy.size)
                }
                .frame(height: Self.height)

                // 横轴刻度
                GeometryReader { proxy in
                    let width = proxy.size.width - Self.knob
                    ForEach(Self.temperatureTicks, id: \.self) { tick in
                        Text(verbatim: Format.temperature(tick, fahrenheit: fahrenheit))
                            .dsFont(.xs)
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.textTertiary)
                            .fixedSize()
                            .position(x: Self.knob / 2 + width * Self.fraction(tick), y: Self.axisHeight / 2)
                    }
                }
                .frame(height: Self.axisHeight)
            }
        }
    }

    @ViewBuilder
    private func plot(size: CGSize) -> some View {
        let rect = Self.plotRect(size)
        let points = curve.points.map { Self.location(of: $0, in: rect) }
        let temperatureTicks = Self.temperatureTicks.map { rect.minX + rect.width * Self.fraction($0) }

        ZStack(alignment: .topLeading) {
            // 网格
            ChartPath { _ in
                var path = Path()
                for tick in Self.levelTicks {
                    let y = (rect.minY + rect.height * (1 - tick)).rounded()
                    path.addRect(CGRect(x: rect.minX, y: y, width: rect.width, height: DS.Size.stroke))
                }
                for x in temperatureTicks {
                    path.addRect(CGRect(x: x.rounded(), y: rect.minY, width: DS.Size.stroke, height: rect.height))
                }
                return path
            }
            .fill(DS.Palette.border)

            // 曲线与下方填充：首尾两点向左右延伸到边缘，表示超出范围时保持不变
            ChartPath { _ in Self.area(points: points, in: rect) }
                .fill(DS.Palette.data.opacity(0.14))
            ChartPath { _ in Self.line(points: points, in: rect) }
                .stroke(DS.Palette.data, style: LineHistoryChart.lineStyle)

            // 当前温度与目标
            if let temperature {
                let x = rect.minX + rect.width * Self.fraction(temperature)
                ChartPath { _ in
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: rect.minY))
                    path.addLine(to: CGPoint(x: x, y: rect.maxY))
                    return path
                }
                .stroke(Tone.forTemperature(temperature).color, style: StrokeStyle(lineWidth: DS.Size.stroke, dash: [3, 3]))
                if let level {
                    Circle()
                        .fill(Tone.forTemperature(temperature).color)
                        .frame(width: Self.knob - DS.Space.s1, height: Self.knob - DS.Space.s1)
                        .position(x: x, y: rect.minY + rect.height * (1 - level))
                        .accessibilityHidden(true)
                }
            }

            // 可拖动的点
            ForEach(Array(points.enumerated()), id: \.offset) { index, location in
                let isSelected = index == selected
                Circle()
                    .fill(isSelected ? DS.Palette.primary : DS.Palette.elevated)
                    .overlay(Circle().strokeBorder(DS.Palette.primary, lineWidth: DS.Size.chartLine))
                    .frame(width: Self.knob, height: Self.knob)
                    .dsShadow(DS.Shadow.level1)
                    .frame(width: Self.knob * 2, height: Self.knob * 2)
                    .contentShape(Circle())
                    .position(location)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                            .onChanged { gesture in
                                if !isSelected { select(index) }
                                let origin = dragOrigin ?? location
                                if dragOrigin == nil { dragOrigin = location }
                                guard gesture.translation != .zero else { return }
                                move(index, Self.point(at: origin + gesture.translation, in: rect), false)
                            }
                            .onEnded { gesture in
                                let origin = dragOrigin ?? location
                                dragOrigin = nil
                                guard gesture.translation != .zero else { return }
                                move(index, Self.point(at: origin + gesture.translation, in: rect), true)
                            }
                    )
                    .accessibilityLabel(tr("曲线点 \(index + 1)"))
                    .accessibilityValue("\(Format.temperature(curve.points[index].temperature, fahrenheit: fahrenheit)) · \(Format.percent(curve.points[index].level))")
            }
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(name: Self.space)
    }

    // MARK: 坐标换算

    /// 留出半个圆点的边距，最边上的点也能完整显示
    private static func plotRect(_ size: CGSize) -> CGRect {
        CGRect(x: knob / 2, y: knob / 2, width: max(1, size.width - knob), height: max(1, size.height - knob))
    }

    private static func inset(_ height: CGFloat) -> CGRect {
        CGRect(x: 0, y: knob / 2, width: axisWidth, height: max(1, height - knob))
    }

    nonisolated private static func fraction(_ temperature: Double) -> CGFloat {
        CGFloat(min(1, max(0, (temperature - range.lowerBound) / (range.upperBound - range.lowerBound))))
    }

    private static func location(of point: FanCurvePoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * fraction(point.temperature),
                y: rect.minY + rect.height * CGFloat(1 - point.level))
    }

    /// 拖动位置 → 曲线点：温度取整到 1°C，档位取整到 1%
    private static func point(at location: CGPoint, in rect: CGRect) -> FanCurvePoint {
        let x = Double(min(1, max(0, (location.x - rect.minX) / rect.width)))
        let y = Double(min(1, max(0, 1 - (location.y - rect.minY) / rect.height)))
        let temperature = range.lowerBound + (range.upperBound - range.lowerBound) * x
        return FanCurvePoint(temperature: temperature.rounded(), level: (y * 100).rounded() / 100)
    }

    nonisolated private static func line(points: [CGPoint], in rect: CGRect) -> Path {
        guard let first = points.first, let last = points.last else { return Path() }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: first.y))
        for point in points { path.addLine(to: point) }
        path.addLine(to: CGPoint(x: rect.maxX, y: last.y))
        return path
    }

    nonisolated private static func area(points: [CGPoint], in rect: CGRect) -> Path {
        var path = line(points: points, in: rect)
        guard !path.isEmpty else { return path }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private func + (point: CGPoint, offset: CGSize) -> CGPoint {
    CGPoint(x: point.x + offset.width, y: point.y + offset.height)
}
