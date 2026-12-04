import Foundation
import Network
import Testing
@testable import Metrics
@testable import OpenStatsUI

@MainActor
@Suite struct RemoteMonitoringTests {
    private func defaults() -> UserDefaults {
        let name = "OpenStatsUITests.Remote.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private static let sample = RemoteSnapshot(
        time: 1_800_000_000, hostname: "Studio \"A\"", model: "Mac Studio", modelIdentifier: "Mac15,14", osVersion: "macOS 26.1",
        uptimeSeconds: 90_061,
        cpu: .init(usage: 0.25, user: 0.15, system: 0.1, logicalCores: 12, loadAverage: [1.5, 2, 2.25]),
        gpu: .init(name: "Apple M2 Max", usage: 0.4),
        memory: .init(used: 8_000_000_000, total: 32_000_000_000, usage: 0.25, pressure: "warning", swapUsed: 0),
        disk: .init(volume: "Macintosh HD", used: 500, total: 1000, available: 500, usage: 0.5),
        network: .init(interface: "Wi-Fi", ipv4: "192.168.1.5", downloadBytesPerSecond: 1234.5, uploadBytesPerSecond: 10,
                       totalDownloaded: 100, totalUploaded: 50),
        temperatures: [.init(group: "cpu", average: 48, maximum: 55.5)],
        fans: [.init(id: 0, rpm: 1200, minRpm: 1000, maxRpm: 4900)],
        battery: .init(level: 0.8, isCharging: true, isPluggedIn: true, minutesRemaining: 30, cycleCount: 120, health: 0.95),
        power: .init(system: 18.5, adapter: nil, battery: nil))

    // MARK: 设置

    @Test func retentionAndRemoteSettingsPersistLocally() throws {
        let stored = defaults()
        let settings = AppSettings(defaults: stored)
        #expect(settings.historyRetentionDays == 7)
        #expect(settings.dashboardToken.isEmpty)
        #expect(settings.remoteDevices.isEmpty)

        settings.historyRetentionDays = 90
        settings.dashboardToken = "abc"
        let device = RemoteDevice(name: "Mini", host: "192.168.1.9", port: 8791, token: "t")
        settings.remoteDevices = [device]

        let reloaded = AppSettings(defaults: stored)
        #expect(reloaded.historyRetentionDays == 90)
        #expect(reloaded.dashboardToken == "abc")
        #expect(reloaded.remoteDevices == [device])

        // 令牌和设备不进云端同步
        let json = String(decoding: try JSONEncoder().encode(settings.exportDocument()), as: UTF8.self)
        #expect(!json.contains("abc"))
        #expect(!json.contains("192.168.1.9"))

        stored.set(14, forKey: "historyRetentionDays")
        #expect(AppSettings(defaults: stored).historyRetentionDays == 7)
    }

    @Test func remotePageIsAMonitorTab() {
        #expect(PanelTab.monitors.contains(.remote))
        #expect(PanelTab.remote.title == "远程设备")
    }

    // MARK: 地址与令牌

    @Test func parsesAddresses() {
        func parsed(_ text: String) -> String? {
            RemoteDevice.parseAddress(text).map { "\($0.host)|\($0.port)" }
        }
        #expect(parsed("192.168.1.5") == "192.168.1.5|8790")
        #expect(parsed(" 192.168.1.5:8791 ") == "192.168.1.5|8791")
        #expect(parsed("http://mac-mini.local:8888/") == "mac-mini.local|8888")
        #expect(parsed("[fe80::1]:8790") == "fe80::1|8790")
        #expect(parsed("[::1]") == "::1|8790")
        #expect(parsed("fd00::2") == "fd00::2|8790")
        for bad in ["", "   ", "host:0", "host:70000", "host:abc", "[nothex]:1", "[::1", "a b", "evil?x:1", "[::1]x", "http://"] {
            #expect(parsed(bad) == nil, "\(bad)")
        }
        #expect(RemoteDevice(name: "", host: "fe80::1", port: 8790, token: "").address == "[fe80::1]:8790")
        #expect(RemoteDevice(name: "", host: "10.0.0.2", port: 8790, token: "").address == "10.0.0.2:8790")
    }

    @Test func draftBecomesADevice() {
        var draft = RemoteDraft()
        draft.address = "nope:0"
        #expect(draft.device() == nil)
        draft.address = "10.0.0.2"
        draft.token = "  secret \n"
        let device = draft.device()
        #expect(device?.name == "10.0.0.2")
        #expect(device?.token == "secret")
        #expect(device?.port == 8790)
        #expect(device.map(RemoteDraft.init)?.address == "10.0.0.2:8790")
    }

