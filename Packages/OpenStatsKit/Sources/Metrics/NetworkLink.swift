import Foundation

/// 当前出口的类型：菜单栏网络项的“接口图标”样式与 Wi-Fi 项据此选图标
public enum NetworkLinkKind: String, Sendable, Equatable {
    case wifi, ethernet, tunnel, offline

    /// SF Symbols 名称
    public var symbol: String {
        switch self {
        case .wifi: "wifi"
        case .ethernet: "cable.connector"
        case .tunnel: "network.badge.shield.half.filled"
        case .offline: "network.slash"
        }
    }
}

/// 菜单栏要用的链路摘要，从 NetworkDetails 归纳出来
public struct NetworkLinkStatus: Sendable, Equatable {
    /// 默认路由走的出口：开着 VPN / 代理隧道时是 tunnel
    public var egress: NetworkLinkKind
    /// 底下实际联网的物理网卡：wifi、ethernet 或 offline（不会是 tunnel）
    public var physical: NetworkLinkKind
    /// Wi-Fi 网络名；macOS 14 起没有定位权限时读不到，为 nil
    public var ssid: String?
    /// 信号格数 1…4；不在 Wi-Fi 上时为 nil
    public var signalBars: Int?

    public init(egress: NetworkLinkKind, physical: NetworkLinkKind, ssid: String? = nil, signalBars: Int? = nil) {
        self.egress = egress
        self.physical = physical
        self.ssid = ssid
        self.signalBars = signalBars
    }

    public init(details: NetworkDetails?) {
        let physical = details?.physical
        let connected = physical.map { $0.isUp && (!$0.ipv4.isEmpty || !$0.ipv6.isEmpty) } ?? false
        let physicalKind: NetworkLinkKind = if physical?.wifi != nil {
            .wifi
        } else if connected {
            physical?.isWiFi == true ? .wifi : .ethernet
        } else {
            .offline
        }
        self.physical = physicalKind
        // 隧道本身也要有底层网络；物理网卡断了时隧道接口可能还没撤掉，按离线算
        egress = details?.tunnel != nil && physicalKind != .offline ? .tunnel : physicalKind
        if physicalKind == .wifi, let wifi = physical?.wifi {
            let name = wifi.ssid?.trimmingCharacters(in: .whitespacesAndNewlines)
            ssid = name?.isEmpty == false ? name : nil
            signalBars = Self.bars(rssi: wifi.rssi)
        } else {
            ssid = nil
            signalBars = nil
        }
    }

    /// 与网络详情的“极好 / 良好 / 一般 / 较弱”同样的分档
    public static func bars(rssi: Int) -> Int {
        rssi >= -50 ? 4 : rssi >= -60 ? 3 : rssi >= -70 ? 2 : 1
    }

    /// 菜单栏宽度有限：过长的网络名截断，末尾加省略号
    public static func truncated(_ name: String, limit: Int = 16) -> String {
        guard name.count > limit else { return name }
        return String(name.prefix(limit - 1)) + "…"
    }
}
