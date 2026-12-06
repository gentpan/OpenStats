import AppKit
import Localization
import SwiftUI

/// 主窗口底层（侧边栏与内容卡片四周那一圈）的装饰背景
public enum WindowBackdropStyle: String, CaseIterable, Identifiable, Sendable {
    /// 系统侧边栏材质
    case system
    /// 晨雾：偏冷的淡蓝渐变
    case mist
    /// 极光：蓝、青、紫三团光晕
    case aurora
    /// 暮光：桃、粉、淡紫
    case dusk
    /// 炫彩：青、品红、暖黄、蓝四色光晕
    case prism

    public var id: String { rawValue }

    var title: String {
        switch self {
        case .system: tr("系统")
        case .mist: tr("晨雾")
        case .aurora: tr("极光")
        case .dusk: tr("暮光")
        case .prism: tr("炫彩")
        }
    }

    /// 一团光晕：位置与半径按画面的宽高比例给出
    struct Glow: Equatable {
        let color: UInt32
        let x: CGFloat
        let y: CGFloat
        let radius: CGFloat
        let opacity: Double
    }

    struct Palette: Equatable {
        let top: UInt32
        let bottom: UInt32
        let glows: [Glow]
    }

    /// 浅色与深色各一套。系统样式没有配色，用材质
    func palette(dark: Bool) -> Palette? {
        switch (self, dark) {
        case (.system, _):
            return nil
        case (.mist, false):
            return Palette(top: 0xE6EEF8, bottom: 0xF3F5F9, glows: [
                Glow(color: 0xCFE0F6, x: 0.0, y: 0.0, radius: 0.5, opacity: 0.6),
                Glow(color: 0xEAE6F7, x: 0.1, y: 0.95, radius: 0.45, opacity: 0.45),
                Glow(color: 0xE1F0F4, x: 1.0, y: 0.1, radius: 0.4, opacity: 0.4),
            ])
        case (.mist, true):
            return Palette(top: 0x0F131B, bottom: 0x0B0C0F, glows: [
                Glow(color: 0x1A3150, x: 0.0, y: 0.0, radius: 0.5, opacity: 0.55),
                Glow(color: 0x231F36, x: 0.1, y: 0.95, radius: 0.45, opacity: 0.4),
            ])
        case (.aurora, false):
            return Palette(top: 0xEEF2FA, bottom: 0xF3F5FA, glows: [
                Glow(color: 0x8CB4FF, x: 0.05, y: 0.05, radius: 0.5, opacity: 0.75),
                Glow(color: 0x7EE6D6, x: 0.0, y: 0.85, radius: 0.45, opacity: 0.6),
                Glow(color: 0xC2A8FF, x: 0.95, y: 0.55, radius: 0.55, opacity: 0.6),
            ])
        case (.aurora, true):
            return Palette(top: 0x07090E, bottom: 0x090A0F, glows: [
                Glow(color: 0x1D4ED8, x: 0.05, y: 0.05, radius: 0.5, opacity: 0.55),
                Glow(color: 0x0F766E, x: 0.0, y: 0.85, radius: 0.45, opacity: 0.5),
                Glow(color: 0x6D28D9, x: 0.95, y: 0.55, radius: 0.55, opacity: 0.45),
            ])
        case (.dusk, false):
            return Palette(top: 0xFBF1EC, bottom: 0xF6F0F7, glows: [
                Glow(color: 0xFDC3A1, x: 0.0, y: 0.0, radius: 0.5, opacity: 0.75),
                Glow(color: 0xF9B4D6, x: 0.1, y: 0.9, radius: 0.5, opacity: 0.6),
                Glow(color: 0xCDBEFC, x: 1.0, y: 0.4, radius: 0.55, opacity: 0.6),
            ])
        case (.dusk, true):
            return Palette(top: 0x0E0A0C, bottom: 0x0B0A0E, glows: [
                Glow(color: 0x9A3412, x: 0.0, y: 0.0, radius: 0.5, opacity: 0.45),
                Glow(color: 0x9D174D, x: 0.1, y: 0.9, radius: 0.5, opacity: 0.4),
                Glow(color: 0x5B21B6, x: 1.0, y: 0.4, radius: 0.55, opacity: 0.45),
            ])
        case (.prism, false):
            return Palette(top: 0xF4F5FB, bottom: 0xF6F4FA, glows: [
                Glow(color: 0x7DE3F4, x: 0.0, y: 0.05, radius: 0.42, opacity: 0.7),
                Glow(color: 0xF3B0F7, x: 0.15, y: 0.95, radius: 0.42, opacity: 0.65),
                Glow(color: 0xFDE58A, x: 0.75, y: 0.0, radius: 0.4, opacity: 0.55),
                Glow(color: 0x9CC3FF, x: 1.0, y: 0.8, radius: 0.48, opacity: 0.65),
            ])
        case (.prism, true):
            return Palette(top: 0x07080B, bottom: 0x09090C, glows: [
                Glow(color: 0x0E7490, x: 0.0, y: 0.05, radius: 0.42, opacity: 0.5),
                Glow(color: 0x86198F, x: 0.15, y: 0.95, radius: 0.42, opacity: 0.45),
                Glow(color: 0xA16207, x: 0.75, y: 0.0, radius: 0.4, opacity: 0.35),
                Glow(color: 0x1D4ED8, x: 1.0, y: 0.8, radius: 0.48, opacity: 0.5),
            ])
        }
    }
}

