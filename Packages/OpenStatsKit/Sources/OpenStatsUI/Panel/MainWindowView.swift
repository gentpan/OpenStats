import AppKit
import Localization
import Metrics
import SwiftUI

/// 主窗口。左侧切换页面，右侧是仪表盘、各指标详情与工具页；窗口宽高都可调整。
/// 整个窗口垫一层灰色底（系统侧边栏材质），侧边栏直接排在底上；右侧页面装在一张大的圆角卡片里，
/// 上、右、下三边与窗口留一圈边距，红绿灯按钮落在左上角的灰底上
public struct MainWindowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isSnapshot) private var isSnapshot

    public init() {}

    public var body: some View {
        HStack(alignment: .top, spacing: 0) {
            MainSidebar()
                .frame(width: DS.Size.sidebarWidth)
                .frame(maxHeight: .infinity)

            // 截图时页面取自身高度，卡片仍然撑满到底：侧边栏更高时，多出来的是卡片的空白
            content
                .frame(minWidth: DS.Size.panelWidth, maxWidth: .infinity)
                .frame(maxHeight: .infinity, alignment: .top)
                .modifier(ContentCard())
        }
        .frame(width: isSnapshot ? DS.Size.mainWindowMinWidth : nil)
        .fixedSize(horizontal: false, vertical: isSnapshot)
        // 卡片上方那一条灰底与侧边栏顶部都在标题栏里，按住可以拖动窗口；卡片本身挡在上面，不受影响
        .background(alignment: .top) {
            WindowDragArea().frame(height: DS.Size.windowHeader)
        }
        .background { WindowBase() }
        // 深色磨砂：窗口改成透明并模糊背后的画面；其他主题恢复实色窗口
        .background(WindowGlassConfigurator(enabled: DS.isFrosted && !isSnapshot,
                                             blurRadius: Int(model.settings.frostedBlur * WindowGlass.maxBlurRadius)))
        // 需要等待的任务进行中，整个窗口压暗并显示加载框
        .loadingHUD(isSnapshot ? nil : busyMessage)
        // 内容延伸到透明标题栏下方，由顶栏高度留出红绿灯按钮的位置
        .ignoresSafeArea()
        // 文案在各视图计算时翻译好，切换语言后整棵视图重建；进出深色磨砂主题时也重建，重新取色
        .id(ThemeKey(language: model.settings.language, frosted: model.settings.appearance == .frosted))
    }

    /// 顶栏在上、页面在下。没有用 macOS 26 的 safeAreaBar 让页面从顶栏下面滚过：
    /// 它在 macOS 上会在交界处画一条分隔线，滚动边缘样式设成柔和或隐藏都去不掉
    private var content: some View {
        VStack(spacing: 0) {
            // 页面的滚动视图会自动向上延伸到标题栏下面，与顶栏重叠；顶栏必须在它之上，否则开关收不到点击
            PageHeader()
                .zIndex(1)
            // 切换页面时新页面淡入并轻轻上移，旧页面淡出；叠在一起过渡，不会把两页上下排开
            ZStack(alignment: .top) {
                page
                    .id(model.settings.panelTab)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: DS.Space.s2)),
                                            removal: .opacity))
            }
            .frame(maxWidth: .infinity, maxHeight: isSnapshot ? nil : .infinity, alignment: .top)
        }
    }

    /// 需要等待、期间不宜继续操作的任务
    private var busyMessage: String? {
        if model.cleaner.phase == .cleaning { return tr("正在清理…") }
        if model.uninstaller.isRemoving { return tr("正在移除…") }
        if model.diagnostics.phase == .collecting { return tr("正在导出诊断信息…") }
        if model.maintenance.isApplyingDNS { return tr("正在修改 DNS…") }
        return nil
    }

    private var page: some View {
        Group {
            switch model.settings.panelTab {
            case .overview: OverviewPage()
            case .system: SystemInfoPage()
            case .history: HistoryPage()
            case .cpu: DetailPage { CPUPopover() }
            case .gpu: DetailPage { GPUPopover() }
            case .memory: DetailPage { MemoryPopover() }
            case .disk: DiskPage()
            case .network:
                DetailPage {
                    NetworkPopover()
                    NetworkSettings()
                }
            case .thermal: ThermalPage()
            case .battery: DetailPage { BatteryPopover() }
            case .remote: RemotePage()
            case .processes: ProcessesPage()
            case .keepAwake: KeepAwakePage()
            case .cleaner: CleanerPage()
            case .uninstaller: UninstallerPage()
            case .startupItems: StartupItemsPage()
            case .settingsGeneral: SettingsTabPage { GeneralSettings() }
            case .settingsMenuBar: SettingsTabPage { MenuBarSettings() }
            case .settingsDashboard: SettingsTabPage { DashboardSettings() }
            case .settingsNotifications: SettingsTabPage { NotificationSettings() }
            case .settingsAccount: SettingsTabPage { AccountSettings() }
            case .settingsAbout: SettingsTabPage { AboutSettings() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: isSnapshot ? nil : .infinity, alignment: .top)
        // 截图时页面取自身高度：侧边栏更高时，多出的高度不能分给页面里可伸展的卡片
        .fixedSize(horizontal: false, vertical: isSnapshot)
    }
}

private struct ThemeKey: Hashable {
    let language: AppLanguage
    let frosted: Bool
}

/// 右侧页面的大卡片：页面底色、圆角裁切，上、右、下三边让出一圈底层。
/// 深色磨砂里卡片是一层很淡的半透明白，底下的毛玻璃透上来。
/// 阴影只画在底板上，不让整棵页面（图表每秒刷新）参与阴影计算
private struct ContentCard: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
        content
            .clipShape(shape)
            .background {
                if DS.isFrosted {
                    shape.fill(DS.Frosted.cardFill)
                } else {
                    shape.fill(DS.Palette.background).dsShadow(DS.Shadow.level1)
                }
                // 四周一圈细描边（浅色与深色主题里是透明的，深色磨砂里是淡白线）
                shape.strokeBorder(DS.Palette.cardOutline, lineWidth: DS.Size.stroke)
            }
            .padding([.top, .trailing, .bottom], DS.Size.mainWindowInset)
    }
}

