import AppKit
import Localization

/// 一个菜单栏图标此刻的状态：系统给的可见标记、所在窗口的位置与遮挡情况
struct StatusItemPlacement: Equatable, Sendable {
    /// NSStatusItem.isVisible：用户把图标拖出菜单栏后为假
    var isVisible: Bool
    /// 按钮所在的窗口在屏幕上（已排上窗口层级）
    var windowOnScreen: Bool
    /// 窗口在全局屏幕坐标里的位置
    var frame: CGRect?
    /// 窗口完全被挡住（occlusionState 不含 visible）
    var occluded: Bool
}

/// 一块屏幕：整个范围，以及刘海挡住的横向区间（没有刘海为 nil）
struct ScreenArea: Equatable, Sendable {
    var frame: CGRect
    var notch: ClosedRange<CGFloat>?

    @MainActor
    init(_ screen: NSScreen) {
        frame = screen.frame
        // 刘海左右两侧没被挡住的区域，宽度之间就是刘海；只取宽度，不依赖这两块矩形用的是哪套坐标
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           left.width > 0, right.width > 0, left.width + right.width < screen.frame.width {
            notch = (screen.frame.minX + left.width)...(screen.frame.maxX - right.width)
        }
    }

    init(frame: CGRect, notch: ClosedRange<CGFloat>? = nil) {
        self.frame = frame
        self.notch = notch
    }
}

/// 菜单栏图标是否真的看得见。macOS 26 起“系统设置 › 菜单栏”可以不允许某个应用显示图标；
/// 菜单栏太挤时，放不下的图标也会被刘海或其他图标挤掉
enum MenuBarVisibility {
    /// 一个图标看得见：系统标记可见、窗口在屏幕上、至少一半落在某块屏幕里且中心不在刘海后面。
    /// 菜单栏设成自动隐藏时窗口平时就被挡着，这时不看遮挡
    static func isShown(_ item: StatusItemPlacement, screens: [ScreenArea], ignoresOcclusion: Bool) -> Bool {
        guard item.isVisible, item.windowOnScreen, let frame = item.frame, frame.width > 0, frame.height > 0 else { return false }
        if item.occluded && !ignoresOcclusion { return false }
        return screens.contains { screen in
            let overlap = frame.intersection(screen.frame)
            guard !overlap.isNull, overlap.width >= frame.width / 2 else { return false }
            if let notch = screen.notch, notch.contains(frame.midX) { return false }
            return true
        }
    }

    /// 全部图标都看不见（没有图标时不算）
    static func allHidden(_ items: [StatusItemPlacement], screens: [ScreenArea], ignoresOcclusion: Bool) -> Bool {
        !items.isEmpty && !items.contains { isShown($0, screens: screens, ignoresOcclusion: ignoresOcclusion) }
    }

    /// 系统设置的“菜单栏”面板（macOS 26 起；之前叫“控制中心”，同一个扩展）
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!
    static let dismissedKey = "menuBarHiddenAlertDismissed"
}

/// 启动后检查菜单栏图标是否全被隐藏：隔几秒看两次都看不见，才打开主窗口提醒，避免刚启动时的位置还没排好
@MainActor
final class MenuBarVisibilityWatcher {
    private let placements: () -> [StatusItemPlacement]
    private let present: () -> NSWindow?
    private var hasAlerted = false

    init(placements: @escaping () -> [StatusItemPlacement], present: @escaping () -> NSWindow?) {
        self.placements = placements
        self.present = present
    }

    func start() {
        guard !UserDefaults.standard.bool(forKey: MenuBarVisibility.dismissedKey) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.allHidden() else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, self.allHidden() else { return }
                self.alert()
            }
        }
    }

    private func allHidden() -> Bool {
        // “自动隐藏菜单栏”时图标窗口平常就被挡住
        let autoHides = UserDefaults.standard.bool(forKey: "_HIHideMenuBar")
        let result = MenuBarVisibility.allHidden(placements(), screens: NSScreen.screens.map(ScreenArea.init),
                                                 ignoresOcclusion: autoHides)
        if result { Log.app.notice("菜单栏图标全部不可见") }
        return result
    }

    private func alert() {
        guard !hasAlerted else { return }
        hasAlerted = true
        let window = present()
        let alert = NSAlert()
        alert.messageText = tr("菜单栏里看不到 OpenStats")
        alert.informativeText = tr("图标可能被系统隐藏，或被刘海与其他图标挤掉。")
        alert.addButton(withTitle: tr("打开系统设置"))
        alert.addButton(withTitle: tr("好"))
        alert.addButton(withTitle: tr("不再提醒"))
        let handle: (NSApplication.ModalResponse) -> Void = { response in
            switch response {
            case .alertFirstButtonReturn:
                if !NSWorkspace.shared.open(MenuBarVisibility.settingsURL) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:")!)
                }
            case .alertThirdButtonReturn:
                UserDefaults.standard.set(true, forKey: MenuBarVisibility.dismissedKey)
            default:
                break
            }
        }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(alert.runModal())
        }
    }
}