    @Test func tokensAreRandomHexAndCompareExactly() {
        let token = DashboardToken.generate()
        #expect(token.count == 32)
        #expect(token.allSatisfy { $0.isHexDigit })
        #expect(token != DashboardToken.generate())
        #expect(DashboardToken.matches(token, token))
        #expect(!DashboardToken.matches("x" + token.dropFirst(), token))
        #expect(!DashboardToken.matches(String(token.dropLast()), token))
        #expect(!DashboardToken.matches(token + "0", token))
        #expect(!DashboardToken.matches(nil, token))
        #expect(!DashboardToken.matches("", ""))   // 没生成令牌时谁都不匹配
    }

    // MARK: 接口与鉴权

    @Test func apiNeedsATokenExceptFromThisMac() {
        let html = Data("<html/>".utf8)
        let dashboard = Data(#"{"dash":1}"#.utf8)
        let api = DashboardAPIContent(snapshot: Data(#"{"snap":1}"#.utf8), prometheus: Data("openstats_up 1\n".utf8), token: "s3cret")
        func respond(_ path: String, loopback: Bool, authorization: String? = nil, fetchDest: String? = nil) -> HTTPResponse {
            DashboardServer.makeResponse(for: HTTPRequest(method: "GET", path: path, host: "192.168.1.5:8790",
                                                          authorization: authorization, fetchDest: fetchDest),
                                         html: html, metrics: dashboard, api: api, isLoopback: loopback)
        }

        // 本机免令牌
        #expect(respond("/api/v1/snapshot", loopback: true).body == api.snapshot)
        #expect(respond("/metrics", loopback: true).body == api.prometheus)
        #expect(respond("/metrics", loopback: true).contentType.hasPrefix("text/plain; version=0.0.4"))

        // 局域网：没有或错误的令牌是 401，带 WWW-Authenticate
        let denied = respond("/api/v1/snapshot", loopback: false)
        #expect(denied.status == 401)
        #expect(String(decoding: denied.data, as: UTF8.self).contains("WWW-Authenticate: Bearer"))
        #expect(respond("/metrics", loopback: false).status == 401)
        #expect(respond("/api/v1/snapshot", loopback: false, authorization: "Bearer wrong").status == 401)
        #expect(respond("/api/v1/snapshot?token=wrong", loopback: false).status == 401)

        // 局域网：Bearer 或 ?token= 都行
        #expect(respond("/api/v1/snapshot", loopback: false, authorization: "Bearer s3cret").body == api.snapshot)
        #expect(respond("/api/v1/snapshot", loopback: false, authorization: "bearer  s3cret").status == 200)
        #expect(respond("/metrics?token=s3cret", loopback: false).body == api.prometheus)
        #expect(respond("/metrics?a=1&token=s3cret", loopback: false).status == 200)

        // 大屏页面与它的数据仍然不要令牌
        #expect(respond("/", loopback: false).body == html)
        #expect(respond("/api/v1/dashboard", loopback: false).body == dashboard)
        // 还开着的旧页面用 fetch 读 /metrics，仍拿到大屏数据
        #expect(respond("/metrics", loopback: false, fetchDest: "empty").body == dashboard)
        // 浏览器地址栏直接打开 /metrics 是 Prometheus，要令牌
        #expect(respond("/metrics", loopback: false, fetchDest: "document").status == 401)

        // 还没生成令牌：局域网一律拒绝，本机照常
        let noToken = DashboardAPIContent(snapshot: api.snapshot, prometheus: api.prometheus, token: "")
        let request = HTTPRequest(method: "GET", path: "/api/v1/snapshot?token=", host: nil, authorization: "Bearer ")
        #expect(DashboardServer.makeResponse(for: request, html: html, metrics: dashboard, api: noToken, isLoopback: false).status == 401)
        #expect(DashboardServer.makeResponse(for: request, html: html, metrics: dashboard, api: noToken, isLoopback: true).status == 200)
    }

    @Test func requestParsingReadsAuthHeaders() {
        let head = Data("GET /api/v1/snapshot HTTP/1.1\r\nHost: a\r\nauthorization: Bearer x\r\nSec-Fetch-Dest: empty\r\n".utf8)
        #expect(DashboardServer.parseRequest(head) == HTTPRequest(method: "GET", path: "/api/v1/snapshot", host: "a",
                                                                  authorization: "Bearer x", fetchDest: "empty"))
        #expect(DashboardServer.queryValue("token", in: "/metrics?token=a%2Bb") == "a+b")
        #expect(DashboardServer.queryValue("token", in: "/metrics?tokens=1") == nil)
        #expect(DashboardServer.queryValue("token", in: "/metrics") == nil)
    }

    @Test func loopbackIsOnlyThisMac() {
        #expect(DashboardServer.isLoopbackAddress([127, 0, 0, 1]))
        #expect(DashboardServer.isLoopbackAddress([127, 1, 2, 3]))
        #expect(DashboardServer.isLoopbackAddress([UInt8](repeating: 0, count: 15) + [1]))
        #expect(DashboardServer.isLoopbackAddress([UInt8](repeating: 0, count: 10) + [0xff, 0xff, 127, 0, 0, 1]))
        #expect(!DashboardServer.isLoopbackAddress([192, 168, 1, 2]))
        #expect(!DashboardServer.isLoopbackAddress([UInt8](repeating: 0, count: 10) + [0xff, 0xff, 192, 168, 1, 2]))
        #expect(!DashboardServer.isLoopbackAddress([0xfe, 0x80] + [UInt8](repeating: 0, count: 13) + [1]))
        #expect(!DashboardServer.isLoopbackAddress([]))
    }

    @Test func dashboardPageReadsItsOwnEndpoint() {
        let page = String(decoding: DashboardPage.html, as: UTF8.self)
        #expect(page.contains("fetch('/api/v1/dashboard'"))
        #expect(!page.contains("fetch('/metrics'"))
    }

    // MARK: 序列化

    @Test func snapshotRoundTripsAndToleratesMissingFields() throws {
        let data = Self.sample.encoded()
        #expect(RemoteSnapshot.decode(data) == Self.sample)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""hostname":"Studio \"A\"""#))
        #expect(text.contains(#""uptimeSeconds":90061"#))

        // 只带必需字段（比如对方采样还没开始）也能读
        let minimal = try #require(RemoteSnapshot.decode(Data(#"{"version":1,"time":1,"hostname":"h","model":"m","osVersion":"o"}"#.utf8)))
        #expect(minimal.cpu == nil)
        #expect(RemoteSnapshot.decode(Data("{}".utf8)) == nil)
        #expect(Self.sample.temperature(.cpu)?.maximum == 55.5)
        #expect(Self.sample.temperature(.gpu) == nil)
    }

    @Test func prometheusTextHasHelpTypeAndEscapedLabels() {
        let text = PrometheusFormat.render(Self.sample)
        let lines = text.split(separator: "\n").map(String.init)
        #expect(text.hasSuffix("\n"))
        #expect(lines.contains("# TYPE openstats_cpu_usage_ratio gauge"))
        #expect(lines.contains("openstats_cpu_usage_ratio 0.25"))
        #expect(lines.contains(#"openstats_info{hostname="Studio \"A\"",model="Mac Studio",os_version="macOS 26.1"} 1"#))
        #expect(lines.contains(#"openstats_load_average{period="5m"} 2"#))
        #expect(lines.contains("openstats_memory_used_bytes 8000000000"))
        #expect(lines.contains("openstats_memory_pressure_level 1"))
        #expect(lines.contains(#"openstats_temperature_celsius{sensor="cpu",stat="max"} 55.5"#))
        #expect(lines.contains(#"openstats_fan_speed_rpm{fan="0"} 1200"#))
        #expect(lines.contains("openstats_battery_charging 1"))
        #expect(lines.contains(#"openstats_power_watts{source="system"} 18.5"#))
        #expect(!text.contains(#"source="adapter""#))
        #expect(lines.contains("# TYPE openstats_network_receive_bytes_total counter"))
        #expect(lines.contains("openstats_uptime_seconds 90061"))
        // 同名指标只有一组 HELP / TYPE
        #expect(lines.filter { $0 == "# TYPE openstats_temperature_celsius gauge" }.count == 1)
        #expect(PrometheusFormat.escape("a\\b\"c\nd") == #"a\\b\"c\nd"#)
    }

    // MARK: 客户端

    @Test func httpClientBuildsAndParses() {
        let request = String(decoding: RemoteHTTP.requestData(host: "fe80::1", port: 8790, path: "/api/v1/snapshot", token: "t"), as: UTF8.self)
        #expect(request.hasPrefix("GET /api/v1/snapshot HTTP/1.1\r\nHost: [fe80::1]:8790\r\n"))
        #expect(request.contains("Authorization: Bearer t\r\n"))
        #expect(request.hasSuffix("\r\n\r\n"))
        #expect(!String(decoding: RemoteHTTP.requestData(host: "a", port: 1, path: "/", token: ""), as: UTF8.self).contains("Authorization"))

        let response = RemoteHTTP.parseResponse(Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}extra".utf8))
        #expect(response == .init(status: 200, body: Data("{}".utf8)))
        #expect(RemoteHTTP.parseResponse(Data("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n{}".utf8)) == nil)
        #expect(RemoteHTTP.parseResponse(Data("HTTP/1.1 401 Unauthorized\r\n\r\nno".utf8))?.status == 401)
        #expect(RemoteHTTP.parseResponse(Data("garbage\r\n\r\n".utf8)) == nil)
        #expect(RemoteHTTP.parseResponse(Data("HTTP/1.1 200 OK".utf8)) == nil)
    }

    @Test func statusClassification() {
        func status(_ code: Int, _ body: String = "") -> RemoteStatus {
            RemoteStatus.evaluate(.success(.init(status: code, body: Data(body.utf8)))).0
        }
        let ok = RemoteStatus.evaluate(.success(.init(status: 200, body: Self.sample.encoded())))
        #expect(ok.0 == .online)
        #expect(ok.1 == Self.sample)
        #expect(status(200, "not json") == .incompatible)
        #expect(status(401) == .unauthorized)
        #expect(status(403) == .forbidden)
        #expect(status(404) == .incompatible)
        #expect(RemoteStatus.evaluate(.failure(.timeout)).0 == .offline("连接超时"))
        #expect(RemoteStatus.evaluate(.failure(.unreachable("refused"))).0 == .offline("refused"))
        #expect(RemoteStatus.online.tone == .success)
        #expect(RemoteStatus.unauthorized.title == "令牌错误")
    }

    // MARK: 端到端（本机回环）

    @Test func clientReadsSnapshotFromARealServer() async throws {
        let snapshot = Self.sample.encoded()
        let server = DashboardServer(html: Data("<html/>".utf8), apiProvider: {
            DashboardAPIContent(snapshot: snapshot, prometheus: Data("openstats_up 1\n".utf8), token: "tok")
        }) { Data("{}".utf8) }
        server.start(port: 0)
        defer { server.stop() }
        var port: UInt16?
        for _ in 0..<150 {
            if server.currentState() == .ready, let bound = server.boundPort { port = bound; break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let ready = try #require(port)

        // 本机回环免令牌，带错令牌也照样可读
        let result = await RemoteHTTP.get(host: "127.0.0.1", port: Int(ready), path: "/api/v1/snapshot", token: "wrong")
        let (status, decoded) = RemoteStatus.evaluate(result)
        #expect(status == .online)
        #expect(decoded == Self.sample)

        let metrics = await RemoteHTTP.get(host: "127.0.0.1", port: Int(ready), path: "/metrics", token: nil)
        #expect((try? metrics.get())?.body == Data("openstats_up 1\n".utf8))

        // 没有服务的端口：离线
        server.stop()
        let offline = await RemoteHTTP.get(host: "127.0.0.1", port: Int(ready), path: "/api/v1/snapshot", token: nil, timeout: 2)
        if case .offline = RemoteStatus.evaluate(offline).0 {} else {
            Issue.record("服务停止后应为离线，实际 \(RemoteStatus.evaluate(offline).0)")
        }
    }

    @Test func controllerServesSnapshotAndResetsToken() throws {
        let settings = AppSettings(defaults: defaults())
        let controller = DashboardController(settings: settings, store: MetricsStore())
        #expect(controller.apiBox.value.token.isEmpty)
        controller.resetToken()
        let token = settings.dashboardToken
        #expect(token.count == 32)
        #expect(controller.apiBox.value.token == token)

        controller.sampleOnce()
        let api = controller.apiBox.value
        let snapshot = try #require(RemoteSnapshot.decode(api.snapshot))
        #expect(snapshot.version == RemoteSnapshot.currentVersion)
        #expect(!snapshot.osVersion.isEmpty)
        #expect(String(decoding: api.prometheus, as: UTF8.self).contains("openstats_info{"))
        controller.stop()
    }
}