/// 窗口底层：按设置画系统侧边栏材质或渐变光晕。
/// 深色磨砂是透出桌面的毛玻璃，选了渐变时把光晕淡淡地叠在毛玻璃上。离屏截图拍不出材质，画相近的实色
private struct WindowBase: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = model.settings.windowBackdrop.palette(dark: colorScheme == .dark)
        if DS.isFrosted {
            ZStack {
                // 窗口服务器已经模糊了背后的画面，这里只叠颜色；拿不到模糊接口时退回系统材质
                if isSnapshot {
                    DS.Frosted.snapshotFill
                } else if !WindowGlass.isAvailable {
                    FrostedMaterial()
                }
                if let palette { BackdropCanvas(palette: palette, strength: 0.7, includesBase: false) }
                Color(nsColor: NSColor(hex: 0x050506)).opacity(DS.Frosted.tintOpacity(for: model.settings.frostedClarity))
                DS.Frosted.sheen
            }
        } else if let palette {
            BackdropCanvas(palette: palette)
        } else if isSnapshot || colorScheme == .dark {
            DS.Palette.windowBase
        } else {
            SidebarMaterial()
        }
    }
}

private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// 指标详情页：复用菜单栏弹窗的内容，显示全部区块
private struct DetailPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        PageScroll { content }
            .environment(\.isDetailPage, true)
    }
}

