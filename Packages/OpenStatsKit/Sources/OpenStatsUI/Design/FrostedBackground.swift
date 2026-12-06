import AppKit
import SwiftUI

// MARK: - 深色磨砂

/// 系统毛玻璃材质，模糊窗口背后的桌面。固定深色外观、始终保持激活态，窗口失焦也不变成实色
struct FrostedMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

extension DS {
    enum Frosted {
        /// 透明度滑块（0 最暗、1 最透），由设置写入。叠在模糊背景上的暗色随它变化
        nonisolated(unsafe) static var clarity: Double = 0.55
        /// 主窗口外圈与侧栏的暗色：透明度最高时 15%，最低时 85%
        static var windowTintOpacity: Double { tintOpacity(for: clarity) }
        static func tintOpacity(for clarity: Double) -> Double { 0.85 - min(1, max(0, clarity)) * 0.7 }
        static var windowTint: Color { Color(nsColor: NSColor(hex: 0x050506)).opacity(windowTintOpacity) }
        /// 弹窗整块是系统毛玻璃，材质本身已经偏暗，叠的暗色再淡一些
        static var popoverTint: Color { Color(nsColor: NSColor(hex: 0x050506)).opacity(windowTintOpacity * 0.6) }
        /// 主窗口右侧的大卡片：与侧栏是同一层玻璃，只提亮一点、靠细边区分，不另外压暗
        static let cardFill = Color.white.opacity(0.03)
        /// 玻璃顶部的一道高光
        static let sheen = LinearGradient(colors: [.white.opacity(0.07), .white.opacity(0)], startPoint: .top, endPoint: .center)
        /// 离屏截图拍不出材质时的近似实色
        static let snapshotFill = Color(nsColor: NSColor(hex: 0x0E0E10))
    }
}

/// 深色磨砂的底板：系统毛玻璃上叠一层近黑。离屏截图拍不出材质，画近似的实色
struct FrostedBackdrop: View {
    let tint: Color
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        if isSnapshot {
            DS.Frosted.snapshotFill
        } else {
            ZStack {
                FrostedMaterial()
                tint
            }
        }
    }
}

extension View {
    /// 弹窗与主窗口的底板：深色磨砂主题下是毛玻璃加一层暗色，其他主题填 `solid` 实色
    func panelBackground<S: Shape>(_ solid: Color, in shape: S) -> some View {
        modifier(PanelBackground(solid: solid, shape: shape))
    }
}

private struct PanelBackground<S: Shape>: ViewModifier {
    let solid: Color
    let shape: S

    func body(content: Content) -> some View {
        content.background {
            if DS.isFrosted {
                FrostedBackdrop(tint: DS.Frosted.popoverTint).clipShape(shape)
            } else {
                shape.fill(solid)
            }
        }
    }
}

// MARK: - 窗口玻璃

/// 深色磨砂的主窗口：窗口本身透明，由窗口服务器把背后的画面按指定半径模糊（与 iTerm2 的背景模糊同一做法），
/// 上面再叠可调的暗色。系统材质的模糊很重、自带一层灰，透不出参考图那种玻璃感。
/// 模糊接口不是公开 API，找不到时退回系统材质
@MainActor
enum WindowGlass {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetBlurRadius = @convention(c) (Int32, UInt32, UInt) -> Int32

    private static let symbols: (MainConnection, SetBlurRadius)? = {
        let handle = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        guard let connection = dlsym(handle, "CGSMainConnectionID"),
              let blur = dlsym(handle, "CGSSetWindowBackgroundBlurRadius") else { return nil }
        return (unsafeBitCast(connection, to: MainConnection.self), unsafeBitCast(blur, to: SetBlurRadius.self))
    }()

    static var isAvailable: Bool { symbols != nil }

    /// 模糊半径的上限（点）
    static let maxBlurRadius: Double = 50

    static func apply(enabled: Bool, blurRadius: Int, to window: NSWindow) {
        let glass = enabled && isAvailable
        window.isOpaque = !glass
        window.backgroundColor = glass ? .clear : .dsBackground
        if let (connection, setBlur) = symbols {
            _ = setBlur(connection(), UInt32(window.windowNumber), UInt(glass ? max(0, blurRadius) : 0))
        }
        window.invalidateShadow()
    }
}

/// 放在主窗口视图的背景里：按深色磨砂设置把所在窗口切成透明加模糊，或恢复成实色窗口
struct WindowGlassConfigurator: NSViewRepresentable {
    let enabled: Bool
    let blurRadius: Int

    final class Probe: NSView {
        var enabled = false
        var blurRadius = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let window else { return }
            WindowGlass.apply(enabled: enabled, blurRadius: blurRadius, to: window)
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.enabled = enabled
        probe.blurRadius = blurRadius
        return probe
    }

    func updateNSView(_ nsView: Probe, context: Context) {
        guard nsView.enabled != enabled || nsView.blurRadius != blurRadius else { return }
        nsView.enabled = enabled
        nsView.blurRadius = blurRadius
        nsView.apply()
    }
}
