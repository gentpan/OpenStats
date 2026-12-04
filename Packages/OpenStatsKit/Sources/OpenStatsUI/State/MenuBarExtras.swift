import Foundation
import Metrics

/// 菜单栏的传感器温度项与 Wi-Fi 项用到的设置逻辑
extension AppSettings {
    /// 菜单栏上有要知道当前出口的项目：Wi-Fi 项，或网速选了“接口图标”样式
    var needsNetworkLink: Bool {
        let drawn = drawnMenuBarItems
        return drawn.contains(.wifi) || (drawn.contains(.network) && networkStyle == .interfaceIcon)
    }

    func isMenuBarSensor(_ source: SensorSource) -> Bool {
        menuBarSensors.contains(source)
    }

    /// 勾选的传感器排到最后，取消的移除
    func setMenuBarSensor(_ source: SensorSource, _ enabled: Bool) {
        if enabled {
            guard !menuBarSensors.contains(source) else { return }
            menuBarSensors.append(source)
        } else {
            menuBarSensors.removeAll { $0 == source }
        }
    }

    func moveMenuBarSensor(_ source: SensorSource, by offset: Int) {
        guard offset == -1 || offset == 1, let index = menuBarSensors.firstIndex(of: source) else { return }
        let destination = index + offset
        guard menuBarSensors.indices.contains(destination) else { return }
        menuBarSensors.swapAt(index, destination)
    }
}
