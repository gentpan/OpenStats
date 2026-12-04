import Foundation
import Testing
@testable import Metrics
@testable import SMC

@Suite("菜单栏传感器来源")
struct SensorSourceTests {
    @Test func identifiersRoundTrip() {
        let sources: [SensorSource] = [.group(.cpu), .group(.palmRest), .smc("Tp09"), .ssd]
        for source in sources {
            #expect(SensorSource(id: source.id) == source)
        }
        #expect(SensorSource.group(.gpu).id == "group.gpu")
        #expect(SensorSource.smc("Tg0f").id == "smc.Tg0f")
    }

    @Test func parseDropsUnknownInvalidAndDuplicateEntries() {
        let parsed = SensorSource.parse(["group.gpu", "group.nope", "smc.Tp09", "smc.TOOLONG", "smc.Xp01",
                                         "ssd", "group.gpu", "junk"])
        #expect(parsed == [.group(.gpu), .smc("Tp09"), .ssd])
    }

    @Test func valuesComeFromTheRightReading() {
        let readings = SensorReadings(temperatures: [TemperatureSummary(group: .gpu, average: 40, maximum: 55, sensorCount: 3)],
                                      fans: [], individual: ["Tp09": 61.5])
        #expect(SensorSource.group(.gpu).value(sensors: readings, ssd: nil, average: false) == 55)
        #expect(SensorSource.group(.gpu).value(sensors: readings, ssd: nil, average: true) == 40)
        #expect(SensorSource.group(.cpu).value(sensors: readings, ssd: nil, average: false) == nil)
        #expect(SensorSource.smc("Tp09").value(sensors: readings, ssd: nil, average: false) == 61.5)
        #expect(SensorSource.smc("Tp01").value(sensors: readings, ssd: nil, average: false) == nil)
        #expect(SensorSource.ssd.value(sensors: readings, ssd: 38, average: false) == 38)
        #expect(SensorSource.ssd.value(sensors: nil, ssd: nil, average: false) == nil)
    }

    @Test func demandCollectsGroupsKeysAndSSD() {
        let demand = SensorSource.demand(for: [.group(.cpu), .smc("Tg0f"), .smc("Tp09"), .group(.battery)])
        #expect(demand.groups == [.cpu, .battery])
        #expect(demand.keys == ["Tg0f", "Tp09"])
        #expect(!demand.ssd)
        #expect(SensorSource.demand(for: [.ssd]).ssd)
    }

    @Test func labelsAndGroups() {
        #expect(SensorSource.group(.memory).menuBarLabel == "RAM")
        #expect(SensorSource.smc("Tp09").menuBarLabel == "Tp09")
        #expect(SensorSource.smc("Tp09").group == .cpu)
        #expect(SensorSource.smc("Tg0f").group == .gpu)
        #expect(SensorSource.ssd.group == nil)
    }

    @Test func catalogSamplingKeepsAllKeysWhenFew() {
        let keys = (0..<5).map { SMCKey("Tp0\($0)") }
        #expect(TemperatureCatalog.sample(keys) == keys)
        let many = (0..<30).map { SMCKey(String(format: "Tg%02d", $0)) }
        #expect(TemperatureCatalog.sample(many).count == TemperatureCatalog.maxKeysPerGroup)
    }
}

@Suite("菜单栏链路状态")
struct NetworkLinkStatusTests {
    private func physical(wifi: WiFiLink? = nil, isWiFi: Bool = false, up: Bool = true, ipv4: [String] = ["192.168.1.20"]) -> PhysicalInterface {
        PhysicalInterface(bsdName: "en0", displayName: "Wi-Fi", serviceID: "A", serviceName: "Wi-Fi", hardwareAddress: nil,
                          isUp: up, ipv4: ipv4, ipv6: [], router: "192.168.1.1", manualDNS: [], wifi: wifi, isWiFi: isWiFi)
    }

    private func wifi(_ ssid: String?, rssi: Int = -55) -> WiFiLink {
        WiFiLink(ssid: ssid, rssi: rssi, noise: -90, transmitRate: 866)
    }

    @Test func wifiWithName() {
        let status = NetworkLinkStatus(details: NetworkDetails(physical: physical(wifi: wifi("Home"), isWiFi: true),
                                                               tunnel: nil, dnsServers: []))
        #expect(status == NetworkLinkStatus(egress: .wifi, physical: .wifi, ssid: "Home", signalBars: 3))
    }

    @Test func wifiWithoutLocationPermissionHasNoName() {
        let status = NetworkLinkStatus(details: NetworkDetails(physical: physical(wifi: wifi(nil, rssi: -45), isWiFi: true),
                                                               tunnel: nil, dnsServers: []))
        #expect(status.physical == .wifi)
        #expect(status.ssid == nil)
        #expect(status.signalBars == 4)
        // 只有空白的名字也当作读不到
        let blank = NetworkLinkStatus(details: NetworkDetails(physical: physical(wifi: wifi("  "), isWiFi: true),
                                                              tunnel: nil, dnsServers: []))
        #expect(blank.ssid == nil)
    }

    @Test func ethernetAndOffline() {
        let wired = NetworkLinkStatus(details: NetworkDetails(physical: physical(), tunnel: nil, dnsServers: []))
        #expect(wired == NetworkLinkStatus(egress: .ethernet, physical: .ethernet))
        let unplugged = NetworkLinkStatus(details: NetworkDetails(physical: physical(up: false, ipv4: []), tunnel: nil, dnsServers: []))
        #expect(unplugged.egress == .offline)
        // Wi-Fi 网卡开着但没连上任何网络
        let disconnected = NetworkLinkStatus(details: NetworkDetails(physical: physical(isWiFi: true, ipv4: []),
                                                                     tunnel: nil, dnsServers: []))
        #expect(disconnected.physical == .offline)
        #expect(NetworkLinkStatus(details: nil).egress == .offline)
        #expect(NetworkLinkStatus(details: NetworkDetails(physical: nil, tunnel: nil, dnsServers: [])).egress == .offline)
    }

    @Test func tunnelOnlyCountsWithAnUnderlyingLink() {
        let tunnel = TunnelInterface(name: "Surge", bsdName: "utun6")
        let overWiFi = NetworkLinkStatus(details: NetworkDetails(physical: physical(wifi: wifi("Office"), isWiFi: true),
                                                                 tunnel: tunnel, dnsServers: []))
        #expect(overWiFi.egress == .tunnel)
        #expect(overWiFi.physical == .wifi)
        #expect(overWiFi.ssid == "Office")
        let stale = NetworkLinkStatus(details: NetworkDetails(physical: physical(up: false, ipv4: []), tunnel: tunnel, dnsServers: []))
        #expect(stale.egress == .offline)
    }

    @Test func signalBarsFollowTheDetailThresholds() {
        #expect(NetworkLinkStatus.bars(rssi: -40) == 4)
        #expect(NetworkLinkStatus.bars(rssi: -50) == 4)
        #expect(NetworkLinkStatus.bars(rssi: -60) == 3)
        #expect(NetworkLinkStatus.bars(rssi: -65) == 2)
        #expect(NetworkLinkStatus.bars(rssi: -85) == 1)
    }

    @Test func longNamesAreTruncated() {
        #expect(NetworkLinkStatus.truncated("Home") == "Home")
        let long = NetworkLinkStatus.truncated("A very long network name here")
        #expect(long.count == 16)
        #expect(long.hasSuffix("…"))
    }
}
