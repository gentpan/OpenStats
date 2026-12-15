import Foundation
import Metrics
import Testing
@testable import OpenStatsUI

@MainActor
@Suite struct MenuBarExtrasTests {
    private func defaults() -> UserDefaults {
        let name = "OpenStatsUITests.MenuBarExtras.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func sensorSelectionPersistsInOrder() {
        let stored = defaults()
        let settings = AppSettings(defaults: stored)
        #expect(settings.menuBarSensors == [.group(.gpu)])
        settings.setMenuBarSensor(.smc("Tp09"), true)
        settings.setMenuBarSensor(.ssd, true)
        settings.setMenuBarSensor(.ssd, true)
        settings.setMenuBarSensor(.group(.gpu), false)
        #expect(settings.menuBarSensors == [.smc("Tp09"), .ssd])
        settings.moveMenuBarSensor(.ssd, by: -1)
        settings.moveMenuBarSensor(.ssd, by: -1)
        #expect(settings.menuBarSensors == [.ssd, .smc("Tp09")])

        let reloaded = AppSettings(defaults: stored)
        #expect(reloaded.menuBarSensors == [.ssd, .smc("Tp09")])
        reloaded.setMenuBarSensor(.ssd, false)
        reloaded.setMenuBarSensor(.smc("Tp09"), false)
        // 全部取消后保持为空，不会回到默认
        #expect(AppSettings(defaults: stored).menuBarSensors.isEmpty)
    }

    @Test func newItemsJoinOrderingAndUseTextStyles() {
        let settings = AppSettings(defaults: defaults())
        settings.menuBarLayout = .combined
        settings.menuBarItems = [.cpu, .sensors, .wifi]
        settings.setMenuBarOrder([.wifi, .cpu, .sensors])
        #expect(settings.drawnMenuBarItems == [.wifi, .cpu, .sensors])
        #expect(MenuBarStyle.options(for: .sensors) == MenuBarStyle.options(for: .temperature))
        #expect(MenuBarStyle.options(for: .wifi) == MenuBarStyle.options(for: .temperature))
        // 温度与风扇合并只看这两项，传感器项不受影响
        settings.mergeTemperatureFan = true
        settings.menuBarItems = [.temperature, .fan, .sensors]
        #expect(settings.separateMenuBarItems.contains(.sensors))
        #expect(!settings.separateMenuBarItems.contains(.fan))
    }

    @Test func newItemsShareThePopoverOfTheirOwner() {
        #expect(MenuBarItem.sensors.popoverOwner == .temperature)
        #expect(MenuBarItem.wifi.popoverOwner == .network)
        #expect(MenuBarItem.fan.popoverOwner == .temperature)
        #expect(MenuBarItem.cpu.popoverOwner == nil)
        #expect(MenuBarItem.sensors.popoverSections == MenuBarItem.temperature.popoverSections)
        #expect(MenuBarItem.wifi.popoverSections == MenuBarItem.network.popoverSections)
        #expect(PanelTab(item: .sensors) == .thermal)
        #expect(PanelTab(item: .wifi) == .network)
    }

    @Test func networkLinkIsOnlyReadWhenSomethingShowsIt() {
        let settings = AppSettings(defaults: defaults())
        settings.menuBarItems = [.cpu, .network]
        #expect(!settings.needsNetworkLink)
        settings.networkStyle = .interfaceIcon
        #expect(settings.needsNetworkLink)
        settings.menuBarLayout = .iconOnly
        #expect(!settings.needsNetworkLink)
        settings.menuBarLayout = .separate
        settings.networkStyle = .dots
        settings.menuBarItems = [.wifi]
        #expect(settings.needsNetworkLink)
    }

    @Test func menuBarSpacingDefaultsToEightAndKeepsZero() {
        let store = defaults()
        #expect(AppSettings(defaults: store).menuBarItemSpacing == 8)
        AppSettings(defaults: store).menuBarItemSpacing = 0
        #expect(AppSettings(defaults: store).menuBarItemSpacing == 0)
    }

    @Test func plainNetworkStyleDropsTheMarkers() {
        func width(_ style: NetworkMenuStyle) -> CGFloat {
            MenuBarRenderer.image(reading: .sample, items: [.network], style: { _ in .stacked },
                                  networkStyle: style, colorizeHighLoad: false, fahrenheit: false).size.width
        }
        #expect(width(.plain) > 0)
        #expect(width(.plain) < width(.arrows))
        #expect(width(.plain) < width(.dots))
    }