private struct MainSidebar: View {
    @Environment(AppModel.self) private var model

    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s2) {
            // 窗口矮时导航自己滚动，底部按钮始终可见；上下边缘渐隐，滚到一半的行淡出，而不是被硬切成半行。
            // 渐隐已经说明还能滚，滚动时也不显示滚动条
            if isSnapshot {
                navigation
            } else {
                ScrollView {
                    navigation
                        .padding(.bottom, Self.edgeFade)
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .mask(ScrollEdgeFade(height: Self.edgeFade))
            }

            HStack(spacing: DS.Space.s1) {
                ThemeToggle()
                Spacer(minLength: 0)
                IconButton(systemName: "power", help: tr("退出 OpenStats")) { model.quit() }
            }
            .padding(.leading, DS.Space.s2)
        }
        .padding(.leading, DS.Space.s1)
        .padding(.trailing, DS.Space.s3)
        // 顶部让出标题栏的高度，红绿灯按钮在这一条里
        .padding(.top, DS.Size.windowHeader)
        .padding(.bottom, DS.Space.s2)
    }

    private static let edgeFade = DS.Space.s2

    private var navigation: some View {
        // 行与行之间留一点空，组与组之间靠组标题上方的留白分开
        VStack(alignment: .leading, spacing: DS.Space.s1 / 2) {
            group(tr("监控"), PanelTab.monitors)
            group(tr("工具"), PanelTab.tools)
            group(tr("设置"), PanelTab.settings)
        }
        .sidebarGlider()
        // 与侧栏左边缘留一点距离，选中底块不贴边
        .padding(.leading, DS.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func badge(for tab: PanelTab) -> Tone? {
        switch tab {
        case .settingsAbout: model.updates.release != nil ? .primary : nil
        case .settingsAccount:
            if model.sync.conflict != nil { .primary } else if case .failed = model.sync.phase { .warning } else { nil }
        default: nil
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ tabs: [PanelTab]) -> some View {
        Text(title)
            .dsFont(.xs, weight: .medium)
            .foregroundStyle(DS.Palette.textTertiary)
            .padding(.horizontal, DS.Space.s3)
            .padding(.top, DS.Space.s4)
            .padding(.bottom, DS.Space.s1)
        ForEach(tabs) { tab in
            SidebarButton(title: tab.title, symbol: tab.symbol, isSelected: model.settings.panelTab == tab, badge: badge(for: tab)) {
                guard model.settings.panelTab != tab else { return }
                withAnimation(DS.Motion.page) { model.settings.panelTab = tab }
            }
        }
    }
}

/// 滚动区上下边缘的渐隐遮罩：中间不透明，两头各一段淡出
private struct ScrollEdgeFade: View {
    let height: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: height)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: height)
        }
    }
}

private struct PageHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.settings
        let tab = settings.panelTab

        HStack(spacing: DS.Space.s3) {
            // 拖动窗口的区域只覆盖标题和空白，按钮与开关不在拖动层上
            HStack(spacing: 0) {
                Text(tab.headerTitle)
                    .dsFont(.base, weight: .semibold)
                    .foregroundStyle(DS.Palette.textPrimary)
                Spacer(minLength: DS.Space.s3)
            }
            .frame(maxHeight: .infinity)
            .background(WindowDragArea())

            if tab == .memory { PurgeMemoryButton(diameter: DS.Size.controlHeight) }
            if tab == .network {
                Button { model.openSpeedTestWindow() } label: {
                    HStack(spacing: DS.Space.s1) {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                        Text(tr("网络测速")).lineLimit(1).fixedSize()
                    }
                }
                .buttonStyle(DSButtonStyle(kind: .secondary))
                .help(tr("测本机宽带、国内分省三网延迟与全球节点"))
            }
            if tab == .network {
                Button { model.openEgressWindow() } label: {
                    HStack(spacing: DS.Space.s1) {
                        Image(systemName: "arrow.triangle.branch")
                        Text(tr("出口与分流")).lineLimit(1).fixedSize()
                    }
                }
                .buttonStyle(DSButtonStyle(kind: .secondary))
                .help(tr("检查 VPN 与代理是否生效、各网站从哪个出口出去"))
            }
            // 每个监控页都能在这里开关自己的菜单栏项目；温度与风扇页有两项，各带一个小标签
            let items = tab.menuBarItems
            if !items.isEmpty {
                HStack(spacing: DS.Space.s3) {
                    Text(tr("在菜单栏显示")).dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
                    ForEach(items) { item in
                        if items.count > 1 {
                            Text(item.popoverTitle).dsFont(.xs).foregroundStyle(DS.Palette.textTertiary)
                        }
                        DSToggle(isOn: Binding(get: { settings.isEnabled(item) }, set: { settings.setEnabled(item, $0) }),
                                 label: tr("在菜单栏显示\(item.title)"))
                            .help(tr("开启后图标出现在菜单栏；按住 ⌘ 键拖动图标可以调整位置"))
                    }
                }
            }
        }
        .padding(.horizontal, DS.Space.s3 + DS.Space.s1)
        // 52pt 高的顶栏里，32pt 的按钮与开关组上下各留 10pt
        .frame(height: DS.Size.windowHeader)
    }
}

/// 在浅色与深色之间切换；当前跟随系统时，切到与系统相反的那一种
private struct ThemeToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        IconButton(systemName: isDark ? "sun.max" : "moon", help: isDark ? tr("切换到浅色") : tr("切换到深色")) {
            model.settings.appearance = isDark ? .light : .dark
        }
    }
}

struct AppGlyph: View {
    var size: CGFloat = DS.Size.controlHeight

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