/// 按配色画渐变底与几团模糊光晕。只依赖配色和尺寸，采样刷新时不重画
struct BackdropCanvas: View, Equatable {
    let palette: WindowBackdropStyle.Palette
    /// 叠在毛玻璃上时整体再淡一些
    var strength: Double = 1
    /// 叠在毛玻璃上时不画渐变底，只画光晕，让背后的桌面透出来
    var includesBase = true

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let unit = max(size.width, size.height)
            ZStack {
                if includesBase {
                    LinearGradient(colors: [Color(nsColor: NSColor(hex: palette.top)), Color(nsColor: NSColor(hex: palette.bottom))],
                                   startPoint: .top, endPoint: .bottom)
                }
                ForEach(Array(palette.glows.enumerated()), id: \.offset) { _, glow in
                    let diameter = glow.radius * unit * 2
                    Circle()
                        .fill(Color(nsColor: NSColor(hex: glow.color)))
                        .frame(width: diameter, height: diameter)
                        .position(x: glow.x * size.width, y: glow.y * size.height)
                        .opacity(glow.opacity)
                        .blur(radius: diameter * 0.32)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .opacity(strength)
        .drawingGroup()
        .allowsHitTesting(false)
    }
}

/// 设置里的背景小样：缩小版的窗口，左边侧栏露出背景，右边一张白卡片
struct BackdropSwatch: View {
    let style: WindowBackdropStyle
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            VStack(spacing: DS.Space.s1) {
                let shape = RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                ZStack(alignment: .trailing) {
                    if let palette = style.palette(dark: colorScheme == .dark) {
                        BackdropCanvas(palette: palette)
                    } else {
                        Color(nsColor: .windowBackgroundColor).overlay(DS.Palette.windowBase)
                    }
                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                        .fill(DS.Palette.background)
                        .padding([.top, .bottom, .trailing], 4)
                        .frame(width: 44)
                }
                .frame(width: 68, height: 44)
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(isSelected ? DS.Palette.primary : DS.Palette.border,
                                       lineWidth: isSelected ? 2 : DS.Size.stroke)
                }
                Text(style.title)
                    .dsFont(.xs, weight: isSelected ? .medium : .regular)
                    .foregroundStyle(isSelected ? DS.Palette.textPrimary : DS.Palette.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