    @Test func menuBarDemandIncludesSelectedSensors() {
        let model = AppModel(settings: AppSettings(defaults: defaults()), historyURL: nil)
        model.settings.menuBarItems = [.sensors]
        model.settings.menuBarSensors = [.group(.palmRest), .smc("Tp09"), .ssd]
        let demand = model.demand
        #expect(demand.temperatures.contains(.palmRest))
        #expect(demand.sensorKeys == ["Tp09"])
        #expect(demand.ssdTemperature)
        model.settings.menuBarItems = [.cpu]
        #expect(model.demand.sensorKeys.isEmpty)
        #expect(!model.demand.ssdTemperature)
    }

    @Test func renderingNewItemsProducesAnImage() {
        var reading = MenuBarReading.sample
        for style in MenuBarStyle.options(for: .sensors) {
            let image = MenuBarRenderer.image(reading: reading, items: [.sensors, .wifi], style: { _ in style },
                                              networkStyle: .interfaceIcon, colorizeHighLoad: false, fahrenheit: false)
            #expect(image.size.width > 0)
        }
        reading.sensorReadings = []
        reading.link = nil
        let empty = MenuBarRenderer.image(reading: reading, items: [.sensors, .wifi, .network], style: { _ in .stacked },
                                          networkStyle: .interfaceIcon, colorizeHighLoad: false, fahrenheit: false)
        #expect(empty.size.width > 0)
        #expect(reading.tooltip(items: [.sensors, .wifi], fahrenheit: false).isEmpty)
        reading.link = NetworkLinkStatus(egress: .ethernet, physical: .ethernet)
        reading.sensorReadings = [("GPU", 50)]
        #expect(!reading.tooltip(items: [.sensors, .wifi], fahrenheit: false).isEmpty)
    }
}

@Suite struct MenuBarVisibilityTests {
    private let screen = ScreenArea(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: 660...852)
    private let external = ScreenArea(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080))

    private func item(x: CGFloat, visible: Bool = true, onScreen: Bool = true, occluded: Bool = false) -> StatusItemPlacement {
        StatusItemPlacement(isVisible: visible, windowOnScreen: onScreen,
                            frame: CGRect(x: x, y: 950, width: 40, height: 32), occluded: occluded)
    }

    @Test func normalItemIsShown() {
        #expect(MenuBarVisibility.isShown(item(x: 1200), screens: [screen], ignoresOcclusion: false))
        #expect(MenuBarVisibility.isShown(item(x: 2000), screens: [screen, external], ignoresOcclusion: false))
    }

    @Test func hiddenSignals() {
        #expect(!MenuBarVisibility.isShown(item(x: 1200, visible: false), screens: [screen], ignoresOcclusion: false))
        #expect(!MenuBarVisibility.isShown(item(x: 1200, onScreen: false), screens: [screen], ignoresOcclusion: false))
        // 挤到屏幕外
        #expect(!MenuBarVisibility.isShown(item(x: -200), screens: [screen], ignoresOcclusion: false))
        // 落在刘海后面
        #expect(!MenuBarVisibility.isShown(item(x: 720), screens: [screen], ignoresOcclusion: false))
        // 被完全挡住；菜单栏自动隐藏时不看遮挡
        #expect(!MenuBarVisibility.isShown(item(x: 1200, occluded: true), screens: [screen], ignoresOcclusion: false))
        #expect(MenuBarVisibility.isShown(item(x: 1200, occluded: true), screens: [screen], ignoresOcclusion: true))
        let noFrame = StatusItemPlacement(isVisible: true, windowOnScreen: true, frame: nil, occluded: false)
        #expect(!MenuBarVisibility.isShown(noFrame, screens: [screen], ignoresOcclusion: false))
    }

    @Test func allHiddenNeedsEveryItemHidden() {
        #expect(MenuBarVisibility.allHidden([item(x: 720), item(x: -100)], screens: [screen], ignoresOcclusion: false))
        #expect(!MenuBarVisibility.allHidden([item(x: 720), item(x: 1300)], screens: [screen], ignoresOcclusion: false))
        #expect(!MenuBarVisibility.allHidden([], screens: [screen], ignoresOcclusion: false))
    }
}
